// =============================================================================
// core_db · drift 表定义（schema v1）
// =============================================================================
// 纪律：
//   1. 本文件必须与 docs/schema_v1.sql **逐字段**一致 —— 列名、顺序、类型、
//      可空性、默认值、CHECK / UNIQUE / FOREIGN KEY 约束名、索引名。
//      改这里 = 改 schema = 必须走 schema v2 迁移，不得原地改。
//   2. 枚举取值必须与 packages/core_domain 的枚举 code 一致
//      （测试 test/enum_constraint_parity_test.dart 会交叉校验）。
//   3. 布尔语义列一律用 integer()，**不要用 boolean()** ——
//      drift 的 boolean() 生成 "BOOLEAN" 类型，而 schema_v1.sql 用的是 INTEGER。
//   4. 列名由 getter 名按 snake_case 推导；少数与推导结果不同的列
//      （mood_1..mood_8）用 .named(...) 显式指定。
//
// 关于外键的两处写法（重要，不要"简化"）：
//   · references(...)  —— drift DSL 的类型安全外键声明，生成列级
//     REFERENCES "todo" ("id") ON DELETE SET NULL。
//   · customConstraints 里的 CONSTRAINT xxx_fk FOREIGN KEY (...) —— 与
//     schema_v1.sql **同名同体**的具名外键约束。
//   drift 的 DSL 无法给外键约束命名，要同时满足「用 references()」与
//   「外键约束显式命名」，只能两者都写。两处描述的是同一条外键关系
//   （同一列 → 同一目标表/列 → 同一 ON DELETE 动作），SQLite 会按同一条
//   规则强制执行，语义完全一致。schema 一致性测试按「去重后的外键关系集合」
//   比对，见 test/schema_consistency_test.dart。
// =============================================================================

import 'package:drift/drift.dart';

/// 全库表名常量（与 schema_v1.sql 中的表名逐字一致）。
abstract final class TableNames {
  /// 用户配置。
  static const String settings = 'settings';

  /// 每日日志。
  static const String dayLog = 'day_log';

  /// 当日计划条目。
  static const String planItem = 'plan_item';

  /// 待办池。
  static const String todo = 'todo';

  /// 习惯定义。
  static const String habit = 'habit';

  /// 习惯打卡记录。
  static const String habitCheckin = 'habit_checkin';

  /// 习惯强度评分（派生，本机）。
  static const String habitScore = 'habit_score';

  /// 长线项目。
  static const String project = 'project';

  /// 项目里程碑。
  static const String projectMilestone = 'project_milestone';

  /// 项目增量记录。
  static const String projectIncrement = 'project_increment';

  /// 独立提醒。
  static const String reminder = 'reminder';

  /// 同步账本。
  static const String oplog = 'oplog';

  /// 本机同步游标（本机）。
  static const String syncState = 'sync_state';

  /// 本地快照索引（本机）。
  static const String snapshotMeta = 'snapshot_meta';

  /// 循环任务定义（schema v2 新增）。
  static const String recurringTask = 'recurring_task';

  /// 循环任务在某一天的实例（schema v2 新增）。
  static const String recurringOccurrence = 'recurring_occurrence';

  /// 目标（schema v3 新增；5 种 kind 共表）。
  static const String goal = 'goal';

  /// 目标关联（schema v3 新增；多态指针，不建外键）。
  static const String goalLink = 'goal_link';

  /// 学习资源分类（schema v5 新增）。
  static const String learningCategory = 'learning_category';

  /// 学习资料（一篇讲义 / 一本书 / 一套音频；schema v5 新增）。
  static const String learningMaterial = 'learning_material';

  /// 学习分节（资料内的 Day / 单元；schema v5 新增）。
  static const String learningSection = 'learning_section';

  /// 学习计划（资料 + 每周哪些天 + 每天多少分钟；schema v5 新增）。
  static const String learningPlan = 'learning_plan';

  /// 学习日程 / 打钩记录（计划物化到某天的分节；schema v5 新增）。
  static const String learningSession = 'learning_session';

  /// 局域网同步对端身份 + per-peer 游标（schema v10 新增；本机）。
  static const String syncPeer = 'sync_peer';

  /// 同步冲突箱（schema v10 新增；本机）。
  static const String syncConflict = 'sync_conflict';

  /// 节日开关（schema v14 新增；同步）。
  static const String festivalPref = 'festival_pref';

  /// 联系人纪念日（schema v14 新增；同步）。
  static const String contactEvent = 'contact_event';
}

