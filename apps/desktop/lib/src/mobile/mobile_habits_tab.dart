// =============================================================================
// 习惯页（B63 W3）· 底栏 tab 2「习惯」
// =============================================================================
// 底栏从「今日 / 记录 / 记一条 / 待办 / 更多」改成「今日 / 习惯 / 学习 / 待办 /
// 更多」之后，习惯从今日页里的一个小节升级成独立页：
//   * 列表口径 = `habit.listScheduledFor(today)`（`mobileHabitsProvider`），
//     与今日页同一份 provider —— 不在本页另建一套「今天该做什么」的筛选；
//   * 右上角「管理习惯」直接打开 B61 的 `MobileHabitManagerSheet`
//     （新增 / 编辑 / 归档都在那个弹层里，本页不复制第二份表单）；
//   * 勾选写库口径与今日页逐字一致：`incrementCheckinAndBackfill`（打卡 +
//     回填同一事务）/ `decrementCheckinAndBackfill`（取消只减计数），
//     写完失效今日条目 / 习惯 / 打卡三个 provider 让界面即时刷新。
//
// 三条纪律照旧：
//  * 不 import `window_manager` / `tray_manager` / `desktop_shell.dart`；
//  * 数据全部来自真实仓储，没有硬编码行、没有占位假数据；
//  * 不写死高度（正文是 ListView），200% 字号下不出 `RenderFlex overflowed`。
//
// 键名统一 `mobile-habits-*`：今日页用的是 `mobile-habit-<id>` /
// `mobile-habit-manage`，两页在 `IndexedStack` 里同时挂在树上，不能撞键。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import 'mobile_data.dart';
import 'mobile_habit_sheet.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 习惯页：今日打卡 + 管理入口。
class MobileHabitsTab extends ConsumerWidget {
  /// 构造。
  const MobileHabitsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<HabitData>> habitsAsync =
        ref.watch(mobileHabitsProvider);
    final AsyncValue<List<HabitCheckinData>> checkinsAsync =
        ref.watch(mobileCheckinsProvider);

    final List<HabitData> habits =
        habitsAsync.asData?.value ?? const <HabitData>[];
    final List<HabitCheckinData> checkins =
        checkinsAsync.asData?.value ?? const <HabitCheckinData>[];
    final Map<String, HabitCheckinData> checkinByHabit =
        <String, HabitCheckinData>{
      for (final HabitCheckinData row in checkins) row.habitId: row,
    };
    final int doneCount = habits
        .where((HabitData habit) => (checkinByHabit[habit.id]?.value ?? 0) > 0)
        .length;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(mobileHabitsProvider);
        ref.invalidate(mobileCheckinsProvider);
        await ref.read(mobileHabitsProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  t.mobileHabitsTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              TextButton(
                key: const ValueKey<String>('mobile-habits-manage'),
                onPressed: () => _openHabitManager(context),
                child: Text(t.mobileHabitManage),
              ),
            ],
          ),
          Text(t.mobileHabitsSubtitle, style: theme.textTheme.bodySmall),
          const SizedBox(height: SpacingTokens.sm),
          if (habitsAsync.isLoading && habits.isEmpty)
            Text(t.mobileLoading)
          else if (habitsAsync.hasError)
            Text(
              t.mobileLoadFailed('${habitsAsync.error}'),
              style: TextStyle(color: theme.colorScheme.error),
            )
          else ...<Widget>[
            Text(
              t.mobileHabitsSummary(doneCount, habits.length),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: SpacingTokens.xs),
            if (habits.isEmpty)
              Text(t.mobileHabitEmpty, style: theme.textTheme.bodyMedium)
            else
              for (final HabitData habit in habits)
                _HabitCheckRow(
                  habit: habit,
                  checkin: checkinByHabit[habit.id],
                  onChanged: (bool value) =>
                      _toggleHabitCheckin(context, ref, habit, value),
                ),
          ],
        ],
      ),
    );
  }
}

/// 打开习惯管理弹层（B61 T1 的同一个组件，不另做一份表单）。
Future<void> _openHabitManager(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => const MobileHabitManagerSheet(),
  );
}

class _HabitCheckRow extends StatelessWidget {
  const _HabitCheckRow({
    required this.habit,
    required this.checkin,
    required this.onChanged,
  });

  final HabitData habit;
  final HabitCheckinData? checkin;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final bool checked = (checkin?.value ?? 0) > 0;
    final double? target = habit.targetCount;
    final String detail;
    if (target != null && target > 0) {
      final double current = checked ? (checkin?.value ?? 0) : 0;
      detail = t.mobileHabitsCountValue(
        _formatNumber(current),
        _formatNumber(target),
        // B87 W5：落库单位固定存中文「次」，显示层按当前语言映射；
        // 其它单位（分钟 / 页 / 公里 …）是用户自填的自由文本，原样透出。
        habit.targetUnit == '次' ? t.commonUnitTimes : habit.targetUnit,
      );
    } else {
      detail = checked ? t.mobileHabitsChecked : t.mobileHabitsUnchecked;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Checkbox(
          key: ValueKey<String>('mobile-habits-checkin-${habit.id}'),
          value: checked,
          onChanged: (bool? value) => onChanged(value ?? false),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                habit.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
              Text(detail, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// 把 `double` 写成界面用的短数字：整数不带 `.0`，小数最多两位。
String _formatNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.round().toString();
  }
  return value.toStringAsFixed(2);
}

/// 勾选 / 取消勾选一次习惯打卡（真写库，与 PC 同事务）。
///
/// 勾选 ⇒ `incrementCheckinAndBackfill`：计数 +1 **并且**在同事务里回填一条
/// `plan_item`（`source_type='habit'`），所以打卡在今日计划里立刻看得见。
/// 取消 ⇒ `decrementCheckinAndBackfill`：只把计数减一（PC 的取消口径）。
///
/// 不用 `upsertCheckin(status: skip)` 充当「取消」：`skip` 的语义是「今天不做、
/// 不断连击」，与「取消勾选」是两件事，口径混在一起统计就分叉了。
///
/// 「已勾选」的判据是**计数 > 0**（不是 `status == 'done'`）：取消后仓储保留
/// 那一行（`value = 0`，`status` 不变），按 status 判会永远显示「已打卡」。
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

/// 打卡 / 取消后要失效的 provider 清单。
///
/// 计数写在 `habit_checkin.value` 上、回填行写在 `plan_item` 上：打卡流是
/// StreamProvider（同值更新不一定重推），今日条目是 FutureProvider，两边都要
/// 显式失效，否则打卡数与今日计划里的回填行不会即时刷新。
void _invalidateHabitViews(WidgetRef ref) {
  ref.invalidate(mobileCheckinsProvider);
  ref.invalidate(mobileTodayEntriesProvider);
  ref.invalidate(mobileHistoryEntriesProvider);
  ref.invalidate(mobileHabitsProvider);
}