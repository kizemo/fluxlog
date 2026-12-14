// B81-W2F · WebDAV 夹具自测
//
// 做什么：对 test/support/webdav_fixture_server.dart 造的最小 WebDAV 服务端
//   逐条坐实协议语义（PROPFIND / MKCOL / PUT / GET / HEAD / DELETE / MOVE）、
//   认证开关、故障注入与「服务端真实字节」可断言性。
// 判据：每条用例都同时跑「好样本」与「坏样本」，禁止只断言「0 命中」——
//   好样本必须命中、坏样本必须不命中，否则用例无鉴别力。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'support/webdav_fixture_server.dart';

void main() {
  group('webdav fixture · propfind', () {
    test('propfind depth 1 lists written files and subdirectories', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      await fixture.writeRaw('notes.txt', utf8.encode('hello'));
      await fixture.writeRaw('sub/leaf.txt', utf8.encode('leaf'));
      expect((await _send(client, 'MKCOL', fixture.uriFor('sub2/'))).status, 201);

      final _Probe deep = await _probe(
        client,
        'PROPFIND',
        fixture.rootUri,
        headers: <String, String>{'depth': '1'},
      );
      expect(deep.status, 207);
      expect(deep.text, contains('<d:href>/dav/notes.txt</d:href>'));
      expect(deep.text, contains('<d:href>/dav/sub/</d:href>'));
      expect(deep.text, contains('<d:href>/dav/sub2/</d:href>'));
      expect(deep.text, contains('<d:resourcetype><d:collection/></d:resourcetype>'));

      // 坏样本：Depth: 0 只报自身，子项一律不可见。
      final _Probe shallow = await _probe(
        client,
        'PROPFIND',
        fixture.rootUri,
        headers: <String, String>{'depth': '0'},
      );
      expect(shallow.status, 207);
      expect(shallow.text, contains('<d:href>/dav/</d:href>'));
      expect(shallow.text, isNot(contains('notes.txt')));
      expect(shallow.text, isNot(contains('sub/')));
    });

    test('propfind returns 404 for a missing directory', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      await fixture.writeRaw('present/leaf.txt', <int>[1]);

      final _Probe hit = await _probe(
        client,
        'PROPFIND',
        fixture.uriFor('present/'),
        headers: <String, String>{'depth': '1'},
      );
      expect(hit.status, 207);
      expect(hit.text, contains('/dav/present/leaf.txt'));

      final _Probe miss = await _probe(
        client,
        'PROPFIND',
        fixture.uriFor('absent/'),
        headers: <String, String>{'depth': '1'},
      );
      expect(miss.status, 404);
      expect(miss.bytes, isEmpty);
    });
  });

  group('webdav fixture · put/get/head', () {
    test('put stores bytes and get returns them byte for byte', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      final List<int> payload = <int>[0, 1, 2, 127, 128, 254, 255, 13, 10];

      // 好样本：新建 201，覆盖 204。
      expect(
        (await _send(client, 'PUT', fixture.uriFor('blob.bin'), body: payload))
            .status,
        201,
      );
      final _Probe fetched =
          await _probe(client, 'GET', fixture.uriFor('blob.bin'));
      expect(fetched.status, 200);
      expect(fetched.bytes, payload);
      expect(fetched.headers.value('content-length'), '${payload.length}');
      expect(await fixture.read('blob.bin'), payload);

      final List<int> shorter = utf8.encode('overwritten');
      expect(
        (await _send(client, 'PUT', fixture.uriFor('blob.bin'), body: shorter))
            .status,
        204,
      );
      expect(await fixture.read('blob.bin'), shorter);

      // HEAD：头同 GET，但不带体。
      final _Probe head =
          await _probe(client, 'HEAD', fixture.uriFor('blob.bin'));
      expect(head.status, 200);
      expect(head.bytes, isEmpty);
      expect(head.headers.value('content-length'), '${shorter.length}');

      // 坏样本：不存在的路径 ⇒ 404。
      final _Probe missing =
          await _probe(client, 'GET', fixture.uriFor('nope.bin'));
      expect(missing.status, 404);
    });
  });

  group('webdav fixture · move', () {
    test('move removes the source and preserves bytes at the target', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      final List<int> cipher = utf8.encode('ciphertext-abcdef');
      await fixture.writeRaw('upload/a.txt.part', cipher);

      final _Probe moved = await _probe(
        client,
        'MOVE',
        fixture.uriFor('upload/a.txt.part'),
        headers: <String, String>{
          'destination': fixture.uriFor('upload/a.txt').toString(),
        },
      );
      expect(moved.status, 201);
      expect(await fixture.exists('upload/a.txt.part'), isFalse);
      expect(await fixture.read('upload/a.txt'), cipher);
      expect(fixture.files().keys, <String>['upload/a.txt']);

      // 坏样本一：源不存在 ⇒ 404。
      final _Probe missing = await _probe(
        client,
        'MOVE',
        fixture.uriFor('upload/ghost.part'),
        headers: <String, String>{
          'destination': fixture.uriFor('upload/ghost.txt').toString(),
        },
      );
      expect(missing.status, 404);

      // 坏样本二：目标已存在 ⇒ 412（不覆盖）。
      await fixture.writeRaw('upload/exists.txt', <int>[9]);
      final _Probe conflict = await _probe(
        client,
        'MOVE',
        fixture.uriFor('upload/a.txt'),
        headers: <String, String>{
          'destination': fixture.uriFor('upload/exists.txt').toString(),
        },
      );
      expect(conflict.status, 412);
      expect(await fixture.read('upload/exists.txt'), <int>[9]);
      expect(await fixture.read('upload/a.txt'), cipher);
    });
  });

  group('webdav fixture · mkcol', () {
    test('mkcol creates a directory and rejects duplicates and orphans',
        () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      // 好样本：201 且出现在父目录 list() 里。
      expect(
        (await _send(client, 'MKCOL', fixture.uriFor('docs/'))).status,
        201,
      );
      expect(await fixture.list(''), <String>['docs/']);

      // 坏样本一：已存在 ⇒ 405。
      expect(
        (await _send(client, 'MKCOL', fixture.uriFor('docs/'))).status,
        405,
      );

      // 坏样本二：父目录不存在 ⇒ 409，且不产生残留目录。
      expect(
        (await _send(client, 'MKCOL', fixture.uriFor('ghost/child/'))).status,
        409,
      );
      expect(await fixture.list(''), <String>['docs/']);
    });
  });

  group('webdav fixture · auth', () {
    test('basic auth gates every method except options', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      fixture.setCredentials(user: 'reader', password: 's3cret');
      fixture.setAuthMode(WebDavAuthMode.requireBasic);

      // 好样本：OPTIONS 豁免。
      final _Probe options =
          await _probe(client, 'OPTIONS', fixture.rootUri);
      expect(options.status, 200);
      expect(options.headers.value('dav'), '1, 2');

      // 坏样本一：缺 Authorization ⇒ 401 + 挑战头。
      final _Probe anonymous =
          await _probe(client, 'PROPFIND', fixture.rootUri);
      expect(anonymous.status, 401);
      expect(
        anonymous.headers.value('www-authenticate'),
        'Basic realm="fluxlog-fixture"',
      );

      // 坏样本二：口令错误 ⇒ 401，且不落字节。
      expect(
        (await _send(
          client,
          'PUT',
          fixture.uriFor('gated.txt'),
          body: utf8.encode('secret'),
          headers: <String, String>{'authorization': _basic('reader', 'wrong')},
        ))
            .status,
        401,
      );
      expect(await fixture.exists('gated.txt'), isFalse);

      // 好样本：正确凭据 ⇒ 201。
      expect(
        (await _send(
          client,
          'PUT',
          fixture.uriFor('gated.txt'),
          body: utf8.encode('secret'),
          headers: <String, String>{'authorization': _basic('reader', 's3cret')},
        ))
            .status,
        201,
      );
      expect(await fixture.read('gated.txt'), utf8.encode('secret'));

      // rejectAll：即便凭据正确也一律 401。
      fixture.setAuthMode(WebDavAuthMode.rejectAll);
      expect(
        (await _send(
          client,
          'GET',
          fixture.uriFor('gated.txt'),
          headers: <String, String>{'authorization': _basic('reader', 's3cret')},
        ))
            .status,
        401,
      );

      // none：不再校验。
      fixture.setAuthMode(WebDavAuthMode.none);
      expect(
        (await _send(client, 'GET', fixture.uriFor('gated.txt'))).status,
        200,
      );
    });
  });

  group('webdav fixture · fault injection', () {
    test('injected faults answer writes without touching stored bytes',
        () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      await fixture.writeRaw('keep.txt', utf8.encode('keep'));

      const Map<WebDavFault, int> expectations = <WebDavFault, int>{
        WebDavFault.forbidden: 403,
        WebDavFault.insufficientStorage: 507,
        WebDavFault.notFound: 404,
        WebDavFault.unauthorized: 401,
      };
      for (final MapEntry<WebDavFault, int> entry in expectations.entries) {
        fixture.setFault(entry.key);
        final _Probe write = await _probe(
          client,
          'PUT',
          fixture.uriFor('new.txt'),
          body: utf8.encode('should-not-land'),
        );
        expect(write.status, entry.value);
        expect(await fixture.exists('new.txt'), isFalse);
        expect(await fixture.read('keep.txt'), utf8.encode('keep'));
      }

      // 读方法不受注入影响。
      fixture.setFault(WebDavFault.forbidden);
      expect(
        (await _send(client, 'GET', fixture.uriFor('keep.txt'))).status,
        200,
      );

      // 撤掉注入 ⇒ 同一个 PUT 立刻成功（证明前面是注入而非路径错误）。
      fixture.setFault(WebDavFault.none);
      expect(
        (await _send(
          client,
          'PUT',
          fixture.uriFor('new.txt'),
          body: utf8.encode('should-land'),
        ))
            .status,
        201,
      );
      expect(await fixture.read('new.txt'), utf8.encode('should-land'));
    });
  });

  group('webdav fixture · delete', () {
    test('delete removes a file and recursively removes a directory', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      await fixture.writeRaw('plain.txt', <int>[8]);
      await fixture.writeRaw('tree/leaf.txt', <int>[7]);

      expect(
        (await _send(client, 'DELETE', fixture.uriFor('plain.txt'))).status,
        204,
      );
      expect(await fixture.exists('plain.txt'), isFalse);
      expect(
        (await _send(client, 'GET', fixture.uriFor('plain.txt'))).status,
        404,
      );

      expect(
        (await _send(client, 'DELETE', fixture.uriFor('tree/'))).status,
        204,
      );
      expect(await fixture.exists('tree/leaf.txt'), isFalse);
      expect(await fixture.list(''), isEmpty);

      // 坏样本：已删过再删 ⇒ 404。
      expect(
        (await _send(client, 'DELETE', fixture.uriFor('tree/'))).status,
        404,
      );
    });
  });

  group('webdav fixture · introspection', () {
    test('files, requestLog, requestCount and uriFor expose real state',
        () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);
      final HttpClient client = HttpClient();
      addTearDown(client.close);

      await fixture.writeRaw('a.txt', <int>[1]);
      await fixture.writeRaw('nested/b.txt', <int>[2, 3]);
      expect(fixture.files(), <String, List<int>>{
        'a.txt': <int>[1],
        'nested/b.txt': <int>[2, 3],
      });
      expect(await fixture.list(''), <String>['a.txt', 'nested/']);
      expect(await fixture.list('nested'), <String>['b.txt']);

      // 防御性副本：改快照不影响服务端。
      final Map<String, List<int>> snapshot = fixture.files();
      snapshot['a.txt']?.add(99);
      expect(await fixture.read('a.txt'), <int>[1]);

      await _send(client, 'PUT', fixture.uriFor('c.txt'), body: <int>[4]);
      await _send(client, 'GET', fixture.uriFor('c.txt'));
      expect(fixture.requestLog(), <String>['PUT /dav/c.txt', 'GET /dav/c.txt']);
      expect(fixture.requestCount, 2);
      final List<String> log = fixture.requestLog();
      log.clear();
      expect(fixture.requestLog().length, 2);

      // uriFor：编码 + 目录尾随斜杠 + 首段 /dav 归一。
      expect(
        fixture.uriFor('a b.txt').toString(),
        'http://127.0.0.1:${fixture.port}/dav/a%20b.txt',
      );
      expect(fixture.uriFor('/dav/a.txt').toString(), endsWith('/dav/a.txt'));
      expect(fixture.uriFor('nested/').toString(), endsWith('/dav/nested/'));
      expect(fixture.uriFor('').toString(), fixture.rootUri.toString());
    });
  });

  group('webdav fixture · malformed request', () {
    test('put with a body shorter than content-length answers 400', () async {
      final WebDavFixture fixture = WebDavFixture();
      await fixture.start();
      addTearDown(fixture.stop);

      // 用 RawSocket 才能在读完响应前「半关」发送方向：高层的 Socket/HttpClient
      // 会先把 Content-Length 补齐，构造不出长度不符的请求。
      final RawSocket socket = await RawSocket.connect(
        InternetAddress.loopbackIPv4,
        fixture.port,
      );
      addTearDown(socket.close);

      final List<int> raw = <int>[];
      final Completer<void> closed = Completer<void>();
      socket.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final Uint8List? chunk = socket.read();
          if (chunk != null) {
            raw.addAll(chunk);
          }
        } else if (event == RawSocketEvent.readClosed && !closed.isCompleted) {
          closed.complete();
        }
      });
      socket.write(utf8.encode(
        'PUT /dav/short.txt HTTP/1.1\r\n'
        'Host: 127.0.0.1:${fixture.port}\r\n'
        'Content-Length: 100\r\n'
        'Connection: close\r\n'
        '\r\n'
        'abcdef',
      ));
      socket.shutdown(SocketDirection.send);
      await closed.future.timeout(const Duration(seconds: 10));

      final String head = latin1.decode(raw);
      expect(head, startsWith('HTTP/1.1 400'));
      expect(await fixture.exists('short.txt'), isFalse);
    });
  });
}

