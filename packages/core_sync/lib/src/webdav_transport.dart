/// WebDAV carrier for the FluxLog sync protocol.
///
/// The protocol body is unchanged: batches are the same seam of
/// [SyncRequest] JSON sealed with AES-256-GCM and the session key derived at
/// pairing time. What changes is only how the bytes travel — they are stored as
/// files on a shared WebDAV folder instead of being posted to a peer's own
/// HTTP server.
///
/// Layout (plan §4.3, verbatim):
///
/// ```text
/// fluxlog/v1/peers/<machineCode>/device.json
/// fluxlog/v1/peers/<machineCode>/pair/<peer>.json
/// fluxlog/v1/peers/<machineCode>/out/<peer>/<seq>.fluxop
/// fluxlog/v1/peers/<machineCode>/in/<peer>/<seq>.fluxop
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'crypto.dart';
import 'protocol.dart';
import 'transport.dart';
import 'transport_base.dart';

/// Application root segment on the WebDAV server.
const String webDavAppRoot = 'fluxlog';

/// Layout version segment; a future layout opens a sibling directory.
const String webDavLayoutVersion = 'v1';

/// Spool version written into `device.json`.
const int webDavSpoolVersion = 1;

/// Suffix of a finished op batch.
const String webDavBatchSuffix = '.fluxop';

/// Suffix of an in-flight upload; readers never treat it as a batch.
const String webDavPartialSuffix = '.part';

/// Width of the zero padded batch sequence, so lexicographic order equals write
/// order.
const int webDavBatchSeqWidth = 6;

/// Maximum number of ops in one batch, aligned with
/// `SyncEngine.collectUnsentOps({limit = 500})`.
const int webDavBatchOpLimit = 500;

/// Maximum sealed size of one batch (4 MiB).
const int webDavBatchByteLimit = 4 * 1024 * 1024;

const String _propfindBody =
    '<?xml version="1.0" encoding="utf-8"?>'
    '<d:propfind xmlns:d="DAV:"><d:prop>'
    '<d:resourcetype/><d:getcontentlength/>'
    '</d:prop></d:propfind>';

final RegExp _responsePattern = RegExp(
  r'<(?:\w+:)?response\b[^>]*>([\s\S]*?)</(?:\w+:)?response>',
  caseSensitive: false,
);
final RegExp _hrefPattern = RegExp(
  r'<(?:\w+:)?href>([\s\S]*?)</(?:\w+:)?href>',
  caseSensitive: false,
);
final RegExp _collectionPattern = RegExp(
  r'<(?:\w+:)?collection\s*/?>',
  caseSensitive: false,
);

/// Whitelist of one machine code, and of every path segment derived from one.
///
/// Machine codes arrive from pairing and from the peer's own `PROPFIND` reply,
/// i.e. from data this device does not control. They name directories below the
/// shared root, so they have to be checked *before* they reach a URI:
/// `normalizeMachineCode` strips the separators, which turns
/// `/../../AAAA-AAAA-AAAA-AAAA` into a value that passes the 16 character test
/// while still escaping the layout.
final RegExp webDavSegmentPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// Whether [value] is a safe single path segment below the WebDAV root.
bool isWebDavPathSegment(String value) =>
    webDavSegmentPattern.hasMatch(value);


/// Transport layer credentials of the WebDAV account.
///
/// This is the *server* account, not the pairing password: the pairing password
/// never leaves the sealed batches and is never handed to this type.
class WebDavCredentials {
  /// Creates a credential pair.
  const WebDavCredentials({required this.user, required this.password});

  /// Account name sent in the `Authorization: Basic` header.
  final String user;

  /// Account password sent in the `Authorization: Basic` header.
  final String password;
}

/// Supplies [WebDavCredentials] on demand.
///
/// The callback shape is the seam for the two credential modes fixed by the
/// plan: stored-then-decrypted (Q2-A) and ask-every-time privacy mode (Q2-B).
/// Persisting and encrypting the secret belongs to W7 / `core_data`; this
/// transport only calls back.
typedef WebDavCredentialProvider = Future<WebDavCredentials?> Function();

/// One entry of a `PROPFIND` multistatus reply.
class _DavEntry {
  const _DavEntry({
    required this.name,
    required this.href,
    required this.isCollection,
  });

  final String name;
  final String href;
  final bool isCollection;
}

/// One HTTP reply of the WebDAV server.
class _DavReply {
  const _DavReply({
    required this.statusCode,
    required this.uri,
    required this.body,
  });

  final int statusCode;
  final Uri uri;
  final List<int> body;
}

/// Outcome of pulling the peer's batches.
class _PullOutcome {
  const _PullOutcome({
    required this.cursor,
    required this.received,
    required this.ops,
    required this.consumedSeq,
    required this.ackCursor,
  });

