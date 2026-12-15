// =============================================================================
// core_db · schema v10 → v11 迁移门禁（B79 · Worker W1）
// =============================================================================
// 契约：v11 **只给 `reminder` 加 2 列**（`notify_pc` / `notify_mobile`，
// `INTEGER NOT NULL DEFAULT 0`，顺序固定、追加在 `rev` 之后），
// 不加表、不改既有列、升级路径不加 CHECK（SQLite 不能 ALTER 追加约束）。
//
// 判据：
//   红 = v10 夹具升级后 `PRAGMA table_info(reminder)` 里查不到两列，
//        或 `PRAGMA user_version` 没落到 13；
//   绿 = 两列齐全（名 + 类型 + NOT NULL + 默认值 0 + 末两列顺序）
//        + 老行既有列逐字不变、新列取 0
//        + 重复打开结构不变。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

const String _seedReminderId = 'rm-v10-legacy-1';

void main() {
  test('版本常量 = 14，v12 只登记 reminder 的两列', () {
    expect(currentSchemaVersion, 14);
    expect(schemaV11ColumnNames, <String>{'notify_pc', 'notify_mobile'});
  });

  test('空库：user_version = 14，reminder 末两列是 notify_pc / notify_mobile', () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();

    expect(await _userVersion(db), 14);

    final List<Map<String, Object?>> info = await _tableInfo(db, 'reminder');
    expect(info[info.length - 2]['name'], 'notify_pc');
    expect(info.last['name'], 'notify_mobile');
    for (final Map<String, Object?> column in info.sublist(info.length - 2)) {
      expect(column['type'], 'INTEGER');
      expect(column['notnull'], 1);
      expect(column['dflt_value'], '0');
    }

    // 新建库路径带 CHECK：越界取值必须被拒。
    await expectLater(
      db.customStatement(
        'INSERT INTO reminder (id, target_type, target_id, remind_at, '
        'created_at, updated_at, origin_device_id, notify_pc) '
        "VALUES ('rm-bad', 'plan_item', 'pi', 0, 0, 0, 'dev', 2)",
      ),
      throwsA(anything),
    );
  });

  test('v10 库升级到 v11：补齐两列，老行原样保留且新列取 0', () async {
    final File file = await _buildV10Fixture();

    final FluxLogDatabase upgraded = FluxLogDatabase(NativeDatabase(file));
    addTearDown(() async {
      await upgraded.close();
      _deleteTempDir(file.parent);
    });
    await upgraded.customSelect('SELECT 1').get();

    expect(
      await _userVersion(upgraded),
      14,
      reason: '升级后 user_version 必须落到 14',
    );

    final List<Map<String, Object?>> info = await _tableInfo(upgraded, 'reminder');
    expect(
      info.map((c) => c['name']).toList(),
      containsAll(<String>['notify_pc', 'notify_mobile']),
      reason: '升级路径必须补出两列',
    );
    expect(info[info.length - 2]['name'], 'notify_pc', reason: '顺序固定为 notify_pc → notify_mobile');
    expect(info.last['name'], 'notify_mobile');
    for (final Map<String, Object?> column in info.sublist(info.length - 2)) {
      expect(column['type'], 'INTEGER');
      expect(column['notnull'], 1);
      expect(column['dflt_value'], '0');
    }

    final Map<String, Object?> row = (await upgraded
            .customSelect(
              'SELECT id, target_type, target_id, remind_at, enabled, rev, '
              'notify_pc, notify_mobile FROM reminder WHERE id = ?',
              variables: <Variable<Object>>[
                const Variable<String>(_seedReminderId),
              ],
            )
            .getSingle())
        .data;
    expect(row['target_type'], 'plan_item');
    expect(row['target_id'], 'pi-v10-1');
    expect(row['remind_at'], 1800000000000);
    expect(row['enabled'], 1);
    expect(row['rev'], 2);
    expect(row['notify_pc'], 0, reason: '存量行两个通道默认关闭');
    expect(row['notify_mobile'], 0);

    // 幂等：再开一次连接，结构不变、不重复加列。
    final int columnsBefore = info.length;
    final FluxLogDatabase again = FluxLogDatabase(NativeDatabase(file));
    addTearDown(again.close);
    await again.customSelect('SELECT 1').get();
    expect((await _tableInfo(again, 'reminder')).length, columnsBefore);
    expect(await _userVersion(again), 14);
  });
}

/// 造一个**真正的 v10 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库；
///   2. 把 `reminder` 整表换成 v10 形状（两列带有 CHECK，无法 DROP COLUMN，
///      所以直接 DROP + CREATE，并补回三个索引）；
///   3. `PRAGMA user_version = 10`；
///   4. 塞一行 v10 时代的提醒。
Future<File> _buildV10Fixture() async {
  final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b79_v10');
  addTearDown(() => _deleteTempDir(dir));
  final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final FluxLogDatabase creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final sqlite.Database raw = sqlite.sqlite3.open(file.path);
  raw.execute('DROP TABLE IF EXISTS reminder');
  raw.execute(
    'CREATE TABLE reminder ('
    'id TEXT NOT NULL, '
    'target_type TEXT NOT NULL, '
    'target_id TEXT NOT NULL, '
    'remind_at INTEGER NOT NULL, '
    "repeat_rule TEXT NOT NULL DEFAULT 'none', "
    "repeat_detail TEXT NOT NULL DEFAULT '', "
    'enabled INTEGER NOT NULL DEFAULT 1, '
    'last_fired_at INTEGER, '
    'created_at INTEGER NOT NULL, '
    'updated_at INTEGER NOT NULL, '
    'deleted_at INTEGER, '
    'origin_device_id TEXT NOT NULL, '
    'rev INTEGER NOT NULL DEFAULT 1, '
    'PRIMARY KEY (id), '
    'CONSTRAINT reminder_target_type_check CHECK '
    "(target_type IN ('plan_item', 'todo', 'habit', 'project')), "
    'CONSTRAINT reminder_repeat_rule_check CHECK '
    "(repeat_rule IN ('none', 'daily', 'weekly', 'monthly', 'yearly')), "
    'CONSTRAINT reminder_enabled_check CHECK (enabled IN (0, 1))'
    ')',
  );
  raw.execute(
    'CREATE INDEX idx_reminder_target ON reminder (target_type, target_id)',
  );
  raw.execute('CREATE INDEX idx_reminder_remind_at ON reminder (remind_at)');
  raw.execute(
    'CREATE INDEX idx_reminder_enabled ON reminder (enabled, remind_at)',
  );
  raw.execute('PRAGMA user_version = 10');
  raw.execute(
    'INSERT INTO reminder (id, target_type, target_id, remind_at, repeat_rule, '
    'repeat_detail, enabled, last_fired_at, created_at, updated_at, '
    'origin_device_id, rev) '
    "VALUES ('$_seedReminderId', 'plan_item', 'pi-v10-1', 1800000000000, "
    "'none', '', 1, NULL, 1700000000000, 1700000000000, 'dev-v10', 2)",
  );
  raw.close();
  return file;
}

Future<List<Map<String, Object?>>> _tableInfo(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect('PRAGMA table_info("$table")').get();
  return rows.map((r) => r.data).toList(growable: false);
}

Future<int> _userVersion(FluxLogDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version').getSingle();
  return row.data['user_version']! as int;
}

/// 删临时目录（锁未释放时忽略）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}
