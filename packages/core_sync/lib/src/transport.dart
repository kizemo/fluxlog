import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'crypto.dart';
import 'protocol.dart';
import 'webdav_seed.dart';

/// Default number of milliseconds any client request may take.
const int defaultRequestTimeoutMs = 5000;

/// Default number of milliseconds a pairing request may take.
///
/// Pairing is the only request whose cost is dominated by cryptography: the
/// peer answers it only after deriving a key (100k PBKDF2 rounds). The generic
/// [defaultRequestTimeoutMs] budget is sized for ordinary requests and is too
/// tight for that on a loaded machine, so pairing gets its own, wider budget.
const int defaultPairTimeoutMs = 20000;

/// Number of anti-replay nonces a server remembers per session.
const int rememberedNonceCapacity = 1024;

/// Thrown when a client request exceeds its timeout.
///
/// This is always a hard failure: a silent empty result would let callers
/// believe the peer had nothing to say.
class SyncTimeoutException implements Exception {
  /// Creates a timeout exception with a human readable [message].
  SyncTimeoutException(this.message, [this.cause]);

  /// Human readable description of the timeout.
  final String message;

  /// Optional underlying error, kept for diagnosis.
  final Object? cause;

  @override
  String toString() {
    return 'SyncTimeoutException: $message';
  }
}

/// Thrown when a request cannot be completed for transport level reasons
/// (connection refused, malformed reply, wrong HTTP status).
class SyncTransportException implements Exception {
  /// Creates a transport exception.
  SyncTransportException(
    this.message, {
    this.statusCode,
    this.errorCode,
    this.cause,
  });

  /// Human readable description of what failed.
  final String message;

  /// HTTP status code of the offending reply, when one was received.
  final int? statusCode;

  /// Protocol error code carried by the reply, when one was present.
  final String? errorCode;

  /// Optional underlying error, kept for diagnosis.
  final Object? cause;

  @override
  String toString() {
    if (statusCode == null) {
      return 'SyncTransportException: $message';
    }
    return 'SyncTransportException: $message (status $statusCode)';
  }
}

/// Signature of the pluggable batch handler.
///
/// The transport layer knows nothing about databases; the sync engine plugs in
/// here in a later wave.
typedef SyncHandler = Future<SyncResponse> Function(SyncRequest request);

/// Reply of `GET /fluxlog/hello`.
class HelloResult {
  /// Creates a hello result.
  const HelloResult({
    required this.ok,
    required this.deviceId,
    required this.machineCode,
    required this.protocolVersion,
  });

  /// Whether the peer answered and speaks this protocol version.
  final bool ok;

  /// Device identifier of the peer.
  final String deviceId;

  /// Machine code of the peer.
  final String machineCode;

  /// Sync protocol version implemented by the peer.
  final int protocolVersion;
}

/// Reply of a pairing attempt.
class PairResult {
  /// Creates a successful pairing result.
  PairResult.ok({
    required this.deviceId,
    required this.machineCode,
    required this.salt,
    required this.sessionKey,
    this.webDavSeed,
  })  : ok = true,
        error = null;

  /// Creates a rejected pairing result carrying [error].
  PairResult.failure(String this.error)
      : ok = false,
        deviceId = null,
        machineCode = null,
        salt = null,
        sessionKey = null,
        webDavSeed = null;

  /// Whether pairing succeeded.
  final bool ok;

  /// Device identifier of the accepting peer.
  final String? deviceId;

  /// Machine code of the accepting peer.
  final String? machineCode;

  /// Base64 salt the session key was derived from.
  final String? salt;

  /// Derived AES/HMAC key. Never log this value.
  final Uint8List? sessionKey;

  /// Reason code when [ok] is `false`.
  final String? error;

  /// WebDAV seed the accepting peer handed over, when it had one.
  ///
  /// `null` covers both "the peer has no configuration" and "the peer is an
  /// older build that never sends the field"; either way pairing succeeded.
  /// Never log this object — it carries the WebDAV application password.
  final WebDavSeed? webDavSeed;
}

