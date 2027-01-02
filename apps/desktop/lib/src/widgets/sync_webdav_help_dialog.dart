// =============================================================================
// WebDAV 配置帮助对话框（B84）
// =============================================================================
// 为什么单独一个文件：桌面端「设置 → 同步」里的 WebDAV 配置区与移动端
// `mobile_sync_tab.dart` 的 WebDAV 区要**同一个**对话框。`mobile_sync_tab.dart`
// 顶部写死了「不 import 桌面端 `pages/sync_page.dart`」的纪律，所以对话框不能
// 住在 `sync_page.dart` 里；放这里两边都只依赖 `widgets/` 这一层。
//
// 零新增依赖：打开官网走 `systemIntegrationProvider.openUrl`
// （`rundll32 url.dll,FileProtocolHandler`，与 `about_page.dart` 同一条路）。
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';

/// 坚果云官网（帮助对话框里唯一的外链）。
const String kWebDavHelpUrl = 'https://www.jianguoyun.com/';

/// 帮助附图资源路径（`pubspec.yaml` 的 assets 段已登记）。
const String kWebDavHelpImageAsset = 'assets/webdav-help-jianguoyun.png';

/// 打开「WebDAV 配置帮助」对话框。
///
/// 桌面端与移动端都调它 —— 同一个 widget、同一份文案、同一张图。
Future<void> showSyncWebDavHelpDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => const SyncWebDavHelpDialog(),
  );
}

/// WebDAV 配置帮助：三栏怎么填 + 坚果云入口 + 附图。
class SyncWebDavHelpDialog extends ConsumerWidget {
  /// 创建帮助对话框。
  const SyncWebDavHelpDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = ref.watch(appLocalizationsProvider);
    final ThemeData theme = Theme.of(context);
    final TextStyle? hint = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return AlertDialog(
      key: const ValueKey<String>('sync-webdav-help-dialog'),
      title: Text(t.syncWebDavHelpTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(t.syncWebDavHelpIntro, style: theme.textTheme.bodyMedium),
            const SizedBox(height: SpacingTokens.sm),
            _item(theme, hint, t.syncWebDavHelpEndpoint),
            _item(theme, hint, t.syncWebDavHelpUser),
            _item(theme, hint, t.syncWebDavHelpPassword),
            const SizedBox(height: SpacingTokens.sm),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(t.syncWebDavHelpJianguoyun, style: hint),
                TextButton(
                  key: const ValueKey<String>('sync-webdav-help-link'),
                  onPressed: () =>
                      ref.read(systemIntegrationProvider).openUrl(kWebDavHelpUrl),
                  child: Text(t.syncWebDavHelpLink),
                ),
              ],
            ),
            const SizedBox(height: SpacingTokens.xs),
            Text(t.syncWebDavHelpImageCaption, style: hint),
            const SizedBox(height: SpacingTokens.fine),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              child: Image.asset(
                kWebDavHelpImageAsset,
                key: const ValueKey<String>('sync-webdav-help-image'),
                fit: BoxFit.contain,
                // 拿不到图（测试环境没有 asset bundle）时不炸整棵子树：
                // 说明文字已经在上一行，图只是补充。
                errorBuilder: (BuildContext _, Object error, StackTrace? stack) =>
                    const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('sync-webdav-help-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }

  /// 三栏之一：一行圆点 + 说明（不用字符画，图标只允许单色 + 有文字伴生）。
  Widget _item(ThemeData theme, TextStyle? hint, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: SpacingTokens.fine, right: SpacingTokens.fine),
            child: Icon(
              Icons.circle,
              size: 4,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Expanded(child: Text(text, style: hint)),
        ],
      ),
    );
  }
}
