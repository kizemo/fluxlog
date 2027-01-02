// =============================================================================
// 学习页（B63 W4）· 底栏 tab 3「学习」
// =============================================================================
// W3 是**只读概览**；W4 把它升级为**可操作**（A 段六项）：
//   * A1 开始学习 → `mobile_learning_session_sheet.dart`（时长真实写库）；
//   * A2 回填（指定日期 / 分节）→ 同上弹层的 backfill 形态；
//   * A3 收藏 → `LearningRepository.setFavorite`；
//   * A4 下载落盘 → `mobile_learning_download_service.dart`（真文件、`.part` 不残留）；
//   * A5 阅读器 → `mobile_learning_reader.dart`（点目录项打开该分节正文）；
//   * A6 自产数据 → `mobile_learning_material_sheet.dart`（资料＋分节＋计划）。
//
// 数据全部来自 W2 落盘的 `LearningRepository`（经 `learning_store.dart` 的
// provider），没有第二真源：
//   * 本周日程 = `learningRepository.watchWeek(本周一)` ⇒ 本周已学分钟 /
//     今日已完成条数都是**派生量**，本页不缓存任何数字；
//   * 计划列表 = `learningActivePlansProvider`（`status = 'active'`）；
//   * 计划卡进度 = `learningPlanProgressProvider`（仓储聚合，不自己数）；
//   * 明细弹层 = `learningSectionProgressProvider((planId, materialId))`；
//   * 收藏 / 已下载两栏从**同一条** `learningMaterialsProvider` 流里派生
//     （`favorite == 1` / `downloadedPath` 非空），收藏与下载写库后自动刷新。
//
// 纪律：不 import 桌面插件；不写死高度（正文 ListView + Flexible 列表）；
// 文案全部走 `mobile_strings.dart`；键名统一 `mobile-learning-*`。
// =============================================================================

import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learning_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_learning_download_service.dart';
import 'mobile_learning_material_sheet.dart';
import 'mobile_learning_reader.dart';
import 'mobile_learning_session_sheet.dart';
import 'mobile_strings.dart';

/// 学习页：本周概览 + 生效中计划 + 收藏 / 已下载 + 全部写入口。
class MobileLearningTab extends ConsumerWidget {
  /// 构造。
  const MobileLearningTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<LearningSessionData>> weekAsync =
        ref.watch(mobileLearningWeekSessionsProvider);
    final AsyncValue<List<LearningPlanData>> plansAsync =
        ref.watch(learningActivePlansProvider);
    final AsyncValue<List<LearningMaterialData>> materialsAsync =
        ref.watch(learningMaterialsProvider(null));

    final List<LearningSessionData> week =
        weekAsync.asData?.value ?? const <LearningSessionData>[];
    final List<LearningPlanData> plans =
        plansAsync.asData?.value ?? const <LearningPlanData>[];
    final List<LearningMaterialData> materials =
        materialsAsync.asData?.value ?? const <LearningMaterialData>[];
    final String today = ref.watch(todayProvider);

