// =============================================================================
// 记录页自定义区间弹层（B61 T2）
// =============================================================================
// 自建面板（brief §4.2 明确允许）：`showDateRangePicker` 自身不允许「起点晚于
// 终点」，非法区间在它上面根本不可达、取不到证；自建面板把校验放在本地，同时
// 天然不需要 `flutter_localizations`（也不改 `MaterialApp.locale`）。
//
// 校验失败一律**只**更新弹层内联提示：provider 不写、弹层不关、列表口径不动
// ——「保持上一次有效区间」是本实现明确选定的策略。
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';

/// 预设天数（含今天在内）：近 7 / 30 / 90 天。
const List<int> _kPresetDays = <int>[7, 30, 90];

/// 记录页自定义区间弹层：预设 chip + 起止日期输入 + 应用 / 恢复默认。
class MobileRecordsRangeSheet extends ConsumerStatefulWidget {
  /// 构造。
  const MobileRecordsRangeSheet({super.key});

  @override
  ConsumerState<MobileRecordsRangeSheet> createState() =>
      _RecordsRangeSheetState();
}

class _RecordsRangeSheetState extends ConsumerState<MobileRecordsRangeSheet> {
  late final TextEditingController _start;
  late final TextEditingController _end;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 打开时把「当前生效的区间」填进输入框：用户改的是一份草稿，
    // 不点「应用」就什么都不改。
    final String today = ref.read(todayProvider);
    final MobileDateRange range =
        ref.read(mobileRecordsRangeProvider) ?? mobileDefaultRange(today);
    _start = TextEditingController(text: range.start);
    _end = TextEditingController(text: range.end);
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  /// 预设 chip 只改草稿、不立即生效：与手填日期走同一个「应用」出口。
  void _applyPreset(int days) {
    final String today = ref.read(todayProvider);
    final DateTime end = DateTime.parse(today);
    final String start = mobileIsoDate(
      end.subtract(Duration(days: days - 1)),
    );
    setState(() {
      _start.text = start;
      _end.text = today;
      _error = null;
    });
  }

  void _apply() {
    final AppLocalizations t = L10nScope.of(context);
    final String start = _start.text.trim();
    final String end = _end.text.trim();
    if (!mobileIsCalendarDate(start) || !mobileIsCalendarDate(end)) {
      setState(() => _error = t.mobileRecordsRangeInvalidDate);
      return;
    }
    if (start.compareTo(end) > 0) {
      setState(() => _error = t.mobileRecordsRangeInvalidOrder);
      return;
    }
    ref.read(mobileRecordsRangeProvider.notifier).state =
        MobileDateRange(start: start, end: end);
    Navigator.of(context).pop();
  }

  /// 恢复默认近 30 天：把 provider 置回 `null`（默认口径的唯一真源）。
  void _reset() {
    ref.read(mobileRecordsRangeProvider.notifier).state = null;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('mobile-records-range-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            Text(t.mobileRecordsRangeTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: SpacingTokens.md),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.xs,
              children: <Widget>[
                for (final int days in _kPresetDays)
                  ActionChip(
                    key: ValueKey<String>('mobile-records-range-$days'),
                    label: Text(t.mobileRecordsRangePreset(days)),
                    onPressed: () => _applyPreset(days),
                  ),
              ],
            ),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-records-range-start'),
              controller: _start,
              decoration: InputDecoration(
                labelText: t.mobileRecordsRangeStartLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-records-range-end'),
              controller: _end,
              decoration: InputDecoration(
                labelText: t.mobileRecordsRangeEndLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.md),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: SpacingTokens.lg),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              children: <Widget>[
                FilledButton(
                  key: const ValueKey<String>('mobile-records-range-apply'),
                  onPressed: _apply,
                  child: Text(t.mobileRecordsRangeApply),
                ),
                TextButton(
                  key: const ValueKey<String>('mobile-records-range-reset'),
                  onPressed: _reset,
                  child: Text(t.mobileRecordsRangeReset),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}