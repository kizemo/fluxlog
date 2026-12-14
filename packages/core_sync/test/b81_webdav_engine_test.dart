// B81-W4 · 引擎侧双通道（传输工厂 + 游标 + 幂等）
//
// 做什么：坐实派工书 §1–§3 的判据 —— 引擎按 `peer.transport` 经一个可注入的
//   传输工厂选实现（未知值抛异常，不静默回落 LAN），两条通道共用同一套
//   `(lamport, deviceId)` 游标算法，重复批次幂等，失败不推进游标。
// 判据：§5 的 1–7 各有用例；工厂路由给好/坏样本（坏样本命中断言才有鉴别力），
//   C2 用同一批 ops 跑两条通道对比，凭据流另行证明口令只经 provider 进入且不进
//   异常消息。

// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

/// 本机 device id（`OplogWriter` 注入值）。
const String _localDeviceId = 'dev-a';

/// 本机机器码（WebDAV 通道用自己的机器码命名子树）。
const String _localMachineCode = 'AAAABBBBCCCCDDDD';

/// 对端机器码（16 位、已归一化）。
const String _peerMachineCode = '1111222233334444';

/// provider 现问返回的口令。任何日志/异常消息都不许出现它。
const String _davPassword = 'Sup3r-Dav-Passw0rd';

/// 32 字节会话密钥（两条通道共用同一把）。
Uint8List _sessionKey() =>
    Uint8List.fromList(List<int>.generate(32, (int i) => (i * 7) % 256));

/// 一个内存库 + writer + store + 引擎。
final class _Harness {
  factory _Harness({
    String deviceId = _localDeviceId,
    SyncClient? client,
    SyncTransportFactory? factory,
    WebDavCredentialProvider? credentials,
    String machineCode = _localMachineCode,
    Future<String> Function()? machineCodeResolver,
  }) {
    return _Harness._(
      openInMemoryFluxLogDatabase(),
      deviceId,
      client,
      factory,
      credentials,
      machineCode,
      machineCodeResolver,
    );
  }

  _Harness._(
    this.db,
    this.deviceId,
    SyncClient? client,
    SyncTransportFactory? factory,
    WebDavCredentialProvider? credentials,
    String machineCode,
    Future<String> Function()? machineCodeResolver,
  ) : writer = OplogWriter(db, deviceId: deviceId) {
    store = PeerStore(db, oplogWriter: writer);
    engine = SyncEngine(
      db: db,
      oplogWriter: writer,
      peerStore: store,
      client: client,
      transportFactory: factory,
      webDavCredentials: credentials,
      localMachineCode: machineCode,
      localMachineCodeResolver: machineCodeResolver,
    );
    addTearDown(db.close);
  }

  final FluxLogDatabase db;
  final String deviceId;
  final OplogWriter writer;

  late final PeerStore store;
  late final SyncEngine engine;
}

/// 传输 stub：按配置吐出一批 ops，或抛出一条注入的失败。
final class _FakeTransport implements SyncTransport {
  _FakeTransport({this.opsBuilder, this.failure});

  List<SyncOp> Function()? opsBuilder;
  Object? failure;

  int syncCalls = 0;
  SyncCursor? seenCursor;
  int seenOps = 0;

  @override
  String get transportId => 'fake';

  @override
  Future<HelloResult> hello() =>
      throw UnsupportedError('hello is not used by SyncEngine');

  @override
  Future<PairResult> pair({
    required String peerMachineCode,
    required String password,
  }) =>
      throw UnsupportedError('pair is not used by SyncEngine');

  @override
  Future<SyncResult> sync({
    required SyncCursor cursor,
    required List<SyncOp> ops,
  }) async {
    syncCalls += 1;
    seenCursor = cursor;
    seenOps = ops.length;
    final Object? injected = failure;
    if (injected != null) {
      throw injected;
    }
    final List<SyncOp> pulled =
        opsBuilder?.call() ?? const <SyncOp>[];
    return SyncResult(
      ok: true,
      cursor: pulled.isEmpty
          ? SyncCursor.empty
          : SyncCursor(
              lamport: pulled.last.lamport,
              deviceId: pulled.last.deviceId,
            ),
      applied: 0,
      conflicts: 0,
      ops: pulled,
    );
  }
}