/// 用户配置（键值对，同步）。
  @TableIndex(name: 'idx_settings_updated_at', columns: {#updatedAt})
class Settings extends Table {
  /// 表名。
  @override
  String get tableName => 'settings';

  /// 主键（UUIDv7 文本）。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 配置键。
  TextColumn get key => text()();

  /// 配置值（JSON 文本；bool 存 0/1）。
  TextColumn get value => text().withDefault(const Constant(''))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT settings_key_unique UNIQUE (key)',
  ];
}

/// 每日日志（一天一行，同步）。
  @TableIndex(name: 'idx_day_log_updated_at', columns: {#updatedAt})
class DayLog extends Table {
  /// 表名。
  @override
  String get tableName => 'day_log';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 日历日 'YYYY-MM-DD'。
  TextColumn get date => text()();

  /// 完整版 / 极简版。
  TextColumn get mode => text().withDefault(const Constant('full'))();

  /// 复盘三段 · 学到了什么。
  TextColumn get learning => text().withDefault(const Constant(''))();

  /// 复盘三段 · 做得好的。
  TextColumn get good => text().withDefault(const Constant(''))();

  /// 复盘三段 · 待改进的。
  TextColumn get improve => text().withDefault(const Constant(''))();

  /// 可控的事。
  TextColumn get controllable => text().withDefault(const Constant(''))();

  /// 不可控的事。
  TextColumn get uncontrollable => text().withDefault(const Constant(''))();

  /// 下一步可控动作。
  TextColumn get nextAction => text().withDefault(const Constant(''))();

  /// 情绪备注。
  TextColumn get moodNote => text().withDefault(const Constant(''))();

  /// 心态 1 认真。
  IntColumn get mood1 => integer().nullable().named('mood_1')();

  /// 心态 2 快。
  IntColumn get mood2 => integer().nullable().named('mood_2')();

  /// 心态 3 坚守承诺。
  IntColumn get mood3 => integer().nullable().named('mood_3')();

  /// 心态 4 保证完成任务。
  IntColumn get mood4 => integer().nullable().named('mood_4')();

  /// 心态 5 乐观。
  IntColumn get mood5 => integer().nullable().named('mood_5')();

  /// 心态 6 自信。
  IntColumn get mood6 => integer().nullable().named('mood_6')();

  /// 心态 7 爱与奉献。
  IntColumn get mood7 => integer().nullable().named('mood_7')();

  /// 心态 8 决不找借口。
  IntColumn get mood8 => integer().nullable().named('mood_8')();

  /// 今日失守（0/1）。
  IntColumn get moodFailed => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT day_log_date_unique UNIQUE (date)',
    "CONSTRAINT day_log_mode_check CHECK (mode IN ('full', 'minimal'))",
    'CONSTRAINT day_log_mood_failed_check CHECK (mood_failed IN (0, 1))',
    'CONSTRAINT day_log_mood_1_check '
        "CHECK (mood_1 IS NULL OR (mood_1 >= 0 AND mood_1 <= 10))",
    'CONSTRAINT day_log_mood_2_check '
        "CHECK (mood_2 IS NULL OR (mood_2 >= 0 AND mood_2 <= 10))",
    'CONSTRAINT day_log_mood_3_check '
        "CHECK (mood_3 IS NULL OR (mood_3 >= 0 AND mood_3 <= 10))",
    'CONSTRAINT day_log_mood_4_check '
        "CHECK (mood_4 IS NULL OR (mood_4 >= 0 AND mood_4 <= 10))",
    'CONSTRAINT day_log_mood_5_check '
        "CHECK (mood_5 IS NULL OR (mood_5 >= 0 AND mood_5 <= 10))",
    'CONSTRAINT day_log_mood_6_check '
        "CHECK (mood_6 IS NULL OR (mood_6 >= 0 AND mood_6 <= 10))",
    'CONSTRAINT day_log_mood_7_check '
        "CHECK (mood_7 IS NULL OR (mood_7 >= 0 AND mood_7 <= 10))",
    'CONSTRAINT day_log_mood_8_check '
        "CHECK (mood_8 IS NULL OR (mood_8 >= 0 AND mood_8 <= 10))",
  ];
}

/// 当日计划条目（同步）。
  @TableIndex(name: 'idx_plan_item_date', columns: {#date})
  @TableIndex(name: 'idx_plan_item_date_status', columns: {#date, #status})
  @TableIndex(name: 'idx_plan_item_source_todo', columns: {#sourceTodoId})
  @TableIndex(name: 'idx_plan_item_source', columns: {#sourceType, #sourceId})
  @TableIndex(name: 'idx_plan_item_updated_at', columns: {#updatedAt})
class PlanItem extends Table {
  /// 表名。
  @override
  String get tableName => 'plan_item';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属日历日 'YYYY-MM-DD'。
  TextColumn get date => text()();

  /// 标题（来源为待办时存的是当时的标题快照）。
  TextColumn get title => text()();

  /// 详情。
  TextColumn get detail => text().withDefault(const Constant(''))();

  /// 来源类型。
  TextColumn get sourceType => text().withDefault(const Constant('manual'))();

  /// 多态来源指针。
  TextColumn get sourceId => text().nullable()();

  /// 显式指向 todo.id。
  TextColumn get sourceTodoId =>
      text().nullable().references(Todo, #id, onDelete: KeyAction.setNull)();

  /// 四象限。
  TextColumn get quadrant => text().nullable()();

  /// ABC 优先级。
  TextColumn get priorityAbc => text().nullable()();

  /// 领域标签。
  TextColumn get domain => text().withDefault(const Constant(''))();

  /// 预估分钟数。
  IntColumn get estMinutes => integer().nullable()();

  /// 计划开始时刻。
  IntColumn get plannedStart => integer().nullable()();

  /// 计划结束时刻。
  IntColumn get plannedEnd => integer().nullable()();

  /// 状态。
  TextColumn get status => text().withDefault(const Constant('pending'))();

  /// 完成时刻。
  IntColumn get doneAt => integer().nullable()();

  /// 成果 / 进展备注。
  TextColumn get resultNote => text().withDefault(const Constant(''))();

  /// 是否由习惯打卡回填生成。
  IntColumn get isHabitRef => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 来源引用（v9 新增，可空）。
  ///
  /// 用「来源前缀 + 业务 id」描述这一行的出处，替代给 `source_type`
  /// 加第六个枚举值（`source_type` 的 CHECK 仍冻结五值）：
  ///   · `recurring:<recurringTaskId>` —— 循环任务物化出的日程；
  ///   · `learning:<materialId>:<sectionId>` —— 学习计划落到日程的行。
  /// 空值 = 无来源标注（手工、待办、习惯回填等）。
  ///
  /// **必须声明在最后一列**：升级路径用 `ALTER TABLE ADD COLUMN`（只能追加），
  /// 新建库若把它排在中间，两条路径的物理列序就会不一致
  /// （见 `schema_consistency_test.dart` 的末列断言）。
  TextColumn get originRef => text().nullable()();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT plan_item_source_type_check CHECK (source_type IN "
        "('manual', 'todo', 'habit', 'project', 'increment'))",
    "CONSTRAINT plan_item_quadrant_check CHECK (quadrant IS NULL OR quadrant "
        "IN ('Q1', 'Q2', 'Q3', 'Q4'))",
    "CONSTRAINT plan_item_priority_abc_check CHECK (priority_abc IS NULL OR "
        "priority_abc IN ('A', 'B', 'C'))",
    "CONSTRAINT plan_item_status_check CHECK (status IN ('pending', 'done', "
        "'cancelled', 'deferred'))",
    'CONSTRAINT plan_item_is_habit_ref_check CHECK (is_habit_ref IN (0, 1))',
    'CONSTRAINT plan_item_est_minutes_check '
        'CHECK (est_minutes IS NULL OR est_minutes >= 0)',
    'CONSTRAINT plan_item_source_todo_fk FOREIGN KEY (source_todo_id) '
        'REFERENCES todo (id) ON DELETE SET NULL',
  ];
}

/// 待办池（同步）。
  @TableIndex(name: 'idx_todo_status', columns: {#status})
  @TableIndex(name: 'idx_todo_due_date', columns: {#dueDate})
  @TableIndex(name: 'idx_todo_project', columns: {#projectId})
  @TableIndex(name: 'idx_todo_updated_at', columns: {#updatedAt})
class Todo extends Table {
  /// 表名。
  @override
  String get tableName => 'todo';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 标题。
  TextColumn get title => text()();

  /// 详情。
  TextColumn get detail => text().withDefault(const Constant(''))();

  /// 预估分钟数。
  IntColumn get estMinutes => integer().nullable()();

  /// 截止日历日。
  TextColumn get dueDate => text().nullable()();

  /// 所属项目。
  TextColumn get projectId =>
      text().nullable().references(Project, #id, onDelete: KeyAction.setNull)();

  /// 四象限。
  TextColumn get quadrant => text().nullable()();

  /// ABC 优先级。
  TextColumn get priorityAbc => text().nullable()();

  /// 状态。
  TextColumn get status => text().withDefault(const Constant('open'))();

  /// 完成时刻。
  IntColumn get completedAt => integer().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT todo_status_check CHECK (status IN ('open', 'done', "
        "'cancelled', 'archived'))",
    "CONSTRAINT todo_quadrant_check CHECK (quadrant IS NULL OR quadrant IN "
        "('Q1', 'Q2', 'Q3', 'Q4'))",
    'CONSTRAINT todo_priority_abc_check CHECK (priority_abc IS NULL OR '
        "priority_abc IN ('A', 'B', 'C'))",
    'CONSTRAINT todo_est_minutes_check '
        'CHECK (est_minutes IS NULL OR est_minutes >= 0)',
    'CONSTRAINT todo_project_fk FOREIGN KEY (project_id) '
        'REFERENCES project (id) ON DELETE SET NULL',
  ];
}

/// 习惯定义（同步）。
  @TableIndex(name: 'idx_habit_archived', columns: {#archived})
  @TableIndex(name: 'idx_habit_updated_at', columns: {#updatedAt})
class Habit extends Table {
  /// 表名。
  @override
  String get tableName => 'habit';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 名称。
  TextColumn get name => text()();

  /// 描述。
  TextColumn get description => text().withDefault(const Constant(''))();

  /// 打卡类型。
  TextColumn get type => text().withDefault(const Constant('normal'))();

  /// 计数型目标值。
  RealColumn get targetCount => real().nullable()();

  /// 计数单位。
  TextColumn get targetUnit => text().withDefault(const Constant(''))();

  /// 排程方式。
  TextColumn get scheduleType => text().withDefault(const Constant('daily'))();

  /// 每周 N 次。
  IntColumn get weeklyN => integer().nullable()();

  /// 指定星期 '1,3,5'。
  TextColumn get weekdays => text().withDefault(const Constant(''))();

  /// 清单式子项 JSON 数组字符串。
  TextColumn get checklistJson => text().withDefault(const Constant('[]'))();

  /// 领域标签。
  TextColumn get domain => text().withDefault(const Constant(''))();

  /// 开始日期。
  TextColumn get startDate => text()();

  /// 是否归档。
  IntColumn get archived => integer().withDefault(const Constant(0))();

  /// 合法中断出口（假期模式）。
  TextColumn get pausedUntil => text().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 频率单位：'day' / 'week' / 'month'；null = 未启用频率。
  ///
  /// 追加在 [rev] 之后 —— ADD COLUMN 只能追加，保证新建库与升级库列序一致。
  TextColumn get frequencyUnit => text().nullable()();

  /// 频率次数，与 [frequencyUnit] 配对；null = 未启用频率。
  IntColumn get frequencyTimes => integer().nullable()();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT habit_type_check CHECK (type IN ('normal', 'count', 'avoid', "
        "'checklist'))",
    "CONSTRAINT habit_schedule_type_check CHECK (schedule_type IN ('daily', "
        "'weekly_n', 'weekdays'))",
    'CONSTRAINT habit_archived_check CHECK (archived IN (0, 1))',
    'CONSTRAINT habit_target_count_check '
        'CHECK (target_count IS NULL OR target_count >= 0)',
    'CONSTRAINT habit_weekly_n_check '
        'CHECK (weekly_n IS NULL OR weekly_n BETWEEN 1 AND 7)',
  ];
}

/// 打卡记录（同步）。
  @TableIndex(name: 'idx_habit_checkin_date', columns: {#date})
  @TableIndex(name: 'idx_habit_checkin_updated_at', columns: {#updatedAt})
class HabitCheckin extends Table {
  /// 表名。
  @override
  String get tableName => 'habit_checkin';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属习惯。
  TextColumn get habitId =>
      text().references(Habit, #id, onDelete: KeyAction.cascade)();

  /// 打卡日期 'YYYY-MM-DD'。
  TextColumn get date => text()();

  /// 计数型完成量。
  ///
  /// 权威 DDL 为 `value REAL NOT NULL DEFAULT 1`。drift 的 `real()` 列会把
  /// 默认值推断成 double 并写成 `DEFAULT 1.0`，与 schema_v1.sql 的字面量
  /// 不一致；这里改用列级自定义约束输出 `DEFAULT 1`，同时用 [clientDefault]
  /// 保留 drift 侧的客户端默认值（插入时可省略该列）。
  RealColumn get value =>
      real().clientDefault(() => 1.0).customConstraint('NOT NULL DEFAULT 1')();

  /// 打卡状态。
  TextColumn get status => text().withDefault(const Constant('done'))();

  /// 备注。
  TextColumn get note => text().withDefault(const Constant(''))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT habit_checkin_status_check CHECK (status IN ('done', 'skip', "
        "'failed'))",
    'CONSTRAINT habit_checkin_pair_unique UNIQUE (habit_id, date)',
    'CONSTRAINT habit_checkin_habit_fk FOREIGN KEY (habit_id) '
        'REFERENCES habit (id) ON DELETE CASCADE',
  ];
}

/// 习惯强度评分与连续天数（**本地派生，不同步**）。
  @TableIndex(name: 'idx_habit_score_habit_date', columns: {#habitId, #date})
class HabitScore extends Table {
  /// 表名。
  @override
  String get tableName => 'habit_score';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属习惯。
  TextColumn get habitId =>
      text().references(Habit, #id, onDelete: KeyAction.cascade)();

  /// 日期 'YYYY-MM-DD'。
  TextColumn get date => text()();

  /// 当日强度评分（0–100）。
  ///
  /// 与 [HabitCheckins.value] 同理：用列级自定义约束输出 schema_v1.sql 的
  /// 字面量 `DEFAULT 0`（drift 的 real() 默认值会被写成 `0.0`）。
  RealColumn get score =>
      real().clientDefault(() => 0.0).customConstraint('NOT NULL DEFAULT 0')();

  /// 当前连续天数。
  IntColumn get streak => integer().withDefault(const Constant(0))();

  /// 历史最长连续天数。
  IntColumn get longestStreak => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT habit_score_pair_unique UNIQUE (habit_id, date)',
    'CONSTRAINT habit_score_habit_fk FOREIGN KEY (habit_id) '
        'REFERENCES habit (id) ON DELETE CASCADE',
  ];
}

/// 长线项目（同步）。
  @TableIndex(name: 'idx_project_status', columns: {#status})
  @TableIndex(name: 'idx_project_updated_at', columns: {#updatedAt})
class Project extends Table {
  /// 表名。
  @override
  String get tableName => 'project';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 项目名称。
  TextColumn get name => text()();

  /// 目标。
  TextColumn get goal => text().withDefault(const Constant(''))();

  /// 开始日期。
  TextColumn get startDate => text().nullable()();

  /// 结束日期。
  TextColumn get endDate => text().nullable()();

  /// 领域标签。
  TextColumn get domain => text().withDefault(const Constant(''))();

  /// 项目状态。
  TextColumn get status => text().withDefault(const Constant('active'))();

  /// 是否归档。
  IntColumn get archived => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT project_status_check CHECK (status IN ('active', 'paused', "
        "'done', 'cancelled'))",
    'CONSTRAINT project_archived_check CHECK (archived IN (0, 1))',
  ];
}

/// 里程碑（同步）。
  @TableIndex(name: 'idx_project_milestone_project', columns: {#projectId})
  @TableIndex(name: 'idx_project_milestone_target_date', columns: {#targetDate})
class ProjectMilestone extends Table {
  /// 表名。
  @override
  String get tableName => 'project_milestone';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属项目。
  TextColumn get projectId =>
      text().references(Project, #id, onDelete: KeyAction.cascade)();

  /// 标题。
  TextColumn get title => text()();

  /// 目标日期。
  TextColumn get targetDate => text().nullable()();

  /// 达成时刻。
  IntColumn get achievedAt => integer().nullable()();

  /// 备注。
  TextColumn get note => text().withDefault(const Constant(''))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 任务起始日（`YYYY-MM-DD`）；`null` = 单日任务。
  ///
  /// v4 新增列（`target_date` 原地升级为「结束日」，二者构成闭区间）。
  /// 声明放在列定义**末尾**是刻意的：升级路径走
  /// `ALTER TABLE ... ADD COLUMN`，SQLite 只能把新列追加到末尾，
  /// 所以只有这里也放末尾，新建库与升级库的物理列序才逐字一致。
  TextColumn get startDate => text().nullable()();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT project_milestone_project_fk FOREIGN KEY (project_id) '
        'REFERENCES project (id) ON DELETE CASCADE',
  ];
}

/// 项目增量记录（同步）。
  @TableIndex(name: 'idx_project_increment_project_date', columns: {#projectId, #date})
  @TableIndex(name: 'idx_project_increment_date', columns: {#date})
class ProjectIncrement extends Table {
  /// 表名。
  @override
  String get tableName => 'project_increment';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属项目。
  TextColumn get projectId =>
      text().references(Project, #id, onDelete: KeyAction.cascade)();

  /// 日期 'YYYY-MM-DD'。
  TextColumn get date => text()();

  /// 关联的计划条目。
  TextColumn get planItemId =>
      text().nullable().references(PlanItem, #id, onDelete: KeyAction.setNull)();

  /// 进展。
  TextColumn get progress => text().withDefault(const Constant(''))();

  /// 阻塞项。
  TextColumn get blockers => text().withDefault(const Constant(''))();

  /// 下一步。
  TextColumn get nextStep => text().withDefault(const Constant(''))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT project_increment_project_fk FOREIGN KEY (project_id) '
        'REFERENCES project (id) ON DELETE CASCADE',
    'CONSTRAINT project_increment_plan_item_fk FOREIGN KEY (plan_item_id) '
        'REFERENCES plan_item (id) ON DELETE SET NULL',
  ];
}

/// 独立提醒（同步）。
  @TableIndex(name: 'idx_reminder_target', columns: {#targetType, #targetId})
  @TableIndex(name: 'idx_reminder_remind_at', columns: {#remindAt})
  @TableIndex(name: 'idx_reminder_enabled', columns: {#enabled, #remindAt})
class Reminder extends Table {
  /// 表名。
  @override
  String get tableName => 'reminder';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 目标实体类型。
  TextColumn get targetType => text()();

  /// 目标实体 ID（多态指针，不设 FK）。
  TextColumn get targetId => text()();

  /// 提醒时刻。
  IntColumn get remindAt => integer()();

  /// 重复规则。
  TextColumn get repeatRule => text().withDefault(const Constant('none'))();

  /// 重复附加参数。
  TextColumn get repeatDetail => text().withDefault(const Constant(''))();

  /// 是否启用。
  IntColumn get enabled => integer().withDefault(const Constant(1))();

  /// 上次触发时刻。
  IntColumn get lastFiredAt => integer().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// PC 端是否提醒（0 / 1，schema v11 起）。
  ///
  /// **必须声明在最后一列**：升级路径用 `ALTER TABLE ADD COLUMN`（只能追加），
  /// 新建库若排在中间，两条路径物理列序不一致，会被
  /// `schema_consistency_test.dart` 的末列断言拦下（同 `plan_item.origin_ref`）。
  IntColumn get notifyPc => integer().withDefault(const Constant(0))();

  /// 移动端是否提醒（0 / 1，schema v11 起）。
  ///
  /// 与 [notifyPc] 一样**必须排在最后一列**，且两条路径顺序固定为
  /// `notify_pc` → `notify_mobile`。
  IntColumn get notifyMobile => integer().withDefault(const Constant(0))();

  /// 具名约束（与 schema_v1.sql 一致）。
  ///
  /// v11 的两条 CHECK 只出现在**新建库**路径：SQLite 的
  /// `ALTER TABLE ADD COLUMN` 无法追加 CHECK，升级路径只补列不加约束。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT reminder_target_type_check CHECK (target_type IN "
        "('plan_item', 'todo', 'habit', 'project'))",
    "CONSTRAINT reminder_repeat_rule_check CHECK (repeat_rule IN ('none', "
        "'daily', 'weekly', 'monthly', 'yearly'))",
    'CONSTRAINT reminder_enabled_check CHECK (enabled IN (0, 1))',
    'CONSTRAINT reminder_notify_pc_check CHECK (notify_pc IN (0, 1))',
    'CONSTRAINT reminder_notify_mobile_check CHECK (notify_mobile IN (0, 1))',
  ];
}

/// 同步账本（本地生成；本表内容参与同步）。
///
/// id 必须是 INTEGER AUTOINCREMENT —— 增量拉取要的是严格单调序号，
/// UUIDv7 只是「大致有序」，中继端分页会产生空洞与重复。
  @TableIndex(name: 'idx_oplog_entity', columns: {#entityTable, #entityId})
  @TableIndex(name: 'idx_oplog_synced', columns: {#synced, #id})
  @TableIndex(name: 'idx_oplog_lamport', columns: {#lamport})
  @TableIndex(name: 'idx_oplog_device', columns: {#deviceId})
class Oplog extends Table {
  /// 表名。
  @override
  String get tableName => 'oplog';

  /// 自增 ID。
  IntColumn get id => integer().autoIncrement()();

  /// 实体表名。
  TextColumn get entityTable => text()();

  /// 实体 ID。
  TextColumn get entityId => text()();

  /// 操作类型：upsert / delete。
  TextColumn get op => text()();

  /// JSON 字段级 diff；delete 时为 {"deleted_at": ms}。
  TextColumn get payload => text().nullable()();

  /// 跨设备逻辑时钟（LWW 定序）。
  IntColumn get lamport => integer()();

  /// 产生该条变更的设备。
  TextColumn get deviceId => text()();

  /// 记录时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 是否已确认中继已收。
  IntColumn get synced => integer().withDefault(const Constant(0))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT oplog_op_check CHECK (op IN ('upsert', 'delete'))",
  ];
}

/// 本机同步游标（**本机，不同步**）。
///
/// key 取值：cursor / lamport / device_id / channel / relay_code /
/// last_sync_at。
class SyncState extends Table {
  /// 表名。
  @override
  String get tableName => 'sync_state';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 键。
  TextColumn get key => text()();

  /// 值。
  TextColumn get value => text().withDefault(const Constant(''))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT sync_state_key_unique UNIQUE (key)',
  ];
}

/// 本地快照索引（**本机，不同步**）。
  @TableIndex(name: 'idx_snapshot_meta_kind', columns: {#kind})
class SnapshotMeta extends Table {
  /// 表名。
  @override
  String get tableName => 'snapshot_meta';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 快照文件路径。
  TextColumn get path => text()();

  /// 快照类型。
  TextColumn get kind => text()();

  /// 快照内容哈希。
  TextColumn get sha256 => text()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（与 schema_v1.sql 一致）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT snapshot_meta_kind_check CHECK (kind IN ('daily', 'weekly', "
        "'monthly', 'manual', 'export'))",
  ];
}

// =============================================================================
// schema v2 新增：循环任务（recurring task）
// =============================================================================
// 为什么不复用既有表（两条都是硬理由，改之前先读）：
//   1. plan_item 是**某一天的事实**，循环任务是**一条周规则**。混在一张表里，
//      「按规则物化」与「手工排期」两类行在查询上再也分不开；而
//      `plan_item_source_type_check` 在 v1 已冻结为
//      manual/todo/habit/project/increment 五个值，加第六个值必须重建整表，
//      迁移代价远大于新增两张表。
//   2. habit 的排程语义是**打卡**（每天 / 每周 N 次 / 指定星期），没有
//      「固定起始时刻 + 时长」这两个字段，它是时间块，不是打卡。
//
// 物化链路：
//   recurring_task 1─N→ recurring_occurrence (task_id, date)
//   recurring_occurrence.plan_item_id → plan_item.id（生成出来的那一行）
//   「同一任务同一天只有一条实例」由 UNIQUE (task_id, date) 在**库层**兜底，
//   调用方不必先查后写，重复调用只会撞唯一约束、不会多出计划条目。
//
// 同步：两张表**都已**在 `oplog_writer.dart` 的 `syncedTables` 白名单内，
// 落库一律走 `writeWithOplog`（规则 create / setActive / archive 三处，
// occurrence 每次物化插入一笔）。
// 为什么必须在白名单里：`recurring_occurrence` 是物化凭证，不同步 ⇒ 新设备
// 以为一条都没物化过 ⇒ 重新物化 ⇒ `plan_item`（同步表，原有条目会被拉回来）
// 里出现**重复条目**。凭证必须跟规则一起走。
// =============================================================================

/// 循环任务定义（每周几 · 几点 · 多久）。
  @TableIndex(name: 'idx_recurring_task_active', columns: {#active})
  @TableIndex(name: 'idx_recurring_task_updated_at', columns: {#updatedAt})
class RecurringTask extends Table {
  /// 表名。
  @override
  String get tableName => 'recurring_task';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 标题（物化时作为 `plan_item.title` 的初值）。
  TextColumn get title => text()();

  /// 备注。
  TextColumn get note => text().withDefault(const Constant(''))();

  /// 星期掩码：bit0 = 周一 … bit6 = 周日（0..127）。
  IntColumn get weekdayMask => integer()();

  /// 起始时刻（一天中的第几分钟，0..1439）。
  IntColumn get startMinute => integer()();

  /// 时长（分钟）。
  IntColumn get durationMinutes =>
      integer().withDefault(const Constant(30))();

  /// 是否启用（0/1）；停用只影响**后续**物化，已生成的实例保留。
  IntColumn get active => integer().withDefault(const Constant(1))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 生效起始日 'YYYY-MM-DD'（schema v13 新增；可空 = 不限制起点）。
  ///
  /// 为什么可空：迁移库没法回填「创建当天」这种业务语义，只能留 NULL；
  /// 应用层在建规则时把空值落成创建当天（见 `effectiveRecurringStartDate`）。
  TextColumn get startDate => text().nullable()();

  /// 生效截止日 'YYYY-MM-DD'（schema v13 新增；可空 = 无截止日期）。
  TextColumn get endDate => text().nullable()();

  /// 物化时是否同时建 PC 端提醒（0/1；schema v13 新增）。
  IntColumn get notifyPc => integer().withDefault(const Constant(0))();

  /// 物化时是否同时建移动端提醒（0/1；schema v13 新增）。
  IntColumn get notifyMobile => integer().withDefault(const Constant(0))();

  /// 具名约束（v2 新增，`docs/schema_v1.sql` 里没有这两张表）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT recurring_task_weekday_mask_check '
        'CHECK (weekday_mask BETWEEN 0 AND 127)',
    'CONSTRAINT recurring_task_start_minute_check '
        'CHECK (start_minute BETWEEN 0 AND 1439)',
    'CONSTRAINT recurring_task_duration_check '
        'CHECK (duration_minutes BETWEEN 0 AND 1440)',
    'CONSTRAINT recurring_task_active_check CHECK (active IN (0, 1))',
  ];
}

/// 循环任务在某一天的实例（**物化凭证**：一条 = 已为某天生成过计划条目）。
  @TableIndex(name: 'idx_recurring_occurrence_date', columns: {#date})
  @TableIndex(name: 'idx_recurring_occurrence_updated_at', columns: {#updatedAt})
class RecurringOccurrence extends Table {
  /// 表名。
  @override
  String get tableName => 'recurring_occurrence';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属循环任务。
  TextColumn get taskId =>
      text().references(RecurringTask, #id, onDelete: KeyAction.cascade)();

  /// 日历日 `YYYY-MM-DD`。
  TextColumn get date => text()();

  /// 生成出来的计划条目；该行被物理删除时置空（**不**影响幂等性）。
  TextColumn get planItemId =>
      text().nullable().references(PlanItem, #id, onDelete: KeyAction.setNull)();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（v2 新增）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT recurring_occurrence_task_date_unique '
        'UNIQUE (task_id, date)',
    'CONSTRAINT recurring_occurrence_task_fk FOREIGN KEY (task_id) '
        'REFERENCES recurring_task (id) ON DELETE CASCADE',
    'CONSTRAINT recurring_occurrence_plan_item_fk '
        'FOREIGN KEY (plan_item_id) REFERENCES plan_item (id) '
        'ON DELETE SET NULL',
  ];
}

// =============================================================================
// schema v3 新增：目标体系（goal / goal_link）
// =============================================================================
// 为什么不复用 `project`（硬理由，先读再改）：
//   1. `project` **没有 parent_id**，撑不起「蓝图格 → 年 → 月 → 周」四级链；
//   2. `project` 的语义是「长线项目」，`goal` 的语义是「愿景 + 周期」，
//      两者都带「状态」但状态机不同（`goal` 没有 `paused`，见 core_domain
//      的 `GoalStatus`），混在一张表里两页都会改不动；
//   3. 目标与计划项的关联**不扩** `plan_item.source_type`（CHECK 已冻结五值），
//      一律走 `goal_link`。
//
// 为什么一张表装 5 种 kind（而不是每层一张）：
//   5 种目标的列几乎相同（title/note/period/score/review），拆表会让跨层
//   「链」查询要 5 表 UNION，而且每加一层就要再改一次 schema。
//
// 索引为什么是**偏索引**（`WHERE deleted_at IS NULL`）：
//   本项目的软删一律写墓碑（`deleted_at`），几乎所有查询都带
//   `deleted_at IS NULL`；偏索引把墓碑行排除在索引外，索引体积与扫描都更小。
//   ⚠️ drift 的 `@TableIndex` 注解**不支持 WHERE 子句**，只有
//   `@TableIndex.sql(...)` 能写原始 CREATE INDEX 语句；索引名由 SQL 语句
//   里的名字决定（drift_dev 从 `CreateIndexStatement.createdName` 取），
//   因此**迁移分支里的索引名必须与这里的 SQL 逐字一致**，否则升级后的库
//   会静默缺索引（见 migrations.dart 的 schemaV3EntityNames）。
// =============================================================================

/// 目标（同步；5 种 kind 共表）。
@TableIndex.sql(
  'CREATE INDEX idx_goal_kind_period ON goal (kind, period_start) '
  'WHERE deleted_at IS NULL',
)
@TableIndex.sql(
  'CREATE INDEX idx_goal_parent ON goal (parent_id) '
  'WHERE deleted_at IS NULL',
)
@TableIndex.sql(
  'CREATE INDEX idx_goal_domain ON goal (domain, kind) '
  'WHERE deleted_at IS NULL',
)
class Goal extends Table {
  /// 表名。
  @override
  String get tableName => 'goal';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID（UUIDv7 文本）。
  TextColumn get id => text()();

  /// 目标形态：blueprint / brand / yearly / monthly / weekly。
  TextColumn get kind => text()();

  /// 目标一句话（必须本人撰写）。
  TextColumn get title => text()();

  /// 展开说明 / 愿景描述。
  TextColumn get note => text().nullable()();

  /// 关键词（蓝图「手段」层；其余 kind 复用为标签串）。
  TextColumn get keywords => text().nullable()();

  /// 上级目标 id；空 = 顶层（仿 reminder 不建外键）。
  TextColumn get parentId => text().nullable()();

  /// 领域 key（Task 59 六 key；空 = 未分类）。
  TextColumn get domain => text().nullable()();

  /// 蓝图档位 1..5；其余 kind 为空。
  IntColumn get horizon => integer().nullable()();

  /// 品牌画像切面；其余 kind 为空。
  TextColumn get facet => text().nullable()();

  /// 周期起点（Unix 毫秒 UTC；非周期目标 = 建档时刻）。
  IntColumn get periodStart => integer().withDefault(const Constant(0))();

  /// 周期终点（Unix 毫秒 UTC）。
  IntColumn get periodEnd => integer().nullable()();

  /// 周内完成期限（Unix 毫秒）。
  IntColumn get dueDate => integer().nullable()();

  /// 四象限 1..4（复用 `Quadrant`）。
  IntColumn get quadrant => integer().nullable()();

  /// ABC 优先级 A/B/C（复用 `PriorityAbc`）。
  TextColumn get priorityAbc => text().nullable()();

  /// 状态：draft / active / done / cancelled。
  TextColumn get status => text().withDefault(const Constant('active'))();

  /// 用户自评 0..10（源数据，入库）；空 = 未评。
  IntColumn get selfScore => integer().nullable()();

  /// 未完成原因 / 障碍。
  TextColumn get reviewNote => text().nullable()();

  /// 改进措施 / 克服对策。
  TextColumn get improveNote => text().nullable()();

  /// 取消线（Unix 毫秒）。
  IntColumn get archivedAt => integer().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（v3 新增；`docs/schema_v1.sql` 里没有这张表）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT goal_kind_check CHECK (kind IN "
        "('blueprint','brand','yearly','monthly','weekly'))",
    "CONSTRAINT goal_status_check CHECK (status IN "
        "('draft','active','done','cancelled'))",
    'CONSTRAINT goal_horizon_check '
        'CHECK (horizon IS NULL OR horizon BETWEEN 1 AND 5)',
    'CONSTRAINT goal_self_score_check '
        'CHECK (self_score IS NULL OR self_score BETWEEN 0 AND 10)',
    'CONSTRAINT goal_quadrant_check '
        'CHECK (quadrant IS NULL OR quadrant BETWEEN 1 AND 4)',
    "CONSTRAINT goal_priority_abc_check CHECK (priority_abc IS NULL OR "
        "priority_abc IN ('A','B','C'))",
    'CONSTRAINT goal_period_end_check '
        'CHECK (period_end IS NULL OR period_end >= period_start)',
    "CONSTRAINT goal_archived_at_check "
        "CHECK (status = 'done' OR archived_at IS NULL)",
  ];
}

/// 目标关联（同步；多态指针，不建外键，仿 `reminder`）。
///
/// 唯一约束是**整表唯一**（不带 `WHERE deleted_at IS NULL`）：墓碑行仍然占着
/// `(goal_id, target_type, target_id)` 这个槽位，所以「重新关联」必须
/// **复用那一行并清掉墓碑**，而不是再插一行（否则撞唯一约束）。
@TableIndex.sql(
  'CREATE INDEX idx_goal_link_goal ON goal_link (goal_id) '
  'WHERE deleted_at IS NULL',
)
@TableIndex.sql(
  'CREATE INDEX idx_goal_link_target ON goal_link (target_type, target_id) '
  'WHERE deleted_at IS NULL',
)
class GoalLink extends Table {
  /// 表名。
  @override
  String get tableName => 'goal_link';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID（UUIDv7 文本）。
  TextColumn get id => text()();

  /// 所属目标 id（不建外键）。
  TextColumn get goalId => text()();

  /// 关联目标类型：todo / plan_item / project / increment / habit / goal。
  TextColumn get targetType => text()();

  /// 关联目标 id（多态指针）。
  TextColumn get targetId => text()();

  /// 关系语义：serves / derives / tracks / references。
  TextColumn get relation => text().withDefault(const Constant('serves'))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（v3 新增）。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT goal_link_target_type_check CHECK (target_type IN "
        "('todo','plan_item','project','increment','habit','goal'))",
    "CONSTRAINT goal_link_relation_check CHECK (relation IN "
        "('serves','derives','tracks','references'))",
    "CONSTRAINT goal_link_no_self_check "
        "CHECK (target_type != 'goal' OR target_id != goal_id)",
    'CONSTRAINT goal_link_target_unique '
        'UNIQUE (goal_id, target_type, target_id)',
  ];
}

// =============================================================================
// schema v5 · 学习五表
// =============================================================================
// 列清单逐字照 docs/b19-plan.md §3.2。三条与既有 18 表不同的约定，
// 都是计划里的**显式裁决**，不是遗漏：
//   1. 不建硬外键（引用完整性由仓储层校验）—— 与既有 18 表风格一致；
//   2. 不加 deleted_at / origin_device_id / rev（学习数据本批不进同步白名单）；
//   3. 不加正文 / content 列 —— 本模块是**进度追踪器**，不是阅读器。
// `total_minutes` 是分节聚合缓存（派生值），`learning_session.minutes` 是
// 计划生成时刻的**快照**，分节后续被改不影响已生成的日程。
//
// -----------------------------------------------------------------------------
// schema v6 · 学习资料元数据（**只给 learning_material 加 4 列，不加表**）
// -----------------------------------------------------------------------------
// v6 不新增表、不改 v5 五表的既有列，只给 `learning_material` 追加 4 列
// （favorite / source_url / downloaded_path / downloaded_at）。
// 迁移走 `ALTER TABLE ... ADD COLUMN`（见 migrations.dart 的 `from < 6` 分支），
// 因此这 4 列必须声明在 `LearningMaterial` 的**末尾** —— 新建库（onCreate）与
// 升级库（ADD COLUMN）的物理列序才会逐字一致。
// =============================================================================

/// 学习资源分类（schema v5 新增；如「语言」「诗词文学」「管理营销」）。
@TableIndex(name: 'idx_learning_category_sort', columns: {#sortOrder, #name})
class LearningCategory extends Table {
  /// 表名。
  @override
  String get tableName => 'learning_category';

  /// 主键（UUIDv7 文本 / 固定种子 id）。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 分类名（同库内唯一）。
  TextColumn get name => text()();

  /// 展示排序（升序；小在前）。
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// 归档标记（1 = 已归档，列表默认不显示）。
  IntColumn get archived => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 具名约束（v5 新增）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT learning_category_name_unique UNIQUE (name)',
  ];
}

/// 学习资料（schema v5 新增；一篇讲义 / 一套音频 / 一本书）。
@TableIndex(
  name: 'idx_learning_material_category',
  columns: {#categoryId, #sortOrder},
)
class LearningMaterial extends Table {
  /// 表名。
  @override
  String get tableName => 'learning_material';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属分类 id（不建外键）。
  TextColumn get categoryId => text()();

  /// 资料标题。
  TextColumn get title => text()();

  /// 出处 / 作者（可空）。
  TextColumn get source => text().nullable()();

  /// 简介（可空）。
  TextColumn get summary => text().nullable()();

  /// 分节时长聚合缓存（分钟；派生值，物化分节表后重算）。
  IntColumn get totalMinutes => integer().withDefault(const Constant(0))();

  /// 归档标记。
  IntColumn get archived => integer().withDefault(const Constant(0))();

  /// 展示排序。
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 收藏标记（schema v6 新增；1 = 已收藏，0 = 未收藏）。
  IntColumn get favorite => integer().withDefault(const Constant(0))();

  /// 资料在站点上的下载地址（schema v6 新增；可空，空 ⇒ 没有下载源）。
  ///
  /// 存**未预编码**的原始地址（中文路径保持原样）：客户端用 `Uri.parse` 自行
  /// 编码，禁止在库里存预编码串（否则客户端会二次编码）。
  TextColumn get sourceUrl => text().nullable()();

  /// 已下载到本地的文件绝对路径（schema v6 新增；可空，空 ⇒ 未下载）。
  TextColumn get downloadedPath => text().nullable()();

  /// 下载完成时刻（schema v6 新增；Unix 毫秒，可空，空 ⇒ 未下载）。
  IntColumn get downloadedAt => integer().nullable()();
}

/// 学习分节（schema v5 新增；资料内的 Day / 单元，是计划物化的最小单位）。
@TableIndex(
  name: 'idx_learning_section_material',
  columns: {#materialId, #sortOrder},
)
class LearningSection extends Table {
  /// 表名。
  @override
  String get tableName => 'learning_section';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属资料 id（不建外键）。
  TextColumn get materialId => text()();

  /// 分节标题。
  TextColumn get title => text()();

  /// 预计时长（分钟，> 0）。
  IntColumn get minutes => integer()();

  /// 资料内排序。
  IntColumn get sortOrder => integer()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 具名约束（v5 新增）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT learning_section_minutes_check CHECK (minutes > 0)',
  ];
}

/// 学习计划（schema v5 新增；把资料按「每周哪几天 + 每天多少分钟」摊成日程）。
@TableIndex(name: 'idx_learning_plan_status', columns: {#status, #materialId})
class LearningPlan extends Table {
  /// 表名。
  @override
  String get tableName => 'learning_plan';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 被排程的资料 id（不建外键）。
  TextColumn get materialId => text()();

  /// 星期掩码：bit0 = 周一 … bit6 = 周日，取值 1..127。
  IntColumn get weekdayMask => integer()();

  /// 每天投入分钟数。
  IntColumn get dailyMinutes => integer()();

  /// 起始日 'YYYY-MM-DD'。
  TextColumn get startDay => text()();

  /// 状态：active / paused / done / archived。
  TextColumn get status => text()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 排程时是否同时建 PC 端提醒（0/1；schema v13 新增）。
  IntColumn get notifyPc => integer().withDefault(const Constant(0))();

  /// 排程时是否同时建移动端提醒（0/1；schema v13 新增）。
  IntColumn get notifyMobile => integer().withDefault(const Constant(0))();

  /// 每天的提醒时刻（一天中的第几分钟 0..1439；schema v13 新增；可空 = 不定时）。
  IntColumn get remindMinute => integer().nullable()();

  /// 具名约束（v5 新增）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT learning_plan_weekday_mask_check '
        'CHECK (weekday_mask BETWEEN 1 AND 127)',
    "CONSTRAINT learning_plan_status_check "
        "CHECK (status IN ('active','paused','done','archived'))",
  ];
}

/// 学习日程 / 打钩记录（schema v5 新增；L5/L6 的唯一落点）。
@TableIndex(name: 'idx_learning_session_plan_day', columns: {#planId, #day})
@TableIndex(name: 'idx_learning_session_day_status', columns: {#day, #status})
class LearningSession extends Table {
  /// 表名。
  @override
  String get tableName => 'learning_session';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 实体 ID。
  TextColumn get id => text()();

  /// 所属计划 id（不建外键）。
  TextColumn get planId => text()();

  /// 排到哪一天 'YYYY-MM-DD'。
  TextColumn get day => text()();

  /// 分节 id（不建外键；分节被删也保留历史日程）。
  TextColumn get sectionId => text()();

  /// 时长**快照**（分钟）：分节后续被改不影响已生成的日程。
  IntColumn get minutes => integer()();

  /// 当日内的排序。
  IntColumn get sortOrder => integer()();

  /// 状态：planned / done / skipped。
  TextColumn get status => text()();

  /// 完成时刻（Unix 毫秒；仅 done 时有值）。
  IntColumn get completedAt => integer().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 具名约束（v5 新增）：`(plan_id, day, section_id)` 唯一是幂等物化的硬保证。
  @override
  List<String> get customConstraints => const [
    "CONSTRAINT learning_session_status_check "
        "CHECK (status IN ('planned','done','skipped'))",
    'CONSTRAINT learning_session_slot_unique '
        'UNIQUE (plan_id, day, section_id)',
  ];
}

/// 局域网同步对端（schema v10 新增；**本机表，绝不入 oplog**）。
///
/// 一行 = 一个**持续关联**的对端：身份（= 对端 `sync_state.device_id`）、
/// 配对凭据的摘要（**不存明文口令**）、以及**per-peer 增量游标**
/// （`cursor_lamport` / `cursor_device_id`）—— 换台机器重连时不必从头全量拉。
///
/// 本机表而非同步表的理由：这张表记录的是「我这台机器和谁同步过」，
/// 每台设备各自不同；同步出去会互相覆盖对方的游标，属于**必然写坏**的那类数据。
@TableIndex(name: 'idx_sync_peer_machine', columns: {#machineCode})
class SyncPeer extends Table {
  /// 表名。
  @override
  String get tableName => 'sync_peer';

  /// 主键（= 对端 device_id）。
  @override
  Set<Column> get primaryKey => {id};

  /// 对端设备 ID（= 对端 `sync_state` 的 'device_id' 值）。
  TextColumn get id => text()();

  /// 对端显示名；空串 = 用户未命名。
  TextColumn get displayName => text().withDefault(const Constant(''))();

  /// 对端机器码（配对时核对用；与 [transport] 一起唯一）。
  TextColumn get machineCode => text()();

  /// 配对口令的派生摘要（**不存明文口令**）。
  TextColumn get secretHash => text()();

  /// 配对时生成的随机 salt（与 [secretHash] 一起校验）。
  TextColumn get secretSalt => text()();

  /// 传输方式；v12 起允许 'lan' / 'webdav'。
  TextColumn get transport => text().withDefault(const Constant('lan'))();

  /// 最近一次成功连接的 host；空串 = 从未连过。
  TextColumn get lastHost => text().withDefault(const Constant(''))();

  /// 最近一次成功连接的端口；0 = 从未连过。
  IntColumn get lastPort => integer().withDefault(const Constant(0))();

  /// 已从该对端拉到的 lamport 上界（per-peer 增量游标）。
  IntColumn get cursorLamport => integer().withDefault(const Constant(0))();

  /// [cursorLamport] 所属的设备 ID；空串 = 游标尚未初始化。
  TextColumn get cursorDeviceId => text().withDefault(const Constant(''))();

  /// 最近一次同步成功时刻（Unix 毫秒）；0 = 从未同步过。
  IntColumn get lastSyncAt => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// WebDAV 根 URL（schema v12 新增）；空串 = 该对端未配置 WebDAV 通道。
  TextColumn get endpoint => text().withDefault(const Constant(''))();

  /// WebDAV 账号（schema v12 新增）；空串 = 未配置。
  TextColumn get remoteUser => text().withDefault(const Constant(''))();

  /// WebDAV 账号口令的密文（schema v12 新增，可空）；NULL = 未配置。
  ///
  /// **不存明文**：密文与 [remoteSecretSalt] 一起由平台密钥派生解出。
  BlobColumn get remoteSecret => blob().nullable()();

  /// 口令密文派生用的盐（schema v12 新增，可空）；NULL = 未配置。
  BlobColumn get remoteSecretSalt => blob().nullable()();

  /// 具名约束（v10 新增，v12 放宽）：机器码 + 传输方式唯一 + 传输方式枚举。
  ///
  /// v12 把 UNIQUE 从 `(machine_code)` 放宽为 `(machine_code, transport)`
  /// —— 同一台机器在 LAN 与 WebDAV 各有一条对端记录；配套**换新约束名**，
  /// 旧名 `sync_peer_machine_code_unique` 不再存在（否则 v11 升级库与
  /// 新建库的结构不一致）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT sync_peer_machine_code_transport_unique '
        'UNIQUE (machine_code, transport)',
    "CONSTRAINT sync_peer_transport_check "
        "CHECK (transport IN ('lan','webdav'))",
  ];
}

/// 同步冲突箱（schema v10 新增；**本机表，绝不入 oplog**）。
///
/// 字段级 LWW 判「本地胜但值不同」时留证：一行 = 一个
/// `(对端, 表, 实体, 字段)` 的冲突快照，两侧的旧值、更新时刻与设备 ID 都留着，
/// 用户可在界面上追溯或手工裁决。
///
/// 本机表而非同步表的理由：冲突是**本机这次同步过程**的产物，
/// 同步出去等于把「我这边发生过冲突」当成业务数据传播给对端。
@TableIndex(name: 'idx_sync_conflict_entity', columns: {#entityTable, #entityId})
@TableIndex(name: 'idx_sync_conflict_peer', columns: {#peerId})
class SyncConflict extends Table {
  /// 表名。
  @override
  String get tableName => 'sync_conflict';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 冲突记录 ID。
  TextColumn get id => text()();

  /// 冲突来自哪个对端（对应 [SyncPeer] 的 id；不建外键）。
  TextColumn get peerId => text()();

  /// 冲突字段所属的实体表名；只允许 16 张同步表。
  TextColumn get entityTable => text()();

  /// 冲突字段所属的实体 ID。
  TextColumn get entityId => text()();

  /// 冲突字段名。
  TextColumn get fieldName => text()();

  /// 本机一侧的值（序列化后的文本；可空 —— 原值可能就是 null）。
  TextColumn get localValue => text().nullable()();

  /// 对端一侧的值（序列化后的文本；可空 —— 原值可能就是 null）。
  TextColumn get remoteValue => text().nullable()();

  /// 本机一侧的 `updated_at`（Unix 毫秒；LWW 的比较依据）。
  IntColumn get localUpdatedAt => integer()();

  /// 对端一侧的 `updated_at`（Unix 毫秒；LWW 的比较依据）。
  IntColumn get remoteUpdatedAt => integer()();

  /// 本机一侧的最后写入设备 ID。
  TextColumn get localDeviceId => text()();

  /// 对端一侧的最后写入设备 ID。
  TextColumn get remoteDeviceId => text()();

  /// 是否已裁决（0 = 待处理，1 = 已处理）。
  IntColumn get resolved => integer().withDefault(const Constant(0))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(1))();

  /// 具名约束（v10 新增）：`entity_table` 只允许 16 张同步表。
  ///
  /// 取值逐字写死，**不** import `oplog_writer.dart` 的 `syncedTables`
  /// （那会造成 tables ← oplog_writer 的循环依赖）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT sync_conflict_entity_table_check '
        "CHECK (entity_table IN ('settings','day_log','plan_item','todo',"
        "'habit','habit_checkin','project','project_milestone',"
        "'project_increment','reminder','recurring_task',"
        "'recurring_occurrence','goal','goal_link',"
        "'festival_pref','contact_event'))",
  ];
}

/// 节日开关（schema v14 新增；**同步表**）。
///
/// 一行 = 用户对某个节日 key 的显式开关决定。`key` 是
/// `kFestivalDefinitions` 里的字符串 key（如 `'spring_festival'`）；
/// 有 UNIQUE 约束 ⇒ 同一个节日至多一行。
///
/// 为什么不用软删：`key` 带 UNIQUE，墓碑行会永久占住该 key，用户再也
/// 无法重新开启这个节日。因此 `enabled = 0` 本身就是「关闭」的表达，
/// `deleted_at` 只在同步侧携带墓碑语义时才会出现。
@TableIndex(name: 'idx_festival_pref_updated_at', columns: {#updatedAt})
class FestivalPref extends Table {
  /// 表名。
  @override
  String get tableName => 'festival_pref';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 行 ID。
  TextColumn get id => text()();

  /// 节日 key（见 `kFestivalDefinitions`）。
  TextColumn get key => text()();

  /// 是否启用（0 = 用户关闭，1 = 启用）。
  IntColumn get enabled => integer().withDefault(const Constant(1))();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒；同步增量拉取的游标）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(0))();

  /// 具名约束：同一个节日 key 至多一行。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT festival_pref_key_unique UNIQUE (key)',
  ];
}

/// 联系人纪念日（schema v14 新增；**同步表**）。
///
/// 一行 = 某个联系人的一个纪念日（生日 / 结婚纪念 / 自定义）。纪念日按
/// `(month, day)` 每年重复，`year` 可空（出生年之类的可选信息）。
///
/// 与 [FestivalPref] 同属「日程提醒」特性，但语义不同：节全球共用，
/// 纪念日按联系人个性化，故不共用表。
@TableIndex(name: 'idx_contact_event_updated_at', columns: {#updatedAt})
@TableIndex(
  name: 'idx_contact_event_month_day',
  columns: {#month, #day},
)
class ContactEvent extends Table {
  /// 表名。
  @override
  String get tableName => 'contact_event';

  /// 主键。
  @override
  Set<Column> get primaryKey => {id};

  /// 行 ID。
  TextColumn get id => text()();

  /// 联系人标识（与联系人源对齐的外键式键；不建外键）。
  TextColumn get contactKey => text()();

  /// 联系人显示名（冗余存储：联系人源可能被删除或改名）。
  TextColumn get contactName => text()();

  /// 纪念日类型（如 `'birthday'`、`'anniversary'`）。
  TextColumn get eventType => text()();

  /// 月份（1..12）。
  IntColumn get month => integer()();

  /// 日（1..31）。
  IntColumn get day => integer()();

  /// 年份（可空；NULL = 只记月日，不记年份）。
  IntColumn get year => integer().nullable()();

  /// PC 端是否提醒（0 = 否，1 = 是）。
  IntColumn get notifyPc => integer().withDefault(const Constant(0))();

  /// 移动端是否提醒（0 = 否，1 = 是）。
  IntColumn get notifyMobile => integer().withDefault(const Constant(0))();

  /// 提前提醒分钟数（0..1439；NULL = 用默认提醒时刻）。
  IntColumn get remindMinute => integer().nullable()();

  /// 来源引用（可空；指向联系人源的原始记录）。
  TextColumn get sourceRef => text().nullable()();

  /// 创建时刻（Unix 毫秒）。
  IntColumn get createdAt => integer()();

  /// 最后更新时刻（Unix 毫秒；同步增量拉取的游标）。
  IntColumn get updatedAt => integer()();

  /// 删除时刻（Unix 毫秒）；非空 = 墓碑。
  IntColumn get deletedAt => integer().nullable()();

  /// 最后写入本行的设备 ID。
  TextColumn get originDeviceId => text()();

  /// 本地修订号。
  IntColumn get rev => integer().withDefault(const Constant(0))();

  /// 具名约束：同一联系人的同一纪念日类型至多一行（upsert 幂等的依据）。
  @override
  List<String> get customConstraints => const [
    'CONSTRAINT contact_event_contact_event_type_unique '
        'UNIQUE (contact_key, event_type)',
  ];
}

