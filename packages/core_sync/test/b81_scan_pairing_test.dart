// B82-W3Q · 扫码配对（core_sync 侧）：免口令落 peer 行
//
// 做什么：给 PairingService.upsertPeerFromCredential 逐条坐实派工书 §2.3 的
//   A1–A10 —— 坏凭据必须在**写库之前**被拒（库里 0 行），好凭据必须逐字落库，
//   同一对端重复导入必须仍是 1 行（不是 2 行）。
// 判据：每条坏样本除「抛 PairingException(期望的 code)」外，还在**同一 harness**
//   立即补一次好样本对照 —— 命中断言证明这次拒绝有鉴别力，而不是这条路径根本
//   写不进去；A8 的全库扫描同时给正控（密钥 base64 必须在库里）与负控（口令
//   明文必须不在库里）。

import 'dart:convert';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

/// 本机 device id（`OplogWriter` 注入值，等于 `resolveDeviceId()` 的结果）。
const String _localDeviceId = 'dev-local';

/// 扫码带来的对端 device id。
const String _peerId = 'dev-phone';

/// 扫码带来的对端机器码（已归一化的 16 位）。
const String _peerCode = '1111222233334444';

/// 扫码带来的对端地址。
const String _host = '192.168.1.23';

/// 扫码带来的对端端口。
const int _port = 45678;

/// 配对口令明文。本 API 收不到它，库中更不该出现它。
const String _password = 'S3cret-Scan-Passw0rd';

/// base64 的 16 字节配对 salt。
const String _saltBase64 = 'AAECAwQFBgcICQoLDA0ODw==';

/// 一个内存库 + writer + 配对服务。
final class _Harness {
  _Harness() : db = openInMemoryFluxLogDatabase() {
    writer = OplogWriter(db, deviceId: _localDeviceId);
    pairing = PairingService(db: db, oplogWriter: writer);
    addTearDown(db.close);
  }

  final FluxLogDatabase db;
  late final OplogWriter writer;
  late final PairingService pairing;
}

/// 客户端 stub：只用来证明 `pairWithPeer` 的既有落库行为没被本棒改动。
final class _StubClient extends SyncClient {
  @override
  Future<PairResult> pair({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String deviceId,
    String displayName = '',
  }) async {
    return PairResult.ok(
      deviceId: 'legacy-peer',
      machineCode: machineCode,
      salt: base64Encode(<int>[9, 9, 9, 9]),
      sessionKey: Uint8List.fromList(List<int>.filled(sessionKeyLength, 3)),
    );
  }
}

/// 会话密钥 = 由 [_password] 与 [_saltBase64] 真派生出来的 32 字节，base64 后
/// 才是扫码载荷里的 `key`。Meno 化：PBKDF2 只跑一次。
Future<String>? _cachedKeyBase64;

Future<String> _keyBase64() {
  return _cachedKeyBase64 ??= deriveKey(_password, base64Decode(_saltBase64))
      .then((Uint8List key) => base64Encode(key));
}

/// 合规凭据（各字段可按坏样本需要单点覆盖）。
Future<PeerCredential> _credential({
  String peerDeviceId = _peerId,
  String peerMachineCode = _peerCode,
  String peerDisplayName = 'Field Phone',
  String host = _host,
  int port = _port,
  String? sessionKeyBase64,
  String saltBase64 = _saltBase64,
}) async {
  return PeerCredential(
    peerDeviceId: peerDeviceId,
    peerMachineCode: peerMachineCode,
    peerDisplayName: peerDisplayName,
    host: host,
    port: port,
    sessionKeyBase64: sessionKeyBase64 ?? await _keyBase64(),
    saltBase64: saltBase64,
  );
}

/// `sync_peer` 的原始行（SQL 直读，绕开 drift 的类型映射）。
Future<List<Map<String, Object?>>> _peerRows(FluxLogDatabase db) async {
  final List<QueryRow> rows =
      await db.customSelect('SELECT * FROM sync_peer').get();
  return rows.map((QueryRow row) => row.data).toList(growable: false);
}