/// Reply of a sync batch.
class SyncResult {
  /// Creates a sync result.
  const SyncResult({
    required this.ok,
    required this.cursor,
    required this.applied,
    required this.conflicts,
    required this.ops,
    this.ackCursor,
    this.error,
    this.statusCode,
  });

  /// Whether the peer applied the batch.
  final bool ok;

  /// Cursor this round reached, as reported by the carrier.
  ///
  /// The exact meaning is carrier specific: the sealed LAN reply reports the
  /// peer's consumption of this device's stream, while the WebDAV spool reports
  /// the merged spool position. Treat it as informational — the engine persists
  /// `sync_peer.cursor` from the ops it actually applied — and never use it to
  /// clear `synced`; that is [peerAckCursor]'s job.
  final SyncCursor cursor;

  /// How far the peer has consumed *this* device's stream.
  ///
  /// `null` means the carrier only reports a single cursor and that cursor is
  /// the peer's acknowledgement — the sealed LAN reply carries exactly that. A
  /// carrier that observes a pull progress of its own (WebDAV does) must set
  /// this explicitly, otherwise pull progress would be mistaken for an ack.
  final SyncCursor? ackCursor;

  /// The peer's acknowledgement of this device's ops.
  ///
  /// Only this value may mark local ops as `synced`, and an empty cursor clears
  /// nothing, which is the safe direction when the peer said nothing.
  SyncCursor get peerAckCursor => ackCursor ?? cursor;

  /// Number of entries applied.
  final int applied;

  /// Number of entries that landed in the conflict box.
  final int conflicts;

  /// Entries the peer pushed back.
  final List<SyncOp> ops;

  /// Reason code when [ok] is `false`.
  final String? error;

  /// HTTP status of the reply, for diagnostics and negative controls.
  final int? statusCode;
}

/// HTTP sync server: `hello`, `pair` and the sealed `sync` endpoint.
///
/// The server holds the derived session key in memory only; persisting it is
/// the job of the database-backed peer store in a later wave. Stops cleanly so
/// the port can be re-bound immediately (Windows otherwise wedges the test
/// process with `OS Error 183`).
class SyncServer {
  /// Creates a server.
  ///
  /// [machineCode] defaults to the code derived from [deviceId]; callers that
  /// persist a machine salt should pass the stable code explicitly.
  SyncServer({
    this.password,
    this.sessionKey,
    this.saltBase64,
    required this.deviceId,
    required this.displayName,
    String? machineCode,
    this.preferredPort = defaultHttpPort,
    SyncHandler? handler,
    this.webDavSeedSink,
  })  : assert(
          sessionKey != null || (password != null && password != ''),
          'SyncServer needs either a sessionKey or a non-empty password',
        ),
        machineCode =
            machineCode ?? generateMachineCode(deviceId, utf8.encode(deviceId)),
        handler = handler ?? _echoHandler;

  /// Pairing password shared with peers. Never log this value.
  ///
  /// Optional once [sessionKey] carries the persisted credential written by
  /// the pairing service; without it a non-empty password is mandatory.
  final String? password;

  /// Persisted session key, restored from `sync_state` on the serving side.
  ///
  /// When present, a peer still has to prove it can derive the same key, but
  /// the clear-text password stops existing on this device. Never log it.
  final Uint8List? sessionKey;

  /// Persisted pairing salt (base64) belonging to [sessionKey].
  ///
  /// When absent the server generates a fresh random salt on [start].
  final String? saltBase64;

  /// Stable device identifier of this device.
  final String deviceId;

  /// Human readable device name.
  final String displayName;

  /// Machine code peers must present when pairing.
  final String machineCode;

  /// Port to try first; when taken the server falls back to an ephemeral port.
  final int preferredPort;

  /// Batch handler invoked once a request is authenticated and decrypted.
  final SyncHandler handler;

  /// Optional WebDAV seed store used by the pairing endpoints.
  ///
  /// Read once per successful pairing to seal this device's configuration into
  /// the reply, and written when the pairing caller hands its own over.
  ///
  /// `null` keeps every pre-existing behaviour byte for byte: the reply carries
  /// no `webdav` field and seed deliveries are rejected.
  final WebDavSeedSink? webDavSeedSink;

