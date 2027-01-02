// =============================================================================
// B94 · 移动端「节日设置」页
// =============================================================================
// 与桌面端设置页的节日面板写**同一张** `festival_pref` 表（B5 末条）：
// 语义是「没有行 = 启用」，所以这里只写被关掉的那些 key。
// 25 条的顺序 = `kFestivalDefinitions`，不接受本地另排一份。
//
// 英文语言下**只列公历节日**（B96 · U4）：中国传统节日（农历 / 节气）不在
// 英文界面显示，与桌面设置面板、日历网格的 `includeLunar` 口径一致；
// 中文态仍是 25 条全列。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 移动端「节日设置」页。
class MobileFestivalSettingsPage extends ConsumerWidget {
  /// 构造。
  const MobileFestivalSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<Set<String>> prefs = ref.watch(festivalPrefsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(t.mobileFestivalTitle)),
      body: prefs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => Center(
          child: Text(t.mobileContactsReadFailed, style: theme.textTheme.bodySmall),
        ),
        data: (Set<String> disabled) {
          final String today = _today();
          return ListView(
            key: const ValueKey<String>('mobile-festival-list'),
            padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, SpacingTokens.xl),
            children: <Widget>[
              Text(t.mobileFestivalSubtitle, style: theme.textTheme.bodySmall),
              const SizedBox(height: SpacingTokens.md),
              Row(
                children: <Widget>[
                  OutlinedButton(
                    key: const ValueKey<String>('mobile-festival-select-all'),
                    onPressed: () => _setAll(ref, enable: true),
                    child: Text(t.mobileFestivalSelectAll),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('mobile-festival-select-none'),
                    onPressed: () => _setAll(ref, enable: false),
                    child: Text(t.mobileFestivalSelectNone),
                  ),
                ],
              ),
              const SizedBox(height: SpacingTokens.xs),
              for (final FestivalDefinition festival in _visibleFestivals(t))
                CheckboxListTile(
                  key: ValueKey<String>(
                    'mobile-festival-toggle-${festival.key}',
                  ),
                  value: !disabled.contains(festival.key),
                  onChanged: (bool? value) => _setEnabled(
                    ref,
                    festival.key,
                    value ?? true,
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  dense: true,
                  title: Text(t.festivalLabel(festival.key)),
                  subtitle: _nextLine(t, festival.key, today),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget? _nextLine(AppLocalizations t, String key, String today) {
    final String? next = nextOccurrence(key, today);
    if (next == null || next.isEmpty) {
      return null;
    }
    return Text(
      t.mobileFestivalNext(next),
      style: const TextStyle(fontSize: AppFonts.fs11),
    );
  }

  /// 批量写：`setAll` 的语义是「逐 key 落 enabled」，全选=全部 true。
  ///
  /// **无论当前语言显示多少条，这里都写满 25 个 key**：偏好映射是**数据源**，
  /// 显示列表才是被语言过滤的那一层。英文态看不到农历 / 节气节日，但用户在
  /// 中文态关掉它们的开关必须原样保留，切回中文还是关着的。
  Future<void> _setAll(WidgetRef ref, {required bool enable}) async {
    final Map<String, bool> values = <String, bool>{
      for (final FestivalDefinition festival in kFestivalDefinitions)
        festival.key: enable,
    };
    await ref.read(repositoriesProvider).festivalPref.setAll(values);
    ref.invalidate(festivalPrefsProvider);
  }

  Future<void> _setEnabled(WidgetRef ref, String key, bool enabled) async {
    await ref.read(repositoriesProvider).festivalPref.setEnabled(key, enabled);
    ref.invalidate(festivalPrefsProvider);
  }
}

/// `yyyy-MM-dd`（本地时区），给 `nextOccurrence` 用。
String _today() {
  final DateTime now = DateTime.now();
  final String m = now.month.toString().padLeft(2, '0');
  final String d = now.day.toString().padLeft(2, '0');
  return '${now.year}-$m-$d';
}

/// 当前语言下**要列出来**的节日定义（B96 · U4）。
///
/// - 中文态：25 条全列，顺序 = `kFestivalDefinitions`；
/// - 英文态：只列公历节日（[FestivalKind.solar]）—— 中国传统节日（农历 / 节气）
///   不在英文界面显示，与桌面设置面板、日历网格的 `includeLunar` 口径一致。
///
/// 过滤按**定义表的 `kind`** 写，不手抄 12 条名单：节日名单的权威只在
/// `packages\core_data` 的 `kFestivalDefinitions` 一处，手抄必漂。
///
/// 只过滤**显示列表**，不过滤**数据源**：偏好映射仍是 25 个 key。
///
/// 桌面设置面板（`widgets/festival_settings_panel.dart`）有一份同口径的私有副本，
/// 两处必须同步改（同一需求、同一条规则）。
List<FestivalDefinition> _visibleFestivals(AppLocalizations t) =>
    t.language == AppLanguage.zh
        ? kFestivalDefinitions
        : kFestivalDefinitions
              .where((FestivalDefinition festival) =>
                  festival.kind == FestivalKind.solar)
              .toList();
