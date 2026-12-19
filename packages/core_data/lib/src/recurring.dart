// =============================================================================
// core_data · 循环任务仓储（schema v2）
// =============================================================================
// 职责：
//   1. 维护循环任务规则（`recurring_task`）；
//   2. 把规则**幂等**物化成某一天的计划条目（`recurring_occurrence` + plan_item）；
//   3. B90 起：规则的生效区间（`start_date` / `end_date`）在物化前过滤，
//      规则勾了提醒通道时给物化出的 plan_item 写一条 reminder（锚点 = plan_item）。
//   4. B104 起：**新建规则的有效起始日不得早于「创建当日」**（落库前夹住），
//      老规则（`start_date IS NULL`）的物化下界 = 该规则的 `created_at` 当日 ——
//      两者合起来就是「循环任务不再向计划主页面回填历史日期」。
//      下界口径集中在 [RecurringTaskRepository.effectiveStartDateOf]，别处不重写。
//
// 幂等性怎么保证（两层，缺一不可）：
//   · 应用层：物化前在同一个事务里查一次 `(task_id, date)` 是否已存在；
//   · 库层：`recurring_occurrence_task_date_unique` 唯一约束兜底。
//   只有库层算数 —— 事务内的「先查后写」在 SQLite 里已经串行化，但唯一约束
//   才是并发/重入下不会多出两行计划条目的**证明**。
//
// 同步：两张表都已纳入 oplog 白名单（`syncedTables`，共 14 张），规则与实例
//   都进账本。物化时 occurrence 走单次 `writeWithOplog`（table=`recurring_occurrence`），
//   `plan_item` 的落痕由 `PlanItemRepository.createScheduled` 自己负责 ——
//   一行一笔，不双写。
// =============================================================================

import 'package:core_db/core_db.dart' hide nowMillis;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart';

import 'repositories.dart';
import 'support.dart';

/// [date] 是否**不早于** [lower]（`YYYY-MM-DD` 文本口径）。
///
/// 复用域层 [isWithinRecurringRange]（闭区间、null 端不限、非法日期判 false），
/// 不在这里另写一份日期比较 —— 两处口径一旦分叉，「下界算不算生效」就有两套答案。
bool _notBefore(String date, String lower) =>
    isWithinRecurringRange(date, lower, null);

/// 某一天的循环任务实例 + 它的规则行（右轨面板要同时用到两者）。
final class RecurringOccurrenceView {
  /// 创建视图行。
  const RecurringOccurrenceView({
    required this.task,
    required this.occurrence,
  });

  /// 规则行。
  final RecurringTaskData task;

  /// 实例行（物化凭证）。
  final RecurringOccurrenceData occurrence;

  /// 结束时刻（一天中的第几分钟；越界时收口到 23:59）。
  int get endMinute {
    final end = task.startMinute + task.durationMinutes;
    return end > minutesPerDay - 1 ? minutesPerDay - 1 : end;
  }

  /// 展示用时段文本，例如 `09:00–09:30`。
  String get timeLabel =>
      '${formatMinuteOfDay(task.startMinute)}–${formatMinuteOfDay(endMinute)}';
}

/// 循环任务仓储。
final class RecurringTaskRepository {
  /// 创建仓储。
  ///
  /// 需要 [PlanItemRepository] 是因为物化的产物本身是一条 `plan_item`，
  /// 而 `plan_item` 是**同步表**，写入必须经它走 oplog —— 不能绕过去直插。
  RecurringTaskRepository(this._db, this._oplog, this._planItem);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;
  final PlanItemRepository _planItem;

  /// 提醒仓储（B90 · D-1：提醒只经 `reminder` 表、锚点固定 `plan_item`）。
  ///
  /// 在这里**内部构造**而不是加构造形参：`ReminderRepository` 只依赖
  /// `(_db, _oplog)`，两者本仓储都已持有；多一个必填形参会破坏既有调用方，
  /// 而这条写入路径没有任何需要注入替身的场景（提醒本身已是薄壳）。
  late final ReminderRepository _reminder = ReminderRepository(_db, _oplog);

