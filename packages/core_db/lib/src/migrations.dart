// =============================================================================
// core_db · 迁移框架
// =============================================================================
// 权威 DDL：docs/schema_v1.sql（FROZEN @ P0-D2）。
//
// onCreate 做什么：
//   drift 会把 lib/src/tables.dart 的 TableDef 渲染成 CREATE TABLE / CREATE INDEX
//   语句并执行。tables.dart 是 schema_v1.sql 的逐字段转写，所以 onCreate 产生的
//   库结构与 schema_v1.sql **等价**。这份等价性不是靠人眼保证，而是由
//   test/schema_consistency_test.dart 拿两个真实库逐项比对（表/列/约束/索引）。
//
// 回滚策略（SQLite 没有真正的 down migration）：
//   SQLite 不支持 DROP COLUMN / 改约束，drift 的 alterTable 走的是
//   「建临时表 → 拷数据 → 换名」，那是**升级**手段，不是回滚手段。
//   因此本项目**不做 down migration**，回滚策略是「恢复快照」：
//     1. core_backup 在每日/每周/手动时点生成快照（snapshot_meta 记录索引）；
//     2. 需要回滚时，用最新快照文件整库替换当前库文件；
//     3. 回滚后重跑 PRAGMA integrity_check，并把 sync_state.cursor 归零，
//        让同步从快照之后重新拉取。
//   若将来确实需要「迁移脚本」形式的回滚，位置约定在
//   [rollbackScriptPath]，当前为占位（P0 只有一个版本，无历史迁移可回滚）。
//
// 连接级 PRAGMA（foreign_keys 等）**不在** beforeOpen 里设：
//   SQLite 的 foreign_keys 是连接级开关，且在事务内设置无效；
//   真正的设置点在 connection.dart 的 setup 回调（连接建立时执行）。
// =============================================================================

import 'package:drift/drift.dart';

import 'learning_split.dart';

// 切分规则（v7 迁移与 onCreate 种子共用同一份）在此 re-export：
// 下游包（core_data / 桌面）从 `package:core_db/core_db.dart` 就能拿到
// 同一份分片口径，不必各自复刻一份。
export 'learning_split.dart';

/// 当前 schema 版本。
///
/// schema v1 = 14 张表（权威 DDL：docs/schema_v1.sql，已 FROZEN）。
/// schema v2 = v1 + 2 张循环任务表（recurring_task / recurring_occurrence）。
/// schema v3 = v2 + 2 张目标表（goal / goal_link）。
/// schema v4 = v3 + `project_milestone.start_date`（可空 TEXT，纯加列，不新增表）。
/// schema v5 = v4 + 5 张学习表（learning_category / learning_material /
///             learning_section / learning_plan / learning_session），纯新增表。
/// schema v6 = v5 + `learning_material` 的 4 列（favorite / source_url /
///             downloaded_path / downloaded_at），纯加列，**不加表**。
/// schema v7 = v6 + **分节按 15 分钟切成片**（只改行内容：**不加表、不加列**，
///             schema 实体集合与 v6 逐字相同；表数仍是 23）。
/// schema v8 = v7 + `habit` 的 2 列（frequency_unit / frequency_times，可空，
///             纯加列，**不加表、不改既有约束**）。
/// schema v9 = v8 + `plan_item.origin_ref`（可空 TEXT，纯加列，
///             **不加表、不改既有约束与枚举**）。
/// schema v10 = v9 + 2 张本机表（sync_peer / sync_conflict），纯新增表。
/// schema v11 = v10 + `reminder` 的 2 列（notify_pc / notify_mobile，
///             `INTEGER NOT NULL DEFAULT 0`，纯加列，追加在 `rev` 之后；
///             迁移路径**不加** CHECK —— SQLite 不能 ALTER 追加约束）。
/// schema v12 = v11 + **重建 `sync_peer`**：`transport` 的 CHECK 放宽为
///             ('lan','webdav')、UNIQUE 由 (machine_code) 改为
///             (machine_code, transport) 并**换约束名**为
///             sync_peer_machine_code_transport_unique；同时追加 4 列
///             （endpoint / remote_user 为 `TEXT NOT NULL DEFAULT ''`，
///             remote_secret / remote_secret_salt 为可空 BLOB）。
///             表级约束改不动 ⇒ 只能「建临时表 → 拷数据 → 换名」。
/// schema v13 = v12 + **纯加列**：`recurring_task` 追加 `start_date` /
///             `end_date`（可空 TEXT）与 `notify_pc` / `notify_mobile`
///             （`INTEGER NOT NULL DEFAULT 0`），`learning_plan` 追加
///             `notify_pc` / `notify_mobile`（同上）与 `remind_minute`
///             （可空 INTEGER）。**不加任何 CHECK**（新建库路径也不加，
///             免得升级库与新建库在约束上分歧）。
/// schema v14 = v13 + **纯新增表**：两张同步表（festival_pref 节日开关 /
///             contact_event 联系人纪念日）及各自的索引。既有 25 张表
///             一行不动、一列不动、一个约束不动。
/// 改动结构 = 版本号 +1 + 迁移分支，不允许原地改既有表的定义。
const int currentSchemaVersion = 14;