/// 一次探针结果。
class _Probe {
  _Probe(this.status, this.headers, this.bytes);

  final int status;
  final HttpHeaders headers;
  final List<int> bytes;

  String get text => utf8.decode(bytes, allowMalformed: true);
}

/// 发一个请求并读完响应体（HEAD 的体为空）。
Future<_Probe> _probe(
  HttpClient client,
  String method,
  Uri uri, {
  List<int>? body,
  Map<String, String> headers = const <String, String>{},
}) async {
  final HttpClientRequest request = await client.openUrl(method, uri);
  for (final MapEntry<String, String> entry in headers.entries) {
    request.headers.set(entry.key, entry.value);
  }
  if (body != null) {
    request.contentLength = body.length;
    request.add(body);
  }
  final HttpClientResponse response = await request.close();
  final List<int> bytes = await response.fold<List<int>>(
    <int>[],
    (List<int> accumulator, List<int> chunk) => accumulator..addAll(chunk),
  );
  return _Probe(response.statusCode, response.headers, bytes);
}

/// 忽略响应体、只要状态码的便捷封装。
Future<_Probe> _send(
  HttpClient client,
  String method,
  Uri uri, {
  List<int>? body,
  Map<String, String> headers = const <String, String>{},
}) =>
    _probe(client, method, uri, body: body, headers: headers);

/// `Authorization: Basic ...` 头值。
String _basic(String user, String password) =>
    'Basic ${base64.encode(utf8.encode('$user:$password'))}';
