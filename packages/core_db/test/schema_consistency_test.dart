// =============================================================================
// core_db · schema 一致性门禁（G3 / G6 的基础）
// =============================================================================
// 做法：建**两个真实的库**，逐项比对结构。
//   · 库 A：由 core_db 的迁移建出（drift 把 tables.dart 的 TableDef 渲染成 DDL）。
//   · 库 B：直接把 docs/schema_v1.sql 原样执行建出。
// 比对项：表名、列（名/类型/默认值/主键/可空性）、具名约束、外键关系集合、
//         索引（名 + 列）。
//
// 已知的**表示差异**（不是结构差异），比对时显式归一化：
//   1. 主键列的 NOT NULL：drift 对所有非空列都加 NOT NULL，schema_v1.sql 写的是
//      `id TEXT PRIMARY KEY`（SQLite 历史行为：非 INTEGER 主键允许 NULL）。
//      比对时忽略「主键列的 notnull」。
//   2. 外键出现两次：drift 的 references() 生成列级 REFERENCES，具名约束又生成
//      表级 FOREIGN KEY —— 两者是同一条关系，比对时按关系集合去重。
//   3. v4 的增量列（project_milestone.start_date）不属于 v1，无法与
//      schema_v1.sql 逐字对上。它不是「表示差异」，所以**不放宽比较逻辑**，
//      而是登记在精确白名单里按清单放行（见 _schemaV4AllowedColumnAdditions）。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show DriftSqlType, Variable;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import 'support/schema_source.dart';

/// v4 / v8 / v9 相对 schema_v1.sql 的**精确增量清单**：表名 → 多出来的列名。
///
/// 白名单 ≠ 放宽比较：比对时先断言
/// `drift 实际列数 == v1 列数 + 清单长度`，再按名把清单里的列摘掉后逐项比对。
/// 因此任何**未登记**的多余列、缺失列、改类型都仍然报红。
/// `v4 增量列…` / `v8 增量列…` 用例会反向核对：清单里的列在 drift 表定义与真实
/// sqlite 表里都存在且可空，同时 schema_v1.sql（FROZEN）里确实没有。
const Map<String, List<String>> _schemaV4AllowedColumnAdditions =
    <String, List<String>>{
      'project_milestone': <String>['start_date'],
      // v8：habit 的频率两列（追加在 rev 之后）。
      'habit': <String>['frequency_unit', 'frequency_times'],
      // v9：plan_item 的来源引用列（追加在最后一列）。
      'plan_item': <String>['origin_ref'],
      // v11：reminder 的两通道开关列（追加在 rev 之后）。
      'reminder': <String>['notify_pc', 'notify_mobile'],
      // v12：sync_peer 的 WebDAV 4 列（追加在 rev 之后）。
      //
      // 惰性登记：本用例只遍历 schema_v1.sql 的 14 张表，而 sync_peer 是 v10
      // 新增表，故这一项**永不命中**；登记它只为把「v12 增量列」的意图留档。
      // sync_peer 的结构等价由 `b81_webdav_schema_test.dart` 直接断言。
      'sync_peer': <String>[
        'endpoint',
        'remote_user',
        'remote_secret',
        'remote_secret_salt',
      ],
    };

/// v11 相对 schema_v1.sql 多出来的**具名约束**：表名 → 约束名。
///
/// 与列白名单同款纪律：比对时先摘掉清单里的名字，且要求**清单全部命中**；
/// 未登记的额外约束、缺失约束仍然报红。
const Map<String, Set<String>> _schemaV11AllowedNamedConstraintAdditions =
    <String, Set<String>>{
      // SQLite 不能 ALTER 追加 CHECK，两条约束只存在于新建库路径。
      'reminder': <String>{
        'reminder_notify_pc_check',
        'reminder_notify_mobile_check',
      },
      // v12：sync_peer 的 UNIQUE 换新名（旧的 sync_peer_machine_code_unique
      // 在 v12 里已不存在）。
      //
      // 惰性登记，理由同列白名单：本用例只遍历 schema_v1.sql 的 14 张表，
      // sync_peer 不在其中，故这一项永不命中。
      'sync_peer': <String>{'sync_peer_machine_code_transport_unique'},
    };

