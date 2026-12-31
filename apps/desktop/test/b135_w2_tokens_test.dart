// =============================================================================
// B135 W2 守卫：卡片级圆角收口 AppTokens.radius + 心情/现在线色 token 化
// =============================================================================
// 判据（派工书 reports/b135/brief-b135-w2.md）：
//  ① 11 个新 token 的 ARGB 与改前页内字面量逐字相等（只改引用来源，不改配色）；
//  ② mood_page 两档色板引用 token，值与公开标识符面不变（B45 · D-45-e）；
//  ③ 圆角写集 9 文件不再残留 ≥6 字面量，且全部收口到 AppTokens.radius；
//  ④ 保持清单的 ≤3 微装饰圆角未被误伤。
// =============================================================================

import 'dart:io';

import 'package:fluxlog/src/pages/mood_page.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('B135 W2 · 心情曲线 10 token ARGB 逐字不变', () {
    expect(MoodCurvePalette.fulfillmentLight, const Color(0xFFA9691F));
    expect(MoodCurvePalette.efficiencyLight, const Color(0xFF3F6B5B));
    expect(MoodCurvePalette.positiveMindLight, const Color(0xFF7A4FA3));
    expect(MoodCurvePalette.selfEfficacyLight, const Color(0xFF9C5A46));
    expect(MoodCurvePalette.contributionLight, const Color(0xFF6B6A2F));
    expect(MoodCurvePalette.fulfillmentDark, const Color(0xFFD79B54));
    expect(MoodCurvePalette.efficiencyDark, const Color(0xFF74A895));
    expect(MoodCurvePalette.positiveMindDark, const Color(0xFFB78FE0));
    expect(MoodCurvePalette.selfEfficacyDark, const Color(0xFFD08F79));
    expect(MoodCurvePalette.contributionDark, const Color(0xFFB3B168));
  });

  test('B135 W2 · 时间轴现在线 token ARGB 逐字不变', () {
    expect(TimelinePalette.nowLine, const Color(0xFFE5484D));
  });

  test('B135 W2 · mood_page 两档色板引用 token 且值不变', () {
    expect(moodCurvePaletteLight, <String, Color>{
      'fulfillment': MoodCurvePalette.fulfillmentLight,
      'efficiency': MoodCurvePalette.efficiencyLight,
      'positiveMind': MoodCurvePalette.positiveMindLight,
      'selfEfficacy': MoodCurvePalette.selfEfficacyLight,
      'contribution': MoodCurvePalette.contributionLight,
    });
    expect(moodCurvePaletteDark, <String, Color>{
      'fulfillment': MoodCurvePalette.fulfillmentDark,
      'efficiency': MoodCurvePalette.efficiencyDark,
      'positiveMind': MoodCurvePalette.positiveMindDark,
      'selfEfficacy': MoodCurvePalette.selfEfficacyDark,
      'contribution': MoodCurvePalette.contributionDark,
    });
  });

  test('B135 W2 · 色板选择器行为不变（浅纸取 Light 档、深纸取 Dark 档）', () {
    expect(moodCurvePalette(ThemeTokens.light), same(moodCurvePaletteLight));
    expect(moodCurvePalette(ThemeTokens.dark), same(moodCurvePaletteDark));
  });

  test('B135 W2 · AppTokens.radius 仍为 4', () {
    expect(AppTokens.radius, 4);
  });

  test('B135 W2 · 圆角写集 9 文件无 ≥6 字面量残留且均用 AppTokens.radius', () {
    const List<String> files = <String>[
      'lib/src/pages/habits_page.dart',
      'lib/src/pages/projects_page.dart',
      'lib/src/widgets/habit_section.dart',
      'lib/src/mobile/contacts_page.dart',
      'lib/src/mobile/mobile_entry_row.dart',
      'lib/src/mobile/mobile_learning_tab.dart',
      'lib/src/mobile/mobile_today_tab.dart',
      'lib/src/mobile/mobile_learning_reader.dart',
      'lib/src/mobile/mobile_review_sheet.dart',
    ];
    final RegExp hard = RegExp(r'circular\((6|8|10|12)\)');
    for (final String f in files) {
      final String src = File(f).readAsStringSync();
      expect(hard.hasMatch(src), isFalse, reason: '$f 仍有 ≥6 圆角字面量');
      expect(src, contains('circular(AppTokens.radius)'),
          reason: '$f 未收口到 AppTokens.radius');
    }
  });

  test('B135 W2 · 保持清单 ≤3 微装饰圆角未被误伤', () {
    expect(File('lib/src/pages/mood_page.dart').readAsStringSync(),
        contains('circular(1.5)'));
    expect(File('lib/src/pages/projects_page.dart').readAsStringSync(),
        contains('circular(2)'));
    expect(File('lib/src/widgets/date_bar.dart').readAsStringSync(),
        contains('circular(3)'));
    expect(File('lib/src/widgets/ledger_checkbox.dart').readAsStringSync(),
        contains('circular(3)'));
    expect(File('lib/src/widgets/loop_progress_ring.dart').readAsStringSync(),
        contains('circular(2.5)'));
  });
}