/// v14 新增的 schema 实体（两张表 + 三个索引）。
///
/// 与 v2 / v3 / v5 / v10 同款纪律：**索引名必须逐字**写在这里，
/// 否则升级后的库会缺索引（`Migrator.createTable` 不建索引，
/// 只有 `createAll` 才会遍历索引实体）。
const Set<String> schemaV14EntityNames = <String>{
  'festival_pref',
  'contact_event',
  'idx_festival_pref_updated_at',
  'idx_contact_event_updated_at',
  'idx_contact_event_month_day',
};

/// v2 新增的 schema 实体（两张表 + 各自的索引）。
///
/// 升级分支按名字**精确**挑出这些实体，其余 14 张表与 25 个索引一字不动。
/// 名字与 `tables.dart` 的 `@TableIndex` / `tableName` 逐字对应 ——
/// 改名会静默跳过建索引，因此 `test/migration_test.dart` 断言了 v1 → v2
/// 升级后这两张表的索引确实存在。
const Set<String> schemaV2EntityNames = <String>{
  'recurring_task',
  'recurring_occurrence',
  'idx_recurring_task_active',
  'idx_recurring_task_updated_at',
  'idx_recurring_occurrence_date',
  'idx_recurring_occurrence_updated_at',
};

/// v3 新增的 schema 实体（两张表 + 五个偏索引）。
///
/// 与 v2 同款纪律：**索引名必须逐字**写在这里，否则升级后的库会缺索引
/// （`Migrator.createTable` 不建索引，只有 `createAll` 才会遍历索引实体）。
///
/// 五个偏索引对应 `tables.dart` 里 `Goal` / `GoalLink` 上的 `@TableIndex.sql`：
///   · idx_goal_kind_period  ON goal (kind, period_start)
///   · idx_goal_parent        ON goal (parent_id)
///   · idx_goal_domain        ON goal (domain, kind)
///   · idx_goal_link_goal     ON goal_link (goal_id)
///   · idx_goal_link_target   ON goal_link (target_type, target_id)
/// 五者都带 `WHERE deleted_at IS NULL`（软删墓碑不进索引）。
const Set<String> schemaV3EntityNames = <String>{
  'goal',
  'goal_link',
  'idx_goal_kind_period',
  'idx_goal_parent',
  'idx_goal_domain',
  'idx_goal_link_goal',
  'idx_goal_link_target',
};

/// v5 新增的 schema 实体（五张学习表 + 六个索引）。
///
/// 与 v2 / v3 同款纪律：索引名必须**逐字**写在这里，否则升级后的库会缺索引
/// （`Migrator.createTable` 不建索引，只有 `createAll` 才会遍历索引实体）。
///
/// 六个索引对应 `tables.dart` 里学习五表的 `@TableIndex`：
///   · idx_learning_category_sort      ON learning_category (sort_order, name)
///   · idx_learning_material_category  ON learning_material (category_id, sort_order)
///   · idx_learning_section_material   ON learning_section (material_id, sort_order)
///   · idx_learning_plan_status        ON learning_plan (status, material_id)
///   · idx_learning_session_plan_day   ON learning_session (plan_id, day)
///   · idx_learning_session_day_status ON learning_session (day, status)
/// 学习表没有 `deleted_at`，因此这些索引**不带** WHERE 子句（与 v3 的偏索引不同）。
const Set<String> schemaV5EntityNames = <String>{
  'learning_category',
  'learning_material',
  'learning_section',
  'learning_plan',
  'learning_session',
  'idx_learning_category_sort',
  'idx_learning_material_category',
  'idx_learning_section_material',
  'idx_learning_plan_status',
  'idx_learning_session_plan_day',
  'idx_learning_session_day_status',
};

/// v6 新增的**列名**（`learning_material` 的 4 列）。
///
/// v6 **不新增任何 schema 实体**（表 / 索引都不加），所以没有
/// `schemaV6EntityNames` 可言 —— 实体集合与 v5 逐字相同。
/// 这里登记的是「v6 要给 `learning_material` 加哪几列」，迁移分支按名挑列，
/// 避免把「加列」误做成「重建表」。
const Set<String> schemaV6ColumnNames = <String>{
  'favorite',
  'source_url',
  'downloaded_path',
  'downloaded_at',
};

/// v8 新增的**列名**（`habit` 的 2 列）。
///
/// 与 v6 同款：v8 **不新增任何 schema 实体**（表 / 索引都不加），
/// 实体集合与 v7 逐字相同。这里登记「v8 要给 `habit` 加哪几列」，
/// 迁移分支按名挑列，避免把「加列」误做成「重建表」。
const Set<String> schemaV8ColumnNames = <String>{
  'frequency_unit',
  'frequency_times',
};