  /// 订阅所有启用中的循环任务（按开始时刻排序）。
  Stream<List<RecurringTaskData>> watchActive() {
    return _activeQuery().watch();
  }

  /// 读取所有启用中的循环任务（按开始时刻排序）。
  Future<List<RecurringTaskData>> listActive() {
    return _activeQuery().get();
  }

  /// 订阅**全部未删除**的循环规则（含已停用的，按开始时刻、id 升序）。
  ///
  /// 与 [watchActive] 的唯一差别是**不**过滤 `active`：右轨面板的「规则」段
  /// 列出规则本身，并给出停用/启用开关 —— 若只订阅启用中的行，一停用该行
  /// 就从列表里消失，开关再也点不回来（也就无法重新启用）。
  Stream<List<RecurringTaskData>> watchAll() {
    return _allQuery().watch();
  }

  SimpleSelectStatement<$RecurringTaskTable, RecurringTaskData> _activeQuery() {
    return _db.select(_db.recurringTask)
      ..where((t) => t.deletedAt.isNull() & t.active.equals(1))
      ..orderBy(<OrderingTerm Function($RecurringTaskTable)>[
        (t) => OrderingTerm(expression: t.startMinute),
        (t) => OrderingTerm(expression: t.id),
      ]);
  }

  /// 全部未删除规则的查询（口径见 [watchAll]：不带 `active` 过滤）。
  SimpleSelectStatement<$RecurringTaskTable, RecurringTaskData> _allQuery() {
    return _db.select(_db.recurringTask)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(<OrderingTerm Function($RecurringTaskTable)>[
        (t) => OrderingTerm(expression: t.startMinute),
        (t) => OrderingTerm(expression: t.id),
      ]);
  }

