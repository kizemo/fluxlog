// =============================================================================
// 待办池 · 循环任务区块
// =============================================================================
// 为什么需要这块：
//   循环任务的唯一入口原先只有右轨「循环任务」面板上那枚 `＋`，而右轨只在
//   主页可见 —— 待办池页完全没有入口，用户在这个页面想「建一条每周三 09:00
//   的事」得先切回主页。B93 需求 2 要求：待办池页面直接给出列表 + 添加入口 +
//   逐条编辑。
//
// 口径：
//   - 数据源复用 `activeRecurringTasksProvider`（`active=1 AND deleted_at IS NULL`），
//     不新造 provider；
//   - 按标题排序（同一批规则里标题是用户唯一的检索键，创建顺序没有意义）；
//   - 每行 = 标题 + 星期摘要 + `HH:mm` + 时长，行尾一枚「编辑」；
//   - 行标题本身也可点 ⇒ 与「编辑」同一动作（同一份对话框）。
// =============================================================================

// `RecurringTaskData` 是 drift 生成的数据类（`connection.g.dart`），
// 只从 `core_db` 导出；`core_data` 不转发它，故本文件不 import `core_data`。
// `core_db` 与 `core_domain` 都导出叫 `Todo` 的名字（drift 表 vs 实体），
// 本文件只用实体，故把表的那个藏掉。
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
// `L10nFormat`（`joinList`）定义在 `l10n_scope.dart`，不在 `app_localizations.dart`。
import '../l10n/l10n_scope.dart';
// `weekdayNameOf` 是 `DomainL10n` 上的扩展 ⇒ 必须把声明它的库 import 进来。
import '../l10n/parts/domain.dart';
import '../providers_recurring.dart';
import '../theme/app_tokens.dart';
import 'recurring_task_dialog.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 待办池页的「循环任务」区块：列表 + 「添加」+ 逐条「编辑」。
class RecurringTaskSection extends ConsumerWidget {
  /// 创建循环任务区块。
  const RecurringTaskSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeTokens t = context.tokens;
    final List<RecurringTaskData> active =
        ref.watch(activeRecurringTasksProvider).asData?.value ??
            const <RecurringTaskData>[];
    // 排序在 widget 内做：provider 的 `order by startMinute, id` 是给右轨
    // 时间轴用的；这里要的是「按标题查」，顺序由本区块自己说了算。
    final List<RecurringTaskData> rows = <RecurringTaskData>[...active]
      ..sort(
        (RecurringTaskData a, RecurringTaskData b) =>
            a.title.compareTo(b.title),
      );
    return Container(
      key: const ValueKey<String>('recurring-section'),
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.hairSoft, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  l10n.todoPoolRecurringTitle,
                  key: const ValueKey<String>('recurring-section-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppFonts.fs12_5,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const ValueKey<String>('recurring-add'),
                onPressed: () => showRecurringTaskDialog(context),
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(
                    horizontal: SpacingTokens.sm,
                    vertical: SpacingTokens.xs,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: t.accentInk,
                ),
                child: Text(
                  l10n.recurringTaskAddAction,
                  style: const TextStyle(fontSize: AppFonts.fs11_5),
                ),
              ),
            ],
          ),
          // 空列表只留标题 + 「添加」：不画空态插画、不写「还没有循环任务」
          // 之类的第二套文案（l10n 不在本批写集内）。
          for (final RecurringTaskData rule in rows) ...<Widget>[
            const SizedBox(height: SpacingTokens.fine),
            _RecurringRow(
              key: ValueKey<String>('recurring-row-${rule.id}'),
              rule: rule,
              l10n: l10n,
              t: t,
              onEdit: () => showRecurringTaskDialog(context, existing: rule),
            ),
          ],
        ],
      ),
    );
  }
}

/// 一行循环任务：标题（可点）+ 星期摘要 + `HH:mm` + 时长 + 「编辑」。
class _RecurringRow extends StatelessWidget {
  const _RecurringRow({
    super.key,
    required this.rule,
    required this.l10n,
    required this.t,
    required this.onEdit,
  });

  /// 该行的规则实体。
  final RecurringTaskData rule;

  /// 本地化文案（由上层取一次，子 widget 不再各自 `AppLocalizations.of`）。
  final AppLocalizations l10n;

  /// 主题 token。
  final ThemeTokens t;

  /// 打开编辑对话框（行标题与本行「编辑」是同一个动作）。
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    // 星期摘要与 `recurring_rail_panel.dart` 同一套口径：整词走 l10n，
    // 特例（每天 / 全选 / 工作日 / 周末）用现成 getter，其余走 joinList。
    final String weekdayText = switch (rule.weekdayMask) {
      WeekdayMask.none => l10n.none,
      WeekdayMask.all => l10n.every,
      WeekdayMask.workdays => l10n.workdays,
      WeekdayMask.weekend => l10n.weekend,
      final int mask => L10nFormat(
        l10n.language,
      ).joinList(WeekdayMask.weekdaysOf(mask).map(l10n.weekdayNameOf)),
    };
    // 时刻越界（未来 schema）不给假值，与右轨同一条：画 `--:--`。
    final String time = rule.startMinute >= 0 && rule.startMinute < minutesPerDay
        ? formatMinuteOfDay(rule.startMinute)
        : '--:--';
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.microTight),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    rule.title,
                    key: ValueKey<String>('recurring-title-${rule.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: AppFonts.fs12_5, color: t.ink),
                  ),
                  const SizedBox(height: SpacingTokens.hairline),
                  Text(
                    '$time · ${l10n.dialogRecurringSummary(weekdayText, rule.durationMinutes, l10n.dialogRuleActiveOn)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: AppFonts.fs11, color: t.faint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: ValueKey<String>('recurring-edit-${rule.id}'),
              onPressed: onEdit,
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.xs),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: t.accentInk,
              ),
              child: Text(
                l10n.recurringTaskEditAction,
                style: const TextStyle(fontSize: AppFonts.fs11_5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
