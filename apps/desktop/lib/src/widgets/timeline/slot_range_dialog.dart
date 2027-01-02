// =============================================================================
// 方格时间轴 · 起止编辑弹窗（Esc 取消 / Enter 确认）
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../reminders/reminder_checkboxes.dart';
import '../../reminders/reminder_selection.dart';
import '../../theme/app_tokens.dart';
import 'slot_state.dart';
import '../../theme/spacing_tokens.dart';
import '../../theme/app_fonts.dart';

/// 拖动出来的起止区间。
class SlotRange {
  /// 创建区间。
  const SlotRange({
    required this.startMinute,
    required this.endMinute,
    this.notifyPc = false,
    this.notifyMobile = false,
  });

  /// 起始分钟。
  final int startMinute;

  /// 结束分钟（严格大于 [startMinute]）。
  final int endMinute;

  /// B79：这次排期是否顺带弹 PC 右下角气泡。
  final bool notifyPc;

  /// B79：这次排期是否顺带排 Android 本地通知。
  final bool notifyMobile;

  /// B79：提醒通道选择（两个都不勾 = 不要提醒）。
  ReminderSelection get reminder =>
      ReminderSelection(notifyPc: notifyPc, notifyMobile: notifyMobile);
}

/// 一格 → 一段的起止编辑弹窗。
///
/// 两条硬要求：
/// * `Esc` 取消、`Enter` 确认（键盘用户不该被迫去找按钮）；
/// * 起止永远落在 15 分钟格线上，结束严格大于起始（不产生零长条目）。
class SlotRangeDialog extends StatefulWidget {
  /// 创建弹窗。
  const SlotRangeDialog({
    super.key,
    required this.date,
    required this.initialStart,
    this.initialEnd,
    this.showReminder = true,
  });

  /// 所属日期（`YYYY-MM-DD`，只用于标题）。
  final String date;

  /// 初始起始分钟。
  final int initialStart;

  /// 初始结束分钟；null 表示默认一格。
  final int? initialEnd;

  /// B79：是否显示提醒勾选框。
  ///
  /// 「只改起止」的入口（拖动改时段）传 `false`：派工书 §8 明确本批**不**做
  /// 「改时刻联动提醒」，摆一个勾选框出来反而会让用户以为改了时刻提醒会跟着走。
  final bool showReminder;

  /// 弹出并等待结果；取消返回 null。
  static Future<SlotRange?> show(
    BuildContext context, {
    required String date,
    required int initialStart,
    int? initialEnd,
    bool showReminder = true,
  }) {
    return showDialog<SlotRange>(
      context: context,
      builder: (BuildContext ctx) => SlotRangeDialog(
        date: date,
        initialStart: initialStart,
        initialEnd: initialEnd,
        showReminder: showReminder,
      ),
    );
  }

  @override
  State<SlotRangeDialog> createState() => _SlotRangeDialogState();
}

class _SlotRangeDialogState extends State<SlotRangeDialog> {
  late int _start = alignMinuteDown(widget.initialStart);
  late int _end = alignMinuteUp(
    widget.initialEnd ?? widget.initialStart + kSlotMinutes,
  );

  /// B79：本轮勾选的提醒通道，默认都不勾。
  ReminderSelection _reminder = ReminderSelection.none;

  void _bumpStart(int delta) {
    setState(() {
      _start = clampToGrid(_start + delta);
      if (_end <= _start) {
        _end = alignMinuteUp(_start + kSlotMinutes);
      }
    });
  }

  void _bumpEnd(int delta) {
    setState(() {
      _end = clampToGrid(_end + delta);
      if (_end <= _start) {
        _end = _start + kSlotMinutes;
      }
    });
  }

  /// 下拉选了小时 / 分钟（B80）。
  ///
  /// 与 [_bumpStart] 同口径：先夹到格线窗口，再保证「结束严格大于起始」。
  /// 唯一的角例是起始被夹到 `24:00`（`clampToGrid` 上限 1440）——
  /// 那时结束会顺延到 `24:15`，与连点 `+` 得到的结果一致，不额外特判。
  void _setStart(int minuteOfDay) {
    setState(() {
      _start = clampToGrid(minuteOfDay);
      if (_end <= _start) {
        _end = alignMinuteUp(_start + kSlotMinutes);
      }
    });
  }

  /// 下拉选了结束的小时 / 分钟（B80）。口径同 [_bumpEnd]。
  void _setEnd(int minuteOfDay) {
    setState(() {
      _end = clampToGrid(minuteOfDay);
      if (_end <= _start) {
        _end = _start + kSlotMinutes;
      }
    });
  }

