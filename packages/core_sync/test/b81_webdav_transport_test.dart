// B81-W2 WebDAV 传输层测试
//
// 判据映射（派工书 §2）：
//   J1 目录布局 / 列 peers、J2 device.json 逐字节、J3 上传批次、
//   J4 拉取解密、J6 密文自证、J7 错误码互不混淆 / 超时 / MOVE 退化。
//
// 夹具只读复用 `support/webdav_fixture_server.dart`（W2F 写集），
// 本文件不复制第二份服务端实现。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_sync/core_sync.dart';
import 'package:test/test.dart';

import 'support/webdav_fixture_server.dart';

const String _me = 'AAAA-BBBB-CCCC-DDDD';
const String _peer = 'EEEE-FFFF-GGGG-HHHH';
const String _myDeviceId = 'device-me';
const String _peersPrefix = 'fluxlog/v1/peers';

/// 固定的 32 字节会话密钥（等价于配对期 deriveKey 的产物）。
final Uint8List _sessionKey = Uint8List.fromList(
  List<int>.generate(32, (int index) => (index * 7 + 3) % 256),
);

WebDavTransport _transport(
  WebDavFixture fixture, {
  String machineCode = _me,
  String deviceId = _myDeviceId,
  String peerMachineCode = _peer,
  Duration timeout = const Duration(seconds: 5),
  WebDavCredentialProvider? credentials,
  bool supportsMoveRename = true,
}) {
  return WebDavTransport(
    rootUri: fixture.rootUri,
    deviceId: deviceId,
    machineCode: machineCode,
    peerMachineCode: peerMachineCode,
    sessionKey: _sessionKey,
    displayName: '笔记本',
    timeout: timeout,
    credentials: credentials,
    supportsMoveRename: supportsMoveRename,
  );
}

SyncOp _op(String id, int lamport, {String title = '记录'}) {
  return SyncOp(
    entityTable: 'note',
    entityId: id,
    op: 'upsert',
    payload: <String, Object?>{'title': title, 'body': 'body-$id'},
    lamport: lamport,
    deviceId: _myDeviceId,
    createdAt: 1700000000000 + lamport,
  );
}

/// 用会话密钥把 [request] 封成对端会写进 `in/<peer>/` 的字节。
Future<List<int>> _sealedBytes(SyncRequest request) async {
  final EncryptedPayload payload = await seal(
    _sessionKey,
    Uint8List.fromList(utf8.encode(jsonEncode(request.toJson()))),
  );
  return utf8.encode(payload.encode());
}

/// 列出 [dir] 直属子项名（按名排序）。
List<String> _namesUnder(Map<String, List<int>> files, String dir) {
  final List<String> names = <String>[];
  for (final String path in files.keys) {
    if (path.startsWith('$dir/')) {
      names.add(path.substring(dir.length + 1));
    }
  }
  names.sort();
  return names;
}

/// [a] 与 [b] 是否存在长度 >= [length] 的公共字节串。
bool _sharesRun(String a, String b, int length) {
  if (a.length < length || b.length < length) {
    return false;
  }
  final Set<String> windows = <String>{};
  for (int index = 0; index + length <= a.length; index += 1) {
    windows.add(a.substring(index, index + length));
  }
  for (int index = 0; index + length <= b.length; index += 1) {
    if (windows.contains(b.substring(index, index + length))) {
      return true;
    }
  }
  return false;
}

SyncErrorKind _kindOf(SyncChannelException error) => error.kind;

