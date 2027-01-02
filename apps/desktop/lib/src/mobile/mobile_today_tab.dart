// =============================================================================
// tab 1 · 今日概览（B60 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 今日条目数 / 最近条目 / 习惯打卡（可勾选）。数据全部来自 `core_data` 仓储，
// 与桌面端同一份口径（`todayProvider`）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_home.dart';
import 'mobile_strings.dart';
import 'mobile_timeline.dart';

/// 今日概览页（tab 1）。
class MobileTodayTab extends ConsumerWidget {
  /// 构造。
  const MobileTodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final String date = ref.watch(todayProvider);
    final AsyncValue<List<PlanItemData>> entriesAsync =
        ref.watch(mobileTodayEntriesProvider);
    final AsyncValue<List<HabitData>> habitsAsync =
        ref.watch(mobileHabitsProvider);
    final AsyncValue<List<HabitCheckinData>> checkinsAsync =
        ref.watch(mobileCheckinsProvider);

    final List<PlanItemData> entries = <PlanItemData>[
      ...?entriesAsync.asData?.value,
    ]..sort((PlanItemData a, PlanItemData b) => b.createdAt.compareTo(a.createdAt));
    final List<HabitData> habits = <HabitData>[...?habitsAsync.asData?.value];
    // 「已打卡」的判据是**计数 > 0**（不是 `status == 'done'`）：取消打卡后仓储
    // 保留那一行（`value = 0`、`status` 不变），按 status 判会永远算已打卡。
    final Set<String> checked = <String>{
      for (final HabitCheckinData row
          in checkinsAsync.asData?.value ?? const <HabitCheckinData>[])
        if (row.value > 0) row.habitId,
    };
    final int doneCount =
        entries.where((PlanItemData e) => e.status == 'done').length;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(mobileTodayEntriesProvider);
        ref.invalidate(mobileHabitsProvider);
        ref.invalidate(mobileCheckinsProvider);
        try {
          await ref.read(mobileTodayEntriesProvider.future);
        } on Object {
          // 失败由下面的 error 分支展示，下拉动作本身不抛。
        }
      },
      // 非惰性滚动：今日页内容有界（≤3 条最近 + 全部习惯 + 时间轴），改成
      // 一次性构建。否则 B63 W1 插入时间轴后，下面的小节被挤出视口再叠上
      // cacheExtent 之外就不再被 build，`find.text` 与 `ensureVisible` 全部落空。
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
          Text(t.mobileTodayTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: SpacingTokens.micro),
          Text('$date · ${t.mobilePullToRefresh}',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: SpacingTokens.lg),
          Wrap(
            spacing: SpacingTokens.sm,
            runSpacing: SpacingTokens.sm,
            children: <Widget>[
              _StatChip(label: t.mobileStatEntries, value: '${entries.length}'),
              _StatChip(label: t.mobileStatDone, value: '$doneCount'),
              _StatChip(
                label: t.mobileStatHabits,
                value: t.mobileHabitCount(checked.length, habits.length),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.xl),
          // 图形化时间轴（B63 W1）：与桌面 `today_page` 同口径的 15 分钟网格，
          // 纯展示 + 手势都在移动侧自写，不 import 桌面平台件。
          const MobileTimelineSection(),
          const SizedBox(height: SpacingTokens.xl),
          Text(t.mobileRecentTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: SpacingTokens.xs),
          if (entriesAsync.isLoading && entries.isEmpty)
            Text(t.mobileLoading)
          else if (entriesAsync.hasError)
            Text(
              t.mobileLoadFailed('${entriesAsync.error}'),
              style: TextStyle(color: theme.colorScheme.error),
            )
          else if (entries.isEmpty)
            Text(t.mobileTodayEmpty, style: theme.textTheme.bodyMedium)
          else
            for (final PlanItemData entry in entries.take(3))
              MobileEntryRow(entry: entry),
          const SizedBox(height: SpacingTokens.xl),
          // 小节标题右侧挂「管理习惯」入口（B61 T1）：管理口径是
          // `listActive()`，与今日是否排程无关。
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  t.mobileHabitTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton(
                key: const ValueKey<String>('mobile-habit-manage'),
                onPressed: () => _openHabitManager(context),
                child: Text(t.mobileHabitManage),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.xs),
          if (habitsAsync.isLoading && habits.isEmpty)
            Text(t.mobileLoading)
          else if (habitsAsync.hasError)
            Text(
              t.mobileLoadFailed('${habitsAsync.error}'),
              style: TextStyle(color: theme.colorScheme.error),
            )
          else if (habits.isEmpty)
            Text(t.mobileHabitEmpty, style: theme.textTheme.bodyMedium)
          else
            for (final HabitData habit in habits)
              _HabitRow(
                habit: habit,
                checked: checked.contains(habit.id),
                onChanged: (bool value) =>
                    _toggleHabitCheckin(context, ref, habit, value),
              ),
          ],
        ),
      ),
    );
  }
}

/// 打开习惯管理弹层（B61 T1）。列表口径是 `listActive()`（未归档）而不是
/// 今日排程：起算日在未来、或只排某几个星期几的习惯照样能改、能归档。
Future<void> _openHabitManager(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => const MobileHabitManagerSheet(),
  );
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.md, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(value, style: theme.textTheme.titleMedium),
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({
    required this.habit,
    required this.checked,
    required this.onChanged,
  });

  final HabitData habit;
  final bool checked;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Checkbox(
          key: ValueKey<String>('mobile-habit-${habit.id}'),
          value: checked,
          onChanged: (bool? value) => onChanged(value ?? false),
        ),
        Expanded(
          child: Text(
            habit.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}

/// 勾选 / 取消勾选一次习惯打卡（真写库，与 PC 同事务）。
///
/// 勾选 ⇒ `incrementCheckinAndBackfill`：计数 +1 **并且**在同事务里回填一条
/// `plan_item`（`source_type='habit'`）—— 手机上打完卡，今日计划里立刻看得见
/// 痕迹（这是 B63 W4b 诉求 2 的根因：原来只写打卡表，不回填计划）。
/// 取消 ⇒ `decrementCheckinAndBackfill`：只把计数减一（PC 的取消口径）。
///
/// 不用 `upsertCheckin(status: skip)` 充当「取消」：`skip` 的语义是「今天不做、
/// 不断连击」，与「取消勾选」是两件事。
Future<void> _toggleHabitCheckin(
  BuildContext context,
  WidgetRef ref,
  HabitData habit,
  bool checked,
) async {
  final AppLocalizations t = L10nScope.of(context);
  final String date = ref.read(todayProvider);
  try {
    final FluxLogRepositories repos = ref.read(repositoriesProvider);
    if (checked) {
      await repos.habit.incrementCheckinAndBackfill(
        habitId: habit.id,
        date: date,
      );
    } else {
      await repos.habit.decrementCheckinAndBackfill(
        habitId: habit.id,
        date: date,
      );
    }
    _invalidateHabitViews(ref);
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.mobileCheckinFailed('$error'))),
    );
  }
}

/// 打卡 / 取消后要失效的 provider 清单（今日页与习惯页同口径）。
void _invalidateHabitViews(WidgetRef ref) {
  ref.invalidate(mobileCheckinsProvider);
  ref.invalidate(mobileTodayEntriesProvider);
  ref.invalidate(mobileHistoryEntriesProvider);
  ref.invalidate(mobileHabitsProvider);
}