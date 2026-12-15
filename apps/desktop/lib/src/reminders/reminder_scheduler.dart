// =============================================================================
// B79 · 提醒调度器（PC 气泡 + 手机排期同步）
// =============================================================================
// 约束（派工书 §3.5 / §3.6）：
//
//  * 启动后立刻查一次、之后每分钟查一次 `dueAt(now)`；到点且勾了 PC 的条目走
//    `pc_notify.bubble`，**成功后**才 `markFired`；
//  * 同一条提醒不重复弹：`dueAt` 只返回 `last_fired_at IS NULL` 的行，已触发过的
//    天然不会再次进入 due 集合；进程内 `_fired` 集合只是兜底保险（`markFired`
//    未落库或失败时同一进程内不重弹）；
//  * 原生没实现时抛 `MissingPluginException`：捕获、`debugPrint`、不冒泡，并把
//    PC 通道标记为不可用（否则每分钟刷一行同样的错误）；
//  * 手机排期按「未来 7 天、enabled、未墓碑、notifyMobile=1」全量
//    `cancel` + `schedule`；**原生不读 DB**，窗口由这边算。
//
// 纯 Dart 可测：时钟、两个通道、平台判断全部可注入。
// =============================================================================

import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../notification_init.dart';
import 'plan_item_reminder.dart';
import 'reminder_time.dart';

/// 手机排期的窗口长度：未来 7 天。
const int kMobileScheduleWindowMs = 7 * 24 * 60 * 60 * 1000;

/// 计划条目提醒的进程内调度器。
class ReminderScheduler {
  /// 创建调度器。
  ///
  /// [pcChannel] / [mobileChannel] / [clock] / [isAndroid] / [pollInterval] 只
  /// 用于测试注入；生产路径全部走默认值。
  ReminderScheduler({
    required this.repos,
    this.pcChannel = kPcNotifyMethodChannel,
    this.mobileChannel = kNotificationMethodChannel,
    DateTime Function()? clock,
    bool? isAndroid,
    this.pollInterval = const Duration(minutes: 1),
    String Function(String eventType)? contactEventLabel,
  })  : _clock = clock ?? DateTime.now,
        _isAndroidOverride = isAndroid,
        _contactEventLabel =
            contactEventLabel ?? AppLocalizations.zh.contactEventTypeLabel;

  /// 仓储集合（`reminder` / `db`，以及 B94 起的 `contactEvent`）。
  final FluxLogRepositories repos;

  final MethodChannel pcChannel;
  final MethodChannel mobileChannel;
  final DateTime Function() _clock;
  final bool? _isAndroidOverride;
  final Duration pollInterval;

  /// 联系人事件类型名（`birthday` / `anniversary`）→ 可读文案。
  ///
  /// 纯 Dart 层拿不到 `BuildContext`，默认用中文静态实例；测试可注入假实现，
  /// 避免把 l10n 的语言态耦合进调度器。
  final String Function(String eventType) _contactEventLabel;

  Timer? _timer;

  /// 本进程内已经弹过的提醒 id。
  final Set<String> _fired = <String>{};

  /// 原生 PC 通道缺失：整个进程内不再尝试（旧安装包 / 非桌面平台）。
  bool _pcUnavailable = false;

  /// 没查到时给的通知标题（语言中立，避免把 l10n 拖进纯 Dart 层）。
  static const String fallbackTitle = 'FluxLog';

  /// 只允许 uuid 形状的目标 id 拼进 SQL（`customSelect` 不接受命名变量时
  /// 的最后一道闸；实际值来自本库自增的 uuidV7，正常永远命中）。
  static final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  bool get _isAndroid =>
      _isAndroidOverride ?? defaultTargetPlatform == TargetPlatform.android;

  /// 启动：挂变更回调 → 立刻查一次 → 起每分钟定时器 → 同步手机排期。
  Future<void> start() async {
    _timer?.cancel();
    bindReminderChangeCallback(onRemindersChanged);
    _timer = Timer.periodic(pollInterval, (_) {
      unawaited(tick());
    });
    await tick();
    await syncMobileSchedules();
  }

  /// 停止定时器并解绑变更回调。
  void stop() {
    _timer?.cancel();
    _timer = null;
    bindReminderChangeCallback(null);
  }

  /// 提醒增删改后的重排入口（由 `notifyReminderChanged` 触发）。
  void onRemindersChanged() {
    unawaited(syncMobileSchedules());
  }