  void _confirm() {
    Navigator.of(context).pop(
      SlotRange(
        startMinute: _start,
        endMinute: _end,
        notifyPc: _reminder.notifyPc,
        notifyMobile: _reminder.notifyMobile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String startLabel = l10n.timelineStartLabel;
    final String endLabel = l10n.timelineEndLabel;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
        const SingleActivator(LogicalKeyboardKey.enter): _confirm,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _confirm,
      },
      child: AlertDialog(
        backgroundColor: t.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radius),
        ),
        title: Text(
          l10n.timelineRangeTitle(widget.date),
          style: TextStyle(fontSize: AppFonts.fs16, color: t.ink),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _StepperRow(
              label: startLabel,
              fieldKey: const ValueKey<String>('slot-range-start'),
              value: _start,
              onMinus: () => _bumpStart(-kSlotMinutes),
              onPlus: () => _bumpStart(kSlotMinutes),
              onPicked: _setStart,
            ),
            const SizedBox(height: AppTokens.gapCard),
            _StepperRow(
              label: endLabel,
              fieldKey: const ValueKey<String>('slot-range-end'),
              value: _end,
              onMinus: () => _bumpEnd(-kSlotMinutes),
              onPlus: () => _bumpEnd(kSlotMinutes),
              onPicked: _setEnd,
            ),
            const SizedBox(height: AppTokens.gapCard),
            Text(
              l10n.timelineTotalMinutes(_end - _start),
              style: TextStyle(fontSize: AppFonts.fs12_5, color: t.meta),
            ),
            if (widget.showReminder) ...<Widget>[
              const SizedBox(height: AppTokens.gapCard),
              ReminderCheckboxes(
                value: _reminder,
                onChanged: (ReminderSelection next) =>
                    setState(() => _reminder = next),
              ),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('slot-range-cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const ValueKey<String>('slot-range-confirm'),
            onPressed: _confirm,
            child: Text(l10n.timelineConfirmAction),
          ),
        ],
      ),
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.fieldKey,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    required this.onPicked,
  });

  final String label;
  final Key fieldKey;
  final int value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  /// 下拉选中某个分钟数（当日 0 点起的分钟），由页面侧夹格线。
  final ValueChanged<int> onPicked;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    // 结束时刻可以是 `24:00`（`clampToGrid` 上限 1440），小时菜单只列 0–23，
    // 这一角例下菜单不标选中项 —— 但显示值仍然是诚实的 `24:00`。
    final int hour = value ~/ 60;
    final int minute = value % 60;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: TextStyle(fontSize: AppFonts.fs13, color: t.meta),
          ),
        ),
        IconButton(
          onPressed: onMinus,
          icon: const Icon(Icons.remove, size: 16),
          tooltip: l10n.timelineStepDown(label),
        ),
        // B80：数字本身就是下拉入口 —— 点小时选 0–23、点分钟选 00/15/30/45，
        // 拒绝 `showTimePicker`（那是另一套弹窗，且分钟档位不可控）。
        // 宽度交给内容自己算：原先钉死 64px，两段数字（各两字符）+ 冒号在
        // 字宽较大的字体下会溢出，溢出部分会被相邻 `+`/`-` 抢走点击。
        Row(
          key: fieldKey,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
              _FieldPicker(
                tooltip: l10n.timelinePickHour,
                text: _two(hour),
                values: _hours,
                selected: hour,
                onPicked: (int picked) =>
                    onPicked(picked * 60 + minute),
              ),
              Text(
                ':',
                style: TextStyle(
                  fontSize: AppFonts.fs15,
                  letterSpacing: 0.4,
                  color: t.meta,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              _FieldPicker(
                tooltip: l10n.timelinePickMinute,
                text: _two(minute),
                values: _minutes,
                selected: minute,
                onPicked: (int picked) =>
                    onPicked(hour * 60 + picked),
              ),
            ],
          ),
        IconButton(
          onPressed: onPlus,
          icon: const Icon(Icons.add, size: 16),
          tooltip: l10n.timelineStepUp(label),
        ),
      ],
    );
  }
}

/// 小时可选值（0–23）。
const List<int> _hours = <int>[
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, //
  12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23,
];

/// 分钟可选值（只有 15 分钟格线四档）。
const List<int> _minutes = <int>[0, 15, 30, 45];

/// 两位补零。
String _two(int value) => value.toString().padLeft(2, '0');

/// 一小块可点的数字：点开就是一个真正的 `PopupMenuButton` 菜单。
class _FieldPicker extends StatelessWidget {
  const _FieldPicker({
    required this.tooltip,
    required this.text,
    required this.values,
    required this.selected,
    required this.onPicked,
  });

  final String tooltip;
  final String text;
  final List<int> values;
  final int selected;
  final ValueChanged<int> onPicked;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return PopupMenuButton<int>(
      tooltip: tooltip,
      // `PopupMenuButton` 默认 `padding: EdgeInsets.all(8)`；两个按钮加起来
      // 会在 64px 的起止格里溢出，点中区也会飘到相邻的 `+`/`-` 上。
      padding: EdgeInsets.zero,
      onSelected: onPicked,
      itemBuilder: (BuildContext menuContext) => <PopupMenuEntry<int>>[
        for (final int value in values)
          PopupMenuItem<int>(
            value: value,
            height: 32,
            child: Text(
              _two(value),
              style: TextStyle(
                fontSize: AppFonts.fs13,
                color: value == selected ? t.ink : t.meta,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.microTight, vertical: SpacingTokens.xs),
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppFonts.fs15,
            letterSpacing: 0.4,
            color: t.ink,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}