/// v9 新增的**列名**（`plan_item` 的 1 列）。
///
/// 与 v6 / v8 同款：v9 **不新增任何 schema 实体**（表 / 索引都不加），
/// 实体集合与 v8 逐字相同。这里登记「v9 要给 `plan_item` 加哪几列」，
/// 迁移分支按名挑列，避免把「加列」误做成「重建表」。
const Set<String> schemaV9ColumnNames = <String>{'origin_ref'};

/// v11 增量列：`reminder` 的两通道开关（**顺序即物理列序**，追加在 `rev` 之后）。
///
/// 升级路径只补列；两条 CHECK 只存在于新建库路径（见 `tables.dart` 的
/// `Reminder.customConstraints`）。
const Set<String> schemaV11ColumnNames = <String>{'notify_pc', 'notify_mobile'};

/// v12 增量列：`sync_peer` 的 WebDAV 通道三件套 + 密文盐（**顺序即物理列序**，
/// 追加在 `rev` 之后）。
///
/// 这 4 列与 v12 的 CHECK/UNIQUE 放宽一起落地，因此升级路径**必须重建表**
/// （表级约束 SQLite 改不动），见 `_rebuildSyncPeerForV12`。
const Set<String> schemaV12ColumnNames = <String>{
  'endpoint',
  'remote_user',
  'remote_secret',
  'remote_secret_salt',
};

/// v13 增量列：**按表分组**（每组内的顺序即物理列序，全部追加在该表末列之后）。
///
/// · `recurring_task`：起止日期 + 两通道开关，追加在 `rev` 之后；
/// · `learning_plan`：两通道开关 + 每日提醒时刻，追加在 `updated_at` 之后。
///
/// 纪律与 v11 的 `schemaV11ColumnNames` 同款：升级路径**只补列、不加 CHECK**
/// （SQLite 的 ADD COLUMN 不能追加约束），新建库路径这轮也没有为这几列加
/// CHECK，于是两条路径的列名、列序、约束三者完全一致。
const Map<String, Set<String>> schemaV13ColumnNames = <String, Set<String>>{
  'recurring_task': <String>{
    'start_date',
    'end_date',
    'notify_pc',
    'notify_mobile',
  },
  'learning_plan': <String>{'notify_pc', 'notify_mobile', 'remind_minute'},
};

/// v10 增量：新增 `sync_peer` / `sync_conflict` 两张本机表（纯新增表）。
///
/// 与 v2 / v3 / v5 同款纪律：**索引名必须逐字**列在这里，否则升级后的库会缺索引
/// （`Migrator.createTable` 不建索引，只有 `createAll` 才会遍历索引实体）。
///
/// 三个索引对应 `tables.dart` 里两张新表的 `@TableIndex`：
///   · idx_sync_peer_machine      ON sync_peer (machine_code)
///   · idx_sync_conflict_entity   ON sync_conflict (entity_table, entity_id)
///   · idx_sync_conflict_peer     ON sync_conflict (peer_id)
/// 两张表都没有 v1 那种「墓碑不进索引」的口径，因此**不带** WHERE 子句。
const Set<String> schemaV10EntityNames = <String>{
  'sync_peer',
  'sync_conflict',
  'idx_sync_peer_machine',
  'idx_sync_conflict_entity',
  'idx_sync_conflict_peer',
};

/// 权威 DDL 文件路径（仓库相对路径）。
const String schemaV1SqlPath = 'docs/schema_v1.sql';

/// 回滚脚本约定位置（占位，当前无历史迁移可回滚）。
const String rollbackScriptPath = 'docs/migrations/rollback_v1.sql';

