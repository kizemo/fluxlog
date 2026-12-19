// =============================================================================
// B93 · 计划条目编辑对话框的共享落库
// =============================================================================
// 为什么要单独一个文件（B93 · B5）：
//   「任务详情窗」原先只有 `day_grid._openDetail` 一个调用方，落库逻辑就直接写在
//   那段闭包里。B93 之后日志主页面（W3）也要用同一个窗，落库再复制一份必然漂移
//   —— 尤其是「只写确实变了的列」和「没时刻就不写 reminder」这两条语义。
//
// 口径逐条搬自 `day_grid._openDetail`（B6 要求行为逐字不变）：
//   · 只写**确实变了**的列，没改的字段不落库，避免凭空多出 oplog 条目；
//   · 回填（`result_note`）在未来日一律不落（窗里已禁用，这里再拦一道）；
//   · 删除走 `TimelineStore.deletePlanItem`：条目软删 + 来源记录撤回 + 提醒落墓碑。
//
// 提醒的写入口径（B5 / B79 / D-2）：
//   · 新的开始时刻为空 ⇒ **没有提醒时刻**，既有活提醒一律落墓碑（不留指向「未排
//     时段」条目的提醒，否则进程重启后还会弹一次）；
//   · 开始时刻非空 ⇒ 通道取 `result.notifyPc` / `result.notifyMobile`；
//     两通道都关 = 撤销（`upsertForPlanItem` 的墓碑分支）；
//   · 值没变就不写 —— 与其它列的「没改不落库」保持同一语义。
//
// 失败不静默（B5 最后一条）：整段 try/catch 之后返回 `false`，调用方负责提示
// （`day_grid` 把它转成既有的 SnackBar 通道）。提醒本身也**不**降级成 debugPrint：
// 它是本次提交的一部分，写不进去就该让用户知道。
//
// B95 · W2：时刻列的落库口径从「清空 ⇒ 什么都不写」改成三条分支（见函数体内
//   的注释）：已排条目清空 ⇒ 调 `TimelineStore.clearSchedule`（两列同时置 NULL，
//   行不删）；未排条目未选 ⇒ 仍是什么都不写（保持未排期）；选了 ⇒ `reschedule`。
//   **提醒口径一字未动**（`_syncReminder` 原样）：时刻为空 ⇒ 不新建提醒，既有
//   活提醒落墓碑。
// =============================================================================

// `hide remindAtMillis`：`core_data` 与 desktop 侧 `reminders/reminder_time.dart`
// 导出了同名函数（口径一致）。这里要的是 desktop 侧那份（B79 契约，与
// `plan_item_reminder.dart` 同一写法），故显式隐藏仓储层那份。
import 'package:core_data/core_data.dart' hide remindAtMillis;
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../reminders/plan_item_reminder.dart' show notifyReminderChanged;
import '../../reminders/reminder_time.dart';
import 'plan_item_detail_dialog.dart';
import 'slot_state.dart';
import 'timeline_store.dart';