/// `SyncClient` stub：证明既有 LAN 通道仍由注入的 client 驱动（C6）。
final class _RecordingClient extends SyncClient {
  int syncCalls = 0;
  String? seenDeviceId;
  String? seenHost;
  int? seenPort;
  SyncCursor? seenCursor;

  @override
  Future<SyncResult> sync({
    required String host,
    required int port,
    required Uint8List sessionKey,
    SyncCursor cursor = SyncCursor.empty,
    List<SyncOp> ops = const <SyncOp>[],
    String? deviceId,
    String? nonce,
  }) async {
    syncCalls += 1;
    seenHost = host;
    seenPort = port;
    seenDeviceId = deviceId;
    seenCursor = cursor;
    return const SyncResult(
      ok: true,
      cursor: SyncCursor.empty,
      applied: 0,
      conflicts: 0,
      ops: <SyncOp>[],
    );
  }
}

/// 一条 peer 行。
SyncPeerRow _peer({
  required String id,
  String transport = 'lan',
  String host = '127.0.0.1',
  int port = 8123,
  String endpoint = '',
  String remoteUser = '',
  int cursorLamport = 0,
  String cursorDeviceId = '',
  // B81-W6：默认仍预置密钥（既有用例零改动），传 `''` 才能造出「无密钥」坏样本。
  String? secretHash,
}) {
  return SyncPeerRow(
    id: id,
    displayName: 'peer $id',
    machineCode: _peerMachineCode,
    secretHash: secretHash ?? base64Encode(_sessionKey()),
    secretSalt: base64Encode(<int>[1, 2, 3, 4]),
    transport: transport,
    lastHost: host,
    lastPort: port,
    cursorLamport: cursorLamport,
    cursorDeviceId: cursorDeviceId,
    lastSyncAt: 0,
    createdAt: 1000,
    updatedAt: 1000,
    deletedAt: null,
    originDeviceId: _localDeviceId,
    rev: 1,
    endpoint: endpoint,
    remoteUser: remoteUser,
  );
}

/// 一条远端 todo upsert op（payload 只需用户字段，`id` 来自 op 信封）。
SyncOp _op({
  required String entityId,
  required int lamport,
  String title = 'remote',
  String deviceId = 'dev-b',
}) {
  return SyncOp(
    entityTable: 'todo',
    entityId: entityId,
    op: 'upsert',
    payload: <String, Object?>{'title': title},
    lamport: lamport,
    deviceId: deviceId,
    createdAt: 1000 + lamport,
  );
}

/// `todo` 行数（幂等判据看的是库内行数，不是返回值）。
Future<int> _todoCount(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db
      .customSelect('SELECT COUNT(*) AS n FROM todo')
      .get();
  return rows.first.data['n']! as int;
}

/// 取一条 peer 行（游标判据一律回读库里）。
Future<SyncPeerRow> _row(PeerStore store, String id) async {
  final SyncPeerRow? row = await store.findById(id);
  expect(row, isNotNull, reason: 'peer "$id" 必须还在库里');
  return row!;
}

