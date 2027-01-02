import 'dart:async';
import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/spacing_tokens.dart';
import 'add_learning_plan_dialog.dart';
import 'learning_button_style.dart';
import 'learning_download_service.dart';
import 'learning_meta_store.dart';
import 'learning_module_header.dart';

/// 下部模块「学习资源」。
///
/// 布局：左侧**纵向分类标签**（用户当轮规格，替代 `b19-plan` §14.4 的横向
/// chips）+ 一条 1px `hairSoft` 竖线 + 右侧资料列表。
///
/// 交互键沿用 §8.1 冻结名（`learning-category-all` /
/// `learning-category-chip-<id>`），只换视觉形态，键名不动。
class LearningResourceSection extends ConsumerStatefulWidget {
  /// 创建「学习资源」模块。
  const LearningResourceSection({super.key});

  @override
  ConsumerState<LearningResourceSection> createState() =>
      _LearningResourceSectionState();
}

class _LearningResourceSectionState
    extends ConsumerState<LearningResourceSection> {
  /// `null` = 「全部」。
  String? _categoryId;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final AsyncValue<List<LearningCategoryData>> categoriesAsync = ref.watch(
      learningCategoriesProvider,
    );
    final AsyncValue<List<LearningMaterialData>> materialsAsync = ref.watch(
      learningMaterialsProvider(null),
    );
    final AsyncValue<List<LearningPlanData>> plansAsync = ref.watch(
      learningActivePlansProvider,
    );

    final List<LearningCategoryData> categories =
        categoriesAsync.asData?.value ?? const <LearningCategoryData>[];
    final List<LearningMaterialData> materials =
        materialsAsync.asData?.value ?? const <LearningMaterialData>[];
    final List<LearningPlanData> plans =
        plansAsync.asData?.value ?? const <LearningPlanData>[];

    final String? selected = _categoryId;
    final List<LearningMaterialData> visible = selected == null
        ? materials
        : materials
              .where((LearningMaterialData m) => m.categoryId == selected)
              .toList(growable: false);

    return Column(
      key: const ValueKey<String>('learning-resource-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LearningModuleHeader(title: l10n.learningResourcesModuleTitle),
        const SizedBox(height: AppTokens.gapCard),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 168,
              padding: const EdgeInsets.only(right: SpacingTokens.md),
              decoration: BoxDecoration(
                border: Border(right: BorderSide(color: t.hairSoft)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    l10n.learningCategoryTabsTitle,
                    style: TextStyle(
                      fontFamily: AppFonts.body,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs11,
                      height: 1.4,
                      color: t.meta,
                    ),
                  ),
                  const SizedBox(height: SpacingTokens.snug),
                  _CategoryTab(
                    buttonKey: const ValueKey<String>('learning-category-all'),
                    indicatorKey: const ValueKey<String>(
                      'learning-category-tab-indicator-all',
                    ),
                    label: l10n.learningCategoryAll,
                    active: selected == null,
                    onTap: () => setState(() => _categoryId = null),
                  ),
                  for (final LearningCategoryData category in categories)
                    Padding(
                      // D-37-f ②：相邻分类标签之间插 4 间隔（首个标签「全部」之前不加）。
                      padding: const EdgeInsets.only(top: SpacingTokens.xs),
                      child: _CategoryTab(
                        buttonKey: ValueKey<String>(
                          'learning-category-chip-${category.id}',
                        ),
                        indicatorKey: ValueKey<String>(
                          'learning-category-tab-indicator-${category.id}',
                        ),
                        label: category.name,
                        active: selected == category.id,
                        onTap: () =>
                            setState(() => _categoryId = category.id),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppTokens.gapCard),
            Expanded(
              child: _materialColumn(
                context: context,
                l10n: l10n,
                visible: visible,
                all: materials,
                categories: categories,
                plans: plans,
                ready: materialsAsync.hasValue,
                failed: materialsAsync.hasError,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _materialColumn({
    required BuildContext context,
    required AppLocalizations l10n,
    required List<LearningMaterialData> visible,
    required List<LearningMaterialData> all,
    required List<LearningCategoryData> categories,
    required List<LearningPlanData> plans,
    required bool ready,
    required bool failed,
  }) {
    if (failed) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey<String>('learning-material-error'),
          style: learningTextButtonStyle(context),
          onPressed: () => ref.invalidate(learningMaterialsProvider(null)),
          child: Text(l10n.learningErrorRetry),
        ),
      );
    }
    if (!ready) {
      return const SizedBox.shrink();
    }
    if (all.isEmpty) {
      return _emptyNote(context, 'learning-material-empty', l10n.learningMaterialEmpty);
    }
    if (visible.isEmpty) {
      return _emptyNote(
        context,
        'learning-category-empty',
        l10n.learningCategoryEmpty,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final LearningMaterialData material in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.gapCard),
            child: _LearningMaterialCard(
              material: material,
              categoryName: _categoryName(categories, material.categoryId),
              plan: _activePlanOf(plans, material.id),
            ),
          ),
      ],
    );
  }

  Widget _emptyNote(BuildContext context, String keySuffix, String text) {
    final ThemeTokens t = context.tokens;
    return Text(
      text,
      key: ValueKey<String>(keySuffix),
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontFamilyFallback: AppFonts.bodyFallback,
        fontSize: AppFonts.fs12,
        height: 1.4,
        color: t.meta,
      ),
    );
  }
}

