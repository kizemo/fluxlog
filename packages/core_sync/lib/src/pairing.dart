import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:crypto/crypto.dart' as hashes;
import 'package:drift/drift.dart';

import 'crypto.dart';
import 'peer_store.dart';
import 'protocol.dart';
import 'transport.dart';
import 'transport_base.dart';
import 'webdav_seed.dart';
import 'webdav_transport.dart';

/// `sync_state` key holding this device's pairing salt (base64).
///
/// The value is a local secret: it never leaves the device except in a pairing
/// reply, and it is never written to a synced table.
const String pairSaltStateKey = 'sync_pair_salt';

/// `sync_state` key holding this device's derived session key (base64).
///
/// This is a derived key, not a password hash: continuous association needs the
/// key itself to keep signing HMACs after a restart.
const String pairKeyStateKey = 'sync_pair_key';

/// Domain separator of the deterministic WebDAV pairing salt.
const String webDavPairSaltPrefix = 'fluxlog-pair-v1|';

/// Label hashed with the derived key to publish a public `keyCheck`.
const String webDavPairCheckLabel = 'fluxlog-pair-check';

/// Derives the deterministic WebDAV pairing salt from two machine codes.
///
/// The shared directory has no natural initiator, so both ends must compute the
/// same salt without coordination: `sha256` over the prefix plus the two
/// normalized machine codes in ascending order, truncated to [keySaltLength]
/// bytes. Swapping the arguments yields byte-identical output.
Uint8List webDavPairSalt(String machineCodeA, String machineCodeB) {
  final String left = normalizeMachineCode(machineCodeA);
  final String right = normalizeMachineCode(machineCodeB);
  final bool ascending = left.compareTo(right) <= 0;
  final String first = ascending ? left : right;
  final String second = ascending ? right : left;
  final hashes.Digest digest =
      hashes.sha256.convert(utf8.encode('$webDavPairSaltPrefix$first|$second'));
  return Uint8List.fromList(
    digest.bytes.take(keySaltLength).toList(growable: false),
  );
}

/// Derives the WebDAV pairing session key from [password] and [salt].
Future<Uint8List> webDavPairKey(String password, Uint8List salt) {
  return deriveKey(password, salt);
}

/// Public proof that two ends derived the same key from the same password.
///
/// `HMAC-SHA256(key, "fluxlog-pair-check")` as lower-case hex. It is safe to
/// publish: without the key it cannot be forged, and it does not reveal it.
Future<String> webDavPairKeyCheck(Uint8List key) {
  return signBody(key, utf8.encode(webDavPairCheckLabel));
}

/// Raised when pairing fails or stored credentials cannot be used.
///
/// [code] is one of the [SyncErrorCodes] values so callers can map it to a
/// message without matching on strings.
class PairingException implements Exception {
  /// Creates a pairing exception.
  PairingException(this.code, this.message);

  /// Machine readable reason, from [SyncErrorCodes].
  final String code;

  /// Human readable explanation. Never contains the password or the key.
  final String message;

  @override
  String toString() => 'PairingException($code): $message';
}

/// Result of a successful pairing.
class PairOutcome {
  /// Creates a pairing outcome.
  const PairOutcome({required this.peer, required this.sessionKey});

  /// Peer row as stored locally.
  final SyncPeerRow peer;

  /// Derived session key shared with [peer]. Never log this value.
  final Uint8List sessionKey;
}

/// This device's own pairing credential, as kept in `sync_state`.
class SyncLocalCredential {
  /// Creates a credential snapshot.
  const SyncLocalCredential({
    required this.saltBase64,
    required this.sessionKey,
  });

  /// Base64 salt peers derive their session key from.
  final String saltBase64;

  /// Derived session key. Never log this value.
  final Uint8List sessionKey;
}

/// 扫码配对带来的对端凭据快照。
///
/// [sessionKeyBase64] 是**共享会话密钥**（32 字节的 base64），不是口令哈希：
/// 局域网通道里双方共用同一把对称密钥（`secretHash` 存的就是它）。
/// 口令明文**永不**出现在这个对象里。
class PeerCredential {
  /// Creates a credential snapshot.
  const PeerCredential({
    required this.peerDeviceId,
    required this.peerMachineCode,
    required this.peerDisplayName,
    required this.host,
    required this.port,
    required this.sessionKeyBase64,
    required this.saltBase64,
  });