  /// Progress through the peer's stream: the highest op version consumed.
  final SyncCursor cursor;

  /// Highest [SyncOp] version actually received in this pull.
  ///
  /// This is what gets published in `device.json` for the peer to acknowledge
  /// with: it names ops the peer really handed over, so the peer only clears
  /// what was delivered. [cursor] must not be published for that purpose — it
  /// also carries the batches' ack watermark, which is about this device's
  /// stream, not the peer's.
  final SyncCursor received;
  final List<SyncOp> ops;
  final int consumedSeq;

  /// How far the peer said it had consumed this device's stream.
  ///
  /// Read from each batch's own `cursor` field, which is the sender's pull
  /// watermark embedded at publish time. It is the only valid input for
  /// `markSyncedUpTo`; [cursor] must never be used for that.
  final SyncCursor ackCursor;
}

/// Sync channel that carries the sealed protocol through a shared WebDAV
/// folder.
///
/// The endpoint (root URL) and both identities are held by the instance, just
/// as the LAN client holds host/port, so the [SyncTransport] signatures stay
/// identical to `SyncClient`.
class WebDavTransport implements SyncTransport {
  /// Creates a WebDAV transport.
  ///
  /// [rootUri] is the user configured application root (for example
  /// `https://cloud.example.com/remote.php/dav/files/me/FluxLog/`); the
  /// `fluxlog/v1/...` layout is created below it. [sessionKey] is the key
  /// derived at pairing time and used to seal/unseal batches.
  ///
  /// [credentials] is the transport layer account provider. [timeout] defaults
  /// to the WebDAV specific budget of 15 s ([defaultWebDavTimeoutMs]).
  /// [supportsMoveRename] is a seam for servers without `MOVE`: a 405/501 reply
  /// also flips it off at runtime, and tests can force it to exercise the
  /// degraded path.
  ///
  /// Both machine codes are validated here, before any socket exists: they name
  /// directories below [rootUri], so an unchecked value would let the caller
  /// escape the layout. [rootUri] must not carry inline credentials either —
  /// those would be echoed by [_send] in every URL; use [credentials] instead.
  WebDavTransport({
    required this.rootUri,
    required this.deviceId,
    required this.machineCode,
    required this.peerMachineCode,
    required this.sessionKey,
    this.displayName = '',
    this.timeout = const Duration(milliseconds: defaultWebDavTimeoutMs),
    this.credentials,
    this.supportsMoveRename = true,
  }) {
    if (!isWebDavPathSegment(machineCode)) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '本机机器码不是合法路径段（只允许 A-Z a-z 0-9 _ -，长度 1–64）',
      );
    }
    if (!isWebDavPathSegment(peerMachineCode)) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '对端机器码不是合法路径段（只允许 A-Z a-z 0-9 _ -，长度 1–64）',
      );
    }
    if (rootUri.userInfo.isNotEmpty) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '根地址内嵌了账号口令；请用 credentials 提供凭据，地址里不得带 userInfo',
        uri: rootUri.replace(userInfo: ''),
      );
    }
  }

  /// WebDAV application root the layout is created under.
  final Uri rootUri;

  /// Stable identifier of this device.
  final String deviceId;

  /// Machine code of this device; names this device's own subtree.
  final String machineCode;

  /// Machine code of the peer this transport exchanges batches with.
  final String peerMachineCode;

  /// Session key derived at pairing time, used to seal and unseal batches.
  final Uint8List sessionKey;

  /// Display name published in `device.json`.
  final String displayName;

  /// Budget of a single request, 15 s by default.
  final Duration timeout;

  /// Transport layer account provider; `null` means anonymous access.
  final WebDavCredentialProvider? credentials;

  late final HttpClient _client = HttpClient()
    ..connectionTimeout = timeout;

  /// Whether batch renames use `MOVE`.
  ///
  /// A 405/501 reply flips it off permanently for this instance; readers then
  /// rely on the `.part` suffix filter instead of the rename.
  bool supportsMoveRename;
  bool _closed = false;
  int _lastConsumedSeq = 0;

  /// Credentials resolved once for the current [sync]/[hello] call.
  ///
  /// The provider is a seam for the "ask every time" privacy mode; calling it
  /// per HTTP request would prompt the user dozens of times per sync. The value
  /// is scoped to one call and cleared afterwards, so nothing is cached across
  /// calls.
  WebDavCredentials? _scopedCredentials;
  bool _hasScopedCredentials = false;

  /// Highest in-batch sequence consumed by the most recent [sync].
  ///
  /// Batch files are skipped when their sequence is `<=` the `consumedSeq`
  /// handed to [sync]; the engine persists the returned value next to the
  /// peer row (the `sync_peer.cursorLamport` column already exists for the LAN
  /// channel and is not overloaded here).
  int get lastConsumedSeq => _lastConsumedSeq;

  @override
  String get transportId => 'webdav';

  String get _layoutPrefix => '$webDavAppRoot/$webDavLayoutVersion';
  String get _peersPrefix => '$_layoutPrefix/peers';
  String get _ownPrefix => '$_peersPrefix/$machineCode';

  /// Releases the underlying HTTP connections.
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    _client.close(force: true);
  }

  @override
  Future<HelloResult> hello() {
    return _withCredentialsScope(() async {
      await _ensureOwnTree();
      await _publishDeviceJson();
      return HelloResult(
        ok: true,
        deviceId: deviceId,
        machineCode: machineCode,
        protocolVersion: protocolVersion,
      );
    });
  }

  @override
  Future<PairResult> pair({
    required String peerMachineCode,
    required String password,
  }) async {
    if (!isWebDavPathSegment(peerMachineCode)) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '对端机器码不是合法路径段（只允许 A-Z a-z 0-9 _ -，长度 1–64）',
      );
    }
    throw UnimplementedError(
      'WebDAV 配对（确定性 salt + keyCheck）属 B81-W3 写集；W2 只提供传输层',
    );
  }

  @override
  Future<SyncResult> sync({
    required SyncCursor cursor,
    required List<SyncOp> ops,
    int consumedSeq = 0,
  }) {
    return _withCredentialsScope(() async {
      await _ensureOwnTree();
      final String outDir = '$_ownPrefix/out/$peerMachineCode';
      final String inDir = '$_ownPrefix/in/$peerMachineCode';
      // 对端 out 箱 = 「对端发给我的」的源目录：跨子树**只读**。
      // 绝不对它 MKCOL / PUT / DELETE / MOVE —— 每台设备只写自己的子树。
      final String peerOutDir =
          '$_peersPrefix/$peerMachineCode/out/$machineCode';
      await _ensureCollection(outDir);
      await _ensureCollection(inDir);
      await _pushBatches(outDir, cursor, ops);
      // 先把对端 out 箱里的批次复制进自己的 in 箱，再从自己的 in 箱解密封。
      await _collectPeerOutBatches(peerOutDir, inDir);
      final _PullOutcome pulled = await _pullBatches(inDir, cursor, consumedSeq);
      _lastConsumedSeq = pulled.consumedSeq;
      // 发布**本轮结束时**真正收到的 op 水位：它同时是对端的回执。写在拉取
      // 之后，对端下一轮就能读到「我吃掉你到哪了」，不必等自己再发包；只读
      // 设备也能回执。只算 op 不算批次 cursor，否则会替对端清掉没送达的 op。
      await _publishDeviceJson(pulled.received);
      final SyncCursor peerAck = await _readPeerAckCursor();
      return SyncResult(
        ok: true,
        // 拉取进度只描述「我吃了对端多少」，绝不能拿去打 synced。
        cursor: pulled.cursor,
        // 回执 = 对端批次里的 cursor（对端发布时的拉取水位）∪ 对端
        // device.json 里的 pullCursor（无数据/只读对端也能回执）。
        ackCursor: _mergeCursor(pulled.ackCursor, peerAck),
        applied: 0,
        conflicts: 0,
        ops: pulled.ops,
      );
    });
  }

  /// Runs [body] with the account credentials resolved exactly once.
  Future<T> _withCredentialsScope<T>(Future<T> Function() body) async {
    try {
      final WebDavCredentialProvider? provider = credentials;
      if (provider != null) {
        _scopedCredentials = await provider();
        _hasScopedCredentials = true;
      }
      return await body();
    } finally {
      _scopedCredentials = null;
      _hasScopedCredentials = false;
    }
  }

  /// Lists the machine codes published under `peers/` (the WebDAV replacement
  /// for UDP discovery).
  Future<List<String>> listPeers() async {
    final Uri peersUri = _uri(_peersPrefix, asCollection: true);
    // 新设备第一次枚举对端时 `peers/` 还不存在；404 等价于「没有对端」。
    final List<_DavEntry> entries = await _propfind(
      peersUri,
      notFoundIsEmpty: true,
    );
    final Map<String, String> byNormalizedCode = <String, String>{};
    for (final _DavEntry entry in entries) {
      if (!entry.isCollection) {
        continue;
      }
      final String code = entry.name.trim();
      // 目录名来自服务器，是不可信数据：先按路径段白名单挡住 `..`、分隔符和
      // 超长值，再沿用 16 位机器码判据，避免把任意目录当成一台设备。
      if (!isWebDavPathSegment(code) || !isValidMachineCode(code)) {
        continue;
      }
      byNormalizedCode.putIfAbsent(normalizeMachineCode(code), () => code);
    }
    final List<String> codes = byNormalizedCode.values.toList();
    codes.sort();
    return codes;
  }

  // ---------------------------------------------------------------------------
  // 目录布局
  // ---------------------------------------------------------------------------

  Future<void> _ensureOwnTree() async {
    final List<String> directories = <String>[
      webDavAppRoot,
      _layoutPrefix,
      _peersPrefix,
      _ownPrefix,
      '$_ownPrefix/out',
      '$_ownPrefix/in',
      '$_ownPrefix/pair',
    ];
    for (final String directory in directories) {
      await _ensureCollection(directory);
    }
  }

  Future<void> _ensureCollection(String relative) async {
    final Uri uri = _uri(relative, asCollection: true);
    final _DavReply reply = await _send('MKCOL', uri);
    switch (reply.statusCode) {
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
    _fail(reply, 'MKCOL ${uri.path}');
  }

  Future<void> _publishDeviceJson([SyncCursor? pullCursor]) async {
    // A caller that does not know the progress yet (`hello`) must carry the
    // published one forward: publishing an empty ack would make the peer
    // re-push ops it already delivered.
    final SyncCursor? carried = pullCursor ?? await _readOwnPullCursor();
    final List<int> payload = utf8.encode(jsonEncode(_deviceJson(carried)));
    final Uri uri = _uri('$_ownPrefix/device.json');
    await _put(uri, payload);
    final List<int> readBack = await _get(uri);
    if (!_bytesEqual(readBack, payload)) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        'device.json 读回与写入不一致'
            '（写入 ${payload.length} 字节，读回 ${readBack.length} 字节）',
        uri: uri,
      );
    }
  }

  Map<String, Object?> _deviceJson([SyncCursor? pullCursor]) {
    return <String, Object?>{
      'deviceId': deviceId,
      'machineCode': machineCode,
      'displayName': displayName,
      'protocolVersion': protocolVersion,
      'spoolVersion': webDavSpoolVersion,
      // How far this device has consumed each peer's stream, as
      // `"<lamport>|<deviceId>"`. It is the acknowledgement a peer needs to
      // clear its own `synced = 0` rows, and it is plain metadata of the same
      // class as `deviceId`/`machineCode`: no payload, no secret.
      if (pullCursor != null && pullCursor.lamport > 0)
        'pullCursor': _encodeCursor(pullCursor),
      'updatedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
    };
  }

  // ---------------------------------------------------------------------------
  // 推送批次
  // ---------------------------------------------------------------------------

  Future<void> _pushBatches(
    String outDir,
    SyncCursor cursor,
    List<SyncOp> ops,
  ) async {
    if (ops.isEmpty) {
      return;
    }
    final List<List<int>> batches = <List<int>>[];
    int index = 0;
    while (index < ops.length) {
      final int end = index + webDavBatchOpLimit < ops.length
          ? index + webDavBatchOpLimit
          : ops.length;
      await _sealInto(
        SyncRequest(
          v: protocolVersion,
          cursor: cursor,
          ops: ops.sublist(index, end),
        ),
        batches,
      );
      index = end;
    }
    int seq = await _nextSequence(outDir);
    for (final List<int> batch in batches) {
      await _putBatch('$outDir/${_batchName(seq)}', batch);
      seq += 1;
    }
  }

  Future<void> _sealInto(SyncRequest request, List<List<int>> sink) async {
    final Uint8List plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode(request.toJson())),
    );
    final EncryptedPayload payload = await seal(sessionKey, plaintext);
    final List<int> sealed = utf8.encode(payload.encode());
    if (sealed.length <= webDavBatchByteLimit) {
      sink.add(sealed);
      return;
    }
    if (request.ops.length <= 1) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '单条记录超过 4 MiB 上限'
            '（密文 ${sealed.length} 字节，上限 $webDavBatchByteLimit 字节）',
        uri: rootUri,
      );
    }
    final int half = request.ops.length ~/ 2;
    await _sealInto(
      SyncRequest(
        v: request.v,
        cursor: request.cursor,
        ops: request.ops.sublist(0, half),
      ),
      sink,
    );
    await _sealInto(
      SyncRequest(
        v: request.v,
        cursor: request.cursor,
        ops: request.ops.sublist(half),
      ),
      sink,
    );
  }

  Future<int> _nextSequence(String outDir) async {
    final List<_DavEntry> entries = await _propfind(
      _uri(outDir, asCollection: true),
    );
    int highest = 0;
    for (final _DavEntry entry in entries) {
      final int? seq = _seqOfName(entry.name);
      if (seq != null && seq > highest) {
        highest = seq;
      }
    }
    return highest + 1;
  }

  /// Uploads one batch: `<seq>.fluxop.part` first, then rename to
  /// `<seq>.fluxop` so readers never see a half written file.
  Future<void> _putBatch(String relativePath, List<int> bytes) async {
    final Uri partialUri = _uri('$relativePath$webDavPartialSuffix');
    final Uri finalUri = _uri(relativePath);
    await _put(partialUri, bytes);
    if (supportsMoveRename) {
      final _DavReply moved = await _send(
        'MOVE',
        partialUri,
        headers: <String, String>{
          'Destination': finalUri.toString(),
          'Overwrite': 'F',
        },
      );
      if (moved.statusCode == 405 || moved.statusCode == 501) {
        // 服务器不支持 MOVE ⇒ 永久退化：写最终名 + 删临时名，读方靠后缀过滤。
        supportsMoveRename = false;
      } else {
        if (moved.statusCode == 412) {
          // 412 = 最终名已存在。同一批字节的重发（或应答丢失后的重试）说明
          // 上传其实已经达成，判成功；内容不同才是真正的序号竞争。
          await _resolveExistingBatch(finalUri, bytes, partialUri);
          return;
        }
        _expect(moved, const <int>{200, 201, 204}, 'MOVE ${partialUri.path}');
        return;
      }
    }
    await _put(finalUri, bytes);
    await _deleteQuietly(partialUri);
  }

  /// Settles a `412 Precondition Failed` returned by the `MOVE` of a batch.
  ///
  /// The final name already exists. Reading it back distinguishes the two
  /// causes: identical bytes mean the very same batch is already published (a
  /// retry after a lost reply, or two passes over the same outbox), which is
  /// success; different bytes mean another writer took the sequence number,
  /// which is a genuine conflict and must surface as a protocol error. The
  /// message names the batch file so the operator can find it, and never
  /// carries any secret.
  Future<void> _resolveExistingBatch(
    Uri finalUri,
    List<int> bytes,
    Uri partialUri,
  ) async {
    final String name = finalUri.pathSegments.isEmpty
        ? finalUri.path
        : finalUri.pathSegments.last;
    final List<int>? existing = await _getOrNull(finalUri);
    if (existing == null) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次 $name 报冲突，但回读不到目标文件，无法确认是否已写入',
        statusCode: 412,
        uri: finalUri,
      );
    }
    if (!_bytesEqual(existing, bytes)) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次 $name 已存在且内容不同（可能是并发写入或序号冲突）',
        statusCode: 412,
        uri: finalUri,
      );
    }
    await _deleteQuietly(partialUri);
  }

  // ---------------------------------------------------------------------------
  // 拉取批次
  // ---------------------------------------------------------------------------

  /// 把对端 out 箱里的批次**复制**进自己的 in 箱。
  ///
  /// B81-W9 §1 的物理语义：发送方只写自己的 out 箱（`peers/<对端>/out/<我>` 是
  /// 对端的子树，本机只读）；接收方把那里的字节搬进自己的 `peers/<我>/in/<对端>`，
  /// 再从自己的 in 箱解密封。于是「每台设备只写自己的子树」不被破坏，也不需要
  /// 任何新 ACL —— 配对阶段本来就要跨子树读 `peers/<对端>/pair/<我>.json`。
  ///
  /// 三种情况都不是错误：
  /// - 对端 out 箱不存在（404）⇒ 还没有批次；
  /// - 本机 in 箱已有同名副本 ⇒ 收件箱是持久副本，跳过下载（重跑幂等）；
  /// - 名字不是 `<seq>.fluxop`（例如 `.part` 半成品）⇒ 跳过。
  Future<void> _collectPeerOutBatches(String peerOutDir, String inDir) async {
    final List<_DavEntry> incoming = await _propfind(
      _uri(peerOutDir, asCollection: true),
      notFoundIsEmpty: true,
    );
    if (incoming.isEmpty) {
      return;
    }
    final Set<String> alreadyInInbox = <String>{
      for (final _DavEntry entry in await _propfind(
        _uri(inDir, asCollection: true),
      ))
        entry.name,
    };
    final List<String> names = <String>[
      for (final _DavEntry entry in incoming)
        if (!entry.isCollection && _seqOfName(entry.name) != null) entry.name,
    ]..sort();
    for (final String name in names) {
      if (alreadyInInbox.contains(name)) {
        continue;
      }
      final List<int> bytes = await _get(_uri('$peerOutDir/$name'));
      // 写的是自己的 in 箱（自己子树），沿用 `_putBatch` 的 `.part` + MOVE 语义，
      // 让读方永远看不到半个文件。
      await _putBatch('$inDir/$name', bytes);
    }
  }

  Future<_PullOutcome> _pullBatches(
    String inDir,
    SyncCursor cursor,
    int consumedSeq,
  ) async {
    final List<_DavEntry> entries = await _propfind(
      _uri(inDir, asCollection: true),
    );
    final List<int> sequences = <int>[];
    final Map<int, String> namesBySeq = <int, String>{};
    for (final _DavEntry entry in entries) {
      if (entry.isCollection) {
        continue;
      }
      final int? seq = _seqOfName(entry.name);
      if (seq == null) {
        continue;
      }
      sequences.add(seq);
      namesBySeq[seq] = entry.name;
    }
    sequences.sort();
    // 两个游标必须分开算：`progress` 是「本轮看到的流位置」（沿用既有合成口径，
    // 供诊断与 LAN 回包形状对齐）；`acked` 只由批次里的 `cursor` 决定，即
    // 「对端吃掉我到哪了」，是唯一允许喂给 `markSyncedUpTo` 的值。旧实现把两者
    // 合成一个，于是对端的 op 版本被当成本机写游标，清掉了没送达的本地 op。
    SyncCursor progress = cursor;
    // Only the ops themselves move `received`: a batch's `cursor` field is the
    // peer acknowledging this device's stream, never proof of what the peer
    // delivered here.
    SyncCursor received = cursor;
    SyncCursor acked = SyncCursor.empty;
    final List<SyncOp> pulled = <SyncOp>[];
    int consumed = consumedSeq;
    for (final int seq in sequences) {
      if (seq <= consumed) {
        // 幂等：这一批已经吃过了。
        continue;
      }
      final Uri uri = _uri('$inDir/${namesBySeq[seq]}');
      final SyncRequest request = await _openBatch(await _get(uri), uri);
      if (request.v != protocolVersion) {
        throw SyncChannelException(
          SyncErrorKind.protocol,
          '对端协议版本 ${request.v} 与本机 $protocolVersion 不一致',
          uri: uri,
        );
      }
      pulled.addAll(request.ops);
      for (final SyncOp op in request.ops) {
        received = _mergeCursor(
          received,
          SyncCursor(lamport: op.lamport, deviceId: op.deviceId),
        );
      }
      progress = _mergeCursor(progress, request.cursor);
      acked = _mergeCursor(acked, request.cursor);
      consumed = seq;
    }
    return _PullOutcome(
      cursor: progress,
      received: received,
      ops: pulled,
      consumedSeq: consumed,
      ackCursor: acked,
    );
  }

  Future<SyncRequest> _openBatch(List<int> sealed, Uri uri) async {
    final String text;
    try {
      text = utf8.decode(sealed);
    } on FormatException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次不是 UTF-8 文本',
        uri: uri,
        cause: error,
      );
    }
    final EncryptedPayload payload;
    try {
      payload = EncryptedPayload.decode(text);
    } on SyncCryptoException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次不是合法的密封载荷',
        uri: uri,
        cause: error,
      );
    } on FormatException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次不是合法的密封载荷',
        uri: uri,
        cause: error,
      );
    }
    final Uint8List plaintext = await open(sessionKey, payload);
    final Object? decoded = jsonDecode(utf8.decode(plaintext));
    if (decoded is! Map) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '批次明文不是 JSON 对象',
        uri: uri,
      );
    }
    return SyncRequest.fromJson(
      decoded.map(
        (Object? key, Object? value) =>
            MapEntry<String, Object?>(key.toString(), value),
      ),
    );
  }

  SyncCursor _mergeCursor(SyncCursor current, SyncCursor incoming) {
    if (incoming.lamport != current.lamport) {
      return incoming.lamport > current.lamport ? incoming : current;
    }
    return incoming.deviceId.compareTo(current.deviceId) >= 0
        ? incoming
        : current;
  }

  /// `"<lamport>|<deviceId>"`, the form a cursor takes in `device.json`.
  String _encodeCursor(SyncCursor cursor) =>
      '${cursor.lamport}|${cursor.deviceId}';

  /// Parses a published cursor; anything unusable means "no acknowledgement".
  SyncCursor _decodeCursor(Object? raw) {
    if (raw is! String) {
      return SyncCursor.empty;
    }
    final int separator = raw.indexOf('|');
    if (separator <= 0) {
      return SyncCursor.empty;
    }
    final int? lamport = int.tryParse(raw.substring(0, separator));
    if (lamport == null || lamport <= 0) {
      return SyncCursor.empty;
    }
    return SyncCursor(lamport: lamport, deviceId: raw.substring(separator + 1));
  }

  /// Reads the cursor this device itself published, so a republish that knows
  /// no progress yet keeps the old one instead of dropping an acknowledgement.
  Future<SyncCursor?> _readOwnPullCursor() async {
    final SyncCursor? parsed = await _readDeviceJsonCursor(_ownPrefix);
    if (parsed == null) {
      return null;
    }
    return parsed.lamport > 0 ? parsed : null;
  }

  /// Reads how far the peer has consumed this device's stream.
  ///
  /// A peer that never published (404, or a `device.json` written before
  /// `pullCursor` existed) acknowledges nothing, which only costs a re-push.
  Future<SyncCursor> _readPeerAckCursor() async {
    final SyncCursor? parsed =
        await _readDeviceJsonCursor('$_peersPrefix/$peerMachineCode');
    return parsed ?? SyncCursor.empty;
  }

  Future<SyncCursor?> _readDeviceJsonCursor(String prefix) async {
    final List<int>? bytes = await _getOrNull(_uri('$prefix/device.json'));
    if (bytes == null) {
      return null;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } on FormatException {
      return null;
    }
    if (decoded is! Map) {
      return null;
    }
    return _decodeCursor(decoded['pullCursor']);
  }

  // ---------------------------------------------------------------------------
  // 目录列举
  // ---------------------------------------------------------------------------

  Future<List<_DavEntry>> _propfind(
    Uri uri, {
    int depth = 1,
    bool notFoundIsEmpty = false,
  }) async {
    final _DavReply reply = await _send(
      'PROPFIND',
      uri,
      body: utf8.encode(_propfindBody),
      headers: <String, String>{
        'Depth': '$depth',
        'Content-Type': 'application/xml; charset=utf-8',
      },
    );
    if (notFoundIsEmpty && reply.statusCode == 404) {
      return const <_DavEntry>[];
    }
    if (reply.statusCode == 405 || reply.statusCode == 501) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '服务器不支持 PROPFIND，无法列举目录',
        statusCode: reply.statusCode,
        uri: uri,
      );
    }
    _expect(reply, const <int>{200, 207}, 'PROPFIND ${uri.path}');
    return _parseMultiStatus(utf8.decode(reply.body, allowMalformed: true));
  }

  List<_DavEntry> _parseMultiStatus(String xml) {
    final List<_DavEntry> entries = <_DavEntry>[];
    for (final RegExpMatch match in _responsePattern.allMatches(xml)) {
      final String block = match.group(1) ?? '';
      final RegExpMatch? href = _hrefPattern.firstMatch(block);
      if (href == null) {
        continue;
      }
      final String rawHref = _unescapeXml(href.group(1) ?? '').trim();
      entries.add(
        _DavEntry(
          name: _nameOfHref(rawHref),
          href: rawHref,
          isCollection: _collectionPattern.hasMatch(block),
        ),
      );
    }
    return entries;
  }

  String _nameOfHref(String href) {
    String path = href;
    final Uri? uri = Uri.tryParse(href);
    if (uri != null && uri.path.isNotEmpty) {
      path = uri.path;
    }
    final List<String> segments = path
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) {
      return '';
    }
    return Uri.decodeComponent(segments.last);
  }

  String _unescapeXml(String value) {
    return value
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
  }

  // ---------------------------------------------------------------------------
  // HTTP 原语
  // ---------------------------------------------------------------------------

  Uri _uri(String relative, {bool asCollection = false}) {
    final String base = rootUri.toString();
    final Uri prefix = base.endsWith('/') ? rootUri : Uri.parse('$base/');
    final String trimmed = relative.trim();
    if (trimmed.isEmpty) {
      return prefix;
    }
    final List<String> segments = trimmed
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList();
    for (final String segment in segments) {
      // 第二道兜底：上游已按白名单校验过机器码，这里再挡一次点段和反斜杠，
      // 让将来新增的调用点也逃不出根目录。
      if (segment == '.' || segment == '..' || segment.contains('\\')) {
        throw SyncChannelException(
          SyncErrorKind.protocol,
          '路径段越界：拒绝把 `..`、`.` 或含反斜杠的段拼进 WebDAV 地址',
        );
      }
    }
    final String encoded = segments.map(Uri.encodeComponent).join('/');
    return prefix.resolve(asCollection ? '$encoded/' : encoded);
  }

  /// Resolves the account credentials of one request.
  ///
  /// Inside a [sync]/[hello] call the value resolved once by
  /// [_withCredentialsScope] is reused; standalone requests fall back to a
  /// single provider call.
  Future<WebDavCredentials?> _resolveCredentials() async {
    if (_hasScopedCredentials) {
      return _scopedCredentials;
    }
    final WebDavCredentialProvider? provider = credentials;
    return provider == null ? null : await provider();
  }

  Future<_DavReply> _send(
    String method,
    Uri uri, {
    List<int>? body,
    Map<String, String>? headers,
  }) async {
    if (_closed) {
      throw SyncChannelException(
        SyncErrorKind.protocol,
        '传输已关闭',
        uri: uri,
      );
    }
    final WebDavCredentials? resolved = await _resolveCredentials();
    try {
      final HttpClientRequest request =
          await _client.openUrl(method, uri).timeout(timeout);
      // 默认自动跟随重定向，而跟随会把 `Authorization` 带到新地址；凭据只允许
      // 发给用户配置的那个主机，所以关掉，改由下面判成 protocol 错误。
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'fluxlog-sync/$protocolVersion',
      );
      if (resolved != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode('${resolved.user}:${resolved.password}'))}',
        );
      }
      if (headers != null) {
        for (final MapEntry<String, String> header in headers.entries) {
          request.headers.set(header.key, header.value);
        }
      }
      if (body != null) {
        request.headers.contentLength = body.length;
        request.add(body);
      }
      final HttpClientResponse response =
          await request.close().timeout(timeout);
      final List<int> received = await response.fold<List<int>>(
        <int>[],
        (List<int> accumulator, List<int> chunk) => accumulator..addAll(chunk),
      ).timeout(timeout);
      if (response.statusCode >= 300 && response.statusCode < 400) {
        // 自动跟随已关闭：重定向会把 `Authorization` 送到别的地址。
        throw SyncChannelException(
          SyncErrorKind.protocol,
          '服务器返回重定向 ${response.statusCode}，拒绝把凭据带到其它地址',
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      return _DavReply(
        statusCode: response.statusCode,
        uri: uri,
        body: received,
      );
    } on TimeoutException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.timeout,
        syncChannelErrorText(SyncErrorKind.timeout),
        uri: uri,
        cause: error,
      );
    } on TlsException catch (error) {
      // 证书/握手失败（`HandshakeException implements TlsException`）属于
      // 连不上，不是协议或超时问题；明文端口上跑 https 也落在这里。
      throw SyncChannelException(
        SyncErrorKind.unreachable,
        syncChannelErrorText(SyncErrorKind.unreachable),
        uri: uri,
        cause: error,
      );
    } on SocketException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.unreachable,
        syncChannelErrorText(SyncErrorKind.unreachable),
        uri: uri,
        cause: error,
      );
    } on HttpException catch (error) {
      throw SyncChannelException(
        SyncErrorKind.unreachable,
        syncChannelErrorText(SyncErrorKind.unreachable),
        uri: uri,
        cause: error,
      );
    }
  }

  Future<List<int>> _get(Uri uri) async {
    final _DavReply reply = await _send('GET', uri);
    _expect(reply, const <int>{200}, 'GET ${uri.path}');
    return reply.body;
  }

  /// Reads a file, mapping `404` to `null` instead of an exception.
  Future<List<int>?> _getOrNull(Uri uri) async {
    final _DavReply reply = await _send('GET', uri);
    if (reply.statusCode == 404) {
      return null;
    }
    _expect(reply, const <int>{200}, 'GET ${uri.path}');
    return reply.body;
  }

  Future<void> _put(Uri uri, List<int> bytes) async {
    final _DavReply reply = await _send('PUT', uri, body: bytes);
    _expect(reply, const <int>{200, 201, 204}, 'PUT ${uri.path}');
  }

  Future<void> _deleteQuietly(Uri uri) async {
    final _DavReply reply = await _send('DELETE', uri);
    if (reply.statusCode == 404 || reply.statusCode == 405) {
      return;
    }
    _expect(reply, const <int>{200, 202, 204}, 'DELETE ${uri.path}');
  }

  void _expect(_DavReply reply, Set<int> allowed, String what) {
    if (allowed.contains(reply.statusCode)) {
      return;
    }
    _fail(reply, what);
  }

  Never _fail(_DavReply reply, String what) {
    final SyncErrorKind kind =
        syncErrorKindForStatus(reply.statusCode) ?? SyncErrorKind.protocol;
    throw SyncChannelException(
      kind,
      '$what 失败：HTTP ${reply.statusCode}（${syncChannelErrorText(kind)}）',
      statusCode: reply.statusCode,
      uri: reply.uri,
    );
  }

  String _batchName(int seq) {
    return '${seq.toString().padLeft(webDavBatchSeqWidth, '0')}$webDavBatchSuffix';
  }

  int? _seqOfName(String name) {
    if (!name.endsWith(webDavBatchSuffix)) {
      return null;
    }
    final String stem = name.substring(
      0,
      name.length - webDavBatchSuffix.length,
    );
    final int? parsed = int.tryParse(stem);
    return parsed == null || parsed < 1 ? null : parsed;
  }

  bool _bytesEqual(List<int> left, List<int> right) {
    if (left.length != right.length) {
      return false;
    }
    for (int index = 0; index < left.length; index += 1) {
      if (left[index] != right[index]) {
        return false;
      }
    }
    return true;
  }
}