  /// 新建一条循环任务规则。
  ///
  /// 校验全部在这里做（而不是只信 UI）：这些值直接进 CHECK 约束，界面与
  /// 仓储各挡一次，才能保证错误是「一句可读的中文」而不是 SQLite 原文。
  ///
  /// B90 新增四个**可选**命名形参（既有调用方一字不改也能编译）：
  /// · [startDate]：生效起始日 `YYYY-MM-DD`；**留空 / 空白 ⇒ 落「创建当天」**
  ///   （口径由域层 [effectiveRecurringStartDate] 定义，不许各写一份）；
  ///   B104 起再夹一道下界：**落库的有效起始日不得早于创建当日**
  ///   （`effectiveStart = max(所选起始日 ?? 创建当日, 创建当日)`）——
  ///   选了过去的日子也只是「从创建当日起生效」，不回填历史；
  /// · [endDate]：截止日 `YYYY-MM-DD`；留空 / null ⇒ 无截止日期（永久不物化截止）；
  /// · [notifyPc] / [notifyMobile]：规则级提醒开关，默认都关。
  ///
  /// 起止日期落库为**文本日期**（与 `plan_item.date`、`learning_plan.start_day`
  /// 同口径），不存 epoch —— 物化时按日历日比较，跨时区不会漂。
  Future<String> create({
    required String title,
    required int weekdayMask,
    required int startMinute,
    int durationMinutes = 30,
    String note = '',
    String? id,
    String? startDate,
    String? endDate,
    bool notifyPc = false,
    bool notifyMobile = false,
  }) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', '标题不能为空');
    }
    if (!WeekdayMask.isValid(weekdayMask)) {
      throw ArgumentError.value(weekdayMask, 'weekdayMask', '星期掩码必须在 0..127');
    }
    if (weekdayMask == WeekdayMask.none) {
      throw ArgumentError.value(weekdayMask, 'weekdayMask', '至少要选一个星期');
    }
    if (startMinute < 0 || startMinute >= minutesPerDay) {
      throw ArgumentError.value(
        startMinute,
        'startMinute',
        '起始时刻必须在 0..1439（一天中的第几分钟）',
      );
    }
    if (durationMinutes <= 0 || durationMinutes > minutesPerDay) {
      throw ArgumentError.value(
        durationMinutes,
        'durationMinutes',
        '时长必须在 1..1440 分钟',
      );
    }

    final int ts = nowMillis();
    // 「创建当日」= 这次写入的 `created_at` 落在哪个**本地**日历日。
    // 不用「今天」这个墙上时钟词：下界要跟着规则自己的诞生日走（见
    // [effectiveStartDateOf]），否则老规则会被无声地抬到今天。
    final String creationDay = isoDate(
      DateTime.fromMillisecondsSinceEpoch(ts),
    );
    // 起始日：留空 / 空白 ⇒ 创建当天；显式给了但非法 ⇒ 抛中文 ArgumentError，
    // 不静默吞成今天（那会让「填错日期」表现为「悄悄按今天算」，最难排查）。
    final String? rawStart = startDate?.trim();
    if (rawStart != null &&
        rawStart.isNotEmpty &&
        parseIsoDate(rawStart) == null) {
      throw ArgumentError.value(
        startDate,
        'startDate',
        '必须是合法的 YYYY-MM-DD 日历日',
      );
    }
    // B104（判据 A1）：新建规则的有效起始日**不得早于创建当日** ——
    // `effectiveStart = max(用户所选起始日 ?? 创建当日, 创建当日)`。
    // 用户在面板上选了一个过去的日期时，规则从创建当日起生效，
    // 不再向历史日期回填（老规则的下界见 [effectiveStartDateOf]）。
    final String requestedStart = effectiveRecurringStartDate(
      rawStart,
      creationDay,
    );
    final String resolvedStartDate = _notBefore(requestedStart, creationDay)
        ? requestedStart
        : creationDay;

    // 截止日：留空 / 空白 ⇒ NULL（无截止）。给了就必须是合法日历日，
    // 且不得早于起始日 —— 否则规则永远不会物化，用户却看不出原因。
    final String? rawEnd = endDate?.trim();
    final String? resolvedEndDate =
        (rawEnd == null || rawEnd.isEmpty) ? null : rawEnd;
    if (resolvedEndDate != null) {
      if (parseIsoDate(resolvedEndDate) == null) {
        throw ArgumentError.value(
          endDate,
          'endDate',
          '必须是合法的 YYYY-MM-DD 日历日',
        );
      }
      // 复用域层区间判定（闭区间、null 端不限），不另写字符串比较。
      if (!isWithinRecurringRange(resolvedEndDate, resolvedStartDate, null)) {
        throw ArgumentError.value(endDate, 'endDate', '截止日不能早于起始日');
      }
    }

    final String deviceId = await _oplog.resolveDeviceId();
    final String rowId = id ?? uuidV7();
    await _oplog.writeWithOplog<void>(
      table: TableNames.recurringTask,
      id: rowId,
      changedFields: <String, Object?>{
        'title': trimmed,
        'weekday_mask': weekdayMask,
        'start_minute': startMinute,
        'duration_minutes': durationMinutes,
        'start_date': resolvedStartDate,
        'end_date': resolvedEndDate,
        'notify_pc': notifyPc ? 1 : 0,
        'notify_mobile': notifyMobile ? 1 : 0,
      },
      write: () => _db.into(_db.recurringTask).insert(
        RecurringTaskCompanion.insert(
          id: rowId,
          title: trimmed,
          weekdayMask: weekdayMask,
          startMinute: startMinute,
          durationMinutes: Value(durationMinutes),
          note: Value(note.trim()),
          startDate: Value(resolvedStartDate),
          endDate: Value(resolvedEndDate),
          notifyPc: Value(notifyPc ? 1 : 0),
          notifyMobile: Value(notifyMobile ? 1 : 0),
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );
    return rowId;
  }

  /// 就地修改一条循环任务规则（B93 · A3）。
  ///
  /// 与 [create] 的三点差异都是刻意的：
  /// · [startDate] 留空 / null ⇒ 落 **NULL**（不是「今天」）。「建规则默认今天」
  ///   只适用于新行；改规则时若照样按今天算，一条 v13 之前的老规则（`start_date`
  ///   为 NULL = 不限制起点）只要被编辑一次就会被悄悄钉到编辑当天。
  /// · 行不存在 / 已软删 ⇒ 抛 [StateError]，**绝不**改走插入分支：调用方给的
  ///   [id] 是身份，静默插入会把「编辑」变成「复制出一份」，用户会看到两条规则。
  /// · 只写**真的变了**的列（口径同 `PlanItemRepository._patch`）：变化集合为空
  ///   ⇒ 直接返回，不落空 oplog、不动 `updated_at` / `rev`。
  ///
  /// 校验文案与 [create] 逐字一致，避免「同样的错在新建和编辑时是两句话」。
  ///
  /// **不回溯物化**：已生成的实例与计划条目保持原样（与 [setActive] 同口径），
  /// 否则改个标题就会把今天已经排进时间轴的条目抽走。[active] 传 `false` 同样
  /// 只影响**后续**物化，已生成的实例保留（表注释口径，与 [setActive] 一致）。
  /// `createdAt` 与 [id] 不变。
  Future<void> update(
    String id, {
    required String title,
    String note = '',
    required int weekdayMask,
    required int startMinute,
    required int durationMinutes,
    String? startDate,
    String? endDate,
    bool notifyPc = false,
    bool notifyMobile = false,
    bool active = true,
  }) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(title, 'title', '标题不能为空');
    }
    if (!WeekdayMask.isValid(weekdayMask)) {
      throw ArgumentError.value(weekdayMask, 'weekdayMask', '星期掩码必须在 0..127');
    }
    if (weekdayMask == WeekdayMask.none) {
      throw ArgumentError.value(weekdayMask, 'weekdayMask', '至少要选一个星期');
    }
    if (startMinute < 0 || startMinute >= minutesPerDay) {
      throw ArgumentError.value(
        startMinute,
        'startMinute',
        '起始时刻必须在 0..1439（一天中的第几分钟）',
      );
    }
    if (durationMinutes <= 0 || durationMinutes > minutesPerDay) {
      throw ArgumentError.value(
        durationMinutes,
        'durationMinutes',
        '时长必须在 1..1440 分钟',
      );
    }

    // 起始日：与 create 不同 —— 留空 / 空白 ⇒ NULL（不落「今天」），
    // 显式给了但非法照旧抛中文 ArgumentError，不静默吞成 NULL。
    final String? rawStart = startDate?.trim();
    final String? resolvedStartDate =
        (rawStart == null || rawStart.isEmpty) ? null : rawStart;
    if (resolvedStartDate != null && parseIsoDate(resolvedStartDate) == null) {
      throw ArgumentError.value(
        startDate,
        'startDate',
        '必须是合法的 YYYY-MM-DD 日历日',
      );
    }

    // 截止日：留空 / 空白 ⇒ NULL（无截止）。给了就必须合法且不早于起始日；
    // 起始日为 NULL（不限制起点）时域层区间判定视为不限，天然通过。
    final String? rawEnd = endDate?.trim();
    final String? resolvedEndDate =
        (rawEnd == null || rawEnd.isEmpty) ? null : rawEnd;
    if (resolvedEndDate != null) {
      if (parseIsoDate(resolvedEndDate) == null) {
        throw ArgumentError.value(
          endDate,
          'endDate',
          '必须是合法的 YYYY-MM-DD 日历日',
        );
      }
      if (!isWithinRecurringRange(resolvedEndDate, resolvedStartDate, null)) {
        throw ArgumentError.value(endDate, 'endDate', '截止日不能早于起始日');
      }
    }

    final String trimmedNote = note.trim();
    final int pcValue = notifyPc ? 1 : 0;
    final int mobileValue = notifyMobile ? 1 : 0;
    final int activeValue = active ? 1 : 0;

    // 先读旧行算差集：changed_fields 必须是**真变化**，否则「打开表单点保存」
    // 也会往 oplog 里灌一批同值记录，对端白白收敛一轮。
    final RecurringTaskData? row = await (_db.select(_db.recurringTask)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) {
      throw StateError('recurring_task $id 不存在');
    }
    if (row.deletedAt != null) {
      throw StateError('recurring_task $id 已删除，不能就地修改');
    }

    final Map<String, Object?> changedFields = <String, Object?>{};
    if (row.title != trimmed) {
      changedFields['title'] = trimmed;
    }
    if (row.note != trimmedNote) {
      changedFields['note'] = trimmedNote;
    }
    if (row.weekdayMask != weekdayMask) {
      changedFields['weekday_mask'] = weekdayMask;
    }
    if (row.startMinute != startMinute) {
      changedFields['start_minute'] = startMinute;
    }
    if (row.durationMinutes != durationMinutes) {
      changedFields['duration_minutes'] = durationMinutes;
    }
    if (row.startDate != resolvedStartDate) {
      changedFields['start_date'] = resolvedStartDate;
    }
    if (row.endDate != resolvedEndDate) {
      changedFields['end_date'] = resolvedEndDate;
    }
    if (row.notifyPc != pcValue) {
      changedFields['notify_pc'] = pcValue;
    }
    if (row.notifyMobile != mobileValue) {
      changedFields['notify_mobile'] = mobileValue;
    }
    if (row.active != activeValue) {
      changedFields['active'] = activeValue;
    }
    if (changedFields.isEmpty) {
      return;
    }

    final String deviceId = await _oplog.resolveDeviceId();
    final int ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: TableNames.recurringTask,
      id: id,
      changedFields: changedFields,
      write: () async {
        // 事务内重读只为拿最新 `rev`（并发写可能已 bump），口径同 `_patch`。
        final RecurringTaskData? fresh = await (_db.select(_db.recurringTask)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (fresh == null) {
          throw StateError('recurring_task $id 不存在');
        }
        await (_db.update(_db.recurringTask)..where((t) => t.id.equals(id)))
            .write(
              RecurringTaskCompanion(
                title: row.title != trimmed
                    ? Value(trimmed)
                    : const Value.absent(),
                note: row.note != trimmedNote
                    ? Value(trimmedNote)
                    : const Value.absent(),
                weekdayMask: row.weekdayMask != weekdayMask
                    ? Value(weekdayMask)
                    : const Value.absent(),
                startMinute: row.startMinute != startMinute
                    ? Value(startMinute)
                    : const Value.absent(),
                durationMinutes: row.durationMinutes != durationMinutes
                    ? Value(durationMinutes)
                    : const Value.absent(),
                startDate: row.startDate != resolvedStartDate
                    ? Value<String?>(resolvedStartDate)
                    : const Value.absent(),
                endDate: row.endDate != resolvedEndDate
                    ? Value<String?>(resolvedEndDate)
                    : const Value.absent(),
                notifyPc: row.notifyPc != pcValue
                    ? Value(pcValue)
                    : const Value.absent(),
                notifyMobile: row.notifyMobile != mobileValue
                    ? Value(mobileValue)
                    : const Value.absent(),
                active: row.active != activeValue
                    ? Value(activeValue)
                    : const Value.absent(),
                updatedAt: Value(ts),
                originDeviceId: Value(deviceId),
                rev: Value(fresh.rev + 1),
              ),
            );
      },
    );
  }

  /// 启用 / 停用一条规则。
  ///
  /// 停用只影响**后续**物化：已经生成的实例行与计划条目都保留，
  /// 否则「今天已经排进去的时段」会因为点了停用而从今日计划里消失。
  Future<void> setActive(String id, bool active) {
    return _oplog.writeWithOplog<void>(
      table: TableNames.recurringTask,
      id: id,
      changedFields: <String, Object?>{'active': active ? 1 : 0},
      write: () async {
        final int ts = nowMillis();
        await (_db.update(_db.recurringTask)..where((t) => t.id.equals(id)))
            .write(
              RecurringTaskCompanion(
                active: Value(active ? 1 : 0),
                updatedAt: Value(ts),
              ),
            );
      },
    );
  }

  /// 软删一条规则（写 `deleted_at` 墓碑，绝不物理删除）。
  ///
  /// oplog 按项目统一约定记 `op=delete` + `{"deleted_at": ts}`
  /// （与 `PlanItemRepository.softDelete` 一致）：对端要收敛的是「这行没了」。
  Future<void> archive(String id) async {
    final int ts = nowMillis();
    await _oplog.writeWithOplog<void>(
      table: TableNames.recurringTask,
      id: id,
      isDelete: true,
      deletedAt: ts,
      write: () async {
        await (_db.update(_db.recurringTask)..where((t) => t.id.equals(id)))
            .write(
              RecurringTaskCompanion(
                active: const Value(0),
                deletedAt: Value(ts),
                updatedAt: Value(ts),
              ),
            );
      },
    );
  }

  /// 规则的实际生效**下界**（物化时用；也是「这条规则从哪天开始算数」的答案）。
  ///
  /// B104（需求 3「循环任务不做历史回填」）口径：
  ///   · `start_date` 为空（v13 之前建的老规则）⇒ 下界 = 该规则的 `created_at` 当日；
  ///   · `start_date` 有值 ⇒ 下界 = max(`start_date`, `created_at` 当日) ——
  ///     起始日早于创建日时以创建日为准（不回填到规则诞生之前）。
  ///
  /// 「创建日」取 `created_at`（Unix 毫秒）换算出的**本地**日历日，**不是**「今天」：
  /// 老规则要能继续补记它创建日之后的日期（派工书 §4.3-4：编辑老规则不得把下界
  /// 抬到今天）。新建规则在 [create] 里已经把 `start_date` 夹到「≥ 创建当日」，
  /// 所以两条路径的下界是同一套口径。
  String effectiveStartDateOf(RecurringTaskData task) {
    final String creationDay = isoDate(
      DateTime.fromMillisecondsSinceEpoch(task.createdAt),
    );
    final String? start = task.startDate;
    if (start == null) {
      return creationDay;
    }
    // 复用域层区间判定取「较晚的那个」：`start` 落在 [创建日, ∞) 内就取它。
    // 非法日期同样落在这里 ⇒ 退回创建日（脏数据不能把历史回填放开）。
    return _notBefore(start, creationDay) ? start : creationDay;
  }

  /// 把某一天该跑的任务物化成计划条目，返回**本次新建**的条数。
  ///
  /// 重复调用安全：已物化过的 `(task_id, date)` 直接跳过，返回 0。
  /// 它**只增不删** —— 停用规则不会撤掉已经生成的条目（见 [setActive]）。
  ///
  /// B90：逐条判断的**第一道**是生效日期区间（[startDate]/[endDate]），
  /// 发生在星期掩码之前 —— 区间外的日子连「星期几命中」都不该算，
  /// 否则「截止日之后恰好又是周一」会照样排出来。
  /// 区间判定复用域层 [isWithinRecurringRange]（闭区间、null 端不限、
  /// 非法日期判 false），core_data 与 UI 共用一份，不许在这里重写。
  ///
  /// B104：区间判定的**下界**改用 [effectiveStartDateOf]（= 规则的实际生效起点），
  /// 不再是 `start_date` 原值。下界之前的日子**一律不物化** ——
  /// 这就是「新建循环任务不再向计划主页面回填历史日期」。
  /// 已物化出来的历史行**不删**（只增不删，见本方法文档），只是不再新增。
  Future<int> materializeDate(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      throw ArgumentError.value(date, 'date', '必须是合法的 YYYY-MM-DD 日历日');
    }

    // 外层只给「整天一个事务」的边界，**不**记账：账本由内部逐笔写
    // （plan_item 由 createScheduled 记，occurrence 由 _materializeOne 记）。
    return _oplog.writeLocal<int>(
      write: () async {
        final List<RecurringTaskData> tasks = await listActive();
        var created = 0;
        for (final task in tasks) {
          // ① 生效日期区间：下界 = 规则的实际生效起点（老规则 = 创建当日，
          //    起始日早于创建日的规则 = 创建当日），上界 = `end_date`。
          //    落在下界之前的日子直接跳过 —— 不再回填历史。
          if (!isWithinRecurringRange(
            date,
            effectiveStartDateOf(task),
            task.endDate,
          )) {
            continue;
          }
          // ② 星期掩码。
          if (!WeekdayMask.includes(task.weekdayMask, parsed.weekday)) {
            continue;
          }
          // 脏数据防御：CHECK 已挡住越界值，这里再挡一次，避免
          // formatMinuteOfDay 在运行期抛异常把整天物化搞挂。
          if (task.startMinute < 0 || task.startMinute >= minutesPerDay) {
            continue;
          }
          final bool materialized = await _materializeOne(task, date);
          if (materialized) {
            created += 1;
          }
        }
        return created;
      },
    );
  }

  /// 物化单条任务；已存在返回 false。
  ///
  /// 顺序刻意是「先查 → 建 plan_item → 写实例行」，三步在同一个事务里：
  /// 任何一步抛异常都会整体回滚，不会留下「实例行在、计划条目不在」的孤儿，
  /// 也不会出现「计划条目在、实例行不在」导致下次重复物化的情况。
  Future<bool> _materializeOne(RecurringTaskData task, String date) async {
    // 存在性判定**刻意不过滤 `deleted_at`**，墓碑行同样算「已物化」：
    // `recurring_occurrence` 上的
    // `CONSTRAINT recurring_occurrence_task_date_unique UNIQUE (task_id, date)`
    // 是**整表唯一**约束（packages/core_db/lib/src/tables.dart:1117-1119，
    // 没有 `WHERE deleted_at IS NULL` 偏条件），墓碑行仍占着 (task_id, date)
    // 这个槽位。若在这里按 `deletedAt.isNull()` 过滤、再走「建行」分支，
    // 插入必然撞唯一约束并把当天整批物化回滚 —— 表现就是「一天全排不出来」。
    // 因此：查到的行不论 live 还是墓碑，一律视为已物化。
    // 「删掉的实例不再复活」由 `PlanItemRepository.softDelete` 联动软删
    // occurrence 保证，两边配合才不会在右栏出现重复条目。
    final RecurringOccurrenceData? existing = await (_db.select(
      _db.recurringOccurrence,
    )..where((t) => t.taskId.equals(task.id) & t.date.equals(date)))
        .getSingleOrNull();
    if (existing != null) {
      return false;
    }

    // 单位契约：`planned_start` / `planned_end` 是**当日分钟数（0–1439）**，
    // 与桌面端时间轴（apps/desktop/.../timeline/slot_state.dart）同口径。
    // 早先这里写的是 epoch 毫秒 —— 时间轴会把它夹到 1440 后整行丢弃，
    // 物化出来的条目永远不上网格。
    // startMinute 已在上游校验落在 0..1439，durationMinutes >= 1，
    // 因此夹值后的 plannedEnd 恒 > plannedStart（相等会让行在网格里不可见）。
    final int rawEnd = task.startMinute + task.durationMinutes;
    final int plannedEnd = rawEnd > minutesPerDay ? minutesPerDay : rawEnd;

    final String planItemId = await _planItem.createScheduled(
      date: date,
      title: task.title,
      detail: task.note,
      plannedStart: task.startMinute,
      plannedEnd: plannedEnd,
      estMinutes: task.durationMinutes,
      sourceId: task.id,
      // B44：来源标注，网格据此给循环任务实例上独立底色。
      originRef: 'recurring:${task.id}',
    );

    // B90 · D-1：规则勾了任一通道 ⇒ 为**物化出的这条 plan_item** 写提醒。
    // 提醒的锚点只能是 `plan_item`（`target_type` 不新增取值、不改 CHECK），
    // 因此这里必须先有 planItemId。`remindAt` = 当天日期 + `start_minute`
    // 折算的本地毫秒（与桌面端 `reminder_time.dart` 同口径，见 support.remindAtMillis）。
    // 两通道都关时**完全不碰** reminder 表（连查都不查）。
    if (task.notifyPc != 0 || task.notifyMobile != 0) {
      final int? remindAt = remindAtMillis(
        date: date,
        startMinute: task.startMinute,
      );
      if (remindAt != null) {
        await _reminder.upsertForPlanItem(
          planItemId: planItemId,
          remindAt: remindAt,
          notifyPc: task.notifyPc != 0,
          notifyMobile: task.notifyMobile != 0,
        );
      }
    }

    final int ts = nowMillis();
    final String deviceId = await _oplog.resolveDeviceId();
    // 单次插入落一笔 oplog。外层 `materializeDate` 的 writeLocal 只提供
    // 「整天一个事务」的边界，本身不记账，因此不会重复落痕。
    final String occurrenceId = uuidV7();
    await _oplog.writeWithOplog<void>(
      table: TableNames.recurringOccurrence,
      id: occurrenceId,
      changedFields: <String, Object?>{
        'task_id': task.id,
        'date': date,
        'plan_item_id': planItemId,
      },
      write: () => _db.into(_db.recurringOccurrence).insert(
        RecurringOccurrenceCompanion.insert(
          id: occurrenceId,
          taskId: task.id,
          date: date,
          planItemId: Value(planItemId),
          createdAt: ts,
          updatedAt: ts,
          originDeviceId: deviceId,
        ),
      ),
    );
    return true;
  }

  /// 订阅某一天的循环任务实例（连同规则行）。
  Stream<List<RecurringOccurrenceView>> watchOccurrencesByDate(String date) {
    return _occurrenceQuery(date).watch().map(_toViews);
  }

  /// 读取某一天的循环任务实例（连同规则行）。
  Future<List<RecurringOccurrenceView>> listOccurrencesByDate(String date) async {
    final List<TypedResult> rows = await _occurrenceQuery(date).get();
    return _toViews(rows);
  }

  JoinedSelectStatement<HasResultSet, dynamic> _occurrenceQuery(String date) {
    if (parseIsoDate(date) == null) {
      throw ArgumentError.value(date, 'date', '必须是合法的 YYYY-MM-DD 日历日');
    }
    return _db.select(_db.recurringOccurrence).join(<Join>[
      innerJoin(
        _db.recurringTask,
        _db.recurringTask.id.equalsExp(_db.recurringOccurrence.taskId),
      ),
    ])
      ..where(
        _db.recurringOccurrence.date.equals(date) &
            _db.recurringOccurrence.deletedAt.isNull() &
            _db.recurringTask.deletedAt.isNull(),
      )
      ..orderBy(<OrderingTerm>[
        OrderingTerm(expression: _db.recurringTask.startMinute),
        OrderingTerm(expression: _db.recurringOccurrence.id),
      ]);
  }

  List<RecurringOccurrenceView> _toViews(List<TypedResult> rows) {
    return <RecurringOccurrenceView>[
      for (final row in rows)
        RecurringOccurrenceView(
          task: row.readTable(_db.recurringTask),
          occurrence: row.readTable(_db.recurringOccurrence),
        ),
    ];
  }
}