/// 构造迁移策略。
///
/// [beforeOpenHook] 在库打开后、第一条业务查询前执行（可选，默认不做任何事）。
MigrationStrategy buildMigrationStrategy({
  Future<void> Function()? beforeOpenHook,
}) {
  return MigrationStrategy(
    // 空库 → v1：按 tables.dart 的 TableDef 建全部表与索引。
    onCreate: (Migrator m) async {
      await m.createAll();
    },

    // 老库 → 新版本。
    //
    // v0 = 尚无正式发布版本的历史空库（结构上等同于空库），因此 v0 → v2
    // 直接建全表即可，不需要搬数据。
    // v1 → v2 是**增量**迁移：只补两张循环任务表，既有 14 张表的数据一行不动。
    // v2 → v3 同理：只补两张目标表。
    // v3 → v4 只加 `project_milestone.start_date` 一列（`Migrator.addColumn`，
    // 即 `ALTER TABLE ... ADD COLUMN`），不重建表、既有行数据原样保留。
    // v4 → v5 只补五张学习表与它们的六个索引，既有 18 张表一行不动。
    // v5 → v6 只给 `learning_material` 加 4 列（同样走 `Migrator.addColumn`），
    // 不重建表、不加表、不动 v5 的 10 个既有列与既有行。
    // v6 → v7 只改**行内容**：把分节按 15 分钟切成片、把指向原分节的日程
    // 拆成 N 条；不加表、不加列、不重建表（见 `_splitLearningSections`）。
    //
    // 为什么不早退：早退会让「v1 → v3」这种跨版本的升级**跳过 v2 那一步**
    // （结果就是库里没有 recurring_task 表，却已经标成 v3）。所以这里改成
    // 「按版本逐段补」，每段都补齐后再往下走。
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 1 && to >= 1) {
        await m.createAll();
        return;
      }
      var upgraded = false;
      if (from < 2 && to >= 2) {
        // 注意：`Migrator.createTable` **不建索引** —— 只有 `createAll` 才会
        // 遍历 `Index` 实体。所以这里按 entityName 精确挑出 v2 实体（两张表 +
        // 四个索引）逐个 create()，否则升级后的库会缺索引。
        await _createEntities(m, schemaV2EntityNames);
        upgraded = true;
      }
      if (from < 3 && to >= 3) {
        await _createEntities(m, schemaV3EntityNames);
        upgraded = true;
      }
      if (from < 4 && to >= 4) {
        // 只加一列：`ALTER TABLE project_milestone ADD COLUMN start_date TEXT`。
        // 表与列都按名字从 schema 实体里取：`Migrator.database` 的静态类型是
        // `GeneratedDatabase`，拿不到 `projectMilestone` 这种具名 getter。
        final table = _schemaTable(m, 'project_milestone');
        await m.addColumn(
          table,
          table.$columns.firstWhere((c) => c.$name == 'start_date'),
        );
        upgraded = true;
      }
      if (from < 5 && to >= 5) {
        // 纯新增表：五张学习表 + 六个索引，逐个按名字建。
        await _createEntities(m, schemaV5EntityNames);
        upgraded = true;
      }
      if (from < 6 && to >= 6) {
        // 纯加列：给 `learning_material` 补 4 列（ALTER TABLE ADD COLUMN）。
        await _addLearningMaterialMetaColumns(m);
        upgraded = true;
      }
      if (from < 7 && to >= 7) {
        // 纯改行内容：分节按 15 分钟切成片（见 `_splitLearningSections`）。
        await _splitLearningSections(m);
        upgraded = true;
      }
      if (from < 8 && to >= 8) {
        // 纯加列：给 `habit` 补 2 列（ALTER TABLE ADD COLUMN）。
        await _addHabitFrequencyColumns(m);
        upgraded = true;
      }
      if (from < 9 && to >= 9) {
        // 纯加列：给 `plan_item` 补 1 列（ALTER TABLE ADD COLUMN）。
        await _addPlanItemOriginRefColumn(m);
        upgraded = true;
      }
      if (from < 10 && to >= 10) {
        // 纯新增表：两张本机同步表 + 三个索引，逐个按名字建。
        await _createEntities(m, schemaV10EntityNames);
        upgraded = true;
      }
      if (from < 11 && to >= 11) {
        // 纯加列：给 `reminder` 补 2 列（ALTER TABLE ADD COLUMN，不加 CHECK）。
        await _addReminderNotifyColumns(m);
        upgraded = true;
      }
      if (from < 12 && to >= 12) {
        // **重建表**：`sync_peer` 的 CHECK/UNIQUE 放宽 + 补 4 列。
        await _rebuildSyncPeerForV12(m);
        upgraded = true;
      }
      if (from < 13 && to >= 13) {
        // 纯加列：`recurring_task` 补 4 列、`learning_plan` 补 3 列
        // （ALTER TABLE ADD COLUMN，不加 CHECK）。
        await _addV13Columns(m);
        upgraded = true;
      }
      if (from < 14 && to >= 14) {
        // 纯新增表：两张同步表 + 三个索引，逐个按名字建。
        await _addV14Tables(m);
        upgraded = true;
      }
      if (!upgraded) {
        throw StateError('未实现的迁移路径：v$from → v$to');
      }
    },

    // 打开后、第一条业务查询前的钩子。
    beforeOpen: (OpeningDetails details) async {
      await beforeOpenHook?.call();
    },
  );
}

/// v14 迁移：建出节日开关与联系人纪念日两张同步表（含索引）。
///
/// 纯新增表，既有表一行不动；委托给 [_createEntities] 复用其幂等语义。
Future<void> _addV14Tables(Migrator m) async {
  await _createEntities(m, schemaV14EntityNames);
}