    final List<LearningMaterialData> favorites = <LearningMaterialData>[
      for (final LearningMaterialData material in materials)
        if (material.favorite == 1) material,
    ];
    final List<LearningMaterialData> downloaded = <LearningMaterialData>[
      for (final LearningMaterialData material in materials)
        if ((material.downloadedPath ?? '').trim().isNotEmpty) material,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(t.mobileLearningTitle, style: theme.textTheme.titleLarge),
        Text(t.mobileLearningSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.md),
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.sm,
          children: <Widget>[
            _LearningStat(
              label: t.mobileLearningWeekLabel,
              value: t.mobileLearningMinutesValue(
                mobileLearningDoneMinutes(week),
              ),
            ),
            _LearningStat(
              label: t.mobileLearningTodayLabel,
              value: t.mobileLearningCountValue(
                mobileLearningDoneCount(week, day: today),
              ),
            ),
          ],
        ),
        const SizedBox(height: SpacingTokens.md),
        Align(
          alignment: Alignment.centerLeft,
          child: ElevatedButton(
            key: const ValueKey<String>('mobile-learning-new-material'),
            onPressed: () => _openMaterialSheet(context),
            child: Text(t.mobileLearningNewMaterial),
          ),
        ),
        const SizedBox(height: SpacingTokens.lg),
        Text(t.mobileLearningPlansTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        if (plansAsync.isLoading && plans.isEmpty)
          Text(t.mobileLoading)
        else if (plansAsync.hasError)
          Text(
            t.mobileLoadFailed('${plansAsync.error}'),
            style: TextStyle(color: theme.colorScheme.error),
          )
        else if (plans.isEmpty)
          Padding(
            key: const ValueKey<String>('mobile-learning-empty'),
            padding: const EdgeInsets.symmetric(vertical: SpacingTokens.md),
            child: Text(t.mobileLearningEmpty, style: theme.textTheme.bodyMedium),
          )
        else
          for (final LearningPlanData plan in plans)
            _LearningPlanCard(
              plan: plan,
              title: learningMaterialTitle(materials, plan.materialId),
              studied: mobileLearningPlanStudiedThisWeek(week, plan.id),
              materialCount: materials
                  .where(
                    (LearningMaterialData material) =>
                        material.id == plan.materialId,
                  )
                  .length,
            ),
        const SizedBox(height: SpacingTokens.lg),
        Text(t.mobileLearningFavoritesTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        if (favorites.isEmpty)
          Text(t.mobileLearningFavoritesEmpty, style: theme.textTheme.bodyMedium)
        else
          for (final LearningMaterialData material in favorites)
            ListTile(
              key: ValueKey<String>('mobile-learning-favorite-${material.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.star),
              title: Text(
                material.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        const SizedBox(height: SpacingTokens.lg),
        Text(
          t.mobileLearningDownloadedTitle,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: SpacingTokens.xs),
        if (downloaded.isEmpty)
          Text(
            t.mobileLearningDownloadedEmpty,
            style: theme.textTheme.bodyMedium,
          )
        else
          for (final LearningMaterialData material in downloaded)
            _DownloadedRow(material: material),
      ],
    );
  }

  Future<void> _openMaterialSheet(BuildContext context) async {
    final AppLocalizations t = L10nScope.of(context);
    final String? title = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => const MobileLearningMaterialSheet(),
    );
    if (title == null || !context.mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(t.mobileLearningMaterialSaved(title))),
    );
  }
}

/// 已下载行：显示资料标题 + **真实**本地路径 + 真实字节数。
class _DownloadedRow extends StatefulWidget {
  const _DownloadedRow({required this.material});

  final LearningMaterialData material;

  @override
  State<_DownloadedRow> createState() => _DownloadedRowState();
}

