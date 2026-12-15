// =============================================================================
// core_db · 数据库连接
// =============================================================================
// 纪律：
//   · 纯 Dart 包，不依赖 flutter —— 可在纯 Dart VM 上 `dart test`。
//   · 外键必须开着（schema_v1.sql 顶部就写着 PRAGMA foreign_keys = ON）。
//     SQLite 的 foreign_keys 是**连接级**开关，默认关闭，且在事务内设置无效，
//     所以这里在连接建立时（setup 回调）设一次；migrations.dart 的 beforeOpen
//     **不**设 PRAGMA（事务上下文里设了也无效，等于没设）。
//   · 迁移策略见 migrations.dart。
// =============================================================================

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import 'migrations.dart';
import 'learning_seed.dart';
import 'tables.dart';

part 'connection.g.dart';

/// FluxLog 数据库。
///
/// 27 张表（schema v1 的 14 张 + v2 新增 2 张循环任务表 + v3 新增 2 张目标表
/// + v5 新增 5 张学习表 + v10 新增 2 张本机同步表 + v14 新增 2 张节日/纪念日表；
/// v4 只给 project_milestone 加了一列、v6 只给 learning_material 加了 4 列，
/// v7 / v8 / v9 / v11 / v12 / v13 只改行内容或加列，都不新增表），
/// schema 版本见 [currentSchemaVersion]。
@DriftDatabase(
  tables: [
    Settings,
    DayLog,
    PlanItem,
    Todo,
    Habit,
    HabitCheckin,
    HabitScore,
    Project,
    ProjectMilestone,
    ProjectIncrement,
    Reminder,
    Oplog,
    SyncState,
    SnapshotMeta,
    RecurringTask,
    RecurringOccurrence,
    Goal,
    GoalLink,
    LearningCategory,
    LearningMaterial,
    LearningSection,
    LearningPlan,
    LearningSession,
    SyncPeer,
    SyncConflict,
    FestivalPref,
    ContactEvent,
  ],
)
class FluxLogDatabase extends _$FluxLogDatabase {
  /// 用给定的执行器打开数据库。
  ///
  /// 参数名沿用 drift 生成代码的 `e`（executor）。
  ///
  /// [seedLearningOnOpen] 为 true 时，**每次打开**都会在 drift 的 `beforeOpen`
  /// 阶段跑一遍 [seedLearningModule]（`INSERT OR IGNORE` + 固定 seed id，幂等）：
  /// 新建空库、v4 → v5 升级、以及「已是 v5 但学习表为空」的老库都会补齐
  /// 3 分类 / 1 资料 / 50 分节。默认 false —— 内存库（测试）保持不种，
  /// 以便继续断言学习模块的空态。
  FluxLogDatabase(
    super.e, {
    this.seedLearningOnOpen = false,
  });

  /// 是否在开库（drift `beforeOpen`）时种入学习种子。见构造函数说明。
  final bool seedLearningOnOpen;

  /// 当前 schema 版本。
  @override
  int get schemaVersion => currentSchemaVersion;

  /// 迁移策略。
  @override
  MigrationStrategy get migration => buildMigrationStrategy(
        beforeOpenHook:
            seedLearningOnOpen ? () => seedLearningModule(this) : null,
      );
}

/// 数据库文件名（放在用户数据目录下）。
const String defaultDatabaseFileName = 'fluxlog.db';

/// 打开磁盘上的数据库。
///
/// [file] 不存在时会被创建；父目录需已存在。
///
/// 磁盘库是**用户真实数据**：这里开启开库即种入学习种子（幂等），
/// 保证装机件首次打开后学习模块不是空的。内存库（[openInMemoryFluxLogDatabase]）
/// 不开这个开关，测试可继续断言空态。
FluxLogDatabase openFluxLogDatabase(
  File file, {
  bool logStatements = false,
}) {
  return FluxLogDatabase(
    NativeDatabase(
      file,
      logStatements: logStatements,
      setup: (db) => applyConnectionPragmas(db, wal: true),
    ),
    seedLearningOnOpen: true,
  );
}

/// 打开内存中的数据库（测试用；进程结束即销毁）。
FluxLogDatabase openInMemoryFluxLogDatabase({bool logStatements = false}) {
  return FluxLogDatabase(
    NativeDatabase.memory(
      logStatements: logStatements,
      setup: (db) => applyConnectionPragmas(db, wal: false),
    ),
  );
}

/// 连接级 PRAGMA。
///
/// 在连接建立时执行 —— SQLite 的 `foreign_keys` 是连接级开关且在事务内设置无效，
/// 所以必须在这里设。只读库/WAL 不可用时静默跳过，不影响主流程。
void applyConnectionPragmas(Database db, {required bool wal}) {
  db.execute('PRAGMA foreign_keys = ON;');
  db.execute('PRAGMA busy_timeout = 5000;');
  db.execute('PRAGMA synchronous = NORMAL;');
  if (wal) {
    try {
      db.execute('PRAGMA journal_mode = WAL;');
    } on Object {
      // WAL 不可用（例如数据库放在网络盘上）时退回默认日志模式。
    }
  }
}
