// =============================================================================
// 移动端底部导航栏（B70 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 承接 `MobileBottomBar` + 本文件私有的 `_TabSpec` / `_tabLabel`。
//
// `MobileBottomBar` 必须**公开**：它由 `mobile_home.dart` 的壳通过
// `bottomNavigationBar:` 跨文件引用，而 Dart 的下划线是**库级**私有、不是文件级
// 私有 —— 拆出去之后 `_MobileBottomBar` 在原文件里就看不见了，所以去掉下划线
// （B70 唯一一处因跨文件可见性而改的名）。`_TabSpec` / `_tabLabel` 只在本文件内
// 使用，维持私有。
//
// 六个 tab 的顺序必须与 `kMobileTabIds`、`IndexedStack` children 逐字一致，
// 否则底栏点第 3 项会切到第 4 个屏；`more` 始终最右。
// =============================================================================

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

// =============================================================================
// 底部导航
// =============================================================================
class _TabSpec {
  const _TabSpec(this.id, this.icon, this.activeIcon);

  final String id;
  final IconData icon;
  final IconData activeIcon;
}

String _tabLabel(AppLocalizations t, String id) => switch (id) {
      'today' => t.mobileNavToday,
      'habits' => t.mobileNavHabits,
      'learning' => t.mobileNavLearning,
      'todo' => t.mobileNavTodo,
      'sync' => t.mobileNavSync,
      _ => t.mobileNavMore,
    };

class MobileBottomBar extends StatelessWidget {
  const MobileBottomBar({
    super.key,
    required this.index,
    required this.onSelect,
  });

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    const List<_TabSpec> tabs = <_TabSpec>[
      _TabSpec('today', Icons.today_outlined, Icons.today),
      _TabSpec('habits', Icons.check_circle_outline, Icons.check_circle),
      _TabSpec('learning', Icons.menu_book_outlined, Icons.menu_book),
      _TabSpec('todo', Icons.checklist_outlined, Icons.checklist),
      _TabSpec('sync', Icons.sync_outlined, Icons.sync),
      _TabSpec('more', Icons.more_horiz, Icons.more_horiz),
    ];
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            for (int i = 0; i < tabs.length; i++)
              Expanded(
                child: InkWell(
                  key: ValueKey<String>('mobile-tab-${tabs[i].id}'),
                  onTap: () => onSelect(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SpacingTokens.xs,
                      vertical: SpacingTokens.sm,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          i == index ? tabs[i].activeIcon : tabs[i].icon,
                          size: 22,
                          color: i == index
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: SpacingTokens.micro),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _tabLabel(t, tabs[i].id),
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: i == index
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}