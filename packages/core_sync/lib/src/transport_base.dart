/// Transport abstraction shared by the LAN and WebDAV sync channels.
///
/// The wire protocol, sealing and key derivation are identical on both
/// channels (see `protocol.dart` / `crypto.dart`); only the carrier differs.
/// This file therefore holds the channel-agnostic interface plus the
/// distinguishable failure vocabulary that both carriers report in.
library;

import 'dart:typed_data';

import 'pairing.dart';
import 'peer_store.dart';
import 'protocol.dart';
import 'transport.dart';
import 'webdav_transport.dart';

/// Default timeout budget of a single WebDAV request, in milliseconds.
///
/// WebDAV talks to a remote third party server instead of a peer on the local
/// network, so it gets a wider budget than [defaultRequestTimeoutMs] (5 s).
const int defaultWebDavTimeoutMs = 15000;

/// Distinguishable failure kinds of a sync channel.
///
/// Every kind is reachable through a dedicated code path; callers switch on it
/// exhaustively (no `default` branch) so a new kind cannot be silently
/// swallowed. The first four mirror the HTTP statuses the plan pins down in
/// §4.11, the last three are local conditions.
enum SyncErrorKind {
  /// HTTP 401 — the server rejected the account or password.
  unauthorized,

  /// HTTP 403 — the account may not write here.
  forbidden,

  /// HTTP 404 — the remote path does not exist.
  notFound,

  /// HTTP 507 — the server is out of storage.
  insufficientStorage,

  /// The request outlived its timeout budget.
  timeout,

  /// The server could not be reached at all (DNS, connection refused, reset).
  unreachable,

  /// The server answered, but not with something this transport understands
  /// (missing capability, malformed body, unexpected status).
  protocol,
}

/// Maps an HTTP status code to its [SyncErrorKind].
///
/// Returns `null` when the status carries no dedicated meaning for the caller;
/// callers then report [SyncErrorKind.protocol] so nothing is swallowed.
SyncErrorKind? syncErrorKindForStatus(int statusCode) {
  switch (statusCode) {
    case 401:
      return SyncErrorKind.unauthorized;
    case 403:
      return SyncErrorKind.forbidden;
    case 404:
      return SyncErrorKind.notFound;
    case 507:
      return SyncErrorKind.insufficientStorage;
  }
  return null;
}

/// User facing text for [kind], one case per kind (B69 `syncPairErrorText`
/// style: exhaustive, no `default`).
String syncChannelErrorText(SyncErrorKind kind) {
  switch (kind) {
    case SyncErrorKind.unauthorized:
      return '账号或口令不对';
    case SyncErrorKind.forbidden:
      return '这个账号没有写权限';
    case SyncErrorKind.notFound:
      return '服务器上没有这个目录';
    case SyncErrorKind.insufficientStorage:
      return '服务器空间不够';
    case SyncErrorKind.timeout:
      return '服务器响应太慢';
    case SyncErrorKind.unreachable:
      return '连不上服务器';
    case SyncErrorKind.protocol:
      return '服务器返回了无法识别的响应';
  }
}

/// A channel failure that callers can tell apart by [kind].
class SyncChannelException implements Exception {
  /// Creates a channel failure.
  SyncChannelException(
    this.kind,
    this.message, {
    this.statusCode,
    this.uri,
    this.cause,
  });

  /// Which distinguishable failure happened.
  final SyncErrorKind kind;

  /// Diagnostic description of the failure.
  final String message;

  /// HTTP status of the offending reply, when one was received.
  final int? statusCode;

  /// Remote resource the failure belongs to, when known.
  final Uri? uri;

  /// Optional underlying error, kept for diagnosis.
  final Object? cause;

  /// User facing text for [kind].
  String get userText => syncChannelErrorText(kind);

  @override
  String toString() {
    final StringBuffer buffer = StringBuffer('SyncChannelException(')
      ..write(kind.name)
      ..write('): ')
      ..write(message);
    final int? status = statusCode;
    if (status != null) {
      buffer
        ..write(' [HTTP ')
        ..write(status)
        ..write(']');
    }
    final Uri? target = uri;
    if (target != null) {
      buffer
        ..write(' ')
        ..write(target);
    }
    return buffer.toString();
  }
}

/// Synchronisation transport abstraction: the common interface of the LAN and
/// WebDAV carriers.
///
/// Signatures mirror the existing [SyncClient] verbatim, except that the
/// endpoint (host/port for LAN, root URL for WebDAV) is held by the concrete
/// implementation instead of being passed per call. Nothing here changes the
/// behaviour of [SyncClient] / [SyncServer]; those keep serving the LAN channel
/// unchanged.
abstract class SyncTransport {
  /// Channel identifier persisted to `sync_peer.transport` (`'lan'` |
  /// `'webdav'`).
  String get transportId;

  /// Probes reachability of the endpoint and checks the protocol version.
  Future<HelloResult> hello();