  HttpServer? _server;
  Uint8List? _sessionKey;
  String? _saltBase64;
  Uint8List? _expectedKey;
  String? _expectedKeySalt;
  final List<String> _seenNonces = <String>[];

  /// Port actually bound, or `0` when not running.
  int get port => _server?.port ?? 0;

  /// Whether the server is listening.
  bool get isRunning => _server != null;

  /// Starts listening, preferring [preferredPort] and falling back to `0`.
  Future<void> start() async {
    if (_server != null) {
      return;
    }
    _saltBase64 = saltBase64 ?? generateSaltBase64();
    _sessionKey = sessionKey;
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = server;
    unawaited(_serve(server));
  }

  /// Stops listening, drops the session key and releases the port.
  Future<void> stop() async {
    final HttpServer? server = _server;
    _server = null;
    _sessionKey = null;
    _expectedKey = null;
    _expectedKeySalt = null;
    _seenNonces.clear();
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _serve(HttpServer server) async {
    await for (final HttpRequest request in server) {
      unawaited(_handle(request));
    }
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final String path = request.uri.path;
      if (path == helloPath) {
        if (request.method != 'GET') {
          await _writeMethodNotAllowed(request);
          return;
        }
        await _writeJson(
          request,
          HttpStatus.ok,
          HelloResponse(
            deviceId: deviceId,
            machineCode: machineCode,
          ).toJson(),
        );
        return;
      }
      if (path == pairPath) {
        if (request.method != 'POST') {
          await _writeMethodNotAllowed(request);
          return;
        }
        await _handlePair(request);
        return;
      }
      if (path == syncPath) {
        if (request.method != 'POST') {
          await _writeMethodNotAllowed(request);
          return;
        }
        await _handleSync(request);
        return;
      }
      await _writeJson(
        request,
        HttpStatus.notFound,
        <String, Object?>{'ok': false, 'error': SyncErrorCodes.badRequest},
      );
    } on Object {
      await _writeBestEffort(
        request,
        HttpStatus.internalServerError,
        <String, Object?>{'ok': false, 'error': SyncErrorCodes.internalError},
      );
    }
  }

  Future<void> _handlePair(HttpRequest request) async {
    final List<int> rawBody = await _readBody(request);
    Map<String, Object?> body;
    try {
      final Object? decoded = jsonDecode(utf8.decode(rawBody));
      if (decoded is! Map) {
        await _failPair(request, SyncErrorCodes.badRequest);
        return;
      }
      body = _stringKeyed(decoded);
    } on FormatException {
      await _failPair(request, SyncErrorCodes.badRequest);
      return;
    }
    final PairRequest pair = PairRequest.fromJson(body);
    if (pair.v != protocolVersion) {
      await _failPair(request, SyncErrorCodes.badVersion);
      return;
    }
    if (normalizeMachineCode(pair.machineCode) !=
        normalizeMachineCode(machineCode)) {
      await _failPair(request, SyncErrorCodes.badMachineCode);
      return;
    }
    if (pair.password.isEmpty) {
      // 没有 `password` 但有 `webdav` ⇒ 配对成功之后的种子投递子请求。
      // 它不带任何明文，唯一认证是能否用**已建立的**会话密钥解开密文。
      if (body.containsKey('webdav')) {
        await _handleSeedDelivery(request, body);
        return;
      }
      await _failPair(request, SyncErrorCodes.badPassword);
      return;
    }
    final String salt = _saltBase64 ??= saltBase64 ?? generateSaltBase64();
    final Uint8List expected = await _expectedSessionKey(salt);
    final Uint8List presented =
        await deriveKey(pair.password, base64Decode(salt));
    if (!constantTimeEquals(base64Encode(presented), base64Encode(expected))) {
      await _failPair(request, SyncErrorCodes.badPassword);
      return;
    }
    _sessionKey = expected;
    // 本端有配置就一封带上，对端能解就解；解不开不会影响这次配对成立。
    Map<String, Object?>? sealedSeed;
    final WebDavSeed? local = await webDavSeedSink?.read();
    if (local != null && local.isUsable) {
      sealedSeed = await sealWebDavSeed(expected, local);
    }
    await _writeJson(
      request,
      HttpStatus.ok,
      PairResponse.ok(
        deviceId: deviceId,
        machineCode: machineCode,
        salt: salt,
        webdav: sealedSeed,
      ).toJson(),
    );
  }

