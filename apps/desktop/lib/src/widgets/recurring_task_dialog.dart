// 星期名与整词全部走 `l10n`：Task 63 批次二 W6 起用 `domainWeekdayFull`，
// Task 68 W9 起改用单条 `mon`…`sun` + 整词 getter。域层的
// `weekdayLabel` / `WeekdayMask.label` 已在 W9 移除，`core_data` 里同名的
// `weekdayLabel(String date)` 本文件不用 ⇒ 不再需要 `hide`。
import 'package:core_data/core_data.dart';
// `RecurringTaskData` 是 drift 生成的数据类（`connection.g.dart`），
// 只从 `core_db` 导出；`core_data` 不转发它。
// `core_db` 与 `core_domain` 都导出叫 `Todo` 的名字（drift 表 vs 实体），
// 本文件只用实体，故把表的那个藏掉。
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
// `weekdayNameOf` 是 `DomainL10n` 上的扩展 ⇒ 必须把声明它的库 import 进来。
import '../l10n/parts/domain.dart';
import '../providers.dart';
import '../providers_recurring.dart';
import '../reminders/reminder_checkboxes.dart';
import '../reminders/reminder_selection.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import 'time_field.dart';
import '../theme/spacing_tokens.dart';

/// 时间轴纵轴的下界（06:00）。
///
/// 方格时间轴的口径是 06:00–24:00（`docs/superpowers/plans/2026-11-12-b2-grid-timeline.md`），
/// 早于 06:00 的条目即使物化成功也会被网格夹掉、看不见。网格负责在 W2 的
/// `packages/core_data/lib/src/repositories.dart` 里，本文件不得改它，
/// 因此把限制落在对话框侧：输入先夹到边界，并告知用户实际落位时刻。
const int _timelineFirstMinute = 6 * 60;

/// 打开「添加 / 编辑循环任务」面板。
///
/// [existing] 为空 = 新建（右轨「循环任务」右上角那枚 `＋`、待办池页区块的
/// 「添加」）；非空 = 编辑该条规则（区块行尾「编辑」、行标题点击）。
///
/// 与 `showHabitQuickDialog` 同一套壳：`Esc` / 点遮罩关闭由 `ModalRoute` 提供。
Future<void> showRecurringTaskDialog(
  BuildContext context, {
  RecurringTaskData? existing,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => RecurringTaskDialog(existing: existing),
  );
}

/// 「添加循环任务」面板：一条按星期重复、带起始时刻的规则。
///
/// 字段：`标题`（必填）、`星期`（多选，默认「工作日 ∪ 创建日所在星期」）、
/// `开始`（`HH:mm`，默认 09:00，不早于 06:00）、`时长`（分钟，默认 30）、
/// `备注`（可选）。
/// 保存后**立刻物化当天**，所以今天的计划里会马上出现这一条。
///
/// 需要纠正用户输入时（掩码不含创建日所在星期、时刻早于 06:00）走
/// **先提示 + 二次确认**：第一次点保存只把纠正结果落到界面并显示提示，按钮
/// 变成「确认保存」，再点一次才写库 —— 不静默改写用户的选择。
class RecurringTaskDialog extends ConsumerStatefulWidget {
  /// 创建「添加 / 编辑循环任务」面板。
  const RecurringTaskDialog({super.key, this.existing});

  /// 被编辑的规则；null = 新建。
  ///
  /// 非空时字段全部按行内现值预填，保存走 `repos.recurring.update`
  /// （**不**重跑物化：改规则不补历史实例、不改写既有条目）。
  final RecurringTaskData? existing;

  @override
  ConsumerState<RecurringTaskDialog> createState() =>
      _RecurringTaskDialogState();
}

