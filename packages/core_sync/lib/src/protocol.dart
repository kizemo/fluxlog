// Wire protocol constants and payload types for FluxLog LAN sync.
//
// Every payload is plain JSON (UTF-8). Field names are part of the wire
// contract and are intentionally short (`v`, `nonce`, ...) so that they stay
// stable across versions.
library;

/// Version of the wire protocol implemented by this package.
///
/// A peer MUST reject any payload whose `v` differs from this value with
/// [SyncErrorCodes.badVersion].
const int protocolVersion = 1;

/// Local alias so constructor defaults are not shadowed by the field of the
/// same name.
const int _defaultProtocolVersion = protocolVersion;

/// Default UDP port used by LAN discovery broadcasts.
const int defaultDiscoveryPort = 41337;

/// Default TCP port used by the sync HTTP server.
const int defaultHttpPort = 41338;

/// HTTP path of the liveness / handshake endpoint (`GET`).
const String helloPath = '/fluxlog/hello';

/// HTTP path of the pairing endpoint (`POST`).
const String pairPath = '/fluxlog/pair';

/// HTTP path of the incremental sync endpoint (`POST`).
const String syncPath = '/fluxlog/sync';

/// Request header carrying the anti-replay nonce (32 lowercase hex chars).
const String nonceHeader = 'X-Fluxlog-Nonce';

/// Request header carrying the HMAC-SHA256 signature of the request body.
const String signatureHeader = 'X-Fluxlog-Sig';

/// Reason codes exchanged in [PairResponse.error] and [SyncResponse.error].
abstract final class SyncErrorCodes {
  /// The peer's machine code does not match the announced one.
  static const String badMachineCode = 'bad_machine_code';

  /// The pairing password was empty or did not match.
  static const String badPassword = 'bad_password';

  /// Payload carried an unsupported [protocolVersion].
  static const String badVersion = 'bad_version';

  /// Body signature was missing, malformed or wrong, or the body could not be
  /// authenticated / decrypted.
  static const String badSignature = 'bad_signature';

  /// The anti-replay nonce was already used by this server.
  static const String replayNonce = 'replay_nonce';

  /// The request body was not valid JSON for the target endpoint.
  static const String badRequest = 'bad_request';

  /// The server handler failed while applying the batch.
  static const String internalError = 'internal_error';
}

/// Removes presentation characters (dashes, spaces) and upper-cases a machine
/// code so that two spellings of the same code compare equal.
String normalizeMachineCode(String value) {
  return value.toUpperCase().replaceAll(_machineCodeSeparators, '');
}

final RegExp _machineCodeSeparators = RegExp('[^A-Z0-9]');

/// Whether [value] is a well-formed machine code (`XXXX-XXXX-XXXX-XXXX`).
bool isValidMachineCode(String value) {
  return normalizeMachineCode(value).length == 16;
}

/// UDP discovery probe sent to the broadcast address.
class DiscoveryRequest {
  /// Creates a discovery probe.
  DiscoveryRequest({this.v = _defaultProtocolVersion, required this.nonce});

  /// Reads a probe from decoded JSON.
  factory DiscoveryRequest.fromJson(Map<String, Object?> json) {
    return DiscoveryRequest(
      v: _asInt(json['v']),
      nonce: _asString(json['nonce']),
    );
  }

  /// Protocol version of the sender.
  final int v;

  /// Random hex nonce, used only to make every probe distinguishable.
  final String nonce;

  /// Serializes this probe to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{'v': v, 'nonce': nonce};
  }
}

/// UDP discovery reply sent back (unicast) to the probing peer.
class DiscoveryResponse {
  /// Creates a discovery reply.
  DiscoveryResponse({
    this.v = _defaultProtocolVersion,
    required this.deviceId,
    required this.machineCode,
    required this.displayName,
    required this.httpPort,
    this.protocolVersion = _defaultProtocolVersion,
  });

  /// Reads a reply from decoded JSON.
  factory DiscoveryResponse.fromJson(Map<String, Object?> json) {
    return DiscoveryResponse(
      v: _asInt(json['v']),
      deviceId: _asString(json['deviceId']),
      machineCode: _asString(json['machineCode']),
      displayName: _asString(json['displayName']),
      httpPort: _asInt(json['httpPort']),
      protocolVersion: _asInt(json['protocolVersion']),
    );
  }

  /// Protocol version of the responder.
  final int v;

  /// Stable device identifier of the responder.
  final String deviceId;

