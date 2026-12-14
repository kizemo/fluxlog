// WebDAV 服务端夹具（B81-W2F）
//
// 做什么：起一个**内存版**最小 WebDAV 服务端，真实处理
//   OPTIONS / PROPFIND / MKCOL / PUT / GET / HEAD / DELETE / MOVE，
//   支持 Basic 认证开关与故障状态码注入（401 / 403 / 404 / 507），
//   并把「服务端实际持有的字节」暴露给断言（供「密文自证」判据使用）。
// 判据：
//   - 只依赖 dart:io + dart:convert ⇒ tools/gates/g9webdav/*.dart 可用相对路径 import；
//   - 文件内容只在内存（Map<String, List<int>>），不落盘、不产生仓库外文件；
//   - 监听 InternetAddress.loopbackIPv4，端口 0 = 系统分配（测试不得硬编码端口）；
//   - 故障注入命中时先返回状态码、不落任何字节 ⇒ 坏样本不污染服务端内容。

import 'dart:convert';
import 'dart:io';

/// 认证模式。
enum WebDavAuthMode {
  /// 不校验任何凭据。
  none,

  /// 除 OPTIONS 外的所有方法都要求 `Authorization: Basic base64(user:password)`。
  requireBasic,

  /// 一律 401（模拟「服务器只认口令不认账号」等场景）。
  rejectAll,
}

/// 故障注入。
enum WebDavFault {
  /// 不注入故障。
  none,

  /// 写操作返回 404。
  notFound,

  /// 写操作返回 403。
  forbidden,

  /// 写操作返回 507。
  insufficientStorage,

  /// 写操作返回 401。
  unauthorized,
}

/// 认证挑战响应头。
const Map<String, String> _challengeHeaders = <String, String>{
  'www-authenticate': 'Basic realm="fluxlog-fixture"',
};

/// 405 的 `Allow` 响应头。
const Map<String, String> _allowHeaders = <String, String>{
  'allow': 'OPTIONS, PROPFIND, MKCOL, PUT, GET, HEAD, DELETE, MOVE',
};

/// OPTIONS 的 `DAV` 响应头（声明支持 PROPFIND 与 MOVE）。
const Map<String, String> _optionsHeaders = <String, String>{'dav': '1, 2'};

/// 207 Multi-Status（不用 HttpStatus，避免依赖 SDK 常量名）。
const int _multiStatus = 207;

/// 507 Insufficient Storage。
const int _insufficientStorage = 507;

/// PROPFIND 里固定的 `getlastmodified`，避免测试因时间漂移 flake。
const String _lastModified = 'Wed, 01 Jan 2025 00:00:00 GMT';

/// XML 响应类型。
const String _xmlContentType = 'application/xml; charset=utf-8';

/// 文件下载响应类型。
const String _binaryContentType = 'application/octet-stream';

/// 最小 WebDAV 服务端夹具：内存存文件、可开关认证、可注入故障状态码。
class WebDavFixture {
  HttpServer? _server;

  /// 持有服务循环的 Future，避免 `unawaited_futures` 告警。
  Future<void>? _serving;

  WebDavAuthMode _authMode = WebDavAuthMode.none;
  WebDavFault _fault = WebDavFault.none;
  String _user = '';
  String _password = '';

  /// 文件路径（规范形式）→ 字节。
  final Map<String, List<int>> _files = <String, List<int>>{};

  /// 目录集合（规范形式；根为 `''`，无前导/尾随斜杠）。
  final Set<String> _dirs = <String>{''};

  /// 请求日志（`METHOD /dav/path`，诊断与鉴别性断言用）。
  final List<String> _log = <String>[];

  /// 带请求头的完整记录；与 [_log] 分开，[requestLog] 的文本契约保持不变。
  final List<WebDavRequestRecord> _records = <WebDavRequestRecord>[];

  /// 真正处理请求前的钩子（方法, 路径），用于在测试里插入并发写的时序。
  Future<void> Function(String method, String path)? beforeRequest;

  int _count = 0;

