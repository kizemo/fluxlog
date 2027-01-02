import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import 'learning_button_style.dart';
import 'learning_download_service.dart';
import 'learning_meta_store.dart';
import '../../theme/spacing_tokens.dart';

/// 右轨「已下载」面板：列出**真的下载到本地**的资料。
///
/// 列表项 = 资料标题 + 「打开」+「删除下载」（两个都是**文字链接**，
/// 不是图标按钮 —— 图标按钮在 290 宽的右轨里既挤又认不出）。
/// 删除下载 = 清库里的下载记录（W2 的 `clearDownload`）+ 删本地文件。
class LearningDownloadedPanel extends ConsumerWidget {
  /// 创建「已下载」面板。
  const LearningDownloadedPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final AsyncValue<List<LearningMaterialData>> itemsAsync = ref.watch(
      learningDownloadedProvider,
    );

    if (itemsAsync.hasError) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey<String>('learning-downloaded-error'),
          style: learningTextButtonStyle(context),
          onPressed: () => ref.invalidate(learningDownloadedProvider),
          child: Text(l10n.learningErrorRetry),
        ),
      );
    }
    final List<LearningMaterialData> items =
        itemsAsync.asData?.value ?? const <LearningMaterialData>[];
    if (items.isEmpty) {
      return Text(
        l10n.learningDownloadedPanelEmpty,
        key: const ValueKey<String>('learning-downloaded-empty'),
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          height: 1.4,
          color: t.meta,
        ),
      );
    }

    return Column(
      key: const ValueKey<String>('learning-downloaded-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final LearningMaterialData item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.gapCard),
            child: _DownloadedRow(item: item),
          ),
      ],
    );
  }
}

/// 单条已下载资料：标题 + 打开 / 删除下载。
class _DownloadedRow extends ConsumerWidget {
  const _DownloadedRow({required this.item});

  final LearningMaterialData item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final String? localPath = item.downloadedPath;

    return Column(
      key: ValueKey<String>('learning-downloaded-item-${item.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          item.title,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs13,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: t.ink,
          ),
        ),
        const SizedBox(height: SpacingTokens.micro),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextButton(
              key: ValueKey<String>('learning-downloaded-open-${item.id}'),
              style: learningTextButtonStyle(
                context,
                alignment: Alignment.centerRight,
              ),
              onPressed: localPath == null || localPath.trim().isEmpty
                  ? null
                  : () => ref
                        .read(learningFileOpenerProvider)
                        .call(localPath),
              child: Text(l10n.learningOpenDownloaded),
            ),
            TextButton(
              key: ValueKey<String>('learning-downloaded-remove-${item.id}'),
              style: learningTextButtonStyle(
                context,
                alignment: Alignment.centerRight,
              ),
              onPressed: () => _remove(context, ref),
              child: Text(l10n.learningRemoveDownload),
            ),
          ],
        ),
      ],
    );
  }

  /// 删除下载：先清库里的记录，再删本地文件。
  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final LearningRepository repo = ref.read(learningRepositoryProvider);
    await repo.clearDownload(item.id);
    final String? localPath = item.downloadedPath;
    if (localPath != null && localPath.trim().isNotEmpty) {
      await deleteLearningFile(localPath);
    }
    ref.invalidate(learningDownloadedProvider);
  }
}