  /// Stable machine code of the responder.
  final String machineCode;

  /// Human readable device name.
  final String displayName;

  /// TCP port the responder's sync server listens on.
  final int httpPort;

  /// Sync protocol version implemented by the responder.
  final int protocolVersion;

  /// Serializes this reply to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': v,
      'deviceId': deviceId,
      'machineCode': machineCode,
      'displayName': displayName,
      'httpPort': httpPort,
      'protocolVersion': protocolVersion,
    };
  }
}

/// Body of `POST /fluxlog/pair`.
///
/// The password appears in clear text exactly once on the wire: it is protected
/// by the derived session key from that point on. Never log this object.
class PairRequest {
  /// Creates a pairing request.
  PairRequest({
    this.v = _defaultProtocolVersion,
    required this.machineCode,
    required this.password,
    required this.deviceId,
    required this.displayName,
    required this.nonce,
  });

  /// Reads a pairing request from decoded JSON.
  factory PairRequest.fromJson(Map<String, Object?> json) {
    return PairRequest(
      v: _asInt(json['v']),
      machineCode: _asString(json['machineCode']),
      password: _asString(json['password']),
      deviceId: _asString(json['deviceId']),
      displayName: _asString(json['displayName']),
      nonce: _asString(json['nonce']),
    );
  }

  /// Protocol version of the sender.
  final int v;

  /// Machine code of the *target* device that must match.
  final String machineCode;

  /// Pairing password (clear text, single use).
  final String password;

  /// Stable device identifier of the caller.
  final String deviceId;

  /// Human readable name of the caller.
  final String displayName;

  /// Random hex nonce.
  final String nonce;

  /// Serializes this request to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': v,
      'machineCode': machineCode,
      'password': password,
      'deviceId': deviceId,
      'displayName': displayName,
      'nonce': nonce,
    };
  }
}

/// Reply of `POST /fluxlog/pair`.
class PairResponse {
  /// Creates a successful pairing reply.
  PairResponse.ok({
    required this.deviceId,
    required this.machineCode,
    required this.salt,
    this.protocolVersion = _defaultProtocolVersion,
    this.webdav,
  })  : ok = true,
        error = null;

  /// Creates a failed pairing reply carrying [error].
  PairResponse.failure(String this.error)
      : ok = false,
        deviceId = null,
        machineCode = null,
        salt = null,
        protocolVersion = _defaultProtocolVersion,
        webdav = null;

  /// Reads a pairing reply from decoded JSON.
  factory PairResponse.fromJson(Map<String, Object?> json) {
    return PairResponse._(
      ok: json['ok'] == true,
      deviceId: json['deviceId'] as String?,
      machineCode: json['machineCode'] as String?,
      salt: json['salt'] as String?,
      protocolVersion: json['protocolVersion'] as int?,
      error: json['error'] as String?,
      webdav: _asMap(json['webdav']),
    );
  }

  const PairResponse._({
    required this.ok,
    this.deviceId,
    this.machineCode,
    this.salt,
    this.protocolVersion,
    this.error,
    this.webdav,
  });

  /// Whether pairing succeeded.
  final bool ok;

  /// Device identifier of the accepting server.
  final String? deviceId;

  /// Machine code of the accepting server.
  final String? machineCode;

  /// Base64 salt the caller must feed into the key derivation.
  final String? salt;

  /// Sync protocol version implemented by the server.
  final int? protocolVersion;

  /// Reason code when [ok] is `false`.
  final String? error;

  /// Sealed WebDAV seed of the accepting device, when it has one.
  ///
  /// The object is an AES-256-GCM payload sealed with the session key both
  /// sides derive from `salt`, so the plain text never crosses the wire.
  /// Absent (`null`) simply means "the peer has no WebDAV configuration" —
  /// older builds never set it and must keep pairing successfully.
  final Map<String, Object?>? webdav;

  /// Serializes this reply to its wire form (omits absent fields).
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'ok': ok,
      if (deviceId != null) 'deviceId': deviceId,
      if (machineCode != null) 'machineCode': machineCode,
      if (salt != null) 'salt': salt,
      if (protocolVersion != null) 'protocolVersion': protocolVersion,
      if (error != null) 'error': error,
      if (webdav != null) 'webdav': webdav,
    };
  }
}