  /// 启动夹具；[port] 传 0 表示由系统分配空闲端口。
  Future<void> start({int port = 0}) async {
    if (_server != null) {
      throw StateError('WebDavFixture 已经启动，不能重复 start()');
    }
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      port,
    );
    _server = server;
    _serving = _serve(server);
  }

  /// 已绑定的端口（start 之后有效）。
  int get port {
    final HttpServer? server = _server;
    if (server == null) {
      throw StateError('WebDavFixture 尚未启动，port 不可用');
    }
    return server.port;
  }

  /// 根地址，例如 `http://127.0.0.1:53124/dav/`。
  Uri get rootUri => Uri.parse('http://127.0.0.1:$port/dav/');

  /// 把相对路径拼到根下并做 URL 编码（[path] 以 '/' 开头则视为相对根；以 '/' 结尾则视为目录）。
  Uri uriFor(String path) {
    final String canonical = _canonical(path);
    final bool asDir = path.trim().endsWith('/') && canonical.isNotEmpty;
    if (canonical.isEmpty) {
      return rootUri;
    }
    final String encoded = canonical
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return rootUri.resolve(asDir ? '$encoded/' : encoded);
  }

  /// 停止夹具（幂等）。
  Future<void> stop() async {
    final HttpServer? server = _server;
    final Future<void>? serving = _serving;
    _server = null;
    _serving = null;
    if (server != null) {
      await server.close(force: true);
    }
    if (serving != null) {
      await serving;
    }
  }

  /// 设置认证模式；[WebDavAuthMode.requireBasic] 时必须携带正确的 Basic 凭据。
  void setAuthMode(WebDavAuthMode mode) {
    _authMode = mode;
  }

  /// 设置注入的故障状态码；非 none 时对**写操作**返回该状态码。
  void setFault(WebDavFault fault) {
    _fault = fault;
  }

  /// 设置正确口令（[WebDavAuthMode.requireBasic] 模式下用）。
  void setCredentials({required String user, required String password}) {
    _user = user;
    _password = password;
  }

  /// 服务端当前持有的全部文件（路径 → 字节），用于「密文自证」断言。
  Map<String, List<int>> files() {
    return <String, List<int>>{
      for (final MapEntry<String, List<int>> entry in _files.entries)
        entry.key: List<int>.of(entry.value),
    };
  }

  /// 服务端收到的请求日志（方法 + 路径），用于鉴别性断言。
  List<String> requestLog() => List<String>.of(_log);

  /// 带请求头的请求记录（副本，调用方随便改）。
  List<WebDavRequestRecord> requests() => List<WebDavRequestRecord>.of(_records);

  /// 请求计数。
  int get requestCount => _count;

  /// 读取服务端文件字节；不存在抛 [StateError]。
  Future<List<int>> read(String path) async {
    final List<int>? bytes = _files[_canonical(path)];
    if (bytes == null) {
      throw StateError('WebDavFixture 中不存在文件：$path');
    }
    return List<int>.of(bytes);
  }

  /// 直接写入服务端文件（绕过协议，用于构造坏样本）；父目录自动补齐。
  Future<void> writeRaw(String path, List<int> bytes) async {
    final String canonical = _canonical(path);
    if (canonical.isEmpty) {
      throw ArgumentError.value(path, 'path', '不能用 writeRaw 写根目录');
    }
    if (_dirs.contains(canonical)) {
      throw ArgumentError.value(path, 'path', '同名目录已存在，不能写文件');
    }
    _dirs.addAll(_ancestorsOf(canonical));
    _files[canonical] = List<int>.of(bytes);
  }

  /// 文件是否存在于服务端。
  Future<bool> exists(String path) async => _files.containsKey(_canonical(path));

  /// 列目录下的子项名（不含目录自身；子目录带尾随 '/'）。
  Future<List<String>> list(String dirPath) async {
    final String canonical = _canonical(dirPath);
    if (!_dirs.contains(canonical)) {
      throw StateError('WebDavFixture 中不存在目录：$dirPath');
    }
    return _childrenOf(canonical);
  }

  // ---------------------------------------------------------------------------
  // 服务循环与请求分发
  // ---------------------------------------------------------------------------

  Future<void> _serve(HttpServer server) async {
    await for (final HttpRequest request in server) {
      try {
        await _handle(request);
      } on Object catch (error) {
        // 单请求失败不得拖垮整个夹具；诊断信息进 requestLog()。
        _log.add('ERROR ${request.method} ${request.uri.path}: $error');
      }
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final HttpResponse response = request.response;
    _count += 1;
    _log.add('${request.method} ${request.uri.path}');

    final Map<String, String> headerMap = <String, String>{};
    request.headers.forEach((String name, List<String> values) {
      headerMap[name.toLowerCase()] = values.join(',');
    });
    _records.add(
      WebDavRequestRecord(
        method: request.method,
        path: request.uri.path,
        headers: headerMap,
      ),
    );

    final List<String> segments = request.uri.pathSegments;
    final bool underRoot = segments.isNotEmpty && segments.first == 'dav';
    final String path = underRoot
        ? segments.skip(1).where((String s) => s.isNotEmpty).join('/')
        : '';

    // 1) 认证（先于故障注入，保证 401 语义稳定）。
    if (_authMode == WebDavAuthMode.rejectAll) {
      await _drain(request);
      await _respond(response, HttpStatus.unauthorized, headers: _challengeHeaders);
      return;
    }
    if (request.method == 'OPTIONS') {
      await _respond(response, HttpStatus.ok, headers: _optionsHeaders);
      return;
    }
    if (_authMode == WebDavAuthMode.requireBasic && !_isAuthorized(request)) {
      await _drain(request);
      await _respond(response, HttpStatus.unauthorized, headers: _challengeHeaders);
      return;
    }

    // 2) 故障注入只作用于写类方法，且先返回状态码、不落字节。
    final int? faultStatus = _faultStatusFor(request.method);
    if (faultStatus != null) {
      await _drain(request);
      await _respond(
        response,
        faultStatus,
        headers: faultStatus == HttpStatus.unauthorized
            ? _challengeHeaders
            : const <String, String>{},
      );
      return;
    }

    // 越界路径一律 400：既包括不以 `dav` 开头的路径，也包括 Dart 的 HttpServer
    // 在解析请求行时就归一化掉点段后落出的根外路径（`/dav/../evil/` 会变成
    // `/evil/`）。根内的缺失路径仍由各 handler 自己回 404。
    if (!underRoot) {
      await _drain(request);
      await _respond(response, HttpStatus.badRequest);
      return;
    }

    // 点段（`.` / `..`）不属于任何布局，真实服务器回 400。放在认证与故障注入
    // 之后、方法分发之前，保住 401 语义。
    //
    // 本机实测：Dart 的 HttpServer 在解析请求行时就把字面 `..` 与编码后的
    // `%2e%2e` 一起归一化，这里通常收不到点段；分支保留作纵深防御，将来底层
    // 解析行为变化时仍不会走出 `dav` 根。
    for (final String segment in segments) {
      if (segment == '.' || segment == '..') {
        await _drain(request);
        await _respond(response, HttpStatus.badRequest);
        return;
      }
    }

    final Future<void> Function(String method, String path)? hook = beforeRequest;
    if (hook != null) {
      await hook(request.method, request.uri.path);
    }

    switch (request.method) {
      case 'PROPFIND':
        await _handlePropfind(request, response, path);
      case 'MKCOL':
        await _handleMkcol(request, response, path);
      case 'PUT':
        await _handlePut(request, response, path);
      case 'GET':
        await _handleGet(response, path, withBody: true);
      case 'HEAD':
        await _handleGet(response, path, withBody: false);
      case 'DELETE':
        await _handleDelete(request, response, path);
      case 'MOVE':
        await _handleMove(request, response, path);
      default:
        await _drain(request);
        await _respond(
          response,
          HttpStatus.methodNotAllowed,
          headers: _allowHeaders,
        );
    }
  }

  // ---------------------------------------------------------------------------
  // 各协议方法
  // ---------------------------------------------------------------------------

  Future<void> _handlePropfind(
    HttpRequest request,
    HttpResponse response,
    String path,
  ) async {
    await _drain(request);
    if (!_isDir(path) && !_isFile(path)) {
      await _respond(response, HttpStatus.notFound);
      return;
    }
    final String depth = (request.headers.value('depth') ?? '1').trim();
    final bool includeChildren = _isDir(path) && depth != '0';
    final List<String> targets = <String>[path];
    if (includeChildren) {
      for (final String child in _childrenOf(path)) {
        targets.add(_join(path, child));
      }
    }
    final StringBuffer xml = StringBuffer()
      ..write('<?xml version="1.0" encoding="utf-8"?>\n')
      ..write('<d:multistatus xmlns:d="DAV:">\n');
    for (final String target in targets) {
      final bool isDir = _isDir(target);
      xml
        ..write('  <d:response>\n')
        ..write('    <d:href>${_hrefFor(target)}</d:href>\n')
        ..write('    <d:propstat>\n')
        ..write('      <d:prop>\n')
        ..write('        <d:resourcetype>')
        ..write(isDir ? '<d:collection/>' : '')
        ..write('</d:resourcetype>\n')
        ..write('        <d:getcontentlength>')
        ..write(isDir ? 0 : (_files[target]?.length ?? 0))
        ..write('</d:getcontentlength>\n')
        ..write('        <d:getlastmodified>$_lastModified</d:getlastmodified>\n')
        ..write('      </d:prop>\n')
        ..write('      <d:status>HTTP/1.1 200 OK</d:status>\n')
        ..write('    </d:propstat>\n')
        ..write('  </d:response>\n');
    }
    xml.write('</d:multistatus>\n');
    await _respond(
      response,
      _multiStatus,
      body: utf8.encode(xml.toString()),
      contentType: _xmlContentType,
    );
  }

  Future<void> _handleMkcol(
    HttpRequest request,
    HttpResponse response,
    String path,
  ) async {
    await _drain(request);
    if (path.isEmpty || _isDir(path) || _isFile(path)) {
      await _respond(response, HttpStatus.methodNotAllowed);
      return;
    }
    if (!_isDir(_parentOf(path))) {
      await _respond(response, HttpStatus.conflict);
      return;
    }
    _dirs.add(path);
    await _respond(response, HttpStatus.created);
  }

  Future<void> _handlePut(
    HttpRequest request,
    HttpResponse response,
    String path,
  ) async {
    final List<int>? body = await _readBody(request);
    if (body == null) {
      await _respond(response, HttpStatus.badRequest);
      return;
    }
    if (path.isEmpty || _isDir(path) || !_isDir(_parentOf(path))) {
      await _respond(response, HttpStatus.conflict);
      return;
    }
    final bool existed = _files.containsKey(path);
    _files[path] = body;
    await _respond(
      response,
      existed ? HttpStatus.noContent : HttpStatus.created,
    );
  }

  Future<void> _handleGet(
    HttpResponse response,
    String path, {
    required bool withBody,
  }) async {
    final List<int>? bytes = _files[path];
    if (bytes == null) {
      await _respond(response, HttpStatus.notFound);
      return;
    }
    await _respond(
      response,
      HttpStatus.ok,
      body: List<int>.of(bytes),
      contentType: _binaryContentType,
      omitBody: !withBody,
    );
  }

  Future<void> _handleDelete(
    HttpRequest request,
    HttpResponse response,
    String path,
  ) async {
    await _drain(request);
    if (_isFile(path)) {
      _files.remove(path);
      await _respond(response, HttpStatus.noContent);
      return;
    }
    if (_isDir(path) && path.isNotEmpty) {
      _removeTree(path);
      await _respond(response, HttpStatus.noContent);
      return;
    }
    await _respond(response, HttpStatus.notFound);
  }

  Future<void> _handleMove(
    HttpRequest request,
    HttpResponse response,
    String path,
  ) async {
    await _drain(request);
    if (!_isFile(path) && !_isDir(path)) {
      await _respond(response, HttpStatus.notFound);
      return;
    }
    final String rawDestination = (request.headers.value('destination') ?? '').trim();
    if (rawDestination.isEmpty) {
      await _respond(response, HttpStatus.badRequest);
      return;
    }
    final String target = _canonicalFromDestination(rawDestination);
    if (target.isEmpty) {
      await _respond(response, HttpStatus.badRequest);
      return;
    }
    if (_isDir(target) || _isFile(target)) {
      await _respond(response, HttpStatus.preconditionFailed);
      return;
    }
    if (!_isDir(_parentOf(target))) {
      await _respond(response, HttpStatus.conflict);
      return;
    }
    if (_isFile(path)) {
      final List<int>? bytes = _files.remove(path);
      if (bytes != null) {
        _files[target] = bytes;
      }
    } else {
      _moveTree(path, target);
    }
    await _respond(response, HttpStatus.created);
  }

  // ---------------------------------------------------------------------------
  // 读请求体 / 写响应
  // ---------------------------------------------------------------------------

  /// 读完请求体；读失败或与 `Content-Length` 不符时返回 null（调用方回 400）。
  Future<List<int>?> _readBody(HttpRequest request) async {
    final int declared = request.contentLength;
    final List<int> bytes;
    try {
      bytes = await request.fold<List<int>>(
        <int>[],
        (List<int> accumulator, List<int> chunk) => accumulator..addAll(chunk),
      );
    } on Object catch (error) {
      _log.add('ERROR body ${request.method} ${request.uri.path}: $error');
      return null;
    }
    if (declared >= 0 && bytes.length != declared) {
      return null;
    }
    return bytes;
  }

  /// 丢弃请求体（保持连接干净，失败也无所谓）。
  Future<void> _drain(HttpRequest request) async {
    try {
      await request.drain<void>();
    } on Object catch (error) {
      _log.add('ERROR drain ${request.method} ${request.uri.path}: $error');
    }
  }

  Future<void> _respond(
    HttpResponse response,
    int status, {
    List<int>? body,
    String? contentType,
    Map<String, String> headers = const <String, String>{},
    bool omitBody = false,
  }) async {
    response.statusCode = status;
    for (final MapEntry<String, String> entry in headers.entries) {
      response.headers.set(entry.key, entry.value);
    }
    if (contentType != null) {
      response.headers.set(HttpHeaders.contentTypeHeader, contentType);
    }
    if (body != null) {
      response.contentLength = body.length;
      if (!omitBody) {
        response.add(body);
      }
    } else if (status != HttpStatus.noContent) {
      response.contentLength = 0;
    }
    await response.close();
  }

  // ---------------------------------------------------------------------------
  // 认证
  // ---------------------------------------------------------------------------

  bool _isAuthorized(HttpRequest request) {
    final String? header =
        request.headers.value(HttpHeaders.authorizationHeader);
    if (header == null) {
      return false;
    }
    const String prefix = 'Basic ';
    if (!header.startsWith(prefix)) {
      return false;
    }
    final String decoded;
    try {
      decoded = utf8.decode(base64.decode(header.substring(prefix.length).trim()));
    } on FormatException {
      return false;
    }
    return decoded == '$_user:$_password';
  }

  int? _faultStatusFor(String method) {
    const Set<String> writeMethods = <String>{'PUT', 'MKCOL', 'MOVE', 'DELETE'};
    if (_fault == WebDavFault.none || !writeMethods.contains(method)) {
      return null;
    }
    switch (_fault) {
      case WebDavFault.notFound:
        return HttpStatus.notFound;
      case WebDavFault.forbidden:
        return HttpStatus.forbidden;
      case WebDavFault.insufficientStorage:
        return _insufficientStorage;
      case WebDavFault.unauthorized:
        return HttpStatus.unauthorized;
      case WebDavFault.none:
        return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 内存状态与路径工具
  // ---------------------------------------------------------------------------

  /// 规范路径：去掉空段与首段 `dav`，无前导/尾随斜杠；根 = `''`。
  String _canonical(String raw) {
    final List<String> segments = raw
        .trim()
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList();
    if (segments.isNotEmpty && segments.first == 'dav') {
      segments.removeAt(0);
    }
    return segments.join('/');
  }

  /// 从 MOVE 的 `Destination` 头解析目标路径（支持绝对 URL 与纯路径）。
  String _canonicalFromDestination(String raw) {
    final Uri? uri = Uri.tryParse(raw);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final List<String> segments = uri.pathSegments
          .where((String segment) => segment.isNotEmpty)
          .toList();
      if (segments.isNotEmpty && segments.first == 'dav') {
        segments.removeAt(0);
      }
      return segments.join('/');
    }
    return _canonical(raw);
  }

  bool _isDir(String path) => _dirs.contains(path);

  bool _isFile(String path) => _files.containsKey(path);

  String _parentOf(String path) {
    final int index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index);
  }

  /// 某路径的全部祖先目录（不含自身、含根 `''`）。
  Set<String> _ancestorsOf(String path) {
    final Set<String> result = <String>{};
    String current = path;
    while (_parentOf(current).isNotEmpty) {
      current = _parentOf(current);
      result.add(current);
    }
    return result;
  }

  /// 目录的直属子项名；子目录带尾随 '/'。
  List<String> _childrenOf(String dir) {
    final String prefix = dir.isEmpty ? '' : '$dir/';
    final Set<String> names = <String>{};
    for (final String path in <String>[..._files.keys, ..._dirs]) {
      if (path.isEmpty || !path.startsWith(prefix) || path == dir) {
        continue;
      }
      final String rest = path.substring(prefix.length);
      if (rest.isEmpty) {
        continue;
      }
      final int cut = rest.indexOf('/');
      final bool isDir = cut != -1 || _dirs.contains(path);
      final String name = cut == -1 ? rest : rest.substring(0, cut);
      names.add(isDir ? '$name/' : name);
    }
    final List<String> sorted = names.toList()..sort();
    return sorted;
  }

  /// 把「子项名（可能带尾随 '/'）」拼回相对根的路径（不带尾随斜杠）。
  String _join(String dir, String child) {
    final String name = child.endsWith('/')
        ? child.substring(0, child.length - 1)
        : child;
    return dir.isEmpty ? name : '$dir/$name';
  }

  /// PROPFIND 的 `<d:href>`：URL 编码，目录带尾随 '/'。
  String _hrefFor(String path) {
    if (path.isEmpty) {
      return '/dav/';
    }
    final String encoded = path
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return '/dav/$encoded${_isDir(path) ? '/' : ''}';
  }

  void _removeTree(String dir) {
    final String prefix = '$dir/';
    _files.removeWhere((String path, List<int> _) => path.startsWith(prefix));
    _dirs.removeWhere(
      (String path) => path == dir || path.startsWith(prefix),
    );
  }

  void _moveTree(String from, String to) {
    final String prefix = '$from/';
    final List<String> fileKeys = _files.keys
        .where((String key) => key.startsWith(prefix))
        .toList()
      ..sort();
    for (final String key in fileKeys) {
      final List<int>? bytes = _files.remove(key);
      if (bytes == null) {
        continue;
      }
      _files['$to${key.substring(from.length)}'] = bytes;
    }
    final List<String> dirKeys = _dirs
        .where((String key) => key == from || key.startsWith(prefix))
        .toList()
      ..sort();
    for (final String key in dirKeys) {
      _dirs.remove(key);
      _dirs.add(key == from ? to : '$to${key.substring(from.length)}');
    }
  }
}

/// 一条带请求头的请求记录（头名统一小写）。
///
/// [WebDavFixture.requestLog] 只给 `METHOD path` 文本；需要断言 `Destination` /
/// `Overwrite` 这类头真的发出去了，就读 [WebDavFixture.requests]。
class WebDavRequestRecord {
  /// 创建一条记录。
  const WebDavRequestRecord({
    required this.method,
    required this.path,
    required this.headers,
  });

  /// HTTP 方法。
  final String method;

  /// 请求路径（含 `/dav` 前缀，不含量查询）。
  final String path;

  /// 请求头，头名已转小写，多值用 `,` 连接。
  final Map<String, String> headers;
}
