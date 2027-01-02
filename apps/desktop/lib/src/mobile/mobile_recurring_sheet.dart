// =============================================================================
// 移动端循环任务弹层（B63 W2 · B）
// =============================================================================
// 新建一条循环规则：标题 / 备注 / 起始日 / 截止日 / 起始时刻 / 时长 / 重复星期 /
// 两端提醒（B90 补齐后两项）。
//
// 两条与桌面 `recurring_task_dialog.dart` 对齐的口径（**不是**新发明）：
//   1. 默认掩码 = 工作日 ∪ 创建日星期：否则「周六建一条工作日规则」今天
//      什么都排不出来，用户会以为没保存成功；
//   2. 起始时刻 < 06:00 时夹到 06:00：桌面时间轴从 06:00 起算，早于它的
//      条目在网格上无处安放。夹值前先告知，不静默改数据。
//
// B90（D-3）再对齐两条：
//   3. 起始日默认 = 今天，清空则交由仓储层落「添加当天」；截止日默认不限；
//   4. 两端提醒默认都关，勾选随本次创建一起落库。
//
// 写库只走 `repos.recurring.create` + `materializeDate(today)`，不直接执行
// `db.execute`。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../reminders/reminder_checkboxes.dart';
import '../reminders/reminder_selection.dart';
import '../widgets/time_field.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';

/// 桌面时间轴的最早可排时刻（06:00）。
///
/// 与 `apps/desktop/lib/src/widgets/recurring_task_dialog.dart` 的
/// `_timelineFirstMinute` 同一个值；移动侧不 import 桌面 widget 层，
/// 所以在这里复写一份，改值时两处一起改。
const int _kTimelineFirstMinute = 6 * 60;

/// 打开「新建循环规则」弹层。
Future<void> showMobileRecurringCreateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) => const MobileRecurringCreateSheet(),
  );
}

/// 「新建循环规则」弹层。
class MobileRecurringCreateSheet extends ConsumerStatefulWidget {
  /// 构造。
  const MobileRecurringCreateSheet({super.key});

  @override
  ConsumerState<MobileRecurringCreateSheet> createState() =>
      _MobileRecurringCreateSheetState();
}

