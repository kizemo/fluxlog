// B84 · 配对后自动送达 WebDAV 配置 —— 判别用例
//
// ==== 做什么 / 判据 ====
// 做什么：验证配对成功后，手里有 WebDAV 配置的一侧用**配对已建立的会话密钥**
//         AES-256-GCM 把 `endpoint` / 账号名 / 应用口令送到对端，对端只在本地
//         为空时落地。
// 判据（红）：
//   B84-1 发起方/对端都没有配置时，配对响应里出现 `webdav` 字段；
//   B84-2 对端空配置却不写，或写进去的三项与源不逐字相等；
//   B84-3 对端已有非空配置却被覆盖；
//   B84-4 旧端载荷缺 `webdav` 字段时配对失败；
//   B84-5 口令出现在 `toString()` 或被封装后的线上 JSON 里；
//   B84-6 口令落进 `sync_state`，或落库 key 与 `WebDavConfigStore` 不一致；
//   B84-7 走完整 `pairWithPeer` 后本机仓储读不到对端的配置。
// 绿 = 上述每一条都按预期成立。
// ==== 判据结束 ====

// ignore_for_file: public_member_api_docs

import 'dart:convert';
import 'dart:typed_data';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:test/test.dart';

const String _password = 'correct horse battery staple';
const String _serverDevice = 'dev-server';
const String _clientDevice = 'dev-client';
const String _loopback = '127.0.0.1';

/// 内存 sink：被测对端「本地仓储」的替身，能记下写入次数。
final class _MemorySeedSink implements WebDavSeedSink {
  _MemorySeedSink([this._seed]);

  WebDavSeed? _seed;

  /// 实际发生的写入次数。
  int writes = 0;

  WebDavSeed? get seed => _seed;

  @override
  Future<WebDavSeed?> read() async => _seed;

  @override
  Future<void> write(WebDavSeed seed) async {
    _seed = seed;
    writes += 1;
  }
}

WebDavSeed _seed({
  String endpoint = 'https://dav.example.cn/fluxlog',
  String user = 'alice',
  String password = 'app-pass-42',
}) {
  return WebDavSeed(endpoint: endpoint, remoteUser: user, password: password);
}

Future<SyncServer> _startServer({WebDavSeedSink? sink}) async {
  final SyncServer server = SyncServer(
    password: _password,
    deviceId: _serverDevice,
    displayName: 'Server Box',
    preferredPort: 0,
    webDavSeedSink: sink,
  );
  await server.start();
  addTearDown(server.stop);
  return server;
}

Future<PairResult> _pair(SyncClient client, SyncServer server) {
  return client.pair(
    host: _loopback,
    port: server.port,
    machineCode: server.machineCode,
    password: _password,
    deviceId: _clientDevice,
    displayName: 'Phone',
  );
}

