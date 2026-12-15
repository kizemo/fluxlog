// =============================================================================
// B94 · 移动端「节日设置」页
// =============================================================================
// 与桌面端设置页的节日面板写**同一张** `festival_pref` 表（B5 末条）：
// 语义是「没有行 = 启用」，所以这里只写被关掉的那些 key。
// 25 条的顺序 = `kFestivalDefinitions`，不接受本地另排一份。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import 'mobile_strings.dart';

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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: <Widget>[
              Text(t.mobileFestivalSubtitle, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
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
              const SizedBox(height: 4),
              for (final FestivalDefinition festival in kFestivalDefinitions)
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
      style: const TextStyle(fontSize: 11),
    );
  }

  /// 批量写：`setAll` 的语义是「逐 key 落 enabled」，全选=全部 true。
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
