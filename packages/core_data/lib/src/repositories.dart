// =============================================================================
// core_data · 仓储层（P1-1 / P1-3 / P1-6 / P1-8 的数据通道）
// =============================================================================
// 三条铁律（与 P0 交接文档「同步铁律」一致，改动前先读）：
//   1. 本地 SQLite 是唯一真相源；仓储层只读写本地库，不做任何网络动作。
//   2. 所有**同步表**的写操作必须经 OplogWriter 落账本，业务写入与 oplog 同事务；
//      派生表（habit_score / sync_state / snapshot_meta）只能走 writeLocal。
//   3. 删除一律软删（写 deleted_at 墓碑），**绝不物理删除**，否则对端无法收敛。
//
// 另一条曾经成立的约束（P1-6 验收标准，B48 起被用户需求取代）：
//   「删除回填行不影响习惯记录」—— plan_item 的墓碑与 habit_checkin 是两张表。
//   B48 之后，**经由网格删除**（`PlanItemRepository.softDeleteWithSource`）会
//   连带撤销回填行的来源：habit 来源软删对应 habit_checkin，learning 来源把
//   learning_session 退回 planned。裸 `softDelete` 仍然只动 plan_item 一张表
//   （selftest 与既有测试依赖该语义），要连带撤销请显式调新方法。
// =============================================================================

// `hide Todo`：`core_db` 的表类 `Todo` 与 `core_domain` 的实体 `Todo` 同名。
// 本文件对外返回的是**领域实体**（UI 只认 core_domain 的类型），
// 表类只在 `_db.todo` / `$TodoTable` / `TodoData` / `TodoCompanion` 这些位置出现。
import 'package:core_db/core_db.dart' hide Todo, nowMillis;
import 'package:core_domain/core_domain.dart';
// `Habit` 这个名字在 core_db（表类 `tables.dart`）与 core_domain（实体
// `entities.dart`）里都存在，裸用会歧义；这里加前缀，只为复用
// `Habit.parseWeekdays` 的星期解析口径，避免在 core_data 里再抄一份。
import 'package:core_domain/core_domain.dart' as domain;
import 'package:drift/drift.dart';

import 'contact_event_repository.dart';
import 'festivals.dart';
import 'learning.dart';
import 'mood.dart';
import 'models.dart';
import 'priority.dart';
import 'recurring.dart';
import 'support.dart';

// 学习仓储（schema v5）单独成文件，但对外仍从本库导出 —— 这样
// `package:core_data/core_data.dart` 的导出表（只 export 本文件）无需改动，
// UI 侧 `repos.learning` 与 `LearningPlanStatus` 等类型一次性可见。
export 'learning.dart';

// 纪念日仓储（schema v14）与节日引擎同理：单独成文件，但由本库导出，
// 让 `FluxLogRepositories` 上的 `contactEvent` / `festivalPref` 入口
// 与 `ContactEvent` / `LunarDate` 等类型从同一个 barrel 一次性可见。
export 'contact_event_repository.dart';
export 'festivals.dart';

/// 日志模式：完整版。
const String dayModeFull = 'full';

/// 日志模式：极简版。
const String dayModeMinimal = 'minimal';

/// 合法的日志模式集合（与 `day_log_mode_check` 约束一致）。
const Set<String> dayModes = <String>{dayModeFull, dayModeMinimal};

/// 设置键：优先级显示模式（`quadrant` / `abc`）。
const String settingsKeyPriorityDisplayMode = 'priority_display_mode';

/// 设置键：完整/极简模式的全局默认值。
const String settingsKeyDefaultDayMode = 'default_day_mode';

/// 打卡回填行的默认时段长度（分钟，B44 意见 2）。
///
/// 回填行以打卡时刻为结束时刻，向前取这么多分钟作为开始时刻。
const int kHabitBackfillSpanMinutes = 15;

/// `plan_item.origin_ref` 里「循环任务物化行」的前缀。
///
/// 值与 `recurring.dart` 里写库时用的 `'recurring:<taskId>'` 一致（B104 新增
/// 常量；`recurring.dart` 属于 A 棒写集，本棒不改它，只在此处声明同一口径）。
const String kRecurringOriginPrefix = 'recurring:';

/// 当前本地时刻折算成的「当日分钟数」（0–1439）。
int _minuteOfDayNow(int millis) {
  final DateTime local = DateTime.fromMillisecondsSinceEpoch(millis);
  return local.hour * 60 + local.minute;
}

void _requireCalendarDate(String date, [String name = 'date']) {
  if (parseIsoDate(date) == null) {
    throw ArgumentError.value(date, name, '必须是合法的 YYYY-MM-DD 日历日');
  }
}