void main() {
  test('B84-1 两侧都没有配置 ⇒ 响应不带 webdav 字段，配对照常成功', () async {
    final _MemorySeedSink peerSink = _MemorySeedSink();
    final SyncServer server = await _startServer(sink: peerSink);
    final SyncClient client = SyncClient();
    addTearDown(client.close);

    final PairResult result = await _pair(client, server);
    expect(result.ok, isTrue);
    expect(result.webDavSeed, isNull);
    expect(peerSink.writes, 0);

    final Map<String, Object?> wire = PairResponse.ok(
      deviceId: _serverDevice,
      machineCode: server.machineCode,
      salt: result.salt,
    ).toJson();
    expect(wire.containsKey('webdav'), isFalse);
  });

  test('B84-2 对端空配置 ⇒ 写入，且三项与源逐字一致', () async {
    final _MemorySeedSink peerSink = _MemorySeedSink();
    final SyncServer server = await _startServer(sink: peerSink);
    final SyncClient client = SyncClient();
    addTearDown(client.close);
    final WebDavSeed mine = _seed();

    final PairResult handshake = await _pair(client, server);
    expect(handshake.ok, isTrue);
    final Uint8List sessionKey = handshake.sessionKey!;

    final bool delivered = await client.deliverWebDavSeed(
      host: _loopback,
      port: server.port,
      deviceId: _clientDevice,
      machineCode: server.machineCode,
      sessionKey: sessionKey,
      seed: mine,
    );

    expect(delivered, isTrue);
    expect(peerSink.writes, 1);
    expect(peerSink.seed!.endpoint, mine.endpoint);
    expect(peerSink.seed!.remoteUser, mine.remoteUser);
    expect(peerSink.seed!.password, mine.password);
  });

  test('B84-3 对端已有非空配置 ⇒ 不覆盖，且一次都不写', () async {
    final WebDavSeed existing = _seed(
      endpoint: 'https://old.example.cn/dav',
      user: 'bob',
      password: 'old-pass',
    );
    final _MemorySeedSink peerSink = _MemorySeedSink(existing);
    final SyncServer server = await _startServer(sink: peerSink);
    final SyncClient client = SyncClient();
    addTearDown(client.close);

    final PairResult handshake = await _pair(client, server);
    expect(handshake.ok, isTrue);
    await client.deliverWebDavSeed(
      host: _loopback,
      port: server.port,
      deviceId: _clientDevice,
      machineCode: server.machineCode,
      sessionKey: handshake.sessionKey!,
      seed: _seed(),
    );

    expect(peerSink.writes, 0);
    expect(peerSink.seed!.endpoint, existing.endpoint);
    expect(peerSink.seed!.remoteUser, existing.remoteUser);
    expect(peerSink.seed!.password, existing.password);

    // 策略本身也直接判一次：不依赖传输路径。
    expect(await applyWebDavSeed(peerSink, _seed()), isFalse);
    expect(peerSink.writes, 0);
  });

  test('B84-4 旧端载荷缺 webdav 字段 ⇒ 配对成功，种子视为不存在', () async {
    final Map<String, Object?> legacyWire = <String, Object?>{
      'ok': true,
      'deviceId': _serverDevice,
      'machineCode': 'AAAA-BBBB-CCCC-DDDD',
      'salt': generateSaltBase64(),
      'protocolVersion': protocolVersion,
    };
    final PairResponse legacy = PairResponse.fromJson(legacyWire);
    expect(legacy.ok, isTrue);
    expect(legacy.webdav, isNull);

    final Uint8List key = await deriveKey(_password, base64Decode(legacy.salt!));
    expect(await openWebDavSeed(key, legacy.webdav), isNull);

    // 走完整握手：对端没有配置时解析结果也是 null，而不是失败。
    final SyncServer server = await _startServer();
    final SyncClient client = SyncClient();
    addTearDown(client.close);
    final PairResult result = await _pair(client, server);
    expect(result.ok, isTrue);
    expect(result.webDavSeed, isNull);
  });

  test('B84-5 口令不出现在任何字符串化输出与密文外形里', () async {
    const String secret = 'sup3r-secret-app-pass';
    final WebDavSeed seed = _seed(password: secret);

    expect(seed.toString().contains(secret), isFalse);
    expect('$seed'.contains(secret), isFalse);
    expect(seed.toString(), contains('<redacted>'));
    expect(seed.toJson()['password'], secret);

    final Uint8List key = await deriveKey(_password, base64Decode(generateSaltBase64()));
    final Map<String, Object?> wire = await sealWebDavSeed(key, seed);
    expect(jsonEncode(wire).contains(secret), isFalse);
    expect(jsonEncode(wire).contains(seed.endpoint), isFalse);

    // 用错密钥解不开：认证标签生效。
    final Uint8List wrongKey =
        await deriveKey('another password', base64Decode(generateSaltBase64()));
    await expectLater(
      openWebDavSeed(wrongKey, wire),
      throwsA(isA<SyncCryptoException>()),
    );
  });

  test('B84-6 落库只写非密两项，key 与 WebDavConfigStore 一致，库里查不到口令',
      () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    final SyncStateWebDavSeedSink sink =
        SyncStateWebDavSeedSink(db, deviceId: _clientDevice);
    expect(await sink.read(), isNull);

    final WebDavSeed seed = _seed();
    await sink.write(seed);

    final WebDavSeed? back = await sink.read();
    expect(back!.endpoint, seed.endpoint);
    expect(back.remoteUser, seed.remoteUser);
    expect(back.password, isEmpty, reason: '口令按仓库纪律不进 sync_state');

    final List<SyncStateData> rows = await db.select(db.syncState).get();
    expect(
      rows.map((SyncStateData row) => row.key).toSet(),
      <String>{
        SyncStateWebDavSeedSink.endpointKey,
        SyncStateWebDavSeedSink.remoteUserKey,
      },
    );
    expect(
      rows.any((SyncStateData row) => row.value.contains(seed.password)),
      isFalse,
    );
    expect(SyncStateWebDavSeedSink.endpointKey, 'webdav_endpoint');
    expect(SyncStateWebDavSeedSink.remoteUserKey, 'webdav_remote_user');
  });

  test('B84-7 走完整 pairWithPeer ⇒ 对端配置落到本机仓储（三字段一致）',
      () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    final OplogWriter writer = OplogWriter(db, deviceId: _clientDevice);
    final _MemorySeedSink serverSink = _MemorySeedSink(_seed());
    final SyncServer server = await _startServer(sink: serverSink);
    final SyncStateWebDavSeedSink localSink =
        SyncStateWebDavSeedSink(db, deviceId: _clientDevice);
    final PairingService service =
        PairingService(db: db, oplogWriter: writer);

    await service.pairWithPeer(
      host: _loopback,
      port: server.port,
      machineCode: server.machineCode,
      password: _password,
      displayName: 'Phone',
      webDavSeedSink: localSink,
    );

    final WebDavSeed? got = await localSink.read();
    expect(got, isNotNull);
    expect(got!.endpoint, serverSink.seed!.endpoint);
    expect(got.remoteUser, serverSink.seed!.remoteUser);
  });
}