/// 全库所有表的全部单元格，扁平化成文本。
Future<List<String>> _allCells(FluxLogDatabase db) async {
  final List<QueryRow> tables = await db.customSelect(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%'",
  ).get();
  final List<String> cells = <String>[];
  for (final QueryRow table in tables) {
    final String name = table.data['name']! as String;
    final List<QueryRow> rows =
        await db.customSelect('SELECT * FROM "$name"').get();
    for (final QueryRow row in rows) {
      for (final Object? value in row.data.values) {
        if (value == null) {
          continue;
        }
        cells.add(
          value is List<int>
              ? utf8.decode(value, allowMalformed: true)
              : value.toString(),
        );
      }
    }
  }
  return cells;
}

/// 断言 [credential] 被拒（[code] 逐字相等、[messageFragment] 出现在
/// `message` 里）且**不落库**，随后补好样本对照。
///
/// `messageFragment` 不是装饰：它钉住「到底哪个守卫拒的」。少了它，一个
/// `host: ''` 的坏样本被 base64 守卫顺手拒掉也会让用例变绿。
Future<void> _expectRejected(
  PeerCredential credential,
  String code, {
  String transport = 'lan',
  String messageFragment = '',
}) async {
  final _Harness h = _Harness();
  await expectLater(
    h.pairing.upsertPeerFromCredential(
      credential: credential,
      transport: transport,
    ),
    throwsA(
      isA<PairingException>()
          .having(
            (PairingException e) => e.code,
            'code',
            code,
          )
          .having(
            (PairingException e) => e.message,
            'message',
            contains(messageFragment),
          ),
    ),
  );
  expect(
    await _peerRows(h.db),
    isEmpty,
    reason: '被拒的凭据不得落库（判据：sync_peer 里 0 行）',
  );

  // 鉴别力对照：同一 harness 换成合规凭据必须写成 1 行。
  final SyncPeerRow control = await h.pairing.upsertPeerFromCredential(
    credential: await _credential(),
  );
  expect(control.id, _peerId);
  expect((await _peerRows(h.db)).length, 1);
}

/// 读 `pairing.dart` 源码，用于 A10 的「签名逐字未变」静态断言。
String _pairingSource() {
  for (final String path in <String>[
    'lib/src/pairing.dart',
    'packages/core_sync/lib/src/pairing.dart',
  ]) {
    final File file = File(path);
    if (file.existsSync()) {
      return file.readAsStringSync();
    }
  }
  fail('找不到 pairing.dart 源码（cwd=${Directory.current.path}）');
}

