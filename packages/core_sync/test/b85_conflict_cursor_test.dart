// B85 判别用例：产生了未裁决冲突的 op 版本不得被「已消费」判据吞掉。
//
// 症状（真机现场）：对端 settings 行比本机新，本机还有一条没送达的本地写，
// 于是 `_mergeUpsert` 按设计把差异停进 `sync_conflict`（resolved = 0），
// 但同一轮又把 `sync_applied|table|id` 水位写成了这个版本、把 `sync_peer.cursor`
// 推到这个版本之后。此后每一轮同步该 op 都被判为「已消费」：
//   * 行水位命中 ⇒ `continue`，`_mergeUpsert` 根本不再跑；
//   * 拉取游标已越过 ⇒ LAN 通道下对端再也不会重发它。
// 结果是「用户把本地写送出去之后，远端那个更新永远落不了地」。
//
// 覆盖：
//   C1 未裁决冲突的 op 不被行水位吞掉：重投递仍会应用远端新值；且拉取游标
//      不得越过它（两条判据缺一，op 依旧会被吞）
//   C2 用户裁决（resolved = 1）之后回落到旧路径：重投递是静默 no-op，
//      冲突行不被复活（防止修复过度：只认未裁决的冲突）
//   C3 无冲突的行，水位与游标行为逐字不变（回放仍是 no-op，游标照常推满）
//   C4 冲突仍未裁决时，重复投递不制造冲突行改写（rev 不涨）

// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

const String _peerMachineCode = 'EEEE-FFFF-GGGG-HHHH';
const String _localDeviceId = 'dev-a';
const String _peerDeviceId = 'dev-b';
const String _peerId = 'peer-b';
const String _todoId = 'todo-b85';

final Uint8List _sessionKey = Uint8List.fromList(
  List<int>.generate(32, (int index) => (index * 13 + 7) % 256),
);

/// 一个内存库 + writer + store + 引擎（载体由 [transport] 注入）。
final class _Harness {
  _Harness(this.transport) : db = openInMemoryFluxLogDatabase() {
    final OplogWriter writer = OplogWriter(db, deviceId: _localDeviceId);
    store = PeerStore(db, oplogWriter: writer);
    engine = SyncEngine(
      db: db,
      oplogWriter: writer,
      peerStore: store,
      transportFactory: (SyncPeerRow peer) => transport,
    );
    addTearDown(db.close);
  }

  final FluxLogDatabase db;
  final _FakeTransport transport;
  late final PeerStore store;
  late final SyncEngine engine;
}

/// 假载体：每轮都回放同一批 op（WebDAV 收件箱默认 `consumedSeq = 0` 的行为）。
final class _FakeTransport implements SyncTransport {
  _FakeTransport(this.ops);

  /// 本轮对端投递的 op。
  List<SyncOp> ops;

  /// 最近一次调用里引擎传进来的拉取游标。
  SyncCursor lastCursor = SyncCursor.empty;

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
    lastCursor = cursor;
    return SyncResult(
      ok: true,
      cursor: SyncCursor.empty,
      // 显式给空回执：拉取进度绝不能当成本机 op 的回执。
      ackCursor: SyncCursor.empty,
      applied: 0,
      conflicts: 0,
      ops: this.ops,
    );
  }
}

SyncPeerRow _peerRow() {
  return SyncPeerRow(
    id: _peerId,
    displayName: 'peer $_peerId',
    machineCode: _peerMachineCode,
    secretHash: base64Encode(_sessionKey),
    secretSalt: base64Encode(<int>[1, 2, 3, 4]),
    transport: 'lan',
    lastHost: '127.0.0.1',
    lastPort: 8123,
    cursorLamport: 0,
    cursorDeviceId: '',
    lastSyncAt: 0,
    createdAt: 1000,
    updatedAt: 1000,
    deletedAt: null,
    originDeviceId: _localDeviceId,
    rev: 1,
    endpoint: '',
    remoteUser: '',
  );
}

Future<void> _seedTodo(
  FluxLogDatabase db, {
  required String title,
  required int updatedAt,
}) async {
  await db.into(db.todo).insert(
        TodoCompanion.insert(
          id: _todoId,
          title: title,
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: _localDeviceId,
        ),
      );
}

