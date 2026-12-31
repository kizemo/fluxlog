// =============================================================================
// B135 W3 守卫：4 处真动画时长 token 化 + MotionTokens.resolve 降级接线
// =============================================================================
// 判据（派工书 reports/b135/brief-b135-w3.md）：
//  ① 4 个具名 token 时长与改前页内字面量逐字相等（200/80/500/160），
//     不重映射到 fast/base/slow；
//  ② 既有档位（120/180/280）与 easeOut 曲线不动；
//  ③ resolve：disableAnimations=true ⇒ Duration.zero，否则原值；
//  ④ 4 处动画全部接上 resolve、旧字面量移除、既有曲线保持。
// =============================================================================

import 'dart:io';

import 'package:fluxlog/src/theme/motion_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('B135 W3 · 4 个具名 token 时长逐字同值', () {
    expect(MotionTokens.anchorScroll, const Duration(milliseconds: 200));
    expect(MotionTokens.focusRing, const Duration(milliseconds: 80));
    expect(MotionTokens.progressFill, const Duration(milliseconds: 500));
    expect(MotionTokens.sectionHover, const Duration(milliseconds: 160));
  });

  test('B135 W3 · 既有档位与曲线不动', () {
    expect(MotionTokens.fast, const Duration(milliseconds: 120));
    expect(MotionTokens.base, const Duration(milliseconds: 180));
    expect(MotionTokens.slow, const Duration(milliseconds: 280));
    expect(MotionTokens.easeOut, same(Curves.easeOut));
  });

  testWidgets('B135 W3 · resolve 动画开启时原样返回时长', (WidgetTester tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Builder(
          builder: (BuildContext context) {
            expect(MotionTokens.resolve(context, MotionTokens.anchorScroll),
                const Duration(milliseconds: 200));
            expect(MotionTokens.resolve(context, MotionTokens.focusRing),
                const Duration(milliseconds: 80));
            expect(MotionTokens.resolve(context, MotionTokens.progressFill),
                const Duration(milliseconds: 500));
            expect(MotionTokens.resolve(context, MotionTokens.sectionHover),
                const Duration(milliseconds: 160));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });

  testWidgets('B135 W3 · resolve 在 disableAnimations=true 时归零',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (BuildContext context) {
            expect(MotionTokens.resolve(context, MotionTokens.anchorScroll),
                Duration.zero);
            expect(MotionTokens.resolve(context, MotionTokens.focusRing),
                Duration.zero);
            expect(MotionTokens.resolve(context, MotionTokens.progressFill),
                Duration.zero);
            expect(MotionTokens.resolve(context, MotionTokens.sectionHover),
                Duration.zero);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });

  test('B135 W3 · 4 处动画接上 resolve 且旧字面量移除', () {
    const Map<String, String> tokens = <String, String>{
      'lib/src/pages/about_page.dart': 'anchorScroll',
      'lib/src/widgets/focus_ring.dart': 'focusRing',
      'lib/src/widgets/loop_progress_ring.dart': 'progressFill',
      'lib/src/widgets/section_card.dart': 'sectionHover',
    };
    const Map<String, String> oldLiterals = <String, String>{
      'lib/src/pages/about_page.dart': 'Duration(milliseconds: 200)',
      'lib/src/widgets/focus_ring.dart': 'Duration(milliseconds: 80)',
      'lib/src/widgets/loop_progress_ring.dart': 'Duration(milliseconds: 500)',
      'lib/src/widgets/section_card.dart': 'Duration(milliseconds: 160)',
    };
    for (final MapEntry<String, String> e in tokens.entries) {
      final String src = File(e.key).readAsStringSync();
      expect(src, contains("import '../theme/motion_tokens.dart';"),
          reason: '${e.key} 缺 motion_tokens import');
      expect(
          src, contains('MotionTokens.resolve(context, MotionTokens.${e.value})'),
          reason: '${e.key} 未接 resolve');
      expect(src.contains(oldLiterals[e.key]!), isFalse,
          reason: '${e.key} 仍残留旧时长字面量');
    }
  });

  test('B135 W3 · 进度环保持 easeOut 曲线与 2.5 圆角未误伤', () {
    final String src =
        File('lib/src/widgets/loop_progress_ring.dart').readAsStringSync();
    expect(src, contains('curve: Curves.easeOut'));
    expect(src, contains('circular(2.5)'));
  });
}