void main() {
  group('scan pair · 写库前校验 A1–A5 / A9', () {
    test('A1 会话密钥不是 base64 ⇒ badSignature 且不落库', () async {
      await _expectRejected(
        await _credential(sessionKeyBase64: 'not base64 at all !!'),
        SyncErrorCodes.badSignature,
        messageFragment: 'the scanned session key is not base64',
      );
    });

    test('A1b 对端 device id 为空 ⇒ 被拒且不落库', () async {
      await _expectRejected(
        await _credential(peerDeviceId: ''),
        SyncErrorCodes.badRequest,
        messageFragment: 'needs the peer device id',
      );
    });

    test('A2 解码后 31 字节（合法 base64，短一字节）⇒ badSignature 且不落库',
        () async {
      final String short =
          base64Encode(List<int>.filled(sessionKeyLength - 1, 5));
      expect(base64Decode(short).length, 31, reason: '坏样本本身必须是合法 base64');
      await _expectRejected(
        await _credential(sessionKeyBase64: short),
        SyncErrorCodes.badSignature,
        messageFragment: 'must be $sessionKeyLength bytes, got 31',
      );
    });

    test('A2 解码后 33 字节（合法 base64，长一字节）⇒ badSignature 且不落库',
        () async {
      final String long =
          base64Encode(List<int>.filled(sessionKeyLength + 1, 5));
      expect(base64Decode(long).length, 33, reason: '坏样本本身必须是合法 base64');
      await _expectRejected(
        await _credential(sessionKeyBase64: long),
        SyncErrorCodes.badSignature,
        messageFragment: 'must be $sessionKeyLength bytes, got 33',
      );
    });

    test('A3 对端 device id 等于本机 ⇒ 拒绝自配对且不落库', () async {
      await _expectRejected(
        await _credential(peerDeviceId: _localDeviceId),
        SyncErrorCodes.badRequest,
        messageFragment: 'refusing to import device "dev-local"',
      );
    });

    test('A4 端口 0 / 负数 / 65536 ⇒ 被拒且不落库', () async {
      await _expectRejected(
        await _credential(port: 0),
        SyncErrorCodes.badRequest,
        messageFragment: 'port 0 is outside 1..65535',
      );
      await _expectRejected(
        await _credential(port: -1),
        SyncErrorCodes.badRequest,
        messageFragment: 'port -1 is outside 1..65535',
      );
      await _expectRejected(
        await _credential(port: 65536),
        SyncErrorCodes.badRequest,
        messageFragment: 'port 65536 is outside 1..65535',
      );
    });

    test('A4 端口边界 1 与 65535 是可用值（坏样本的对照）', () async {
      final _Harness h = _Harness();
      final SyncPeerRow low = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(port: 1),
      );
      expect(low.lastPort, 1);
      final SyncPeerRow high = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(port: 65535),
      );
      expect(high.lastPort, 65535);
      expect((await _peerRows(h.db)).length, 1);
    });

    test('A4 host 为空 ⇒ 被拒且不落库', () async {
      await _expectRejected(
        await _credential(host: ''),
        SyncErrorCodes.badRequest,
        messageFragment: 'needs the peer host',
      );
    });

    test('A5 机器码为空 ⇒ 被拒且不落库', () async {
      await _expectRejected(
        await _credential(peerMachineCode: ''),
        SyncErrorCodes.badMachineCode,
        messageFragment: 'needs the peer machine code',
      );
    });

    test("A9 transport 只接受 'lan'：'webdav' 被拒且不落库", () async {
      await _expectRejected(
        await _credential(),
        SyncErrorCodes.badRequest,
        transport: 'webdav',
        messageFragment: 'can only create a "lan" peer, not "webdav"',
      );
    });
  });

  group('scan pair · 落库 A6 / 幂等 A7 / 明文零落盘 A8', () {
    test('A6 落库字段逐字，v12 的 WebDAV 列一概不写', () async {
      final _Harness h = _Harness();
      final String keyBase64 = await _keyBase64();
      final SyncPeerRow row = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(peerDisplayName: 'Field Phone'),
      );

      final Map<String, Object?> raw = (await _peerRows(h.db)).single;
      expect(raw['id'], _peerId);
      expect(raw['machine_code'], _peerCode);
      expect(raw['display_name'], 'Field Phone');
      expect(raw['secret_hash'], keyBase64);
      expect(raw['secret_salt'], _saltBase64);
      expect(raw['transport'], 'lan');
      expect(raw['last_host'], _host);
      expect(raw['last_port'], _port);
      expect(raw['cursor_lamport'], 0);
      expect(raw['cursor_device_id'], '');
      expect(raw['last_sync_at'], 0);
      expect(raw['deleted_at'], isNull);
      expect(raw['origin_device_id'], _localDeviceId);
      expect(raw['rev'], 1);
      // v12 的 WebDAV 列：endpoint / remote_user 是 NOT NULL 且默认 ''，
      // 所以「不写」= 保持默认 ''；两个可空列必须留在 NULL。
      expect(raw['endpoint'], '');
      expect(raw['remote_user'], '');
      expect(raw['remote_secret'], isNull);
      expect(raw['remote_secret_salt'], isNull);
      // 两个时间戳来自同一次 nowMillis()。
      expect(raw['created_at'], isA<int>());
      expect(raw['created_at'], raw['updated_at']);

      // 返回的裁剪行与库中一致，且游标未动。
      expect(row.id, raw['id']);
      expect(row.secretHash, raw['secret_hash']);
      expect(row.pullCursor.lamport, 0);
      expect(row.pullCursor.deviceId, '');
      expect(row.isDeleted, isFalse);
      // 对端已拿到地址 ⇒ 后续 syncWithPeer 不会再抛「没地址」。
      expect(row.lastHost, isNotEmpty);
      expect(row.lastPort, greaterThan(0));
    });

    test('A7 同一 peerDeviceId 导入两次仍是一行，createdAt 不变、rev 递增',
        () async {
      final _Harness h = _Harness();
      final SyncPeerRow first = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(peerDisplayName: 'First'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final SyncPeerRow second = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(
          peerDisplayName: 'Second',
          port: 46000,
        ),
      );

      final List<Map<String, Object?>> rows = await _peerRows(h.db);
      expect(rows.length, 1, reason: '同一对端必须只有一行，不是插第二行');
      expect(second.id, first.id);
      expect(second.createdAt, first.createdAt);
      expect(second.updatedAt, greaterThan(first.updatedAt));
      expect(second.rev, first.rev + 1);
      expect(rows.single['display_name'], 'Second');
      expect(rows.single['last_port'], 46000);
      expect(rows.single['created_at'], first.createdAt);
      expect(rows.single['rev'], 2);
    });

    test('A8 全库没有任何单元格等于口令明文（正控：密钥 base64 在库里）',
        () async {
      final _Harness h = _Harness();
      final String keyBase64 = await _keyBase64();
      final SyncPeerRow row = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(),
      );

      // 好样本先证明这把钥匙确实由口令派生，且换口令派生结果不同
      // —— 否则「库里没有口令」可能只是因为没有东西可写。
      expect(base64Encode(await deriveKey(_password, base64Decode(_saltBase64))),
          keyBase64);
      expect(
        base64Encode(
          await deriveKey('$_password-x', base64Decode(_saltBase64)),
        ),
        isNot(keyBase64),
      );
      expect(row.secretHash, keyBase64);
      expect(row.secretHash, isNot(_password));

      final List<String> cells = await _allCells(h.db);
      expect(cells, isNotEmpty, reason: '全库扫描必须真扫到单元格，否则 0 命中不算证据');
      expect(
        cells.where((String cell) => cell.contains(_password)),
        isEmpty,
        reason: '口令明文出现在库里',
      );
      expect(
        cells.where((String cell) => cell.contains(keyBase64)),
        isNotEmpty,
        reason: '正控：会话密钥的 base64 必须落盘',
      );
    });
  });

  group('scan pair · 既有 API 一字不改 A10', () {
    test('pairWithPeer 命名参数与新增方法签名（静态逐字断言）', () {
      final String source = _pairingSource();
      expect(source, contains('Future<PairOutcome> pairWithPeer({'));
      for (final String parameter in <String>[
        'required String host,',
        'required int port,',
        'required String machineCode,',
        'required String password,',
        'required String displayName,',
        "String transport = 'lan',",
      ]) {
        expect(source, contains(parameter),
            reason: 'pairWithPeer 缺了参数 `$parameter`');
      }
      expect(source, contains('Future<SyncPeerRow> upsertPeerFromCredential({'));

      // A8 的签名侧证据：新 API 的入参里根本没有口令字段。
      final int start = source.indexOf('upsertPeerFromCredential({');
      final int end = source.indexOf('}) async {', start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final String signature = source.substring(start, end);
      expect(signature, isNot(contains('password')));
      expect(signature, contains('required PeerCredential credential,'));
      expect(signature, contains("String transport = 'lan',"));
    });

    test('pairWithPeer 行为不变：仍落 rev=1 / 游标 0 / 密钥 base64', () async {
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final OplogWriter writer = OplogWriter(db, deviceId: _localDeviceId);
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        client: _StubClient(),
      );

      final PairOutcome outcome = await pairing.pairWithPeer(
        host: '127.0.0.1',
        port: 8123,
        machineCode: _peerCode,
        password: _password,
        displayName: 'Legacy Peer',
      );

      final Map<String, Object?> raw = (await _peerRows(db)).single;
      expect(outcome.peer.id, 'legacy-peer');
      expect(raw['id'], 'legacy-peer');
      expect(raw['transport'], 'lan');
      expect(raw['rev'], 1);
      expect(raw['cursor_lamport'], 0);
      expect(raw['cursor_device_id'], '');
      expect(raw['last_sync_at'], 0);
      expect(raw['last_host'], '127.0.0.1');
      expect(raw['last_port'], 8123);
      expect(
        raw['secret_hash'],
        base64Encode(List<int>.filled(sessionKeyLength, 3)),
      );
      expect(
        raw.values.where((Object? value) => value == _password),
        isEmpty,
        reason: 'pairWithPeer 也不得把口令明文写进库',
      );
    });
  });

  // 派工书 §9.1 / C7：重复导入必须保留已有拉取游标。
  //
  // 好样本证明「保留」真的发生在**已推进**的游标上（不是只在新行上恰好为 0），
  // 坏样本反过来钉住「保留逻辑写反」—— 旧行的游标不许漏进另一个 peer 的新行。
  group('scan pair · 重复导入保留已有拉取游标（派工书 §9.1）', () {
    test('好样本：重复导入不动游标、仍 1 行、createdAt 不变、rev 抬 1', () async {
      final _Harness h = _Harness();
      final PeerStore store = PeerStore(h.db, oplogWriter: h.writer);

      final SyncPeerRow first = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(),
      );
      await store.savePullCursor(
        _peerId,
        const SyncCursor(lamport: 41, deviceId: 'dev-phone'),
      );
      await store.markSynced(_peerId, host: _host, port: _port, at: 7777);

      // 正控：游标确实推进了，否则「保留」无从判别。
      final Map<String, Object?> advanced = (await _peerRows(h.db)).single;
      expect(advanced['cursor_lamport'], 41);
      expect(advanced['cursor_device_id'], 'dev-phone');
      expect(advanced['last_sync_at'], 7777);

      final SyncPeerRow second = await h.pairing.upsertPeerFromCredential(
        credential: await _credential(peerDisplayName: 'Field Phone 2'),
      );

      final List<Map<String, Object?>> rows = await _peerRows(h.db);
      expect(rows.length, 1, reason: '同一对端重复导入必须仍是 1 行');
      final Map<String, Object?> after = rows.single;
      expect(after['cursor_lamport'], 41, reason: '重复导入把游标复位了');
      expect(after['cursor_device_id'], 'dev-phone', reason: '重复导入清了游标设备');
      expect(after['last_sync_at'], 7777, reason: '重复导入清了上次同步时间');
      expect(after['created_at'], first.createdAt, reason: 'createdAt 必须保住');
      expect(after['rev'], 2, reason: 'rev 仍要抬 1');
      expect(after['display_name'], 'Field Phone 2', reason: '其余字段照常更新');
      expect(second.cursorLamport, 41);
      expect(second.cursorDeviceId, 'dev-phone');
      expect(second.lastSyncAt, 7777);
    });

    test('坏样本：推进过的游标不得污染另一个 peer 的新行', () async {
      final _Harness h = _Harness();
      final PeerStore store = PeerStore(h.db, oplogWriter: h.writer);

      await h.pairing.upsertPeerFromCredential(credential: await _credential());
      await store.savePullCursor(
        _peerId,
        const SyncCursor(lamport: 77, deviceId: 'dev-phone'),
      );
      await store.markSynced(_peerId, host: _host, port: _port, at: 9999);

      await h.pairing.upsertPeerFromCredential(
        credential: await _credential(
          peerDeviceId: 'dev-tablet',
          peerMachineCode: '5555666677778888',
          peerDisplayName: 'Field Tablet',
        ),
      );

      final List<Map<String, Object?>> rows = await _peerRows(h.db);
      expect(rows.length, 2);
      final Map<String, Object?> tablet =
          rows.singleWhere((Map<String, Object?> row) => row['id'] == 'dev-tablet');
      expect(tablet['cursor_lamport'], 0, reason: '新行游标被旧行污染');
      expect(tablet['cursor_device_id'], '', reason: '新行游标设备被旧行污染');
      expect(tablet['last_sync_at'], 0, reason: '新行上次同步时间被旧行污染');
      expect(tablet['rev'], 1);

      // 正控：旧行自己的游标一个字节都没被这次导入改掉。
      final Map<String, Object?> phone =
          rows.singleWhere((Map<String, Object?> row) => row['id'] == _peerId);
      expect(phone['cursor_lamport'], 77);
      expect(phone['cursor_device_id'], 'dev-phone');
      expect(phone['last_sync_at'], 9999);
    });
  });
}