  /// 查一次到期提醒。
  ///
  /// 只处理「勾了 PC + 当前不是 Android + 通道可用」的那部分；手机通知由原生
  /// 预先排好，这里不重复触发，也不替它 `markFired`。
  Future<void> tick() async {
    final int now = _clock().millisecondsSinceEpoch;
    final List<Reminder> due;
    try {
      due = await repos.reminder.dueAt(now);
    } on Object catch (error) {
      debugPrint('b79.reminder.due.error=$error');
      return;
    }
    for (final Reminder reminder in due) {
      if (_isAndroid || !reminder.notifyPc || _pcUnavailable) {
        continue;
      }
      if (_fired.contains(reminder.id)) {
        continue;
      }
      final String title = await _titleFor(reminder);
      String? reply;
      try {
        reply = await pcChannel.invokeMethod<String>(
          kPcNotifyBubbleMethod,
          <String, Object?>{
            'title': title,
            'body': hhmmOf(reminder.remindAt),
          },
        );
      } on MissingPluginException catch (error) {
        // 原生没实现（旧包 / 非 Windows）：本进程内不再重试，免得每分钟刷屏。
        _pcUnavailable = true;
        debugPrint('b79.reminder.pc.unavailable=$error');
        continue;
      } on Object catch (error) {
        // 原生走 `result->Error` 时这里表现为 `PlatformException`；同样不写库。
        debugPrint('b79.reminder.pc.error=${reminder.id} $error');
        continue;
      }
      if (reply != 'OK') {
        // B79 缺陷修复：原生只把**真正投递成功**的调用回成字面 "OK"
        // （失败回 `result->Error`；老实现把 "ERR:xxx" 当成功值回传）。
        // `null` / `"ERR:..."` / 其它任何值都判失败：不写 `last_fired_at`、
        // 不进 `_fired`，下一 tick 自然重试。
        debugPrint('b79.reminder.pc.failed=${reminder.id} reply=$reply');
        continue;
      }
      _fired.add(reminder.id);
      try {
        await repos.reminder.markFired(reminder.id, now);
      } on Object catch (error) {
        debugPrint('b79.reminder.mark.error=$error');
      }
    }
    // B94 / B6.1：联系人纪念日在 reminder 循环之后单独走一条路径，
    // 不改 `reminder` 表、不 `markFired`，只按「当天」去重。
    await _tickContactEvents(now);
  }

  /// 把未来 7 天的手机提醒全量重排：先 `cancel` 再 `schedule`。
  ///
  /// 桌面端直接返回：**不碰**手机通道，桌面构建的行为必须零改动。
  Future<void> syncMobileSchedules() async {
    if (!_isAndroid) {
      return;
    }
    final int now = _clock().millisecondsSinceEpoch;
    final int until = now + kMobileScheduleWindowMs;
    final List<dynamic> rows;
    try {
      rows = await repos.db.customSelect(
        'SELECT r.id AS id, r.remind_at AS remind_at, p.title AS title '
        'FROM reminder r LEFT JOIN plan_item p ON p.id = r.target_id '
        'WHERE r.deleted_at IS NULL AND r.enabled = 1 '
        'AND r.notify_mobile = 1 AND r.remind_at > $now '
        'AND r.remind_at <= $until ORDER BY r.remind_at ASC',
      ).get();
    } on Object catch (error) {
      debugPrint('b79.reminder.mobile.query.error=$error');
      return;
    }
    for (final dynamic row in rows) {
      final String id = row.read<String>('id') as String;
      final int at = row.read<int>('remind_at') as int;
      final String raw = (row.read<String?>('title') as String?) ?? '';
      final String title = raw.trim().isEmpty ? fallbackTitle : raw.trim();
      await _sendMobile('cancel', <String, Object?>{'id': id});
      await _sendMobile('schedule', <String, Object?>{
        'id': id,
        'atMs': at,
        'title': title,
        'body': hhmmOf(at),
      });
    }
    // B94 / B6.2：联系人纪念日走独立 id 前缀，与 plan_item 提醒互不覆盖。
    await _syncContactEventSchedules(now);
  }

