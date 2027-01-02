import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import '../theme/app_fonts.dart';
import '../theme/spacing_tokens.dart';

/// 节日设置面板：内置节日逐条可开关。
///
/// 语义是「**没有行 = 启用**」：仓储只描述被关掉的那些 key，所以这里拿
/// `disabledKeys` 反着画勾选状态，默认全勾不需要任何初始化写入。
///
/// 顺序严格按 `kFestivalDefinitions`（公历 12 条在前、农历与节气 13 条在后）：
/// 这是用户核对「有没有漏掉某个节」时唯一的稳定参照，不按名称或日期重排。
///
/// 英文语言下**只列公历节日**（B96 · U4）：中国传统节日（农历 / 节气）不在
/// 英文界面显示，与日历网格的 `includeLunar` 口径一致；中文态仍是 25 条全列。
class FestivalSettingsPanel extends ConsumerWidget {
  /// 创建节日设置面板。
  const FestivalSettingsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = _l10nOf(context);
    final AsyncValue<Set<String>> prefs = ref.watch(festivalPrefsProvider);
    final String today = ref.watch(todayProvider);

    return Column(
      key: const ValueKey<String>('festival-settings-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.settingsFestivalHint,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs12_5,
            height: 1.5,
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        prefs.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: SpacingTokens.lg),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (Object error, StackTrace stack) => SelectableText('$error'),
          data: (Set<String> disabled) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _BulkButton(
                    buttonKey: const ValueKey<String>('festival-select-all'),
                    label: l10n.settingsFestivalSelectAll,
                    onTap: () => _setAll(ref, enabled: true),
                  ),
                  _BulkButton(
                    buttonKey: const ValueKey<String>('festival-select-none'),
                    label: l10n.settingsFestivalSelectNone,
                    onTap: () => _setAll(ref, enabled: false),
                  ),
                ],
              ),
              const SizedBox(height: SpacingTokens.sm),
              for (final FestivalDefinition def in _visibleFestivals(l10n))
                _FestivalRow(
                  festivalKey: def.key,
                  label: l10n.festivalLabel(def.key),
                  enabled: !disabled.contains(def.key),
                  next: nextOccurrence(def.key, today),
                  l10n: l10n,
                  onChanged: (bool value) => _setEnabled(ref, def.key, value),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 单条开关：写库后让 provider 重取，勾选状态以库为准。
  ///
  /// 不做本地乐观状态：这一页就一个开关在动，重取一次的代价可以忽略，
  /// 却能保证「桌面端关掉 / 手机端同步进来」两种来源最终收敛到同一个显示。
  Future<void> _setEnabled(WidgetRef ref, String key, bool enabled) async {
    await ref.read(repositoriesProvider).festivalPref.setEnabled(key, enabled);
    ref.invalidate(festivalPrefsProvider);
  }

  /// 全选 / 全不选：一次写 25 条。
  ///
  /// 走 `setAll` 而不是循环 `setEnabled` —— 仓储一次事务写完，中途失败不会
  /// 留下「前 13 条关了、后 12 条没关」的半截状态。
  ///
  /// **无论当前语言显示多少条，这里都写满 25 个 key**：偏好映射是**数据源**，
  /// 显示列表才是被语言过滤的那一层。英文态看不到农历 / 节气节日，但用户在
  /// 中文态关掉它们的开关必须原样保留，切回中文还是关着的。
  Future<void> _setAll(WidgetRef ref, {required bool enabled}) async {
    final Map<String, bool> values = <String, bool>{
      for (final FestivalDefinition def in kFestivalDefinitions) def.key: enabled,
    };
    await ref.read(repositoriesProvider).festivalPref.setAll(values);
    ref.invalidate(festivalPrefsProvider);
  }
}

/// 当前语言下**要列出来**的节日定义（B96 · U4）。
///
/// - 中文态：25 条全列，顺序 = `kFestivalDefinitions`；
/// - 英文态：只列公历节日（[FestivalKind.solar]）—— 中国传统节日（农历 / 节气）
///   不在英文界面显示，与日历网格的 `includeLunar` 口径一致。
///
/// 过滤按**定义表的 `kind`** 写，不手抄 12 条名单：节日名单的权威只在
/// `packages\core_data` 的 `kFestivalDefinitions` 一处，手抄必漂。
///
/// 只过滤**显示列表**，不过滤**数据源**：偏好映射仍是 25 个 key。
///
/// 移动端设置面（`mobile/festival_settings_page.dart`）有一份同口径的私有副本，
/// 两处必须同步改（同一需求、同一条规则）。
List<FestivalDefinition> _visibleFestivals(AppLocalizations l10n) =>
    l10n.language == AppLanguage.zh
        ? kFestivalDefinitions
        : kFestivalDefinitions
              .where((FestivalDefinition def) => def.kind == FestivalKind.solar)
              .toList();

/// 一条节日：勾选框 + 名称 + 「下次」。
class _FestivalRow extends StatelessWidget {
  const _FestivalRow({
    required this.festivalKey,
    required this.label,
    required this.enabled,
    required this.next,
    required this.l10n,
    required this.onChanged,
  });

  final String festivalKey;
  final String label;
  final bool enabled;
  final String? next;
  final AppLocalizations l10n;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final Color ink = Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      key: ValueKey<String>('festival-row-$festivalKey'),
      height: 34,
      child: Row(
        children: <Widget>[
          Checkbox(
            key: ValueKey<String>('festival-toggle-$festivalKey'),
            value: enabled,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (bool? value) => onChanged(value ?? false),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs13,
                height: 1.2,
                color: ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${l10n.settingsFestivalNextLabel} '
            '${next ?? l10n.settingsFestivalNextNone}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              fontSize: AppFonts.fs11_5,
              height: 1.2,
              color: ink.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

/// 全选 / 全不选按钮。
class _BulkButton extends StatelessWidget {
  const _BulkButton({
    required this.buttonKey,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color ink = Theme.of(context).colorScheme.onSurface;
    return OutlinedButton(
      key: buttonKey,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.md),
        visualDensity: VisualDensity.compact,
        textStyle: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12_5,
        ),
        foregroundColor: ink,
      ),
      child: Text(label),
    );
  }
}

/// 取当前语言的文案表；没有 `L10nScope` 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;