  /// 处理配对成功后的 WebDAV 种子投递子请求。
  ///
  /// 请求体里只有密文，所以这条子请求不构成明文通道；解不开就拒绝，不做
  /// 任何降级猜测。写入是否发生由 [applyWebDavSeed] 的「不覆盖」策略决定。
  Future<void> _handleSeedDelivery(
    HttpRequest request,
    Map<String, Object?> body,
  ) async {
    final Uint8List? key = _sessionKey;
    final WebDavSeedSink? sink = webDavSeedSink;
    if (key == null || sink == null) {
      await _failPair(request, SyncErrorCodes.badRequest);
      return;
    }
    WebDavSeed? seed;
    try {
      seed = await openWebDavSeed(key, body['webdav']);
    } on Object {
      await _failPair(request, SyncErrorCodes.badRequest);
      return;
    }
    final bool applied = await applyWebDavSeed(sink, seed);
    await _writeJson(
      request,
      HttpStatus.ok,
      <String, Object?>{'ok': true, 'applied': applied},
    );
  }

  /// Returns the key a peer has to present to pair with this server.
  ///
  /// Deriving it costs 100k PBKDF2 rounds, so the result is cached: the salt
  /// and this server's password never change while the server runs, therefore
  /// the derived key never changes either. The cache is keyed by the salt so a
  /// server that was restarted with a fresh salt re-derives instead of
  /// answering with a stale key. A persisted [sessionKey] is used as is and
  /// never re-derived.
  Future<Uint8List> _expectedSessionKey(String salt) async {
    final Uint8List? persisted = sessionKey;
    if (persisted != null) {
      return persisted;
    }
    final Uint8List? cached = _expectedKey;
    if (cached != null && _expectedKeySalt == salt) {
      return cached;
    }
    final Uint8List derived =
        await deriveKey(password ?? '', base64Decode(salt));
    _expectedKey = derived;
    _expectedKeySalt = salt;
    return derived;
  }

  Future<void> _handleSync(HttpRequest request) async {
    final List<int> rawBody = await _readBody(request);
    final Uint8List? key = _sessionKey;
    if (key == null) {
      await _failSync(request, SyncErrorCodes.badSignature);
      return;
    }
    final String nonce = request.headers.value(nonceHeader) ?? '';
    final String signature = request.headers.value(signatureHeader) ?? '';
    if (nonce.isEmpty || signature.isEmpty) {
      await _failSync(request, SyncErrorCodes.badSignature);
      return;
    }
    final bool signed = await verifyBody(key, rawBody, signature);
    if (!signed) {
      await _failSync(request, SyncErrorCodes.badSignature);
      return;
    }
    if (_seenNonces.contains(nonce)) {
      await _failSync(request, SyncErrorCodes.replayNonce);
      return;
    }
    Uint8List clear;
    try {
      clear = await open(key, EncryptedPayload.decode(utf8.decode(rawBody)));
    } on Object {
      await _failSync(request, SyncErrorCodes.badRequest);
      return;
    }
    SyncRequest syncRequest;
    String callerDeviceId = '';
    try {
      final Object? decoded = jsonDecode(utf8.decode(clear));
      if (decoded is! Map) {
        await _failSync(request, SyncErrorCodes.badRequest);
        return;
      }
      final Map<String, Object?> clearMap = _stringKeyed(decoded);
      syncRequest = SyncRequest.fromJson(clearMap);
      final Object? caller = clearMap['deviceId'];
      callerDeviceId = caller is String ? caller : '';
    } on FormatException {
      await _failSync(request, SyncErrorCodes.badRequest);
      return;
    }
    if (syncRequest.v != protocolVersion) {
      await _failSync(request, SyncErrorCodes.badVersion);
      return;
    }
    _rememberNonce(nonce);
    final SyncResponse response =
        await handler(SyncRequestWithCaller(syncRequest, callerDeviceId));
    await _writeJson(request, HttpStatus.ok, response.toJson());
  }

