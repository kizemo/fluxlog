// =============================================================================
// 移动端循环任务列表（B63 W2 · B）
// =============================================================================
// 数据来源：`mobileRecurringRulesProvider` → `recurring.watchAll()`（真实 DB）。
//
// 为什么是 `watchAll()` 而不是 `watchActive()`：停用的规则必须留在列表里。
// 用 `watchActive()` 的话，用户关掉开关后规则就从列表消失，再也找不到、
// 也就无法重新启用 —— 那等于做了一个单向不可逆的开关。
//
// 两个纯函数（`mobileWeekdaySummary` / `mobileRecurringTimeLabel`）单独抽出来，
// 是为了让「星期组合」「时刻 + 时长」这两块文案能被测试直接断言，
// 不必每次挂一整棵树。
//
// 不写死高度：整段是 ListView 里的普通 Column，卡片用 `SwitchListTile` 的
// 内在高度；200% 字号下由 `ListTile` 自己长高。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import 'mobile_data.dart';
import 'mobile_recurring_sheet.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 星期之间的分隔符。中英都用间隔号，不值得为一个顿号再开一条 l10n 成员。
const String _kWeekdaySeparator = ' · ';

/// 把星期掩码翻成一句人话；掩码为 0（老脏数据）时返回空串。
String mobileWeekdaySummary(AppLocalizations t, int mask) {
  if (mask <= 0) {
    return '';
  }
  if (mask == WeekdayMask.all) {
    return t.mobileRecurringEveryday;
  }
  if (mask == WeekdayMask.workdays) {
    return t.mobileRecurringWorkdays;
  }
  if (mask == WeekdayMask.weekend) {
    return t.mobileRecurringWeekend;
  }
  final List<int> days = WeekdayMask.weekdaysOf(mask);
  if (days.isEmpty) {
    return '';
  }
  return days.map(t.mobileWeekdayName).join(_kWeekdaySeparator);
}

/// `09:00 · 30 分钟` 这样的「起始时刻 + 时长」文案。
///
/// `startMinute` 越界（脏数据）时回落 `--:--` 而不抛：一条坏行不该让整个
/// 列表页崩掉。
String mobileRecurringTimeLabel(
  AppLocalizations t,
  int startMinute,
  int durationMinutes,
) {
  final String clock =
      (startMinute >= 0 && startMinute < minutesPerDay)
          ? formatMinuteOfDay(startMinute)
          : '--:--';
  return '$clock$_kWeekdaySeparator'
      '${t.mobileRecurringDurationSummary(durationMinutes)}';
}

/// 循环规则列表段（当前内联在「更多」tab 里）。
class MobileRecurringSection extends ConsumerWidget {
  /// 构造。
  const MobileRecurringSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<RecurringTaskData>> asyncRules =
        ref.watch(mobileRecurringRulesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(t.mobileRecurringTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        Text(t.mobileRecurringSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.tonalIcon(
            key: const ValueKey<String>('mobile-recurring-new'),
            onPressed: () => showMobileRecurringCreateSheet(context),
            icon: const Icon(Icons.add),
            label: Text(t.mobileRecurringNew),
          ),
        ),
        const SizedBox(height: SpacingTokens.md),
        asyncRules.when(
          data: (List<RecurringTaskData> rules) => rules.isEmpty
              ? _empty(t, theme)
              : _ruleList(context, ref, t, rules),
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: SpacingTokens.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (Object error, StackTrace stack) => Padding(
            padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
            child: Text(t.mobileLoadFailed('$error')),
          ),
        ),
      ],
    );
  }

  Widget _empty(AppLocalizations t, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
      child: Text(
        t.mobileRecurringEmpty,
        key: const ValueKey<String>('mobile-recurring-empty'),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }

  Widget _ruleList(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations t,
    List<RecurringTaskData> rules,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final RecurringTaskData rule in rules)
          _ruleCard(context, ref, t, rule),
      ],
    );
  }

  Widget _ruleCard(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations t,
    RecurringTaskData rule,
  ) {
    final bool active = rule.active == 1;
    return Card(
      key: ValueKey<String>('mobile-recurring-card-${rule.id}'),
      margin: const EdgeInsets.only(bottom: SpacingTokens.sm),
      child: SwitchListTile(
        key: ValueKey<String>('mobile-recurring-switch-${rule.id}'),
        value: active,
        onChanged: (bool value) => _toggle(context, ref, t, rule, value),
        title: Text(
          rule.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              mobileWeekdaySummary(t, rule.weekdayMask),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              mobileRecurringTimeLabel(t, rule.startMinute, rule.durationMinutes),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Text(active ? t.mobileRecurringActive : t.mobileRecurringPaused),
          ],
        ),
      ),
    );
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations t,
    RecurringTaskData rule,
    bool value,
  ) async {
    try {
      await ref.read(repositoriesProvider).recurring.setActive(rule.id, value);
      ref.invalidate(mobileRecurringRulesProvider);
      ref.invalidate(mobileTodayEntriesProvider);
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.mobileRecurringToggleFailed('$error'))),
      );
    }
  }
}