/// 把「计划条目编辑对话框」的返回值落库：改 `plan_item` + upsert reminder。
///
/// 返回 `true` = 已落库；`false` = 落库失败（调用方负责提示）。
///
/// [todayIso] 是调用方的「今天」（本地 `YYYY-MM-DD`），用于「未来日不落回填」的
/// 守卫。传 `null` 视为非未来日 —— 只有拿不到今天的调用方才该这么传。
///
/// 注意 [item] 的类型：契约原文写的是 `PlanItem`（`core_domain` 实体），但唯一
/// 的生产调用方 `day_grid._openDetail` 手上是网格行快照 `PlanItemData`（drift 行），
/// 且它才是各列旧值的权威来源（`result` 的比对全按它）。这里取 `PlanItemData`，
/// 免去一层无意义的实体映射。
Future<bool> savePlanItemDetails({
  required WidgetRef ref,
  required PlanItemData item,
  required PlanItemDetailResult result,
  String? todayIso,
}) async {
  try {
    final FluxLogRepositories repos = ref.read(repositoriesProvider);
    final TimelineStore store = TimelineStore(repos);
    if (result.delete) {
      // 连带撤销回填行的来源记录（打卡 / 学习进度）：网格里这一行是打卡或学习
      // 回填出来的，删掉它就得把那次打卡、那次学习一起撤回，否则库里留着的记录
      // 和用户看到的网格会长期对不上（B48）。提醒落墓碑也在这条路径里。
      await store.deletePlanItem(item.id);
      return true;
    }
    if (result.title != null && result.title != item.title) {
      await repos.planItem.setTitle(item.id, result.title!);
    }
    if (result.detail != item.detail) {
      await repos.planItem.setDetail(item.id, result.detail);
    }
    if (result.quadrant != Quadrant.fromCode(item.quadrant)) {
      await repos.planItem.setQuadrant(item.id, result.quadrant);
    }
    // 未来日只拦回填：回填是「做完了」的产物，预排日不该有。
    final bool isFuture = todayIso != null && item.date.compareTo(todayIso) > 0;
    if (!isFuture && result.resultNote != item.resultNote) {
      await repos.planItem.setResultNote(item.id, result.resultNote);
    }
    // 时刻：B95 · W2 的两条分支（原 D-①/D-② 的根因都在这里）。
    //   ① 原条目**已排时刻**、用户在窗里清空 ⇒ 调 `clearSchedule`：两列同时
    //      置 NULL，**行不删** ⇒ 该条回到未排期带（这正是 D-① 说的「清除后
    //      旧值仍在」）；
    //   ② 原条目**未排**、用户**未选时间** ⇒ **不写时刻列**、不落 oplog
    //      （保持未排期；D-② 的根因就是这里曾经把 09:00 写进去）；
    //   ③ 用户**选了时间** ⇒ 照既有 `reschedule` 写入（id 不变）。
    final int? start = result.startMinute;
    final int? end = result.endMinute;
    if (start == null) {
      if (item.plannedStart != null || item.plannedEnd != null) {
        await store.clearSchedule(item.id);
      }
      // 本来就没排期 ⇒ 什么都不写：既不改时刻列，也不凭空多出一条 oplog。
    } else {
      // 窗内保证「有开始必有结束」；万一被外部构造出「只有开始」，按一格时长
      // 补齐（与 `SlotRangeDialog` 的「零长条目没有意义」同口径），不让库里
      // 出现半截区间。
      final int resolvedEnd = end ?? start + kSlotMinutes;
      if (start != item.plannedStart || resolvedEnd != item.plannedEnd) {
        await store.reschedule(
          planItemId: item.id,
          startMinute: start,
          endMinute: resolvedEnd,
        );
      }
    }
    await _syncReminder(repos: repos, item: item, result: result);
    return true;
  } on Object catch (error) {
    debugPrint('b93.plan_detail.save.error=$error');
    return false;
  }
}

/// 落库失败时抛给调用方的信号。
///
/// `savePlanItemDetails` 自己**不**抛异常（它返 `false`，因为它的其他调用方可能
/// 只想要一个布尔结果）；`day_grid._openDetail` 在 `_write` 闭包里把它抛出来，
/// 好让既有的 `_write` 错误通道给出 SnackBar，而不是静默吞掉（B5）。
class PlanItemDetailSaveException implements Exception {
  const PlanItemDetailSaveException();
}

/// 让 `reminder` 表与本次提交的勾选一致；值没变就不写。
Future<void> _syncReminder({
  required FluxLogRepositories repos,
  required PlanItemData item,
  required PlanItemDetailResult result,
}) async {
  // `Reminder` 在 core_db（drift 表类）与 core_domain（实体）各有一个同名符号，
  // 这里靠类型推断绕开命名冲突。
  final existing = await repos.reminder.listForTarget(
    ReminderTargetType.planItem,
    item.id,
  );
  final int? start = result.startMinute;
  if (start == null) {
    // 没有开始时刻就没有提醒时刻：既有活提醒落墓碑，不留一条指向「未排时段」
    // 条目的提醒（B79 / D-2 口径）。
    if (existing.isNotEmpty) {
      await repos.reminder.upsertForPlanItem(
        planItemId: item.id,
        remindAt: 0,
        notifyPc: false,
        notifyMobile: false,
      );
      notifyReminderChanged();
    }
    return;
  }
  final int? remindAt = remindAtMillis(date: item.date, startMinute: start);
  if (remindAt == null) {
    // 日期串解析失败：没有可用的触发时刻，什么都不写（也不清除既有行 ——
    // 那是数据坏了，不是用户的选择）。
    return;
  }
  final bool pc = result.notifyPc;
  final bool mobile = result.notifyMobile;
  if (existing.isEmpty) {
    if (!pc && !mobile) {
      // 没行 + 两通道都关 = 本来就没有提醒，不凭空造一条墓碑。
      return;
    }
  } else {
    final row = existing.first;
    if (row.remindAt == remindAt &&
        row.notifyPc == pc &&
        row.notifyMobile == mobile) {
      // 值一模一样：不写，避免多出一条无意义的 oplog。
      return;
    }
  }
  await repos.reminder.upsertForPlanItem(
    planItemId: item.id,
    remindAt: remindAt,
    notifyPc: pc,
    notifyMobile: mobile,
  );
  notifyReminderChanged();
}