class _DownloadedRowState extends State<_DownloadedRow> {
  int? _bytes;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _loadSize();
  }

  Future<void> _loadSize() async {
    final String path = (widget.material.downloadedPath ?? '').trim();
    if (path.isEmpty) {
      return;
    }
    try {
      final File file = File(path);
      if (!await file.exists()) {
        if (mounted) {
          setState(() => _missing = true);
        }
        return;
      }
      final int bytes = await file.length();
      if (mounted) {
        setState(() => _bytes = bytes);
      }
    } on Object {
      if (mounted) {
        setState(() => _missing = true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final String path = (widget.material.downloadedPath ?? '').trim();
    return ListTile(
      key: ValueKey<String>('mobile-learning-downloaded-${widget.material.id}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.download_done),
      title: Text(
        widget.material.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            path,
            key: ValueKey<String>(
              'mobile-learning-downloaded-path-${widget.material.id}',
            ),
            style: theme.textTheme.bodySmall,
          ),
          Text(
            _missing
                ? t.mobileLearningReaderNoBody
                : _bytes == null
                    ? t.mobileLoading
                    : t.mobileLearningDownloadedInfo(path, _bytes!),
            key: ValueKey<String>(
              'mobile-learning-downloaded-size-${widget.material.id}',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _LearningStat extends StatelessWidget {
  const _LearningStat({required this.label, required this.value});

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

class _LearningPlanCard extends ConsumerWidget {
  const _LearningPlanCard({
    required this.plan,
    required this.title,
    required this.studied,
    required this.materialCount,
  });

  final LearningPlanData plan;
  final String title;
  final bool studied;
  final int materialCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final LearningPlanProgress? progress =
        ref.watch(learningPlanProgressProvider(plan.id)).asData?.value;
    // 计划表只有 material_id、没有计划名：标题沿用桌面同一口径（材料标题）。
    final String heading = title.isEmpty ? plan.materialId : title;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: SpacingTokens.fine),
      child: InkWell(
        key: ValueKey<String>('mobile-learning-plan-${plan.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radius),
        onTap: () => _openSections(context, heading),
        child: Padding(
          padding: const EdgeInsets.all(SpacingTokens.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                heading,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: SpacingTokens.xs),
              Text(
                <String>[
                  t.mobileLearningProgress(
                    progress?.doneSections ?? 0,
                    progress?.totalSections ?? 0,
                  ),
                  t.mobileLearningMaterialCount(materialCount),
                  studied
                      ? t.mobileLearningDoneThisWeek
                      : t.mobileLearningNotDoneThisWeek,
                ].join(' · '),
                maxLines: 3,
                style: theme.textTheme.bodySmall,
              ),
              if (progress != null && progress.totalSections > 0) ...<Widget>[
                const SizedBox(height: SpacingTokens.sm),
                LinearProgressIndicator(value: progress.ratio),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSections(BuildContext context, String heading) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => _LearningSectionsSheet(
        planId: plan.id,
        materialId: plan.materialId,
        title: heading,
      ),
    );
  }
}

/// 分节弹层：列节名 + 分钟 + 已学/未学，并挂上**全部写入口**
/// （收藏 / 下载 / 回填 / 开始学习 / 读正文）。
class _LearningSectionsSheet extends ConsumerStatefulWidget {
  const _LearningSectionsSheet({
    required this.planId,
    required this.materialId,
    required this.title,
  });

  final String planId;
  final String materialId;
  final String title;

  @override
  ConsumerState<_LearningSectionsSheet> createState() =>
      _LearningSectionsSheetState();
}

class _LearningSectionsSheetState extends ConsumerState<_LearningSectionsSheet> {
  bool _busy = false;
  String? _result;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<LearningSectionProgress>> sectionsAsync =
        ref.watch(
      learningSectionProgressProvider((
        planId: widget.planId,
        materialId: widget.materialId,
      )),
    );
    final List<LearningSectionProgress> sections =
        sectionsAsync.asData?.value ?? const <LearningSectionProgress>[];
    final List<LearningMaterialData> materials =
        ref.watch(learningMaterialsProvider(null)).asData?.value ??
            const <LearningMaterialData>[];
    LearningMaterialData? material;
    for (final LearningMaterialData candidate in materials) {
      if (candidate.id == widget.materialId) {
        material = candidate;
        break;
      }
    }
    final bool favorite = material?.favorite == 1;
    final bool downloaded =
        ((material?.downloadedPath ?? '').trim().isNotEmpty);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: SpacingTokens.xs),
            Text(
              t.mobileLearningSectionsTitle,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: SpacingTokens.sm),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.xs,
              children: <Widget>[
                OutlinedButton(
                  key: const ValueKey<String>('mobile-learning-favorite'),
                  onPressed: _busy ? null : () => _toggleFavorite(material),
                  child: Text(
                    favorite
                        ? t.mobileLearningUnfavoriteAction
                        : t.mobileLearningFavoriteAction,
                  ),
                ),
                OutlinedButton(
                  key: ValueKey<String>(
                    downloaded
                        ? 'mobile-learning-delete-download'
                        : 'mobile-learning-download',
                  ),
                  onPressed: _busy ? null : () => _toggleDownload(material),
                  child: Text(
                    downloaded
                        ? t.mobileLearningDeleteDownloadAction
                        : t.mobileLearningDownloadAction,
                  ),
                ),
                OutlinedButton(
                  key: const ValueKey<String>('mobile-learning-backfill'),
                  onPressed: _busy ? null : _openBackfill,
                  child: Text(t.mobileLearningBackfillAction),
                ),
              ],
            ),
            if (_result != null)
              Padding(
                padding: const EdgeInsets.only(top: SpacingTokens.sm),
                child: Text(
                  _result!,
                  key: const ValueKey<String>('mobile-learning-sheet-result'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: SpacingTokens.sm),
                child: Text(
                  _error!,
                  key: const ValueKey<String>('mobile-learning-sheet-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: SpacingTokens.sm),
            if (sectionsAsync.isLoading && sections.isEmpty)
              Text(t.mobileLoading)
            else if (sectionsAsync.hasError)
              Text(
                t.mobileLoadFailed('${sectionsAsync.error}'),
                style: TextStyle(color: theme.colorScheme.error),
              )
            else if (sections.isEmpty)
              Text(t.mobileLearningNoSections, style: theme.textTheme.bodyMedium)
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: <Widget>[
                    for (final LearningSectionProgress section in sections)
                      ListTile(
                        key: ValueKey<String>(
                          'mobile-learning-section-${section.sectionId}',
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          section.done
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: section.done
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outline,
                        ),
                        title: Text(
                          section.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          <String>[
                            t.mobileLearningMinutesValue(section.minutes),
                            section.done
                                ? t.mobileLearningSectionDone
                                : t.mobileLearningSectionTodo,
                          ].join(' · '),
                        ),
                        // 点目录项 ⇒ 打开**该分节**对应的材料正文（A5）。
                        onTap: () => _openReader(section),
                        trailing: IconButton(
                          key: ValueKey<String>(
                            'mobile-learning-start-${section.sectionId}',
                          ),
                          icon: const Icon(Icons.play_arrow),
                          tooltip: t.mobileLearningStartAction,
                          onPressed: _busy ? null : () => _openStudy(section),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: SpacingTokens.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey<String>('mobile-learning-close'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(t.mobileLearningClose),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------

  Future<void> _toggleFavorite(LearningMaterialData? material) async {
    if (material == null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final LearningMaterialData updated = await ref
          .read(learningRepositoryProvider)
          .setFavorite(material.id, value: material.favorite != 1);
      if (mounted) {
        setState(() => _result = updated.title);
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleDownload(LearningMaterialData? material) async {
    if (material == null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final MobileLearningDownloadService service = await ref.read(
        mobileLearningDownloadServiceProvider.future,
      );
      final String path = (material.downloadedPath ?? '').trim();
      if (path.isNotEmpty) {
        await service.removeDownload(
          materialId: material.id,
          localPath: path,
        );
        if (mounted) {
          setState(() => _result = material.title);
        }
      } else {
        final LearningMaterialData updated = await service.download(
          material: material,
          categoryName: 'learning',
        );
        if (mounted) {
          setState(() => _result = updated.downloadedPath ?? material.title);
        }
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openStudy(LearningSectionProgress section) async {
    final LearningMaterialData? material = await _material();
    if (material == null) {
      return;
    }
    final List<LearningSectionData> sections = await ref
        .read(learningRepositoryProvider)
        .watchSections(widget.materialId)
        .first;
    LearningSectionData? target;
    for (final LearningSectionData candidate in sections) {
      if (candidate.id == section.sectionId) {
        target = candidate;
        break;
      }
    }
    if (target == null || !mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => MobileLearningSessionSheet(
        mode: MobileLearningSessionMode.study,
        planId: widget.planId,
        materialId: widget.materialId,
        materialTitle: material.title,
        section: target,
      ),
    );
  }

  Future<void> _openBackfill() async {
    final LearningMaterialData? material = await _material();
    if (material == null) {
      return;
    }
    final List<LearningSectionData> sections =
        await ref.read(learningRepositoryProvider).watchSections(widget.materialId).first;
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => MobileLearningSessionSheet(
        mode: MobileLearningSessionMode.backfill,
        planId: widget.planId,
        materialId: widget.materialId,
        materialTitle: material.title,
        sections: sections,
      ),
    );
  }

  Future<void> _openReader(LearningSectionProgress section) async {
    final LearningMaterialData? material = await _material();
    if (material == null || !mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => MobileLearningReaderPage(
          materialId: widget.materialId,
          sectionId: section.sectionId,
          sectionTitle: section.title,
        ),
      ),
    );
  }

  Future<LearningMaterialData?> _material() async {
    return ref.read(learningRepositoryProvider).findMaterial(widget.materialId);
  }
}