  /// Establishes (or reuses) the pairing relationship with [peerMachineCode].
  Future<PairResult> pair({
    required String peerMachineCode,
    required String password,
  });

  /// Bidirectional incremental sync: pulls the peer's ops, pushes [ops].
  Future<SyncResult> sync({
    required SyncCursor cursor,
    required List<SyncOp> ops,
  });
}

/// LAN carrier: the existing [SyncClient] behaviour behind [SyncTransport].
///
/// A thin wrapper on purpose — nothing about the LAN channel changes. Host and
/// port come from the peer row (`lastHost` / `lastPort`) and the session key
/// from `sync_peer.secret_hash`, so the engine speaks one interface on both
/// channels.
class LanSyncTransport implements SyncTransport {
  /// Creates a LAN transport for [peer].
  ///
  /// [deviceId] is this device's id; it travels inside the sealed body so the
  /// peer can look up the matching `sync_peer` row. [sessionKey] may be handed
  /// in when the caller already derived it; `null` derives it lazily from
  /// [peer].
  LanSyncTransport({
    required this.peer,
    required this.deviceId,
    this.sessionKey,
    SyncClient? client,
  }) : _client = client ?? SyncClient();

  /// Peer row this transport talks to.
  final SyncPeerRow peer;

  /// This device's identifier.
  final String deviceId;

  /// Session key handed in by the caller; `null` derives it from [peer].
  ///
  /// Key material: never log it and never put it in an error message.
  final Uint8List? sessionKey;
  final SyncClient _client;

  @override
  String get transportId => 'lan';

  Future<Uint8List> _key() async => sessionKey ?? await sessionKeyFromPeer(peer);

  @override
  Future<HelloResult> hello() => _client.hello(peer.lastHost, peer.lastPort);

  @override
  Future<PairResult> pair({
    required String peerMachineCode,
    required String password,
  }) {
    return _client.pair(
      host: peer.lastHost,
      port: peer.lastPort,
      machineCode: peerMachineCode,
      password: password,
      deviceId: deviceId,
    );
  }

  @override
  Future<SyncResult> sync({
    required SyncCursor cursor,
    required List<SyncOp> ops,
  }) async {
    return _client.sync(
      host: peer.lastHost,
      port: peer.lastPort,
      sessionKey: await _key(),
      cursor: cursor,
      ops: ops,
      deviceId: deviceId.isEmpty ? null : deviceId,
    );
  }
}

/// The one place where the sync channel is branched on.
///
/// `'lan'` yields a [LanSyncTransport] over the peer's `lastHost` / `lastPort`;
/// `'webdav'` yields a [WebDavTransport] over the peer's `endpoint`, with the
/// account password asked for through [webDavCredentials] (never read from the
/// database here). Any other value throws a [SyncChannelException] with
/// [SyncErrorKind.protocol] — an unknown channel never silently falls back to
/// LAN.
///
/// [localDeviceId], [localMachineCode] and [sessionKey] describe *this* device
/// and are not part of the peer row; the engine resolves them first so this
/// function can stay synchronous. [lanClient] lets the engine reuse the
/// [SyncClient] it was constructed with, so an injected client keeps driving
/// the LAN channel exactly as before.
SyncTransport createSyncTransport(
  SyncPeerRow peer, {
  WebDavCredentialProvider? webDavCredentials,
  String localDeviceId = '',
  String localMachineCode = '',
  Uint8List? sessionKey,
  SyncClient? lanClient,
}) {
  switch (peer.transport) {
    case 'lan':
      return LanSyncTransport(
        peer: peer,
        deviceId: localDeviceId,
        sessionKey: sessionKey,
        client: lanClient,
      );
    case 'webdav':
      if (peer.endpoint.isEmpty) {
        throw SyncChannelException(
          SyncErrorKind.protocol,
          'peer "${peer.id}" has no WebDAV endpoint; pair over WebDAV first',
        );
      }
      final Uint8List? key = sessionKey;
      if (key == null) {
        throw SyncChannelException(
          SyncErrorKind.protocol,
          'no session key resolved for WebDAV peer "${peer.id}"',
        );
      }
      return WebDavTransport(
        rootUri: Uri.parse(peer.endpoint),
        deviceId: localDeviceId,
        machineCode: localMachineCode,
        peerMachineCode: peer.machineCode,
        sessionKey: key,
        credentials: webDavCredentials,
      );
  }
  throw SyncChannelException(
    SyncErrorKind.protocol,
    'unknown sync transport "${peer.transport}" for peer "${peer.id}"; '
    'expected "lan" or "webdav"',
  );
}

/// Builds the transport for one peer.
///
/// Injected into [SyncEngine] so tests can replace the carrier without touching
/// the engine; the production default is [createSyncTransport].
typedef SyncTransportFactory = SyncTransport Function(SyncPeerRow peer);