// =============================================================================
// core_db · schema v8 habit 频率两列迁移门禁（B41 · Worker A）
// =============================================================================
// 契约：docs/b41-plan.md §2.2 —— schema v7 → v8 **只给 `habit` 加 2 列**
// （frequency_unit / frequency_times，均可空），**不加表**（表数仍 23）、
// 不加/不改具名约束、不重建表、不丢既有行、不动 habit_checkin。
//
// 判据：
//   红 = v7 夹具升级后 `PRAGMA table_info(habit)` 里查不到新列，
//        或 `PRAGMA user_version` 没落到 9；
//   绿 = 新列齐全（逐列名 + 类型 + 可空 + 默认值 + 排在最后两列） +
//        种子行既有列逐字不变、新列为 NULL + 重复打开结构与行数不变 +
//        表 DDL 只追加两段（不重建）。
//
// 夹具口径：**真正的 v7 库** —— 让 drift 按当前 schema 建库，再把 v8 的两列
// DROP 掉并把 `PRAGMA user_version` 写成 7（与 learning_v6_migration_test.dart
// 同款）。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

/// v8 新增的两列（逐列签名：名 | 类型 | 可空 | 默认值 | 主键）。
const List<String> v8HabitColumnSignatures = <String>[
  'frequency_unit|TEXT|notnull=0|default=null|pk=0',
  'frequency_times|INTEGER|notnull=0|default=null|pk=0',
];

/// v8 新增列的列名（夹具退回 v7 时按名 DROP；顺序即迁移加列顺序）。
const List<String> v8HabitColumnNames = <String>[
  'frequency_unit',
  'frequency_times',
];

/// v7 夹具里的老习惯 id。
const String seedHabitId = 'habit-v7-legacy';

void main() {
  group('schema v8 · 版本与列定义', () {
    test('currentSchemaVersion = 12', () {
      expect(currentSchemaVersion, 12);
    });

    test('空库：habit 在既有列之后追加两列频率（可空）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final signatures = await _signatures(db, 'habit');
      expect(
        signatures.length,
        21,
        reason: 'v8 只加 2 列，habit 应是 19 + 2 = 21 列',
      );
      expect(
        signatures.sublist(signatures.length - 2),
        v8HabitColumnSignatures,
        reason: 'v8 新增的 2 列：名 / 类型 / 可空 / 默认值必须逐字符合契约',
      );
    });

    test('空库：表数仍是 25（v8 只加列，不加表）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      expect(tables, hasLength(25));
    });
  });

  group('v7 老库 → v8', () {
    test('升级后 user_version = 12，两列存在且可空，既有行存活、新列为 NULL', () async {
      final file = await _buildV7Fixture();
      final before = _rawSnapshot(file);
      expect(before.userVersion, 7, reason: '夹具必须是真 v7 库');
      expect(before.signatures, hasLength(19), reason: 'v7 的 habit 应有 19 列');

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final after = _rawSnapshot(file);
      expect(after.userVersion, 12, reason: '升级后 user_version 必须落到 12');
      expect(
        after.signatures.sublist(0, 19),
        before.signatures,
        reason: 'v7 的 19 个既有列不许动（顺序与定义都不许变）',
      );
      expect(
        after.signatures.sublist(19),
        v8HabitColumnSignatures,
        reason: 'v8 的两列必须追加在表尾且都可空',
      );

      expect(after.rows, hasLength(1), reason: '升级不许丢行/加行');
      final row = after.rows.single;
      final original = before.rows.single;
      for (final column in <String>[
        'id',
        'name',
        'description',
        'type',
        'target_unit',
        'schedule_type',
        'weekdays',
        'checklist_json',
        'domain',
        'start_date',
        'archived',
        'created_at',
        'updated_at',
        'origin_device_id',
        'rev',
      ]) {
        expect(
          row[column],
          original[column],
          reason: '既有列 $column 被迁移改了',
        );
      }
      expect(
        row['frequency_unit'],
        isNull,
        reason: '既有行的新列默认必须是 NULL',
      );
      expect(
        row['frequency_times'],
        isNull,
        reason: '既有行的新列默认必须是 NULL',
      );

      final integrity = await db
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      expect(integrity.data['integrity_check'], 'ok');
    });

    test('迁移是 ALTER TABLE ADD COLUMN，不重建表（既有 DDL 一字不改）', () async {
      final file = await _buildV7Fixture();
      final beforeSql = _rawTableSql(file, 'habit');

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final afterSql = _rawTableSql(file, 'habit');

      final stripped = afterSql
          .replaceAll(', "frequency_unit" TEXT NULL', '')
          .replaceAll(', "frequency_times" INTEGER NULL', '');
      expect(
        stripped,
        beforeSql,
        reason: '升级只许在原 DDL 上追加 2 列，既有列定义一字不许重写',
      );
      expect(afterSql, contains('"frequency_unit" TEXT NULL'));
      expect(afterSql, contains('"frequency_times" INTEGER NULL'));
    });

    test('重复打开：结构、行与值都不变（不重复加列、不清数据）', () async {
      final file = await _buildV7Fixture();

      final first = await _openAndSnapshot(file);
      final second = await _openAndSnapshot(file);

      expect(first.userVersion, 12);
      expect(second.userVersion, 12);
      expect(first.signatures, hasLength(21));
      expect(second.signatures, first.signatures, reason: '第二次打开不许改结构');
      expect(second.rows, hasLength(1), reason: '第二次打开不许丢行/加行');
      expect(second.rows.single['name'], first.rows.single['name']);
      expect(second.rows.single['frequency_unit'], isNull);
      expect(second.rows.single['frequency_times'], isNull);
    });
  });

  group('空库（v8 新建）', () {
    test('同一文件库开两次：列数恒 21', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_b41_v8_fresh');
      addTearDown(() => _deleteTempDir(dir));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      for (var i = 0; i < 2; i++) {
        final db = openFluxLogDatabase(file);
        await db.customSelect('SELECT 1').get();
        final signatures = await _signatures(db, 'habit');
        expect(signatures, hasLength(21), reason: '第 ${i + 1} 次打开后列数漂移');
        expect(signatures.sublist(19), v8HabitColumnSignatures);
        await db.close();
      }
    });
  });
}