/// 按实体名精确建出若干 schema 实体（表 + 索引）。
///
/// 为什么不能直接用 `m.createAll()`：那会把**所有**表重建一遍，
/// 而升级路径只允许新增实体、既有表一行不动。
///
/// 为什么必须显式列出索引：`Migrator.createTable` 只建表，
/// 索引是独立的 schema 实体，漏掉就静默无索引（计划 §14 风险 R-A）。
///
/// 为什么先探一次 `sqlite_master`：`Migrator.createTable` 发出的是
/// `CREATE TABLE IF NOT EXISTS`（天然幂等），但 `Migrator.createIndex`
/// 发出的是**裸** `CREATE INDEX` —— 实体已存在时直接抛
/// `index ... already exists`（SQLite 逻辑错误 code 1）。测试夹具常按
/// 「当前 schema 建库 → 再把 `PRAGMA user_version` 改小」造旧库，
/// 那条路径上实体已经在了，于是必须先判存在。统一改成「已存在就跳过」
/// 后整条升级链（v2/v3/v5/v10）都幂等，重跑也不炸。
Future<void> _createEntities(Migrator m, Set<String> entityNames) async {
  final existing = await _existingEntityNames(m);
  for (final entity in m.database.allSchemaEntities) {
    if (!entityNames.contains(entity.entityName)) {
      continue;
    }
    if (existing.contains(entity.entityName)) {
      continue;
    }
    await m.create(entity);
  }
}

/// 读当前库里已有的 schema 实体名（表 / 索引 / 触发器 / 视图）。
Future<Set<String>> _existingEntityNames(Migrator m) async {
  final rows = await m.database
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type IN "
        "('table', 'index', 'trigger', 'view')",
      )
      .get();
  return rows.map((r) => r.data['name']! as String).toSet();
}

/// 按表名从已注册的 schema 实体里取出表定义（供 `Migrator` 的列级操作使用）。
TableInfo _schemaTable(Migrator m, String name) {
  for (final entity in m.database.allSchemaEntities) {
    if (entity is TableInfo && entity.entityName == name) {
      return entity;
    }
  }
  throw StateError('schema 里没有表 $name');
}

/// v6 增量：给 `learning_material` 加 4 列（纯 `ALTER TABLE ... ADD COLUMN`）。
///
/// 纪律：
///   · **不重建表** —— drift 的 `alterTable` 走「建临时表 → 拷数据 → 换名」，
///     那是重手段；这里用 `Migrator.addColumn`（= `ALTER TABLE ... ADD COLUMN`），
///     与 v4 的 `project_milestone.start_date` 同款。
///   · **不动 v5 的 10 个既有列，也不删既有行** —— ADD COLUMN 只追加。
///   · **幂等** —— 已存在的列直接跳过，于是「加了一半」的库（列加了但
///     `user_version` 还没落 6）再开一次也不会炸在 "duplicate column name"。
Future<void> _addLearningMaterialMetaColumns(Migrator m) async {
  final table = _schemaTable(m, 'learning_material');
  final existing = await _existingColumnNames(m, 'learning_material');
  for (final column in table.$columns) {
    if (!schemaV6ColumnNames.contains(column.$name)) {
      continue;
    }
    if (existing.contains(column.$name)) {
      continue;
    }
    await m.addColumn(table, column);
  }
}

/// v8 增量：给 `habit` 加 2 列（纯 `ALTER TABLE ... ADD COLUMN`）。
///
/// 纪律：
///   · **不重建表** —— 与 v4 / v6 同款，只走 `Migrator.addColumn`。
///   · **不加约束、不改既有列** —— 两个新列都可空，既有行的新列为 NULL。
///   · **幂等** —— 已存在的列跳过，于是「列加了但 `user_version` 还没落 8」的库
///     再开一次不会炸在 "duplicate column name"。
///   · **只追加** —— ADD COLUMN 落在表尾，与新建库的物理列序一致。
Future<void> _addHabitFrequencyColumns(Migrator m) async {
  final table = _schemaTable(m, 'habit');
  final existing = await _existingColumnNames(m, 'habit');
  for (final column in table.$columns) {
    if (!schemaV8ColumnNames.contains(column.$name)) {
      continue;
    }
    if (existing.contains(column.$name)) {
      continue;
    }
    await m.addColumn(table, column);
  }
}

/// v9 增量：给 `plan_item` 加 1 列 `origin_ref`（纯 `ALTER TABLE ... ADD COLUMN`）。
///
/// 纪律：
///   · **不重建表** —— 与 v4 / v6 / v8 同款，只走 `Migrator.addColumn`。
///   · **不加约束、不改既有列** —— 新列可空，既有行的新列为 NULL
///     （存量循环/学习行因此没有来源标注，见计划 §9 易碎点）。
///   · **幂等** —— 已存在的列跳过，于是「列加了但 `user_version` 还没落 9」的库
///     再开一次不会炸在 "duplicate column name"。
///   · **只追加** —— ADD COLUMN 落在表尾，与新建库的物理列序一致。
Future<void> _addPlanItemOriginRefColumn(Migrator m) async {
  final table = _schemaTable(m, 'plan_item');
  final existing = await _existingColumnNames(m, 'plan_item');
  for (final column in table.$columns) {
    if (!schemaV9ColumnNames.contains(column.$name)) {
      continue;
    }
    if (existing.contains(column.$name)) {
      continue;
    }
    await m.addColumn(table, column);
  }
}

