// =============================================================================
// core_db · schema v8 → v9 迁移门禁（B44 · Worker A）
// =============================================================================
// 契约：docs/b44-plan.md 裁决 C1 —— v9 **只给 `plan_item` 加 1 列**
// （`origin_ref`，可空 TEXT），不加表（表数仍 23）、不改具名约束、
// 不重建表、不丢既有行。
//
// 判据：
//   红 = v8 夹具升级后 `PRAGMA table_info(plan_item)` 里查不到 `origin_ref`，
//        或 `PRAGMA user_version` 没落到 9；
//   绿 = 新列齐全（名 + 类型 + 可空 + 默认值 + 排在最后一列）
//        + 老行既有列逐字不变、新列为 NULL
//        + 重复打开结构与行数不变。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

const String _seedPlanItemId = 'pi-v8-legacy-1';

void main() {
  test('版本常量 = 14，v9 只登记 plan_item.origin_ref', () {
    expect(currentSchemaVersion, 14);
    expect(schemaV9ColumnNames, <String>{'origin_ref'});
  });

  test('空库：user_version = 14，plan_item 末列是 origin_ref（可空 TEXT）', () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();

    final List<Map<String, Object?>> info = await db
        .customSelect("PRAGMA table_info('plan_item')")
        .get()
        .then(
          (rows) => rows.map((r) => r.data).toList(growable: false),
        );
    expect(info.last['name'], 'origin_ref');
    expect(info.last['type'], 'TEXT');
    expect(info.last['notnull'], 0);
    expect(info.last['dflt_value'], isNull);

    final int version = (await db.customSelect('PRAGMA user_version').getSingle())
        .data['user_version']! as int;
    expect(version, 14);
  });

  test('v8 库升级到 v9：补齐 origin_ref，老行原样保留且新列为 NULL', () async {
    final File file = await _buildV8Fixture();

    final FluxLogDatabase upgraded = FluxLogDatabase(NativeDatabase(file));
    addTearDown(() async {
      await upgraded.close();
      _deleteTempDir(file.parent);
    });
    await upgraded.customSelect('SELECT 1').get();

    final int version =
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
                .data['user_version']!
            as int;
    expect(version, 14, reason: '升级后 user_version 必须落到 14');

    final List<Map<String, Object?>> info = await upgraded
        .customSelect("PRAGMA table_info('plan_item')")
        .get()
        .then((rows) => rows.map((r) => r.data).toList(growable: false));
    expect(
      info.map((c) => c['name']).toList(),
      contains('origin_ref'),
      reason: '升级路径必须补出 origin_ref',
    );
    expect(info.last['name'], 'origin_ref', reason: '新列必须追加在最后一列');
    expect(info.last['type'], 'TEXT');
    expect(info.last['notnull'], 0);

    final Map<String, Object?> row = (await upgraded
            .customSelect(
              'SELECT id, title, planned_start, planned_end, status, '
              'origin_ref, rev FROM plan_item WHERE id = ?',
              variables: <Variable<Object>>[
                const Variable<String>(_seedPlanItemId),
              ],
            )
            .getSingle())
        .data;
    expect(row['title'], 'v8 时代的排程');
    expect(row['planned_start'], 540);
    expect(row['planned_end'], 600);
    expect(row['status'], 'pending');
    expect(row['rev'], 3);
    expect(row['origin_ref'], isNull, reason: '存量行没有来源标注');

    // 幂等：再开一次连接，结构不变、不重复加列。
    final int columnsBefore = info.length;
    final FluxLogDatabase again = FluxLogDatabase(NativeDatabase(file));
    addTearDown(again.close);
    await again.customSelect('SELECT 1').get();
    final List<Map<String, Object?>> infoAgain = await again
        .customSelect("PRAGMA table_info('plan_item')")
        .get()
        .then((rows) => rows.map((r) => r.data).toList(growable: false));
    expect(infoAgain.length, columnsBefore);
    expect(
      (await again.customSelect('PRAGMA user_version').getSingle())
          .data['user_version'],
      14,
    );
  });
}

/// 造一个**真正的 v8 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库；
///   2. 把 v9 的 `origin_ref` DROP 掉（列不存在就跳过 ⇒ 反复跑也造得出来）；
///   3. `PRAGMA user_version = 8`；
///   4. 塞一行 v8 时代的排程。
Future<File> _buildV8Fixture() async {
  final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b44_v8');
  addTearDown(() => _deleteTempDir(dir));
  final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final FluxLogDatabase creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final sqlite.Database raw = sqlite.sqlite3.open(file.path);
  final Set<String> existing = raw
      .select('PRAGMA table_info(plan_item)')
      .map((r) => r['name']! as String)
      .toSet();
  for (final String column in schemaV9ColumnNames) {
    if (existing.contains(column)) {
      raw.execute('ALTER TABLE plan_item DROP COLUMN $column');
    }
  }
  raw.execute('PRAGMA user_version = 8');
  raw.execute(
    'INSERT INTO plan_item '
    '(id, date, title, detail, source_type, domain, planned_start, planned_end, '
    'status, result_note, is_habit_ref, created_at, updated_at, '
    'origin_device_id, rev) '
    "VALUES ('$_seedPlanItemId', '2026-11-09', 'v8 时代的排程', '', 'manual', '', "
    "540, 600, 'pending', '', 0, 1700000000000, 1700000000000, 'dev-v8', 3)",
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