/// 用户在本地改过、但还没有任何对端收下的那一笔写。
Future<void> _seedPendingOp(FluxLogDatabase db, {int lamport = 10}) async {
  await db.into(db.oplog).insert(
        OplogCompanion.insert(
          entityTable: 'todo',
          entityId: _todoId,
          op: 'upsert',
          payload: const Value<String?>('{}'),
          lamport: lamport,
          deviceId: _localDeviceId,
          createdAt: 1000,
          synced: const Value<int>(0),
        ),
      );
}

SyncOp _remoteOp({
  int lamport = 3,
  int createdAt = 3000,
  String title = 'remote',
}) {
  return SyncOp(
    entityTable: 'todo',
    entityId: _todoId,
    op: 'upsert',
    payload: <String, Object?>{'title': title},
    lamport: lamport,
    deviceId: _peerDeviceId,
    createdAt: createdAt,
  );
}

Future<Map<String, Object?>?> _todoRow(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT title, updated_at, origin_device_id FROM todo WHERE id = ?1',
    variables: const <Variable<Object>>[Variable<String>(_todoId)],
    readsFrom: <ResultSetImplementation>{db.todo},
  ).get();
  return rows.isEmpty ? null : rows.first.data;
}

/// 读到 [table]/[id] 的行水位原文（`"<lamport>|<deviceId>"`）。
Future<String?> _watermark(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT value FROM sync_state WHERE key = ?1',
    variables: const <Variable<Object>>[
      Variable<String>('sync_applied|todo|$_todoId'),
    ],
    readsFrom: <ResultSetImplementation>{db.syncState},
  ).get();
  return rows.isEmpty ? null : rows.first.data['value'] as String?;
}

Future<int> _conflictRev(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT rev FROM sync_conflict ORDER BY id ASC',
    readsFrom: <ResultSetImplementation>{db.syncConflict},
  ).get();
  return rows.isEmpty ? -1 : rows.first.data['rev']! as int;
}

Future<SyncPeerRow> _peer(_Harness h) async =>
    await h.store.findById(_peerId) ?? _peerRow();

/// 游标 [cursor] 是否严格落后于 [op] 的版本。
bool _isBefore(SyncPeerRow cursor, SyncOp op) {
  if (cursor.cursorLamport != op.lamport) {
    return cursor.cursorLamport < op.lamport;
  }
  return cursor.cursorDeviceId.compareTo(op.deviceId) < 0;
}

