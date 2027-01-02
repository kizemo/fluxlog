import 'package:flutter/material.dart';

import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/spacing_tokens.dart';

/// 学习页的模块标题（上部「学习计划」/ 下部「学习资源」）。
///
/// 与通用 [SectionHeader] 的区别：模块标题比页面标题低一级 —— 走
/// `labelLarge` + `letterSpacing`，底下压一条 1px `hair`；页面标题才用
/// `titleLarge`（§14.12 字级分工）。
class LearningModuleHeader extends StatelessWidget {
  /// 创建模块标题。
  const LearningModuleHeader({required this.title, super.key});

  /// 模块标题文案（来自 W3 冻结的 l10n 键）。
  final String title;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          title,
          style: text.labelLarge?.copyWith(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            color: t.ink,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: SpacingTokens.fine),
        Container(height: 1, color: t.hair),
      ],
    );
  }
}