void main() {
  group('drift 生成的 schema ↔ docs/schema_v1.sql', () {
    late FluxLogDatabase driftDb;
    late sqlite.Database referenceDb;

    setUpAll(() async {
      driftDb = openInMemoryFluxLogDatabase();
      // 触发打开与建库。
      await driftDb.customSelect('SELECT 1').get();

      referenceDb = sqlite.sqlite3.openInMemory();
      for (final statement in splitSqlStatements(readSchemaV1Sql())) {
        referenceDb.execute(statement);
      }
    });

    tearDownAll(() async {
      await driftDb.close();
      referenceDb.close();
    });

    test(
        '表集合完全一致'
        '（v1 的 14 张 + v2 新增 2 张 + v3 新增 2 张 + v5 新增 5 张 '
        '+ v10 新增 2 张 + v14 新增 2 张）',
        () async {
      final driftTables = await _userTables(driftDb);
      final referenceTables = await _userTables(referenceDb);

      // v1 的 14 张必须逐项对上（顺序即 sqlite_master 的名字序）。
      expect(referenceTables.length, 14);
      expect(
        driftTables.where(referenceTables.contains).toList(),
        referenceTables,
      );
      // 多出来的只允许是 v2 / v3 / v5 / v10 / v14 新增的表：`docs` 目前没有
      // schema_v2.sql / schema_v3.sql / schema_v5.sql / schema_v10.sql /
      // schema_v14.sql，所以这里用「白名单」而不是第二份 DDL 做对照。
      expect(
        driftTables.where((t) => !referenceTables.contains(t)).toList(),
        <String>[
          'contact_event',
          'festival_pref',
          'goal',
          'goal_link',
          'learning_category',
          'learning_material',
          'learning_plan',
          'learning_section',
          'learning_session',
          'recurring_occurrence',
          'recurring_task',
          'sync_conflict',
          'sync_peer',
        ],
        reason: 'v2 只允许新增循环任务的两张表，v3 只允许新增目标的两张表，'
            'v5 只允许新增学习五表，v10 只允许新增本机同步两表，'
            'v14 只允许新增节日开关与联系人纪念日两张表',
      );
      expect(driftTables.length, 27);
    });

    test('v2 新表的索引都已建出（迁移里手工建的那 4 个）', () async {
      expect((await _indexes(driftDb, 'recurring_task')).keys.toSet(), <String>{
        'idx_recurring_task_active',
        'idx_recurring_task_updated_at',
      });
      expect(
        (await _indexes(driftDb, 'recurring_occurrence')).keys.toSet(),
        <String>{
          'idx_recurring_occurrence_date',
          'idx_recurring_occurrence_updated_at',
        },
      );
    });

    test('v3 新表的索引都已建出（迁移里手工建的那 5 个偏索引）', () async {
      expect((await _indexes(driftDb, 'goal')).keys.toSet(), <String>{
        'idx_goal_kind_period',
        'idx_goal_parent',
        'idx_goal_domain',
      });
      expect((await _indexes(driftDb, 'goal_link')).keys.toSet(), <String>{
        'idx_goal_link_goal',
        'idx_goal_link_target',
      });
    });

    test('每张表的列完全一致（v4 增量列按白名单精确放行）', () async {
      for (final table in await _userTables(referenceDb)) {
        final additions =
            _schemaV4AllowedColumnAdditions[table] ?? const <String>[];
        final expected = await _columns(referenceDb, table);
        final actualAll = await _columns(driftDb, table);

        // 列数先对账：多一列、少一列都算漂移，别让「忽略多余列」混进来。
        expect(
          actualAll.length,
          expected.length + additions.length,
          reason:
              '表 $table 的列数与 schema_v1.sql 不一致'
              '（白名单增量 ${additions.length} 个）',
        );

        final actual = actualAll
            .where((c) => !additions.contains(c['name'] as String))
            .toList();

        expect(
          actual.map(_columnSignature).toList(),
          expected.map(_columnSignature).toList(),
          reason: '表 $table 的列与 schema_v1.sql 不一致',
        );
      }
    });

    test('v4 增量列：drift 表定义与真实库里都有，schema_v1.sql 里没有', () async {
      // 1) schema_v1.sql（FROZEN）里确实没有。
      final reference = await _columns(referenceDb, 'project_milestone');
      expect(
        reference.map((c) => c['name']),
        isNot(contains('start_date')),
        reason: 'schema_v1.sql 是冻结件，不应含 v4 增量列',
      );

      // 2) 真实 drift 建出来的表里有，且是可空 TEXT、排在最后一列
      //    （ALTER TABLE ADD COLUMN 只能追加，末列位置才能让新建库与升级库
      //    的物理列序逐字一致）。
      final actual = await _columns(driftDb, 'project_milestone');
      final startDates = actual
          .where((c) => c['name'] == 'start_date')
          .toList();
      expect(startDates, hasLength(1));
      expect(
        _columnSignature(startDates.single),
        'start_date | TEXT | default=null | pk=0 notnull=0',
      );
      expect(actual.last['name'], 'start_date');

      // 3) drift 的 Dart 表定义里也有（否则上面的 DDL 只可能是历史残留）。
      final fromTable = driftDb.projectMilestone.$columns
          .where((c) => c.$name == 'start_date')
          .toList();
      expect(
        fromTable,
        hasLength(1),
        reason: 'ProjectMilestone 应声明 startDate 列',
      );
      expect(fromTable.single.$nullable, isTrue);
      expect(fromTable.single.type, DriftSqlType.string);
    });

    test('v8 增量列：habit 频率两列在 drift 定义与真实库里都有，schema_v1.sql 里没有', () async {
      const added = <String>['frequency_unit', 'frequency_times'];

      // 1) schema_v1.sql（FROZEN）里确实没有。
      final reference = await _columns(referenceDb, 'habit');
      final referenceNames = reference.map((c) => c['name']).toList();
      for (final name in added) {
        expect(
          referenceNames,
          isNot(contains(name)),
          reason: 'schema_v1.sql 是冻结件，不应含 v8 增量列 $name',
        );
      }

      // 2) 真实 drift 建出来的表里有，且都可空、按声明顺序排在最后两列
      //    （ALTER TABLE ADD COLUMN 只能追加，末列位置才能让新建库与升级库
      //    的物理列序逐字一致）。
      final actual = await _columns(driftDb, 'habit');
      final additions = actual.where((c) => added.contains(c['name'])).toList();
      expect(additions.map((c) => c['name']).toList(), added);
      expect(
        _columnSignature(additions[0]),
        'frequency_unit | TEXT | default=null | pk=0 notnull=0',
      );
      expect(
        _columnSignature(additions[1]),
        'frequency_times | INTEGER | default=null | pk=0 notnull=0',
      );
      expect(
        actual.sublist(actual.length - 2).map((c) => c['name']).toList(),
        added,
        reason: '两个新列必须是 habit 的最后两列',
      );

      // 3) drift 的 Dart 表定义里也有（否则上面的 DDL 只可能是历史残留）。
      final fromTable = driftDb.habit.$columns
          .where((c) => added.contains(c.$name))
          .toList();
      expect(fromTable, hasLength(2), reason: 'Habit 应声明频率两列');
      expect(fromTable.every((c) => c.$nullable), isTrue);
      expect(fromTable[0].type, DriftSqlType.string);
      expect(fromTable[1].type, DriftSqlType.int);
    });

    test('v9 增量列：plan_item.origin_ref 在 drift 定义与真实库里都有，schema_v1.sql 里没有', () async {
      const String added = 'origin_ref';

      // 1) schema_v1.sql（FROZEN）里确实没有。
      final reference = await _columns(referenceDb, 'plan_item');
      expect(
        reference.map((c) => c['name']).toList(),
        isNot(contains(added)),
        reason: 'schema_v1.sql 是冻结件，不应含 v9 增量列 $added',
      );

      // 2) 真实 drift 建出来的表里有，可空，且是**最后一列**
      //    （升级路径 ALTER TABLE ADD COLUMN 只能追加，新建库必须同序）。
      final actual = await _columns(driftDb, 'plan_item');
      expect(actual.last['name'], added, reason: '新列必须是 plan_item 的最后一列');
      expect(
        _columnSignature(actual.last),
        'origin_ref | TEXT | default=null | pk=0 notnull=0',
      );

      // 3) drift 的 Dart 表定义里也有。
      final fromTable = driftDb.planItem.$columns
          .where((c) => c.$name == added)
          .toList();
      expect(fromTable, hasLength(1), reason: 'PlanItem 应声明 originRef');
      expect(fromTable.single.$nullable, isTrue);
      expect(fromTable.single.type, DriftSqlType.string);
      expect(schemaV9ColumnNames, <String>{added});
    });

    test('具名约束（CHECK / UNIQUE / FOREIGN KEY）完全一致', () async {
      var total = 0;
      for (final table in await _userTables(referenceDb)) {
        final expected = await _namedConstraints(referenceDb, table);
        final actual = await _namedConstraints(driftDb, table);

        // v11 增量约束按精确清单放行：先摘掉清单里的名字，再逐项比对。
        final allowed =
            _schemaV11AllowedNamedConstraintAdditions[table] ??
                const <String>{};
        final actualWithoutAdditions = Map<String, String>.of(actual)
          ..removeWhere((name, _) => allowed.contains(name));
        expect(
          actual.length - actualWithoutAdditions.length,
          allowed.length,
          reason: '表 $table 的 v11 增量约束白名单没有全部命中',
        );

        expect(
          actualWithoutAdditions,
          expected,
          reason: '表 $table 的具名约束与 schema_v1.sql 不一致',
        );
        total += expected.length;
      }
      expect(total, greaterThanOrEqualTo(40), reason: '具名约束总数不应这么少');
    });

    test('外键关系一致（列 → 目标表/列 → ON DELETE 动作）', () async {
      for (final table in await _userTables(referenceDb)) {
        final expected = await _foreignKeys(referenceDb, table);
        final actual = await _foreignKeys(driftDb, table);

        expect(actual, expected, reason: '表 $table 的外键关系不一致');
      }
    });

    test('索引（名称 + 列）完全一致', () async {
      final expectedNames = <String>{};
      final actualNames = <String>{};

      for (final table in await _userTables(referenceDb)) {
        final expected = await _indexes(referenceDb, table);
        final actual = await _indexes(driftDb, table);

        expect(actual, expected, reason: '表 $table 的索引不一致');
        expectedNames.addAll(expected.keys);
        actualNames.addAll(actual.keys);
      }

      expect(actualNames, expectedNames);
      expect(expectedNames.length, greaterThanOrEqualTo(25));
    });
  });
}

