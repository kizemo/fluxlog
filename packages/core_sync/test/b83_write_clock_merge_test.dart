// B83 · 缺口① 判别用例：行版本必须用行自己的时间语义（updated_at 毫秒 +
// device_id 字典序 tie-break），而不是 `(lamport, deviceId)` 或 `sync_applied|`
// 水位线。
//
// 第十棒 MERGE_VERDICT=FAIL 的现场：桌面库残留 `9|dev-hovukt7vzd` 水位线，
// 手机写入的 lamport 只有 1–7，于是手机更新的值被「更旧的版本」压住，进了冲突箱。
// 用例 W1 就是这个现场的回归护栏。
//
// 覆盖：W1 遗留水位线不压住更新的远端写 / W2 远端更旧时静默保留本地 /
// W3 有未同步本地写才算真冲突 / W4 两端确定性收敛 / W5 重放幂等 /
// W6 同毫秒由 device_id 决定。

// ignore_for_file: public_member_api_docs

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

/// 一个内存库 + writer + store + 引擎。
final class _Harness {
  factory _Harness({String deviceId = 'dev-a'}) {
    return _Harness._(openInMemoryFluxLogDatabase(), deviceId);
  }

  _Harness._(this.db, this.deviceId)
      : writer = OplogWriter(db, deviceId: deviceId) {
    store = PeerStore(db, oplogWriter: writer);
    engine = SyncEngine(db: db, oplogWriter: writer, peerStore: store);
    addTearDown(db.close);
  }

  final FluxLogDatabase db;
  final String deviceId;
  final OplogWriter writer;

  late final PeerStore store;
  late final SyncEngine engine;
}

const String _key = 'startup.selfcheck.last';

SyncOp _settingOp({
  required String value,
  required int createdAt,
  String deviceId = 'dev-b',
  int lamport = 1,
  String entityId = 's-1',
}) {
  return SyncOp(
    entityTable: 'settings',
    entityId: entityId,
    op: 'upsert',
    payload: <String, Object?>{'key': _key, 'value': value},
    lamport: lamport,
    deviceId: deviceId,
    createdAt: createdAt,
  );
}

Future<void> _insertSetting(
  FluxLogDatabase db, {
  String id = 's-1',
  String value = '',
  int updatedAt = 1000,
  String originDeviceId = 'dev-a',
}) async {
  await db.into(db.settings).insert(
        SettingsCompanion.insert(
          id: id,
          key: _key,
          value: Value<String>(value),
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: originDeviceId,
        ),
      );
}

/// 一条**本地未同步**的 oplog 行（`synced = 0`）。
Future<void> _insertPendingOp(
  FluxLogDatabase db, {
  required int lamport,
  String deviceId = 'dev-a',
  int createdAt = 1000,
  int synced = 0,
}) async {
  await db.into(db.oplog).insert(
        OplogCompanion.insert(
          entityTable: 'settings',
          entityId: 's-1',
          op: 'upsert',
          lamport: lamport,
          deviceId: deviceId,
          createdAt: createdAt,
          synced: Value<int>(synced),
        ),
      );
}

/// 写一条遗留的 `sync_applied|` 水位线，模拟上一版本留下的脏状态。
Future<void> _seedAppliedWatermark(
  FluxLogDatabase db, {
  String table = 'settings',
  String entityId = 's-1',
  int lamport = 9,
  String deviceId = 'dev-hovukt7vzd',
}) async {
  final String key = 'sync_applied|$table|$entityId';
  await db.into(db.syncState).insert(
        SyncStateCompanion.insert(
          id: key,
          key: key,
          value: Value<String>('$lamport|$deviceId'),
          createdAt: 1000,
          updatedAt: 1000,
          originDeviceId: 'dev-a',
        ),
      );
}

Future<Map<String, Object?>> _row(FluxLogDatabase db, [String id = 's-1']) async {
  final List<QueryRow> rows = await db
      .customSelect(
        'SELECT id, key, value, updated_at, origin_device_id FROM settings '
        'WHERE id = ?1',
        variables: <Variable<Object>>[Variable<String>(id)],
        readsFrom: <ResultSetImplementation>{db.settings},
      )
      .get();
  return rows.single.data;
}

