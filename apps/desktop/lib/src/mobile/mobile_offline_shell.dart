// =============================================================================
// 移动端兜底首屏（B70 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 承接 `MobileShellOffline` 与它的两个私有辅助（`_offlineRows` / `_OfflineTabRow`）。
// `MobileShellOffline` 已经是公开类，两个私有符号只在本文件内互相用，因此都**不用
// 改名**（Dart 的下划线是库级私有，拆文件后同一文件内仍互相可见）。
//
// 三条纪律与其余移动端文件一致：不 import `window_manager` / `tray_manager` /
// `desktop_shell.dart`；数据不写死；任何一排都不写死高度。
// =============================================================================

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import 'mobile_brand_head.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

// =============================================================================
// 兜底界面：没有 ProviderScope（widget 测试直接 pump 根组件）时用
// 生产链路永远有 `ProviderScope`（`main.dart` 的 startMobile 分支），这个界面
// 只在「有人单独 pump MobileShellApp」时出现。它必须**不碰任何 provider**，
// 否则整棵树崩在容器查找上；同时保留应用名与数据目录，B57 的断言继续成立。
// =============================================================================

/// 无数据容器的降级首屏。
class MobileShellOffline extends StatelessWidget {
  /// 构造。
  const MobileShellOffline({super.key, this.dataDirPath});

  /// 数据目录绝对路径（可见即可）。
  final String? dataDirPath;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const MobileBrandHead()),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(SpacingTokens.xl),
          children: <Widget>[
            Text(t.appName, style: theme.textTheme.headlineSmall),
            const SizedBox(height: SpacingTokens.sm),
            Text(t.mobileOfflineNotice, style: theme.textTheme.bodyMedium),
            const SizedBox(height: SpacingTokens.xl),
            ..._offlineRows(t),
            if (dataDirPath != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.xl),
              Text(t.mobileDataDirLabel, style: theme.textTheme.labelLarge),
              const SizedBox(height: SpacingTokens.xs),
              SelectableText(dataDirPath!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

/// 兜底页的六行 tab 说明（顺序必须与 [kMobileTabIds] 一致）。
List<Widget> _offlineRows(AppLocalizations t) => <Widget>[
  _OfflineTabRow(icon: Icons.today_outlined, label: t.mobileNavToday),
  _OfflineTabRow(icon: Icons.check_circle_outline, label: t.mobileNavHabits),
  _OfflineTabRow(icon: Icons.menu_book_outlined, label: t.mobileNavLearning),
  _OfflineTabRow(icon: Icons.checklist_outlined, label: t.mobileNavTodo),
  _OfflineTabRow(icon: Icons.sync_outlined, label: t.mobileNavSync),
  _OfflineTabRow(icon: Icons.more_horiz, label: t.mobileNavMore),
];

class _OfflineTabRow extends StatelessWidget {
  const _OfflineTabRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.sm),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: theme.colorScheme.outline),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
        ],
      ),
    );
  }
}