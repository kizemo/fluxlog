// =============================================================================
// 移动端「更多」tab（B63 W2 · B）
// =============================================================================
// 这一页只承载「不属于今日/记录/快记/待办主干」的模块。W2 先落循环任务，
// 直接在页内渲染 `MobileRecurringSection`（真数据列表 + 新建入口），
// 不做「点进去才看得到一个空占位页」的二级跳转。
//
// 后续模块（目标/项目/心情/日历/设置/关于）未在 W2 裁决范围内，
// 这里不预留假入口。
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_version.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../services/app_update_service.dart';
import 'contacts_page.dart';
import 'festival_settings_page.dart';
import 'mobile_recurring_tab.dart';
import 'mobile_review_sheet.dart';
import 'mobile_strings.dart';
import 'mobile_update_sheet.dart';
import '../theme/spacing_tokens.dart';

/// 「更多」tab。
class MobileMoreTab extends StatefulWidget {
  /// 构造。
  const MobileMoreTab({super.key});

  @override
  State<MobileMoreTab> createState() => _MobileMoreTabState();
}

class _MobileMoreTabState extends State<MobileMoreTab> {
  final AppUpdateService _service = AppUpdateService();
  Timer? _autoCheck;
  bool _checking = false;

  /// 只有「真机安卓」才自动查更新。
  ///
  /// `FLUTTER_TEST` 那条守卫不能省：widget 测试会直接 pump 本页，而
  /// `defaultTargetPlatform` 在测试里也是 android，两秒后的定时器会让收尾
  /// 报「A Timer is still pending」。测试里只保留手动按钮那条路径。
  bool get _autoCheckAllowed =>
      defaultTargetPlatform == TargetPlatform.android &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    if (_autoCheckAllowed) {
      _autoCheck = Timer(const Duration(seconds: 2), () {
        unawaited(_checkForUpdate(silent: true));
      });
    }
  }

  @override
  void dispose() {
    _autoCheck?.cancel();
    super.dispose();
  }

  Future<void> _checkForUpdate({required bool silent}) async {
    if (_checking) {
      return;
    }
    setState(() {
      _checking = true;
    });

    AppUpdateInfo? found;
    try {
      found = await _service.checkForUpdate();
    } on Object {
      // checkForUpdate 的契约是不抛，这里再兜一层：升级链路不许红屏。
      found = null;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _checking = false;
    });

    final AppUpdateInfo? info = found;
    if (info == null) {
      if (!silent) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(L10nScope.of(context).updateUpToDate)),
        );
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => MobileUpdateSheet(
        info: info,
        service: _service,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return ListView(
      key: const ValueKey<String>('mobile-more-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(t.mobileMoreTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: SpacingTokens.xs),
        Text(t.mobileMoreSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.looseWide),
        const _MobileReviewEntry(),
        const SizedBox(height: SpacingTokens.looseWide),
        const MobileRecurringSection(),
        const SizedBox(height: SpacingTokens.looseWide),
        const _MobileContactsEntry(),
        const SizedBox(height: SpacingTokens.looseWide),
        const _MobileFestivalEntry(),
        const SizedBox(height: SpacingTokens.looseWide),
        Column(
          key: const ValueKey<String>('mobile-more-update-section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(t.updateSectionTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: SpacingTokens.micro),
            Text(
              t.updateCurrentVersion(kAppVersionFull),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: SpacingTokens.sm),
            OutlinedButton(
              key: const ValueKey<String>('mobile-more-update-check'),
              onPressed: _checking
                  ? null
                  : () {
                      unawaited(_checkForUpdate(silent: false));
                    },
              child: Text(_checking ? t.updateChecking : t.updateCheck),
            ),
          ],
        ),
      ],
    );
  }
}

/// 「更多」tab 里的复盘入口（B63 W5）。
///
/// 晨定计划（只读）+ 晚复盘（可写）都收在同一个底部弹层里，入口放在列表
/// 顶部，这样设备脚本不需要滚动就能点到。
class _MobileReviewEntry extends StatelessWidget {
  const _MobileReviewEntry();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Column(
      key: const ValueKey<String>('mobile-more-review-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(t.domainReviewLabel, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.micro),
        Text(t.mobileReviewEntrySubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.sm),
        FilledButton(
          key: const ValueKey<String>('mobile-more-review-entry'),
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (BuildContext sheetContext) => const MobileReviewSheet(),
            );
          },
          child: Text(t.mobileReviewOpen),
        ),
      ],
    );
  }
}
/// 「联系人纪念日」入口（B94 / B5）。
class _MobileContactsEntry extends StatelessWidget {
  const _MobileContactsEntry();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Column(
      key: const ValueKey<String>('mobile-more-contacts-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(t.mobileMoreContactsTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.micro),
        Text(t.mobileMoreContactsSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.sm),
        OutlinedButton(
          key: const ValueKey<String>('mobile-more-contacts-entry'),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext pageContext) =>
                    const MobileContactsPage(),
              ),
            );
          },
          child: Text(t.mobileMoreOpen),
        ),
      ],
    );
  }
}

/// 「节日设置」入口（B94 / B5）。
class _MobileFestivalEntry extends StatelessWidget {
  const _MobileFestivalEntry();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Column(
      key: const ValueKey<String>('mobile-more-festival-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(t.mobileMoreFestivalTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.micro),
        Text(t.mobileMoreFestivalSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.sm),
        OutlinedButton(
          key: const ValueKey<String>('mobile-more-festival-entry'),
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (BuildContext pageContext) =>
                    const MobileFestivalSettingsPage(),
              ),
            );
          },
          child: Text(t.mobileMoreOpen),
        ),
      ],
    );
  }
}