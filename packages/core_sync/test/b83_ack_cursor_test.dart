// B83 · 缺口② 判别用例：拉取游标与写游标必须彻底分离。
//
// 症状（第十棒现场）：WebDAV 推送批次把**拉取**游标当成本机 op 的水位线发出去，
// 对端再用它回 ack，于是本机把「对端流里的位置」当成了「对端收下我的位置」，
// `markSyncedUpTo` 清掉了从没送达的本地 op（写丢失 / 全量重推）。
//
// 覆盖：
//   K1 回执只清对端真的收下的 op（拉取侧的游标再大也不许清）
//   K2 回执推进后不再重推（`collectUnsentOps()` 清空、pushed 归零）
//   K3 WebDAV 批次携带**写游标**，且返回的两个游标互不覆盖
//   K4 无数据轮也能回执：对端 `device.json` 的 `pullCursor`，并由本机回写

// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

import 'support/webdav_fixture_server.dart';

const String _me = 'AAAA-BBBB-CCCC-DDDD';
const String _peer = 'EEEE-FFFF-GGGG-HHHH';
const String _peersPrefix = 'fluxlog/v1/peers';
const String _myDeviceId = 'dev-me';
const String _peerDeviceId = 'dev-peer';

final Uint8List _sessionKey = Uint8List.fromList(
  List<int>.generate(32, (int index) => (index * 11 + 5) % 256),
);

/// 一个内存库 + writer + store + 引擎（载体由 [transport] 注入）。
final class _Harness {
  _Harness(this._transport) : db = openInMemoryFluxLogDatabase() {
    writer = OplogWriter(db, deviceId: _myDeviceId);
    store = PeerStore(db, oplogWriter: writer);
    engine = SyncEngine(
      db: db,
      oplogWriter: writer,
      peerStore: store,
      transportFactory: (SyncPeerRow peer) => _transport,
    );
    addTearDown(db.close);
  }

  final FluxLogDatabase db;
  final SyncTransport _transport;
  late final OplogWriter writer;
  late final PeerStore store;
  late final SyncEngine engine;
}

/// 假载体：两个游标各说各话，用来证明引擎只信 ack。
final class _FakeTransport implements SyncTransport {
  _FakeTransport({this.cursor = SyncCursor.empty, this.ackCursor});

  SyncCursor cursor;
  SyncCursor? ackCursor;
  int calls = 0;

  @override
  String get transportId => 'fake';

  @override
  Future<HelloResult> hello() => throw UnsupportedError('unused');

  @override
  Future<PairResult> pair({
    required String peerMachineCode,
    required String password,
  }) =>
      throw UnsupportedError('unused');

  @override
  Future<SyncResult> sync({
    required SyncCursor cursor,
    required List<SyncOp> ops,
  }) async {
    calls += 1;
    return SyncResult(
      ok: true,
      cursor: this.cursor,
      ackCursor: ackCursor,
      applied: 0,
      conflicts: 0,
      ops: const <SyncOp>[],
    );
  }
}

SyncPeerRow _peerRow({
  String id = 'peer-b',
  String transport = 'lan',
  String endpoint = 'https://dav.example.com/root/',
  String remoteUser = 'u',
}) {
  return SyncPeerRow(
    id: id,
    displayName: 'peer $id',
    machineCode: _peer,
    secretHash: base64Encode(_sessionKey),
    secretSalt: base64Encode(<int>[1, 2, 3, 4]),
    transport: transport,
    lastHost: transport == 'lan' ? '127.0.0.1' : '',
    lastPort: transport == 'lan' ? 8123 : 0,
    cursorLamport: 0,
    cursorDeviceId: '',
    lastSyncAt: 0,
    createdAt: 1000,
    updatedAt: 1000,
    deletedAt: null,
    originDeviceId: _myDeviceId,
    rev: 1,
    endpoint: endpoint,
    remoteUser: remoteUser,
  );
}

/// 一条本地未同步 op（`synced = 0`）。
Future<void> _insertLocalOp(
  FluxLogDatabase db, {
  required int lamport,
  String deviceId = _myDeviceId,
}) async {
  await db.into(db.oplog).insert(
        OplogCompanion.insert(
          entityTable: 'todo',
          entityId: 'todo-$lamport',
          op: 'upsert',
          lamport: lamport,
          deviceId: deviceId,
          createdAt: 1000 + lamport,
          synced: const Value<int>(0),
        ),
      );
}

