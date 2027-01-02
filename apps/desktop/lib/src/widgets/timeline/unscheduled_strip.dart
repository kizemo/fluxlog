// =============================================================================
// 方格时间轴 · 未排期带
// =============================================================================
// 为什么需要这条带：
//   「今日计划」整段删掉之后，`_AddPlanItemBar`（＋ 手写一条）写进去的条目
//   只有标题、没有 `planned_start` / `planned_end`，而 `gridEntriesOf` 会
//   跳过一切没有起止的条目 —— 不补这条带，手写的条目在界面上就是**无底洞**：
//   库里有、屏幕上没有。所以未排期条目在这里以标题芯片列出，
//   拖进格子即由 `DayGrid._onDrop` 的 `plan:<id>` 分支写成排期。
//
// B93（需求 5）两处改造：
//   1. 带上移到方格**之前**（见 `today_page.dart`），并补一行可见标题 + 条数：
//      原先没有标题，用户看不出这堆芯片是什么、也不知道有几条。
//   2. 点芯片 ⇒ 打开与格子芯片同一份详情窗（`showPlanItemDetailDialog`），
//      补上「只加点、不改内容」的缺口；拖拽排期照旧可用。
//
// B95 · W2（D-②）：开详情窗时**不再塞 09:00 落位**（`defaultStart` /
//   `defaultEnd` 传 `null`）。旧口径下「不动直接保存」会把该条写成 09:00 ⇒
//   它离开本带、静默进了方格 —— 用户只是看了一眼就被改了排期。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../theme/app_tokens.dart';
import '../priority_hover_bubble.dart';
import '../../theme/spacing_tokens.dart';
import 'plan_item_detail_dialog.dart';
import 'plan_item_detail_save.dart';
import '../../theme/app_fonts.dart';