  void _rememberNonce(String nonce) {
    _seenNonces.add(nonce);
    while (_seenNonces.length > rememberedNonceCapacity) {
      _seenNonces.removeAt(0);
    }
  }

  Future<void> _failPair(HttpRequest request, String error) {
    final int status = error == SyncErrorCodes.badPassword
        ? HttpStatus.unauthorized
        : HttpStatus.badRequest;
    return _writeJson(request, status, PairResponse.failure(error).toJson());
  }

  Future<void> _failSync(HttpRequest request, String error) {
    // Malformed or unreadable payloads are client errors; authentication and
    // anti-replay failures are 401 so callers can tell the two apart.
    final bool isClientError =
        error == SyncErrorCodes.badRequest || error == SyncErrorCodes.badVersion;
    final int status = isClientError
        ? HttpStatus.badRequest
        : HttpStatus.unauthorized;
    return _writeJson(request, status, SyncResponse.failure(error).toJson());
  }

  Future<void> _writeMethodNotAllowed(HttpRequest request) {
    return _writeJson(
      request,
      HttpStatus.methodNotAllowed,
      <String, Object?>{'ok': false, 'error': SyncErrorCodes.badRequest},
    );
  }

  Future<void> _writeJson(
    HttpRequest request,
    int status,
    Map<String, Object?> body,
  ) async {
    final HttpResponse response = request.response;
    response.statusCode = status;
    response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<void> _writeBestEffort(
    HttpRequest request,
    int status,
    Map<String, Object?> body,
  ) async {
    try {
      await _writeJson(request, status, body);
    } on Object {
      // The peer already went away; nothing left to do.
    }
  }

  static Future<SyncResponse> _echoHandler(SyncRequest request) async {
    return SyncResponse(cursor: request.cursor, applied: request.ops.length);
  }
}

/// HTTP sync client: every request is bounded by [timeout].
class SyncClient {
  /// Creates a client.
  ///
  /// [timeout] bounds ordinary requests, [pairTimeout] bounds pairing. The
  /// two are separate because pairing makes the peer run a key derivation and
  /// therefore needs a much wider budget than an ordinary request.
  SyncClient({
    this.timeout = const Duration(milliseconds: defaultRequestTimeoutMs),
    this.pairTimeout = const Duration(milliseconds: defaultPairTimeoutMs),
  });

  /// Maximum duration of a single request.
  final Duration timeout;

  /// Maximum duration of a single pairing request.
  ///
  /// Defaults to [defaultPairTimeoutMs]. Pass [timeout] here to give pairing
  /// the same budget as an ordinary request.
  final Duration pairTimeout;

  late final HttpClient _client = HttpClient()..connectionTimeout = timeout;

  /// Releases pooled connections.
  void close() {
    _client.close(force: true);
  }

  /// Reads the peer's identity without authenticating.
  Future<HelloResult> hello(String host, int port) async {
    final _HttpReply reply = await _send(
      method: 'GET',
      host: host,
      port: port,
      path: helloPath,
    );
    final HelloResponse response = HelloResponse.fromJson(reply.json);
    return HelloResult(
      ok: reply.statusCode == HttpStatus.ok && response.ok,
      deviceId: response.deviceId,
      machineCode: response.machineCode,
      protocolVersion: response.protocolVersion,
    );
  }