/// Body of the post-pairing seed delivery sub-request.
///
/// It is posted to [pairPath] **after** a successful pairing, with no
/// `password` key: the only thing that authenticates it is whether
/// [webdav] can be opened with the session key that pairing just established.
/// A body of this shape is therefore never a plain-text channel.
class PairSeedDelivery {
  /// Creates a delivery body.
  const PairSeedDelivery({
    required this.deviceId,
    required this.nonce,
    required this.machineCode,
    required this.webdav,
  });

  /// Protocol version of the sender.
  static const int version = _defaultProtocolVersion;

  /// Stable device identifier of the caller.
  final String deviceId;

  /// Random hex nonce, kept for symmetry with [PairRequest].
  final String nonce;

  /// Machine code of the receiving device.
  ///
  /// The server validates it before anything else, exactly like [PairRequest];
  /// omitting it would make every delivery fail the machine-code gate.
  final String machineCode;

  /// Sealed [WebDavSeed] payload.
  final Map<String, Object?> webdav;

  /// Serializes this body to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'deviceId': deviceId,
      'nonce': nonce,
      'machineCode': machineCode,
      'webdav': webdav,
    };
  }
}

/// Total-order cursor used for incremental sync.
///
/// [lamport] is the cross-device logical clock; [deviceId] breaks ties by
/// lexicographic order.
class SyncCursor {
  /// Creates a cursor.
  const SyncCursor({required this.lamport, required this.deviceId});

  /// Reads a cursor from decoded JSON.
  factory SyncCursor.fromJson(Map<String, Object?> json) {
    return SyncCursor(
      lamport: _asInt(json['lamport']),
      deviceId: _asString(json['deviceId']),
    );
  }

  /// Zero cursor, meaning "nothing has been seen yet".
  static const SyncCursor empty = SyncCursor(lamport: 0, deviceId: '');

  /// Logical clock component.
  final int lamport;

  /// Device identifier component (ordering tie-breaker).
  final String deviceId;

  /// Serializes this cursor to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{'lamport': lamport, 'deviceId': deviceId};
  }

  @override
  String toString() {
    return 'SyncCursor(lamport: $lamport, deviceId: "$deviceId")';
  }
}

/// One oplog entry carried by a sync batch.
class SyncOp {
  /// Creates an oplog entry.
  SyncOp({
    required this.entityTable,
    required this.entityId,
    required this.op,
    this.payload = const <String, Object?>{},
    required this.lamport,
    required this.deviceId,
    required this.createdAt,
  });

  /// Reads an oplog entry from decoded JSON.
  factory SyncOp.fromJson(Map<String, Object?> json) {
    return SyncOp(
      entityTable: _asString(json['entityTable']),
      entityId: _asString(json['entityId']),
      op: _asString(json['op']),
      payload: _asStringMap(json['payload']),
      lamport: _asInt(json['lamport']),
      deviceId: _asString(json['deviceId']),
      createdAt: _asInt(json['createdAt']),
    );
  }

  /// Table the entry belongs to (one of the synced tables).
  final String entityTable;

  /// Row identifier inside [entityTable].
  final String entityId;

  /// `upsert` or `delete`.
  final String op;

  /// Field level diff (or `{"deleted_at": ms}` for deletes).
  final Map<String, Object?> payload;

  /// Logical clock of the writing device.
  final int lamport;

  /// Device that produced the entry.
  final String deviceId;

  /// Unix milliseconds of the write.
  final int createdAt;

  /// Serializes this entry to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'entityTable': entityTable,
      'entityId': entityId,
      'op': op,
      'payload': payload,
      'lamport': lamport,
      'deviceId': deviceId,
      'createdAt': createdAt,
    };
  }
}

/// Plaintext body of `POST /fluxlog/sync` (sealed before transmission).
class SyncRequest {
  /// Creates a sync request.
  SyncRequest({
    this.v = _defaultProtocolVersion,
    required this.cursor,
    this.ops = const <SyncOp>[],
  });

  /// Reads a sync request from decoded JSON.
  factory SyncRequest.fromJson(Map<String, Object?> json) {
    final Object? rawOps = json['ops'];
    final List<SyncOp> ops = rawOps is List
        ? rawOps
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> entry) {
                return SyncOp.fromJson(
                  entry.map(
                    (Object? key, Object? value) =>
                        MapEntry<String, Object?>(key.toString(), value),
                  ),
                );
              })
              .toList(growable: false)
        : const <SyncOp>[];
    return SyncRequest(
      v: _asInt(json['v']),
      cursor: SyncCursor.fromJson(_asStringMap(json['cursor'])),
      ops: ops,
    );
  }

  /// Protocol version of the sender.
  final int v;

  /// Cursor of what the sender already holds from this peer.
  final SyncCursor cursor;

  /// Entries the sender wants to push.
  final List<SyncOp> ops;

  /// Serializes this request to its plaintext wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': v,
      'cursor': cursor.toJson(),
      'ops': ops.map((SyncOp op) => op.toJson()).toList(growable: false),
    };
  }
}