// -----------------------------------------------------------------------------
// 库访问抽象（drift 库与 sqlite3 库都要能查）
// -----------------------------------------------------------------------------

Future<List<Map<String, Object?>>> _query(
  Object db,
  String sql, [
  List<Object?> params = const <Object?>[],
]) async {
  if (db is FluxLogDatabase) {
    final rows = await db
        .customSelect(
          sql,
          variables: [for (final p in params) Variable<String>(p! as String)],
        )
        .get();
    return rows.map((r) => r.data).toList();
  }
  final raw = (db as sqlite.Database).select(sql, params);
  return raw.map((r) => Map<String, Object?>.from(r)).toList();
}

Future<List<String>> _userTables(Object db) async {
  final rows = await _query(
    db,
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return rows.map((r) => r['name']! as String).toList();
}

/// 列签名：名 / 类型 / 默认值 / 主键 / 可空性。
///
/// 主键列的 notnull 被忽略（见文件头说明 1）。
String _columnSignature(Map<String, Object?> column) {
  final name = column['name'];
  final type = column['type'];
  final dflt = column['dflt_value'];
  final pk = (column['pk'] as int?) ?? 0;
  final notNull = (column['notnull'] as int?) ?? 0;
  final notNullPart = pk == 1 ? '' : ' notnull=$notNull';
  return '$name | $type | default=$dflt | pk=$pk$notNullPart';
}

Future<List<Map<String, Object?>>> _columns(Object db, String table) async {
  final rows = await _query(db, 'PRAGMA table_info("$table")');
  return rows.toList()
    ..sort((a, b) => (a['cid']! as int).compareTo(b['cid']! as int));
}

/// 具名约束：名字 → 归一化后的约束体。
Future<Map<String, String>> _namedConstraints(Object db, String table) async {
  final rows = await _query(
    db,
    "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
    <Object?>[table],
  );
  if (rows.isEmpty) {
    return <String, String>{};
  }
  final sql = rows.first['sql'] as String? ?? '';
  return parseNamedConstraints(sql);
}

/// 外键关系集合：(来源列 → 目标表.列, on_delete, on_update)。
Future<Set<String>> _foreignKeys(Object db, String table) async {
  final rows = await _query(db, 'PRAGMA foreign_key_list("$table")');
  return rows
      .map(
        (r) =>
            '${r['from']} -> ${r['table']}.${r['to']} '
            'on_delete=${r['on_delete']} on_update=${r['on_update']}',
      )
      .toSet();
}

/// 索引：名字 → 列名列表（只取显式创建的索引，忽略 sqlite_autoindex_*）。
Future<Map<String, List<String>>> _indexes(Object db, String table) async {
  final list = await _query(db, 'PRAGMA index_list("$table")');
  final result = <String, List<String>>{};
  for (final row in list) {
    final name = row['name']! as String;
    if (name.startsWith('sqlite_autoindex')) {
      continue;
    }
    final info = await _query(db, 'PRAGMA index_info("$name")');
    final columns = info.map((r) => r['name']).whereType<String>().toList();
    result[name] = columns;
  }
  return result;
}
