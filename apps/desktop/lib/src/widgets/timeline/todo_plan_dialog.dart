// =============================================================================
// 「加入主页计划」共用对话框（B90 · D-2）
// =============================================================================
// 待办池页与右轨「待办列表」面板共用**同一个**对话框：选计划日期 + 计划时刻
// （小时/分下拉，可留空）+ 两个提醒通道。确认后的出参见 [TodoPlanResult]。
//
// 三条口径（规格 `docs/b90-reminders-recurring-dates-dispatch.md` D-2）：
//   1. **时刻留空 ⇒ `plannedStart == null` ⇒ 不写任何 reminder**；此时两个
//      勾选框置灰不可勾（与 `ReminderCheckboxes` 的 `enabled` 语义一致）；
//   2. 时刻口径是「当天第几分钟（0..1439）」，由共用控件 [TimeField] 直接产出
//      —— B93 起不再手填 `HH:mm`，界面层不再调用 `parseMinuteOfDay`；
//   3. `plannedStart` 的单位是**当天第几分钟（0..1439）**，与
//      `plan_item.planned_start` 和 `TodoRepository.pullToPlan` 同口径。
//
// 为什么不用 `ReminderCheckboxes`：本对话框的 key 契约是 `todo-plan-notify-pc` /
// `todo-plan-notify-mobile`，而那个组件的 key 是类静态的 `reminder-pc-checkbox`，
// 两套 key 无法同时满足。这里按它的视觉与禁用语义直写两个
// `CheckboxListTile`，文案同样取 `commonReminderPc` / `commonReminderMobile`。
//
// B93-W2（B3）：新增 `initialReminder` 形参，让调用方把「该待办既有计划行的
// 提醒状态」回填进来；`TodoPlanResult` 的字段一个都没动。
// =============================================================================

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../reminders/reminder_selection.dart';
import '../time_field.dart';
import '../../theme/spacing_tokens.dart';

/// 「加入主页计划」对话框的出参。
@immutable
class TodoPlanResult {
  /// 创建出参。
  const TodoPlanResult({
    required this.date,
    required this.plannedStart,
    required this.notifyPc,
    required this.notifyMobile,
  });

  /// 计划日期 `YYYY-MM-DD`。
  final String date;

  /// 计划时刻：当天第几分钟（0..1439）；null ⇒ 不排时刻、不写 reminder。
  final int? plannedStart;

  /// PC 通道开关（`plannedStart == null` 时恒为 false）。
  final bool notifyPc;

  /// 移动端通道开关（`plannedStart == null` 时恒为 false）。
  final bool notifyMobile;
}

/// 弹出「加入主页计划」对话框；取消 ⇒ 返回 null。
///
/// [title] 只读展示（让用户知道正在给哪条待办排期）；
/// [initialDate] 是默认计划日期 `YYYY-MM-DD`（调用方给到期日，没有就给今天）；
/// [initialReminder] 是两个通道的初值（B93-W2 · B3），默认两态都关。
Future<TodoPlanResult?> showTodoPlanDialog(
  BuildContext context, {
  required String title,
  required String initialDate,
  ReminderSelection initialReminder = ReminderSelection.none,
}) {
  return showDialog<TodoPlanResult>(
    context: context,
    builder: (BuildContext context) => TodoPlanDialog(
      title: title,
      initialDate: initialDate,
      initialReminder: initialReminder,
    ),
  );
}

/// 「加入主页计划」对话框本体。
class TodoPlanDialog extends StatefulWidget {
  /// 创建对话框。
  const TodoPlanDialog({
    required this.title,
    required this.initialDate,
    this.initialReminder = ReminderSelection.none,
    super.key,
  });

  /// 待办标题（只读展示）。
  final String title;

  /// 默认计划日期 `YYYY-MM-DD`。
  final String initialDate;

  /// 两个通道的初值。
  final ReminderSelection initialReminder;

  @override
  State<TodoPlanDialog> createState() => _TodoPlanDialogState();
}

class _TodoPlanDialogState extends State<TodoPlanDialog> {
  late String _date;

  /// 计划时刻（当天第几分钟）；null ⇒ 不排时刻、不写 reminder。
  int? _plannedStart;

  bool _notifyPc = false;
  bool _notifyMobile = false;

  @override
  void initState() {
    super.initState();
    // 初值由调用方给（到期日，没有就给今天）。万一不是 `YYYY-MM-DD`，
    // 静默回落到「今天」—— 日期本身在对话框里只能通过 `showDatePicker` 改，
    // 不引入「坏日期」文案（B90 不新增第 7 条 l10n 键）。
    _date = _isoDatePattern.hasMatch(widget.initialDate)
        ? widget.initialDate
        : _isoDate(DateTime.now());
    _notifyPc = widget.initialReminder.notifyPc;
    _notifyMobile = widget.initialReminder.notifyMobile;
  }

  /// 两个勾选框是否可用：只有排了时刻才谈得上提醒。
  bool get _reminderEnabled => _plannedStart != null;

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() => _date = _isoDate(picked));
  }

  void _confirm() {
    final int? start = _plannedStart;
    Navigator.of(context).pop(
      TodoPlanResult(
        date: _date,
        plannedStart: start,
        // 没排时刻就没有提醒锚点 ⇒ 通道强制为关，不把用户的勾选带出去。
        notifyPc: start != null && _notifyPc,
        notifyMobile: start != null && _notifyMobile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final bool reminderEnabled = _reminderEnabled;
    return AlertDialog(
      key: const ValueKey<String>('todo-plan-dialog'),
      title: Text(l10n.dialogTodoPlanTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              widget.title,
              key: const ValueKey<String>('todo-plan-task'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: SpacingTokens.md),
            InkWell(
              key: const ValueKey<String>('todo-plan-date'),
              onTap: _pickDate,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.dialogTodoPlanDate,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                child: Text(_date),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            // B93-W2（B2）：手填 `HH:mm` 已换成小时/分下拉。
            TimeField(
              minuteOfDay: _plannedStart,
              onChanged: (int? value) => setState(() => _plannedStart = value),
            ),
            const SizedBox(height: SpacingTokens.sm),
            CheckboxListTile(
              key: const ValueKey<String>('todo-plan-notify-pc'),
              value: reminderEnabled && _notifyPc,
              onChanged: reminderEnabled
                  ? (bool? value) => setState(() => _notifyPc = value ?? false)
                  : null,
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(l10n.commonReminderPc),
            ),
            CheckboxListTile(
              key: const ValueKey<String>('todo-plan-notify-mobile'),
              value: reminderEnabled && _notifyMobile,
              onChanged: reminderEnabled
                  ? (bool? value) =>
                        setState(() => _notifyMobile = value ?? false)
                  : null,
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(l10n.commonReminderMobile),
            ),
            if (!reminderEnabled) ...<Widget>[
              const SizedBox(height: SpacingTokens.xs),
              Text(
                l10n.commonReminderNoStartTime,
                key: const ValueKey<String>('todo-plan-notify-disabled-hint'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('todo-plan-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          key: const ValueKey<String>('todo-plan-confirm'),
          onPressed: _confirm,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}

/// `DateTime` ⇒ `YYYY-MM-DD`（本地时区，不经过 UTC）。
String _isoDate(DateTime date) {
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// `YYYY-MM-DD` 形状校验（只用来兜住调用方传进来的初值）。
final RegExp _isoDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
