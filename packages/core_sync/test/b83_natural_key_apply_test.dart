// ignore_for_file: public_member_api_docs

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

/// One in-memory database plus the writer/store/engine wired over it.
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

SyncOp _op({
  String entityTable = 'todo',
  required String entityId,
  String op = 'upsert',
  Map<String, Object?> payload = const <String, Object?>{},
  required int lamport,
  String deviceId = 'dev-b',
  int createdAt = 9000,
}) {
  return SyncOp(
    entityTable: entityTable,
    entityId: entityId,
    op: op,
    payload: payload,
    lamport: lamport,
    deviceId: deviceId,
    createdAt: createdAt,
  );
}

Future<void> _insertSetting(
  FluxLogDatabase db, {
  required String id,
  required String key,
  String value = '',
  int updatedAt = 1000,
  String originDeviceId = 'dev-a',
}) async {
  await db.into(db.settings).insert(
        SettingsCompanion.insert(
          id: id,
          key: key,
          value: Value<String>(value),
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: originDeviceId,
        ),
      );
}

Future<void> _insertDayLog(
  FluxLogDatabase db, {
  required String id,
  required String date,
  String moodNote = '',
  int updatedAt = 1000,
  String originDeviceId = 'dev-a',
}) async {
  await db.into(db.dayLog).insert(
        DayLogCompanion.insert(
          id: id,
          date: date,
          moodNote: Value<String>(moodNote),
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: originDeviceId,
        ),
      );
}

Future<void> _insertHabit(
  FluxLogDatabase db, {
  required String id,
  required String name,
  int updatedAt = 1000,
  String originDeviceId = 'dev-a',
}) async {
  await db.into(db.habit).insert(
        HabitCompanion.insert(
          id: id,
          name: name,
          startDate: '2026-01-01',
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: originDeviceId,
        ),
      );
}

Future<void> _insertCheckin(
  FluxLogDatabase db, {
  required String id,
  required String habitId,
  required String date,
  String note = '',
  int updatedAt = 1000,
  String originDeviceId = 'dev-a',
}) async {
  await db.into(db.habitCheckin).insert(
        HabitCheckinCompanion.insert(
          id: id,
          habitId: habitId,
          date: date,
          note: Value<String>(note),
          createdAt: updatedAt,
          updatedAt: updatedAt,
          originDeviceId: originDeviceId,
        ),
      );
}

/// A local oplog entry, so the row carries a local version of its own.
Future<void> _insertLocalOp(
  FluxLogDatabase db, {
  required String entityTable,
  required String entityId,
  required int lamport,
  String deviceId = 'dev-a',
  int createdAt = 1000,
}) async {
  await db.into(db.oplog).insert(
        OplogCompanion.insert(
          entityTable: entityTable,
          entityId: entityId,
          op: 'upsert',
          lamport: lamport,
          deviceId: deviceId,
          createdAt: createdAt,
          synced: const Value<int>(0),
        ),
      );
}

Future<List<Map<String, Object?>>> _settingRows(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT id, key, value, updated_at, deleted_at, origin_device_id, rev '
    'FROM settings ORDER BY id ASC',
    readsFrom: <ResultSetImplementation>{db.settings},
  ).get();
  return rows.map((QueryRow row) => row.data).toList(growable: false);
}

Future<List<Map<String, Object?>>> _dayLogRows(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT id, date, mood_note, updated_at, origin_device_id, rev '
    'FROM day_log ORDER BY id ASC',
    readsFrom: <ResultSetImplementation>{db.dayLog},
  ).get();
  return rows.map((QueryRow row) => row.data).toList(growable: false);
}

Future<List<Map<String, Object?>>> _checkinRows(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect(
    'SELECT id, habit_id, date, note, updated_at, origin_device_id, rev '
    'FROM habit_checkin ORDER BY id ASC',
    readsFrom: <ResultSetImplementation>{db.habitCheckin},
  ).get();
  return rows.map((QueryRow row) => row.data).toList(growable: false);
}