class _MobileRecurringCreateSheetState
    extends ConsumerState<MobileRecurringCreateSheet> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _durationCtrl = TextEditingController(text: '30');

  /// 起始时刻（当天第几分钟）；默认 09:00，与原先手填框的初值一致。
  ///
  /// B93-W2（B2）：改由共用控件 [TimeField] 产出，不再手填 `HH:mm`；
  /// 清空 ⇒ null ⇒ 保存时报「起始时刻不合法」（校验规则原样保留）。
  int? _startMinute = 9 * 60;

  late final int _todayIsoWeekday;
  late int _mask;
  bool _busy = false;
  String? _error;

  /// 起始日（`YYYY-MM-DD`）；默认 = 今天（见 [initState]）。
  ///
  /// 用户清空（null）时按 D-3 语义交给仓储层落「添加当天」。
  String? _startDate;

  /// 截止日（含当天）；null = 不限。
  String? _endDate;

  /// 两端提醒；默认都关（D-3）。
  ReminderSelection _reminder = ReminderSelection.none;

  @override
  void initState() {
    super.initState();
    final String today = ref.read(todayProvider);
    _todayIsoWeekday = DateTime.parse(today).weekday;
    _mask = WeekdayMask.workdays | WeekdayMask.bitOf(_todayIsoWeekday);
    // 起始日默认取今天 —— 与下面 `materializeDate(today)` 的物化日一致。
    _startDate = today;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  /// 选起始日（[start] = true）或截止日。
  ///
  /// `showDatePicker` 要求 `initialDate` 落在 `[firstDate, lastDate]` 内：
  /// 现值空时退到起始日 → 今天，并夹进区间，避免断言炸掉。
  Future<void> _pickDate({required bool start}) async {
    if (_busy) {
      return;
    }
    final DateTime first = DateTime(2000);
    final DateTime last = DateTime(2100);
    final String? current = start ? _startDate : _endDate;
    var initial = parseIsoDate(current ?? _startDate ?? '') ?? DateTime.now();
    if (initial.isBefore(first)) {
      initial = first;
    } else if (initial.isAfter(last)) {
      initial = last;
    }
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      if (start) {
        _startDate = isoDate(picked);
      } else {
        _endDate = isoDate(picked);
      }
      _error = null;
    });
  }

  /// 清空某一端：起始日清空 = 「按添加当天」，截止日清空 = 「不限」。
  void _clearDate({required bool start}) {
    if (_busy) {
      return;
    }
    setState(() {
      if (start) {
        _startDate = null;
      } else {
        _endDate = null;
      }
      _error = null;
    });
  }

  /// 一个日期字段：`InputDecorator` + 尾部 `×`（与桌面端同观感）。
  ///
  /// [keyName] 同时派生字段键与清空键（`<keyName>-clear`）。
  Widget _dateField({
    required String keyName,
    required String label,
    required String placeholder,
    required String? value,
    required bool start,
  }) {
    return InkWell(
      key: ValueKey<String>(keyName),
      onTap: _busy ? null : () => _pickDate(start: start),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: value == null
              ? null
              : IconButton(
                  key: ValueKey<String>('$keyName-clear'),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _busy ? null : () => _clearDate(start: start),
                ),
        ),
        isEmpty: value == null,
        child: Text(value ?? placeholder),
      ),
    );
  }

  Future<void> _save() async {
    final AppLocalizations t = L10nScope.of(context);
    final String title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = t.mobileRecurringTitleRequired);
      return;
    }
    final int? parsedStart = _startMinute;
    if (parsedStart == null) {
      setState(() => _error = t.mobileRecurringStartInvalid);
      return;
    }
    final int? duration = int.tryParse(_durationCtrl.text.trim());
    if (duration == null || duration <= 0 || duration > minutesPerDay) {
      setState(() => _error = t.mobileRecurringDurationInvalid);
      return;
    }
    if (_mask == WeekdayMask.none) {
      setState(() => _error = t.mobileRecurringWeekdaysRequired);
      return;
    }

    int mask = _mask;
    final List<String> notes = <String>[];
    if (!WeekdayMask.includes(mask, _todayIsoWeekday)) {
      mask |= WeekdayMask.bitOf(_todayIsoWeekday);
      notes.add(
        t.mobileRecurringMergedWeekday(t.mobileWeekdayName(_todayIsoWeekday)),
      );
    }
    int startMinute = parsedStart;
    if (startMinute < _kTimelineFirstMinute) {
      startMinute = _kTimelineFirstMinute;
      notes.add(
        t.mobileRecurringTimeClamped(formatMinuteOfDay(_kTimelineFirstMinute)),
      );
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final RecurringTaskRepository repo = ref
          .read(repositoriesProvider)
          .recurring;
      final String id = await repo.create(
        title: title,
        weekdayMask: mask,
        startMinute: startMinute,
        durationMinutes: duration,
        note: _noteCtrl.text.trim(),
        // 起止日期与两端提醒：留空即交给仓储层按 D-3 语义处理
        // （起始日空 ⇒ 添加当天；截止日空 ⇒ 无截止）。
        startDate: _startDate,
        endDate: _endDate,
        notifyPc: _reminder.notifyPc,
        notifyMobile: _reminder.notifyMobile,
      );
      final String today = ref.read(todayProvider);
      await repo.materializeDate(today);
      ref.invalidate(mobileRecurringRulesProvider);
      ref.invalidate(mobileTodayEntriesProvider);
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      final String message = <String>[
        t.mobileRecurringCreated,
        ...notes,
      ].join(' · ');
      messenger.showSnackBar(SnackBar(content: Text(message)));
      // `id` 只在需要时有用；这里保留给调试日志之外的未来扩展会变成未用变量，
      // 所以显式消费一次（规则 id 由 Stream 列表回读，不在界面持有）。
      assert(id.isNotEmpty, 'recurring.create 必须返回规则 id');
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileRecurringSaveFailed('$error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('mobile-recurring-create-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              t.mobileRecurringCreateTitle,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-recurring-title'),
              controller: _titleCtrl,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: t.mobileRecurringFieldTitle,
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('mobile-recurring-note'),
              controller: _noteCtrl,
              decoration: InputDecoration(
                labelText: t.mobileRecurringFieldNote,
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            // 起止日期（D-3）：起始日默认今天，截止日默认「不限」。
            Row(
              children: <Widget>[
                Expanded(
                  child: _dateField(
                    keyName: 'mobile-recurring-start-date',
                    label: t.dialogHabitStartDate,
                    placeholder: t.dialogHabitStartDate,
                    value: _startDate,
                    start: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dateField(
                    keyName: 'mobile-recurring-end-date',
                    label: t.dialogRecurringEndDate,
                    placeholder: t.dialogRecurringNoEndDate,
                    value: _endDate,
                    start: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SpacingTokens.sm),
            // B93-W2（B2）：手填 `HH:mm` 换成小时/分下拉。
            TimeField(
              minuteOfDay: _startMinute,
              onChanged: (int? value) => setState(() => _startMinute = value),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('mobile-recurring-duration'),
              controller: _durationCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: t.mobileRecurringFieldDuration,
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            Text(
              t.mobileRecurringFieldWeekdays,
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: SpacingTokens.xs),
            Wrap(
              spacing: SpacingTokens.fine,
              runSpacing: SpacingTokens.xs,
              children: <Widget>[
                for (int weekday = 1; weekday <= 7; weekday++)
                  FilterChip(
                    key: ValueKey<String>('mobile-recurring-weekday-$weekday'),
                    label: Text(t.mobileWeekdayShort(weekday)),
                    selected: WeekdayMask.includes(_mask, weekday),
                    onSelected: (bool selected) {
                      setState(() {
                        final int bit = WeekdayMask.bitOf(weekday);
                        _mask = selected ? (_mask | bit) : (_mask & ~bit);
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: SpacingTokens.xs),
            // 两端提醒（D-3）：循环规则有 `start_minute` ⇒ 通道始终可勾。
            ReminderCheckboxes(
              value: _reminder,
              enabled: !_busy,
              onChanged: _busy
                  ? null
                  : (ReminderSelection selection) =>
                        setState(() => _reminder = selection),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: SpacingTokens.md),
            FilledButton(
              key: const ValueKey<String>('mobile-recurring-save'),
              onPressed: _busy ? null : _save,
              child: Text(t.mobileRecurringSave),
            ),
            const SizedBox(height: SpacingTokens.xs),
            TextButton(
              key: const ValueKey<String>('mobile-recurring-cancel'),
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text(t.mobileRecurringCancel),
            ),
          ],
        ),
      ),
    );
  }
}