void main() {
  late WebDavFixture fixture;

  setUp(() async {
    fixture = WebDavFixture();
    await fixture.start();
  });

  tearDown(() async {
    await fixture.stop();
  });

  test('J2 hello() 建树并写 device.json，读回与写入逐字节一致', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    expect(transport.transportId, 'webdav');

    final HelloResult hello = await transport.hello();
    expect(hello.ok, isTrue);
    expect(hello.deviceId, _myDeviceId);
    expect(hello.machineCode, _me);
    expect(hello.protocolVersion, protocolVersion);

    const String devicePath = '$_peersPrefix/$_me/device.json';
    final Map<String, List<int>> files = fixture.files();
    expect(files.containsKey(devicePath), isTrue, reason: 'device.json 必须落在 $_peersPrefix/$_me/ 下');

    final String text = utf8.decode(files[devicePath]!);
    final Map<String, Object?> json = jsonDecode(text) as Map<String, Object?>;
    expect(json['deviceId'], _myDeviceId);
    expect(json['machineCode'], _me);
    expect(json['displayName'], '笔记本');
    expect(json['protocolVersion'], protocolVersion);
    expect(json['spoolVersion'], webDavSpoolVersion);

    final List<String> log = fixture.requestLog();
    expect(
      log.where((String line) => line.startsWith('MKCOL ')).length,
      greaterThanOrEqualTo(7),
      reason: '应逐级创建 fluxlog/v1/peers/<me>/{out,in,pair}',
    );
    for (final String leaf in <String>['', '/out', '/in', '/pair']) {
      final String suffix = '/$_me$leaf';
      expect(
        log.any(
          (String line) =>
              line.startsWith('MKCOL ') && line.contains(suffix),
        ),
        isTrue,
        reason: '缺少对目录 $leaf 的 MKCOL',
      );
    }

    transport.close();
    transport.close();
  });

  test('J3 sync() 上传批次：.fluxop 可被同一密钥解开，无 .part 残留', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    const SyncCursor cursor = SyncCursor(lamport: 2, deviceId: _myDeviceId);

    final SyncResult first = await transport.sync(
      cursor: cursor,
      ops: <SyncOp>[_op('n1', 1), _op('n2', 2)],
    );
    expect(first.ok, isTrue);
    expect(first.ops, isEmpty);

    const String outDir = '$_peersPrefix/$_me/out/$_peer';
    final Map<String, List<int>> files = fixture.files();
    expect(_namesUnder(files, outDir), <String>['000001.fluxop']);

    final List<int> sealed = files['$outDir/000001.fluxop']!;
    final EncryptedPayload payload = EncryptedPayload.decode(
      utf8.decode(sealed),
    );
    final Map<String, Object?> plain = (jsonDecode(
      utf8.decode(await open(_sessionKey, payload)),
    ) as Map)
        .map(
          (Object? key, Object? value) =>
              MapEntry<String, Object?>(key.toString(), value),
        );
    final SyncRequest request = SyncRequest.fromJson(plain);
    expect(request.v, protocolVersion);
    expect(request.cursor.lamport, 2);
    expect(
      request.ops.map((SyncOp op) => op.entityId).toList(),
      <String>['n1', 'n2'],
    );
    expect(
      files.keys.where((String key) => key.endsWith('.part')),
      isEmpty,
      reason: 'MOVE 成功后临时名必须已消失',
    );

    final SyncResult second = await transport.sync(
      cursor: cursor,
      ops: <SyncOp>[_op('n3', 3)],
    );
    expect(second.ok, isTrue);
    expect(
      _namesUnder(fixture.files(), outDir),
      <String>['000001.fluxop', '000002.fluxop'],
      reason: '第二批必须递增到 000002',
    );
  });

  test('J4 sync() 拉取对端批次：解密封还原 op，已吃过的 seq 幂等跳过', () async {
    const String inDir = '$_peersPrefix/$_me/in/$_peer';
    await fixture.writeRaw(
      '$inDir/000001.fluxop',
      await _sealedBytes(
        SyncRequest(
          v: protocolVersion,
          cursor: const SyncCursor(lamport: 7, deviceId: _peer),
          ops: <SyncOp>[_op('p1', 7)],
        ),
      ),
    );
    await fixture.writeRaw(
      '$inDir/000002.fluxop',
      await _sealedBytes(
        SyncRequest(
          v: protocolVersion,
          cursor: const SyncCursor(lamport: 9, deviceId: _peer),
          ops: <SyncOp>[_op('p2', 9)],
        ),
      ),
    );

    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);

    final SyncResult pulled = await transport.sync(
      cursor: SyncCursor.empty,
      ops: const <SyncOp>[],
    );
    expect(pulled.ok, isTrue);
    expect(
      pulled.ops.map((SyncOp op) => op.entityId).toList(),
      <String>['p1', 'p2'],
      reason: '批次必须按序号升序消费',
    );
    expect(pulled.cursor.lamport, 9);
    expect(pulled.cursor.deviceId, _peer);
    expect(transport.lastConsumedSeq, 2);

    final SyncResult again = await transport.sync(
      cursor: pulled.cursor,
      ops: const <SyncOp>[],
      consumedSeq: 2,
    );
    expect(again.ops, isEmpty, reason: 'seq <= consumedSeq 的批次必须跳过');
    expect(transport.lastConsumedSeq, 2);
  });

  test('J4 坏样本：篡改 mac 抛 SyncCryptoException', () async {
    const String inDir = '$_peersPrefix/$_me/in/$_peer';
    final List<int> good = await _sealedBytes(
      SyncRequest(
        v: protocolVersion,
        cursor: const SyncCursor(lamport: 1, deviceId: _peer),
        ops: <SyncOp>[_op('bad-mac', 1)],
      ),
    );
    final Map<String, Object?> tampered = Map<String, Object?>.from(
      jsonDecode(utf8.decode(good)) as Map,
    );
    final String mac = tampered['mac']! as String;
    tampered['mac'] = '${mac[0] == 'A' ? 'B' : 'A'}${mac.substring(1)}';
    await fixture.writeRaw(
      '$inDir/000001.fluxop',
      utf8.encode(jsonEncode(tampered)),
    );

    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    await expectLater(
      transport.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]),
      throwsA(isA<SyncCryptoException>()),
      reason: 'GCM 认证失败必须冒泡为 SyncCryptoException，不能被吞成 protocol',
    );

  });

  test('J4 坏样本：非密封载荷文本抛 protocol', () async {
    await fixture.writeRaw(
      '$_peersPrefix/$_me/in/$_peer/000001.fluxop',
      utf8.encode('{}'),
    );

    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    await expectLater(
      transport.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]),
      throwsA(
        isA<SyncChannelException>().having(
          _kindOf,
          'kind',
          SyncErrorKind.protocol,
        ),
      ),
      reason: '结构非法的样本必须映射为 protocol，不能冒泡成 crypto 异常',
    );
  });

  test('J1 PROPFIND 列 peers/ 下的设备码，非法目录名被过滤', () async {
    final WebDavTransport mine = _transport(fixture);
    addTearDown(mine.close);
    await mine.hello();

    final WebDavTransport other = _transport(
      fixture,
      machineCode: _peer,
      deviceId: 'device-peer',
    );
    addTearDown(other.close);
    await other.hello();

    final WebDavTransport garbage = _transport(
      fixture,
      machineCode: 'not-a-code',
      deviceId: 'device-garbage',
    );
    addTearDown(garbage.close);
    await garbage.hello();

    expect(await mine.listPeers(), <String>[_me, _peer]);

    final Map<String, List<int>> files = fixture.files();
    expect(files.containsKey('$_peersPrefix/$_peer/device.json'), isTrue);
    expect(
      files.containsKey('$_peersPrefix/not-a-code/device.json'),
      isTrue,
      reason: '非法目录确实存在，只是必须被 listPeers 过滤掉',
    );
  });

  test('J7 401/403/404/507 各自映射到可辨别的错误类型，互不混淆', () async {
    const Map<WebDavFault, SyncErrorKind> samples =
        <WebDavFault, SyncErrorKind>{
      WebDavFault.unauthorized: SyncErrorKind.unauthorized,
      WebDavFault.forbidden: SyncErrorKind.forbidden,
      WebDavFault.notFound: SyncErrorKind.notFound,
      WebDavFault.insufficientStorage: SyncErrorKind.insufficientStorage,
    };
    final Set<SyncErrorKind> seen = <SyncErrorKind>{};
    for (final MapEntry<WebDavFault, SyncErrorKind> sample
        in samples.entries) {
      fixture.setFault(sample.key);
      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);
      await expectLater(
        transport.sync(
          cursor: SyncCursor.empty,
          ops: <SyncOp>[_op('e1', 1)],
        ),
        throwsA(
          isA<SyncChannelException>()
              .having(_kindOf, 'kind', sample.value),
        ),
        reason: '${sample.key.name} 必须映射到 ${sample.value.name}',
      );
      seen.add(sample.value);
    }
    expect(seen, hasLength(4), reason: '四类状态码必须落在四个不同 kind 上');

    fixture.setFault(WebDavFault.none);
    final WebDavTransport healthy = _transport(fixture);
    addTearDown(healthy.close);
    final SyncResult ok = await healthy.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('ok1', 1)],
    );
    expect(ok.ok, isTrue, reason: '撤掉故障后同一夹具必须能正常同步');
  });

  test('J7 账号口令：凭据提供者生效，口令错误得到 unauthorized', () async {
    fixture.setAuthMode(WebDavAuthMode.requireBasic);
    fixture.setCredentials(user: 'dav', password: 's3cret');

    final WebDavTransport good = _transport(
      fixture,
      credentials: () async =>
          const WebDavCredentials(user: 'dav', password: 's3cret'),
    );
    addTearDown(good.close);
    final HelloResult hello = await good.hello();
    expect(hello.ok, isTrue);

    final WebDavTransport bad = _transport(
      fixture,
      machineCode: _peer,
      credentials: () async =>
          const WebDavCredentials(user: 'dav', password: 'wrong'),
    );
    addTearDown(bad.close);
    await expectLater(
      bad.hello(),
      throwsA(
        isA<SyncChannelException>().having(
          _kindOf,
          'kind',
          SyncErrorKind.unauthorized,
        ),
      ),
    );
  });

  test('J7 超时：静默服务器在短超时下得到 timeout，默认值必须是 15s', () async {
    expect(defaultWebDavTimeoutMs, 15000);
    final WebDavTransport defaults = WebDavTransport(
      rootUri: fixture.rootUri,
      deviceId: _myDeviceId,
      machineCode: _me,
      peerMachineCode: _peer,
      sessionKey: _sessionKey,
    );
    addTearDown(defaults.close);
    expect(
      defaults.timeout,
      const Duration(milliseconds: defaultWebDavTimeoutMs),
    );

    final HttpServer silent = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    silent.listen((HttpRequest request) {
      // 收下连接但永不回包。
    });
    addTearDown(() async {
      await silent.close(force: true);
    });

    final WebDavTransport impatient = WebDavTransport(
      rootUri: Uri.parse('http://127.0.0.1:${silent.port}/dav/'),
      deviceId: _myDeviceId,
      machineCode: _me,
      peerMachineCode: _peer,
      sessionKey: _sessionKey,
      timeout: const Duration(milliseconds: 150),
    );
    addTearDown(impatient.close);

    await expectLater(
      impatient.hello(),
      throwsA(
        isA<SyncChannelException>().having(
          _kindOf,
          'kind',
          SyncErrorKind.timeout,
        ),
      ),
    );
  });

  test('J1/J3 MOVE 不可用时退化为写最终名 + 删临时名', () async {
    final WebDavTransport withMove = _transport(fixture);
    addTearDown(withMove.close);
    await withMove.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('m1', 1)],
    );
    expect(withMove.supportsMoveRename, isTrue);
    expect(
      fixture
          .requestLog()
          .where((String line) => line.startsWith('MOVE '))
          .length,
      1,
    );

    final WebDavTransport degraded = _transport(
      fixture,
      supportsMoveRename: false,
    );
    addTearDown(degraded.close);
    await degraded.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('m2', 2)],
    );
    expect(degraded.supportsMoveRename, isFalse);

    const String outDir = '$_peersPrefix/$_me/out/$_peer';
    final Map<String, List<int>> files = fixture.files();
    expect(
      _namesUnder(files, outDir),
      <String>['000001.fluxop', '000002.fluxop'],
    );
    expect(files.keys.where((String key) => key.endsWith('.part')), isEmpty);
    expect(
      fixture
          .requestLog()
          .where((String line) => line.startsWith('MOVE '))
          .length,
      1,
      reason: '退化路径不得再发 MOVE',
    );
  });

  test('J6 密文自证：服务器上的 .fluxop 与明文 JSON 无 >=32 字节公共子串', () async {
    const String marker =
        'PLAINTEXT-MARKER-8f3c1d2e-9a4b-4c5d-8e6f-7a8b9c0d1e2f';
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    final List<SyncOp> ops = <SyncOp>[_op('secret-note', 1, title: marker)];
    const SyncCursor cursor = SyncCursor(lamport: 1, deviceId: _myDeviceId);
    await transport.sync(cursor: cursor, ops: ops);

    const String outPath = '$_peersPrefix/$_me/out/$_peer/000001.fluxop';
    final List<int> sealed = fixture.files()[outPath]!;
    final String cipherText = latin1.decode(sealed);
    final String plainText = jsonEncode(
      SyncRequest(v: protocolVersion, cursor: cursor, ops: ops).toJson(),
    );

    expect(_sharesRun(cipherText, plainText, 32), isFalse, reason: '密文不得泄露明文');
    expect(cipherText.contains(marker), isFalse);

    // 检查器本身可鉴别：明文对明文必须命中，否则上面的 isFalse 无意义。
    expect(_sharesRun(plainText, plainText, 32), isTrue);
  });

  test('W3 边界：pair() 明确抛 UnimplementedError，不在 W2 写集内', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    await expectLater(
      transport.pair(peerMachineCode: _peer, password: 'pw'),
      throwsA(isA<UnimplementedError>()),
    );
  });

  // ---------------------------------------------------------------------------
  // B81-W2R：路径穿越与传输层返修（派工书 §3 / §5 G1–G11）
  // ---------------------------------------------------------------------------

  /// 把 `/dav/a/b` 还原成夹具里的相对路径 `a/b`。
  String relative(String requestPath) =>
      requestPath.startsWith('/dav/') ? requestPath.substring(5) : requestPath;

  group('G3 路径穿越：越界机器码在拼接前被拒', () {
    const List<String> badCodes = <String>[
      '../../evil',
      '../evil',
      'a/b',
      '..',
      '.',
      '',
      '   ',
      '..\\..\\evil',
    ];

    test('构造器拒绝越界 machineCode / peerMachineCode，且未发出任何请求', () {
      for (final String bad in <String>[...badCodes, 'A' * 65]) {
        expect(
          () => WebDavTransport(
            rootUri: fixture.rootUri,
            deviceId: _myDeviceId,
            machineCode: bad,
            peerMachineCode: _peer,
            sessionKey: _sessionKey,
          ),
          throwsA(
            isA<SyncChannelException>().having(
              _kindOf,
              'kind',
              SyncErrorKind.protocol,
            ),
          ),
          reason: 'machineCode=$bad 必须被拒',
        );
        expect(
          () => WebDavTransport(
            rootUri: fixture.rootUri,
            deviceId: _myDeviceId,
            machineCode: _me,
            peerMachineCode: bad,
            sessionKey: _sessionKey,
          ),
          throwsA(
            isA<SyncChannelException>().having(
              _kindOf,
              'kind',
              SyncErrorKind.protocol,
            ),
          ),
          reason: 'peerMachineCode=$bad 必须被拒',
        );
      }
      expect(fixture.requestCount, 0, reason: '校验必须发生在建连接之前');
    });

    test('pair() 对越界对端码先抛 protocol，不落进 UnimplementedError', () async {
      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);
      for (final String bad in badCodes) {
        await expectLater(
          transport.pair(peerMachineCode: bad, password: 'pw'),
          throwsA(
            isA<SyncChannelException>().having(
              _kindOf,
              'kind',
              SyncErrorKind.protocol,
            ),
          ),
          reason: 'peerMachineCode=$bad 必须被拒',
        );
      }
      // 合法码仍走 W3 的 UnimplementedError，边界未被本棒改动。
      await expectLater(
        transport.pair(peerMachineCode: _peer, password: 'pw'),
        throwsA(isA<UnimplementedError>()),
      );
    });
  });

  test('G4 好样本：目录名逐字出现在请求路径里，未被多删或少拼一段', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    await transport.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('url-1', 1)],
    );

    final List<String> log = fixture.requestLog();
    expect(
      log,
      contains('MKCOL /dav/$_peersPrefix/$_me/out/$_peer/'),
      reason: 'out 目录路径逐字',
    );
    expect(
      log,
      contains('MKCOL /dav/$_peersPrefix/$_me/in/$_peer/'),
      reason: 'in 目录路径逐字',
    );
    expect(
      log,
      contains('MOVE /dav/$_peersPrefix/$_me/out/$_peer/000001.fluxop.part'),
      reason: '批次先写 .part',
    );
  });

  group('G5 MOVE 412：同字节即幂等成功，异字节才是冲突', () {
    test('目标名已存在但字节相同 ⇒ 视为成功，且临时名被清掉', () async {
      const String finalPath = '$_peersPrefix/$_me/out/$_peer/000001.fluxop';
      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);
      fixture.beforeRequest = (String method, String path) async {
        if (method != 'MOVE') {
          return;
        }
        // 复现「应答丢了但文件其实已就位」：MOVE 之前目标名已有同一批字节。
        final List<int> sealed = await fixture.read(relative(path));
        await fixture.writeRaw(finalPath, sealed);
      };

      await transport.sync(
        cursor: SyncCursor.empty,
        ops: <SyncOp>[_op('dup-1', 1)],
      );

      final Map<String, List<int>> files = fixture.files();
      expect(files.containsKey(finalPath), isTrue);
      expect(
        files.keys.where((String key) => key.endsWith('.part')),
        isEmpty,
        reason: '幂等成功路径必须清掉 .part',
      );
      expect(
        fixture.requestLog(),
        contains('GET /dav/$finalPath'),
        reason: '必须回读目标文件比对字节，而不是盲信 412',
      );
    });

    test('目标名已存在且字节不同 ⇒ protocol 冲突，消息点名目标文件', () async {
      const String finalPath = '$_peersPrefix/$_me/out/$_peer/000001.fluxop';
      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);
      fixture.beforeRequest = (String method, String path) async {
        if (method == 'MOVE') {
          await fixture.writeRaw(finalPath, <int>[1, 2, 3]);
        }
      };

      await expectLater(
        transport.sync(cursor: SyncCursor.empty, ops: <SyncOp>[_op('dup-2', 1)]),
        throwsA(
          isA<SyncChannelException>()
              .having(_kindOf, 'kind', SyncErrorKind.protocol)
              .having((SyncChannelException e) => e.message, 'message',
                  contains('000001.fluxop')),
        ),
      );
    });
  });

  test('G6 服务器侧也拒绝点段：字面 .. 与编码 %2e%2e 都不放行到 dav 根之外', () async {
    // Dart 的 HttpServer 在解析请求行时就把字面点段消解掉，夹具看到的是归一化
    // 后的路径；`%2e%2e` 解码后仍带点段，只有夹具这一侧能挡住。
    Future<String> raw(String target) async {
      final Socket socket = await Socket.connect('127.0.0.1', fixture.port);
      addTearDown(socket.destroy);
      socket.write(
        'PROPFIND $target HTTP/1.1\r\n'
        'Host: 127.0.0.1:${fixture.port}\r\n'
        'Depth: 1\r\n'
        'Content-Length: 0\r\n'
        'Connection: close\r\n'
        '\r\n',
      );
      await socket.flush();
      final List<int> received = await socket.fold<List<int>>(
        <int>[],
        (List<int> accumulator, List<int> chunk) => accumulator..addAll(chunk),
      );
      return latin1.decode(received).split('\r\n').first;
    }

    final String literal = await raw('/dav/../evil/');
    expect(literal, contains('400'), reason: '字面点段必须被夹具拒：$literal');
    final String encoded = await raw('/dav/%2e%2e/evil/');
    expect(encoded, contains('400'), reason: '编码点段必须被夹具拒：$encoded');
    // 本机实测：Dart 的 HttpServer 在解析请求行时就把字面点段与 `%2e%2e`
    // 一起归一化，夹具看到的只有消解后的 `/evil/`；越界分支据此回 400。
    // 这一条把「点段从不出现在夹具可见路径里」固定成判据。
    expect(
      fixture.requestLog().where((String line) => line.contains('evil')),
      everyElement(allOf(contains(' /evil/'), isNot(contains('..')))),
      reason: '夹具不应看到任何点段：${fixture.requestLog()}',
    );
    expect(fixture.files(), isEmpty, reason: '被拒的点段请求不得落任何字节');
  });

  test('G7 MOVE 头符合协议：Destination 指最终名、Overwrite 为 F', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    await transport.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('hdr-1', 1)],
    );

    final WebDavRequestRecord moved = fixture
        .requests()
        .firstWhere((WebDavRequestRecord record) => record.method == 'MOVE');
    expect(moved.path, endsWith('/000001.fluxop.part'));
    expect(
      moved.headers['destination'],
      endsWith('/dav/$_peersPrefix/$_me/out/$_peer/000001.fluxop'),
    );
    expect(moved.headers['overwrite']?.toLowerCase(), 'f');
  });

  test('G8 根地址内嵌 userInfo 一律拒绝，异常文本不含口令', () {
    expect(
      () => WebDavTransport(
        rootUri: Uri.parse('https://user:s3cr3t@cloud.example.com/dav/'),
        deviceId: _myDeviceId,
        machineCode: _me,
        peerMachineCode: _peer,
        sessionKey: _sessionKey,
      ),
      throwsA(
        isA<SyncChannelException>()
            .having(_kindOf, 'kind', SyncErrorKind.protocol)
            .having(
              (SyncChannelException e) => e.toString(),
              'toString()',
              isNot(contains('s3cr3t')),
            )
            .having(
              (SyncChannelException e) => e.message,
              'message',
              isNot(contains('s3cr3t')),
            ),
      ),
    );
    expect(fixture.requestCount, 0);
  });

  group('G9 不可达与握手失败都归 unreachable', () {
    test('端口无人监听 ⇒ unreachable', () async {
      final WebDavTransport transport = WebDavTransport(
        rootUri: Uri.parse('http://127.0.0.1:1/dav/'),
        deviceId: _myDeviceId,
        machineCode: _me,
        peerMachineCode: _peer,
        sessionKey: _sessionKey,
        // 本机环回对关闭端口的 RST 要 ~2 s 才回来，预算必须宽于它，
        // 否则先撞 TimeoutException，测不到 unreachable 分支。
        timeout: const Duration(seconds: 5),
      );
      addTearDown(transport.close);
      await expectLater(
        transport.hello(),
        throwsA(
          isA<SyncChannelException>().having(
            _kindOf,
            'kind',
            SyncErrorKind.unreachable,
          ),
        ),
      );
    });

    test('明文端口上跑 https ⇒ 握手失败仍是 unreachable（不是 protocol）', () async {
      final HttpServer plain = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      plain.listen(
        (HttpRequest request) {},
        onError: (Object _) {},
      );
      addTearDown(() async {
        await plain.close(force: true);
      });

      final WebDavTransport transport = WebDavTransport(
        rootUri: Uri.parse('https://127.0.0.1:${plain.port}/dav/'),
        deviceId: _myDeviceId,
        machineCode: _me,
        peerMachineCode: _peer,
        sessionKey: _sessionKey,
        timeout: const Duration(seconds: 3),
      );
      addTearDown(transport.close);
      await expectLater(
        transport.hello(),
        throwsA(
          isA<SyncChannelException>().having(
            _kindOf,
            'kind',
            SyncErrorKind.unreachable,
          ),
        ),
      );
    });
  });

  test('G10 空服务器上 listPeers() 返回空表而不是 404 异常', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    expect(await transport.listPeers(), isEmpty);
    expect(fixture.requestCount, 1, reason: '只应发一次 PROPFIND');
  });

  test('MINOR-9 凭据回调在一次 sync 内只调用一次，跨调用不复用', () async {
    int calls = 0;
    Future<WebDavCredentials?> provider() async {
      calls += 1;
      return const WebDavCredentials(user: 'reader', password: 'secret-pw');
    }

    final WebDavTransport transport = _transport(
      fixture,
      credentials: provider,
    );
    addTearDown(transport.close);

    await transport.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('cred-1', 1)],
    );
    expect(calls, 1, reason: '一次 sync 内部所有请求复用同一份凭据');

    await transport.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[_op('cred-2', 2)],
    );
    expect(calls, 2, reason: '凭据作用域随调用结束清空，第二次重新取');
  });

  test('MINOR-11 单条记录超 4 MiB 时文案逐字指明上限', () async {
    final WebDavTransport transport = _transport(fixture);
    addTearDown(transport.close);
    final SyncOp huge = SyncOp(
      entityTable: 'note',
      entityId: 'too-big',
      op: 'upsert',
      payload: <String, Object?>{
        'title': '超限',
        'body': 'x' * (5 * 1024 * 1024),
      },
      lamport: 1,
      deviceId: _myDeviceId,
      createdAt: 1700000000000,
    );

    await expectLater(
      transport.sync(cursor: SyncCursor.empty, ops: <SyncOp>[huge]),
      throwsA(
        isA<SyncChannelException>()
            .having(_kindOf, 'kind', SyncErrorKind.protocol)
            .having((SyncChannelException e) => e.message, 'message',
                contains('单条记录超过 4 MiB 上限')),
      ),
    );
  });
}
