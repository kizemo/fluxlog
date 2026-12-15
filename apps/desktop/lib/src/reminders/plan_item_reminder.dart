// =============================================================================
// B79 · 计划条目提醒的写入通道
// =============================================================================
// 三个「添加到计划」入口都只传一个 [ReminderSelection]，落库统一走这里：
//
//  * 有时刻 → `upsertForPlanItem(remindAt: plannedStart 的毫秒值)`；
//  * 没时刻 → 调用方不会调用这里（勾选框是禁用态），杜绝「勾了却悄悄丢」；
//  * 条目删除 → `clearPlanItemReminder` 落墓碑（`upsertForPlanItem` 的双 false
//    分支 = 墓碑 + rev+1），不给同步侧留一条指向已删条目的活提醒。
//
// 失败一律降级为 `debugPrint`：提醒是计划条目的附属品，不能因为提醒写不进去
// 就把「添加到计划」整条路径炸掉。
// =============================================================================

// `hide remindAtMillis`：B90 起 `core_data` 也导出了同名函数（口径一致，
// 见 `support.dart`），与本文件依赖的 `reminder_time.dart` 同名冲突。
// 这里要的是 desktop 侧 B79 契约（`reminder_scheduler_test.dart` 测的就是它），
// 故显式隐藏仓储层那份，而不是反过来改 `packages/core_data/**`。
import 'package:core_data/core_data.dart' hide remindAtMillis;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

import 'reminder_selection.dart';
import 'reminder_time.dart';

/// PC 右下角气泡的通道名，必须与 Windows 侧原生实现逐字一致。
const String kPcNotifyChannelName = 'com.fluxlog.app/pc_notify';

/// 原生 PC 气泡桥。
const MethodChannel kPcNotifyMethodChannel = MethodChannel(
  kPcNotifyChannelName,
);

/// 原生 PC 气泡的方法名。
const String kPcNotifyBubbleMethod = 'bubble';

/// 提醒集合变化后的回调。
typedef ReminderChangeCallback = void Function();

ReminderChangeCallback? _reminderChangeCallback;

/// 绑定（传 `null` 解绑）提醒变更回调。
///
/// UI 写入路径与调度器之间不互相持有引用：调度器启动时挂上，
/// `stop()` 时解绑，写入侧只管调用 [notifyReminderChanged]。
void bindReminderChangeCallback(ReminderChangeCallback? callback) {
  _reminderChangeCallback = callback;
}

/// 通知「提醒集合变了」：让调度器重排手机通知。
///
/// 没有绑定回调时是空操作（纯 Dart 单测里不会因此需要额外装置）。
void notifyReminderChanged() {
  _reminderChangeCallback?.call();
}

/// 为计划条目写入（或更新）一条提醒。
///
/// [startMinute] 为 `null` 时直接返回 —— 没有开始时刻就没有提醒时刻；调用方
/// 本该把勾选框置灰，这里再兜一次，避免坏数据落到 `remind_at = 0`。
/// [selection] 一个通道都没勾时同样直接返回：没有活动行就不该凭空造一条。
Future<void> savePlanItemReminder({
  required FluxLogRepositories repos,
  required String planItemId,
  required String date,
  required int? startMinute,
  required ReminderSelection selection,
}) async {
  if (!selection.any) {
    return;
  }
  final int? remindAt = remindAtMillis(date: date, startMinute: startMinute);
  if (remindAt == null) {
    return;
  }
  try {
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: remindAt,
      notifyPc: selection.notifyPc,
      notifyMobile: selection.notifyMobile,
    );
    notifyReminderChanged();
  } on Object catch (error) {
    debugPrint('b79.reminder.save.error=$error');
  }
}

/// 条目取消 / 删除时清掉它的提醒（落墓碑，留给同步侧）。
///
/// 双 `false` + 任意 `remindAt` 命中 `upsertForPlanItem` 的墓碑分支；传 0 只是
/// 表明「这个时刻没有意义」，不会写进任何活动行。
Future<void> clearPlanItemReminder({
  required FluxLogRepositories repos,
  required String planItemId,
}) async {
  try {
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: 0,
      notifyPc: false,
      notifyMobile: false,
    );
    notifyReminderChanged();
  } on Object catch (error) {
    debugPrint('b79.reminder.clear.error=$error');
  }
}

