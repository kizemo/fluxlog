import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'crypto.dart';
import 'protocol.dart';

/// Default number of milliseconds a probe waits for replies.
const int defaultDiscoveryTimeoutMs = 1500;

/// Address every probe is broadcast to.
const String broadcastAddress = '255.255.255.255';

/// Why a LAN scan could not put a probe on the wire.
///
/// A peer that simply never answers is *not* one of these: that case still
/// yields an empty device list. These kinds describe a failure of the probing
/// host itself, so a caller can tell "nothing left this machine" apart from
/// "the probe went out and nobody answered".
enum DiscoveryFailureKind {
  /// The socket refused `broadcastEnabled = true`, so no broadcast datagram
  /// can leave this host (broadcast blocked by the OS, driver or adapter).
  broadcastDisabled,

  /// The probe aimed at [broadcastAddress] could not be sent at all.
  sendFailed,

  /// A discovery socket could not be bound: the scanning socket, or the
  /// [DiscoveryResponder] port because something else already holds it.
  bindFailed,
}

/// Raised when the discovery socket cannot be created or a probe cannot be sent.
///
/// Ports get taken on Windows often enough that this must surface instead of
/// silently degrading: the caller can retry on a different port.
class DiscoveryException implements Exception {
  /// Creates an exception with a human readable [message].
  ///
  /// [cause] and [kind] are optional positional parameters, so callers which
  /// do not classify failures — `DiscoveryException(message)` and
  /// `DiscoveryException(message, cause)` — keep compiling untouched.
  DiscoveryException(this.message, [this.cause, this.kind]);

  /// Human readable description of what failed.
  final String message;

  /// Optional underlying error, kept for diagnosis.
  final Object? cause;

  /// Machine readable category of the failure, when the thrower knows it.
  final DiscoveryFailureKind? kind;

  @override
  String toString() {
    final DiscoveryFailureKind? failure = kind;
    if (failure == null) {
      return 'DiscoveryException: $message';
    }
    return 'DiscoveryException(${failure.name}): $message';
  }
}

/// Maps what a scan observed onto the reason it failed.
///
/// Deliberately pure: deciding *why* a scan failed is worth testing without
/// opening a socket. [broadcastOk] is `true` when `broadcastEnabled = true`
/// succeeded, [sendFailures] counts broadcast datagrams that could not be sent
/// (loopback failures deliberately do not count, they only cost self-discovery),
/// and [bindOk] is `false` when a socket could not be bound.
///
/// Precedence is fixed: a bind failure beats broadcast being disabled, which
/// beats a failed send. `null` means the probes left the host, so an empty
/// device list means "nobody answered" rather than "nothing was sent".
DiscoveryFailureKind? classifyDiscoveryFailure({
  required bool broadcastOk,
  required int sendFailures,
  required bool bindOk,
}) {
  if (!bindOk) {
    return DiscoveryFailureKind.bindFailed;
  }
  if (!broadcastOk) {
    return DiscoveryFailureKind.broadcastDisabled;
  }
  if (sendFailures > 0) {
    return DiscoveryFailureKind.sendFailed;
  }
  return null;
}

/// A peer found on the local network.
class DiscoveredDevice {
  /// Creates a discovered peer description.
  DiscoveredDevice({
    required this.deviceId,
    required this.machineCode,
    required this.displayName,
    required this.httpPort,
    required this.address,
    required this.protocolVersion,
  });

  /// Stable device identifier of the peer.
  final String deviceId;

  /// Stable machine code of the peer.
  final String machineCode;

  /// Human readable device name.
  final String displayName;

  /// TCP port the peer's sync server listens on.
  final int httpPort;

  /// Source address the reply came from, as a printable IP literal.
  final String address;

  /// Sync protocol version implemented by the peer.
  final int protocolVersion;

  @override
  String toString() {
    return 'DiscoveredDevice($deviceId at $address:$httpPort, '
        'machineCode: $machineCode, name: $displayName)';
  }
}

/// Answers UDP discovery probes for one device.
///
/// Binds [port] on all IPv4 interfaces, replies with a single unicast datagram
/// per valid probe, and ignores anything it cannot parse. A probe carrying a
/// different [protocolVersion] is ignored rather than answered.
class DiscoveryResponder {
  /// Creates a responder that advertises this device.
  DiscoveryResponder({
    required this.deviceId,
    required this.machineCode,
    required this.displayName,
    required this.httpPort,
    this.port = defaultDiscoveryPort,
  });