String? _categoryName(List<LearningCategoryData> categories, String categoryId) {
  for (final LearningCategoryData c in categories) {
    if (c.id == categoryId) {
      return c.name;
    }
  }
  return null;
}

LearningPlanData? _activePlanOf(List<LearningPlanData> plans, String materialId) {
  for (final LearningPlanData p in plans) {
    if (p.materialId == materialId) {
      return p;
    }
  }
  return null;
}

/// 纵向分类标签：选中态 = `inkWash` 底 + 左侧 3px `ink` 指示条 + `w600`。
///
/// 指示条用独立 `ColoredBox`（不用 `BoxDecoration` 的非均匀 border —— 与
/// `borderRadius` 同时出现会 assert）。
class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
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
    // D-37-f ①：标签外层加上下内边距 4（按钮自身 vertical 6 ⇒ 视觉上下各 10）。
    // 只在本文件局部加，不改共享 learning_button_style.dart 的默认值。
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.xs),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ColoredBox(
              key: indicatorKey,
              color: active ? t.ink : Colors.transparent,
              child: const SizedBox(width: 3),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextButton(
                key: buttonKey,
                style: learningTextButtonStyle(context, active: active),
                onPressed: onTap,
                child: Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一张学习资料卡：标题 + 分类标签 + 分节数 / 总时长 + 右侧三枚按钮。
///
/// 三枚按钮（B34 计划 §7.3）：「＋」加入学习计划（复用
/// [AddLearningPlanDialog]，**预置当前资料**）、「下载」（图标）、「收藏」（图标）。
/// 三枚都是图标按钮 ⇒ **tooltip 是唯一语义来源**（也是测试抓手），
/// 且都必须带**稳定 key**（`learning-material-add|download|favorite-<materialId>`）。
///
/// 样式口径（§7.5）：一行一卡、按钮组右对齐、hover 有底色反馈；
/// 只用既有 `ThemeTokens` / `AppTokens`，不引新配色、不改既有字级。
class _LearningMaterialCard extends ConsumerStatefulWidget {
  const _LearningMaterialCard({
    required this.material,
    required this.categoryName,
    required this.plan,
  });

  final LearningMaterialData material;
  final String? categoryName;
  final LearningPlanData? plan;

  @override
  ConsumerState<_LearningMaterialCard> createState() =>
      _LearningMaterialCardState();
}

class _LearningMaterialCardState extends ConsumerState<_LearningMaterialCard> {
  /// 鼠标是否悬停在卡片上（hover 底色反馈）。
  bool _hovered = false;

  /// 是否正在下载（下载中按钮换图标、禁用重复点击）。
  bool _downloading = false;

  LearningMaterialData get material => widget.material;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final List<LearningSectionData> sections =
        ref.watch(learningSectionsProvider(material.id)).asData?.value ??
        const <LearningSectionData>[];
    final LearningPlanData? activePlan = widget.plan;
    final bool favorite = material.favorite == 1;
    final String? sourceUrl = material.sourceUrl;
    final bool hasSource = sourceUrl != null && sourceUrl.trim().isNotEmpty;
    final bool downloaded = (material.downloadedPath ?? '').trim().isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        key: ValueKey<String>('learning-material-item-${material.id}'),
        decoration: BoxDecoration(
          color: _hovered ? t.sunken : t.card,
          border: Border.all(color: _hovered ? t.hair : t.hairSoft),
          borderRadius: BorderRadius.circular(AppTokens.radius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snugWide, vertical: SpacingTokens.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    material.title,
                    key: ValueKey<String>(
                      'learning-material-title-${material.id}',
                    ),
                    style: TextStyle(
                      fontFamily: AppFonts.body,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs15,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: SpacingTokens.fine),
                  Wrap(
                    spacing: SpacingTokens.sm,
                    runSpacing: SpacingTokens.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (widget.categoryName != null)
                        _CategoryChip(
                          label: widget.categoryName!,
                          chipKey: ValueKey<String>(
                            'learning-material-category-${material.id}',
                          ),
                        ),
                      Text(
                        '${l10n.learningMaterialSectionCount(sections.length)}'
                        ' · ${l10n.learningMaterialTotalMinutes(material.totalMinutes)}',
                        key: ValueKey<String>(
                          'learning-material-meta-${material.id}',
                        ),
                        style: TextStyle(
                          fontFamily: AppFonts.mono,
                          fontFamilyFallback: AppFonts.monoFallback,
                          fontSize: AppFonts.fs11,
                          height: 1.4,
                          color: t.meta,
                        ),
                      ),
                    ],
                  ),
                  if (activePlan != null) ...<Widget>[
                    const SizedBox(height: SpacingTokens.fine),
                    _MaterialPlanLine(plan: activePlan),
                    const SizedBox(height: SpacingTokens.micro),
                    Text(
                      l10n.learningMaterialInPlan,
                      key: ValueKey<String>(
                        'learning-material-in-plan-${material.id}',
                      ),
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontFamilyFallback: AppFonts.bodyFallback,
                        fontSize: AppFonts.fs11,
                        height: 1.4,
                        color: t.accentInk,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppTokens.gapCard),
            _MaterialActions(
              materialId: material.id,
              favorite: favorite,
              hasSource: hasSource,
              downloaded: downloaded,
              downloading: _downloading,
              onAdd: () => _openDialog(context, l10n),
              onDownload: () => _download(context, l10n),
              onToggleFavorite: () => _toggleFavorite(),
            ),
          ],
        ),
      ),
    );
  }

  /// 加入学习计划（复用既有弹窗，预置当前资料）。
  Future<void> _openDialog(BuildContext context, AppLocalizations l10n) async {
    final bool? created = await showDialog<bool>(
      context: context,
      builder: (BuildContext _) => AddLearningPlanDialog(material: material),
    );
    if (created != true || !context.mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(l10n.learningPlanCreated)));
  }

  /// 下载：落盘到 `<应用数据目录>/downloads/<分类名>/<文件名>`，成功后落库。
  ///
  /// 失败（网络 / 404 / 磁盘）**不写库**，只弹 `learningDownloadFailed`。
  Future<void> _download(BuildContext context, AppLocalizations l10n) async {
    if (_downloading) {
      return;
    }
    setState(() => _downloading = true);
    try {
      final Directory root = await ref.read(learningDownloadRootProvider.future);
      await downloadLearningMaterial(
        material: material,
        categoryName: widget.categoryName,
        root: root,
        repository: ref.read(learningRepositoryProvider),
        client: ref.read(learningHttpClientProvider),
      );
      ref.invalidate(learningDownloadedProvider);
      if (!context.mounted) {
        return;
      }
      _notify(context, l10n.learningDownloaded);
    } on Object {
      if (!context.mounted) {
        return;
      }
      _notify(context, l10n.learningDownloadFailed);
    } finally {
      if (mounted) {
        setState(() => _downloading = false);
      }
    }
  }

  /// 收藏 / 取消收藏（写库后刷新右轨「收藏」面板）。
  Future<void> _toggleFavorite() async {
    final LearningRepository repo = ref.read(learningRepositoryProvider);
    await repo.setFavorite(material.id, value: !(material.favorite == 1));
    ref.invalidate(learningFavoritesProvider);
  }

  /// 可见提示（复用既有 SnackBar 机制）。
  void _notify(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 分类标签（既有 `inkWash` 底 + `AppTokens.radius` 圆角，不引新配色）。
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.chipKey});

  final String label;
  final Key chipKey;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return Container(
      key: chipKey,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.fine, vertical: SpacingTokens.micro),
      decoration: BoxDecoration(
        color: t.inkWash,
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs11,
          height: 1.4,
          color: t.ink2,
        ),
      ),
    );
  }
}

