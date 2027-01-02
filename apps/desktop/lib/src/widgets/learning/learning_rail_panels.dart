import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../shell/key_bar.dart';
import '../shell/tool_rail.dart';
import 'learning_button_style.dart';
import 'learning_downloaded_panel.dart';
import 'learning_favorites_panel.dart';
import 'learning_plan_section.dart';
import '../../theme/spacing_tokens.dart';

/// 日志主页右轨的「学习计划」面板（B44 / A2 / 用户第 4 条意见）。
///
/// 与学习管理页的「学习计划」模块同源（`learningActivePlansProvider`），
/// 但形态不同：这里只列**一行一个计划**的「学习内容标题 + 学习按钮」，
/// 不显示进度与「结束」，把日志主页要做的动作压到最小 ——
/// 点一下就进学习页，学完由计时/标记自动回填到当天时间轴。
///
/// [onGo] 是壳层导航的写入口（`ShellHost._nav`），由 `todayRailPanels`
/// 透传；不给也能用，只是切不动页面（测试只验「意图」时会这样用）。
class LearningPlanRailPanel extends ConsumerWidget {
  /// 创建「学习计划」右轨面板。
  const LearningPlanRailPanel({super.key, this.onGo});

  /// 切页回调（参数是壳层的导航 id，本面板固定传 `learning`）。
  final void Function(String navId)? onGo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final ThemeTokens t = context.tokens;
    final List<LearningPlanData> plans =
        ref.watch(learningActivePlansProvider).asData?.value ??
        const <LearningPlanData>[];
    if (plans.isEmpty) {
      // 空态说清「这里能做什么」，不给一片空白。
      return Text(
        l10n.learningPlanAdd,
        key: const ValueKey<String>('rail-learning-plan-empty'),
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          height: 1.4,
          color: t.meta,
        ),
      );
    }
    final List<LearningMaterialData> materials =
        ref.watch(learningMaterialsProvider(null)).asData?.value ??
        const <LearningMaterialData>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final LearningPlanData plan in plans)
          _LearningPlanRailRow(
            plan: plan,
            materialTitle: learningMaterialTitle(materials, plan.materialId),
            fallbackTitle: l10n.learningPlanModuleTitle,
            studyLabel: l10n.learningTabStudy,
            onStudy: () {
              ref
                  .read(learningPageControllerProvider.notifier)
                  .studyNow(planId: plan.id, materialId: plan.materialId);
              onGo?.call('learning');
            },
          ),
      ],
    );
  }
}

class _LearningPlanRailRow extends StatelessWidget {
  const _LearningPlanRailRow({
    required this.plan,
    required this.materialTitle,
    required this.fallbackTitle,
    required this.studyLabel,
    required this.onStudy,
  });

  final LearningPlanData plan;
  final String materialTitle;
  final String fallbackTitle;
  final String studyLabel;
  final VoidCallback onStudy;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    // 资料流还没出值时标题是空串：用面板标题占位，避免出现一行空白。
    final String title = materialTitle.trim().isEmpty
        ? fallbackTitle
        : materialTitle;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.micro),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              key: ValueKey<String>('rail-learning-plan-item-${plan.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs12,
                height: 1.4,
                color: t.ink,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.gapSec),
          TextButton(
            key: ValueKey<String>('rail-learning-start-${plan.id}'),
            style: learningTextButtonStyle(context, active: true),
            onPressed: onStudy,
            child: Text(studyLabel),
          ),
        ],
      ),
    );
  }
}

/// 学习管理页的右轨三块（**顺序即展示顺序**）：学习计划 → 已下载 → 收藏。
///
/// 抽成顶层函数是为了让 widget test 能在不启动窗口壳的前提下按**生产同一份
/// 清单**渲染右轨（与 `app.dart` 的 `todayRailPanels()` 同口径）。
///
/// 「学习计划」直接复用既有的 [LearningPlanSection]（`showHeader: false`
/// ⇒ 面板标题由 `ShellRailPanel.title` 提供，不重复渲染模块标题）。
List<ShellRailPanel> learningRailPanels(BuildContext context) {
  final AppLocalizations t = shellLocalizationsOf(context);
  return <ShellRailPanel>[
    ShellRailPanel(
      title: t.learningPlanModuleTitle,
      child: const LearningPlanSection(showHeader: false),
    ),
    ShellRailPanel(
      title: t.learningDownloadedPanelTitle,
      child: const LearningDownloadedPanel(),
    ),
    ShellRailPanel(
      title: t.learningFavoritesPanelTitle,
      child: const LearningFavoritesPanel(),
    ),
  ];
}

/// 学习管理页的快捷键清单：**空数组**（非 `null`）。
///
/// 壳层 `LedgerShell` 的口径是 `keyHints ?? shellKeyHintsFor(t)` ——
/// 传 `null` 会回落到壳层默认清单；传**空数组**才会让右轨不再出现
/// 「快捷键」面板（`resolvedKeyHints.isNotEmpty` 为 false）。
/// 只作用于学习管理页：其它页面仍传 `null`，快捷键面板保持原样。
List<ShellKeyHint> learningKeyHints() => const <ShellKeyHint>[];