  /// B94 / B6.1：PC 气泡通道中的联系人纪念日分支。
  ///
  /// 触发条件：`notifyPc` + `remindMinute != null` + 非 Android + 通道可用 +
  /// 今天的提醒时刻已到。**不写库**，去重键 `contact-event:{id}:{yyyyMMdd}`。
  Future<void> _tickContactEvents(int now) async {
    if (_isAndroid || _pcUnavailable) {
      return;
    }
    final DateTime today = _clock();
    final List<ContactEvent> events;
    try {
      events =
          await repos.contactEvent.listForMonthDay(today.month, today.day);
    } on Object catch (error) {
      debugPrint('b94.reminder.contact.due.error=$error');
      return;
    }
    if (events.isEmpty) {
      return;
    }
    final String todayKey = _ymd(today);
    final int midnight = DateTime(today.year, today.month, today.day)
        .millisecondsSinceEpoch;
    for (final ContactEvent event in events) {
      if (!event.notifyPc) {
        continue;
      }
      final int? minute = event.remindMinute;
      if (minute == null) {
        continue;
      }
      final int at = midnight + minute * 60 * 1000;
      if (at > now) {
        continue;
      }
      final String dedupe = 'contact-event:${event.id}:$todayKey';
      if (_fired.contains(dedupe)) {
        continue;
      }
      final String title =
          '${event.contactName}·${_contactEventLabel(event.eventType)}';
      String? reply;
      try {
        reply = await pcChannel.invokeMethod<String>(
          kPcNotifyBubbleMethod,
          <String, Object?>{'title': title, 'body': hhmmOf(at)},
        );
      } on MissingPluginException catch (error) {
        _pcUnavailable = true;
        debugPrint('b94.reminder.contact.pc.unavailable=$error');
        return;
      } on Object catch (error) {
        debugPrint('b94.reminder.contact.pc.error=${event.id} $error');
        continue;
      }
      if (reply != 'OK') {
        debugPrint('b94.reminder.contact.pc.failed=${event.id} reply=$reply');
        continue;
      }
      _fired.add(dedupe);
    }
  }

  /// B94 / B6.2：未来 7 天的联系人纪念日排期（仅 Android 通道）。
  ///
  /// 2 月 29 日在非闰年**没有对应日期**，循环按真实日历推进时自然跳过；
  /// `_isLeapYear` 之外的显式判断保留在 `_occurrenceAt` 里做双保险。
  Future<void> _syncContactEventSchedules(int now) async {
    final List<ContactEvent> events;
    try {
      events = await repos.contactEvent.listAll();
    } on Object catch (error) {
      debugPrint('b94.reminder.contact.query.error=$error');
      return;
    }
    if (events.isEmpty) {
      return;
    }
    final DateTime today = _clock();
    final DateTime start = DateTime(today.year, today.month, today.day);
    for (int offset = 0; offset <= 7; offset++) {
      final DateTime day =
          DateTime(start.year, start.month, start.day + offset);
      for (final ContactEvent event in events) {
        if (!event.notifyMobile) {
          continue;
        }
        final int? minute = event.remindMinute;
        if (minute == null) {
          continue;
        }
        if (event.month != day.month || event.day != day.day) {
          continue;
        }
        // 2/29 落不进非闰年的日历（`DateTime(2027, 2, 29)` 会归一成 3/1），
        // 上面的月/日比对已经排除；这里显式挡一次，防止将来换成别的日期算法。
        if (event.month == 2 && event.day == 29 && !_isLeapYear(day.year)) {
          continue;
        }
        final int at = day.millisecondsSinceEpoch + minute * 60 * 1000;
        if (at <= now || at > now + kMobileScheduleWindowMs) {
          continue;
        }
        final String id = 'contact-event:${event.id}:${_ymd(day)}';
        final String title =
            '${event.contactName}·${_contactEventLabel(event.eventType)}';
        await _sendMobile('cancel', <String, Object?>{'id': id});
        await _sendMobile('schedule', <String, Object?>{
          'id': id,
          'atMs': at,
          'title': title,
          'body': hhmmOf(at),
        });
      }
    }
  }

  static bool _isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

  /// `yyyyMMdd`（本地时区），只用于去重键与排期 id。
  static String _ymd(DateTime day) {
    final String m = day.month.toString().padLeft(2, '0');
    final String d = day.day.toString().padLeft(2, '0');
    return '${day.year}$m$d';
  }

  Future<void> _sendMobile(String method, Map<String, Object?> args) async {
    try {
      await mobileChannel.invokeMethod<String>(method, args);
    } on Object catch (error) {
      debugPrint('b79.reminder.mobile.$method.error=$error');
    }
  }

  Future<String> _titleFor(Reminder reminder) async {
    final String targetId = reminder.targetId;
    if (!_safeId.hasMatch(targetId)) {
      return fallbackTitle;
    }
    try {
      final List<dynamic> rows = await repos.db.customSelect(
        "SELECT title FROM plan_item WHERE id = '$targetId' LIMIT 1",
      ).get();
      if (rows.isEmpty) {
        return fallbackTitle;
      }
      final String? raw = rows.first.read<String?>('title') as String?;
      final String title = (raw ?? '').trim();
      return title.isEmpty ? fallbackTitle : title;
    } on Object catch (error) {
      debugPrint('b79.reminder.title.error=$error');
      return fallbackTitle;
    }
  }
}