/// 资料卡右侧的按钮组：三枚图标按钮，右对齐。
class _MaterialActions extends ConsumerWidget {
  const _MaterialActions({
    required this.materialId,
    required this.favorite,
    required this.hasSource,
    required this.downloaded,
    required this.downloading,
    required this.onAdd,
    required this.onDownload,
    required this.onToggleFavorite,
  });

  final String materialId;
  final bool favorite;
  final bool hasSource;
  final bool downloaded;
  final bool downloading;
  final VoidCallback onAdd;
  final VoidCallback onDownload;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final String downloadTooltip = downloading
        ? l10n.learningDownloading
        : !hasSource
        ? l10n.learningDownloadNoSource
        : downloaded
        ? l10n.learningDownloaded
        : l10n.learningDownloadHint;
    final IconData downloadIcon = downloading
        ? Icons.downloading
        : downloaded
        ? Icons.download_done
        : Icons.download_outlined;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          key: ValueKey<String>('learning-material-add-$materialId'),
          icon: const Icon(Icons.add),
          iconSize: 18,
          tooltip: l10n.learningPlanAdd,
          onPressed: onAdd,
          color: t.ink2,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        ),
        IconButton(
          key: ValueKey<String>('learning-material-download-$materialId'),
          icon: Icon(downloadIcon),
          iconSize: 18,
          tooltip: downloadTooltip,
          onPressed: hasSource && !downloading ? onDownload : null,
          color: t.ink2,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        ),
        IconButton(
          key: ValueKey<String>('learning-material-favorite-$materialId'),
          icon: Icon(favorite ? Icons.star : Icons.star_outline),
          iconSize: 18,
          tooltip: favorite ? l10n.learningUnfavorite : l10n.learningFavorite,
          onPressed: onToggleFavorite,
          color: favorite ? t.accent : t.ink2,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        ),
      ],
    );
  }
}

/// 资料卡上的计划进度（派生量，按计划 id 订阅）。
class _MaterialPlanLine extends ConsumerWidget {
  const _MaterialPlanLine({required this.plan});

  final LearningPlanData plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final LearningPlanProgress? progress = ref
        .watch(learningPlanProgressProvider(plan.id))
        .asData
        ?.value;
    if (progress == null) {
      return const SizedBox.shrink();
    }
    return Text(
      progress.isComplete
          ? l10n.learningPlanProgressDone
          : l10n.learningMaterialProgress(
              progress.doneSections,
              progress.totalSections,
            ),
      key: ValueKey<String>('learning-material-progress-${plan.id}'),
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontFamilyFallback: AppFonts.bodyFallback,
        fontSize: AppFonts.fs12,
        height: 1.4,
        color: t.ink2,
      ),
    );
  }
}