/// v11 增量：给 `reminder` 加 2 列 `notify_pc` / `notify_mobile`
/// （纯 `ALTER TABLE ... ADD COLUMN`，`INTEGER NOT NULL DEFAULT 0`）。
///
/// 纪律：
///   · **不重建表** —— 与 v4 / v6 / v8 / v9 同款，只走 `Migrator.addColumn`。
///   · **不加约束** —— SQLite 的 ADD COLUMN 不能追加 CHECK，因此
///     `reminder_notify_pc_check` / `reminder_notify_mobile_check` 只出现在
///     新建库路径；升级库的两列取值由应用层保证（与 `plan_item.origin_ref`
///     的「列优先、约束后置」先例一致）。
///   · **幂等** —— 已存在的列跳过，于是「列加了但 `user_version` 还没落 11」的
///     库再开一次不会炸在 "duplicate column name"。
///   · **顺序固定** —— 物理列序取 `Reminder` 的声明顺序（`notifyPc` →
///     `notifyMobile`），与新建库一致，满足末两列断言。
Future<void> _addReminderNotifyColumns(Migrator m) async {
  final table = _schemaTable(m, 'reminder');
  final existing = await _existingColumnNames(m, 'reminder');
  for (final column in table.$columns) {
    if (!schemaV11ColumnNames.contains(column.$name)) {
      continue;
    }
    if (existing.contains(column.$name)) {
      continue;
    }
    await m.addColumn(table, column);
  }
}

/// 读一张表**当前**库里已有的列名（`PRAGMA table_info`）。
Future<Set<String>> _existingColumnNames(Migrator m, String table) async {
  final rows = await m.database.customSelect('PRAGMA table_info("$table")').get();
  return rows.map((r) => r.data['name']! as String).toSet();
}

// -----------------------------------------------------------------------------
// v13 · 纯加列（recurring_task 起止日期 + 两表提醒开关 / 学习提醒时刻）
// -----------------------------------------------------------------------------

/// v13 增量：给 `schemaV13ColumnNames` 登记的每张表补列。
///
/// 纪律与 v11 的 `_addReminderNotifyColumns` 逐条相同：
///   · **不重建表** —— 只走 `Migrator.addColumn`；
///   · **不加约束** —— SQLite 的 ADD COLUMN 不能追加 CHECK（本轮新建库
///     路径也没给这些列加 CHECK，两条路径因此无分歧）；
///   · **幂等** —— 已存在的列跳过，于是「列加了但 `user_version` 还没落 13」
///     的库再开一次不会炸在 "duplicate column name"；
///   · **顺序固定** —— 物理列序取 `tables.dart` 的声明顺序，与新建库一致。
Future<void> _addV13Columns(Migrator m) async {
  for (final MapEntry<String, Set<String>> entry
      in schemaV13ColumnNames.entries) {
    final table = _schemaTable(m, entry.key);
    final existing = await _existingColumnNames(m, entry.key);
    for (final column in table.$columns) {
      if (!entry.value.contains(column.$name)) {
        continue;
      }
      if (existing.contains(column.$name)) {
        continue;
      }
      await m.addColumn(table, column);
    }
  }
}

// -----------------------------------------------------------------------------
// v12 · 重建 sync_peer（CHECK/UNIQUE 放宽 + WebDAV 4 列）
// -----------------------------------------------------------------------------

/// v12 增量：**重建** `sync_peer`。
///
/// 为什么必须重建：`transport` 的 CHECK 与 `(machine_code, transport)` 的
/// UNIQUE 都是**表级约束**，SQLite 不支持 ALTER 追加/修改（见文件头），
/// 唯一通路是「建临时表 → 拷数据 → 换名」。
///
/// 为什么只传 `newColumns`：本仓 drift（2.35）的 `TableMigration` 没有
/// `newConstraints` 参数 —— 但临时表的 DDL 由 `SyncPeer` 的定义**完整渲染**
/// （`alterTable` 内部 `createTable(table.createAlias(...))`），放宽后的
/// CHECK 取值集合与新约束名 `sync_peer_machine_code_transport_unique`
/// 天然生效，无需也不可另外声明。
///
/// 纪律：
///   · **老行原样保留** —— 4 个新列不参与 `INSERT ... SELECT`，由 DDL 默认值
///     填充（endpoint / remote_user = ''，两个 BLOB = NULL）；老行的
///     transport 拷过来仍是 'lan'。
///   · **索引不丢** —— `alterTable` 从 `sqlite_master` 抓取
///     `idx_sync_peer_machine` 的建索引 SQL，换名后原样重建。
///   · **幂等** —— 4 列已存在（夹具按当前 schema 建库再把 user_version 改小）
///     ⇒ 直接返回，不重复重建。
Future<void> _rebuildSyncPeerForV12(Migrator m) async {
  final table = _schemaTable(m, 'sync_peer');
  final existing = await _existingColumnNames(m, 'sync_peer');
  final List<GeneratedColumn> newColumns = [
    for (final column in table.$columns)
      if (schemaV12ColumnNames.contains(column.$name) &&
          !existing.contains(column.$name))
        column,
  ];
  if (newColumns.isEmpty) {
    return;
  }
  await m.alterTable(TableMigration(table, newColumns: newColumns));
}