/// 读 `oplog` 里每条 op 的 (lamport, synced)。
Future<List<(int, int)>> _syncedFlags(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db
      .customSelect(
        'SELECT lamport, synced FROM oplog ORDER BY lamport ASC',
        readsFrom: <ResultSetImplementation>{db.oplog},
      )
      .get();
  return rows
      .map((QueryRow row) => (
            row.data['lamport']! as int,
            row.data['synced']! as int,
          ))
      .toList(growable: false);
}

WebDavTransport _transport(WebDavFixture fixture) {
  return WebDavTransport(
    rootUri: fixture.rootUri,
    deviceId: _myDeviceId,
    machineCode: _me,
    peerMachineCode: _peer,
    sessionKey: _sessionKey,
    displayName: '笔记本',
    timeout: const Duration(seconds: 5),
  );
}

SyncOp _noteOp(String id, int lamport, String deviceId) {
  return SyncOp(
    entityTable: 'note',
    entityId: id,
    op: 'upsert',
    payload: <String, Object?>{'title': 't-$id'},
    lamport: lamport,
    deviceId: deviceId,
    createdAt: 1700000000000 + lamport,
  );
}

Future<List<int>> _sealedBytes(SyncRequest request) async {
  final EncryptedPayload payload = await seal(
    _sessionKey,
    Uint8List.fromList(utf8.encode(jsonEncode(request.toJson()))),
  );
  return utf8.encode(payload.encode());
}

Future<SyncRequest> _openBatch(List<int> sealed) async {
  final EncryptedPayload payload = EncryptedPayload.decode(utf8.decode(sealed));
  final Map<String, Object?> plain = (jsonDecode(
    utf8.decode(await open(_sessionKey, payload)),
  ) as Map)
      .map(
        (Object? key, Object? value) =>
            MapEntry<String, Object?>(key.toString(), value),
      );
  return SyncRequest.fromJson(plain);
}

