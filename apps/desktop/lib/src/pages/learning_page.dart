import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learning_store.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../widgets/learning/learning_resource_section.dart';
import '../widgets/learning/learning_study_view.dart';
import '../theme/spacing_tokens.dart';

/// 学习页（B32 W4 真页面，替换 B16 的占位内容体）。
///
/// 结构按用户当轮规格（`docs/b32-plan.md` §1，优先级高于 `b19-plan` §14.2）：
/// **上部「学习计划」→ 下部「学习资源」**；学习资源的分类用**纵向标签**。
///
/// B34：学习计划**移进右轨**（`widgets/learning/learning_rail_panels.dart`），
/// 正文只剩标题 + 学习资源 —— 右轨三块的顺序与内容由那份清单决定。
///
/// B35：正文拆成**双标签页**（`docs/b35-plan.md` §3.4）：
/// * 「学习管理」= 原来的学习资源正文；
/// * 「学习」= 分节学习视图（进度条 / 目录 / 上一节 / 下一节）。
///
/// **标签即标题**：B32 的 `Text(l10n.learningPageTitle)` 由「学习管理」标签承担
/// —— 两者文案一致（`learningTabManage` 与 `learningPageTitle` 的 zh 都是
/// 「学习管理」），同时渲染会与 `b16_nav_learning_test.dart` 的
/// `findsNWidgets(2)`（导航项 + 页面文案）冲突。冲突已按 §6 纪律点名上报。
///
/// 本页是壳内**内容体**，不自建 `Scaffold`：滚动由 `LedgerPaper` 负责。
/// 数据只走 [`learning_store`] 里的 provider（W2 已冻结的 `LearningRepository`）。
class LearningPage extends ConsumerWidget {
  /// 创建学习页。
  const LearningPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LearningPageTab tab = ref.watch(learningPageControllerProvider).tab;

    return Column(
      key: const ValueKey<String>('learning-page-root'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const _LearningTabStrip(),
        const SizedBox(height: AppTokens.gapSec),
        if (tab == LearningPageTab.manage)
          const LearningResourceSection()
        else
          const LearningStudyView(),
      ],
    );
  }
}

/// 学习页内部的两个标签页（浏览器标签风格，沿用蓝图页标签条口径）。
class _LearningTabStrip extends ConsumerWidget {
  const _LearningTabStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final LearningPageTab tab = ref.watch(learningPageControllerProvider).tab;
    final LearningPageController controller = ref.read(
      learningPageControllerProvider.notifier,
    );

    return Container(
      key: const ValueKey<String>('learning-tab-strip'),
      color: t.paper,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          _LearningTab(
            buttonKey: const ValueKey<String>('learning-tab-manage'),
            indicatorKey: const ValueKey<String>(
              'learning-tab-indicator-manage',
            ),
            label: l10n.learningTabManage,
            active: tab == LearningPageTab.manage,
            onTap: () => controller.selectTab(LearningPageTab.manage),
          ),
          const SizedBox(width: 6),
          _LearningTab(
            buttonKey: const ValueKey<String>('learning-tab-study'),
            indicatorKey: const ValueKey<String>(
              'learning-tab-indicator-study',
            ),
            label: l10n.learningTabStudy,
            active: tab == LearningPageTab.study,
            onTap: () => controller.selectTab(LearningPageTab.study),
          ),
        ],
      ),
    );
  }
}

/// 单个标签页：活动态 = `inkWash` 底 + 顶部 3px 实色条 + 只圆顶部 8px；
/// 非活动态 = `sunken` 底。两态等高。
class _LearningTab extends StatelessWidget {
  const _LearningTab({
    required this.buttonKey,
    required this.indicatorKey,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final Key buttonKey;
  final Key indicatorKey;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return Stack(
      children: <Widget>[
        TextButton(
          key: buttonKey,
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: active ? t.inkWash : t.sunken,
            foregroundColor: active ? t.ink : t.meta,
            padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.lg, vertical: SpacingTokens.xs),
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            elevation: 0,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppTokens.chromeTabTopRadius),
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: AppFonts.display,
              fontFamilyFallback: AppFonts.displayFallback,
              fontSize: AppFonts.fs15,
              color: active ? t.ink : t.meta,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
        if (active)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(
              child: Container(
                key: indicatorKey,
                height: 3,
                decoration: BoxDecoration(
                  color: t.ink,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppTokens.chromeTabTopRadius),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}