void main() {
  test('C1 未裁决冲突的 op 不被行水位吞掉：重投递仍会应用远端新值', () async {
    final SyncOp remote = _remoteOp();
    final _Harness h = _Harness(_FakeTransport(<SyncOp>[remote]));
    await h.store.upsertPeer(_peerRow());
    await _seedTodo(h.db, title: 'local', updatedAt: 1000);
    await _seedPendingOp(h.db);

    final SyncRunResult first = await h.engine.syncWithPeer(await _peer(h));

    expect(first.conflicts, 1);
    expect(first.applied, 0);
    final Map<String, Object?> afterFirst = (await _todoRow(h.db))!;
    expect(afterFirst['title'], 'local', reason: '有本地未送达的写，差异只能进冲突箱');
    expect(
      await _watermark(h.db),
      '${remote.lamport}|$_peerDeviceId',
      reason: '行水位照旧写入 —— 拦下回放的是未裁决冲突查询，不是水位本身',
    );

    // 判据二：拉取游标不得越过这条 op，否则 LAN 通道下对端再也不会重发。
    expect(
      _isBefore(await _peer(h), remote),
      isTrue,
      reason: '拉取游标被未裁决冲突的 op 挡住',
    );

    // 用户那条本地写终于被对端收下（数据其实没丢，只是还没送达）。
    await h.engine.markSyncedUpTo(
      const SyncCursor(lamport: 10, deviceId: _localDeviceId),
    );

    final SyncRunResult second = await h.engine.syncWithPeer(await _peer(h));

    expect(
      second.applied,
      greaterThan(0),
      reason: '同一 op 重投递必须重新走 _mergeUpsert，而不是被当成已消费',
    );
    expect(second.skipped, 0);
    final Map<String, Object?> afterSecond = (await _todoRow(h.db))!;
    expect(afterSecond['title'], 'remote', reason: '远端 updated_at 更新，按行时钟取胜');
    expect(afterSecond['updated_at'], remote.createdAt);
    expect(afterSecond['origin_device_id'], _peerDeviceId);
  });

  test('C2 已裁决（resolved = 1）之后回落到旧路径：重投递静默 no-op', () async {
    final SyncOp remote = _remoteOp();
    final _Harness h = _Harness(_FakeTransport(<SyncOp>[remote]));
    await h.store.upsertPeer(_peerRow());
    await _seedTodo(h.db, title: 'local', updatedAt: 1000);
    await _seedPendingOp(h.db);

    await h.engine.syncWithPeer(await _peer(h));
    expect((await h.engine.listConflicts(peerId: _peerId)).length, 1);

    await h.db.customUpdate(
      'UPDATE sync_conflict SET resolved = 1',
      updates: <ResultSetImplementation>{h.db.syncConflict},
    );

    // 本地写仍未送达 ⇒ 若无条件放行，回放会把刚裁决的冲突重新写回 resolved = 0。
    final SyncRunResult second = await h.engine.syncWithPeer(await _peer(h));

    expect(second.applied, 0, reason: '已裁决的版本恢复「已消费」语义');
    expect(second.conflicts, 0, reason: '不得复活刚被裁决的冲突');
    expect((await _todoRow(h.db))!['title'], 'local');
    expect(
      await h.engine.listConflicts(peerId: _peerId),
      isEmpty,
      reason: '裁决结果必须保持，修复只对 resolved = 0 生效',
    );
  });

  test('C3 无冲突的行，水位与游标行为逐字不变', () async {
    final SyncOp remote = _remoteOp();
    final _Harness h = _Harness(_FakeTransport(<SyncOp>[remote]));
    await h.store.upsertPeer(_peerRow());
    // 没有本地待发写：远端更新直接赢，不产生冲突。
    await _seedTodo(h.db, title: 'local', updatedAt: 1000);

    final SyncRunResult first = await h.engine.syncWithPeer(await _peer(h));

    expect(first.applied, greaterThan(0));
    expect(first.conflicts, 0);
    expect((await _todoRow(h.db))!['title'], 'remote');
    expect(await _watermark(h.db), '${remote.lamport}|$_peerDeviceId');
    final SyncPeerRow advanced = await _peer(h);
    expect(advanced.cursorLamport, remote.lamport);
    expect(advanced.cursorDeviceId, _peerDeviceId, reason: '没有冲突 ⇒ 游标照常推满');

    final SyncRunResult second = await h.engine.syncWithPeer(await _peer(h));

    expect(second.applied, 0, reason: '回放仍是静默 no-op');
    expect(second.conflicts, 0);
    expect(second.skipped, 0);
    final SyncPeerRow settled = await _peer(h);
    expect(settled.cursorLamport, remote.lamport);
    expect(settled.cursorDeviceId, _peerDeviceId, reason: '游标不回退');
  });

  test('C4 冲突仍未裁决时，重复投递不制造冲突行改写（rev 不涨）', () async {
    final SyncOp remote = _remoteOp();
    final _Harness h = _Harness(_FakeTransport(<SyncOp>[remote]));
    await h.store.upsertPeer(_peerRow());
    await _seedTodo(h.db, title: 'local', updatedAt: 1000);
    await _seedPendingOp(h.db);

    await h.engine.syncWithPeer(await _peer(h));
    final int revAfterFirst = await _conflictRev(h.db);
    expect(revAfterFirst, greaterThan(0));

    final SyncRunResult second = await h.engine.syncWithPeer(await _peer(h));

    expect(second.conflicts, 1, reason: '结论没变：远端仍然输给本地未送达的写');
    expect(second.applied, 0);
    expect((await _todoRow(h.db))!['title'], 'local');
    expect(
      await _conflictRev(h.db),
      revAfterFirst,
      reason: '内容逐字相同 ⇒ 不得改写，否则每轮同步都涨一次 rev',
    );
  });
}
