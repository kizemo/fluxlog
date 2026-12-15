// ignore_for_file: public_member_api_docs
// =============================================================================
// B90-W1 · core_db schema v13：两张表纯加列（recurring_task +4 / learning_plan +3）
// =============================================================================
// v13 与 v12 的差别**只有加列**，所以判据全部围绕三件事：
//   1. 新列必须物理追加在表尾（C6：`ALTER TABLE ADD COLUMN` 只能追加，
//      否则新建库与升级库的物理列序会分叉）；
//   2. 新列**不带 CHECK**（D-3：避免「新建库有 CHECK、迁移库没有」的分歧）；
//   3. 迁移必须**幂等**：某列已存在就跳过，不报错、不重复加。
// 判据（红 = … / 绿 = …）：
//   1. currentSchemaVersion 不是 13                     ⇒ 红（版本号没抬）
//   2. 新建库两张表的列数不是 16 / 11                   ⇒ 红（列没加齐）
//   3. 新列插在中间                                     ⇒ 红（C6 越界）
//   4. 新列带了 CHECK                                    ⇒ 红（D-3 被破）
//   5. v12 库升级后老行丢了 / 新列没取默认值            ⇒ 红（迁移写坏数据）
//   6. 升级库与新建库的列签名不一致                     ⇒ 红（两条路径分叉）
//   7. 已存在某列时升级报错 / 列重复                    ⇒ 红（不幂等）
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

