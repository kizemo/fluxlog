import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../reminders/reminder_checkboxes.dart';
import '../../reminders/reminder_selection.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../time_field.dart';
import 'learning_button_style.dart';
import '../../theme/spacing_tokens.dart';

/// 「加入学习计划」弹窗（`b19-plan` §14.9 M7）。
///
/// 只做三件事：选每周学习日（多选）、选每天学习时长、确认写入。
/// 确认后建计划 + 立刻排本周（`ensureWeek`），让「学习计划」模块当屏可见。
class AddLearningPlanDialog extends ConsumerStatefulWidget {
  /// 创建弹窗。
  const AddLearningPlanDialog({required this.material, super.key});

  /// 要加入计划的资料。
  final LearningMaterialData material;

  @override
  ConsumerState<AddLearningPlanDialog> createState() =>
      _AddLearningPlanDialogState();
}

class _AddLearningPlanDialogState extends ConsumerState<AddLearningPlanDialog> {
  final Set<int> _days = <int>{};

  /// `null` ⇒ 尚未手选，取可选时长的第一项。
  int? _minutes;
  bool _saving = false;

  /// 提醒时刻（当天第几分钟）；null = 留空 ⇒ 不提醒（B90 · D-4）。
  ///
  /// B93-W2（B2）：改由共用控件 [TimeField] 产出，不再手填 `HH:mm`
  /// —— 也就没有「非法输入」这一态，校验只剩「有没有值」。
  int? _remindMinute;

  /// 两个提醒通道的勾选态。
  ReminderSelection _reminder = ReminderSelection.none;

  Future<void> _confirm(int? minutes) async {
    if (_days.isEmpty || minutes == null || _saving) {
      return;
    }
    final int? remindMinute = _remindMinute;
    setState(() => _saving = true);
    int mask = 0;
    for (final int iso in _days) {
      mask |= WeekdayMask.bitOf(iso);
    }
    final String weekStart = ref.read(learningWeekStartProvider);
    final LearningRepository repo = ref.read(learningRepositoryProvider);
    await repo.createPlan(
      materialId: widget.material.id,
      weekdayMask: mask,
      dailyMinutes: minutes,
      startDay: weekStart,
      // B90（D-4）：三个字段都可缺省 —— 时刻留空 ⇒ 不提醒，行为与今天一致；
      // 没时刻就没有提醒锚点，两个通道强制为关，不把勾选带出去。
      remindMinute: remindMinute,
      notifyPc: remindMinute != null && _reminder.notifyPc,
      notifyMobile: remindMinute != null && _reminder.notifyMobile,
    );
    await repo.ensureWeek(weekStart);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final List<LearningSectionData> sections =
        ref.watch(learningSectionsProvider(widget.material.id)).asData?.value ??
        const <LearningSectionData>[];
    final List<int> options = <int>{
      for (final LearningSectionData s in sections) s.minutes,
    }.toList()..sort();
    final int? selected = _minutes ?? (options.isEmpty ? null : options.first);

    return AlertDialog(
      key: const ValueKey<String>('learning-plan-dialog'),
      title: Text(l10n.learningPlanDialogTitle),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              widget.material.title,
              key: const ValueKey<String>('learning-plan-dialog-material'),
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs14,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: t.ink,
              ),
            ),
            const SizedBox(height: SpacingTokens.snugWide),
            Text(
              l10n.learningPlanWeekdayLabel,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs11,
                height: 1.4,
                color: t.meta,
              ),
            ),
            const SizedBox(height: SpacingTokens.fine),
            Wrap(
              spacing: SpacingTokens.fine,
              runSpacing: SpacingTokens.fine,
              children: <Widget>[
                for (int iso = 1; iso <= 7; iso++)
                  TextButton(
                    key: ValueKey<String>('learning-plan-weekday-$iso'),
                    style: learningTextButtonStyle(
                      context,
                      active: _days.contains(iso),
                    ),
                    onPressed: () => setState(() {
                      if (!_days.remove(iso)) {
                        _days.add(iso);
                      }
                    }),
                    child: Text(l10n.domainWeekdayFull[iso - 1]),
                  ),
              ],
            ),
            const SizedBox(height: SpacingTokens.lg),
            InputDecorator(
              decoration: InputDecoration(
                labelText: l10n.learningPlanDailyMinutes,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radius),
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  key: const ValueKey<String>('learning-plan-daily-minutes'),
                  isDense: true,
                  value: selected,
                  hint: Text(l10n.learningSectionFieldMinutes),
                  items: <DropdownMenuItem<int>>[
                    for (final int minutes in options)
                      DropdownMenuItem<int>(
                        value: minutes,
                        child: Text(l10n.learningSectionMinutes(minutes)),
                      ),
                  ],
                  onChanged: (int? value) => setState(() => _minutes = value),
                ),
              ),
            ),
            const SizedBox(height: SpacingTokens.snugWide),
            // B90（D-4）：提醒时刻可留空。留空 ⇒ 本轮计划一条 `plan_item`
            // 都不带 `planned_start`，提醒通道逐条置灰（见 `ReminderCheckboxes`
            // 的 `enabled`）—— 排了时刻才谈得上勾通道。
            // B93-W2（B2）：手填 `HH:mm` 换成小时/分下拉。
            TimeField(
              minuteOfDay: _remindMinute,
              onChanged: (int? value) => setState(() => _remindMinute = value),
            ),
            const SizedBox(height: SpacingTokens.sm),
            ReminderCheckboxes(
              value: _reminder,
              enabled: _remindMinute != null,
              onChanged: (ReminderSelection value) =>
                  setState(() => _reminder = value),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('learning-plan-cancel'),
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.learningPlanCancel),
        ),
        TextButton(
          key: const ValueKey<String>('learning-plan-confirm'),
          style: learningTextButtonStyle(context, active: true),
          onPressed: _days.isEmpty || selected == null
              ? null
              : () => _confirm(selected),
          child: Text(l10n.learningPlanConfirm),
        ),
      ],
    );
  }
}
