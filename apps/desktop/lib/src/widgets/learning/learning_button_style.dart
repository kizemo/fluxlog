import 'package:flutter/material.dart';

import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/spacing_tokens.dart';

/// 学习页统一文字按钮样式（§14.12：只用既有 token / 字级，不引自定义色与大圆角）。
///
/// 与 `goal_blueprint_matrix` 的 tabs 同口径：
/// * 选中态 = `inkWash` 底 + `ink` 字 + `w600`；
/// * 非选中态 = 透明底 + `ink2` 字 + `w500`；
/// * 圆角固定 [AppTokens.radius]，**不做胶囊**。
ButtonStyle learningTextButtonStyle(
  BuildContext context, {
  bool active = false,
  Alignment alignment = Alignment.centerLeft,
}) {
  final ThemeTokens t = context.tokens;
  return TextButton.styleFrom(
    foregroundColor: active ? t.ink : t.ink2,
    backgroundColor: active ? t.inkWash : Colors.transparent,
    disabledForegroundColor: t.faint,
    padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.fine),
    minimumSize: Size.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    alignment: alignment,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTokens.radius),
    ),
    textStyle: TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: AppFonts.fs13,
      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
    ),
  );
}