// -----------------------------------------------------------------------------
// 辅助
// -----------------------------------------------------------------------------

/// habit 表的快照（列签名 + 行 + user_version）。
class _HabitSnapshot {
  _HabitSnapshot(this.signatures, this.rows, this.userVersion);

  final List<String> signatures;
  final List<Map<String, Object?>> rows;
  final int userVersion;
}

/// 造一个**真正的 v7 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库；
///   2. 把 v8 的 2 列 DROP 掉（列不存在就跳过 ⇒ 反复跑也造得出来）；
///   3. `PRAGMA user_version = 7`；
///   4. 塞一行 v7 时代的老习惯。
Future<File> _buildV7Fixture() async {
  final dir = Directory.systemTemp.createTempSync('fluxlog_b41_v7');
  addTearDown(() => _deleteTempDir(dir));
  final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final raw = sqlite.sqlite3.open(file.path);
  final existing = raw
      .select('PRAGMA table_info(habit)')
      .map((r) => r['name']! as String)
      .toSet();
  for (final column in v8HabitColumnNames) {
    if (existing.contains(column)) {
      raw.execute('ALTER TABLE habit DROP COLUMN $column');
    }
  }
  raw.execute('PRAGMA user_version = 7');

  raw.execute(
    'INSERT INTO habit '
    '(id, name, description, type, target_count, target_unit, schedule_type, '
    'weekly_n, weekdays, checklist_json, domain, start_date, archived, '
    'paused_until, created_at, updated_at, deleted_at, origin_device_id, rev) '
    "VALUES ('$seedHabitId', '早起', 'v7 时代的老习惯', 'normal', NULL, '', "
    "'daily', NULL, '', '[]', 'health', '2026-01-01', 0, NULL, "
    "1700000000000, 1700000000000, NULL, 'dev-v7', 3)",
  );
  raw.close();
  return file;
}

/// 删临时目录（锁未释放时忽略）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}

/// 读盘上快照（列签名 + 全部行 + user_version）。
_HabitSnapshot _rawSnapshot(File file) {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    final signatures = raw
        .select('PRAGMA table_info(habit)')
        .map(
          (r) =>
              '${r['name']}|${r['type']}|notnull=${r['notnull']}'
              '|default=${r['dflt_value']}|pk=${r['pk']}',
        )
        .toList();
    final rows = raw
        .select('SELECT * FROM habit ORDER BY id')
        .map((r) => Map<String, Object?>.from(r))
        .toList();
    final version = raw.select('PRAGMA user_version').first['user_version'];
    return _HabitSnapshot(signatures, rows, version! as int);
  } finally {
    raw.close();
  }
}

/// 读一张表的建表 DDL。
String _rawTableSql(File file, String table) {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    final rows = raw.select(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
      <Object?>[table],
    );
    return rows.isEmpty ? '' : rows.first['sql']! as String;
  } finally {
    raw.close();
  }
}

/// 用**生产开库路径**打开一次并读快照（走迁移）。
Future<_HabitSnapshot> _openAndSnapshot(File file) async {
  final db = openFluxLogDatabase(file);
  try {
    await db.customSelect('SELECT 1').get();
  } finally {
    await db.close();
  }
  return _rawSnapshot(file);
}

/// drift 库里的列签名（名 | 类型 | 可空 | 默认值 | 主键）。
Future<List<String>> _signatures(FluxLogDatabase db, String table) async {
  final rows = await db.customSelect('PRAGMA table_info("$table")').get();
  return rows
      .map(
        (r) =>
            '${r.data['name']}|${r.data['type']}'
            '|notnull=${r.data['notnull']}'
            '|default=${r.data['dflt_value']}'
            '|pk=${r.data['pk']}',
      )
      .toList();
}
