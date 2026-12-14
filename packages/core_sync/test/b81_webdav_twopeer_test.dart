// B81-W9 WebDAV 双端贯通测试
//
// 判据映射（派工书 `docs/b81-webdav-dispatch-w9.md` §3）：
//   T1 双向贯通 / T2 反向 / T3 目录落位 / T4 幂等 /
//   T5 只读对端子树 / T6 错密钥必须抛 SyncCryptoException / T8 对端 out 箱不存在。
//   T7（负对照）不是本文件里的用例，而是「临时还原实现 ⇒ T1 必须变红」的外动手续，
//   证据落 `reports/gate-w9-badsample.txt`。
//
// 与 `b81_webdav_transport_test.dart` 的区别：那份用 `writeRaw` 手工把批次搬进
// `in/<peer>/`，替产品代码补上了搬运缺口；本文件只用 `sync()` 的公开返回值和
// 夹具的原始读数，不替实现做任何搬运。
//
// 夹具只读复用 `support/webdav_fixture_server.dart`（不复制第二份服务端实现）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:core_sync/core_sync.dart';
import 'package:test/test.dart';

import 'support/webdav_fixture_server.dart';

const String _a = 'AAAA-BBBB-CCCC-DDDD';
const String _b = 'EEEE-FFFF-GGGG-HHHH';
const String _deviceA = 'device-a';
const String _deviceB = 'device-b';
const String _peersPrefix = 'fluxlog/v1/peers';

/// 配对期 deriveKey 的等价产物：同一 [seed] 得到同一把 32 字节密钥。
Uint8List _key(int seed) {
  return Uint8List.fromList(
    List<int>.generate(32, (int index) => (index * 13 + seed * 29) % 256),
  );
}

WebDavTransport _transport(
  WebDavFixture fixture, {
  required String machineCode,
  required String peerMachineCode,
  required String deviceId,
  required Uint8List sessionKey,
}) {
  return WebDavTransport(
    rootUri: fixture.rootUri,
    deviceId: deviceId,
    machineCode: machineCode,
    peerMachineCode: peerMachineCode,
    sessionKey: sessionKey,
    displayName: '设备$machineCode',
    timeout: const Duration(seconds: 5),
  );
}

SyncOp _op(String id, int lamport, String deviceId, {String? title}) {
  return SyncOp(
    entityTable: 'note',
    entityId: id,
    op: 'upsert',
    payload: <String, Object?>{
      'title': title ?? 'title-$id',
      'body': 'body-$id',
    },
    lamport: lamport,
    deviceId: deviceId,
    createdAt: 1700000000000 + lamport,
  );
}

/// op 的可比较签名（字段全量，含 payload）。
String _sig(SyncOp op) => jsonEncode(op.toJson());

/// [dir] 直属子项名（按名排序）。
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