void main() {
  test(
      'B83 N1 a remote op with an unknown id is redirected onto the row its '
      'unique key names', () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-1',
          lamport: 99,
          payload: <String, Object?>{
            'key': 'startup.selfcheck.last',
            'value': '2000',
          },
        ),
      ],
    );

    expect(result.applied, 1);
    expect(result.conflicts, 0);
    expect(result.skipped, 0);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 1, reason: 'the unique key must not be duplicated');
    expect(rows.single['id'], 'local-1', reason: 'the local row keeps its id');
    expect(rows.single['value'], '2000');
    expect(rows.single['updated_at'], 9000);
    expect(rows.single['origin_device_id'], 'dev-b');
    expect(rows.single['rev'], 2);
  });

  test(
      'B83 N2 a remote op carrying a different unique key is not redirected',
      () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-2',
          lamport: 99,
          payload: <String, Object?>{
            'key': 'other.key',
            'value': '3000',
          },
        ),
      ],
    );

    expect(result.applied, 1);
    expect(result.conflicts, 0);
    expect(result.skipped, 0);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 2);
    expect(rows.first['id'], 'local-1');
    expect(rows.first['value'], '1000');
    expect(rows.last['id'], 'remote-2');
    expect(rows.last['value'], '3000');
  });

  test(
      'B83 N3 the unique key is read from the live schema of every table',
      () async {
    final _Harness h = _Harness();
    await _insertDayLog(
      h.db,
      id: 'local-day',
      date: '2026-12-13',
      moodNote: 'local',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'day_log',
          entityId: 'remote-day',
          lamport: 99,
          payload: <String, Object?>{
            'date': '2026-12-13',
            'mood_note': 'remote',
          },
        ),
      ],
    );

    expect(result.applied, 1);
    expect(result.conflicts, 0);

    final List<Map<String, Object?>> rows = await _dayLogRows(h.db);
    expect(rows.length, 1);
    expect(rows.single['id'], 'local-day');
    expect(rows.single['mood_note'], 'remote');
    expect(rows.single['origin_device_id'], 'dev-b');
  });

  test('B83 N4 a composite unique key redirects as well', () async {
    final _Harness h = _Harness();
    await _insertHabit(h.db, id: 'habit-1', name: 'Read');
    await _insertCheckin(
      h.db,
      id: 'local-checkin',
      habitId: 'habit-1',
      date: '2026-12-13',
      note: 'local',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'habit_checkin',
          entityId: 'remote-checkin',
          lamport: 99,
          payload: <String, Object?>{
            'habit_id': 'habit-1',
            'date': '2026-12-13',
            'note': 'remote',
          },
        ),
      ],
    );

    expect(result.applied, 1);
    expect(result.conflicts, 0);

    final List<Map<String, Object?>> rows = await _checkinRows(h.db);
    expect(rows.length, 1);
    expect(rows.single['id'], 'local-checkin');
    expect(rows.single['note'], 'remote');
  });

  test(
      'B83 N5 a newer local write keeps the row and parks the disagreement',
      () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );
    await _insertLocalOp(
      h.db,
      entityTable: 'settings',
      entityId: 'local-1',
      lamport: 50,
      createdAt: 5000,
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-1',
          lamport: 10,
          createdAt: 4000,
          payload: <String, Object?>{
            'key': 'startup.selfcheck.last',
            'value': '2000',
          },
        ),
      ],
    );

    expect(result.applied, 0);
    expect(result.conflicts, 1);
    expect(result.skipped, 0);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 1, reason: 'no duplicate row may be created');
    expect(rows.single['value'], '1000');

    final List<SyncConflictRow> conflicts =
        await h.engine.listConflicts(peerId: 'dev-b');
    expect(conflicts.length, 1);
    expect(conflicts.single.fieldName, 'value');
    expect(conflicts.single.entityId, 'local-1');
  });

  test('B83 N6 replaying a redirected op is a silent no-op', () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );
    final SyncOp op = _op(
      entityTable: 'settings',
      entityId: 'remote-1',
      lamport: 99,
      payload: <String, Object?>{
        'key': 'startup.selfcheck.last',
        'value': '2000',
      },
    );

    final RemoteApplyResult first = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[op],
    );
    expect(first.applied, 1);
    final List<Map<String, Object?>> snapshot = await _settingRows(h.db);

    final RemoteApplyResult second = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[op],
    );
    expect(second.applied, 0);
    expect(second.conflicts, 0);
    expect(second.skipped, 0);
    expect(await _settingRows(h.db), snapshot);
    expect(await h.engine.listConflicts(peerId: 'dev-b'), isEmpty);
  });

  test('B83 N7 a redirected op does not roll the rest of the batch back',
      () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-1',
          lamport: 99,
          payload: <String, Object?>{
            'key': 'startup.selfcheck.last',
            'value': '2000',
          },
        ),
        _op(
          entityTable: 'todo',
          entityId: 'remote-todo',
          lamport: 100,
          payload: <String, Object?>{'title': 'from peer'},
        ),
      ],
    );

    expect(result.applied, 2);
    expect(result.conflicts, 0);
    expect(result.skipped, 0);

    final List<Map<String, Object?>> settings = await _settingRows(h.db);
    expect(settings.length, 1);
    expect(settings.single['value'], '2000');

    final List<QueryRow> todos = await h.db.customSelect(
      'SELECT id, title FROM todo',
      readsFrom: <ResultSetImplementation>{h.db.todo},
    ).get();
    expect(todos.length, 1);
    expect(todos.single.data['title'], 'from peer');
  });

  test('B83 N8 a delete carrying the unique key tombstones the local row',
      () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-1',
          op: 'delete',
          lamport: 99,
          createdAt: 7000,
          payload: <String, Object?>{
            'key': 'startup.selfcheck.last',
            'deleted_at': 7000,
          },
        ),
      ],
    );

    expect(result.applied, 1);
    expect(result.conflicts, 0);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 1);
    expect(rows.single['id'], 'local-1');
    expect(rows.single['deleted_at'], 7000);
  });

  test(
      'B83 N9 a delete without the unique key cannot be redirected and is '
      'parked instead of failing', () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '1000',
    );

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-b',
      ops: <SyncOp>[
        _op(
          entityTable: 'settings',
          entityId: 'remote-1',
          op: 'delete',
          lamport: 99,
          createdAt: 7000,
          payload: <String, Object?>{'deleted_at': 7000},
        ),
      ],
    );

    expect(result.applied, 0);
    expect(result.conflicts, 1);
    expect(result.skipped, 1);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 1, reason: 'no duplicate row may be created');
    expect(rows.single['deleted_at'], isNull);

    final List<SyncConflictRow> conflicts =
        await h.engine.listConflicts(peerId: 'dev-b');
    expect(conflicts.single.fieldName, missingColumnsFieldName);
  });

  test(
      'B83 N10 the batch the paired phone really sent is applied without an '
      'integrity error', () async {
    final _Harness h = _Harness();
    await _insertSetting(
      h.db,
      id: 'local-1',
      key: 'startup.selfcheck.last',
      value: '999',
    );

    // The five ops the phone pushed in the failed pairing round, verbatim.
    final List<SyncOp> batch = <SyncOp>[
      for (int index = 1; index <= 5; index++)
        _op(
          entityTable: 'settings',
          entityId: '01a26f1d-df78-7925-8f77-a6c83d3a0f73',
          lamport: index,
          deviceId: 'dev-hp1g5v6le0',
          createdAt: 1000 * index,
          payload: <String, Object?>{
            'key': 'startup.selfcheck.last',
            'value': '${1000 * index}',
          },
        ),
    ];

    final RemoteApplyResult result = await h.engine.applyRemoteOps(
      peerId: 'dev-hp1g5v6le0',
      ops: batch,
    );

    expect(result.applied, 5);
    expect(result.conflicts, 0);
    expect(result.skipped, 0);

    final List<Map<String, Object?>> rows = await _settingRows(h.db);
    expect(rows.length, 1, reason: 'the unique key must not be duplicated');
    expect(rows.single['id'], 'local-1');
    expect(rows.single['value'], '5000');
    expect(rows.single['origin_device_id'], 'dev-hp1g5v6le0');
    expect(rows.single['rev'], 6);
  });
}