class _RecurringTaskDialogState extends ConsumerState<RecurringTaskDialog> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _duration = TextEditingController(text: '30');
  final TextEditingController _note = TextEditingController();

  /// 开始时刻（一天中的第几分钟）；null = 未选。
  ///
  /// B93 需求 2：手填 `HH:mm` 换成 [TimeField]（小时 + 分钟两个下拉），
  /// 0..1439 的取值域由控件本身兜住，本类不再自己解析字符串。
  int? _startMinute = 9 * 60;

  /// 星期掩码；bit0 = 周一 … bit6 = 周日。默认值见 [initState]。
  int _mask = WeekdayMask.workdays;

  /// 提交中禁用按钮，防止连点写出两条规则。
  bool _submitting = false;

  /// 面板内错误原文（不写库、不关面板）。
  String? _error;

  /// 需要用户**再点一次**确认的改写提示（null = 无需确认）。
  ///
  /// 只在两种纠正场景出现：掩码不含创建日所在星期、开始时刻早于 06:00。
  String? _notice;

  /// 生效起始日（`YYYY-MM-DD`）；默认 = **今天**（见 [initState]）。
  ///
  /// B104（需求 3「循环任务不做历史回填」）：新建规则一律从「今天」起生效，
  /// 不再默认成面板当前选中的那天 —— 那正是「计划主页面被回填历史日期」的根因。
  /// 用户清空（null）时按 D-3 语义交给仓储层落「添加当天」，界面显示
  /// [AppLocalizations.dialogHabitStartDate] 作占位。
  String? _startDate;

  /// 截止日（含当天）；null = 不限。
  String? _endDate;

  /// 两端提醒；默认都关（D-3），勾选随本次创建一起落库。
  ReminderSelection _reminder = ReminderSelection.none;

  @override
  void initState() {
    super.initState();
    // 编辑模式：全字段按行内现值预填后**直接返回** —— 不能继续走新建模式的
    // 默认值推导，否则默认掩码 / 默认起始日会把用户原有设置覆盖掉。
    final RecurringTaskData? existing = widget.existing;
    if (existing != null) {
      _title.text = existing.title;
      _duration.text = '${existing.durationMinutes}';
      _note.text = existing.note;
      _mask = existing.weekdayMask;
      _startMinute = existing.startMinute;
      _startDate = existing.startDate;
      _endDate = existing.endDate;
      // 生成类是 `int` 的 0/1，`ReminderSelection` 要 bool ⇒ 显式比较。
      _reminder = ReminderSelection(
        notifyPc: existing.notifyPc != 0,
        notifyMobile: existing.notifyMobile != 0,
      );
      return;
    }
    // 默认掩码 = 工作日 ∪ {今天所在星期}：让「今天就出现在计划里」是
    // 默认结果，而不是保存完才发现当天什么都没发生。
    // B104：与移动端 `mobile_recurring_sheet.dart:92-96` 对齐 —— 掩码与起始日
    // 都以「今天」为准，**不再**跟着面板当前选中的那天走。
    final String today = ref.read(todayProvider);
    final DateTime? createdOn = parseIsoDate(today);
    if (createdOn != null) {
      _mask = WeekdayMask.workdays | WeekdayMask.bitOf(createdOn.weekday);
    }
    // 起始日默认取「今天」—— 与提交时 `materializeDate(today)` 的物化日一致，
    // 也与仓储层「新建规则从创建当日起生效」的下界口径一致（B104 需求 3）。
    _startDate = today;
  }

  @override
  void dispose() {
    _title.dispose();
    _duration.dispose();
    _note.dispose();
    super.dispose();
  }

  void _toggleWeekday(int isoWeekday) {
    if (_submitting) {
      return;
    }
    setState(() {
      _mask ^= WeekdayMask.bitOf(isoWeekday);
      _error = null;
      // 用户改了选择 ⇒ 之前的改写提示作废，下一次提交重新判断。
      _notice = null;
    });
  }

  /// 选起始日（[start] = true）或截止日。
  ///
  /// `showDatePicker` 要求 `initialDate` 落在 `[firstDate, lastDate]` 内：现值
  /// 为空时退到起始日 → 今天，并夹进区间，避免断言炸掉。区间（2000–2100）
  /// 与 `habit_quick_dialog.dart` / `goal_period_dialog.dart` 同一口径。
  Future<void> _pickDate({required bool start}) async {
    if (_submitting) {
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
      _notice = null;
    });
  }

  /// 清空某一端：起始日清空 = 「按添加当天」，截止日清空 = 「不限」。
  void _clearDate({required bool start}) {
    if (_submitting) {
      return;
    }
    setState(() {
      if (start) {
        _startDate = null;
      } else {
        _endDate = null;
      }
      _error = null;
      _notice = null;
    });
  }

  /// 勾选提醒：两个通道由 [ReminderSelection] 自己组合。
  void _onReminderChanged(ReminderSelection selection) {
    setState(() {
      _reminder = selection;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) {
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = l10n.dialogTodoTitleRequired);
      return;
    }
    if (_mask == WeekdayMask.none) {
      setState(() => _error = l10n.dialogRecurringWeekdayRequired);
      return;
    }
    final int? parsedStart = _startMinute;
    if (parsedStart == null) {
      setState(() => _error = l10n.dialogRecurringTimeInvalid);
      return;
    }
    final int? duration = int.tryParse(_duration.text.trim());
    if (duration == null || duration <= 0 || duration > minutesPerDay) {
      setState(() => _error = l10n.dialogRecurringDurationInvalid);
      return;
    }

    final RecurringTaskData? existing = widget.existing;
    // 选中日仍要校验（界面状态坏了当场拦下）；但**新建**规则的一切口径都按
    // 「今天」走 —— B104 需求 3：循环任务从添加当日起生效，不向历史回填。
    final String selectedDate = ref.read(selectedDateProvider);
    if (parseIsoDate(selectedDate) == null) {
      setState(() => _error = l10n.dialogRecurringBadDate(selectedDate));
      return;
    }
    // 物化日 = 今天：规则从今天起生效，今天就该排出一条。物化过去的日子会被
    // 仓储层的下界挡掉（那正是 B104 要去掉的「回填历史」），等于什么都没发生。
    final String today = ref.read(todayProvider);
    final DateTime? todayOn = parseIsoDate(today);

    // 起止日期范围校验（B112；B113 抽成 [recurringDialogDateRangeError]）：
    // 与仓储层同口径 —— 新建时先按「创建当日起生效」夹出有效起始日，再拦下
    // 「截止日早于起始日」；编辑时仅比较两端。通过后仍交给仓储层兜底（非法
    // 日期格式等由仓储抛错、catch 映射）。
    final RecurringDateRangeError? dateError = recurringDialogDateRangeError(
      isEditing: existing != null,
      startDate: _startDate,
      endDate: _endDate,
      today: today,
    );
    if (dateError != null) {
      setState(
        () => _error = dateError == RecurringDateRangeError.endBeforeEffectiveStart
            ? l10n.dialogRecurringEndBeforeEffectiveStart
            : l10n.dialogRecurringEndBeforeStart,
      );
      return;
    }

    // 纠正 1 —— 掩码不含「今天」所在星期：并入。物化闸门是
    // `WeekdayMask.includes(...)`，不命中就静默 `continue`，用户看到的就是
    // 「设了也不进计划」。
    // 仅新建模式：编辑既有规则时「今天」这个概念已不存在，把今天的星期硬塞
    // 进用户的掩码属于静默改写、且与本次编辑无关。
    final List<String> notices = <String>[];
    var mask = _mask;
    if (existing == null &&
        todayOn != null &&
        !WeekdayMask.includes(mask, todayOn.weekday)) {
      mask |= WeekdayMask.bitOf(todayOn.weekday);
      notices.add(
        l10n.dialogRecurringMergedWeekday(
          l10n.domainWeekdayFull[todayOn.weekday - 1],
        ),
      );
    }
    // 纠正 2 —— 时刻早于 06:00：网格只画 06:00–24:00，夹到下界。
    var startMinute = parsedStart;
    if (startMinute < _timelineFirstMinute) {
      startMinute = _timelineFirstMinute;
      notices.add(
        l10n.dialogRecurringTimeClamped(
          formatMinuteOfDay(_timelineFirstMinute),
          formatMinuteOfDay(startMinute),
        ),
      );
    }

    if (notices.isNotEmpty && _notice == null) {
      // 先提示、不写库：把纠正结果落到界面，等用户再点一次「确认保存」。
      setState(() {
        _mask = mask;
        _startMinute = startMinute;
        _notice = notices.join('\n');
        _error = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _notice = null;
    });
    // await 之后 `context` 不能再直接用于导航；`ref.read` 也只在 await 前读一次。
    final NavigatorState navigator = Navigator.of(context);
    try {
      final repos = ref.read(repositoriesProvider);
      if (existing == null) {
        await repos.recurring.create(
          title: title,
          weekdayMask: mask,
          startMinute: startMinute,
          durationMinutes: duration,
          note: _note.text.trim(),
          // 起止日期与两端提醒：留空即交给仓储层按 D-3 语义处理
          // （起始日空 ⇒ 添加当天；截止日空 ⇒ 无截止）。
          startDate: _startDate,
          endDate: _endDate,
          notifyPc: _reminder.notifyPc,
          notifyMobile: _reminder.notifyMobile,
        );
        // 立刻物化「今天」：上面已保证掩码含今天 ⇒ 今天必出条目（幂等）。
        await repos.recurring.materializeDate(today);
      } else {
        // 编辑分支：**不**重跑物化 —— 改规则不补生成历史实例，也不改写已经
        // 存在的条目。`active` 必须显式回传原值：`update` 的默认参数是 true，
        // 不传会把停用中的规则静默复活。
        await repos.recurring.update(
          existing.id,
          title: title,
          weekdayMask: mask,
          startMinute: startMinute,
          durationMinutes: duration,
          note: _note.text.trim(),
          startDate: _startDate,
          endDate: _endDate,
          notifyPc: _reminder.notifyPc,
          notifyMobile: _reminder.notifyMobile,
          active: existing.active != 0,
        );
      }
      // 规则段的 provider 必须失效，否则改动不会出现在列表里。
      ref.invalidate(activeRecurringTasksProvider);
      ref.invalidate(recurringRulesProvider);
      ref.invalidate(recurringMaterializeProvider);
      if (!mounted) {
        return;
      }
      navigator.pop();
    } catch (error) {
      if (!mounted) {
        return;
      }
      // 仓储层「截止日早于起始日」的中文原文按新建 / 编辑映射到对应 l10n
      // 文案（B112；B113 抽成 [recurringDialogSubmitErrorMessage]）；
      // 其他错误保持 [_errorMessage] 原样展示。
      setState(
        () => _error = recurringDialogSubmitErrorMessage(
          error: error,
          isEditing: existing != null,
          l10n: l10n,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    return _RecurringDialog(
      // 新建 / 编辑两套标题（B93 需求 2）：`existing` 是唯一判据。
      title: widget.existing == null
          ? l10n.recurringTaskAddTitle
          : l10n.recurringTaskEditTitle,
      // 副标题只对「新建」有意义 —— 它讲的是保存后立刻物化当天。
      subtitle: widget.existing == null
          ? l10n.dialogRecurringCreateSubtitle
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('recurring-dialog-title'),
            controller: _title,
            autofocus: true,
            enabled: !_submitting,
            style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
            decoration: _fieldDecoration(l10n.dialogRecurringTitleLabel, t),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SpacingTokens.snug),
          Row(
            children: <Widget>[
              Text(
                l10n.dialogHabitWeekday,
                style: _bodyStyle(size: AppFonts.fs12, color: t.meta),
              ),
              const SizedBox(width: 8),
              Text(
                // Task 68 W9：星期文案走 l10n（域层 `WeekdayMask.label` 已移除）。
                switch (_mask) {
                  WeekdayMask.none => l10n.none,
                  WeekdayMask.all => l10n.every,
                  WeekdayMask.workdays => l10n.workdays,
                  WeekdayMask.weekend => l10n.weekend,
                  final int mask => L10nFormat(l10n.language).joinList(
                    WeekdayMask.weekdaysOf(mask).map(l10n.weekdayNameOf),
                  ),
                },
                style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.fine),
          Wrap(
            spacing: SpacingTokens.fine,
            runSpacing: SpacingTokens.fine,
            children: <Widget>[
              for (var weekday = 1; weekday <= 7; weekday++)
                _WeekdayChip(
                  key: ValueKey<String>('recurring-dialog-weekday-$weekday'),
                  label: l10n.domainWeekdayFull[weekday - 1],
                  selected: WeekdayMask.includes(_mask, weekday),
                  onTap: _submitting ? null : () => _toggleWeekday(weekday),
                ),
            ],
          ),
          const SizedBox(height: SpacingTokens.sm),
          // 起止日期（D-3）：起始日默认 = **今天**（B104：不再默认成面板当前
          // 选中的那天，那正是「计划主页面被回填历史日期」的根因），截止日默认
          // 「不限」。两个字段都可点开日历改，也可点尾部 × 清空。
          Row(
            children: <Widget>[
              Expanded(
                child: _DateField(
                  key: const ValueKey<String>('recurring-dialog-start-date'),
                  hint: l10n.dialogHabitStartDate,
                  value: _startDate,
                  enabled: !_submitting,
                  onTap: () => _pickDate(start: true),
                  clearKey: const ValueKey<String>(
                    'recurring-dialog-start-date-clear',
                  ),
                  onClear:
                      _startDate == null ? null : () => _clearDate(start: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _DateField(
                  key: const ValueKey<String>('recurring-dialog-end-date'),
                  hint: l10n.dialogRecurringNoEndDate,
                  value: _endDate,
                  enabled: !_submitting,
                  onTap: () => _pickDate(start: false),
                  clearKey: const ValueKey<String>(
                    'recurring-dialog-end-date-clear',
                  ),
                  onClear:
                      _endDate == null ? null : () => _clearDate(start: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.snug),
          // 开始时刻：B93 需求 2 起改用共用 [TimeField]（小时下拉 + 分钟下拉），
          // 不再手填 `HH:mm`。外层键保留 `recurring-dialog-time` —— 既有用例与
          // 新用例都按它定位这一块。
          TimeField(
            key: const ValueKey<String>('recurring-dialog-time'),
            minuteOfDay: _startMinute,
            enabled: !_submitting,
            onChanged: (int? next) {
              setState(() {
                _startMinute = next;
                _error = null;
                // 用户改过时刻 ⇒ 之前的改写提示作废，下一次提交重新判断。
                _notice = null;
              });
            },
          ),
          const SizedBox(height: SpacingTokens.sm),
          TextField(
            key: const ValueKey<String>('recurring-dialog-duration'),
            controller: _duration,
            enabled: !_submitting,
            keyboardType: TextInputType.number,
            style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
            decoration: _fieldDecoration(l10n.dialogRecurringDurationLabel, t),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SpacingTokens.sm),
          TextField(
            key: const ValueKey<String>('recurring-dialog-note'),
            controller: _note,
            enabled: !_submitting,
            style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
            decoration: _fieldDecoration(l10n.dialogRecurringNoteLabel, t),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: SpacingTokens.sm),
          // 两端提醒（D-3）：循环规则有 `start_minute` ⇒ 通道始终可勾。
          ReminderCheckboxes(
            value: _reminder,
            enabled: !_submitting,
            onChanged: _submitting ? null : _onReminderChanged,
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.snug),
            _DialogError(message: _error!),
          ],
          if (_notice != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.snug),
            _DialogNotice(key: const ValueKey<String>('recurring-dialog-notice'), message: _notice!),
          ],
          const SizedBox(height: SpacingTokens.snugWide),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              _DialogButton(
                key: const ValueKey<String>('recurring-dialog-cancel'),
                label: l10n.cancel,
                dense: true,
                onPressed: _submitting ? null : () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              _DialogButton(
                key: const ValueKey<String>('recurring-dialog-save'),
                label: _notice == null
                    ? l10n.commonSave
                    : l10n.dialogRecurringSaveConfirm,
                dense: true,
                primary: true,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 日期字段：外观与同面板的 `TextField` 一致（复用 [_fieldDecoration]），
/// 尾部一枚 `×` 清空；没值时显示占位文案。
///
/// 不用 `TextField(readOnly: true)` 的原因：那要多一个
/// `TextEditingController` 并跟着状态同步，清空时还要跟控制器打架；
/// `InputDecorator` 是纯展示，值直接来自上层状态，单一真源。
class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.hint,
    required this.value,
    required this.clearKey,
    required this.enabled,
    required this.onTap,
    this.onClear,
  });

  /// 没值时的占位文案（起始日 = 「起始日期」，截止日 = 「不限」）。
  final String hint;

  /// 当前值（`YYYY-MM-DD`）；null = 未设置。
  final String? value;

  /// 清空按钮的键；[onClear] 为 null 时按钮不出现。
  final Key clearKey;

  /// 是否可交互（提交中禁用）。
  final bool enabled;

  /// 点字段本体 ⇒ 打开日历。
  final VoidCallback onTap;

  /// 点 `×` ⇒ 清空；null = 无值可清。
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final bool filled = value != null;
    final Color color = !enabled ? t.faint : (filled ? t.ink : t.faint);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: InputDecorator(
        // 占位文案由下面的 Text 负责，装饰层不再设 hintText，免得两层重叠。
        decoration: _fieldDecoration('', t).copyWith(
          suffixIconConstraints: const BoxConstraints(
            minWidth: 26,
            minHeight: 26,
          ),
          suffixIcon: onClear == null
              ? null
              : InkWell(
                  key: clearKey,
                  onTap: enabled ? onClear : null,
                  borderRadius: BorderRadius.circular(AppTokens.radius),
                  child: Padding(
                    padding: const EdgeInsets.all(SpacingTokens.fine),
                    child: Icon(Icons.close, size: 14, color: t.faint),
                  ),
                ),
        ),
        isEmpty: !filled,
        child: Text(
          filled ? value! : hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _bodyStyle(size: AppFonts.fs13, color: color),
        ),
      ),
    );
  }
}

/// 星期多选小片：选中用 `ink` 反白，未选用 `card` + `hair-strong` 边。
class _WeekdayChip extends StatelessWidget {
  const _WeekdayChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bool enabled = onTap != null;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: selected ? t.ink : t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: Container(
            constraints: const BoxConstraints(minHeight: 24),
            padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.microTight),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              border: Border.all(
                color: selected ? t.ink : t.hairStrong,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: _bodyStyle(
                size: AppFonts.fs11_5,
                color: selected
                    ? t.paper
                    : (enabled ? t.ink2 : t.faint),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 账页风面板外壳：`paper` 底 + `hair` 边 + 4px 圆角 + 480 宽。
class _RecurringDialog extends StatelessWidget {
  const _RecurringDialog({
    required this.title,
    required this.child,
    this.subtitle,
  });

  /// 面板标题：新建 = `recurringTaskAddTitle`，编辑 = `recurringTaskEditTitle`。
  final String title;

  /// 副标题；null ⇒ 整块不渲染（编辑模式没有这句说明）。
  final String? subtitle;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Dialog(
      key: const ValueKey<String>('recurring-task-dialog'),
      backgroundColor: t.paper,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(SpacingTokens.xl),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(color: t.hair, width: 1),
      ),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(SpacingTokens.loose),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontFamily: AppFonts.display,
                  fontFamilyFallback: AppFonts.displayFallback,
                  fontSize: AppFonts.fs15,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: t.ink,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: SpacingTokens.microTight),
                Text(subtitle!, style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint)),
              ],
              const SizedBox(height: SpacingTokens.md),
              // B90 起面板多了「起止日期 + 提醒勾选框」两段，窄屏/小窗会超出
              // 安全高度 ⇒ 内容改为可滚动。`Flexible` 保住外层 MainAxisSize.min。
              Flexible(child: SingleChildScrollView(child: child)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 面板内错误（`accentWash` 底 + `accent` 边，与右轨同 token）。
class _DialogError extends StatelessWidget {
  const _DialogError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: t.accentWash,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.accent, width: 1),
      ),
      child: Text(
        message,
        style: _bodyStyle(size: AppFonts.fs12_5, color: t.accentInk),
      ),
    );
  }
}

/// 面板内「已为你纠正」的提示（`sunken` 底 + `hair` 边 + `ink2` 字）。
///
/// 与 [_DialogError] 分开：这是**说明**，不是失败 —— 纠正结果先显示出来，
/// 用户再点一次「确认保存」才写库。
class _DialogNotice extends StatelessWidget {
  const _DialogNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: t.sunken,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.hair, width: 1),
      ),
      child: Text(
        message,
        style: _bodyStyle(size: AppFonts.fs12, color: t.ink2),
      ),
    );
  }
}

/// 面板按钮：`card` 底 + `hair-strong` 边 + `ink2` 字；`primary` 用 `ink` 反白。
class _DialogButton extends StatelessWidget {
  const _DialogButton({
    super.key,
    required this.label,
    this.onPressed,
    this.primary = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bool enabled = onPressed != null;
    final Color background;
    final Color foreground;
    if (!enabled) {
      background = t.sunken;
      foreground = t.faint;
    } else if (primary) {
      background = t.ink;
      foreground = t.paper;
    } else {
      background = t.card;
      foreground = t.ink2;
    }

    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: Container(
            constraints: BoxConstraints(minHeight: dense ? 22 : 28),
            padding: EdgeInsets.symmetric(
              horizontal: dense ? 6 : 10,
              vertical: dense ? 2 : 5,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              border: Border.all(
                color: primary && enabled
                    ? t.ink
                    : t.hairStrong,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: _bodyStyle(
                size: dense ? 11.5 : 12.5,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 仓储异常的统一提取：`ArgumentError` / `StateError` 取 `message` 原文。
String _errorMessage(Object error) {
  if (error is StateError) {
    return error.message;
  }
  if (error is ArgumentError) {
    return '${error.message}';
  }
  return '$error';
}

/// 面板端起止日期范围校验的结果类别（B113 从 `_submit` 原样抽出，供分层单测）。
enum RecurringDateRangeError {
  /// 新建：截止日早于生效起始日（新建规则从创建当日起生效）。
  endBeforeEffectiveStart,

  /// 编辑：截止日早于起始日。
  endBeforeStart,
}

/// 面板端「起止日期范围」校验（B113 从 `_submit` 原样抽出，行为不变）。
///
/// 返回 null 表示通过（交给仓储层兜底：非法日期格式等仍由仓储抛错、再经
/// [recurringDialogSubmitErrorMessage] 映射）。
RecurringDateRangeError? recurringDialogDateRangeError({
  required bool isEditing,
  String? startDate,
  String? endDate,
  String? today,
}) {
  final String? rawStart =
      (startDate == null || startDate.trim().isEmpty) ? null : startDate.trim();
  final String? rawEnd =
      (endDate == null || endDate.trim().isEmpty) ? null : endDate.trim();
  final DateTime? startOn = parseIsoDate(rawStart ?? '');
  final DateTime? endOn = parseIsoDate(rawEnd ?? '');
  if (!isEditing) {
    final DateTime? todayOn = parseIsoDate(today ?? '');
    if (todayOn == null) {
      return null;
    }
    if (rawEnd != null && endOn != null) {
      final String creationDay = isoDate(todayOn);
      final String requestedStart = effectiveRecurringStartDate(
        rawStart,
        creationDay,
      );
      final String effectiveStart = isWithinRecurringRange(
        requestedStart,
        creationDay,
        null,
      )
          ? requestedStart
          : creationDay;
      if (!isWithinRecurringRange(rawEnd, effectiveStart, null)) {
        return RecurringDateRangeError.endBeforeEffectiveStart;
      }
    }
    return null;
  }
  if (startOn != null &&
      endOn != null &&
      !isWithinRecurringRange(rawEnd!, rawStart!, null)) {
    return RecurringDateRangeError.endBeforeStart;
  }
  return null;
}

/// 仓储异常的展示文案（B113 从 `_submit` 的 catch 原样抽出，行为不变）：
/// `ArgumentError` 原文为「截止日不能早于起始日」时按新建/编辑映射到对应
/// l10n 文案；其他错误保持 [_errorMessage] 原样。
String recurringDialogSubmitErrorMessage({
  required Object error,
  required bool isEditing,
  required AppLocalizations l10n,
}) {
  final String raw = _errorMessage(error);
  if (error is ArgumentError && raw == '截止日不能早于起始日') {
    return isEditing
        ? l10n.dialogRecurringEndBeforeStart
        : l10n.dialogRecurringEndBeforeEffectiveStart;
  }
  return raw;
}

/// 输入框统一外观：4px 圆角 + `hair-strong` 边 + `card` 底。
InputDecoration _fieldDecoration(String hint, ThemeTokens tokens) {
  OutlineInputBorder border(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTokens.radius),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hint,
    hintStyle: _bodyStyle(size: AppFonts.fs13, color: tokens.faint),
    isDense: true,
    filled: true,
    fillColor: tokens.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.snug),
    border: border(tokens.hairStrong),
    enabledBorder: border(tokens.hairStrong),
    focusedBorder: border(tokens.ink, width: 1.5),
  );
}

/// 正文字体样式（`AppFonts.body` + 兜底族）。
TextStyle _bodyStyle({double size = AppFonts.fs12_5, required Color color}) {
  return TextStyle(
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.bodyFallback,
    fontSize: size,
    color: color,
    height: 1.45,
  );
}