void main() {
  test('W1 遗留 sync_applied 水位线不得压住更新的远端写', () async {
    final _Harness h = _Harness();
    // 桌面：本机行停在 5000，并被上一版本写下了 9|dev-hovukt7vzd 的水位线。
    await _insertSetting(h.db, value: '1000', updatedAt: 5000);
    await _seedAppliedWatermark(h.db, lamport: 9);

    // 手机：值更新（6000），但 lamport 只有 1。
    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-phone',
      ops: <SyncOp>[
        _settingOp(
          value: '2000',
          createdAt: 6000,
          deviceId: 'dev-phone',
          lamport: 1,
        ),
      ],
    );

    expect(result.applied, 1, reason: '后写者胜：6000 > 5000 必须落地');
    expect(result.conflicts, 0, reason: '没有本地未同步写，就不是冲突');
    final Map<String, Object?> row = await _row(h.db);
    expect(row['value'], '2000');
    expect(row['updated_at'], 6000);
    expect(row['origin_device_id'], 'dev-phone');
    expect(
      await h.engine.listConflicts(peerId: 'dev-phone'),
      isEmpty,
      reason: '冲突箱必须为空：现场故障正是这里塞进 5 条',
    );
  });

  test('W2 远端更旧时静默保留本地，连 lamport 更高也不覆盖', () async {
    final _Harness h = _Harness();
    await _insertSetting(h.db, value: 'local', updatedAt: 8000);
    // synced = 1 的历史写（已送达），不算未同步写。
    await _insertPendingOp(h.db, lamport: 40, createdAt: 8000, synced: 1);

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _settingOp(value: 'remote', createdAt: 7000, lamport: 99),
      ],
    );

    expect(result.applied, 0);
    expect(result.conflicts, 0, reason: '本地更新就是答案，不该打扰用户');
    final Map<String, Object?> row = await _row(h.db);
    expect(row['value'], 'local');
    expect(row['updated_at'], 8000, reason: '行时钟不得回退');
  });

  test('W3 只有未同步的本地写才升级为冲突', () async {
    final _Harness h = _Harness();
    await _insertSetting(h.db, value: 'local', updatedAt: 1000);
    await _insertPendingOp(h.db, lamport: 5, createdAt: 1000);

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[_settingOp(value: 'remote', createdAt: 9000, lamport: 10)],
    );

    expect(result.applied, 0);
    expect(result.conflicts, 1);
    final Map<String, Object?> row = await _row(h.db);
    expect(row['value'], 'local', reason: '未送达的本地写不得被静默覆盖');
    final List<SyncConflictRow> conflicts =
        await h.engine.listConflicts(peerId: 'dev-b');
    expect(conflicts.single.fieldName, 'value');
  });

  test('W4 两端同输入 ⇒ 收敛到同一个值（与 lamport 无关）', () async {
    final _Harness a = _Harness(deviceId: 'dev-a');
    final _Harness b = _Harness(deviceId: 'dev-b');
    await _insertSetting(a.db, value: 'A', updatedAt: 5000, originDeviceId: 'dev-a');
    await _insertSetting(b.db, value: 'B', updatedAt: 6000, originDeviceId: 'dev-b');

    final SyncOp fromA =
        _settingOp(value: 'A', createdAt: 5000, deviceId: 'dev-a', lamport: 7);
    final SyncOp fromB =
        _settingOp(value: 'B', createdAt: 6000, deviceId: 'dev-b', lamport: 3);

    final RemoteApplyResult atA =
        await a.engine.applyRemoteOps(peerId: 'dev-b', ops: <SyncOp>[fromB]);
    final RemoteApplyResult atB =
        await b.engine.applyRemoteOps(peerId: 'dev-a', ops: <SyncOp>[fromA]);

    expect(atA.applied, 1);
    expect(atA.conflicts, 0);
    expect(atB.applied, 0);
    expect(atB.conflicts, 0);

    final Map<String, Object?> rowA = await _row(a.db);
    final Map<String, Object?> rowB = await _row(b.db);
    expect(rowA['value'], 'B');
    expect(rowB['value'], 'B', reason: '两端必须收敛：lamport 7 > 3 也不能让 A 赢');
    expect(rowA['updated_at'], rowB['updated_at']);
    expect(rowA['origin_device_id'], rowB['origin_device_id']);
  });

  test('W5 同一批重放两次：第二次零应用、行逐字不变', () async {
    final _Harness h = _Harness();
    await _insertSetting(h.db, value: 'old', updatedAt: 1000);
    final SyncOp op = _settingOp(value: 'new', createdAt: 6000, lamport: 4);

    final RemoteApplyResult first =
        await h.engine.applyRemoteOps(peerId: 'dev-b', ops: <SyncOp>[op]);
    expect(first.applied, 1);
    final Map<String, Object?> after = await _row(h.db);

    final RemoteApplyResult second =
        await h.engine.applyRemoteOps(peerId: 'dev-b', ops: <SyncOp>[op]);
    expect(second.applied, 0, reason: '重放不得再次前进');
    expect(second.conflicts, 0, reason: '重放不得伪造冲突');
    expect(await _row(h.db), after);
  });

  test('W6 同一毫秒由 device_id 字典序决定，双向对称', () async {
    final _Harness lower = _Harness();
    await _insertSetting(
      lower.db,
      value: 'local',
      updatedAt: 5000,
      originDeviceId: 'dev-a',
    );
    final RemoteApplyResult wins = await lower.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[_settingOp(value: 'remote', createdAt: 5000)],
    );
    expect(wins.applied, 1, reason: 'dev-b > dev-a ⇒ 远端赢');
    expect((await _row(lower.db))['value'], 'remote');

    final _Harness higher = _Harness();
    await _insertSetting(
      higher.db,
      value: 'local',
      updatedAt: 5000,
      originDeviceId: 'dev-c',
    );
    final RemoteApplyResult loses = await higher.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[_settingOp(value: 'remote', createdAt: 5000)],
    );
    expect(loses.applied, 0, reason: 'dev-b < dev-c ⇒ 本地赢');
    expect(loses.conflicts, 0);
    expect((await _row(higher.db))['value'], 'local');
  });
}