  /// Stable device identifier of this device.
  final String deviceId;

  /// Stable machine code of this device.
  final String machineCode;

  /// Human readable device name.
  final String displayName;

  /// TCP port the sync server listens on.
  final int httpPort;

  /// UDP port to bind; pass `0` to let the system pick one for tests.
  final int port;

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;

  /// The port actually bound, or `0` when not running.
  int get boundPort => _socket?.port ?? 0;

  /// Whether the responder is listening.
  bool get isRunning => _socket != null;

  /// Binds the discovery port and starts answering probes.
  ///
  /// Throws [DiscoveryException] with [DiscoveryFailureKind.bindFailed] when
  /// the port cannot be bound (already in use, or broadcast is disabled at the
  /// socket level), so a caller can tell a taken UDP port apart from a taken
  /// TCP sync port.
  Future<void> start() async {
    if (_socket != null) {
      return;
    }
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    } on SocketException catch (error) {
      throw DiscoveryException(
        'could not bind discovery port $port: ${error.message}',
        error,
        DiscoveryFailureKind.bindFailed,
      );
    }
    _socket = socket;
    _subscription = socket.listen(
      (RawSocketEvent event) {
        if (event != RawSocketEvent.read) {
          return;
        }
        _drain(socket, (Datagram datagram) {
          _answerProbe(socket, datagram);
        });
      },
      onError: (Object error) {
        // A UDP socket can surface ICMP errors; probing must never crash.
      },
    );
  }

  /// Stops listening and releases the port.
  Future<void> stop() async {
    final StreamSubscription<RawSocketEvent>? subscription = _subscription;
    _subscription = null;
    final RawDatagramSocket? socket = _socket;
    _socket = null;
    if (subscription != null) {
      await subscription.cancel();
    }
    socket?.close();
  }

  void _answerProbe(RawDatagramSocket socket, Datagram datagram) {
    DiscoveryRequest request;
    try {
      final Object? decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map) {
        return;
      }
      request = DiscoveryRequest.fromJson(_stringKeyed(decoded));
    } on FormatException {
      return;
    }
    if (request.v != protocolVersion) {
      return;
    }
    final DiscoveryResponse response = DiscoveryResponse(
      deviceId: deviceId,
      machineCode: machineCode,
      displayName: displayName,
      httpPort: httpPort,
    );
    final Uint8List payload = Uint8List.fromList(
      utf8.encode(jsonEncode(response.toJson())),
    );
    socket.send(payload, datagram.address, datagram.port);
  }
}