/// 每日日志仓储。
///
/// 一天一行（`day_log_date_unique`），由 [ensureByDate] 幂等创建。
final class DayLogRepository {
  /// 创建仓储。
  DayLogRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 读取指定日期的日志；不存在或已墓碑时返回 null。
  Future<DayLogData?> findByDate(String date) {
    _requireCalendarDate(date);
    return (_db.select(_db.dayLog)
          ..where((t) => t.date.equals(date) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  /// 列出日期区间内的每日日志（含两端，按日期升序）。
  Future<List<DayLogData>> listRange(String startDate, String endDate) {
    _requireCalendarDate(startDate, 'startDate');
    _requireCalendarDate(endDate, 'endDate');
    return (_db.select(_db.dayLog)
          ..where(
            (t) =>
                t.date.isBetweenValues(startDate, endDate) &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($DayLogTable)>[
            (t) => OrderingTerm(expression: t.date),
          ]))
        .get();
  }

  /// 订阅指定日期的日志变化。
  Stream<DayLogData?> watchByDate(String date) {
    _requireCalendarDate(date);
    return (_db.select(_db.dayLog)
          ..where((t) => t.date.equals(date) & t.deletedAt.isNull()))
        .watchSingleOrNull();
  }

  /// 取回指定日期的日志，不存在则创建（幂等）。
  ///
  /// 创建时 [mode] 只能是 [dayModeFull] 或 [dayModeMinimal]；
  /// 已存在则**不覆盖**它的 mode —— 切换模式请用 [setMode]。
  Future<DayLogData> ensureByDate(
    String date, {
    String mode = dayModeFull,
  }) async {
    _requireCalendarDate(date);
    if (!dayModes.contains(mode)) {
      throw ArgumentError.value(mode, 'mode', '必须是 full 或 minimal');
    }
    final existing = await findByDate(date);
    if (existing != null) {
      return existing;
    }

    final id = uuidV7();
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'day_log',
      id: id,
      changedFields: <String, Object?>{'date': date, 'mode': mode},
      write: () => _db.into(_db.dayLog).insert(
        DayLogCompanion.insert(
          id: id,
          date: date,
          mode: Value(mode),
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );

    final created = await findByDate(date);
    if (created == null) {
      throw StateError('day_log $date 创建后仍读不到，检查是否有并发墓碑');
    }
    return created;
  }

  /// 切换完整/极简模式。
  ///
  /// 只改 `mode` 一列 —— 极简模式隐藏的字段**原样留在库里**，
  /// 这是「极简隐藏字段不丢数据」的实现方式。
  Future<void> setMode(String id, String mode) {
    if (!dayModes.contains(mode)) {
      throw ArgumentError.value(mode, 'mode', '必须是 full 或 minimal');
    }
    return _patch(
      id,
      changedFields: <String, Object?>{'mode': mode},
      build: (deviceId, ts, rev) => DayLogCompanion(
        mode: Value(mode),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 写入复盘五段（学习 / 做得好 / 待改进 / 可控 / 不可控）。
  ///
  /// **刻意不写 `next_action` 列**：复盘侧的「下一步可控动作」字段已删除，
  /// 该列现在归心态侧所有（见 [saveMood] 的可选参数 `nextAction`）。
  /// 若这里继续写，`ReviewDraft.nextAction` 的默认空串会把心态页已填的
  /// 「明日改进点」清空 —— 这正是需求 4/6 要修掉的缺陷。
  Future<void> saveReview(String id, ReviewDraft draft) {
    return _patch(
      id,
      changedFields: <String, Object?>{
        'learning': draft.learning,
        'good': draft.good,
        'improve': draft.improve,
        'controllable': draft.controllable,
        'uncontrollable': draft.uncontrollable,
      },
      build: (deviceId, ts, rev) => DayLogCompanion(
        learning: Value(draft.learning),
        good: Value(draft.good),
        improve: Value(draft.improve),
        controllable: Value(draft.controllable),
        uncontrollable: Value(draft.uncontrollable),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 写入心态 8 维 + 失守标记 + 情绪备注 +（可选）「明日改进点」。
  ///
  /// 失守标记经 [MoodRules.resolveFailed] 归一：任一维度为 0 时**强制为真**，
  /// 即使 [MoodSummary.failed] 传 false 也落 true。
  ///
  /// [nextAction] 是**可选**命名参数：传 `null` 时 `next_action` 列保持原值不动
  /// （用 `Value.absent()`，不是 `Value(null)`），因此老调用点不会把心态侧
  /// 已填的「明日改进点」清空。
  Future<void> saveMood(
    String id,
    MoodSummary summary, {
    String? nextAction,
  }) {
    final columns = MoodRules.toColumns(summary.scores);
    final failed = MoodRules.resolveFailed(
      scores: summary.scores,
      requested: summary.failed,
    );
    final changed = <String, Object?>{
      ...columns,
      'mood_failed': failed ? 1 : 0,
      'mood_note': summary.note,
      'next_action': ?nextAction,
    };

    return _patch(
      id,
      changedFields: changed,
      build: (deviceId, ts, rev) => DayLogCompanion(
        mood1: Value(columns[MoodDimension.diligent.column]),
        mood2: Value(columns[MoodDimension.fast.column]),
        mood3: Value(columns[MoodDimension.keepPromise.column]),
        mood4: Value(columns[MoodDimension.finishTask.column]),
        mood5: Value(columns[MoodDimension.optimistic.column]),
        mood6: Value(columns[MoodDimension.confident.column]),
        mood7: Value(columns[MoodDimension.loveAndDedication.column]),
        mood8: Value(columns[MoodDimension.noExcuses.column]),
        moodFailed: Value(failed ? 1 : 0),
        moodNote: Value(summary.note),
        nextAction: nextAction == null
            ? const Value<String>.absent()
            : Value<String>(nextAction),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 读取 [id] 当前的心态总览。
  Future<MoodSummary?> moodOf(String id) async {
    final row = await _rowOf(id);
    if (row == null) {
      return null;
    }
    return MoodSummary(
      scores: MoodRules.fromColumns(<String, int?>{
        MoodDimension.diligent.column: row.mood1,
        MoodDimension.fast.column: row.mood2,
        MoodDimension.keepPromise.column: row.mood3,
        MoodDimension.finishTask.column: row.mood4,
        MoodDimension.optimistic.column: row.mood5,
        MoodDimension.confident.column: row.mood6,
        MoodDimension.loveAndDedication.column: row.mood7,
        MoodDimension.noExcuses.column: row.mood8,
      }),
      failed: row.moodFailed == 1,
      note: row.moodNote,
    );
  }

  Future<DayLogData?> _rowOf(String id) {
    return (_db.select(_db.dayLog)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<void> _patch(
    String id, {
    required Map<String, Object?> changedFields,
    required DayLogCompanion Function(String deviceId, int ts, int rev) build,
  }) async {
    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'day_log',
      id: id,
      changedFields: changedFields,
      write: () async {
        final row = await _rowOf(id);
        if (row == null) {
          throw StateError('day_log $id 不存在，先调用 ensureByDate');
        }
        await (_db.update(_db.dayLog)..where((t) => t.id.equals(id)))
            .write(build(deviceId, ts, row.rev + 1));
      },
    );
  }
}

/// 计划条目仓储。
final class PlanItemRepository {
  /// 创建仓储。
  PlanItemRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 列出某天未删除的计划条目（按创建顺序）。
  Future<List<PlanItemData>> listByDate(String date) {
    _requireCalendarDate(date);
    return _query(date).get();
  }

  /// 列出日期区间内的计划条目（含两端，按日期 + 创建时间排序）。
  ///
  /// 走 `idx_plan_item_date_status`，供月历**一次**取 42 天，禁止按格子 N+1。
  Future<List<PlanItemData>> listRange(String startDate, String endDate) {
    _requireCalendarDate(startDate, 'startDate');
    _requireCalendarDate(endDate, 'endDate');
    return (_db.select(_db.planItem)
          ..where(
            (t) =>
                t.date.isBetweenValues(startDate, endDate) &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($PlanItemTable)>[
            (t) => OrderingTerm(expression: t.date),
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .get();
  }

  /// 最早的「真实内容行」日期（`plan_item` 口径）。
  ///
  /// 口径（B104 派工书 §4.2「第一次填写内容的日期」）：
  ///  · `MIN(plan_item.date)`；
  ///  · **排除** `origin_ref LIKE 'recurring:%'` —— 循环物化行是系统按规则
  ///    生成出来的，不算用户「第一次填写」；
  ///  · 排除软删行（`deleted_at IS NOT NULL` 的墓碑不是内容）。
  ///
  /// 没有符合条件的行时返回 `null`（= 「尚未填写」，由调用方回落到今天）。
  ///
  /// **不得**改用 `day_log` 当来源：[DayLogRepository.ensureByDate] 访问某天就会
  /// 自动建一行空日志，`day_log` 根本没有「第一次填写」的语义（见派工书 §1.1）。
  ///
  /// 实现说明：drift 2.35 没有 `notLike()`，所以这里只把**候选行**按日期升序
  /// 取出来（只读 `date` + `origin_ref` 两列，不整行读），再在 Dart 侧挑掉循环
  /// 物化行。排序保证第一个非循环行就是最早内容日。
  Future<String?> earliestContentDate() async {
    final List<TypedResult> rows = await (_db.selectOnly(_db.planItem)
          ..addColumns(<Expression<Object>>[
            _db.planItem.date,
            _db.planItem.originRef,
          ])
          ..where(_db.planItem.deletedAt.isNull())
          ..orderBy(<OrderingTerm>[
            OrderingTerm(expression: _db.planItem.date),
          ]))
        .get();
    for (final TypedResult row in rows) {
      final String? origin = row.read(_db.planItem.originRef);
      if (origin == null || !origin.startsWith(kRecurringOriginPrefix)) {
        return row.read(_db.planItem.date);
      }
    }
    return null;
  }

  /// 订阅某天的计划条目。
  Stream<List<PlanItemData>> watchByDate(String date) {
    _requireCalendarDate(date);
    return _query(date).watch();
  }

  SimpleSelectStatement<$PlanItemTable, PlanItemData> _query(String date) {
    return _db.select(_db.planItem)
      ..where((t) => t.date.equals(date) & t.deletedAt.isNull())
      ..orderBy(<OrderingTerm Function($PlanItemTable)>[
        (t) => OrderingTerm(expression: t.createdAt),
        (t) => OrderingTerm(expression: t.id),
      ]);
  }

  /// 新建普通计划条目。
  Future<String> create({
    required String date,
    required String title,
    String detail = '',
    Quadrant? quadrant,
    PriorityAbc? priorityAbc,
    String domain = '',
    int? estMinutes,
    String sourceType = 'manual',
    String? sourceId,
    String? sourceTodoId,
    String? id,
  }) async {
    _requireCalendarDate(date);
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', '标题不能为空');
    }
    if (estMinutes != null && (estMinutes < 0 || estMinutes > 1440)) {
      throw ArgumentError.value(estMinutes, 'estMinutes', '预估分钟数必须在 0..1440');
    }
    return _insert(
      id: id ?? uuidV7(),
      date: date,
      title: title.trim(),
      detail: detail,
      quadrant: quadrant?.code,
      priorityAbc: priorityAbc?.code,
      domain: domain,
      estMinutes: estMinutes,
      sourceType: sourceType,
      sourceId: sourceId,
      sourceTodoId: sourceTodoId,
      isHabitRef: 0,
    );
  }

  /// 由习惯打卡生成的回填行（`source_type='habit'` + `is_habit_ref=1`）。
  ///
  /// 回填行是**独立的 plan_item 行**，与 habit_checkin 没有外键关系，
  /// **建行时**不写任何习惯记录。但删除它是另一回事：B48 起，
  /// [PlanItemRepository.softDeleteWithSource] 会按 `source_id` + 行日期
  /// 反查并软删对应的 habit_checkin —— 用户「在网格里删掉打卡回填行」就等于
  /// 撤销那次打卡，两张表必须同步。
  ///
  /// [plannedStart] / [plannedEnd] 是**可选**的当日分钟数（0–1440），默认
  /// `null` 表示「不落时刻」—— 旧调用点的写入结果完全不变。间隔型习惯新建后
  /// 自动进计划时传 540 / 570（09:00–09:30），与时间轴的分钟口径一致。
  Future<String> createHabitRef({
    required String date,
    required String habitId,
    required String title,
    int? plannedStart,
    int? plannedEnd,
  }) {
    if (plannedStart != null || plannedEnd != null) {
      if (plannedStart == null || plannedEnd == null) {
        throw ArgumentError('plannedStart 与 plannedEnd 必须成对给出');
      }
      if (plannedStart < 0 || plannedStart > 1439) {
        throw ArgumentError.value(
          plannedStart,
          'plannedStart',
          '开始时刻必须是 0..1439 的当日分钟数',
        );
      }
      if (plannedEnd <= plannedStart || plannedEnd > 1440) {
        throw ArgumentError.value(
          plannedEnd,
          'plannedEnd',
          '结束时刻必须大于开始时刻且不超过 1440',
        );
      }
    }
    return _insert(
      id: uuidV7(),
      date: date,
      title: title,
      detail: '',
      quadrant: null,
      priorityAbc: null,
      domain: '',
      estMinutes: null,
      sourceType: 'habit',
      sourceId: habitId,
      sourceTodoId: null,
      isHabitRef: 1,
      plannedStart: plannedStart,
      plannedEnd: plannedEnd,
    );
  }

  /// 由循环任务物化出的**带时段**计划条目。
  ///
  /// 与 [create] 的唯一差别是同时写入 `planned_start` / `planned_end`。
  ///
  /// **单位契约**：两个字段都是**当日分钟数（0–1439）**，不是 epoch 毫秒 ——
  /// 与桌面端时间轴（`apps/desktop/lib/src/widgets/timeline/slot_state.dart`
  /// 的 `minuteOfDay`、`timeline_store.dart` 的写入口径）完全一致。
  /// 写成时间戳会让行被网格夹到 1440 后整条丢弃，永远不上时间轴。
  ///
  /// `source_type` 仍取既有值域里的 `manual`
  /// —— 该列的 CHECK 在 v1 已冻结，加第六个取值须重建整表；权威的
  /// 「这条是哪条循环规则生成的」关系记在 `recurring_occurrence.plan_item_id`。
  ///
  /// [originRef] 是 v9 新增的来源标注（可空）：`recurring:<taskId>` /
  /// `learning:<materialId>:<sectionId>`，只影响网格底色，不参与
  /// `source_type` 的五值语义。
  Future<String> createScheduled({
    required String date,
    required String title,
    String detail = '',
    required int plannedStart,
    required int plannedEnd,
    int? estMinutes,
    String? sourceId,
    String sourceType = 'manual',
    String? originRef,
    String? id,
  }) {
    _requireCalendarDate(date);
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', '标题不能为空');
    }
    if (plannedEnd < plannedStart) {
      throw ArgumentError.value(plannedEnd, 'plannedEnd', '结束时刻不能早于开始时刻');
    }
    return _insert(
      id: id ?? uuidV7(),
      date: date,
      title: title.trim(),
      detail: detail,
      quadrant: null,
      priorityAbc: null,
      domain: '',
      estMinutes: estMinutes,
      sourceType: sourceType,
      sourceId: sourceId,
      sourceTodoId: null,
      isHabitRef: 0,
      plannedStart: plannedStart,
      plannedEnd: plannedEnd,
      originRef: originRef,
    );
  }

  /// 学习回填行：`origin_ref = 'learning:<materialId>:<sectionId>'`，直接落成 `done`。
  ///
  /// **幂等**：同一 `(date, originRef)` 已有未删行时**不写第二条**，返回 `null`；
  /// 写入成功返回新行 id。幂等键只有 `origin_ref` 里带的学习维度，
  /// 因此「同一天同一节只回填一次」由库这一层兜住，不依赖界面侧的内存标记
  /// （进程重启后仍然成立）。
  ///
  /// **合并**（B46 裁决 D-46-e）：幂等未命中时，若当天**同一 `materialId`** 的
  /// 既有学习行与本条时段**有交集**，则合并进那一行 —— 窗口取并集
  /// （`planned_start` 取更早、`planned_end` 取更晚，只扩不缩），被并入的
  /// `sectionId` 记进 `result_note`，返回**被扩行**的 id 而不是新 id。
  /// 「同一 `materialId`」= `origin_ref` 的资料段 `learning:<materialId>`
  /// **逐字相等**（不是前缀匹配：资料 id 自身含 `:` 时前缀会跨资料误并，
  /// 见 [_overlappingLearningRow]）。
  /// 交集判据 `oldStart <= newEnd && newStart <= oldEnd`（相邻端点算重叠），
  /// 于是「同一个时间段不会出现两条相同的学习打卡」。
  ///
  /// `title` 传**学习内容标题**（`LearningMaterialData.title`），不追加任何
  /// 「回填」字样 —— 时间轴上它就是一条普通的学习记录。
  ///
  /// `plannedStart` / `plannedEnd` 与 [createScheduled] 同口径（当日分钟数
  /// 0–1439）；`plannedEnd <= plannedStart` 时向后顺延 1 分钟，避免
  /// 零长度时段被网格整条丢弃（见 `gridEntriesOf` 的 `end <= start` 过滤）。
  ///
  /// `source_type` 取 `manual`：该列 CHECK 在 v1 冻结，学习来源的权威标注
  /// 记在 `origin_ref`（v9 新增），不靠 `source_type` 表达。
  Future<String?> createLearningBackfill({
    required String date,
    required String materialId,
    required String sectionId,
    required String title,
    required int plannedStart,
    required int plannedEnd,
  }) async {
    _requireCalendarDate(date);
    if (materialId.trim().isEmpty) {
      throw ArgumentError.value(materialId, 'materialId', '学习内容 id 不能为空');
    }
    if (sectionId.trim().isEmpty) {
      throw ArgumentError.value(sectionId, 'sectionId', '分节 id 不能为空');
    }
    if (title.trim().isEmpty) {
      throw ArgumentError.value(title, 'title', '标题不能为空');
    }
    if (plannedStart < 0 || plannedStart > 1439) {
      throw ArgumentError.value(plannedStart, 'plannedStart', '开始时刻须在 0–1439');
    }
    if (plannedEnd > 1440) {
      throw ArgumentError.value(plannedEnd, 'plannedEnd', '结束时刻须在 0–1440');
    }

    final String originRef = 'learning:$materialId:$sectionId';
    final existing = await (_db.select(_db.planItem)..where(
          (t) => t.date.equals(date) &
              t.originRef.equals(originRef) &
              t.deletedAt.isNull(),
        ))
        .getSingleOrNull();
    if (existing != null) {
      return null;
    }

    final int backfillEnd =
        plannedEnd <= plannedStart ? plannedStart + 1 : plannedEnd;
    final PlanItemData? overlap = await _overlappingLearningRow(
      date: date,
      materialId: materialId,
      start: plannedStart,
      end: backfillEnd,
    );
    final int? overlapStart = overlap?.plannedStart;
    final int? overlapEnd = overlap?.plannedEnd;
    if (overlap != null && overlapStart != null && overlapEnd != null) {
      final int unionStart =
          plannedStart < overlapStart ? plannedStart : overlapStart;
      final int unionEnd = backfillEnd > overlapEnd ? backfillEnd : overlapEnd;
      final String mergedNote = _learningSectionNote(
        existingNote: overlap.resultNote,
        existingSectionId: _sectionIdOfOriginRef(overlap.originRef),
        sectionId: sectionId,
      );
      // 只改窗口与备注：`status` / `done_at` 是既有行已经发生过的事实，
      // 合并不能把完成时刻挪到「此刻」。
      await _patch(
        overlap.id,
        changedFields: <String, Object?>{
          'planned_start': unionStart,
          'planned_end': unionEnd,
          'result_note': mergedNote,
        },
        build: (deviceId, ts, rev) => PlanItemCompanion(
          plannedStart: Value<int>(unionStart),
          plannedEnd: Value<int>(unionEnd),
          resultNote: Value<String>(mergedNote),
          updatedAt: Value<int>(ts),
          originDeviceId: Value<String>(deviceId),
          rev: Value<int>(rev),
        ),
      );
      return overlap.id;
    }

    final String id = uuidV7();
    await _insert(
      id: id,
      date: date,
      title: title.trim(),
      detail: '',
      quadrant: null,
      priorityAbc: null,
      domain: '',
      estMinutes: null,
      sourceType: 'manual',
      sourceId: null,
      sourceTodoId: null,
      isHabitRef: 0,
      plannedStart: plannedStart,
      plannedEnd: backfillEnd,
      originRef: originRef,
    );
    await setStatus(id, PlanStatus.done);
    return id;
  }

  /// 当天同一学习内容里与 `[start, end]` 有交集的未删行（无 ⇒ `null`）。
  ///
  /// 合并键 = `origin_ref` 里的**资料段**（`learning:<materialId>`）**逐字相等**，
  /// **不是前缀匹配**：资料 `a:b` 的行 `learning:a:b:sec-1` 会被资料 `a` 的
  /// 前缀 `learning:a:` 命中 ⇒ 两种学习内容被并成一行（B46 复核缺陷 A）。
  /// 资料段按 [_splitLearningOriginRef] 的口径取（**最后一个** `:` 之前那一段），
  /// 于是 `materialId` 自身含 `:` 时也能与写入端逐字对上。
  /// `planned_start` / `planned_end` 为空的脏行跳过：判不出交集就宁可不合并，
  /// 免得把两条无关记录吞成一条。
  Future<PlanItemData?> _overlappingLearningRow({
    required String date,
    required String materialId,
    required int start,
    required int end,
  }) async {
    final String materialRef = 'learning:$materialId';
    final List<PlanItemData> rows = await (_db.select(_db.planItem)
          ..where(
            (t) =>
                t.date.equals(date) &
                t.originRef.isNotNull() &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($PlanItemTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
            (t) => OrderingTerm(expression: t.id),
          ]))
        .get();
    for (final PlanItemData row in rows) {
      final String? ref = row.originRef;
      final int? rowStart = row.plannedStart;
      final int? rowEnd = row.plannedEnd;
      if (ref == null || rowStart == null || rowEnd == null) {
        continue;
      }
      final (String, String)? parts = _splitLearningOriginRef(ref);
      if (parts == null || parts.$1 != materialRef) {
        continue;
      }
      if (rowStart <= end && start <= rowEnd) {
        return row;
      }
    }
    return null;
  }

  /// 把 `origin_ref`（`learning:<materialId>:<sectionId>`）按**最后一个** `:`
  /// 切成 `(资料段, 分节 id)`；不是学习来源行 ⇒ `null`。
  ///
  /// 口径：最后一个 `:` 就是「资料 / 分节」的分界 —— 与写入端
  /// `'learning:$materialId:$sectionId'` 的拼法对称，于是资料段就是
  /// `'learning:$materialId'` **整一段**（`materialId` 自身含 `:` 也不受影响）。
  /// 既有行与新行用同一口径切开，两边才能逐字对上。
  (String, String)? _splitLearningOriginRef(String? originRef) {
    if (originRef == null || !originRef.startsWith('learning:')) {
      return null;
    }
    final int at = originRef.lastIndexOf(':');
    if (at <= 'learning:'.length) {
      return null;
    }
    return (originRef.substring(0, at), originRef.substring(at + 1));
  }

  /// 从 `origin_ref`（`learning:<materialId>:<sectionId>`）里取回 `sectionId`。
  ///
  /// 与 [_splitLearningOriginRef] 同一口径（最后一个 `:` 之后那一段）。
  String? _sectionIdOfOriginRef(String? originRef) {
    final (String, String)? parts = _splitLearningOriginRef(originRef);
    if (parts == null) {
      return null;
    }
    return parts.$2;
  }

  /// 合并后的 `result_note`：记录这一行覆盖了哪些分节。
  ///
  /// 按 `,` / `，` 切成 token 去重（用户手写的内容原样保留），再用 `', '` 拼回；
  /// 重复并入同一分节不会反复追加，备注不会无限变长。
  String _learningSectionNote({
    required String? existingNote,
    required String? existingSectionId,
    required String sectionId,
  }) {
    final List<String> tokens = <String>[];
    void add(String? raw) {
      if (raw == null) {
        return;
      }
      for (final String part in raw.split(RegExp('[,，]'))) {
        final String token = part.trim();
        if (token.isNotEmpty && !tokens.contains(token)) {
          tokens.add(token);
        }
      }
    }

    add(existingSectionId);
    add(existingNote);
    add(sectionId);
    return tokens.join(', ');
  }

  Future<String> _insert({
    required String id,
    required String date,
    required String title,
    required String detail,
    required String? quadrant,
    required String? priorityAbc,
    required String domain,
    required int? estMinutes,
    required String sourceType,
    required String? sourceId,
    required String? sourceTodoId,
    required int isHabitRef,
    int? plannedStart,
    int? plannedEnd,
    String? originRef,
  }) async {
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'plan_item',
      id: id,
      changedFields: <String, Object?>{'date': date, 'title': title},
      write: () => _db.into(_db.planItem).insert(
        PlanItemCompanion.insert(
          id: id,
          date: date,
          title: title,
          detail: Value(detail),
          sourceType: Value(sourceType),
          sourceId: Value(sourceId),
          sourceTodoId: Value(sourceTodoId),
          quadrant: Value(quadrant),
          priorityAbc: Value(priorityAbc),
          domain: Value(domain),
          estMinutes: Value(estMinutes),
          isHabitRef: Value(isHabitRef),
          plannedStart: Value(plannedStart),
          plannedEnd: Value(plannedEnd),
          originRef: Value(originRef),
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );
    return id;
  }

  /// 设置四象限（传 null 表示取消分级）。
  Future<void> setQuadrant(String id, Quadrant? quadrant) {
    return _patch(
      id,
      changedFields: <String, Object?>{'quadrant': quadrant?.code},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        quadrant: Value(quadrant?.code),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 设置 ABC 优先级（传 null 表示取消分级）。
  ///
  /// 只改 `priority_abc` 一列，**不碰 quadrant** —— 两种分级各自独立存储，
  /// 这是「两种模式互斥且切换无损」的前提。
  Future<void> setPriorityAbc(String id, PriorityAbc? priorityAbc) {
    return _patch(
      id,
      changedFields: <String, Object?>{'priority_abc': priorityAbc?.code},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        priorityAbc: Value(priorityAbc?.code),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 流转状态；置为 `done` 时同时写 `done_at`。
  Future<void> setStatus(String id, PlanStatus status, {String? resultNote}) {
    final ts = nowMillis();
    final done = status == PlanStatus.done;
    return _patch(
      id,
      changedFields: <String, Object?>{
        'status': status.code,
        'result_note': ?resultNote,
      },
      build: (deviceId, at, rev) => PlanItemCompanion(
        status: Value(status.code),
        doneAt: Value(done ? at : null),
        resultNote: resultNote == null ? const Value.absent() : Value(resultNote),
        updatedAt: Value(at),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
      nowOverride: ts,
    );
  }

  /// 回填成果 / 进展（P1-6）。
  Future<void> setResultNote(String id, String note) {
    return _patch(
      id,
      changedFields: <String, Object?>{'result_note': note},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        resultNote: Value(note),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 写入任务内容 / 正文（`plan_item.detail`）。
  ///
  /// 与 [setResultNote] 走同一条 `_patch` 通道：只改 `detail` 一列，
  /// 标题 / 分级 / 起止 / 状态 / 回填内容一律不动。列本身早已存在
  /// （`packages\core_db\lib\src\tables.dart`），这里只是补写入口。
  Future<void> setDetail(String id, String detail) {
    return _patch(
      id,
      changedFields: <String, Object?>{'detail': detail},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        detail: Value(detail),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 改标题（`plan_item.title`）。
  ///
  /// 与 [setDetail] 走同一条 `_patch` 通道：只改 `title` 一列，内容 / 回填 /
  /// 分级 / 起止 / 状态一律不动。列本身早已存在（`packages\core_db\lib\src\tables.dart`），
  /// 这里只是补写入口 —— 不新增 schema、不做迁移。
  ///
  /// **不校验空串 / 长度**：口径与 [setDetail] / [setResultNote] 完全一致，
  /// 仓储层原样写入；「标题能不能空」是界面决策，不在这一层自创规则。
  Future<void> setTitle(String id, String title) {
    return _patch(
      id,
      changedFields: <String, Object?>{'title': title},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        title: Value(title),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// Clears the scheduled start/end minutes of a plan item (both set to NULL).
  ///
  /// Throws [StateError] when [id] does not exist.
  /// No-op (no DB write, no oplog entry) when both columns are already NULL.
  ///
  /// Writes through the same channel as the existing "write null" path
  /// ([setQuadrant] with a null quadrant): both columns are set to NULL inside
  /// [_patch], so the change is recorded in the oplog as a field-level diff and
  /// the sync side can replay it. Nothing else is touched: the row is neither
  /// deleted nor soft-deleted, and no other business column is modified.
  Future<void> clearSchedule(String id) async {
    final PlanItemData? row = await _rowOf(id);
    if (row == null) {
      throw StateError('plan_item $id 不存在');
    }
    // 两列都已为空 ⇒ 这次清除没有任何新信息：不写库、不落 oplog
    // （与 `_rescheduleTodoPlan` 的 `changed.isNotEmpty` 守卫同口径）。
    if (row.plannedStart == null && row.plannedEnd == null) {
      return;
    }
    await _patch(
      id,
      changedFields: <String, Object?>{
        'planned_start': null,
        'planned_end': null,
      },
      build: (deviceId, ts, rev) => PlanItemCompanion(
        plannedStart: const Value<int?>(null),
        plannedEnd: const Value<int?>(null),
        updatedAt: Value<int>(ts),
        originDeviceId: Value<String>(deviceId),
        rev: Value<int>(rev),
      ),
    );
  }

  /// 把习惯回填行「转正」为普通手动条目。
  ///
  /// 转正只改来源字段，条目本身（标题、状态、成果）保持不变。
  Future<void> promote(String id) {
    return _patch(
      id,
      changedFields: <String, Object?>{
        'source_type': 'manual',
        'source_id': null,
        'is_habit_ref': 0,
      },
      build: (deviceId, ts, rev) => PlanItemCompanion(
        sourceType: const Value('manual'),
        sourceId: const Value<String?>(null),
        isHabitRef: const Value(0),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 顺延到另一天（保留原条目，只改 date）。
  Future<void> moveToDate(String id, String date) {
    _requireCalendarDate(date);
    return _patch(
      id,
      changedFields: <String, Object?>{'date': date},
      build: (deviceId, ts, rev) => PlanItemCompanion(
        date: Value(date),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 软删除（写墓碑）。
  ///
  /// 由循环任务物化出来的行会**联动软删**它的 `recurring_occurrence`：
  /// 否则右栏「今日」仍按 occurrence 列条目、网格里却已经没有这一行，
  /// 看起来就像同一条任务被排了两遍（需求 8 的「重复」根因之一）。
  /// 本方法**不碰** habit_checkin / learning_session：要连带撤销回填行的
  /// 来源记录，请用 [softDeleteWithSource]（网格的三条删除通道都走它）。
  Future<void> softDelete(String id) async {
    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'plan_item',
      id: id,
      isDelete: true,
      deletedAt: ts,
      write: () async {
        final row = await _rowOf(id);
        if (row == null) {
          return;
        }
        await (_db.update(_db.planItem)..where((t) => t.id.equals(id))).write(
          PlanItemCompanion(
            deletedAt: Value(ts),
            updatedAt: Value(ts),
            originDeviceId: Value(deviceId),
            rev: Value(row.rev + 1),
          ),
        );
        await _softDeleteOccurrencesOf(id, deviceId: deviceId, ts: ts);
      },
    );
  }

  /// 软删除，并**连带撤销回填行的来源记录**（B48 需求的唯一入口）。
  ///
  /// 为什么必须有它：网格里由「习惯打卡」或「学习回填」产生的行，用户看到的
  /// 只是**一条**记录。删掉它却只写 plan_item 墓碑的话，打卡记录 / 学习进度
  /// 还留在库里 —— 第二天打开习惯页照样显示今天已打卡，学习进度还挂着那条
  /// 「已学」。用户理解的「删除」与库里的状态对不上，就是他报的这个 bug。
  ///
  /// 与 [softDelete] 的分工：那边保持原语义（只动 plan_item + 联动
  /// recurring_occurrence），selftest 与既有测试依赖它；这里在其之上按来源
  /// 追加撤销动作。**同一个事务**内先落墓碑再撤来源 ⇒ 撤来源失败整体回滚，
  /// 不会留下「网格行没了、打卡还在」的半截状态。
  ///
  /// 幂等：行不存在或已是墓碑 ⇒ 立刻返回。既不写第二条 oplog，也不重复撤来源
  /// —— 连按两次 Delete、拖出与确认同时到达都不会出第二条记录。
  ///
  /// 各来源的口径：
  ///   - `source_type = 'habit'`：按 `source_id`（习惯 id）+ 行日期找
  ///     `habit_checkin` 的活行并整条软删（[HabitRepository.deleteCheckinsOf]）；
  ///   - `origin_ref` 以 `learning:` 开头：解析 `materialId` / `sectionId`
  ///     （sectionId 自身可能含冒号，其余整段还原），把该资料**所有**计划在
  ///     当天的这条日程退回 `planned`（[LearningRepository.unmarkSectionDone]）；
  ///   - 其它来源（todo / 循环任务 / 手工）：只删这条 plan_item，不碰别的表。
  Future<void> softDeleteWithSource(String id) async {
    await _db.transaction(() async {
      final PlanItemData? row = await _rowOf(id);
      // 已经是墓碑 ⇒ 这次删除没有新信息。放在事务最前拦下（而不是靠
      // softDelete 内部判空）：softDelete 对墓碑行仍会再写一条 delete oplog。
      if (row == null || row.deletedAt != null) {
        return;
      }
      await softDelete(id);
      await _releaseSourceOf(row);
    });
  }

  /// 撤销 [row] 这条回填行的来源记录（只在该行刚被软删时调用）。
  ///
  /// 认不出来源就什么都不做：手工行、todo 行、循环任务行都没有对应记录，
  /// 强行拿 id 去别的表里找只会误伤别的数据。
  Future<void> _releaseSourceOf(PlanItemData row) async {
    if (row.sourceType == 'habit') {
      final String? habitId = row.sourceId;
      // 有 `source_type` 却没有 `source_id` 的行是历史脏数据，无从定位。
      if (habitId == null) {
        return;
      }
      await HabitRepository(_db, _oplog).deleteCheckinsOf(
        habitId: habitId,
        date: row.date,
      );
      return;
    }
    // 学习回填行的来源编码见 [createLearningBackfill]：
    // `learning:<materialId>:<sectionId>`。手工行 / todo 行的 origin_ref 是
    // 空的或别的编码，直接返回。
    final String? originRef = row.originRef;
    if (originRef == null || !originRef.startsWith('learning:')) {
      return;
    }
    // 只切前两段，第三段起整段拼回去：`section_id` 自己可能带冒号，别把口径
    // 锁死在「id 里没有冒号」上。段数不足 ⇒ 不是本方法造的编码，不动作。
    final List<String> parts = originRef.split(':');
    if (parts.length < 3) {
      return;
    }
    final String materialId = parts[1];
    final String sectionId = parts.sublist(2).join(':');
    if (materialId.isEmpty || sectionId.isEmpty) {
      return;
    }
    await LearningRepository(_db).unmarkSectionDone(
      materialId: materialId,
      sectionId: sectionId,
      day: row.date,
    );
  }

  /// 联动软删指向 [planItemId] 的循环任务实例（与调用方同一事务、同一时间戳）。
  ///
  /// 已经是墓碑的行跳过，避免重复落删除 oplog。
  Future<void> _softDeleteOccurrencesOf(
    String planItemId, {
    required String deviceId,
    required int ts,
  }) async {
    final List<RecurringOccurrenceData> rows =
        await (_db.select(_db.recurringOccurrence)..where(
              (t) => t.planItemId.equals(planItemId) & t.deletedAt.isNull(),
            ))
            .get();
    for (final RecurringOccurrenceData occurrence in rows) {
      await _oplog.writeWithOplog<void>(
        table: TableNames.recurringOccurrence,
        id: occurrence.id,
        isDelete: true,
        deletedAt: ts,
        write: () async {
          await (_db.update(_db.recurringOccurrence)
                ..where((t) => t.id.equals(occurrence.id)))
              .write(
            RecurringOccurrenceCompanion(
              deletedAt: Value(ts),
              updatedAt: Value(ts),
              originDeviceId: Value(deviceId),
              rev: Value(occurrence.rev + 1),
            ),
          );
        },
      );
    }
  }

  Future<PlanItemData?> _rowOf(String id) {
    return (_db.select(_db.planItem)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<void> _patch(
    String id, {
    required Map<String, Object?> changedFields,
    required PlanItemCompanion Function(String deviceId, int ts, int rev) build,
    int? nowOverride,
  }) async {
    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowOverride ?? nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'plan_item',
      id: id,
      changedFields: changedFields,
      write: () async {
        final row = await _rowOf(id);
        if (row == null) {
          throw StateError('plan_item $id 不存在');
        }
        await (_db.update(_db.planItem)..where((t) => t.id.equals(id)))
            .write(build(deviceId, ts, row.rev + 1));
      },
    );
  }
}

/// 一条待办当前**有效计划行**的只读快照（B93 · A2）。
///
/// 「有效」= 未软删 + 未进终态，判定口径见
/// `TodoRepository.findTodoPlan` / `_todoPlanRows`。
final class TodoPlanState {
  /// 创建快照。
  const TodoPlanState({
    required this.planItemId,
    required this.date,
    required this.plannedStart,
    required this.plannedEnd,
    required this.notifyPc,
    required this.notifyMobile,
  });

  /// 有效计划行的 `plan_item.id`。
  final String planItemId;

  /// 该行所在的日历日（`YYYY-MM-DD`）。
  final String date;

  /// 当日分钟数（0–1439）；`null` = 未排时段。
  final int? plannedStart;

  /// 时段结束的当日分钟数；与 [plannedStart] 成对为 `null`。
  final int? plannedEnd;

  /// 该计划条目既有 reminder 行的 PC 通道；无 reminder 行 ⇒ `false`。
  final bool notifyPc;

  /// 该计划条目既有 reminder 行的移动端通道；无 reminder 行 ⇒ `false`。
  final bool notifyMobile;
}

/// 待办池仓储。
///
/// 「从待办池捞进计划」是**引用 + 快照**模型：新建的 `plan_item` 行用
/// `source_type='todo'` + `source_todo_id` 指向待办，同时把待办的
/// `title` / `detail` / `est_minutes` / `quadrant` / `priority_abc`
/// **快照**过去 —— 之后改待办或删除待办都不会回头改写这一天的历史计划。
///
/// 捞取是**原子操作**：建计划行与把待办置为 `done` 在同一个事务里，
/// 任一步失败都不会留下「计划里多了一条、待办却还挂在池子里」的半截状态。
final class TodoRepository {
  /// 创建仓储。
  TodoRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 提醒仓储（B90 起：捞进计划时按需写 reminder）。
  ///
  /// 内部构造而不是构造形参：`TodoRepository(db, oplog)` 的既有调用方
  /// （含测试）一字不改仍然可编译。
  late final ReminderRepository _reminder = ReminderRepository(_db, _oplog);

  /// 列出待办池里**未完成**的待办（`deleted_at IS NULL` 且 `status='open'`）。
  ///
  /// 按 `created_at` 升序（再按 id 破平局，保证顺序稳定）—— 池子里的老条目
  /// 排在上面，符合「先清旧的」的使用习惯。
  Future<List<Todo>> listOpen() async {
    final rows = await (_db.select(_db.todo)
          ..where(
            (t) => t.status.equals(TodoStatus.open.code) & t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($TodoTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
            (t) => OrderingTerm(expression: t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 列出待办池里的**全部**待办（`status IN ('open','done')` 且未删除）。
  ///
  /// 与 [listOpen] 的唯一差别是把已完成的条目也带出来：列表页要给「完成」
  /// 列画出 `✅`，就必须看得见那些已经勾掉的行，否则勾完立刻消失、
  /// 用户无法确认自己点中的是哪一条。
  ///
  /// 排序与 [listOpen] 逐字相同（`created_at, id` 升序）—— 两个查询共用同一
  /// 口径，页面换数据源不会让行序跳动。`cancelled` / `archived` 不出现：
  /// 它们不是「待办池里的活」，勾选与否都不该渲染。
  Future<List<Todo>> listWithDone() async {
    final rows = await (_db.select(_db.todo)
          ..where(
            (t) =>
                t.status
                    .isIn(<String>[
                      TodoStatus.open.code,
                      TodoStatus.done.code,
                    ]) &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($TodoTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
            (t) => OrderingTerm(expression: t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 在待办池里新建一条待办，返回新的 `todo.id`。
  ///
  /// 字段口径照抄 `todo` 表 schema：只有 [title] 必填，其余参数留 `null`
  /// 表示「未填」（列存 NULL，与数据库语义一致，不写空串占位）。
  ///
  /// 写入走 `OplogWriter`（`uuidV7()` + `nowMillis()` + 本机 `deviceId`），
  /// 与 [pullToPlan] 同一套规矩 —— 裸 `db.execute` 会让同步侧看不到这条记录。
  ///
  /// 标题去空白后为空时抛 [ArgumentError]，**不留下任何写入**。
  ///
  /// [status] 留 `null` 表示「按默认 `open`」—— 默认值必须在函数体内取，
  /// 因为 `TodoStatus.open.code` 不是编译期常量，不能写进形参默认值。
  Future<String> create({
    required String title,
    String detail = '',
    int? estMinutes,
    String? dueDate,
    String? projectId,
    String? quadrant,
    String? priorityAbc,
    String? status,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', '待办标题不能为空');
    }
    if (dueDate != null) {
      _requireCalendarDate(dueDate, 'dueDate');
    }
    final resolvedStatus = status ?? TodoStatus.open.code;

    final id = uuidV7();
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();

    await _oplog.writeWithOplog<void>(
      table: 'todo',
      id: id,
      changedFields: <String, Object?>{
        'title': trimmed,
        'status': resolvedStatus,
      },
      write: () => _db
          .into(_db.todo)
          .insert(
            TodoCompanion.insert(
              id: id,
              title: trimmed,
              detail: Value(detail),
              estMinutes: Value(estMinutes),
              dueDate: Value(dueDate),
              projectId: Value(projectId),
              quadrant: Value(quadrant),
              priorityAbc: Value(priorityAbc),
              status: Value(resolvedStatus),
              createdAt: ts,
              updatedAt: ts,
              originDeviceId: deviceId,
            ),
          ),
    );

    return id;
  }

  /// 改标题（`todo.title`），落库值取去空白后的结果。
  ///
  /// 与 [create] 同口径：空串 / 全空白抛 [ArgumentError]，不留下任何写入；
  /// 正常值一律 `trim()` 后落库。
  ///
  /// 走 [_patch] 的唯一通道 —— 只改 `title` 一列，`detail` / `quadrant` /
  /// `due_date` / `status` / 完成标记 / 墓碑一律不动，同步侧看到的也只是
  /// 一列 `title` 的变更。
  ///
  /// 幂等：标题已经是目标值时直接返回，**不写第二笔** oplog、不动
  /// `updated_at` / `rev`（与 [markDone] 的幂等口径一致）。
  ///
  /// 错误约定与 [markDone] 一致（`StateError`）：id 不存在、已软删时抛出，
  /// 且**不留下任何写入**。
  Future<void> setTitle(String todoId, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', '待办标题不能为空');
    }
    await _patch(
      todoId,
      changedFields: <String, Object?>{'title': trimmed},
      isNoop: (row) => row.title == trimmed,
      build: (deviceId, ts, rev) => TodoCompanion(
        title: Value(trimmed),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 改四象限（`todo.quadrant`）。
  ///
  /// 表里**没有** important / urgent 冗余列：重要 / 紧急只是 [Quadrant] 的
  /// 派生属性（`isImportant` / `isUrgent`），所以只写 `quadrant` 一列就够，
  /// 不存在「两处列不一致」的问题。落库值取 [Quadrant.code]，`Q1`–`Q4`
  /// 与表的 `todo_quadrant_check` 约束一致。
  ///
  /// 幂等与错误约定同 [setTitle]。
  Future<void> setQuadrant(String todoId, Quadrant quadrant) async {
    final code = quadrant.code;
    await _patch(
      todoId,
      changedFields: <String, Object?>{'quadrant': code},
      isNoop: (row) => row.quadrant == code,
      build: (deviceId, ts, rev) => TodoCompanion(
        quadrant: Value<String?>(code),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 改到期时间（`todo.due_date`，纯日期 `YYYY-MM-DD`）。
  ///
  /// [dueDate] 传 `null` 表示**清除**到期时间：列置 SQL NULL，不写空串 ——
  /// 表里 `due_date` 可空，空串会让「没设到期」与「设了个空日期」两义混淆。
  ///
  /// 非 null 时先过 [_requireCalendarDate]，与 [create] 同口径；非法日期抛
  /// [ArgumentError] 且不留下任何写入。写入值不做本地化 / 格式改写。
  ///
  /// 幂等与错误约定同 [setTitle]。
  Future<void> setDueDate(String todoId, String? dueDate) async {
    if (dueDate != null) {
      _requireCalendarDate(dueDate, 'dueDate');
    }
    await _patch(
      todoId,
      changedFields: <String, Object?>{'due_date': dueDate},
      isNoop: (row) => row.dueDate == dueDate,
      build: (deviceId, ts, rev) => TodoCompanion(
        dueDate: Value<String?>(dueDate),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 把待办 [todoId] 勾成**已完成**：`status='done'` + `completed_at=<now>`。
  ///
  /// 只写 `todo` 表自己的两列 —— **不碰** `plan_item`（也不碰
  /// `plan_item.done_at`）。待办池里的勾选说的是「这件事本身做完了」，
  /// 与某一天计划行里那条快照的完成状态是两份独立事实：把池子里的勾选
  /// 传播到计划行，等于替用户确认了某一天的具体执行，属于越权。
  ///
  /// 反向操作是 [markUndone]（B40 诉求 2）：勾错了点 ✅ 撤回，不必重建一条。
  ///
  /// 幂等：已经是 `done` 的待办直接返回，**不写第二笔** —— `completed_at`
  /// 永远保留首次勾选的时间，重复点击不会把它改晚。
  ///
  /// 错误约定与 [pullToPlan] 一致（`StateError`）：id 不存在、已软删、
  /// 或被取消/归档时抛出，且**不留下任何写入**。
  Future<void> markDone(String todoId) async {
    final row = await _rowOf(todoId);
    if (row == null) {
      throw StateError('todo $todoId 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('todo $todoId 已删除，不能标记完成');
    }
    if (row.status == TodoStatus.done.code) {
      return;
    }
    if (row.status != TodoStatus.open.code) {
      throw StateError(
        'todo $todoId 状态是 ${row.status}，只有 open 才能标记完成',
      );
    }

    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'todo',
      id: row.id,
      changedFields: <String, Object?>{
        'status': TodoStatus.done.code,
        'completed_at': ts,
      },
      write: () => (_db.update(_db.todo)..where((t) => t.id.equals(row.id)))
          .write(
            TodoCompanion(
              status: Value(TodoStatus.done.code),
              completedAt: Value(ts),
              updatedAt: Value(ts),
            ),
          ),
    );
  }

  /// 把待办 [todoId] **取消完成**：`status='open'` + `completed_at=NULL`。
  ///
  /// [markDone] 的反操作（B40 诉求 2）：勾错了点 ✅ 撤回，不必重建一条，
  /// `created_at` / `quadrant` / 已排期的计划行全部原地保留。
  ///
  /// 与 [markDone] 对称：只写 `todo` 表自己的两列 —— **不碰** `plan_item`。
  /// 取消完成说的是「这件事又回到待办池」，不是「某一天的计划行没做过」。
  ///
  /// 幂等：已经是 `open` 的待办直接返回，**不写第二笔** —— 连点 ✅ 不会
  /// 产生多余的 oplog 条目。
  ///
  /// 错误约定与 [markDone] 一致（`StateError`）：id 不存在、已软删、
  /// 或状态既不是 done 也不是 open（被取消/归档）时抛出，且**不留下任何写入**。
  Future<void> markUndone(String todoId) async {
    final row = await _rowOf(todoId);
    if (row == null) {
      throw StateError('todo $todoId 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('todo $todoId 已删除，不能取消完成');
    }
    if (row.status == TodoStatus.open.code) {
      return;
    }
    if (row.status != TodoStatus.done.code) {
      throw StateError(
        'todo $todoId 状态是 ${row.status}，只有 done 才能取消完成',
      );
    }

    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'todo',
      id: row.id,
      changedFields: <String, Object?>{
        'status': TodoStatus.open.code,
        'completed_at': null,
      },
      write: () => (_db.update(_db.todo)..where((t) => t.id.equals(row.id)))
          .write(
            TodoCompanion(
              status: Value(TodoStatus.open.code),
              completedAt: const Value<int?>(null),
              updatedAt: Value(ts),
            ),
          ),
    );
  }

  /// 软删除待办 [todoId]：写 `deleted_at` 墓碑，**绝不物理删除**。
  ///
  /// 三件事一起做（照 `PlanItemRepository.softDelete` 的先例）：`deleted_at`
  /// 墓碑、`rev + 1`、oplog 记一笔 `op=delete`。行本体留在库里，同步侧才
  /// 能把「删除」这个事实带到其它设备；物理删会让对端永远看不到这次删除。
  ///
  /// **不级联** `plan_item`：已经捞进计划的那些行是另一份独立快照，
  /// 删待办不该连带抹掉用户在某个具体日子里的安排（B40 C12）。
  ///
  /// 错误约定与 [markDone] 一致（`StateError`）：id 不存在或已经软删时抛出，
  /// 且**不留下任何写入**（不落第二笔删除 oplog，也不动 `rev`）。
  Future<void> softDelete(String todoId) async {
    final row = await _rowOf(todoId);
    if (row == null) {
      throw StateError('todo $todoId 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('todo $todoId 已删除');
    }

    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'todo',
      id: row.id,
      isDelete: true,
      deletedAt: ts,
      write: () => (_db.update(_db.todo)..where((t) => t.id.equals(row.id)))
          .write(
            TodoCompanion(
              deletedAt: Value(ts),
              updatedAt: Value(ts),
              originDeviceId: Value(deviceId),
              rev: Value(row.rev + 1),
            ),
          ),
    );
  }

  /// 把待办 [todoId] 捞进 [date] 当天的计划，返回**新建的 `plan_item` id**。
  ///
  /// 写入的列：
  /// - 引用：`source_type='todo'`、`source_todo_id=<todo.id>`、
  ///   `source_id=<todo.id>`（`source_id` 就是 `source_todo_id`，不另起一套指针）；
  /// - 快照：`title` / `detail` / `est_minutes` / `quadrant` / `priority_abc`；
  /// - 其余按 `PlanItem` 默认：`domain=''`、`status='pending'`、`is_habit_ref=0`。
  ///
  /// **不碰待办本体的完成状态**：`docs/schema_v1.sql` 的 todo 表注释定死了
  /// 「「添加到今日计划」= 在 plan_item 建行 + 写 source_todo_id + 拷 title 快照，
  /// **不复制状态**」，`todo.completed_at` 只在待办本体被勾完成时写。
  /// 早先这里顺带把 todo 置 `done`，导致待办池（`listOpen()` 只查 `status='open'`）
  /// 捞进计划后整条消失。
  ///
  /// 错误约定与 `PlanItemRepository` 一致（`StateError`）：待办不存在、已软删、
  /// 或状态不是 `open` 时抛出，且**不留下任何写入**。
  ///
  /// B93 起这是**幂等改期**语义（A1）：两通道形参改成了三态 —— `null` =
  /// 保持该计划条目既有 reminder 行的通道值，`false` = 显式关闭，
  /// `true` = 打开。既有 `pullToPlan(todoId, date)` 调用仍可编译。
  ///
  /// 时刻与提醒：
  /// - [plannedStart]：当日分钟数（0–1439，与 `plan_item.planned_start` 同口径）。
  ///   **建行**时留 `null` ⇒ 不排时刻、**且不写任何 reminder**（对齐 D-2
  ///   「时刻留空 ⇒ 不写 reminder」）；**改期**时留 `null` ⇒ 保留既有
  ///   `planned_start` / `planned_end` 不动（不静默抹掉用户已设的时刻，
  ///   「清空时刻」由计划条目编辑对话框负责）。
  /// - [notifyPc] / [notifyMobile]：建行时 `null` 等价于 `false`（与 `Reminder`
  ///   实体默认一致）；改期时 `null` 沿用既有 reminder 行的通道值。
  Future<String> pullToPlan(
    String todoId,
    String date, {
    int? plannedStart,
    bool? notifyPc,
    bool? notifyMobile,
  }) async {
    _requireCalendarDate(date);
    if (plannedStart != null && (plannedStart < 0 || plannedStart > 1439)) {
      throw ArgumentError.value(
        plannedStart,
        'plannedStart',
        '计划时刻必须在 0..1439（一天中的第几分钟）',
      );
    }
    final row = await _rowOf(todoId);
    if (row == null) {
      throw StateError('todo $todoId 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('todo $todoId 已删除，不能再捞进计划');
    }
    if (row.status != TodoStatus.open.code) {
      throw StateError('todo $todoId 状态是 ${row.status}，只有 open 才能捞进计划');
    }
    // B93 · A1：一条待办最多一条**有效**计划行。已经有 ⇒ 改期（幂等，不新建
    // 行）；没有 ⇒ 才走下面的建行逻辑。历史脏数据可能有多条有效行（旧守卫只
    // 查同一天），取 `updated_at` 最大的那条操作，其余**不动、不删**（R4）。
    final List<PlanItemData> existing = await _todoPlanRows(row.id);
    if (existing.isNotEmpty) {
      return _rescheduleTodoPlan(
        existing.first,
        date,
        plannedStart: plannedStart,
        notifyPc: notifyPc,
        notifyMobile: notifyMobile,
      );
    }

    final planItemId = uuidV7();
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    // `planned_end` 沿用「开始 + 预估时长」：估时为 null 时退化成等长时段，
    // 不造负数区间（`createScheduled` 的 `plannedEnd < plannedStart` 校验同理）。
    final int? plannedEnd =
        plannedStart == null ? null : plannedStart + (row.estMinutes ?? 0);
    final int? remindAt = plannedStart == null
        ? null
        : remindAtMillis(date: date, startMinute: plannedStart);

    await _db.transaction(() async {
      // `planned_start` / `planned_end` 只在调用方带了时刻时才进 changedFields
      // —— 同步侧只该看到真正的业务变更。
      final Map<String, Object?> changed = <String, Object?>{
        'date': date,
        'title': row.title,
        'source_type': PlanSourceType.todo.code,
        'source_todo_id': row.id,
      };
      if (plannedStart != null) {
        changed['planned_start'] = plannedStart;
        changed['planned_end'] = plannedEnd;
      }
      await _oplog.writeWithOplog<void>(
        table: 'plan_item',
        id: planItemId,
        changedFields: changed,
        write: () => _db.into(_db.planItem).insert(
          PlanItemCompanion.insert(
            id: planItemId,
            date: date,
            title: row.title,
            detail: Value(row.detail),
            sourceType: Value(PlanSourceType.todo.code),
            sourceId: Value<String?>(row.id),
            sourceTodoId: Value<String?>(row.id),
            quadrant: Value(row.quadrant),
            priorityAbc: Value(row.priorityAbc),
            domain: const Value(''),
            estMinutes: Value(row.estMinutes),
            isHabitRef: const Value(0),
            plannedStart: Value(plannedStart),
            plannedEnd: Value(plannedEnd),
            createdAt: ts,
            updatedAt: ts,
            originDeviceId: deviceId,
          ),
        ),
      );

      // 只有「填了时刻」才写提醒（D-2）：两个通道都关时
      // `upsertForPlanItem` 自己就是「无既有行 ⇒ 不写」，这里不必再判一遍。
      if (remindAt != null) {
        await _reminder.upsertForPlanItem(
          planItemId: planItemId,
          remindAt: remindAt,
          notifyPc: notifyPc ?? false,
          notifyMobile: notifyMobile ?? false,
        );
      }
    });

    return planItemId;
  }

  /// 该待办当前的有效计划行状态；无有效行 ⇒ 返回 `null`（B93 · A2）。
  ///
  /// 只读：不写库、不落 oplog。有效行判定见 [_todoPlanRows]；提醒通道取自该
  /// 计划条目既有 reminder 行的 `notify_pc` / `notify_mobile`，没有行就是
  /// `false` / `false`。
  Future<TodoPlanState?> findTodoPlan(String todoId) async {
    final List<PlanItemData> rows = await _todoPlanRows(todoId);
    if (rows.isEmpty) {
      return null;
    }
    final PlanItemData target = rows.first;
    final ({bool pc, bool mobile}) channels = await _reminderChannelsOf(
      target.id,
    );
    return TodoPlanState(
      planItemId: target.id,
      date: target.date,
      plannedStart: target.plannedStart,
      plannedEnd: target.plannedEnd,
      notifyPc: channels.pc,
      notifyMobile: channels.mobile,
    );
  }

  /// 该待办的全部**有效计划行**，`updated_at` 最大者排第一。
  ///
  /// 有效行判定（B93 · A1.3）：
  /// - `source_todo_id = todoId` 且 `source_type = 'todo'`；
  /// - `deleted_at IS NULL`（软删的不算）；
  /// - `status NOT IN ('done','cancelled')` —— 终态集合取自 `plan_item` 的
  ///   `plan_item_status_check CHECK (status IN ('pending','done','cancelled','deferred'))`
  ///   （`packages/core_db/lib/src/tables.dart`）。`deferred` 只是「顺延到别的
  ///   日子」，仍算有效行，不能当完成态排除。
  Future<List<PlanItemData>> _todoPlanRows(String todoId) {
    return (_db.select(_db.planItem)
          ..where(
            (t) =>
                t.sourceType.equals(PlanSourceType.todo.code) &
                t.sourceTodoId.equals(todoId) &
                t.deletedAt.isNull() &
                t.status.isNotIn(<String>[
                  PlanStatus.done.code,
                  PlanStatus.cancelled.code,
                ]),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.updatedAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();
  }

  /// 把已有的有效计划行改期 / 改时刻（B93 · A1.5）。
  ///
  /// `changedFields` 只装**真正变化**的业务字段（`date` / `planned_start` /
  /// `planned_end`）：同一天、同一时刻重复点击时既不动时间戳也不落 oplog，
  /// 同步侧不会收到一堆空变更。提醒仍在同一事务里按最终生效时刻重写。
  Future<String> _rescheduleTodoPlan(
    PlanItemData target,
    String date, {
    required int? plannedStart,
    required bool? notifyPc,
    required bool? notifyMobile,
  }) async {
    // 生效时刻 = 改期后该行的 `planned_start`：不传时刻就沿用既有的。
    final int? effectiveStart = plannedStart ?? target.plannedStart;
    final int? nextEnd = plannedStart == null
        ? target.plannedEnd
        : plannedStart + (target.estMinutes ?? 0);
    final int? remindAt = effectiveStart == null
        ? null
        : remindAtMillis(date: date, startMinute: effectiveStart);
    final ({bool pc, bool mobile}) channels = await _reminderChannelsOf(
      target.id,
      fallbackPc: notifyPc,
      fallbackMobile: notifyMobile,
    );

    final Map<String, Object?> changed = <String, Object?>{};
    if (target.date != date) {
      changed['date'] = date;
    }
    if (plannedStart != null && target.plannedStart != plannedStart) {
      changed['planned_start'] = plannedStart;
    }
    if (plannedStart != null && target.plannedEnd != nextEnd) {
      changed['planned_end'] = nextEnd;
    }

    await _db.transaction(() async {
      if (changed.isNotEmpty) {
        final int ts = nowMillis();
        final String deviceId = await _oplog.resolveDeviceId();
        await _oplog.writeWithOplog<void>(
          table: 'plan_item',
          id: target.id,
          changedFields: changed,
          write: () =>
              (_db.update(_db.planItem)..where((t) => t.id.equals(target.id)))
                  .write(
            PlanItemCompanion(
              date: changed.containsKey('date')
                  ? Value<String>(date)
                  : const Value<String>.absent(),
              plannedStart: changed.containsKey('planned_start')
                  ? Value<int?>(plannedStart)
                  : const Value<int?>.absent(),
              plannedEnd: changed.containsKey('planned_end')
                  ? Value<int?>(nextEnd)
                  : const Value<int?>.absent(),
              updatedAt: Value<int>(ts),
              originDeviceId: Value<String>(deviceId),
              rev: Value<int>(target.rev + 1),
            ),
          ),
        );
      }

      // 时刻为空的条目没有任何 reminder 可言（与建行口径一致）：不写、也不删。
      if (remindAt != null) {
        await _reminder.upsertForPlanItem(
          planItemId: target.id,
          remindAt: remindAt,
          notifyPc: channels.pc,
          notifyMobile: channels.mobile,
        );
      }
    });

    return target.id;
  }

  /// 取该计划条目既有 reminder 行的通道值；显式传了就用传入值（三态语义）。
  Future<({bool pc, bool mobile})> _reminderChannelsOf(
    String planItemId, {
    bool? fallbackPc,
    bool? fallbackMobile,
  }) async {
    if (fallbackPc != null && fallbackMobile != null) {
      return (pc: fallbackPc, mobile: fallbackMobile);
    }
    final List<domain.Reminder> rows = await _reminder.listForTarget(
      domain.ReminderTargetType.planItem,
      planItemId,
    );
    // 同一 plan_item 理论上只有一条活动 reminder（`upsertForPlanItem` 也全库
    // 只取最早一条更新）；多余的行只可能是历史脏数据，取首条即那条。
    final domain.Reminder? existing = rows.isEmpty ? null : rows.first;
    return (
      pc: fallbackPc ?? existing?.notifyPc ?? false,
      mobile: fallbackMobile ?? existing?.notifyMobile ?? false,
    );
  }

  /// 读一行待办（**包含墓碑**，用于区分「不存在」与「已删除」）。
  Future<TodoData?> _rowOf(String id) {
    return (_db.select(_db.todo)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  /// 字段级更新的公共通道（口径照 `PlanItemRepository._patch`）。
  ///
  /// 只改 [changedFields] 里列出的业务列，另外统一补写 `updated_at` /
  /// `origin_device_id` / `rev + 1`；`changedFields` 不掺时间戳，同步侧只会
  /// 看到真正的业务变更。
  ///
  /// 顺序是「先读行判前置条件 → 再判幂等 → 最后进事务」：id 不存在或已软删
  /// 抛 [StateError]；[isNoop] 命中直接返回，不落 oplog、不动时间戳 / `rev`。
  /// 主表写入与 oplog 记账由 `writeWithOplog` 包在同一个事务里，`write` 抛错
  /// 即整条回滚，不留半写状态。
  Future<void> _patch(
    String id, {
    required Map<String, Object?> changedFields,
    required TodoCompanion Function(String deviceId, int ts, int rev) build,
    bool Function(TodoData row)? isNoop,
  }) async {
    final row = await _rowOf(id);
    if (row == null) {
      throw StateError('todo $id 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('todo $id 已删除，不能就地修改');
    }
    if (isNoop != null && isNoop(row)) {
      return;
    }

    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'todo',
      id: id,
      changedFields: changedFields,
      write: () => (_db.update(_db.todo)..where((t) => t.id.equals(id)))
          .write(build(deviceId, ts, row.rev + 1)),
    );
  }

  /// drift 数据行 → 领域实体。
  ///
  /// 无法识别的枚举值按「解析层不崩溃」的约定回落（`quadrant` / `priorityAbc`
  /// 回落 null，`status` 回落 open），与 `enums.dart` 的 `fromCode` 一致。
  Todo _toEntity(TodoData row) {
    return Todo(
      id: row.id,
      title: row.title,
      detail: row.detail,
      estMinutes: row.estMinutes,
      dueDate: row.dueDate,
      projectId: row.projectId,
      quadrant: Quadrant.fromCode(row.quadrant),
      priorityAbc: PriorityAbc.fromCode(row.priorityAbc),
      status: TodoStatus.fromCode(row.status) ?? TodoStatus.open,
      completedAt: row.completedAt,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
      originDeviceId: row.originDeviceId,
      rev: row.rev,
    );
  }
}

/// 习惯与打卡仓储。
final class HabitRepository {
  /// 创建仓储。
  HabitRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 列出未归档的习惯。
  Future<List<HabitData>> listActive() {
    return (_db.select(_db.habit)
          ..where((t) => t.archived.equals(0) & t.deletedAt.isNull())
          ..orderBy(<OrderingTerm Function($HabitTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .get();
  }

  /// 列出所有未删除的习惯（**含已归档**），供导出按 `habit_id` 取名称。
  ///
  /// 与 [listActive] 的差别：打卡记录可能挂在已归档的习惯上，
  /// 导出时若只取活跃习惯，这类打卡就只剩一个裸 `habit_id`。
  Future<List<HabitData>> listAllForLookup() {
    return (_db.select(_db.habit)
          ..where((t) => t.deletedAt.isNull()))
        .get();
  }

  /// 列出某天应当出现的习惯（按排程过滤）。
  Future<List<HabitData>> listScheduledFor(String date) async {
    _requireCalendarDate(date);
    final all = await listActive();
    return all
        .where((h) => isScheduledFor(h, date) && h.startDate.compareTo(date) <= 0)
        .toList(growable: false);
  }

  /// 列出日期区间内的习惯打卡记录（含两端，按日期 + 创建时间升序）。
  Future<List<HabitCheckinData>> listCheckinsRange(
    String startDate,
    String endDate,
  ) {
    _requireCalendarDate(startDate, 'startDate');
    _requireCalendarDate(endDate, 'endDate');
    return (_db.select(_db.habitCheckin)
          ..where(
            (t) =>
                t.date.isBetweenValues(startDate, endDate) &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($HabitCheckinTable)>[
            (t) => OrderingTerm(expression: t.date),
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .get();
  }

  /// 最早的习惯打卡日期（`habit_checkin` 口径）。
  ///
  /// 这是「第一次填写内容的日期」的**兜底来源**（B104 派工书 §4.2）：库里
  /// 一条手填计划项都没有、但打过卡时，用打卡日期当启用日期。
  ///
  /// 口径 = `MIN(habit_checkin.date)`，排除软删行。没有打卡时返回 `null`。
  Future<String?> earliestCheckinDate() async {
    final List<TypedResult> rows = await (_db.selectOnly(_db.habitCheckin)
          ..addColumns(<Expression<Object>>[_db.habitCheckin.date])
          ..where(_db.habitCheckin.deletedAt.isNull())
          ..orderBy(<OrderingTerm>[
            OrderingTerm(expression: _db.habitCheckin.date),
          ])
          ..limit(1))
        .get();
    if (rows.isEmpty) {
      return null;
    }
    return rows.first.read(_db.habitCheckin.date);
  }

  /// 自动进计划的默认窗口长度（含起始日）：未来 14 天。
  static const int autoPlanHorizonDays = 14;

  /// 自动进计划的默认开始时刻：09:00 的当日分钟数。
  static const int autoPlanStartMinute = 540;

  /// 自动进计划的默认结束时刻：09:30 的当日分钟数。
  static const int autoPlanEndMinute = 570;

  /// 判断习惯是否在 [date] 有排程。
  ///
  /// `weekdays` 列存 '1,3,5'（1=周一 … 7=周日，与 `DateTime.weekday` 同口径）。
  /// 四个分支的判定口径：
  ///
  /// - `weekdays`：只按星期匹配，忽略 `weekly_n`；
  /// - `weekly_n` + `weekdays` 为空：**存量**语义「每周 N 次、没有固定日」，
  ///   每天都命中，由用户自己挑日子（行为与扩展前完全一致）；
  /// - `weekly_n` + `weekdays` 非空：每隔 `weekly_n` 周的这些星期命中，
  ///   周基准是 `start_date` 所在周的**周一**；`weekly_n` 为空或为 1 时等价于每周；
  /// - `daily`（或缺省）：`weekly_n` 为空或为 1 时每天命中（存量语义），
  ///   `weekly_n = N ≥ 2` 时以 `start_date` 为第 0 天，天数差能被 N 整除即命中。
  ///
  /// 日期非法时返回 false（沿用「解析层不崩溃」的约定）。
  static bool isScheduledFor(HabitData habit, String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return false;
    }
    switch (habit.scheduleType) {
      case 'weekdays':
        return domain.Habit.parseWeekdays(habit.weekdays).contains(
          parsed.weekday,
        );
      case 'weekly_n':
        final Set<int> days = domain.Habit.parseWeekdays(habit.weekdays);
        if (days.isEmpty) {
          // 存量：每周 N 次没有固定日 ⇒ 每天出现。
          return true;
        }
        if (!days.contains(parsed.weekday)) {
          return false;
        }
        return _everyNWeeksMatch(habit, parsed);
      case 'daily':
      default:
        return _everyNDaysMatch(habit, parsed);
    }
  }

  /// 是否为「按间隔重复」的排程（新建后应当自动进入日计划）。
  ///
  /// - 每隔 N 天：`schedule_type='daily'` 且 `weekly_n = N ≥ 2`；
  /// - 每隔 N 周：`schedule_type='weekly_n'` 且 `weekly_n` 非空、`weekdays` 非空。
  ///
  /// 「每天」与「每周指定几天」不含间隔，不触发自动排计划 —— 它们本来就
  /// 每天/每周固定出现，交给习惯速览即可。
  static bool isIntervalSchedule(HabitData habit) {
    final int? every = habit.weeklyN;
    if (every == null || every < 1) {
      return false;
    }
    switch (habit.scheduleType) {
      case 'weekly_n':
        return domain.Habit.parseWeekdays(habit.weekdays).isNotEmpty;
      case 'daily':
      default:
        return every >= 2;
    }
  }

  /// 为**间隔型**习惯补齐 [fromDate] 起 [days] 天内每个命中日的计划条目。
  ///
  /// 幂等：`plan_item` 没有 `(source_id, date)` 唯一约束，所以生成前先按
  /// `date` + `source_type='habit'` + `source_id` + `deleted_at IS NULL` 查一遍，
  /// 已存在就跳过 —— 重复调用只返回空列表，不会写出重复条目。
  ///
  /// 非间隔型排程（见 [isIntervalSchedule]）、已归档习惯、起始日之前的日期
  /// 都不会生成任何行。返回本次**新写入**的 plan_item id（按日期升序）。
  Future<List<String>> materializeUpcoming({
    required String habitId,
    required String fromDate,
    int days = autoPlanHorizonDays,
    int plannedStart = autoPlanStartMinute,
    int plannedEnd = autoPlanEndMinute,
  }) async {
    _requireCalendarDate(fromDate, 'fromDate');
    if (days <= 0) {
      return const <String>[];
    }
    final HabitData? habit = await (_db.select(_db.habit)
          ..where((t) => t.id.equals(habitId) & t.deletedAt.isNull()))
        .getSingleOrNull();
    if (habit == null) {
      throw StateError('习惯不存在或已删除：$habitId');
    }
    if (habit.archived != 0 || !isIntervalSchedule(habit)) {
      return const <String>[];
    }
    final PlanItemRepository planItems = PlanItemRepository(_db, _oplog);
    final List<String> created = <String>[];
    for (var offset = 0; offset < days; offset++) {
      final String date = shiftIsoDate(fromDate, offset);
      if (habit.startDate.compareTo(date) > 0) {
        continue;
      }
      if (!isScheduledFor(habit, date)) {
        continue;
      }
      if (await _hasHabitPlanItem(habitId, date)) {
        continue;
      }
      created.add(
        await planItems.createHabitRef(
          date: date,
          habitId: habitId,
          title: habit.name,
          plannedStart: plannedStart,
          plannedEnd: plannedEnd,
        ),
      );
    }
    return List<String>.unmodifiable(created);
  }

  /// 两个日历日相差的整数天数（[to] − [from]，[to] 在后为正）。
  ///
  /// 任一日期非法时返回 null。按 UTC 日差计算，规避夏令时让本地 `DateTime`
  /// 相差 23/25 小时、`inDays` 少算一天的坑。
  static int? daysBetween(String from, String to) {
    final DateTime? start = parseIsoDate(from);
    final DateTime? end = parseIsoDate(to);
    if (start == null || end == null) {
      return null;
    }
    return DateTime.utc(end.year, end.month, end.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
  }

  /// [date] 所在周的周一（周一为一周之始，与 `DateTime.weekday` 的 1..7 一致）。
  ///
  /// 日期非法时原样返回（解析层不崩溃）。
  static String mondayOf(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return date;
    }
    return isoDate(
      DateTime(parsed.year, parsed.month, parsed.day - (parsed.weekday - 1)),
    );
  }

  /// 两个日历日相差的整周数（以各自所在周的周一为基准，向下取整）。
  ///
  /// 任一日期非法时返回 null。「每隔 N 周」的周基准就是 [mondayOf]。
  static int? weeksBetween(String from, String to) {
    final int? days = daysBetween(mondayOf(from), mondayOf(to));
    if (days == null) {
      return null;
    }
    return (days / 7).floor();
  }

  /// 某天是否已经存在该习惯生成的计划条目（幂等查询）。
  Future<bool> _hasHabitPlanItem(String habitId, String date) async {
    final rows = await (_db.select(_db.planItem)
          ..where(
            (t) =>
                t.date.equals(date) &
                t.sourceType.equals('habit') &
                t.sourceId.equals(habitId) &
                t.deletedAt.isNull(),
          )
          ..limit(1))
        .get();
    return rows.isNotEmpty;
  }

  /// 「每隔 N 天」判定：以 `start_date` 为第 0 天，天数差能被 N 整除即命中。
  static bool _everyNDaysMatch(HabitData habit, DateTime date) {
    final int? every = habit.weeklyN;
    if (every == null || every <= 1) {
      return true;
    }
    final int? gap = daysBetween(habit.startDate, isoDate(date));
    if (gap == null || gap < 0) {
      return false;
    }
    return gap % every == 0;
  }

  /// 「每隔 N 周」判定：以 `start_date` 所在周的周一为第 0 周。
  static bool _everyNWeeksMatch(HabitData habit, DateTime date) {
    final int? every = habit.weeklyN;
    if (every == null || every <= 1) {
      return true;
    }
    final int? weeks = weeksBetween(habit.startDate, isoDate(date));
    if (weeks == null || weeks < 0) {
      return false;
    }
    return weeks % every == 0;
  }

  /// 订阅某天的全部打卡记录。
  Stream<List<HabitCheckinData>> watchCheckinsByDate(String date) {
    _requireCalendarDate(date);
    return (_db.select(_db.habitCheckin)
          ..where((t) => t.date.equals(date) & t.deletedAt.isNull())
          ..orderBy(<OrderingTerm Function($HabitCheckinTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
          ]))
        .watch();
  }

  /// 读取某习惯某天的打卡记录。
  Future<HabitCheckinData?> findCheckin(String habitId, String date) {
    _requireCalendarDate(date);
    return (_db.select(_db.habitCheckin)
          ..where(
            (t) =>
                t.habitId.equals(habitId) &
                t.date.equals(date) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
  }

  /// 读取某习惯某天的打卡行，**包含墓碑**。
  ///
  /// 与 [findCheckin] 的唯一区别是不看 `deleted_at`。`habit_checkin_pair_unique`
  /// 是 UNIQUE (habit_id, date) 且不带部分索引条件 —— 墓碑仍然占着这个槽位，
  /// 所以「撤销后再打卡」必须复用同一行，不能新插一行。
  Future<HabitCheckinData?> _checkinRow(String habitId, String date) {
    return (_db.select(_db.habitCheckin)
          ..where((t) => t.habitId.equals(habitId) & t.date.equals(date)))
        .getSingleOrNull();
  }

  /// 新建习惯。
  Future<String> create({
    required String name,
    String description = '',
    String type = 'normal',
    double? targetCount,
    String targetUnit = '',
    String scheduleType = 'daily',
    int? weeklyN,
    String weekdays = '',
    HabitFrequencyUnit? frequencyUnit,
    int? frequencyTimes,
    String domain = '',
    String? startDate,
    String? id,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', '习惯名不能为空');
    }
    _requireFrequency(frequencyUnit, frequencyTimes);
    final start = startDate ?? today();
    _requireCalendarDate(start, 'startDate');
    final habitId = id ?? uuidV7();
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'habit',
      id: habitId,
      changedFields: <String, Object?>{
        'name': name.trim(),
        'start_date': start,
        if (frequencyUnit != null) 'frequency_unit': frequencyUnit.code,
        if (frequencyUnit != null) 'frequency_times': frequencyTimes,
      },
      write: () => _db.into(_db.habit).insert(
        HabitCompanion.insert(
          id: habitId,
          name: name.trim(),
          description: Value(description),
          type: Value(type),
          targetCount: Value(targetCount),
          targetUnit: Value(targetUnit),
          scheduleType: Value(scheduleType),
          weeklyN: Value(weeklyN),
          weekdays: Value(weekdays),
          frequencyUnit: Value<String?>(frequencyUnit?.code),
          frequencyTimes: Value<int?>(frequencyTimes),
          domain: Value(domain),
          startDate: start,
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );
    return habitId;
  }

  /// 新建习惯（[create] 的具名别名）。
  ///
  /// 计划文档（`docs\b41-plan.md` §2.3）写的是 `createHabit(...)`，而历史 API
  /// 叫 [create]：两个名字都保留，既有的 `selftest` / 页面不必改，新页面按计划
  /// 写 `createHabit` 也能直接编译。语义完全等同 [create]。
  Future<String> createHabit({
    required String name,
    String description = '',
    String type = 'normal',
    double? targetCount,
    String targetUnit = '',
    String scheduleType = 'daily',
    int? weeklyN,
    String weekdays = '',
    HabitFrequencyUnit? frequencyUnit,
    int? frequencyTimes,
    String domain = '',
    String? startDate,
    String? id,
  }) {
    return create(
      name: name,
      description: description,
      type: type,
      targetCount: targetCount,
      targetUnit: targetUnit,
      scheduleType: scheduleType,
      weeklyN: weeklyN,
      weekdays: weekdays,
      frequencyUnit: frequencyUnit,
      frequencyTimes: frequencyTimes,
      domain: domain,
      startDate: startDate,
      id: id,
    );
  }

  /// 归档（不删除历史打卡）。
  Future<void> archive(String id) {
    return _patchHabit(
      id,
      changedFields: <String, Object?>{'archived': 1},
      build: (deviceId, ts, rev) => HabitCompanion(
        archived: const Value(1),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 编辑习惯（只改传入的字段），走与 [archive] 同一条账本路径。
  ///
  /// - 传 `null` = **不改**该字段；`name` / `description` 传空串是合法的
  ///   （`name` 传空白串会被拒，与 [create] 一致）；
  /// - 频率是成对字段：给 `frequencyUnit` 就必须同时给 `frequencyTimes`，
  ///   上限按单位区分（天 24 / 周 7 / 月 31，见 `HabitFrequencyUnit.maxTimes`）；
  /// - 想**清空**频率时 `null` 表达不了「不改 = 不改」，所以用显式开关
  ///   [clearFrequency]（为 true 时不得再传频率值）；
  /// - `rev` 递增、`updatedAt` 刷新、本次 diff 落 oplog，与其它写方法一致。
  Future<void> updateHabit({
    required String id,
    String? name,
    String? description,
    HabitFrequencyUnit? frequencyUnit,
    int? frequencyTimes,
    bool clearFrequency = false,
  }) async {
    if (name != null && name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', '习惯名不能为空');
    }
    if (clearFrequency && (frequencyUnit != null || frequencyTimes != null)) {
      throw ArgumentError(
        'clearFrequency 为 true 时不能再传 frequencyUnit / frequencyTimes',
      );
    }
    final bool hasFrequency = frequencyUnit != null || frequencyTimes != null;
    String? unitCode;
    int? timesValue;
    if (hasFrequency) {
      _requireFrequency(frequencyUnit, frequencyTimes);
      unitCode = frequencyUnit!.code;
      timesValue = frequencyTimes;
    }

    final Map<String, Object?> changedFields = <String, Object?>{};
    if (name != null) {
      changedFields['name'] = name.trim();
    }
    if (description != null) {
      changedFields['description'] = description;
    }
    if (clearFrequency) {
      changedFields['frequency_unit'] = null;
      changedFields['frequency_times'] = null;
    } else if (hasFrequency) {
      changedFields['frequency_unit'] = unitCode;
      changedFields['frequency_times'] = timesValue;
    }
    if (changedFields.isEmpty) {
      // 没有任何字段要改时不空转：不写 oplog、不动 rev。
      return;
    }

    await _patchHabit(
      id,
      changedFields: changedFields,
      build: (deviceId, ts, rev) => HabitCompanion(
        name: name == null ? const Value<String>.absent() : Value(name.trim()),
        description: description == null
            ? const Value<String>.absent()
            : Value(description),
        frequencyUnit: clearFrequency
            ? const Value<String?>(null)
            : hasFrequency
                ? Value<String?>(unitCode)
                : const Value<String?>.absent(),
        frequencyTimes: clearFrequency
            ? const Value<int?>(null)
            : hasFrequency
                ? Value<int?>(timesValue)
                : const Value<int?>.absent(),
        updatedAt: Value(ts),
        originDeviceId: Value(deviceId),
        rev: Value(rev),
      ),
    );
  }

  /// 软删习惯：写 `deleted_at` 墓碑，**不物理删除、不动历史打卡**。
  ///
  /// 删除后该习惯从 [listActive] / [listScheduledFor] 消失，但行仍在库中
  /// （R4：不删数据），据此可以恢复；历史 `habit_checkin` 行一律不碰。
  ///
  /// 错误约定与 `TodoRepository.softDelete` 一致（`StateError`）：id 不存在或
  /// 已经软删时抛出，且**不留下任何写入**（不落第二笔删除 oplog，也不动 `rev`）。
  Future<void> softDeleteHabit(String id) async {
    final row = await (_db.select(_db.habit)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) {
      throw StateError('habit $id 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('habit $id 已删除');
    }
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'habit',
      id: id,
      isDelete: true,
      deletedAt: ts,
      write: () => (_db.update(_db.habit)..where((t) => t.id.equals(id))).write(
        HabitCompanion(
          deletedAt: Value(ts),
          updatedAt: Value(ts),
          originDeviceId: Value(deviceId),
          rev: Value(row.rev + 1),
        ),
      ),
    );
  }

  /// 频率成对校验（与 `Habit.validated()` 同口径，提前在写入前拦下）。
  static void _requireFrequency(HabitFrequencyUnit? unit, int? times) {
    if (unit == null) {
      if (times != null) {
        throw ArgumentError.value(
          times,
          'frequencyTimes',
          'frequencyUnit 为空时 frequencyTimes 必须为 null',
        );
      }
      return;
    }
    if (times == null) {
      throw ArgumentError.value(
        unit,
        'frequencyUnit',
        '给出 frequencyUnit 时必须同时给出 frequencyTimes',
      );
    }
    if (times < 1 || times > unit.maxTimes) {
      throw ArgumentError.value(
        times,
        'frequencyTimes',
        '超出 ${unit.code} 的上限 ${unit.maxTimes}',
      );
    }
  }

  /// 记录一次打卡（同一习惯同一天只有一行，重复调用即更新）。
  ///
  /// [status] 为 `failed` 时打断连击；`skip` 不打断（见 `CheckinStatus`）。
  Future<String> upsertCheckin({
    required String habitId,
    required String date,
    CheckinStatus status = CheckinStatus.done,
    double value = 1,
    String note = '',
  }) async {
    _requireCalendarDate(date);
    // 注意：这里查的是**含墓碑**的行，不是 findCheckin。
    // schema 里 habit_checkin_pair_unique 是 UNIQUE (habit_id, date)，
    // 不带 `WHERE deleted_at IS NULL` 的部分索引 —— 撤销打卡后墓碑仍占着这个槽位，
    // 若按 findCheckin（过滤墓碑）判定「不存在」再插入，会撞唯一约束。
    // 正确做法与 SettingsRepository.set 一致：命中墓碑就更新它、清掉 deleted_at，
    // 让同一行复活，行 id 也保持稳定（对端同步时是 update 而不是 delete+insert）。
    final existing = await _checkinRow(habitId, date);
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();

    if (existing == null) {
      final checkinId = uuidV7();
      await _oplog.writeWithOplog<void>(
        table: 'habit_checkin',
        id: checkinId,
        changedFields: <String, Object?>{
          'habit_id': habitId,
          'date': date,
          'status': status.code,
          'value': value,
        },
        write: () => _db.into(_db.habitCheckin).insert(
          HabitCheckinCompanion.insert(
            id: checkinId,
            habitId: habitId,
            date: date,
            value: Value(value),
            status: Value(status.code),
            note: Value(note),
            createdAt: ts,
            updatedAt: ts,
            originDeviceId: deviceId,
          ),
        ),
      );
      return checkinId;
    }

    await _oplog.writeWithOplog<void>(
      table: 'habit_checkin',
      id: existing.id,
      changedFields: <String, Object?>{
        'status': status.code,
        'value': value,
        'note': note,
      },
      write: () => (_db.update(_db.habitCheckin)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        HabitCheckinCompanion(
          value: Value(value),
          status: Value(status.code),
          note: Value(note),
          deletedAt: const Value<int?>(null),
          updatedAt: Value(ts),
          originDeviceId: Value(deviceId),
          rev: Value(existing.rev + 1),
        ),
      ),
    );
    return existing.id;
  }

  /// 撤销某天的打卡（软删墓碑，保留审计痕迹）。
  Future<void> deleteCheckin(String checkinId) async {
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'habit_checkin',
      id: checkinId,
      isDelete: true,
      deletedAt: ts,
      write: () async {
        final row = await (_db.select(_db.habitCheckin)
              ..where((t) => t.id.equals(checkinId)))
            .getSingleOrNull();
        if (row == null) {
          return;
        }
        await (_db.update(_db.habitCheckin)
              ..where((t) => t.id.equals(checkinId)))
            .write(
          HabitCheckinCompanion(
            deletedAt: Value(ts),
            updatedAt: Value(ts),
            originDeviceId: Value(deviceId),
            rev: Value(row.rev + 1),
          ),
        );
      },
    );
  }

  /// 撤销某习惯某天**全部活行**打卡，返回撤销条数（B48：删回填行时连带撤销）。
  ///
  /// 与 [deleteCheckin] 的区别：那边按 checkin id 单条撤销，这边按
  /// `(habit_id, date)` 定位 —— 网格里的回填行只带 `source_id`（习惯 id）与
  /// 行日期，拿不到 checkin id，所以得自己查。
  ///
  /// 只收活行（`deleted_at IS NULL`）：墓碑行再 `deleteCheckin` 一次只会多落
  /// 一条删除 oplog，对端合并时纯属噪音。
  ///
  /// 没有活行 ⇒ 返回 0，不插行、不抛错。手工建的习惯行、已被撤销过的打卡、
  /// 以及「打卡是别处做的、回填行被删」都会走到这条路上，报错没有意义。
  Future<int> deleteCheckinsOf({
    required String habitId,
    required String date,
  }) async {
    _requireCalendarDate(date);
    final List<HabitCheckinData> rows = await (_db.select(_db.habitCheckin)..where(
          (t) =>
              t.habitId.equals(habitId) &
              t.date.equals(date) &
              t.deletedAt.isNull(),
        ))
        .get();
    for (final HabitCheckinData row in rows) {
      await deleteCheckin(row.id);
    }
    return rows.length;
  }

  /// 读取某习惯某天已打卡的**次数**（`habit_checkin.value`），没有活行时为 0。
  ///
  /// 只看活行（`deleted_at IS NULL`）：墓碑意味着撤销过，计数应当归零 —— 与
  /// [findCheckin] 同口径。`value` 是 REAL 列，返回值也按 `double` 给出
  /// （计数由 [incrementCheckin] / [decrementCheckin] 逐次 ±1，实际是整数）。
  Future<double> checkinCount({
    required String habitId,
    required String date,
  }) async {
    _requireCalendarDate(date);
    final HabitCheckinData? row = await findCheckin(habitId, date);
    return row?.value ?? 0;
  }

  /// 给某习惯某天**加一次**打卡，返回累加后的新值。
  ///
  /// - 没有行（或只有墓碑）⇒ 新建 / 复活该行，`value = 1`；
  /// - 有活行 ⇒ `value + 1`，并**保留**原有的 `status` / `note`，不把用户写过的
  ///   备注抹掉；
  /// - 一律走 [upsertCheckin]，不另写裸 SQL —— 墓碑复活（`habit_checkin_pair_unique`
  ///   不带部分索引，墓碑仍占槽位）与 oplog 落账都在那里，绕过它必撞唯一约束。
  Future<double> incrementCheckin({
    required String habitId,
    required String date,
  }) async {
    _requireCalendarDate(date);
    final HabitCheckinData? existing = await findCheckin(habitId, date);
    final double next = (existing?.value ?? 0) + 1;
    await upsertCheckin(
      habitId: habitId,
      date: date,
      value: next,
      status: existing == null
          ? CheckinStatus.done
          : CheckinStatus.fromCode(existing.status) ?? CheckinStatus.done,
      note: existing?.note ?? '',
    );
    return next;
  }

  /// 给某习惯某天**减一次**打卡，返回减后的值（**下限 0**）。
  ///
  /// 没有活行时直接返回 0 且**不写库**：不凭空造行、也不复活墓碑。
  /// 减到 0 时保留该行（`value = 0`，状态与备注不变），不软删 —— 计数归零不等于
  /// 撤销打卡，删行会连带丢掉其它来源的计数与备注。
  Future<double> decrementCheckin({
    required String habitId,
    required String date,
  }) async {
    _requireCalendarDate(date);
    final HabitCheckinData? existing = await findCheckin(habitId, date);
    if (existing == null) {
      return 0;
    }
    final double next = existing.value - 1;
    final double clamped = next < 0 ? 0 : next;
    if (clamped == existing.value) {
      // 已经在下限（0），不再空转写库 / 落账。
      return clamped;
    }
    await upsertCheckin(
      habitId: habitId,
      date: date,
      value: clamped,
      status: CheckinStatus.fromCode(existing.status) ?? CheckinStatus.done,
      note: existing.note,
    );
    return clamped;
  }

  /// 今日该习惯已生成的计划条目 id（无 ⇒ `null`）。
  ///
  /// 口径与 [_hasHabitPlanItem] 一致：`source_type = 'habit'` + `source_id` +
  /// 同日 + `deleted_at IS NULL`。回填行复用它判「该更新还是该新建」。
  Future<String?> _habitPlanItemIdToday(String habitId, String date) async {
    final rows = await (_db.select(_db.planItem)
          ..where(
            (t) =>
                t.date.equals(date) &
                t.sourceType.equals('habit') &
                t.sourceId.equals(habitId) &
                t.deletedAt.isNull(),
          )
          ..orderBy(<OrderingTerm Function($PlanItemTable)>[
            (t) => OrderingTerm(expression: t.createdAt),
          ])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first.id;
  }

  /// 把某天的打卡回填成一条 `plan_item`（`source_type = 'habit'`）。
  ///
  /// - 今日已有该习惯的条目 ⇒ **更新**它：把时段**重锚**成
  ///   `[打卡分钟 − kHabitBackfillSpanMinutes, 打卡分钟]`（B46 意见 D-46-f：
  ///   结束时刻必须等于点击打卡的那一刻），再置 `done` + 写 `result_note` 与
  ///   `done_at`；**不新建**。用户手排 / 手改过的时段同样被重锚 —— 打卡记录
  ///   是既成事实，结束时刻就是点击那一刻。
  /// - 没有 ⇒ 新建一条回填行（`is_habit_ref = 1`），窗口口径与上面完全一致
  ///   （开始时刻下限钳到 0）。`end <= start` 时结束时刻顺延 1 分钟，
  ///   避免零长度时段被网格整条丢弃（见 `gridEntriesOf` 的 `end <= start` 过滤）。
  ///
  /// 幂等：同一天重复打卡只刷新同一行，不会长出第二行。
  Future<void> _backfillHabitPlanItem({
    required String habitId,
    required String date,
    required String title,
    required int checkinMinute,
  }) async {
    final int backfillEnd = checkinMinute.clamp(0, 1439);
    final int backfillStart =
        (backfillEnd - kHabitBackfillSpanMinutes).clamp(0, 1439);
    // 00:00 打卡时 start 也被钳到 0，补 1 分钟避免零长度。
    final int backfillStop =
        backfillEnd <= backfillStart ? backfillStart + 1 : backfillEnd;
    final String note = '习惯打卡：$title';
    final int ts = nowMillis();
    final String? existingId = await _habitPlanItemIdToday(habitId, date);
    if (existingId != null) {
      final PlanItemData? existingRow = await (_db.select(
        _db.planItem,
      )..where((t) => t.id.equals(existingId))).getSingleOrNull();
      final String deviceId = await _oplog.resolveDeviceId();
      await _oplog.writeWithOplog<void>(
        table: 'plan_item',
        id: existingId,
        changedFields: <String, Object?>{
          'status': PlanStatus.done.code,
          'result_note': note,
          'done_at': ts,
          'planned_start': backfillStart,
          'planned_end': backfillStop,
        },
        write: () =>
            (_db.update(_db.planItem)..where((t) => t.id.equals(existingId)))
                .write(
                  PlanItemCompanion(
                    status: Value<String>(PlanStatus.done.code),
                    resultNote: Value<String>(note),
                    doneAt: Value<int>(ts),
                    plannedStart: Value<int>(backfillStart),
                    plannedEnd: Value<int>(backfillStop),
                    updatedAt: Value<int>(ts),
                    originDeviceId: Value<String>(deviceId),
                    rev: Value<int>((existingRow?.rev ?? 0) + 1),
                  ),
                ),
      );
      return;
    }
    final String planItemId = uuidV7();
    final String deviceId = await _oplog.resolveDeviceId();
    await _oplog.writeWithOplog<void>(
      table: 'plan_item',
      id: planItemId,
      changedFields: <String, Object?>{
        'date': date,
        'title': title,
        'source_type': 'habit',
        'source_id': habitId,
        'status': PlanStatus.done.code,
        'result_note': note,
        'is_habit_ref': 1,
        'planned_start': backfillStart,
        'planned_end': backfillStop,
      },
      write: () => _db.into(_db.planItem).insert(
        PlanItemCompanion.insert(
          id: planItemId,
          date: date,
          title: title,
          detail: const Value<String>(''),
          sourceType: const Value<String>('habit'),
          sourceId: Value<String>(habitId),
          isHabitRef: const Value<int>(1),
          status: Value<String>(PlanStatus.done.code),
          doneAt: Value<int>(ts),
          resultNote: Value<String>(note),
          plannedStart: Value<int>(backfillStart),
          plannedEnd: Value<int>(backfillStop),
          domain: const Value<String>(''),
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );
  }

  /// 打卡一次并**在同事务内**回填当日计划条目；返回累加后的计数。
  ///
  /// 两步（`habit_checkin` 计数 + `plan_item` 回填）包在一个
  /// `_db.transaction` 里：任一步失败则计数也不生效，不会出现「打了卡但没有
  /// 证据」的半截状态。回填口径见 [_backfillHabitPlanItem]。
  ///
  /// 习惯不存在时抛 [StateError]，且**不写库**（计数与回填一起回滚）。
  ///
/// [checkinMinute] 是这次打卡的「当日分钟数」（0–1439），决定新建回填行的
/// 时段（结束于该时刻，见 [_backfillHabitPlanItem]）。传 null 时用本机当前
/// 时刻折算 —— 生产调用方无需感知这个参数；测试应显式传入以固定结果。
  Future<double> incrementCheckinAndBackfill({
    required String habitId,
    required String date,
    int? checkinMinute,
  }) async {
    _requireCalendarDate(date);
    final int resolvedMinute =
        (checkinMinute ?? _minuteOfDayNow(nowMillis())).clamp(0, 1439);
    late double next;
    await _db.transaction(() async {
      final habit = await (_db.select(
        _db.habit,
      )..where((t) => t.id.equals(habitId))).getSingleOrNull();
      if (habit == null) {
        throw StateError('habit $habitId 不存在');
      }
      next = await incrementCheckin(habitId: habitId, date: date);
      await _backfillHabitPlanItem(
        habitId: habitId,
        date: date,
        title: habit.name,
        checkinMinute: resolvedMinute,
      );
    });
    return next;
  }

  /// 给打卡减一次，返回减后的值（下限 0）。
  ///
  /// **只减计数，不回退回填行**：已回填的 `plan_item` 是既成事实（用户当天的
  /// 计划里确实完成了这件事），撤销一次计数不撤销那条记录；要撤该条目请走
  /// [PlanItemRepository.softDelete]。没有活行时与 [decrementCheckin] 一样
  /// 直接返回 0 且不写库。
  Future<double> decrementCheckinAndBackfill({
    required String habitId,
    required String date,
  }) async {
    _requireCalendarDate(date);
    return decrementCheckin(habitId: habitId, date: date);
  }

  /// 闭区间 `[from]..[to]` 内某习惯打卡次数之和（**周口径**：`from` = 周一、
  /// `to` = 周日，见 [mondayOf]）。
  ///
  /// 只统计活行，墓碑不计；`from` 晚于 `to` 时返回 0。
  Future<double> checkinCountInRange({
    required String habitId,
    required String from,
    required String to,
  }) async {
    _requireCalendarDate(from, 'from');
    _requireCalendarDate(to, 'to');
    if (from.compareTo(to) > 0) {
      return 0;
    }
    final rows = await (_db.select(_db.habitCheckin)
          ..where(
            (t) =>
                t.habitId.equals(habitId) &
                t.date.isBetweenValues(from, to) &
                t.deletedAt.isNull(),
          ))
        .get();
    var total = 0.0;
    for (final row in rows) {
      total += row.value;
    }
    return total;
  }

  Future<void> _patchHabit(
    String id, {
    required Map<String, Object?> changedFields,
    required HabitCompanion Function(String deviceId, int ts, int rev) build,
  }) async {
    final deviceId = await _oplog.resolveDeviceId();
    final ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: 'habit',
      id: id,
      changedFields: changedFields,
      write: () async {
        final row = await (_db.select(_db.habit)..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (row == null) {
          throw StateError('habit $id 不存在');
        }
        await (_db.update(_db.habit)..where((t) => t.id.equals(id)))
            .write(build(deviceId, ts, row.rev + 1));
      },
    );
  }
}

/// 键值设置仓储（`settings` 表是同步表，因此写操作同样落账本）。
final class SettingsRepository {
  /// 创建仓储。
  SettingsRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 读一个配置值；不存在返回 null。
  Future<String?> get(String key) async {
    final row = await _rowOf(key);
    if (row == null || row.deletedAt != null) {
      return null;
    }
    return row.value;
  }

  /// 写一个配置值（不存在则插入，存在则更新）。
  Future<void> set(String key, String value) async {
    final existing = await _rowOf(key);
    final ts = nowMillis();
    final deviceId = await _oplog.resolveDeviceId();

    if (existing == null) {
      final id = uuidV7();
      await _oplog.writeWithOplog<void>(
        table: 'settings',
        id: id,
        changedFields: <String, Object?>{'key': key, 'value': value},
        write: () => _db.into(_db.settings).insert(
          SettingsCompanion.insert(
            id: id,
            key: key,
            value: Value(value),
            createdAt: ts,
            updatedAt: ts,
            originDeviceId: deviceId,
          ),
        ),
      );
      return;
    }

    await _oplog.writeWithOplog<void>(
      table: 'settings',
      id: existing.id,
      changedFields: <String, Object?>{'key': key, 'value': value},
      write: () => (_db.update(_db.settings)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        SettingsCompanion(
          value: Value(value),
          deletedAt: const Value<int?>(null),
          updatedAt: Value(ts),
          originDeviceId: Value(deviceId),
          rev: Value(existing.rev + 1),
        ),
      ),
    );
  }

  /// 读取优先级显示模式；未设置时回落到四象限。
  Future<PriorityDisplayMode> priorityDisplayMode() async {
    final raw = await get(settingsKeyPriorityDisplayMode);
    return PriorityDisplayMode.fromCode(raw ?? '') ?? PriorityDisplayMode.quadrant;
  }

  /// 保存优先级显示模式。
  Future<void> setPriorityDisplayMode(PriorityDisplayMode mode) =>
      set(settingsKeyPriorityDisplayMode, mode.code);

  /// 读一行设置。
  ///
  /// 这里刻意不写出 drift 生成的数据类名（`Settings` 会被 drift 单数化），
  /// 改用记录类型只取需要的字段 —— 表名一变，这里的编译错误就在本地。
  Future<({String id, String value, int rev, int? deletedAt})?> _rowOf(
    String key,
  ) async {
    final row = await (_db.select(_db.settings)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    if (row == null) {
      return null;
    }
    return (
      id: row.id,
      value: row.value,
      rev: row.rev,
      deletedAt: row.deletedAt,
    );
  }
}

/// 按当前显示模式排序计划条目。
///
/// 已收口（`done` / `cancelled`）的条目一律沉底 —— 它们不该挤掉今天还要做的事。
/// 同一权重下按创建时刻、再按 ID 排，保证顺序稳定。
List<PlanItemData> sortPlanItemsForDisplay(
  List<PlanItemData> items,
  PriorityDisplayMode mode,
) {
  bool closed(PlanItemData item) =>
      item.status == PlanStatus.done.code ||
      item.status == PlanStatus.cancelled.code;

  int weight(PlanItemData item) => PriorityDisplay.sortWeight(
        mode,
        quadrant: Quadrant.fromCode(item.quadrant ?? ''),
        priorityAbc: PriorityAbc.fromCode(item.priorityAbc ?? ''),
      );

  final sorted = List<PlanItemData>.of(items);
  sorted.sort((a, b) {
    final aClosed = closed(a);
    final bClosed = closed(b);
    if (aClosed != bClosed) {
      return aClosed ? 1 : -1;
    }
    final byWeight = weight(a).compareTo(weight(b));
    if (byWeight != 0) {
      return byWeight;
    }
    final byCreated = a.createdAt.compareTo(b.createdAt);
    if (byCreated != 0) {
      return byCreated;
    }
    return a.id.compareTo(b.id);
  });
  return sorted;
}

/// 提醒仓储（schema v11 起带 PC / 移动端两通道开关）。
///
/// 职责边界：**只存取**，不调度、不弹窗。何时调用 [dueAt]、触发后怎么展示
/// 由上层（原生 / UI）决定；本仓储只保证每次写都留 oplog、删除一律墓碑。
///
/// 一个计划条目的「设置提醒」入口对应**至多一行**活动提醒：
/// [upsertForPlanItem] 有则更新、无则新建；两通道都关 = 撤销（落墓碑）。
/// 「一个实体挂 N 条提醒」的其它入口不在本仓储的这一组方法里。
final class ReminderRepository {
  /// 创建提醒仓储。
  ReminderRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 列出某个目标的全部**活动**提醒（墓碑不计），按触发时刻升序。
  Future<List<domain.Reminder>> listForTarget(
    domain.ReminderTargetType type,
    String targetId,
  ) async {
    final rows = await (_db.select(_db.reminder)
          ..where(
            (t) =>
                t.targetType.equals(type.code) &
                t.targetId.equals(targetId) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.remindAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 给计划条目设置（或更新）一条提醒，返回落库后的实体。
  ///
  /// 语义：
  ///   · 没有活动行 + 至少一个通道开着 ⇒ 新建（`repeat_rule='none'`、
  ///     `enabled=1`、`rev=1`）；
  ///   · 已有活动行 + 至少一个通道开着 ⇒ 更新 `remind_at` / 两通道 /
  ///     `updated_at`，`rev + 1`（`enabled` 与 `repeat_rule` 不动）；
  ///   · 两通道都关 ⇒ 已有活动行**落墓碑**（`deleted_at` 非空 + `rev + 1`）
  ///     并返回 null；本来就没有行则什么都不做、返回 null。
  Future<domain.Reminder?> upsertForPlanItem({
    required String planItemId,
    required int remindAt,
    required bool notifyPc,
    required bool notifyMobile,
  }) async {
    final existing = await (_db.select(_db.reminder)
          ..where(
            (t) =>
                t.targetType.equals(domain.ReminderTargetType.planItem.code) &
                t.targetId.equals(planItemId) &
                t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(1))
        .getSingleOrNull();

    final now = nowMillis();
    final pc = notifyPc ? 1 : 0;
    final mobile = notifyMobile ? 1 : 0;

    if (existing == null) {
      if (!notifyPc && !notifyMobile) {
        return null;
      }
      final id = uuidV7();
      final deviceId = await _oplog.resolveDeviceId();
      await _oplog.writeWithOplog<void>(
        table: TableNames.reminder,
        id: id,
        changedFields: <String, Object?>{
          'target_type': domain.ReminderTargetType.planItem.code,
          'target_id': planItemId,
          'remind_at': remindAt,
          'repeat_rule': domain.RepeatRule.none.code,
          'repeat_detail': '',
          'enabled': 1,
          'notify_pc': pc,
          'notify_mobile': mobile,
          'created_at': now,
          'updated_at': now,
          'origin_device_id': deviceId,
          'rev': 1,
        },
        write: () => _db.into(_db.reminder).insert(
              ReminderCompanion.insert(
                id: id,
                targetType: domain.ReminderTargetType.planItem.code,
                targetId: planItemId,
                remindAt: remindAt,
                createdAt: now,
                updatedAt: now,
                originDeviceId: deviceId,
                notifyPc: Value(pc),
                notifyMobile: Value(mobile),
              ),
            ),
      );
      final created = await _rowOf(id);
      return created == null ? null : _toEntity(created);
    }

    if (!notifyPc && !notifyMobile) {
      await _markDeleted(existing, now);
      return null;
    }

    final nextRev = existing.rev + 1;
    await _oplog.writeWithOplog<void>(
      table: TableNames.reminder,
      id: existing.id,
      changedFields: <String, Object?>{
        'remind_at': remindAt,
        'notify_pc': pc,
        'notify_mobile': mobile,
        'updated_at': now,
        'rev': nextRev,
      },
      write: () => (_db.update(_db.reminder)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        ReminderCompanion(
          remindAt: Value(remindAt),
          notifyPc: Value(pc),
          notifyMobile: Value(mobile),
          updatedAt: Value(now),
          rev: Value(nextRev),
        ),
      ),
    );
    final updated = await _rowOf(existing.id);
    return updated == null ? null : _toEntity(updated);
  }

  /// 取所有「到点该触发」的活动提醒。
  ///
  /// 判据：`enabled = 1` 且未墓碑 且 `last_fired_at IS NULL`（**没触发过**）
  /// 且 `remind_at <= atMs` 且**至少一个通道开着**。
  /// 「没触发过」让幂等不只靠进程内存：重启后已弹出的条目不会重弹、也不会重复
  /// `markFired` 徒增 `rev` 与 oplog。
  /// 边界是闭区间：`remind_at == atMs` 命中，`atMs - 1` 不命中。
  Future<List<domain.Reminder>> dueAt(int atMs) async {
    final rows = await (_db.select(_db.reminder)
          ..where(
            (t) =>
                t.enabled.equals(1) &
                t.deletedAt.isNull() &
                t.lastFiredAt.isNull() &
                t.remindAt.isSmallerOrEqualValue(atMs) &
                (t.notifyPc.equals(1) | t.notifyMobile.equals(1)),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.remindAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 记一次触发：写 `last_fired_at` / `updated_at`，`rev + 1`。
  Future<void> markFired(String reminderId, int firedAt) async {
    final row = await _rowOf(reminderId);
    if (row == null) {
      throw StateError('提醒不存在：$reminderId');
    }
    final nextRev = row.rev + 1;
    await _oplog.writeWithOplog<void>(
      table: TableNames.reminder,
      id: reminderId,
      changedFields: <String, Object?>{
        'last_fired_at': firedAt,
        'updated_at': firedAt,
        'rev': nextRev,
      },
      write: () => (_db.update(_db.reminder)
            ..where((t) => t.id.equals(reminderId)))
          .write(
        ReminderCompanion(
          lastFiredAt: Value(firedAt),
          updatedAt: Value(firedAt),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  /// 逻辑删除一行（墓碑）：`deleted_at` 落时刻、`rev + 1`、oplog 记 delete。
  Future<void> _markDeleted(ReminderData row, int now) {
    final nextRev = row.rev + 1;
    return _oplog.writeWithOplog<void>(
      table: TableNames.reminder,
      id: row.id,
      changedFields: <String, Object?>{
        'deleted_at': now,
        'updated_at': now,
        'rev': nextRev,
      },
      isDelete: true,
      deletedAt: now,
      write: () => (_db.update(_db.reminder)..where((t) => t.id.equals(row.id)))
          .write(
        ReminderCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  Future<ReminderData?> _rowOf(String id) {
    return (_db.select(_db.reminder)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  domain.Reminder _toEntity(ReminderData row) {
    return domain.Reminder(
      id: row.id,
      targetType: domain.ReminderTargetType.fromCode(row.targetType) ??
          domain.ReminderTargetType.planItem,
      targetId: row.targetId,
      remindAt: row.remindAt,
      repeatRule: domain.RepeatRule.fromCode(row.repeatRule) ??
          domain.RepeatRule.none,
      repeatDetail: row.repeatDetail,
      enabled: row.enabled != 0,
      lastFiredAt: row.lastFiredAt,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
      originDeviceId: row.originDeviceId,
      rev: row.rev,
      notifyPc: row.notifyPc != 0,
      notifyMobile: row.notifyMobile != 0,
    );
  }
}

/// 一个数据库句柄上的全部仓储。
final class FluxLogRepositories {
  /// 创建仓储集合。
  FluxLogRepositories(this.db, {String? deviceId, this.clock})
      : oplog = OplogWriter(db, deviceId: deviceId) {
    dayLog = DayLogRepository(db, oplog);
    planItem = PlanItemRepository(db, oplog);
    todo = TodoRepository(db, oplog);
    habit = HabitRepository(db, oplog);
    settings = SettingsRepository(db, oplog);
    recurring = RecurringTaskRepository(db, oplog, planItem);
    // `reminder` 必须先于 `learning` 赋值：学习计划勾了提醒通道时，
    // `ensureWeek` 要拿这两个仓储去物化 plan_item + reminder（D-4）。
    reminder = ReminderRepository(db, oplog);
    learning = LearningRepository(
      db,
      planItems: planItem,
      reminders: reminder,
    );
    // schema v14：节日开关与联系人纪念日。两者互不依赖，也不依赖上面任何仓储。
    festivalPref = FestivalPrefRepository(db, oplog);
    contactEvent = ContactEventRepository(db, oplog);
  }

  /// 数据库句柄。
  final FluxLogDatabase db;

  /// 账本写入器。
  final OplogWriter oplog;

  /// 可注入的时钟（测试用）。
  final DateTime Function()? clock;

  /// 每日日志仓储。
  late final DayLogRepository dayLog;

  /// 计划条目仓储。
  late final PlanItemRepository planItem;

  /// 待办池仓储。
  late final TodoRepository todo;

  /// 习惯仓储。
  late final HabitRepository habit;

  /// 设置仓储。
  late final SettingsRepository settings;

  /// 循环任务仓储（schema v2）。
  late final RecurringTaskRepository recurring;

  /// 学习仓储（schema v5 + v6 四列）：分类 / 资料 / 分节 / 计划 / 日程，
  /// 以及资料的**收藏**与**已下载**记录（`favorite` / `downloaded_path`）。
  ///
  /// 学习五表**不在同步白名单**，没有 `origin_device_id` / `rev` /
  /// `deleted_at`，因此该仓储不走 oplog，详见 `learning.dart` 顶部注释。
  late final LearningRepository learning;

  /// 提醒仓储（schema v11：带 PC / 移动端两通道开关）。
  late final ReminderRepository reminder;

  /// 节日开关仓储（schema v14）：哪些农历 / 节气节日被关掉。
  ///
  /// 引擎本身（`festivalsOn` / `nextOccurrence` / `solarToLunar` 等）是纯函数，
  /// 不挂在这里，直接 import `package:core_data/core_data.dart` 调用。
  late final FestivalPrefRepository festivalPref;

  /// 联系人纪念日仓储（schema v14）：通讯录导入、月历取数、提醒与软删。
  late final ContactEventRepository contactEvent;
}