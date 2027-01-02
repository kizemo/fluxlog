// =============================================================================
// B93 · 共用「小时下拉 + 分钟下拉」时间选择控件
// =============================================================================
// 为什么要有它：
//   手填 `HH:mm` 要么输错格式、要么被迫自己记住「现在几点」；下拉把可选项直接
//   摆出来，24×60 的取值域由控件本身兜住，调用方不必再写一遍解析 + 校验 +
//   错误文案（旧实现每处都抄了一份 `parseMinuteOfDay` + 一句 `xxxTimeInvalid`）。
//
// 为什么是受控组件（自己不持有状态）：
//   同一个时刻在对话框里会被别处牵动（例如「清除」之后提醒开关必须立刻变成
//   禁用态）。状态分两份迟早会漂，所以这里只认 `minuteOfDay` 入参，变化一律经
//   `onChanged` 上抛，由调用方的 `setState` 决定新值。
//
// 为什么未选小时时分钟下拉禁用：
//   先定小时再定分钟是唯一的输入顺序 —— 没有小时就没有「几分」的语义，
//   允许先选分钟会逼 `onChanged` 在「小时未知」时凭空编一个 0 点出来。
// =============================================================================

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 「小时下拉 + 分钟下拉」时间选择控件（0..1439 的分钟数口径）。
class TimeField extends StatelessWidget {
  /// 创建控件。
  const TimeField({
    super.key,
    required this.minuteOfDay,
    required this.onChanged,
    this.enabled = true,
  });

  /// 小时下拉的键。
  static const ValueKey<String> hourKey = ValueKey<String>('time-field-hour');

  /// 分钟下拉的键。
  static const ValueKey<String> minuteKey =
      ValueKey<String>('time-field-minute');

  /// 清除按钮的键。
  static const ValueKey<String> clearKey = ValueKey<String>('time-field-clear');

  /// 当前时刻（0..1439）；null = 未选择时刻。
  final int? minuteOfDay;

  /// 时刻变化回调：新的 0..1439，或 null（清除）。
  final ValueChanged<int?> onChanged;

  /// 是否可交互。false 时两个下拉与清除按钮全部禁用。
  final bool enabled;

  /// 两位补零（`0` → `00`，`23` → `23`）。
  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeTokens t = context.tokens;
    final int? minute = minuteOfDay;
    final int? hour = minute == null ? null : minute ~/ 60;
    final int? minutePart = minute == null ? null : minute % 60;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: _field(
            label: l10n.timeFieldHourLabel,
            meta: t.meta,
            child: DropdownButton<int>(
              key: hourKey,
              value: hour,
              isDense: true,
              isExpanded: true,
              hint: Text(
                l10n.timeFieldSelectHour,
                style: TextStyle(fontSize: AppFonts.fs13, color: t.meta),
              ),
              items: <DropdownMenuItem<int>>[
                for (int h = 0; h < 24; h++)
                  DropdownMenuItem<int>(
                    value: h,
                    child: Text(
                      _twoDigits(h),
                      style: TextStyle(fontSize: AppFonts.fs13, color: t.ink),
                    ),
                  ),
              ],
              onChanged: !enabled
                  ? null
                  : (int? next) {
                      if (next == null) {
                        return;
                      }
                      // 已有分钟就沿用，没有就从 0 分起 —— 与「先定小时」的
                      // 输入顺序一致。
                      onChanged(next * 60 + (minutePart ?? 0));
                    },
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _field(
            label: l10n.timeFieldMinuteLabel,
            meta: t.meta,
            child: DropdownButton<int>(
              key: minuteKey,
              value: minutePart,
              isDense: true,
              isExpanded: true,
              hint: Text(
                l10n.timeFieldSelectMinute,
                style: TextStyle(fontSize: AppFonts.fs13, color: t.meta),
              ),
              items: <DropdownMenuItem<int>>[
                for (int m = 0; m < 60; m++)
                  DropdownMenuItem<int>(
                    value: m,
                    child: Text(
                      _twoDigits(m),
                      style: TextStyle(fontSize: AppFonts.fs13, color: t.ink),
                    ),
                  ),
              ],
              // 未选时刻 ⇒ 分钟无从谈起，禁用（契约 B1 第 4 条）。
              onChanged: !enabled || hour == null
                  ? null
                  : (int? next) {
                      if (next == null) {
                        return;
                      }
                      onChanged(hour * 60 + next);
                    },
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          key: clearKey,
          tooltip: l10n.timeFieldClear,
          // 未选时刻时按钮保留可见但禁用：位置不跳动，用户也不会误以为
          // 「清除」能把别的东西清掉。
          onPressed: enabled && minute != null ? () => onChanged(null) : null,
          icon: const Icon(Icons.clear, size: 18),
        ),
      ],
    );
  }

  /// 下拉 + 上方小标签（与详情窗其它字段的「10px 灰色标签」同口径）。
  Widget _field({
    required String label,
    required Color meta,
    required Widget child,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: TextStyle(fontSize: AppFonts.fs10, color: meta)),
        const SizedBox(height: SpacingTokens.micro),
        child,
      ],
    );
  }
}