/// Probes the local network for running FluxLog peers.
///
/// Sends one broadcast probe (plus, by default, one loopback probe, because
/// Windows does not reliably loop a `255.255.255.255` broadcast back to a
/// socket bound on the same host) and collects every reply seen within
/// [timeout], de-duplicated by device identifier.
///
/// A peer that simply does not answer is not an error: the call returns an
/// empty list. When the probe itself cannot be put on the wire the call throws
/// [DiscoveryException] carrying a [DiscoveryFailureKind], so the caller can
/// tell "nothing left this host" apart from "nobody answered": binding the
/// scanning socket fails ([DiscoveryFailureKind.bindFailed]), enabling
/// broadcast fails ([DiscoveryFailureKind.broadcastDisabled]), or the broadcast
/// datagram cannot be sent ([DiscoveryFailureKind.sendFailed]). A failing
/// loopback probe is ignored because it only costs self-discovery on this host.
Future<List<DiscoveredDevice>> discoverLanDevices({
  Duration timeout = const Duration(milliseconds: defaultDiscoveryTimeoutMs),
  int discoveryPort = defaultDiscoveryPort,
  String? selfDeviceId,
  bool probeLoopback = true,
}) async {
  RawDatagramSocket socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  } on SocketException catch (error) {
    throw DiscoveryException(
      'could not bind discovery socket: ${error.message}',
      error,
      DiscoveryFailureKind.bindFailed,
    );
  }
  bool broadcastOk = true;
  SocketException? broadcastError;
  try {
    socket.broadcastEnabled = true;
  } on SocketException catch (error) {
    // Broadcast refused: the loopback probe may still answer, but no other
    // device can be reached, so the scan is classified as a failure below.
    broadcastOk = false;
    broadcastError = error;
  }
  final Map<String, DiscoveredDevice> found = <String, DiscoveredDevice>{};
  final StreamSubscription<RawSocketEvent> subscription = socket.listen(
    (RawSocketEvent event) {
      if (event != RawSocketEvent.read) {
        return;
      }
      _drain(socket, (Datagram datagram) {
        final DiscoveredDevice? device = _parseReply(datagram);
        if (device == null) {
          return;
        }
        if (selfDeviceId != null && device.deviceId == selfDeviceId) {
          return;
        }
        found.putIfAbsent(device.deviceId, () => device);
      });
    },
    onError: (Object error) {
      // ICMP unreachable replies must not turn discovery into a failure.
    },
  );
  final Uint8List probe = Uint8List.fromList(
    utf8.encode(
      jsonEncode(DiscoveryRequest(nonce: randomNonceHex()).toJson()),
    ),
  );
  try {
    final SocketException? broadcastSendError = _sendProbe(
      socket,
      probe,
      InternetAddress(broadcastAddress),
      discoveryPort,
    );
    if (probeLoopback) {
      // A failing loopback probe only costs self-discovery on this host, so it
      // must never condemn an otherwise working LAN scan.
      _sendProbe(socket, probe, InternetAddress.loopbackIPv4, discoveryPort);
    }
    final DiscoveryFailureKind? failure = classifyDiscoveryFailure(
      broadcastOk: broadcastOk,
      sendFailures: broadcastSendError == null ? 0 : 1,
      bindOk: true,
    );
    if (failure != null) {
      throw DiscoveryException(
        _failureMessage(failure),
        failure == DiscoveryFailureKind.sendFailed
            ? broadcastSendError
            : broadcastError,
        failure,
      );
    }
    await Future<void>.delayed(timeout);
  } finally {
    await subscription.cancel();
    socket.close();
  }
  return found.values.toList(growable: false);
}

/// Empties every datagram already queued on [socket].
///
/// A `RawDatagramSocket` may coalesce several datagrams into a single `read`
/// event, so calling `receive()` once per event silently drops replies. Measured
/// on Windows: three replies sent back to back arrive as one event, so one
/// `receive()` per event loses two of them.
void _drain(RawDatagramSocket socket, void Function(Datagram) onDatagram) {
  Datagram? datagram;
  try {
    datagram = socket.receive();
  } on SocketException {
    return;
  }
  while (datagram != null) {
    onDatagram(datagram);
    try {
      datagram = socket.receive();
    } on SocketException {
      return;
    }
  }
}

/// Sends [probe] to [target], returning the socket error when it fails.
///
/// A `null` result means the datagram was handed to the OS. Callers decide
/// whether a failure matters: the broadcast probe is what reaches other
/// devices, the loopback probe only reaches this host.
SocketException? _sendProbe(
  RawDatagramSocket socket,
  Uint8List probe,
  InternetAddress target,
  int port,
) {
  try {
    socket.send(probe, target, port);
    return null;
  } on SocketException catch (error) {
    return error;
  }
}

String _failureMessage(DiscoveryFailureKind kind) {
  switch (kind) {
    case DiscoveryFailureKind.broadcastDisabled:
      return 'broadcast is disabled for the discovery socket';
    case DiscoveryFailureKind.sendFailed:
      return 'could not send the discovery broadcast probe';
    case DiscoveryFailureKind.bindFailed:
      return 'could not bind the discovery socket';
  }
}

DiscoveredDevice? _parseReply(Datagram datagram) {
  DiscoveryResponse response;
  try {
    final Object? decoded = jsonDecode(utf8.decode(datagram.data));
    if (decoded is! Map) {
      return null;
    }
    response = DiscoveryResponse.fromJson(_stringKeyed(decoded));
  } on FormatException {
    return null;
  }
  if (response.deviceId.isEmpty) {
    return null;
  }
  if (response.protocolVersion != protocolVersion) {
    return null;
  }
  return DiscoveredDevice(
    deviceId: response.deviceId,
    machineCode: response.machineCode,
    displayName: response.displayName,
    httpPort: response.httpPort,
    address: datagram.address.address,
    protocolVersion: response.protocolVersion,
  );
}

Map<String, Object?> _stringKeyed(Map<Object?, Object?> source) {
  return source.map(
    (Object? key, Object? value) =>
        MapEntry<String, Object?>(key.toString(), value),
  );
}