// =============================================================================
// B79 · 可复用的提醒勾选组件
// =============================================================================
// 「添加到计划」有多个入口（时间轴空档、待办入格、习惯入格、今日页……），
// 提醒的勾选框必须长得一样、键位一样，否则每个入口的测试都要重新猜控件名。
//
// 没有 `plannedStart` 的入口一律 [enabled] = false 并显示说明文案：
// **绝不能**让用户勾了却被静默丢弃。
// =============================================================================

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import 'reminder_selection.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 两个提醒通道的勾选框（默认都不勾）。
class ReminderCheckboxes extends StatelessWidget {
  /// 创建组件。
  const ReminderCheckboxes({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  /// PC 气泡勾选框的键。
  static const ValueKey<String> pcKey =
      ValueKey<String>('reminder-pc-checkbox');

  /// 手机通知勾选框的键。
  static const ValueKey<String> mobileKey =
      ValueKey<String>('reminder-mobile-checkbox');

  /// 「无法设置提醒」说明文案的键。
  static const ValueKey<String> disabledHintKey =
      ValueKey<String>('reminder-disabled-hint');

  /// 当前勾选值。
  final ReminderSelection value;

  /// 勾选变化回调；[enabled] 为 false 时不会触发。
  final ValueChanged<ReminderSelection>? onChanged;

  /// 是否可勾选。没有开始时刻的入口传 false。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeTokens t = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        CheckboxListTile(
          key: pcKey,
          value: value.notifyPc,
          onChanged: enabled
              ? (bool? checked) =>
                  onChanged?.call(value.copyWith(notifyPc: checked ?? false))
              : null,
          dense: true,
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            l10n.commonReminderPc,
            style: TextStyle(fontSize: AppFonts.fs13, color: t.ink),
          ),
        ),
        CheckboxListTile(
          key: mobileKey,
          value: value.notifyMobile,
          onChanged: enabled
              ? (bool? checked) => onChanged
                  ?.call(value.copyWith(notifyMobile: checked ?? false))
              : null,
          dense: true,
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            l10n.commonReminderMobile,
            style: TextStyle(fontSize: AppFonts.fs13, color: t.ink),
          ),
        ),
        if (!enabled)
          Padding(
            padding: const EdgeInsets.only(left: SpacingTokens.xs, top: SpacingTokens.micro),
            child: Text(
              l10n.commonReminderNoStartTime,
              key: disabledHintKey,
              style: TextStyle(fontSize: AppFonts.fs12, color: t.meta),
            ),
          ),
      ],
    );
  }
}