// -----------------------------------------------------------------------------
// v7 · 分节按 15 分钟分片（只改行内容，不动 schema 实体）
// -----------------------------------------------------------------------------

/// v7 增量：把存量分节按 15 分钟切成片，并把指向原分节的日程拆成 N 条。
///
/// 纪律：
///   · **一个事务** —— drift 的 `onUpgrade` 本身**不**包事务（drift 文档的
///     `MigrationStrategy.onUpgrade` 示例要调用方自己 `transaction(() => ...)`），
///     这里显式包一层：中途抛错 ⇒ 整批回滚，不留半套片。
///   · **不重建表、不加表、不加列** —— v7 的 schema 实体集合与 v6 逐字相同
///     （表数仍 23），只改行内容。
///   · **幂等** —— 分节 id 含 `#` ⇒ 视为已切过，跳过（重跑不拆两次）。
///   · **历史日程不丢** —— 指向原分节的日程拆成 N 条同日同计划的日程，
///     `status` / `completed_at` / `created_at` / `updated_at` 原样继承。
///   · **`learning_material.total_minutes` 不变** —— 片分钟之和 = 原分钟。
Future<void> _splitLearningSections(Migrator m) async {
  final GeneratedDatabase db = m.database;
  await db.transaction(() async {
    // 1. 读全表：分节按 (资料, 顺序, id) 排，日程按 (计划, 日, 顺序, id) 排。
    final sectionRows = await db
        .customSelect(
          'SELECT id, material_id, title, minutes, sort_order, created_at, '
          'updated_at FROM learning_section '
          'ORDER BY material_id, sort_order, id',
        )
        .get();
    final sessionRows = await db
        .customSelect(
          'SELECT id, plan_id, day, section_id, minutes, sort_order, status, '
          'completed_at, created_at, updated_at FROM learning_session '
          'ORDER BY plan_id, day, sort_order, id',
        )
        .get();

    final Map<String, List<_SessionRow>> sessionsBySection =
        <String, List<_SessionRow>>{};
    for (final row in sessionRows) {
      final _SessionRow session = _SessionRow.fromData(row.data);
      sessionsBySection
          .putIfAbsent(session.sectionId, () => <_SessionRow>[])
          .add(session);
    }

    final List<_SessionRow> newSessions = <_SessionRow>[];
    final Map<String, int> pieceIndexes = <String, int>{};
    final Set<String> replacedSessionIds = <String>{};
    final Set<String> affectedSlots = <String>{};

    // 2. 逐资料把分节切成片：片在资料内按 sort_order 连续编号（1..N），
    //    原相对顺序不变。
    var sortOrder = 1;
    String? materialId;
    for (final row in sectionRows) {
      final Map<String, Object?> data = row.data;
      final String id = data['id']! as String;
      final String rowMaterialId = data['material_id']! as String;
      if (rowMaterialId != materialId) {
        materialId = rowMaterialId;
        sortOrder = 1;
      }

      if (id.contains(learningSplitIdSeparator)) {
        // 已切过：行留着（不重复拆），只把资料内顺序归位。
        await _setSectionSortOrder(db, id, sortOrder);
        sortOrder++;
        continue;
      }

      final String title = data['title']! as String;
      final int minutes = data['minutes']! as int;
      final int createdAt = data['created_at']! as int;
      final int updatedAt = data['updated_at']! as int;
      final List<LearningSectionPiece> pieces =
          splitLearningSection(id, title, minutes);
      for (final piece in pieces) {
        await db.customStatement(
          'INSERT INTO learning_section (id, material_id, title, minutes, '
          'sort_order, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
          <Object?>[
            piece.id,
            rowMaterialId,
            piece.title,
            piece.minutes,
            sortOrder,
            createdAt,
            updatedAt,
          ],
        );
        sortOrder++;
      }

      // 指向原分节的日程：拆成 N 条（状态与时刻原样继承）。
      final List<_SessionRow>? attached = sessionsBySection[id];
      if (attached != null) {
        for (final _SessionRow session in attached) {
          for (var index = 0; index < pieces.length; index++) {
            final _SessionRow piece = session.asPiece(pieces[index], index + 1);
            newSessions.add(piece);
            pieceIndexes[piece.id] = index + 1;
          }
          replacedSessionIds.add(session.id);
          affectedSlots.add(_slotKey(session.planId, session.day));
        }
      }

      await db.customStatement(
        'DELETE FROM learning_section WHERE id = ?',
        <Object?>[id],
      );
    }

    // 3. 写入拆出来的日程，再删掉被拆开的原日程。
    //    （片 id 与原 section_id 不同 ⇒ 不撞 `learning_session_slot_unique`。）
    for (final _SessionRow session in newSessions) {
      await db.customStatement(
        'INSERT INTO learning_session (id, plan_id, day, section_id, minutes, '
        'sort_order, status, completed_at, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        <Object?>[
          session.id,
          session.planId,
          session.day,
          session.sectionId,
          session.minutes,
          session.sortOrder,
          session.status,
          session.completedAt,
          session.createdAt,
          session.updatedAt,
        ],
      );
    }
    for (final String id in replacedSessionIds) {
      await db.customStatement(
        'DELETE FROM learning_session WHERE id = ?',
        <Object?>[id],
      );
    }

    // 4. 拆分会撞序号 ⇒ **受影响**的 (plan_id, day) 组重排 sort_order 为
    //    0,1,2…（保留原相对顺序：先按原 sort_order，再按片序号）。
    //    未受影响的组一行不动。
    if (affectedSlots.isNotEmpty) {
      final rows = await db
          .customSelect(
            'SELECT id, plan_id, day, section_id, minutes, sort_order, status, '
            'completed_at, created_at, updated_at FROM learning_session '
            'ORDER BY plan_id, day, sort_order, id',
          )
          .get();
      final Map<String, List<_SessionRow>> slots = <String, List<_SessionRow>>{};
      for (final row in rows) {
        final _SessionRow session = _SessionRow.fromData(row.data);
        slots
            .putIfAbsent(_slotKey(session.planId, session.day), () => <_SessionRow>[])
            .add(session);
      }
      for (final String slot in affectedSlots) {
        final List<_SessionRow> slotRows = slots[slot] ?? <_SessionRow>[];
        slotRows.sort(
          (a, b) => _compareSessionOrder(a, b, pieceIndexes),
        );
        for (var index = 0; index < slotRows.length; index++) {
          if (slotRows[index].sortOrder == index) {
            continue;
          }
          await db.customStatement(
            'UPDATE learning_session SET sort_order = ? WHERE id = ?',
            <Object?>[index, slotRows[index].id],
          );
        }
      }
    }
  });
}