  /// 对端 device id（落库为 `sync_peer.id`）。
  final String peerDeviceId;

  /// 对端机器码（与 `transport` 一起构成唯一键的一半）。
  final String peerMachineCode;

  /// 对端显示名；空串 = 未命名。
  final String peerDisplayName;

  /// 对端 HTTP 服务地址。
  final String host;

  /// 对端 HTTP 服务端口（1..65535）。
  final int port;

  /// Base64 的 32 字节会话密钥；落库为 `sync_peer.secret_hash`。
  final String sessionKeyBase64;

  /// Base64 的配对 salt；落库为 `sync_peer.secret_salt`。
  final String saltBase64;

  /// 只报身份与地址，**绝不**带出 [sessionKeyBase64] / [saltBase64]。
  ///
  /// 会话密钥等价长期凭据：一旦随异常或日志打印出去就等于泄露。
  @override
  String toString() =>
      'PeerCredential(peer: "$peerDeviceId", at: "$host:$port")';
}

/// Restores the session key stored for [peer].
///
/// `sync_peer.secret_hash` holds the base64 of the derived key, so a restart
/// can keep signing without ever asking the user for the password again.
Future<Uint8List> sessionKeyFromPeer(SyncPeerRow peer) async {
  final String encoded = peer.secretHash;
  if (encoded.isEmpty) {
    throw PairingException(
      SyncErrorCodes.badSignature,
      'no stored session key for peer "${peer.id}"; pair again',
    );
  }
  Uint8List key;
  try {
    key = base64Decode(encoded);
  } on FormatException {
    throw PairingException(
      SyncErrorCodes.badSignature,
      'stored session key for peer "${peer.id}" is not base64',
    );
  }
  if (key.length != sessionKeyLength) {
    throw PairingException(
      SyncErrorCodes.badSignature,
      'stored session key for peer "${peer.id}" has the wrong length',
    );
  }
  return key;
}

/// Pairs with a peer and keeps this device's own serving credential.
///
/// The clear-text password is only ever a function argument: it is used for one
/// PBKDF2 derivation and then discarded. Nothing in this class writes it to the
/// database, a log line or an exception message.
class PairingService {
  /// Creates the service.
  PairingService({
    required this.db,
    required this.oplogWriter,
    PeerStore? peerStore,
    SyncClient? client,
  })  : _injectedPeerStore = peerStore,
        _client = client ?? SyncClient();

  /// Database holding `sync_peer` and `sync_state`.
  final FluxLogDatabase db;

  /// Writer used to group local writes and to resolve this device's id.
  final OplogWriter oplogWriter;

  final PeerStore? _injectedPeerStore;
  final SyncClient _client;

  /// Store used for `sync_peer`; built on demand when not injected.
  late final PeerStore peerStore =
      _injectedPeerStore ?? PeerStore(db, oplogWriter: oplogWriter);