  /// Pairs with the peer and derives the session key from the returned salt.
  ///
  /// The clear-text [password] appears in this request body only; it is never
  /// placed in an exception message or a log line.
  Future<PairResult> pair({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String deviceId,
    String displayName = '',
  }) async {
    final PairRequest request = PairRequest(
      machineCode: machineCode,
      password: password,
      deviceId: deviceId,
      displayName: displayName,
      nonce: randomNonceHex(),
    );
    final _HttpReply reply = await _send(
      method: 'POST',
      host: host,
      port: port,
      path: pairPath,
      body: utf8.encode(jsonEncode(request.toJson())),
      timeout: pairTimeout,
    );
    final PairResponse response = PairResponse.fromJson(reply.json);
    if (!response.ok) {
      return PairResult.failure(response.error ?? SyncErrorCodes.badRequest);
    }
    final String? salt = response.salt;
    if (salt == null || salt.isEmpty) {
      throw SyncTransportException(
        'pairing reply carried no salt',
        statusCode: reply.statusCode,
      );
    }
    final Uint8List sessionKey = await deriveKey(password, base64Decode(salt));
    // 解不开一律当「对方没配置」：配置送达是增益，不许把配对本身弄失败。
    WebDavSeed? peerSeed;
    try {
      peerSeed = await openWebDavSeed(sessionKey, response.webdav);
    } on Object {
      peerSeed = null;
    }
    return PairResult.ok(
      deviceId: response.deviceId ?? '',
      machineCode: response.machineCode ?? '',
      salt: salt,
      sessionKey: sessionKey,
      webDavSeed: peerSeed,
    );
  }

  /// 把本端 WebDAV 配置加密投递给刚配对成功的对端。
  ///
  /// 复用配对已建立的 [sessionKey] 做 AES-256-GCM 封装，请求体里没有口令、
  /// 没有地址明文；对端靠能否解开它来认证调用方。
  ///
  /// 旧版对端会以 `badPassword` 拒绝，或根本没有 sink；这两种情况都只返回
  /// `false`，不抛异常 —— 配对已经成立，配置没送到不该回滚它。
  Future<bool> deliverWebDavSeed({
    required String host,
    required int port,
    required String deviceId,
    required String machineCode,
    required Uint8List sessionKey,
    required WebDavSeed seed,
  }) async {
    if (seed.isEmpty) {
      return false;
    }
    final Map<String, Object?> body = PairSeedDelivery(
      deviceId: deviceId,
      nonce: randomNonceHex(),
      machineCode: machineCode,
      webdav: await sealWebDavSeed(sessionKey, seed),
    ).toJson();
    try {
      final _HttpReply reply = await _send(
        method: 'POST',
        host: host,
        port: port,
        path: pairPath,
        body: utf8.encode(jsonEncode(body)),
        timeout: pairTimeout,
      );
      return reply.statusCode == HttpStatus.ok && reply.json['ok'] == true;
    } on Object {
      return false;
    }
  }

  /// Sends one sealed batch and verifies the peer's HMAC.
  ///
  /// [nonce] is normally generated per call; passing one explicitly exists for
  /// the anti-replay negative control.
  ///
  /// [deviceId] tells the peer who is calling so it can look up the matching
  /// `sync_peer` row; it travels as one extra clear-text JSON key inside the
  /// sealed body (read back with [callerDeviceIdOf]).
  Future<SyncResult> sync({
    required String host,
    required int port,
    required Uint8List sessionKey,
    SyncCursor cursor = SyncCursor.empty,
    List<SyncOp> ops = const <SyncOp>[],
    String? deviceId,
    String? nonce,
  }) async {
    final SyncRequest request = SyncRequest(cursor: cursor, ops: ops);
    final Map<String, Object?> requestJson = <String, Object?>{
      ...request.toJson(),
    };
    final String? callerId = deviceId;
    if (callerId != null && callerId.isNotEmpty) {
      requestJson['deviceId'] = callerId;
    }
    final EncryptedPayload sealedBody = await seal(
      sessionKey,
      Uint8List.fromList(utf8.encode(jsonEncode(requestJson))),
    );
    final List<int> body = utf8.encode(sealedBody.encode());
    final String requestNonce = nonce ?? randomNonceHex();
    final String signature = await signBody(sessionKey, body);
    final _HttpReply reply = await _send(
      method: 'POST',
      host: host,
      port: port,
      path: syncPath,
      body: body,
      headers: <String, String>{
        nonceHeader: requestNonce,
        signatureHeader: signature,
      },
    );
    final SyncResponse response = SyncResponse.fromJson(reply.json);
    return SyncResult(
      ok: reply.statusCode == HttpStatus.ok && response.ok,
      cursor: response.cursor,
      applied: response.applied,
      conflicts: response.conflicts,
      ops: response.ops,
      error: response.error,
      statusCode: reply.statusCode,
    );
  }

