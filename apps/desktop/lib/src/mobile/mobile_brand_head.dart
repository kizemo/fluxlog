// =============================================================================
// 手机端品牌头（B66）· AppBar 标题位：正方形图标 + 主标题 + 副标题
// =============================================================================
// 从 `mobile_home.dart` 拆出：B60 的拆分契约要求壳文件 ≤ 400 行，品牌头把壳撑到
// 483 行 ⇒ 按既有「一职责一文件」的做法单独落一份，壳文件回到上限以内。
//
// 口径与桌面端逐字一致（见 `nav_rail.dart` 的 `_Brand`）：
//   * 中文态 —— 主标题「知行日志」，副标题 `FluxLog`；
//   * 英文态 —— 主标题 `t.appName`（`fluxlog`），不显示副标题。
// 图标用顶栏 / 左导航同一份 128×128 方块资产（深褐底 / 浅褐底各一份，按主题选：
// 浅色主题用深褐底那份，深色主题用浅褐底那份）。
// =============================================================================

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_fonts.dart';
import '../theme/spacing_tokens.dart';

/// 手机端品牌头（`AppBar` 的标题位）：正方形图标 + 主标题 + 副标题。
///
/// 与桌面端的口径逐字一致（`nav_rail.dart` 的品牌块）：
/// * 中文态 —— 主标题「知行日志」，副标题「FluxLog」；
/// * 英文态 —— 主标题 `t.appName`（`fluxlog`），不显示副标题。
///
/// 图标是桌面顶栏 / 左导航同一份 128×128 方块资产（深褐底 / 浅褐底各一份，
/// 按主题选：浅色主题用深褐底那份，深色主题用浅褐底那份）。
/// 外面套 `FittedBox(scaleDown)`：200% 字号下两行文字会自然超过 56 的工具栏高度，
/// 这里整块等比缩小而不是 `RenderFlex overflowed`；正常字号下不缩放（逐像素不变）。
class MobileBrandHead extends StatelessWidget {
  const MobileBrandHead({super.key});

  /// 图标边长（正方形）。
  ///
  /// **保持 28 不变**：手机端品牌头是 56 高的工具栏布局（`AppBar` 标题位），
  /// 用户 2026-12-08「宽度和高度扩大一倍」指的是**桌面端窗口左上角那块
  /// 16×16**；这里跟着翻倍会顶满工具栏、挤掉副标题。
  static const double _iconSize = 28;

  /// 图标与文字列之间的水平间距。
  static const double _iconGap = 10;

  /// 方块资产：**深褐底**那一份（深褐底 #4D2710 + 奶白标）。
  ///
  /// 文件名沿用产出脚本的原始命名（`brand_tile_dark.png` = **深褐底**那一份），
  /// **不改资产文件名与字节**；常量名按「底色深浅」描述。
  static const String _tileDarkBgAsset = 'assets/brand_tile_dark.png';

  /// 方块资产：**浅褐底**那一份（米/浅褐底 #FBE2C4 + 深褐标）。
  static const String _tileLightBgAsset = 'assets/brand_tile.png';

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final bool zh = t.language == AppLanguage.zh;
    // 主题 → 资产（B68，用户 2026-12-08 当轮要求，与桌面端顶栏同一口径）：
    // **浅色主题 ⇒ 深褐底那份**（与任务栏 / exe 图标同款），
    // **暗色主题 ⇒ 浅褐底那份**。
    final String asset = theme.brightness == Brightness.dark
        ? _tileLightBgAsset
        : _tileDarkBgAsset;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Image.asset(
            asset,
            width: _iconSize,
            height: _iconSize,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: _iconGap),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                zh ? '知行日志' : t.appName,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppFonts.display,
                  fontFamilyFallback: AppFonts.displayFallback,
                  fontSize: AppFonts.fs18,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.38,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              if (zh) ...<Widget>[
                const SizedBox(height: SpacingTokens.micro),
                Text(
                  'FluxLog',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppFonts.mono,
                    fontFamilyFallback: AppFonts.monoFallback,
                    fontSize: AppFonts.fs11,
                    height: 1.3,
                    letterSpacing: 0.77,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}