void main() {
  late WebDavFixture fixture;

  setUp(() async {
    fixture = WebDavFixture();
    await fixture.start();
  });

  tearDown(() async {
    await fixture.stop();
  });

  test('T1 双向贯通：A 推 3 条 ⇒ B 拉回 3 条且逐条相等', () async {
    final Uint8List key = _key(1);
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: key,
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: key,
    );
    addTearDown(a.close);
    addTearDown(b.close);

    final List<SyncOp> sent = <SyncOp>[
      _op('note-1', 1, _deviceA),
      _op('note-2', 2, _deviceA),
      _op('note-3', 3, _deviceA),
    ];
    final SyncResult pushed = await a.sync(
      cursor: const SyncCursor(lamport: 3, deviceId: _deviceA),
      ops: sent,
    );
    expect(pushed.ok, isTrue);

    final SyncResult pulled = await b.sync(
      cursor: SyncCursor.empty,
      ops: const <SyncOp>[],
    );

    expect(pulled.ok, isTrue);
    expect(pulled.ops.length, 3);
    expect(pulled.ops.map(_sig).toList(), sent.map(_sig).toList());
    expect(b.lastConsumedSeq, greaterThan(0));
  });

  test('T2 反向贯通：B 推 2 条 ⇒ A 拉回 2 条且逐条相等', () async {
    final Uint8List key = _key(2);
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: key,
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: key,
    );
    addTearDown(a.close);
    addTearDown(b.close);

    final List<SyncOp> sent = <SyncOp>[
      _op('note-8', 8, _deviceB),
      _op('note-9', 9, _deviceB),
    ];
    await b.sync(
      cursor: const SyncCursor(lamport: 9, deviceId: _deviceB),
      ops: sent,
    );

    final SyncResult pulled = await a.sync(
      cursor: SyncCursor.empty,
      ops: const <SyncOp>[],
    );
    expect(pulled.ops.length, 2);
    expect(pulled.ops.map(_sig).toList(), sent.map(_sig).toList());
  });

  test('T3 目录落位：A 批次在 A 的 out 箱，B 的副本在 B 的 in 箱', () async {
    final Uint8List key = _key(3);
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: key,
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: key,
    );
    addTearDown(a.close);
    addTearDown(b.close);

    const String aOutDir = '$_peersPrefix/$_a/out/$_b';
    const String bInDir = '$_peersPrefix/$_b/in/$_a';

    // A 推之前：B 的 in 箱里没有任何批次（证明副本是接收方自己搬的）。
    expect(_namesUnder(fixture.files(), bInDir), isEmpty);
    expect(_namesUnder(fixture.files(), aOutDir), isEmpty);

    await a.sync(
      cursor: const SyncCursor(lamport: 2, deviceId: _deviceA),
      ops: <SyncOp>[_op('note-1', 1, _deviceA), _op('note-2', 2, _deviceA)],
    );

    final List<String> aOut = _namesUnder(fixture.files(), aOutDir);
    expect(aOut, <String>['000001.fluxop']);
    // A 推完、B 还没跑：B 的 in 箱仍然空。
    expect(_namesUnder(fixture.files(), bInDir), isEmpty);

    await b.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]);

    final List<String> bIn = _namesUnder(fixture.files(), bInDir);
    expect(bIn, <String>['000001.fluxop']);
    // 副本与源字节逐字节相同。
    expect(
      await fixture.read('$bInDir/000001.fluxop'),
      await fixture.read('$aOutDir/000001.fluxop'),
    );
  });

  test('T4 幂等：B 连跑两次，第二次 applied=0 且不再返回该批', () async {
    final Uint8List key = _key(4);
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: key,
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: key,
    );
    addTearDown(a.close);
    addTearDown(b.close);

    await a.sync(
      cursor: const SyncCursor(lamport: 2, deviceId: _deviceA),
      ops: <SyncOp>[_op('note-1', 1, _deviceA), _op('note-2', 2, _deviceA)],
    );

    final SyncResult first = await b.sync(
      cursor: SyncCursor.empty,
      ops: const <SyncOp>[],
    );
    expect(first.ops.length, 2);
    final int firstSeenSeq = b.lastConsumedSeq;

    final SyncResult second = await b.sync(
      cursor: first.cursor,
      ops: const <SyncOp>[],
      consumedSeq: firstSeenSeq,
    );
    expect(second.applied, 0);
    expect(second.ops, isEmpty);
    expect(b.lastConsumedSeq, firstSeenSeq);
  });

  test('T5 只读对端子树：B 的 sync 不在 peers/<A>/ 上写任何东西', () async {
    final Uint8List key = _key(5);
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: key,
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: key,
    );
    addTearDown(a.close);
    addTearDown(b.close);

    await a.sync(
      cursor: const SyncCursor(lamport: 1, deviceId: _deviceA),
      ops: <SyncOp>[_op('note-1', 1, _deviceA)],
    );

    // A 自己的同步当然会写自己的子树；只判 B 那一段请求。
    final int mark = fixture.requests().length;
    await b.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]);
    final List<WebDavRequestRecord> byB =
        fixture.requests().sublist(mark);

    final List<String> writes = <String>[];
    for (final WebDavRequestRecord record in byB) {
      if (record.method == 'GET' ||
          record.method == 'PROPFIND' ||
          record.method == 'OPTIONS' ||
          record.method == 'HEAD') {
        continue;
      }
      if (record.path.contains('/peers/$_a/')) {
        writes.add('${record.method} ${record.path}');
      }
    }
    expect(writes, isEmpty);

    // B 确实在 A 的 out 箱上读过（否则上面的「没写」毫无意义）。
    final bool readPeerOut = byB.any(
      (WebDavRequestRecord record) =>
          record.method == 'GET' && record.path.contains('peers/$_a/out/$_b'),
    );
    expect(readPeerOut, isTrue);
  });

  test('T6 坏样本：B 的密钥错 ⇒ 必须抛 SyncCryptoException', () async {
    final WebDavTransport a = _transport(
      fixture,
      machineCode: _a,
      peerMachineCode: _b,
      deviceId: _deviceA,
      sessionKey: _key(6),
    );
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: _key(7),
    );
    addTearDown(a.close);
    addTearDown(b.close);

    await a.sync(
      cursor: const SyncCursor(lamport: 1, deviceId: _deviceA),
      ops: <SyncOp>[_op('note-1', 1, _deviceA)],
    );

    await expectLater(
      b.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]),
      throwsA(isA<SyncCryptoException>()),
    );
  });

  test('T8 对端 out 箱不存在（404）⇒ 正常返回空，不抛异常', () async {
    final WebDavTransport b = _transport(
      fixture,
      machineCode: _b,
      peerMachineCode: _a,
      deviceId: _deviceB,
      sessionKey: _key(8),
    );
    addTearDown(b.close);

    final SyncResult result = await b.sync(
      cursor: SyncCursor.empty,
      ops: const <SyncOp>[],
    );
    expect(result.ok, isTrue);
    expect(result.ops, isEmpty);
    expect(result.applied, 0);
  });
}