  Future<_HttpReply> _send({
    required String method,
    required String host,
    required int port,
    required String path,
    List<int>? body,
    Map<String, String> headers = const <String, String>{},
    Duration? timeout,
  }) async {
    final Duration budget = timeout ?? this.timeout;
    try {
      return await _perform(
        method: method,
        host: host,
        port: port,
        path: path,
        body: body,
        headers: headers,
      ).timeout(budget);
    } on TimeoutException catch (error) {
      throw SyncTimeoutException(
        '$method $path to $host:$port exceeded '
        '${budget.inMilliseconds} ms',
        error,
      );
    } on SocketException catch (error) {
      throw SyncTransportException(
        'could not reach $host:$port: ${error.message}',
        cause: error,
      );
    } on HttpException catch (error) {
      throw SyncTransportException(
        'http failure talking to $host:$port: ${error.message}',
        cause: error,
      );
    }
  }

  Future<_HttpReply> _perform({
    required String method,
    required String host,
    required int port,
    required String path,
    List<int>? body,
    required Map<String, String> headers,
  }) async {
    final Uri uri = Uri(scheme: 'http', host: host, port: port, path: path);
    final HttpClientRequest request = await _client.openUrl(method, uri);
    for (final MapEntry<String, String> header in headers.entries) {
      request.headers.set(header.key, header.value);
    }
    if (body != null) {
      request.headers.contentType = ContentType(
        'application',
        'json',
        charset: 'utf-8',
      );
      request.add(body);
    }
    final HttpClientResponse response = await request.close();
    final String text = await utf8.decoder.bind(response).join();
    Object? decoded;
    if (text.isNotEmpty) {
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        throw SyncTransportException(
          'reply from $host:$port was not JSON',
          statusCode: response.statusCode,
        );
      }
    }
    return _HttpReply(
      statusCode: response.statusCode,
      json: decoded is Map
          ? _stringKeyed(decoded)
          : <String, Object?>{},
    );
  }
}

class _HttpReply {
  const _HttpReply({required this.statusCode, required this.json});

  final int statusCode;
  final Map<String, Object?> json;
}

Future<List<int>> _readBody(HttpRequest request) {
  return request.fold<List<int>>(<int>[], (
    List<int> accumulator,
    List<int> chunk,
  ) {
    accumulator.addAll(chunk);
    return accumulator;
  });
}

Map<String, Object?> _stringKeyed(Map<Object?, Object?> source) {
  return source.map(
    (Object? key, Object? value) =>
        MapEntry<String, Object?>(key.toString(), value),
  );
}

/// A [SyncRequest] that also remembers which device sent it.
///
/// The wire type lives in `protocol.dart` and is deliberately left untouched;
/// the transport adds the caller identity on top of it instead. Handlers
/// registered through [SyncServer] always receive this subtype, so
/// [callerDeviceIdOf] is the supported way to read the caller.
class SyncRequestWithCaller extends SyncRequest {
  /// Wraps [request], recording who sent it.
  SyncRequestWithCaller(SyncRequest request, this.callerDeviceId)
      : super(v: request.v, cursor: request.cursor, ops: request.ops);

  /// Device identifier the caller put in its request body.
  ///
  /// Empty when an older client sent no `deviceId` key; the receiver must then
  /// treat the caller as unknown instead of guessing.
  final String callerDeviceId;
}

/// Reads the caller device identifier carried by [request].
///
/// Returns an empty string for a bare [SyncRequest] (a handler invoked
/// directly in tests, or a client that predates the field).
String callerDeviceIdOf(SyncRequest request) {
  return request is SyncRequestWithCaller ? request.callerDeviceId : '';
}