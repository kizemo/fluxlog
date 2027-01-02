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
import 'learning_meta_store.dart';
import '../../theme/spacing_tokens.dart';

/// 右轨「收藏」面板：列出**真的收藏过**的资料。
///
/// 列表项 = 资料标题 + 「取消收藏」（**文字链接**，不是图标按钮）。
/// 取消收藏 = [LearningRepository.setFavorite]（`value: false`）。
class LearningFavoritesPanel extends ConsumerWidget {
  /// 创建「收藏」面板。
  const LearningFavoritesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final AsyncValue<List<LearningMaterialData>> itemsAsync = ref.watch(
      learningFavoritesProvider,
    );

    if (itemsAsync.hasError) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const ValueKey<String>('learning-favorites-error'),
          style: learningTextButtonStyle(context),
          onPressed: () => ref.invalidate(learningFavoritesProvider),
          child: Text(l10n.learningErrorRetry),
        ),
      );
    }
    final List<LearningMaterialData> items =
        itemsAsync.asData?.value ?? const <LearningMaterialData>[];
    if (items.isEmpty) {
      return Text(
        l10n.learningFavoritesPanelEmpty,
        key: const ValueKey<String>('learning-favorites-empty'),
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
      key: const ValueKey<String>('learning-favorites-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final LearningMaterialData item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.gapCard),
            child: _FavoriteRow(item: item),
          ),
      ],
    );
  }
}

/// 单条收藏资料：标题 + 取消收藏。
class _FavoriteRow extends ConsumerWidget {
  const _FavoriteRow({required this.item});

  final LearningMaterialData item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);

    return Column(
      key: ValueKey<String>('learning-favorite-item-${item.id}'),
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
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: ValueKey<String>('learning-favorite-remove-${item.id}'),
            style: learningTextButtonStyle(
              context,
              alignment: Alignment.centerRight,
            ),
            onPressed: () => _unfavorite(ref),
            child: Text(l10n.learningUnfavorite),
          ),
        ),
      ],
    );
  }

  /// 取消收藏（写库后刷新面板）。
  Future<void> _unfavorite(WidgetRef ref) async {
    final LearningRepository repo = ref.read(learningRepositoryProvider);
    await repo.setFavorite(item.id, value: false);
    ref.invalidate(learningFavoritesProvider);
  }
}