void main() {
  group('B81-W4 · 传输工厂路由（§5.1 好/坏样本）', () {
    test("好样本：'lan' ⇒ LanSyncTransport", () {
      final SyncTransport transport = createSyncTransport(
        _peer(id: 'peer-lan'),
        localDeviceId: _localDeviceId,
        localMachineCode: _localMachineCode,
        sessionKey: _sessionKey(),
      );
      expect(transport, isA<LanSyncTransport>());
      expect(transport.transportId, 'lan');
    });

    test("好样本：'webdav' ⇒ WebDavTransport", () {
      final SyncTransport transport = createSyncTransport(
        _peer(
          id: 'peer-dav',
          transport: 'webdav',
          host: '',
          port: 0,
          endpoint: 'https://dav.example.com/root/',
        ),
        localDeviceId: _localDeviceId,
        localMachineCode: _localMachineCode,
        sessionKey: _sessionKey(),
      );
      expect(transport, isA<WebDavTransport>());
      expect(transport.transportId, 'webdav');
    });

    test('坏样本：未知 transport 抛明确异常，不静默回落 LAN', () {
      expect(
        () => createSyncTransport(
          _peer(id: 'peer-x', transport: 'carrier-pigeon'),
          localDeviceId: _localDeviceId,
          sessionKey: _sessionKey(),
        ),
        throwsA(
          isA<SyncChannelException>()
              .having((SyncChannelException e) => e.kind, 'kind',
                  SyncErrorKind.protocol)
              .having((SyncChannelException e) => e.message, 'message',
                  contains('unknown sync transport')),
        ),
      );
    });

    test('坏样本：webdav 行缺 endpoint ⇒ 抛异常而不是当作 LAN', () {
      expect(
        () => createSyncTransport(
          _peer(id: 'peer-dav', transport: 'webdav', host: '', port: 0),
          localDeviceId: _localDeviceId,
          sessionKey: _sessionKey(),
        ),
        throwsA(
          isA<SyncChannelException>().having(
            (SyncChannelException e) => e.message,
            'message',
            contains('no WebDAV endpoint'),
          ),
        ),
      );
    });

    test('坏样本：webdav 行没有会话密钥 ⇒ 抛异常', () {
      expect(
        () => createSyncTransport(
          _peer(
            id: 'peer-dav',
            transport: 'webdav',
            host: '',
            port: 0,
            endpoint: 'https://dav.example.com/root/',
          ),
          localDeviceId: _localDeviceId,
        ),
        throwsA(
          isA<SyncChannelException>().having(
            (SyncChannelException e) => e.message,
            'message',
            contains('no session key'),
          ),
        ),
      );
    });

    test('坏样本（引擎层）：未知 transport 经 syncWithPeer 抛 SyncRunException', () async {
      final _Harness h = _Harness();
      final SyncPeerRow peer = _peer(id: 'peer-x', transport: 'carrier-pigeon');
      // 库是第二道防线：`sync_peer` 有 transport 的 CHECK 约束，未知通道连
      // 落库都过不去。所以这里先证明库拒收，再把这样的行直接交给引擎 ——
      // 正好模拟「老版本/未来版本写下的行」这种真实输入。
      await expectLater(
        h.store.upsertPeer(peer),
        throwsA(
          predicate<Object>(
            (Object e) => e.toString().contains('sync_peer_transport_check'),
            'CHECK constraint sync_peer_transport_check',
          ),
        ),
      );
      expect(await h.store.findById('peer-x'), isNull,
          reason: '未知通道的行不该留在库里');

      await expectLater(
        h.engine.syncWithPeer(peer),
        throwsA(
          isA<SyncRunException>()
              .having((SyncRunException e) => e.code, 'code',
                  SyncErrorCodes.internalError)
              .having((SyncRunException e) => e.message, 'message',
                  contains('unknown sync transport')),
        ),
      );
    });

    // B81-W6 · T2 坏样本：webdav 行没有会话密钥 ⇒ 引擎必须在「取密钥」这一步
    // 就抛 badSignature；既不许静默成功，也不许回落 LAN（注入的 client 零调用）。
    test('T2 坏样本：webdav 行密钥为空 ⇒ syncWithPeer 抛 badSignature 且不回落 LAN',
        () async {
      final _RecordingClient lanClient = _RecordingClient();
      int factoryCalls = 0;
      final _Harness h = _Harness(
        client: lanClient,
        factory: (SyncPeerRow peer) {
          factoryCalls += 1;
          return _FakeTransport();
        },
      );
      final SyncPeerRow noKey = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'https://dav.example.com/root/',
        secretHash: '',
      );

      await expectLater(
        h.engine.syncWithPeer(noKey),
        throwsA(
          isA<PairingException>()
              .having((PairingException e) => e.code, 'code',
                  SyncErrorCodes.badSignature)
              .having((PairingException e) => e.message, 'message',
                  contains('no stored session key')),
        ),
      );
      expect(factoryCalls, 0, reason: '密钥缺失时连载体都不该被造出来');
      expect(lanClient.syncCalls, 0, reason: '密钥缺失不得回落 LAN 通道');
      expect(await _todoCount(h.db), 0, reason: '失败不得落任何远端 op');

      // 好样本对照：同一条行只补齐密钥，同一引擎就必须走到载体并同步成功。
      await h.engine.syncWithPeer(
        _peer(
          id: 'peer-dav',
          transport: 'webdav',
          host: '',
          port: 0,
          endpoint: 'https://dav.example.com/root/',
        ),
      );
      expect(factoryCalls, 1, reason: '密钥齐备就必须造出载体');
      expect(lanClient.syncCalls, 0, reason: '注入了工厂就不该碰 LAN client');
    });

    // B81-W6 · T3 回归护栏：未知通道经 syncWithPeer ⇒ 抛错，且绝不回落 LAN。
    test('T3 坏样本：未知通道经 syncWithPeer 抛错，注入的 LAN client 零调用',
        () async {
      final _RecordingClient lanClient = _RecordingClient();
      final _Harness h = _Harness(client: lanClient);

      await expectLater(
        h.engine.syncWithPeer(_peer(id: 'peer-x', transport: 'carrier-pigeon')),
        throwsA(
          isA<SyncRunException>().having(
            (SyncRunException e) => e.message,
            'message',
            contains('unknown sync transport'),
          ),
        ),
      );
      expect(lanClient.syncCalls, 0, reason: '未知通道不得回落 LAN');
    });
  });

  group('B81-W4 · 游标、幂等、失败（C1–C5）', () {
    test('C1 同批 ops 吃两次 ⇒ 第二次零应用、零冲突、行数不变', () async {
      final _FakeTransport fake = _FakeTransport(
        opsBuilder: () => <SyncOp>[
          _op(entityId: 'todo-1', title: 'one', lamport: 5),
          _op(entityId: 'todo-2', title: 'two', lamport: 6),
        ],
      );
      final _Harness h = _Harness(factory: (SyncPeerRow p) => fake);
      final SyncPeerRow peer = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'https://dav.example.com/root/',
      );
      await h.store.upsertPeer(peer);

      final SyncRunResult first = await h.engine.syncWithPeer(peer);
      expect(first.applied, 2);
      expect(first.conflicts, 0);
      expect(first.pulled, 2);
      expect(await _todoCount(h.db), 2);

      final SyncRunResult second =
          await h.engine.syncWithPeer(await _row(h.store, 'peer-dav'));
      expect(second.applied, 0, reason: '同一批 op 不得被重复应用');
      expect(second.conflicts, 0, reason: '重放不得伪造冲突');
      expect(second.pulled, 2);
      expect(await _todoCount(h.db), 2);
      expect(fake.syncCalls, 2);
      expect(fake.seenCursor!.lamport, 6, reason: '第二次必须带上已推进的游标');
    });

    test('C2 同一批 ops 跑 lan 与 webdav 两条通道 ⇒ 游标逐字一致', () async {
      final List<SyncOp> batch = <SyncOp>[
        _op(entityId: 'todo-a', lamport: 4),
        _op(entityId: 'todo-b', lamport: 9),
      ];

      Future<SyncPeerRow> run(String transport) async {
        final _FakeTransport fake =
            _FakeTransport(opsBuilder: () => List<SyncOp>.of(batch));
        final _Harness h = _Harness(factory: (SyncPeerRow p) => fake);
        final SyncPeerRow peer = _peer(
          id: 'peer-$transport',
          transport: transport,
          endpoint: transport == 'webdav' ? 'https://dav.example.com/root/' : '',
        );
        await h.store.upsertPeer(peer);
        await h.engine.syncWithPeer(peer);
        return _row(h.store, 'peer-$transport');
      }

      final SyncPeerRow lan = await run('lan');
      final SyncPeerRow dav = await run('webdav');

      expect(lan.cursorLamport, 9);
      expect(lan.cursorDeviceId, 'dev-b');
      expect(dav.cursorLamport, lan.cursorLamport,
          reason: 'WebDAV 通道不得另起一套游标算法');
      expect(dav.cursorDeviceId, lan.cursorDeviceId);
    });

    test('C3 同机 lan + webdav 两行 ⇒ 游标各自独立', () async {
      final _FakeTransport lanFake = _FakeTransport(
        opsBuilder: () => <SyncOp>[_op(entityId: 'todo-lan', lamport: 3)],
      );
      final _FakeTransport davFake = _FakeTransport(
        opsBuilder: () => <SyncOp>[
          _op(entityId: 'todo-dav', lamport: 9, deviceId: 'dev-c'),
        ],
      );
      final _Harness h = _Harness(
        factory: (SyncPeerRow p) => p.transport == 'webdav' ? davFake : lanFake,
      );
      final SyncPeerRow lan =
          _peer(id: 'peer-lan', transport: 'lan', host: '10.0.0.2', port: 9000);
      final SyncPeerRow dav = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'https://dav.example.com/root/',
      );
      await h.store.upsertPeer(lan);
      await h.store.upsertPeer(dav);

      await h.engine.syncWithPeer(lan);
      await h.engine.syncWithPeer(dav);

      final SyncPeerRow lanAfter = await _row(h.store, 'peer-lan');
      final SyncPeerRow davAfter = await _row(h.store, 'peer-dav');
      expect(lanAfter.cursorLamport, 3);
      expect(lanAfter.cursorDeviceId, 'dev-b');
      expect(davAfter.cursorLamport, 9, reason: 'WebDAV 行不得被 LAN 行带跑');
      expect(davAfter.cursorDeviceId, 'dev-c');
    });

    test('C4 空批次 ⇒ 游标不推进、不报错、零计数', () async {
      final _FakeTransport fake = _FakeTransport(
        opsBuilder: () => const <SyncOp>[],
      );
      final _Harness h = _Harness(factory: (SyncPeerRow p) => fake);
      final SyncPeerRow peer = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'https://dav.example.com/root/',
        cursorLamport: 11,
        cursorDeviceId: 'dev-c',
      );
      await h.store.upsertPeer(peer);

      final SyncRunResult result = await h.engine.syncWithPeer(peer);
      expect(result.applied, 0);
      expect(result.conflicts, 0);
      expect(result.pulled, 0);
      expect(result.pushed, 0);

      final SyncPeerRow after = await _row(h.store, 'peer-dav');
      expect(after.cursorLamport, 11, reason: '空批次不得推进游标');
      expect(after.cursorDeviceId, 'dev-c');
    });

    test('C5 传输失败 ⇒ 游标保持原值、不落半截', () async {
      final _FakeTransport fake = _FakeTransport(
        failure: SyncChannelException(
          SyncErrorKind.unauthorized,
          'HTTP 401 for https://dav.example.com/root/',
        ),
      );
      final _Harness h = _Harness(factory: (SyncPeerRow p) => fake);
      final SyncPeerRow peer = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'https://dav.example.com/root/',
        cursorLamport: 21,
        cursorDeviceId: 'dev-c',
      );
      await h.store.upsertPeer(peer);

      await expectLater(
        h.engine.syncWithPeer(peer),
        throwsA(
          isA<SyncRunException>()
              .having((SyncRunException e) => e.code, 'code',
                  SyncErrorCodes.internalError)
              .having((SyncRunException e) => e.message, 'message',
                  allOf(contains('peer-dav'), contains('unauthorized'))),
        ),
      );

      final SyncPeerRow after = await _row(h.store, 'peer-dav');
      expect(after.cursorLamport, 21);
      expect(after.cursorDeviceId, 'dev-c');
      expect(await _todoCount(h.db), 0);
    });
  });

  group('B81-W4 · 凭据流（§5.7）', () {
    test('WebDAV 口令只经 provider 现问，且不进异常消息', () async {
      int providerCalls = 0;
      final _Harness h = _Harness(
        credentials: () async {
          providerCalls += 1;
          return const WebDavCredentials(
            user: 'dav-user',
            password: _davPassword,
          );
        },
      );
      // 127.0.0.1:1 必定连不上：给了确定性的失败路径，同时证明 provider 在
      // 任何 I/O 之前就被问到（WebDavTransport._withCredentialsScope 的语义）。
      final SyncPeerRow peer = _peer(
        id: 'peer-dav',
        transport: 'webdav',
        host: '',
        port: 0,
        endpoint: 'http://127.0.0.1:1/dav/',
        remoteUser: 'dav-user',
      );
      await h.store.upsertPeer(peer);

      Object? failure;
      try {
        await h.engine.syncWithPeer(peer);
      } catch (error) {
        failure = error;
      }

      expect(providerCalls, 1, reason: '引擎必须现问 provider，不能从库里读口令');
      expect(failure, isA<SyncRunException>());
      final SyncRunException run = failure! as SyncRunException;
      expect(run.message, contains('sync with peer "peer-dav"'));
      expect(run.message, isNot(contains(_davPassword)),
          reason: '异常消息里出现口令明文');
      expect(run.toString(), isNot(contains(_davPassword)));

      // 负控：peer 行里没有口令，连密文也没有 —— 库不是口令来源。
      final SyncPeerRow row = await _row(h.store, 'peer-dav');
      expect(row.remoteSecret, isNull);
      expect(row.remoteSecretSalt, isNull);
      final List<QueryRow> raw =
          await h.db.customSelect('SELECT * FROM sync_peer').get();
      for (final Map<String, Object?> line in raw.map(
        (QueryRow r) => r.data,
      )) {
        for (final Object? value in line.values) {
          expect(value?.toString().contains(_davPassword) ?? false, isFalse,
              reason: 'sync_peer 行里出现口令明文');
        }
      }
    });
  });

  group('B81-W4 · 既有 LAN 通道不回归（C6）', () {
    test('默认工厂把注入的 SyncClient 交给 LAN 传输', () async {
      final _RecordingClient client = _RecordingClient();
      final _Harness h = _Harness(client: client);
      final SyncPeerRow peer = _peer(
        id: 'peer-lan',
        transport: 'lan',
        host: '10.0.0.9',
        port: 4321,
        cursorLamport: 7,
        cursorDeviceId: 'dev-b',
      );
      await h.store.upsertPeer(peer);

      final SyncRunResult result = await h.engine.syncWithPeer(peer);

      expect(client.syncCalls, 1);
      expect(client.seenHost, '10.0.0.9');
      expect(client.seenPort, 4321);
      expect(client.seenDeviceId, _localDeviceId);
      expect(client.seenCursor!.lamport, 7);
      expect(result.pulled, 0);
      expect(result.pushed, 0);
    });
  });

  // B81-W7 · §2.5 方案 A：本机机器码在同步时经 resolver 现取。
  group('B81-W7 · 本机机器码 resolver（§2.5 方案 A）', () {
    SyncPeerRow davPeer() => _peer(
          id: 'peer-dav',
          transport: 'webdav',
          host: '',
          port: 0,
          endpoint: 'http://127.0.0.1:1/dav/',
          remoteUser: 'dav-user',
        );

    test('好样本：显式 localMachineCode 优先，resolver 一次都不问', () async {
      int resolverCalls = 0;
      final _Harness h = _Harness(
        machineCode: _localMachineCode,
        machineCodeResolver: () async {
          resolverCalls += 1;
          return 'ZZZZZZZZZZZZZZZZ';
        },
      );
      expect(await h.engine.resolveLocalMachineCode(), _localMachineCode);
      expect(resolverCalls, 0, reason: '显式值非空时不得再问 resolver');
    });

    test('好样本：显式为空 ⇒ resolver 生效，且值真的进到载体里', () async {
      int resolverCalls = 0;
      final _Harness h = _Harness(
        machineCode: '',
        machineCodeResolver: () async {
          resolverCalls += 1;
          return _localMachineCode;
        },
      );
      expect(await h.engine.resolveLocalMachineCode(), _localMachineCode);
      expect(resolverCalls, 1);

      // 载体构造器会校验机器码是合法路径段；resolver 返回合法值 ⇒ 报的错只能
      // 是 I/O 那类，绝不会是「机器码不合法」。这是非空值的判别性证据。
      await h.store.upsertPeer(davPeer());
      Object? failure;
      try {
        await h.engine.syncWithPeer(davPeer());
      } catch (error) {
        failure = error; // 127.0.0.1:1 必定连不上，这就是确定性的失败路径。
      }
      expect(failure, isA<SyncRunException>());
      expect((failure! as SyncRunException).message, isNot(contains('机器码')));
      expect(resolverCalls, 2, reason: '每次同步都现取，不缓存');
    });

    test('坏样本：resolver 返回非法机器码 ⇒ 载体明确拒绝，不静默写无名目录', () async {
      final _Harness h = _Harness(
        machineCode: '',
        machineCodeResolver: () async => 'bad code!',
      );
      await h.store.upsertPeer(davPeer());

      await expectLater(
        h.engine.syncWithPeer(davPeer()),
        throwsA(
          isA<SyncRunException>()
              .having((SyncRunException e) => e.message, 'message',
                  contains('机器码'))
              .having((SyncRunException e) => e.message, 'message',
                  contains('protocol')),
        ),
      );
    });

    test('坏样本对照：显式与 resolver 都不给 ⇒ 空串 ⇒ 载体明确拒绝', () async {
      final _Harness h = _Harness(machineCode: '');
      expect(await h.engine.resolveLocalMachineCode(), '');
      await h.store.upsertPeer(davPeer());
      await expectLater(
        h.engine.syncWithPeer(davPeer()),
        throwsA(isA<SyncRunException>().having(
          (SyncRunException e) => e.message,
          'message',
          contains('机器码'),
        )),
      );
    });
  });
}