  /// Pairs with the peer at `host:port` and stores the resulting credentials.
  ///
  /// Nothing is written when the peer rejects the password, answers with a
  /// different machine code than the one asked for, or the request fails.
  ///
  /// [transport] defaults to `'lan'`, so every pre-existing caller keeps its
  /// exact behaviour; WebDAV pairing goes through [pairOverWebDav] instead.
  ///
  /// [webDavSeed] / [webDavSeedSink] 是配对期的 WebDAV 配置交换口，都是可选
  /// 的：不传时行为与之前逐字一致。
  ///   * [webDavSeedSink] 收到对端回传的配置，**且只在本地为空时**写入；
  ///   * [webDavSeed] 是本地配置，配对成功后用会话密钥加密投递给对端，投递
  ///     失败只丢增益，不回滚已经成立的配对。
  Future<PairOutcome> pairWithPeer({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String displayName,
    String transport = 'lan',
    WebDavSeed? webDavSeed,
    WebDavSeedSink? webDavSeedSink,
  }) async {
    final String localDeviceId = await oplogWriter.resolveDeviceId();
    final PairResult result = await _client.pair(
      host: host,
      port: port,
      machineCode: machineCode,
      password: password,
      deviceId: localDeviceId,
      displayName: displayName,
    );
    if (!result.ok) {
      throw PairingException(
        result.error ?? SyncErrorCodes.badRequest,
        'peer at $host:$port rejected pairing',
      );
    }
    final String echoedCode = normalizeMachineCode(result.machineCode ?? '');
    final String wantedCode = normalizeMachineCode(machineCode);
    if (echoedCode.isEmpty ||
        !constantTimeEquals(echoedCode, wantedCode)) {
      throw PairingException(
        SyncErrorCodes.badMachineCode,
        'peer answered with machine code "$echoedCode", '
        'expected "$wantedCode"',
      );
    }
    final String peerId = result.deviceId ?? '';
    if (peerId.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'peer at $host:$port did not report its device id',
      );
    }
    if (peerId == localDeviceId) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'refusing to pair device "$localDeviceId" with itself',
      );
    }
    final String? salt = result.salt;
    final Uint8List? sessionKey = result.sessionKey;
    if (salt == null || salt.isEmpty || sessionKey == null) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'peer at $host:$port did not return usable credentials',
      );
    }

    final int now = nowMillis();
    final SyncPeerRow row = SyncPeerRow(
      id: peerId,
      displayName: displayName,
      machineCode: result.machineCode ?? machineCode,
      secretHash: base64Encode(sessionKey),
      secretSalt: salt,
      transport: transport,
      lastHost: host,
      lastPort: port,
      cursorLamport: 0,
      cursorDeviceId: '',
      lastSyncAt: 0,
      createdAt: now,
      updatedAt: now,
      deletedAt: null,
      originDeviceId: localDeviceId,
      rev: 1,
    );
    await peerStore.upsertPeer(row);
    // 收：对端有配置且本端为空时才写，策略只在 applyWebDavSeed 里判。
    await applyWebDavSeed(webDavSeedSink, result.webDavSeed);
    // 送：本端有配置才发，失败静默（旧端会以 badPassword 拒绝这条子请求）。
    final WebDavSeed? outgoing = webDavSeed;
    if (outgoing != null && !outgoing.isEmpty) {
      await _client.deliverWebDavSeed(
        host: host,
        port: port,
        deviceId: localDeviceId,
        machineCode: machineCode,
        sessionKey: sessionKey,
        seed: outgoing,
      );
    }
    return PairOutcome(peer: row, sessionKey: sessionKey);
  }

  /// 免口令落 peer 行（扫码配对用）。
  ///
  /// 与 [pairWithPeer] 的区别：**不发任何网络请求**，也不接触明文口令。
  /// 同一对端重复调用 = 更新同一行（幂等），不是插第二行；已有的拉取游标
  /// （`cursorLamport` / `cursorDeviceId` / `lastSyncAt`）在重复导入时**原样
  /// 保留**，只有新建行才是 0 / '' / 0。
  ///
  /// [credential] 里的会话密钥必须是 base64 的 [sessionKeyLength] 字节：它
  /// 直接落库为 `secret_hash`，长度不对说明二维码被截断或伪造，一律拒绝。
  /// 校验全部在写库之前完成，所以任何一条不满足都**不落库**。
  ///
  /// [transport] 只接受 `'lan'`：WebDAV 通道的凭据来自 [pairOverWebDav]，不走
  /// 这条路。`endpoint` / `remote_user` / `remote_secret` / `remote_secret_salt`
  /// 一概不写，留给 LAN 通道不需要的字段保持默认。
  Future<SyncPeerRow> upsertPeerFromCredential({
    required PeerCredential credential,
    String transport = 'lan',
  }) async {
    if (transport != 'lan') {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'a scanned credential can only create a "lan" peer, not "$transport"',
      );
    }
    final String peerId = credential.peerDeviceId;
    final String host = credential.host;
    final int port = credential.port;
    final String machineCode = credential.peerMachineCode;
    if (peerId.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'a scanned credential needs the peer device id',
      );
    }
    if (host.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'a scanned credential needs the peer host',
      );
    }
    if (port <= 0 || port > 65535) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'port $port is outside 1..65535',
      );
    }
    if (machineCode.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badMachineCode,
        'a scanned credential needs the peer machine code',
      );
    }
    Uint8List sessionKey;
    try {
      sessionKey = base64Decode(credential.sessionKeyBase64);
    } on FormatException {
      throw PairingException(
        SyncErrorCodes.badSignature,
        'the scanned session key is not base64',
      );
    }
    if (sessionKey.length != sessionKeyLength) {
      throw PairingException(
        SyncErrorCodes.badSignature,
        'the scanned session key must be $sessionKeyLength bytes, '
        'got ${sessionKey.length}',
      );
    }
    final String localDeviceId = await oplogWriter.resolveDeviceId();
    if (peerId == localDeviceId) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'refusing to import device "$localDeviceId" as its own peer',
      );
    }

    // 幂等：同一 peer id 的第二笔调用保住 createdAt、只抬 rev。
    final SyncPeerRow? existing = await peerStore.findById(peerId);
    final int now = nowMillis();
    final SyncPeerRow row = SyncPeerRow(
      id: peerId,
      displayName: credential.peerDisplayName,
      machineCode: machineCode,
      secretHash: credential.sessionKeyBase64,
      secretSalt: credential.saltBase64,
      transport: transport,
      lastHost: host,
      lastPort: port,
      // 重复导入必须保留已有的拉取游标（派工书 §9.1）：复位成 0 会让对端
      // 重拉整段历史。`existing == null` 时下面三个表达式仍是 0 / '' / 0，
      // 与 A6 对新行的口径逐字一致。
      cursorLamport: existing?.cursorLamport ?? 0,
      cursorDeviceId: existing?.cursorDeviceId ?? '',
      lastSyncAt: existing?.lastSyncAt ?? 0,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      originDeviceId: localDeviceId,
      rev: existing == null ? 1 : existing.rev + 1,
    );
    await peerStore.upsertPeer(row);
    return row;
  }

  /// Restores the session key stored for [peer].
  Future<Uint8List> sessionKeyFor(SyncPeerRow peer) => sessionKeyFromPeer(peer);

  /// Pairs over a WebDAV shared directory with a deterministic salt.
  ///
  /// Both ends compute the same salt from their two machine codes, derive the
  /// session key from the shared password, publish only a `keyCheck`
  /// (`HMAC-SHA256(key, "fluxlog-pair-check")`) under their own `pair/` folder,
  /// and then read the other side's file. Equal `keyCheck` values prove both
  /// sides used the same password; nothing secret is ever published.
  ///
  /// The password is only used for one PBKDF2 derivation. It is never written
  /// to the database, a log line or an exception message. The stored peer row
  /// keeps the endpoint and account name only; the password is sealed solely
  /// when a [LocalSecretProtector] is injected into the [peerStore].
  ///
  /// Transport failures are reported as [SyncChannelException] with a
  /// [SyncErrorKind]; a missing peer file and a mismatching `keyCheck` are
  /// reported as [PairingException] so callers can tell them apart.
  Future<PairOutcome> pairOverWebDav({
    required Uri rootUri,
    required String localMachineCode,
    required String peerMachineCode,
    required String password,
    String displayName = '',
    String remoteUser = '',
    String? remotePassword,
    Duration timeout = const Duration(milliseconds: defaultWebDavTimeoutMs),
  }) async {
    if (password.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badPassword,
        'a non-empty password is required to pair over WebDAV',
      );
    }
    final String localCode = normalizeMachineCode(localMachineCode);
    final String peerCode = normalizeMachineCode(peerMachineCode);
    if (!isValidMachineCode(localCode) || !isValidMachineCode(peerCode)) {
      throw PairingException(
        SyncErrorCodes.badMachineCode,
        'both machine codes must have 16 characters',
      );
    }
    // 归一化会剥掉分隔符，`/../../AAAA-AAAA-AAAA-AAAA` 归一后正好 16 位；而下面
    // 真正拼进 WebDAV 路径的是**原文**。所以原文必须逐个通过路径段白名单，
    // 否则 `..` 会把这台设备的目录写到 `fluxlog/v1` 之外。
    if (!isWebDavPathSegment(localMachineCode) ||
        !isWebDavPathSegment(peerMachineCode)) {
      throw PairingException(
        SyncErrorCodes.badMachineCode,
        'machine codes may only contain A-Z a-z 0-9 _ - and be 1-64 chars long',
      );
    }
    if (localCode == peerCode) {
      throw PairingException(
        SyncErrorCodes.badRequest,
        'refusing to pair a machine with itself',
      );
    }

    final Uint8List salt = webDavPairSalt(localCode, peerCode);
    final Uint8List sessionKey = await deriveKey(password, salt);
    final String keyCheck = await webDavPairKeyCheck(sessionKey);

    const String layout = '$webDavAppRoot/$webDavLayoutVersion';
    const String peersPrefix = '$layout/peers';
    final String ownPrefix = '$peersPrefix/$localMachineCode';
    final String peerPrefix = '$peersPrefix/$peerMachineCode';

    final _WebDavPairClient client = _WebDavPairClient(
      rootUri: rootUri,
      user: remoteUser,
      password: remotePassword,
      timeout: timeout,
    );
    try {
      for (final String directory in <String>[
        webDavAppRoot,
        layout,
        peersPrefix,
        ownPrefix,
        '$ownPrefix/pair',
      ]) {
        await client.ensureCollection(directory);
      }

      final int now = nowMillis();
      await client.putJson(
        '$ownPrefix/pair/$peerMachineCode.json',
        utf8.encode(
          jsonEncode(<String, Object?>{
            'salt': base64Encode(salt),
            'keyCheck': keyCheck,
            'displayName': displayName,
            'updatedAt': now,
          }),
        ),
      );

      final Map<String, Object?>? remote = await client.getJson(
        '$peerPrefix/pair/$localMachineCode.json',
      );
      if (remote == null) {
        throw PairingException(
          SyncErrorCodes.badMachineCode,
          '服务器上找不到这台设备',
        );
      }
      final Object? remoteCheck = remote['keyCheck'];
      if (remoteCheck is! String || remoteCheck.isEmpty) {
        throw PairingException(
          SyncErrorCodes.badSignature,
          '对端配对文件缺少 keyCheck',
        );
      }
      if (!constantTimeEquals(remoteCheck.toLowerCase(), keyCheck)) {
        throw PairingException(
          SyncErrorCodes.badPassword,
          '配对口令不一致',
        );
      }

      final Map<String, Object?>? peerDevice = await client.getJson(
        '$peerPrefix/device.json',
      );
      final Object? reportedId = peerDevice?['deviceId'];
      final String peerId = reportedId is String && reportedId.isNotEmpty
          ? reportedId
          : 'webdav:$peerCode';
      final Object? reportedCode = peerDevice?['machineCode'];
      final String storedMachineCode =
          reportedCode is String && reportedCode.isNotEmpty
              ? reportedCode
              : peerMachineCode;
      final String localDeviceId = await oplogWriter.resolveDeviceId();
      if (peerId == localDeviceId) {
        throw PairingException(
          SyncErrorCodes.badRequest,
          'refusing to pair device "$localDeviceId" with itself',
        );
      }

      final String endpoint = rootUri.toString();
      final SyncPeerRow row = SyncPeerRow(
        id: peerId,
        displayName: displayName,
        machineCode: storedMachineCode,
        // 落库与 LAN 路径逐字同形：`secret_hash` 存 base64 的会话密钥，
        // `secret_salt` 存 base64 的确定性配对 salt。少了这两列，引擎的
        // `sessionKeyFromPeer` 只能抛 `badSignature`，配对成功却永远同步不了。
        secretHash: base64Encode(sessionKey),
        secretSalt: base64Encode(salt),
        transport: 'webdav',
        lastHost: '',
        lastPort: 0,
        cursorLamport: 0,
        cursorDeviceId: '',
        lastSyncAt: 0,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
        originDeviceId: localDeviceId,
        rev: 1,
        endpoint: endpoint,
        remoteUser: remoteUser,
      );
      await peerStore.upsertPeer(row);
      await peerStore.saveWebDavCredentials(
        peerId: peerId,
        endpoint: endpoint,
        remoteUser: remoteUser,
        remotePassword: remotePassword,
      );
      return PairOutcome(peer: row, sessionKey: sessionKey);
    } finally {
      client.close();
    }
  }

  /// Loads this device's serving credential, or `null` before the first pair.
  Future<SyncLocalCredential?> loadLocalCredential() async {
    final String? salt = await _readState(pairSaltStateKey);
    final String? key = await _readState(pairKeyStateKey);
    if (salt == null || salt.isEmpty || key == null || key.isEmpty) {
      return null;
    }
    Uint8List decoded;
    try {
      decoded = base64Decode(key);
    } on FormatException {
      return null;
    }
    if (decoded.length != sessionKeyLength) {
      return null;
    }
    return SyncLocalCredential(saltBase64: salt, sessionKey: decoded);
  }

  /// Returns this device's serving credential, creating it on first use.
  ///
  /// The salt is generated once and reused: regenerating it would silently
  /// invalidate every peer that already paired. The clear-text [password] is
  /// never stored — only the key derived from it.
  Future<SyncLocalCredential> ensureLocalCredential({
    required String password,
  }) async {
    if (password.isEmpty) {
      throw PairingException(
        SyncErrorCodes.badPassword,
        'a non-empty password is required to create a pairing credential',
      );
    }
    final SyncLocalCredential? existing = await loadLocalCredential();
    if (existing != null) {
      return existing;
    }
    final String saltBase64 = generateSaltBase64();
    final Uint8List key = await deriveKey(password, base64Decode(saltBase64));
    final String localDeviceId = await oplogWriter.resolveDeviceId();
    final int now = nowMillis();
    await oplogWriter.writeLocal<void>(write: () async {
      await _writeState(
        key: pairSaltStateKey,
        value: saltBase64,
        deviceId: localDeviceId,
        at: now,
      );
      await _writeState(
        key: pairKeyStateKey,
        value: base64Encode(key),
        deviceId: localDeviceId,
        at: now,
      );
    });
    return SyncLocalCredential(saltBase64: saltBase64, sessionKey: key);
  }

  Future<String?> _readState(String key) async {
    final SyncStateData? row = await (db.select(db.syncState)
          ..where((SyncState t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeState({
    required String key,
    required String value,
    required String deviceId,
    required int at,
  }) async {
    final SyncStateData? row = await (db.select(db.syncState)
          ..where((SyncState t) => t.key.equals(key)))
        .getSingleOrNull();
    if (row == null) {
      await db.into(db.syncState).insert(
            SyncStateCompanion.insert(
              id: key,
              key: key,
              value: Value<String>(value),
              createdAt: at,
              updatedAt: at,
              originDeviceId: deviceId,
            ),
          );
      return;
    }
    await (db.update(db.syncState)..where((SyncState t) => t.id.equals(row.id)))
        .write(
      SyncStateCompanion(
        value: Value<String>(value),
        updatedAt: Value<int>(at),
        rev: Value<int>(row.rev + 1),
      ),
    );
  }
}

/// Minimal WebDAV client used only by the pairing handshake.
///
/// Deliberately private and narrow: pairing needs MKCOL / PUT / GET with Basic
/// authentication and the shared [SyncErrorKind] vocabulary. The data channel
/// lives in `webdav_transport.dart` and is not touched here.
class _WebDavPairClient {
  _WebDavPairClient({
    required this.rootUri,
    required this.user,
    required this.password,
    required this.timeout,
  }) {
    _client.connectionTimeout = timeout;
  }

  /// Server root the pairing files live under.
  final Uri rootUri;

  /// Request budget for every single call.
  final Duration timeout;

  /// Account name sent in the `Authorization: Basic` header.
  final String user;

  /// Account password sent in the `Authorization: Basic` header. Never logged.
  final String? password;
  final HttpClient _client = HttpClient();

  /// Releases the underlying HTTP connections.
  void close() {
    _client.close(force: true);
  }

  /// Creates [relative] (and its parents) as a collection.
  ///
  /// A 405 means it already exists, which is the normal case on the second run.
  Future<void> ensureCollection(String relative) async {
    final Uri uri = _uri(relative, asCollection: true);
    final _PairReply reply = await _send('MKCOL', uri);
    switch (reply.status) {
      case 200:
      case 201:
      case 204:
      case 405:
        return;
      case 409:
        throw SyncChannelException(
          SyncErrorKind.protocol,
          '创建目录失败：父目录缺失',
          statusCode: 409,
          uri: uri,
        );
    }
    throw _failure(uri, reply);
  }

  /// Uploads [body] to [relative].
  Future<void> putJson(String relative, List<int> body) async {
    final Uri uri = _uri(relative);
    final _PairReply reply = await _send(
      'PUT',
      uri,
      body: body,
      headers: <String, String>{
        HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      },
    );
    if (reply.status >= 200 && reply.status < 300) {
      return;
    }
    throw _failure(uri, reply);
  }

  /// Reads [relative] as a JSON object, or `null` when it does not exist.
  Future<Map<String, Object?>?> getJson(String relative) async {
    final Uri uri = _uri(relative);
    final _PairReply reply = await _send('GET', uri);
    if (reply.status == 404) {
      return null;
    }
    if (reply.status < 200 || reply.status >= 300) {
      throw _failure(uri, reply);
    }
    if (reply.body.isEmpty) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '服务器返回了空响应',
        statusCode: reply.status,
        uri: uri,
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(reply.body));
    } on FormatException {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '服务器返回的不是 JSON',
        statusCode: reply.status,
        uri: uri,
      );
    }
    if (decoded is Map<String, Object?>) {
      return decoded;
    }
    if (decoded is Map) {
      return decoded.map(
        (Object? key, Object? value) =>
            MapEntry<String, Object?>(key.toString(), value),
      );
    }
    throw SyncChannelException(
      SyncErrorKind.protocol,
      '服务器返回的不是 JSON 对象',
      statusCode: reply.status,
      uri: uri,
    );
  }

  Uri _uri(String relative, {bool asCollection = false}) {
    final String base = rootUri.toString();
    final Uri prefix = base.endsWith('/') ? rootUri : Uri.parse('$base/');
    final String trimmed = relative.trim();
    if (trimmed.isEmpty) {
      return prefix;
    }
    final String encoded = trimmed
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    return prefix.resolve(asCollection ? '$encoded/' : encoded);
  }

  Future<_PairReply> _send(
    String method,
    Uri uri, {
    List<int>? body,
    Map<String, String>? headers,
  }) async {
    try {
      final HttpClientRequest request =
          await _client.openUrl(method, uri).timeout(timeout);
      request.followRedirects = false;
      if (user.isNotEmpty || (password?.isNotEmpty ?? false)) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode('$user:${password ?? ''}'))}',
        );
      }
      headers?.forEach(
        (String name, String value) => request.headers.set(name, value),
      );
      if (body != null) {
        request.headers.contentLength = body.length;
        request.add(body);
      }
      final HttpClientResponse response =
          await request.close().timeout(timeout);
      final List<int> bytes = await response.fold<List<int>>(
        <int>[],
        (List<int> accumulated, List<int> chunk) => accumulated..addAll(chunk),
      ).timeout(timeout);
      return _PairReply(response.statusCode, bytes);
    } on TimeoutException {
      throw SyncChannelException(
        SyncErrorKind.timeout,
        syncChannelErrorText(SyncErrorKind.timeout),
        uri: uri,
      );
    } on IOException {
      throw SyncChannelException(
        SyncErrorKind.unreachable,
        syncChannelErrorText(SyncErrorKind.unreachable),
        uri: uri,
      );
    }
  }

  SyncChannelException _failure(Uri uri, _PairReply reply) {
    final SyncErrorKind kind =
        syncErrorKindForStatus(reply.status) ?? SyncErrorKind.protocol;
    return SyncChannelException(
      kind,
      syncChannelErrorText(kind),
      statusCode: reply.status,
      uri: uri,
    );
  }
}

/// Status and body of one WebDAV reply.
class _PairReply {
  const _PairReply(this.status, this.body);

  /// HTTP status code.
  final int status;

  /// Response body bytes.
  final List<int> body;
}