/// 「未排期」带：只列还没有起止时间的条目，可拖进格子排期。
class UnscheduledStrip extends ConsumerWidget {
  /// 创建未排期带。
  const UnscheduledStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<PlanItemData> rows =
        ref.watch(planItemsProvider).asData?.value ?? const <PlanItemData>[];
    final List<PlanItemData> pending = <PlanItemData>[
      for (final PlanItemData row in rows)
        if (row.plannedStart == null && row.plannedEnd == null) row,
    ];
    if (pending.isEmpty) {
      return const SizedBox.shrink();
    }
    final ThemeTokens t = context.tokens;
    final String unsetLabel =
        ref.watch(appLocalizationsProvider).priorityUnsetLabel;
    // 标题带条数：`unscheduledStripTitle` 是**无参** getter（l10n 不在本批
    // 写集内），条数由这里拼，格式 `标题 (N)` —— 与 `dialogPoolAvailable`
    // 一类「文案 + 数字」的既有样式一致。
    final String title =
        '${ref.watch(appLocalizationsProvider).unscheduledStripTitle} '
        '(${pending.length})';
    return Padding(
      key: const ValueKey<String>('unscheduled-strip'),
      // 上 8 下 8：带上面紧挨着 `_TodayHabitMarks` 之后的 `gapCard`，
      // 下面直接接方格；空列表时整条不渲染 ⇒ 这两处内距也不会出现。
      padding: const EdgeInsets.only(top: SpacingTokens.sm, bottom: SpacingTokens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            key: const ValueKey<String>('unscheduled-strip-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: AppFonts.fs11_5, color: t.meta),
          ),
          const SizedBox(height: SpacingTokens.fine),
          Wrap(
            spacing: SpacingTokens.sm,
            runSpacing: SpacingTokens.sm,
            children: <Widget>[
              for (final PlanItemData row in pending)
                Draggable<String>(
                  data: 'plan:${row.id}',
                  feedback: Material(
                    color: Colors.transparent,
                    // 拖动中的影子是纯展示：不挂写入回调，免得拖拽时误落库。
                    child: _chip(
                      row,
                      t,
                      unsetLabel: unsetLabel,
                      onChanged: null,
                    ),
                  ),
                  // 点 = 打开详情窗，拖 = 排期（`DayGrid._onDrop` 的 `plan:<id>`
                  // 分支）。`ImmediateMultiDragGestureRecognizer` 要越过 hit slop
                  // 才接受，原地按一下不会被拖拽抢走 —— 与 `day_grid.dart`
                  // 芯片「既拖拽又可点开详情」同一范式。
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openDetail(context, ref, row),
                    child: _chip(
                      row,
                      t,
                      unsetLabel: unsetLabel,
                      onChanged: (Quadrant? next) =>
                          _setQuadrant(context, ref, row.id, next),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// 打开条目详情窗：与格子芯片同一份 `showPlanItemDetailDialog` + 同一份
  /// `savePlanItemDetails`，不另造第二套表单。
  ///
  /// B95 · W2：**不再塞 09:00 落位**。未排期条目两列皆空 ⇒ `defaultStart` /
  /// `defaultEnd` 传 `null` ⇒ 窗内显示「未排时段」空态。旧口径（塞 09:00 /
  /// 09:30）会让「不动直接保存」把该条静默排进 09:00，从而离开本带 —— 那正是
  /// D-② 缺陷本身。
  Future<void> _openDetail(
    BuildContext context,
    WidgetRef ref,
    PlanItemData row,
  ) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final result = await showPlanItemDetailDialog(
      context,
      item: row,
      todayIso: ref.read(todayProvider),
      defaultStart: null,
      defaultEnd: null,
    );
    if (result == null) {
      return;
    }
    final bool saved = await savePlanItemDetails(
      ref: ref,
      item: row,
      result: result,
    );
    if (!saved) {
      // 保存失败不许静默：仓库层已经把原文 `debugPrint` 出去，这里给用户
      // 一条可见回落，避免「点了保存、屏幕上什么都没变」。
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            ref.read(appLocalizationsProvider).timelineWriteFailed('plan_item'),
          ),
        ),
      );
      return;
    }
    // 写完让条目流重取：写成功的条目已带上起止 ⇒ 下帧离开本带、进方格。
    ref.invalidate(planItemsProvider);
  }

  /// 改某条未排期条目的四象限（`null` = 取消分级）。
  ///
  /// 走 `PlanItemRepository.setQuadrant`，与方格条目同一个写入口；
  /// `planItemsProvider` 是流，写完自动回流 ⇒ 字形与气泡结论一起更新。
  Future<void> _setQuadrant(
    BuildContext context,
    WidgetRef ref,
    String id,
    Quadrant? quadrant,
  ) async {
    // 跨 await 用 `context` 会被 lint 拦，先把 messenger 取出来。
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(repositoriesProvider).planItem.setQuadrant(id, quadrant);
    } on Object catch (error) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            ref.read(appLocalizationsProvider).timelineWriteFailed('$error'),
          ),
        ),
      );
    }
  }

  Widget _chip(
    PlanItemData row,
    ThemeTokens t, {
    required String unsetLabel,
    required ValueChanged<Quadrant?>? onChanged,
  }) {
    // 与 `day_grid.dart` 的格子芯片同一条规矩：行里存码值，渲染层自己解析；
    // 无法识别（未来 schema）当作未分级 —— 不画标记、不占位、不抛异常。
    final Quadrant? quadrant = Quadrant.fromCode(row.quadrant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.xs),
      decoration: BoxDecoration(
        color: t.slotPlan,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.hair),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (quadrant != null) ...<Widget>[
            PriorityHoverBubble(
              quadrant: quadrant,
              title: row.title,
              onChanged: onChanged,
              ownerKey: 'strip-${row.id}',
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              row.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: AppFonts.fs11, color: t.ink2),
            ),
          ),
          // 未分级与 `day_grid.dart` 同一条规矩：不画标记（不是画空标记）、
          // 不留占位，只补一处 meta 说明 —— 否则「没分级」和「分级没渲染出来」
          // 在界面上不可分。
          if (quadrant == null) ...<Widget>[
            const SizedBox(width: 4),
            Text(
              unsetLabel,
              style: TextStyle(fontSize: AppFonts.fs10, color: t.faint),
            ),
          ],
        ],
      ),
    );
  }
}
