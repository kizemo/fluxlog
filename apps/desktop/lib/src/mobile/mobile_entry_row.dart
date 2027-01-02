// =============================================================================
// 移动端条目行组件（B70 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 承接 `MobileEntryRow`：今日概览（只读）与记录页（传 `onTap` 开详情弹层）共用
// 同一行组件。类名不变、签名不变；`mobile_home.dart` 继续 `export` 本文件，
// 两个 tab 的 `import 'mobile_home.dart'` 一行都不用改。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_tokens.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

// =============================================================================
// 条目行（今日概览与记录页共用）
// =============================================================================

/// 单条计划条目的行组件。
///
/// 两个 tab 共用：今日概览不传 [onTap]（只读），记录页传 [onTap] 打开详情弹层。
/// `key` 由调用方给（中间记录页用 `mobile-records-entry-<id>`，与今日页区分）。
class MobileEntryRow extends StatelessWidget {
  /// 构造。
  const MobileEntryRow({
    super.key,
    required this.entry,
    this.onTap,
    this.statusLabel,
  });

  /// 要展示的条目。
  final PlanItemData entry;

  /// 点击行为（记录页用来打开详情弹层）。今日概览不传，保持只读。
  final VoidCallback? onTap;

  /// 状态文案由调用方传入，目前记录页与今日页都走 [AppLocalizations.mobileStatusLabel]
  /// 同一口径（`cancelled` → 「已取消」/`Cancelled`）。
  final String? statusLabel;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final bool done = entry.status == 'done';
    final String status = statusLabel ?? t.mobileStatusLabel(entry.status);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.fine),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: SpacingTokens.micro),
              child: Icon(
                done ? Icons.check_circle_outline : Icons.radio_button_unchecked,
                size: 18,
                color: done ? theme.colorScheme.primary : theme.colorScheme.outline,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: SpacingTokens.micro),
                  Text(
                    <String>[
                      entry.date,
                      status,
                      if (entry.detail.isNotEmpty) entry.detail,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}