/// 把一张分节的 `sort_order` 改成给定值。
Future<void> _setSectionSortOrder(
  GeneratedDatabase db,
  String id,
  int sortOrder,
) async {
  await db.customStatement(
    'UPDATE learning_section SET sort_order = ? WHERE id = ?',
    <Object?>[sortOrder, id],
  );
}

/// (计划, 日) 的分组键（内部用；` ` 不会出现在 id 里）。
String _slotKey(String planId, String day) => '$planId $day';

/// 日程在同一天内的先后顺序：先按原 `sort_order`，再按片序号，最后按 id 兜底。
int _compareSessionOrder(
  _SessionRow a,
  _SessionRow b,
  Map<String, int> pieceIndexes,
) {
  final int byOrder = a.sortOrder.compareTo(b.sortOrder);
  if (byOrder != 0) {
    return byOrder;
  }
  final int byPiece =
      (pieceIndexes[a.id] ?? 0).compareTo(pieceIndexes[b.id] ?? 0);
  if (byPiece != 0) {
    return byPiece;
  }
  return a.id.compareTo(b.id);
}

/// v7 迁移内部用的一条 `learning_session` 行（值对象）。
class _SessionRow {
  _SessionRow({
    required this.id,
    required this.planId,
    required this.day,
    required this.sectionId,
    required this.minutes,
    required this.sortOrder,
    required this.status,
    required this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.pieceIndex = 0,
  });

  /// 从一行查询结果还原（`row.data`）。
  factory _SessionRow.fromData(Map<String, Object?> data) => _SessionRow(
        id: data['id']! as String,
        planId: data['plan_id']! as String,
        day: data['day']! as String,
        sectionId: data['section_id']! as String,
        minutes: data['minutes']! as int,
        sortOrder: data['sort_order']! as int,
        status: data['status']! as String,
        completedAt: data['completed_at'] as int?,
        createdAt: data['created_at']! as int,
        updatedAt: data['updated_at']! as int,
      );

  /// 日程 id。
  final String id;

  /// 所属计划 id。
  final String planId;

  /// 排到哪一天。
  final String day;

  /// 分节 id（拆开后指向某一片）。
  final String sectionId;

  /// 时长快照（分钟）。
  final int minutes;

  /// 当日内排序。
  final int sortOrder;

  /// 状态：planned / done / skipped。
  final String status;

  /// 完成时刻（可空）。
  final int? completedAt;

  /// 创建时刻。
  final int createdAt;

  /// 最后更新时刻。
  final int updatedAt;

  /// 拆出来的第几片（1 起；未拆的行是 0）。
  final int pieceIndex;

  /// 拆成 [piece]（第 [index] 片，1 起）后的新行：状态与时刻**原样继承**。
  _SessionRow asPiece(LearningSectionPiece piece, int index) => _SessionRow(
        id: '$id$learningSplitIdSeparator$index',
        planId: planId,
        day: day,
        sectionId: piece.id,
        minutes: piece.minutes,
        sortOrder: sortOrder,
        status: status,
        completedAt: completedAt,
        createdAt: createdAt,
        updatedAt: updatedAt,
        pieceIndex: index,
      );
}