void main() {
  group('schema v13 常量', () {
    test('currentSchemaVersion = 14', () {
      expect(currentSchemaVersion, 14);
    });

    test('schemaV13ColumnNames 按表分组，且只有 v13 增量列', () {
      expect(schemaV13ColumnNames.keys.toSet(), <String>{
        'recurring_task',
        'learning_plan',
      });
      expect(schemaV13ColumnNames['recurring_task'], <String>{
        'start_date',
        'end_date',
        'notify_pc',
        'notify_mobile',
      });
      expect(schemaV13ColumnNames['learning_plan'], <String>{
        'notify_pc',
        'notify_mobile',
        'remind_minute',
      });
    });

    test('v11 / v12 的旧分组常量仍在（不许被覆盖掉）', () {
      expect(schemaV11ColumnNames, <String>{'notify_pc', 'notify_mobile'});
      expect(schemaV12ColumnNames, <String>{
        'endpoint',
        'remote_user',
        'remote_secret',
        'remote_secret_salt',
      });
    });
  });

  group('新建库（v13）的列定义', () {
    late FluxLogDatabase db;

    setUp(() async {
      db = FluxLogDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('recurring_task 16 列：老的 12 列不动，v13 的 4 列在表尾', () async {
      final info = await _tableInfo(db, 'recurring_task');
      expect(info, hasLength(16), reason: 'v12 的 12 列 + v13 的 4 列');
      expect(
        info.take(12).map((c) => c['name']).toList(),
        _v12RecurringTaskColumns,
        reason: '既有列的顺序不许变（C6）',
      );
      expect(
        info.skip(12).map(_signature).toList(),
        <String>[
          'start_date|TEXT|notnull=0|pk=0|default=null',
          'end_date|TEXT|notnull=0|pk=0|default=null',
          'notify_pc|INTEGER|notnull=1|pk=0|default=0',
          'notify_mobile|INTEGER|notnull=1|pk=0|default=0',
        ],
      );
    });

    test('learning_plan 11 列：老的 8 列不动，v13 的 3 列在表尾', () async {
      final info = await _tableInfo(db, 'learning_plan');
      expect(info, hasLength(11), reason: 'v12 的 8 列 + v13 的 3 列');
      expect(info.take(8).map((c) => c['name']).toList(), _v12LearningPlanColumns);
      expect(
        info.skip(8).map(_signature).toList(),
        <String>[
          'notify_pc|INTEGER|notnull=1|pk=0|default=0',
          'notify_mobile|INTEGER|notnull=1|pk=0|default=0',
          'remind_minute|INTEGER|notnull=0|pk=0|default=null',
        ],
      );
    });

    test('新列不带 CHECK（D-3）：两表的具名约束数仍是 4 / 2', () async {
      expect(
        _constraintCount(await _tableSql(db, 'recurring_task')),
        4,
        reason: 'weekday_mask / start_minute / duration / active 四条，且仅此四条',
      );
      expect(
        _constraintCount(await _tableSql(db, 'learning_plan')),
        2,
        reason: 'weekday_mask / status 两条，且仅此两条',
      );
      for (final String col in <String>[
        'start_date',
        'end_date',
        'remind_minute',
      ]) {
        expect(
          await _tableSql(
            db,
            col == 'remind_minute' ? 'learning_plan' : 'recurring_task',
          ),
          isNot(contains('${col}_check')),
          reason: 'v13 的新列不许加 CHECK（D-3）',
        );
      }
    });
  });

  group('v12 → v13 真实迁移（纯加列）', () {
    late File file;
    late FluxLogDatabase db;

    setUp(() async {
      file = await _buildV12Fixture();
      db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      // 第一条查询会触发 drift 的 open + onUpgrade。
      await db.customSelect('SELECT 1').get();
    });

    test('升级后 user_version = 14，两表列数 16 / 11 且新列在表尾', () async {
      expect(await _userVersion(db), 14);

      final recurring = await _tableInfo(db, 'recurring_task');
      expect(recurring, hasLength(16));
      expect(
        recurring.skip(12).map((c) => c['name']).toList(),
        <String>['start_date', 'end_date', 'notify_pc', 'notify_mobile'],
        reason: '4 个新列必须追加在表尾（与新建库列序一致）',
      );

      final learning = await _tableInfo(db, 'learning_plan');
      expect(learning, hasLength(11));
      expect(
        learning.skip(8).map((c) => c['name']).toList(),
        <String>['notify_pc', 'notify_mobile', 'remind_minute'],
        reason: '3 个新列必须追加在表尾（与新建库列序一致）',
      );
    });

    test('老行原样保留，新列取默认值（notify_* = 0、日期列 NULL）', () async {
      final task = await (db.select(db.recurringTask)
            ..where((t) => t.id.equals('rt-v12')))
          .getSingle();
      expect(task.title, '老循环');
      expect(task.startMinute, 540, reason: '既有列的数据不能丢');
      expect(task.weekdayMask, 127);
      expect(task.rev, 3, reason: 'rev 不能被迁移改掉（会触发假冲突）');
      expect(task.startDate, isNull, reason: '迁移不回填业务语义，只能留 NULL');
      expect(task.endDate, isNull);
      expect(task.notifyPc, 0);
      expect(task.notifyMobile, 0);

      final plan = await (db.select(db.learningPlan)
            ..where((t) => t.id.equals('lp-v12')))
          .getSingle();
      expect(plan.materialId, 'mat-v12');
      expect(plan.startDay, '2026-01-05');
      expect(plan.status, 'active');
      expect(plan.notifyPc, 0);
      expect(plan.notifyMobile, 0);
      expect(plan.remindMinute, isNull);
    });

    test('升级库与新建库的列签名逐条一致（契约 9）', () async {
      final fresh = FluxLogDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      await fresh.customSelect('SELECT 1').get();

      for (final String table in <String>['recurring_task', 'learning_plan']) {
        expect(
          (await _tableInfo(db, table)).map(_signature).toList(),
          (await _tableInfo(fresh, table)).map(_signature).toList(),
          reason: '$table 的升级路径与 tables.dart 渲染结果分叉了',
        );
      }
    });

    test('升级后既有索引仍在（ADD COLUMN 不重建表，索引不该丢）', () async {
      final recurring = await _indexColumns(db, 'recurring_task');
      expect(recurring['idx_recurring_task_active'], <String>['active']);
      expect(recurring.containsKey('idx_recurring_task_updated_at'), isTrue);

      final learning = await _indexColumns(db, 'learning_plan');
      expect(
        learning['idx_learning_plan_status'],
        <String>['status', 'material_id'],
      );
    });

    test('新增列可写可读（日期文本与提醒分钟往返）', () async {
      await (db.update(db.recurringTask)
            ..where((t) => t.id.equals('rt-v12')))
          .write(
        const RecurringTaskCompanion(
          startDate: Value('2026-03-01'),
          endDate: Value('2026-12-31'),
          notifyPc: Value(1),
          notifyMobile: Value(1),
        ),
      );
      final task = await (db.select(db.recurringTask)
            ..where((t) => t.id.equals('rt-v12')))
          .getSingle();
      expect(task.startDate, '2026-03-01');
      expect(task.endDate, '2026-12-31');
      expect(task.notifyPc, 1);
      expect(task.notifyMobile, 1);

      await (db.update(db.learningPlan)
            ..where((t) => t.id.equals('lp-v12')))
          .write(
        const LearningPlanCompanion(remindMinute: Value(1234)),
      );
      final plan = await (db.select(db.learningPlan)
            ..where((t) => t.id.equals('lp-v12')))
          .getSingle();
      expect(plan.remindMinute, 1234);
    });

    test('新列不受旧 CHECK 牵连：非法 notify 值与越界分钟都能写入', () async {
      // D-3 的可见后果：v13 故意不给新列加 CHECK，这里把这件事钉住，
      // 免得后续有人「顺手」加上却只加在 tables.dart 一侧。
      await (db.update(db.learningPlan)
            ..where((t) => t.id.equals('lp-v12')))
          .write(const LearningPlanCompanion(remindMinute: Value(2000)));
      final plan = await (db.select(db.learningPlan)
            ..where((t) => t.id.equals('lp-v12')))
          .getSingle();
      expect(plan.remindMinute, 2000, reason: 'v13 无 CHECK 是裁决 D-3 的结果');
    });
  });

  group('迁移幂等', () {
    test('某列已被加过（中断的升级）也能升完：不报错、不重复加', () async {
      final File file = await _buildV12Fixture(preAddNotifyPc: true);
      final FluxLogDatabase db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      expect(await _userVersion(db), 14);
      final info = await _tableInfo(db, 'recurring_task');
      expect(info, hasLength(16), reason: 'notify_pc 已存在时不能再加一列');
      expect(
        info.where((c) => c['name'] == 'notify_pc'),
        hasLength(1),
        reason: '同一列不许出现两次',
      );
      // 物理列序：v12 的 12 列 → 夹具先补的 notify_pc（第 13 列）→
      // 迁移追加的 start_date/end_date/notify_mobile。
      // 迁移只「跳过已存在的列」，既不改写也不移动它，所以已存在的 notify_pc
      // 留在原位，新增三列仍按 tables.dart 的声明序追加。
      expect(
        info.skip(12).map((c) => c['name']).toList(),
        <String>['notify_pc', 'start_date', 'end_date', 'notify_mobile'],
        reason: '已存在列留在原位；其余新列按声明序追加',
      );
    });

    test('已是 v13 的库连续打开两次：列数与内容不变', () async {
      final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b90_idem');
      addTearDown(() => _deleteTempDir(dir));
      final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      final FluxLogDatabase first = FluxLogDatabase(NativeDatabase(file));
      await first.customSelect('SELECT 1').get();
      await first.close();

      for (int i = 0; i < 2; i++) {
        final FluxLogDatabase again = FluxLogDatabase(NativeDatabase(file));
        await again.customSelect('SELECT 1').get();
        expect(await _userVersion(again), 14);
        expect(await _tableInfo(again, 'recurring_task'), hasLength(16));
        expect(await _tableInfo(again, 'learning_plan'), hasLength(11));
        await again.close();
      }
    });
  });
}

/// v12 的 `recurring_task` 列名（顺序即物理列序）。
const List<String> _v12RecurringTaskColumns = <String>[
  'id',
  'title',
  'note',
  'weekday_mask',
  'start_minute',
  'duration_minutes',
  'active',
  'created_at',
  'updated_at',
  'deleted_at',
  'origin_device_id',
  'rev',
];

/// v12 的 `learning_plan` 列名（顺序即物理列序）。
const List<String> _v12LearningPlanColumns = <String>[
  'id',
  'material_id',
  'weekday_mask',
  'daily_minutes',
  'start_day',
  'status',
  'created_at',
  'updated_at',
];

/// v12 的 `recurring_task` DDL（**冻结的旧形态**：12 列 + 4 条 CHECK）。
///
/// 逐字反映 v13 之前 `tables.dart` 渲染出的列集合与约束；夹具必须先造出这个
/// 真形态，`ALTER TABLE ADD COLUMN` 才有可被证伪的对象。
const String _v12RecurringTaskDdl = '''
CREATE TABLE IF NOT EXISTS "recurring_task" (
  "id" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "note" TEXT NOT NULL DEFAULT '',
  "weekday_mask" INTEGER NOT NULL,
  "start_minute" INTEGER NOT NULL,
  "duration_minutes" INTEGER NOT NULL DEFAULT 30,
  "active" INTEGER NOT NULL DEFAULT 1,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "deleted_at" INTEGER,
  "origin_device_id" TEXT NOT NULL,
  "rev" INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY ("id"),
  CONSTRAINT recurring_task_weekday_mask_check CHECK (weekday_mask BETWEEN 0 AND 127),
  CONSTRAINT recurring_task_start_minute_check CHECK (start_minute BETWEEN 0 AND 1439),
  CONSTRAINT recurring_task_duration_check CHECK (duration_minutes BETWEEN 0 AND 1440),
  CONSTRAINT recurring_task_active_check CHECK (active IN (0, 1))
)''';

/// v12 的 `learning_plan` DDL（**冻结的旧形态**：8 列 + 2 条 CHECK）。
const String _v12LearningPlanDdl = '''
CREATE TABLE IF NOT EXISTS "learning_plan" (
  "id" TEXT NOT NULL,
  "material_id" TEXT NOT NULL,
  "weekday_mask" INTEGER NOT NULL,
  "daily_minutes" INTEGER NOT NULL,
  "start_day" TEXT NOT NULL,
  "status" TEXT NOT NULL,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  PRIMARY KEY ("id"),
  CONSTRAINT learning_plan_weekday_mask_check CHECK (weekday_mask BETWEEN 1 AND 127),
  CONSTRAINT learning_plan_status_check CHECK (status IN ('active','paused','done','archived'))
)''';

/// 造一个**真正的 v12 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库（此时已是 v13 形态）；
///   2. 把 `recurring_task` / `learning_plan` DROP 掉，按 v12 DDL 重建（连带索引）；
///   3. 各塞一行**老数据**（带非默认值，用来验证迁移不写坏既有列）；
///   4. `PRAGMA user_version = 12`。
///
/// [preAddNotifyPc] 为 true 时先手工补一列 `notify_pc`，模拟「上次升级中途被打断」。
Future<File> _buildV12Fixture({bool preAddNotifyPc = false}) async {
  final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b90_v12');
  addTearDown(() => _deleteTempDir(dir));
  final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final FluxLogDatabase creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final sqlite.Database raw = sqlite.sqlite3.open(file.path);
  try {
    raw.execute('DROP TABLE IF EXISTS recurring_task');
    raw.execute(_v12RecurringTaskDdl);
    raw.execute(
      'CREATE INDEX IF NOT EXISTS idx_recurring_task_active '
      'ON recurring_task (active)',
    );
    raw.execute(
      'CREATE INDEX IF NOT EXISTS idx_recurring_task_updated_at '
      'ON recurring_task (updated_at)',
    );
    raw.execute('DROP TABLE IF EXISTS learning_plan');
    raw.execute(_v12LearningPlanDdl);
    raw.execute(
      'CREATE INDEX IF NOT EXISTS idx_learning_plan_status '
      'ON learning_plan (status, material_id)',
    );

    raw.execute('''
INSERT INTO recurring_task (id, title, note, weekday_mask, start_minute,
  duration_minutes, active, created_at, updated_at, deleted_at,
  origin_device_id, rev)
VALUES ('rt-v12', '老循环', '老备注', 127, 540, 30, 1, 1690000000000,
  1690000000000, NULL, 'dev-test', 3)
''');
    raw.execute('''
INSERT INTO learning_plan (id, material_id, weekday_mask, daily_minutes,
  start_day, status, created_at, updated_at)
VALUES ('lp-v12', 'mat-v12', 127, 45, '2026-01-05', 'active',
  1690000000000, 1690000000000)
''');

    if (preAddNotifyPc) {
      raw.execute(
        'ALTER TABLE recurring_task ADD COLUMN "notify_pc" INTEGER NOT NULL '
        'DEFAULT 0',
      );
    }

    // 夹具自检：确实是旧形态（否则「升级」这件事没有被真正触发）。
    final recurringCols = raw.select('PRAGMA table_info(recurring_task)');
    final learningCols = raw.select('PRAGMA table_info(learning_plan)');
    if (recurringCols.length != (preAddNotifyPc ? 13 : 12) ||
        learningCols.length != 8) {
      throw StateError(
        'v12 夹具列数不对：recurring_task=${recurringCols.length}'
        '（期望 ${preAddNotifyPc ? 13 : 12}）、'
        'learning_plan=${learningCols.length}（期望 8）',
      );
    }
    raw.execute('PRAGMA user_version = 12');
  } finally {
    raw.close();
  }
  return file;
}

/// 读 `PRAGMA user_version`。
Future<int> _userVersion(FluxLogDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version').getSingle();
  return row.data['user_version']! as int;
}

/// 读 `PRAGMA table_info(<table>)` 的原始行（保持物理列序）。
Future<List<Map<String, Object?>>> _tableInfo(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect("PRAGMA table_info('$table')").get();
  return rows.map((r) => r.data).toList(growable: false);
}

/// 读某张表的建表 SQL（`sqlite_master.sql`）。
Future<String> _tableSql(FluxLogDatabase db, String table) async {
  final rows = await db
      .customSelect(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable.withString(table)],
      )
      .get();
  return rows.single.data['sql']! as String;
}

/// 把 `table_info` 一行压成签名串（默认值脱引号，口径同 b69 / b81）。
String _signature(Map<String, Object?> row) {
  final Object? rawDefault = row['dflt_value'];
  final String normalized;
  if (rawDefault == null) {
    normalized = 'null';
  } else if (rawDefault is String &&
      rawDefault.length >= 2 &&
      rawDefault.startsWith("'") &&
      rawDefault.endsWith("'")) {
    normalized = rawDefault.substring(1, rawDefault.length - 1);
  } else {
    normalized = '$rawDefault';
  }
  return '${row['name']}|${row['type']}|notnull=${row['notnull']}'
      '|pk=${row['pk']}|default=$normalized';
}

/// 数 DDL 里出现了几条具名约束（用来证明 v13 没偷偷加 CHECK）。
int _constraintCount(String ddl) {
  return 'CONSTRAINT '.allMatches(ddl).length;
}

/// 取某张表的全部索引 → `索引名: [列名, ...]`（保持索引内的列序）。
Future<Map<String, List<String>>> _indexColumns(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect("PRAGMA index_list('$table')").get();
  final result = <String, List<String>>{};
  for (final row in rows) {
    final name = row.data['name']! as String;
    final info = await db.customSelect("PRAGMA index_info('$name')").get();
    result[name] = info
        .map((r) => (r.data['name'] ?? '') as String)
        .toList(growable: false);
  }
  return result;
}

/// 删临时目录（锁未释放时忽略）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}