/// Reply of `POST /fluxlog/sync`.
class SyncResponse {
  /// Creates a sync reply.
  SyncResponse({
    this.v = _defaultProtocolVersion,
    this.ok = true,
    required this.cursor,
    this.applied = 0,
    this.conflicts = 0,
    this.ops = const <SyncOp>[],
    this.error,
  });

  /// Creates a failed sync reply carrying [error].
  SyncResponse.failure(String this.error)
      : v = protocolVersion,
        ok = false,
        cursor = SyncCursor.empty,
        applied = 0,
        conflicts = 0,
        ops = const <SyncOp>[];

  /// Reads a sync reply from decoded JSON.
  factory SyncResponse.fromJson(Map<String, Object?> json) {
    final Object? rawOps = json['ops'];
    final List<SyncOp> ops = rawOps is List
        ? rawOps
              .whereType<Map<Object?, Object?>>()
              .map((Map<Object?, Object?> entry) {
                return SyncOp.fromJson(
                  entry.map(
                    (Object? key, Object? value) =>
                        MapEntry<String, Object?>(key.toString(), value),
                  ),
                );
              })
              .toList(growable: false)
        : const <SyncOp>[];
    return SyncResponse(
      v: _asInt(json['v']),
      ok: json['ok'] == true,
      cursor: SyncCursor.fromJson(_asStringMap(json['cursor'])),
      applied: _asInt(json['applied']),
      conflicts: _asInt(json['conflicts']),
      ops: ops,
      error: json['error'] as String?,
    );
  }

  /// Protocol version of the server.
  final int v;

  /// Whether the batch was applied.
  final bool ok;

  /// Cursor the server has reached for this peer.
  final SyncCursor cursor;

  /// Number of entries applied.
  final int applied;

  /// Number of entries that landed in the conflict box.
  final int conflicts;

  /// Entries the server wants to push back.
  final List<SyncOp> ops;

  /// Reason code when [ok] is `false`.
  final String? error;

  /// Serializes this reply to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': v,
      'ok': ok,
      'cursor': cursor.toJson(),
      'applied': applied,
      'conflicts': conflicts,
      'ops': ops.map((SyncOp op) => op.toJson()).toList(growable: false),
      if (error != null) 'error': error,
    };
  }
}

/// Reply of `GET /fluxlog/hello`.
class HelloResponse {
  /// Creates a hello reply.
  HelloResponse({
    this.v = _defaultProtocolVersion,
    this.ok = true,
    required this.deviceId,
    required this.machineCode,
    this.protocolVersion = _defaultProtocolVersion,
  });

  /// Reads a hello reply from decoded JSON.
  factory HelloResponse.fromJson(Map<String, Object?> json) {
    return HelloResponse(
      v: _asInt(json['v']),
      ok: json['ok'] == true,
      deviceId: _asString(json['deviceId']),
      machineCode: _asString(json['machineCode']),
      protocolVersion: _asInt(json['protocolVersion']),
    );
  }

  /// Protocol version of the server.
  final int v;

  /// Whether the server is alive and accepts this protocol version.
  final bool ok;

  /// Device identifier of the server.
  final String deviceId;

  /// Machine code of the server.
  final String machineCode;

  /// Sync protocol version implemented by the server.
  final int protocolVersion;

  /// Serializes this reply to its wire form.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': v,
      'ok': ok,
      'deviceId': deviceId,
      'machineCode': machineCode,
      'protocolVersion': protocolVersion,
    };
  }
}

int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return 0;
}

String _asString(Object? value) {
  if (value is String) {
    return value;
  }
  return '';
}

Map<String, Object?>? _asMap(Object? value) {
  if (value is! Map) {
    return null;
  }
  return value.map(
    (Object? key, Object? entry) =>
        MapEntry<String, Object?>(key.toString(), entry),
  );
}

Map<String, Object?> _asStringMap(Object? value) {
  if (value is Map) {
    return value.map(
      (Object? key, Object? item) =>
          MapEntry<String, Object?>(key.toString(), item),
    );
  }
  return <String, Object?>{};
}