void main() {
  group('B83 写游标 · 引擎侧', () {
    test('K1 回执只清对端真的收下的 op，拉取侧游标再大也不许清', () async {
      final _FakeTransport fake = _FakeTransport(
        // 拉取侧：对端流里已经到 9（旧实现会把这个当写游标用）。
        cursor: const SyncCursor(lamport: 9, deviceId: _peerDeviceId),
        // 对端真正收下的只有 2 条。
        ackCursor: const SyncCursor(lamport: 2, deviceId: _myDeviceId),
      );
      final _Harness h = _Harness(fake);
      await h.store.upsertPeer(_peerRow());
      for (int lamport = 1; lamport <= 3; lamport++) {
        await _insertLocalOp(h.db, lamport: lamport);
      }

      final SyncRunResult first =
          await h.engine.syncWithPeer(await h.store.findById('peer-b') ?? _peerRow());

      expect(first.pushed, 3);
      expect(
        await _syncedFlags(h.db),
        <(int, int)>[(1, 1), (2, 1), (3, 0)],
        reason: '只有 lamport ≤ 2 被对端收下；9 是对端流里的位置，不是回执',
      );
      expect(first.cursor.lamport, 2, reason: 'SyncRunResult 报的是回执');
    });

    test('K2 回执推进后不再重推：pushed 归零、待发队列清空', () async {
      final _FakeTransport fake = _FakeTransport(
        ackCursor: const SyncCursor(lamport: 2, deviceId: _myDeviceId),
      );
      final _Harness h = _Harness(fake);
      final SyncPeerRow peer = _peerRow();
      await h.store.upsertPeer(peer);
      for (int lamport = 1; lamport <= 3; lamport++) {
        await _insertLocalOp(h.db, lamport: lamport);
      }

      await h.engine.syncWithPeer(peer);
      expect(
        (await h.engine.collectUnsentOps()).map((SyncOp op) => op.lamport),
        <int>[3],
        reason: '第二次只该带对端还没收下的那一条',
      );

      fake.ackCursor = const SyncCursor(lamport: 3, deviceId: _myDeviceId);
      final SyncRunResult second =
          await h.engine.syncWithPeer(await h.store.findById('peer-b') ?? peer);
      expect(second.pushed, 1);

      final SyncRunResult third =
          await h.engine.syncWithPeer(await h.store.findById('peer-b') ?? peer);
      expect(third.pushed, 0, reason: '回执到齐后不得再重推');
      expect(await h.engine.collectUnsentOps(), isEmpty);
    });
  });

  group('B83 写游标 · WebDAV 载体', () {
    late WebDavFixture fixture;

    setUp(() async {
      fixture = WebDavFixture();
      await fixture.start();
    });

    tearDown(() async {
      await fixture.stop();
    });

    test('K3 批次携带写游标，返回的拉取游标与回执互不覆盖', () async {
      const String inDir = '$_peersPrefix/$_me/in/$_peer';
      await fixture.writeRaw(
        '$inDir/000001.fluxop',
        await _sealedBytes(
          SyncRequest(
            v: protocolVersion,
            // 对端说：我吃掉你到 4（写游标）。
            cursor: const SyncCursor(lamport: 4, deviceId: _myDeviceId),
            ops: <SyncOp>[_noteOp('p1', 4, _peerDeviceId)],
          ),
        ),
      );

      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);
      const SyncCursor pullCursor = SyncCursor(lamport: 7, deviceId: _myDeviceId);

      final SyncResult result = await transport.sync(
        cursor: pullCursor,
        ops: <SyncOp>[_noteOp('n1', 8, _myDeviceId)],
      );

      expect(result.peerAckCursor.lamport, 4);
      expect(result.peerAckCursor.deviceId, _myDeviceId);
      expect(
        result.cursor.lamport,
        7,
        reason: '拉取侧沿用既有合成口径（含传入游标），与回执分离',
      );

      // 上传批次里的 cursor 必须是「对端吃掉我到哪了」，而不是拉取进度。
      final List<int> sealed = fixture
          .files()['$_peersPrefix/$_me/out/$_peer/000001.fluxop']!;
      final SyncRequest pushed = await _openBatch(sealed);
      expect(pushed.cursor.lamport, 7);
      expect(pushed.cursor.deviceId, _myDeviceId);
      expect(
        pushed.ops.map((SyncOp op) => op.entityId).toList(),
        <String>['n1'],
      );
    });

    test('K4 无数据轮也能回执：对端 device.json 的 pullCursor 生效并回写', () async {
      // 对端没有任何批次，只在 device.json 里声明收下到 5。
      await fixture.writeRaw(
        '$_peersPrefix/$_peer/device.json',
        utf8.encode(
          jsonEncode(<String, Object?>{
            'deviceId': _peerDeviceId,
            'machineCode': _peer,
            'pullCursor': '5|$_myDeviceId',
            'updatedAt': 1,
          }),
        ),
      );
      // 同时有一批待拉：证明本机把自己的拉取进度也发布出去。
      await fixture.writeRaw(
        '$_peersPrefix/$_me/in/$_peer/000001.fluxop',
        await _sealedBytes(
          SyncRequest(
            v: protocolVersion,
            cursor: const SyncCursor(lamport: 2, deviceId: _myDeviceId),
            ops: <SyncOp>[_noteOp('p1', 3, _peerDeviceId)],
          ),
        ),
      );

      final WebDavTransport transport = _transport(fixture);
      addTearDown(transport.close);

      final SyncResult result = await transport.sync(
        cursor: SyncCursor.empty,
        ops: const <SyncOp>[],
      );

      expect(
        result.peerAckCursor.lamport,
        5,
        reason: '批次回执(2) 与 device.json 回执(5) 取最大 ⇒ 5',
      );

      final Map<String, Object?> published = jsonDecode(
        utf8.decode(
          await fixture.read('$_peersPrefix/$_me/device.json'),
        ),
      ) as Map<String, Object?>;
      expect(
        published['pullCursor'],
        '3|$_peerDeviceId',
        reason: '本轮吃到的 op 必须发布出去，下一轮对端才能回执',
      );
    });
  });
}
