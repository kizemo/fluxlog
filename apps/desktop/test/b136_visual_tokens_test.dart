// =============================================================================
// B136 W1 守卫：视觉 token 残项收口
// =============================================================================
// 判据（派工书 `reports/b136/brief-b136-w1.md` §3 E7，10 条各一个 `test`）：
//   T1  `AppTokens.radius == 4`；
//   T2  `AppTokens.chromeTabTopRadius == 8`；
//   T3  `learning_page.dart` 源文无 ≥6 圆角字面量，且含 `AppTokens.chromeTabTopRadius` ≥2 处；
//   T4  `GoalBlueprintMatrix.chromeTabTopRadius == 8`，且蓝图矩阵源文引用共享 token；
//   T5  `standup_section.dart` 源文无 `circular(8)`，且含 `circular(AppTokens.radius)`；
//   T6  **全仓** `lib/src/**` 无 `circular(<数字 ≥6>)` 字面量；
//   T7  **全仓** `lib/src/**` 无 `Colors.<非 transparent>`；
//   T8  **全仓** `lib/src/**` 无带引号的 `fontFamily:` / `fontFamilyFallback:`；
//   T9  widget 级：学习页页签按钮 shape 与 3px 指示条的顶部圆角**实测** == 8；
//   T10 浅色 / 深色两档 `colorScheme.error == tokens.accentInk`（逐字相等）。
//
// 扫描口径（写死在这里，避免以后有人改口径）：
//   * 递归扫 `lib/src/**` 下的 `.dart` 源文（`dart:io` 的 `Directory.listSync`）；
//   * T6 排除 `lib/src/theme/app_tokens.dart`（它就是尺寸 token 真源）；
//   * 圆角正则 `circular\(\s*(\d+(?:\.\d+)?)` 同时覆盖 `BorderRadius.circular(8)`
//     与 `Radius.circular(8)` 两种写法，命中后按**数值**判 ≥6；
//   * 注释行同样参与扫描（本仓当前无注释里的 `circular(<数字>)` 写法）；
//   * T7 只放过 `Colors.transparent`（合法且量大）；T8 只禁带引号的字面量，
//     `fontFamily: AppFonts.display` 这类无引号引用不受影响。
// =============================================================================

import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/learning_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/goal_blueprint_matrix.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

/// 圆角字面量正则：抓 `circular(<数字>)`（含小数），两种写法都能覆盖。
final RegExp _radiusLiteral = RegExp(r'circular\(\s*(\d+(?:\.\d+)?)');

/// `Colors.<名字>` 正则（`Colors.transparent` 由调用方单独放过）。
final RegExp _colorsUse = RegExp(r'\bColors\.([A-Za-z_]\w*)');

/// 带引号的字体族字面量正则（禁 `fontFamily: 'xxx'`）。
final RegExp _quotedFontFamily = RegExp(r'''fontFamily(?:Fallback)?\s*:\s*['"]''');

/// `lib/src/**` 下全部 `.dart` 源文（相对 `apps\desktop`）。
List<File> _allSourceFiles() {
  final List<File> files = <File>[];
  for (final FileSystemEntity entity in Directory(
    'lib/src',
  ).listSync(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      files.add(entity);
    }
  }
  return files;
}

/// 源文里所有 **≥6** 的圆角字面量数值（`circular(8)` ⇒ `['8']`）。
List<String> largeRadiusLiterals(String src) {
  return _radiusLiteral
      .allMatches(src)
      .map((RegExpMatch m) => m.group(1)!)
      .where((String n) => double.parse(n) >= 6)
      .toList();
}

/// 内存真库 + 真仓储 + 固定今天（T9 的学习页要有真 provider）。
final class _Harness {
  _Harness._(this.db, this.repos, this.container);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b136-visual-tokens-test',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(db, repos, container);
  }
}

/// 撑高测试面：真页面比默认 800×600 高。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来（禁用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：把页面卸掉，避免残留 timer / 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

void main() {
  test('B136 W1 · AppTokens.radius 仍为 4', () {
    expect(AppTokens.radius, 4);
  });

  test('B136 W1 · AppTokens.chromeTabTopRadius == 8', () {
    expect(AppTokens.chromeTabTopRadius, 8);
  });

  test('B136 W1 · 学习页源文无 ≥6 圆角字面量且引用共享页签顶角 token', () {
    final String src = File(
      'lib/src/pages/learning_page.dart',
    ).readAsStringSync();
    expect(
      largeRadiusLiterals(src),
      isEmpty,
      reason: 'learning_page.dart 仍有 ≥6 圆角字面量：${largeRadiusLiterals(src)}',
    );
    expect(
      'AppTokens.chromeTabTopRadius'.allMatches(src).length,
      greaterThanOrEqualTo(2),
      reason: 'learning_page.dart 的页签 shape + 3px 指示条必须共用同一常量',
    );
  });

  test('B136 W1 · 蓝图矩阵页签顶角 == 8 且引用共享 token', () {
    expect(GoalBlueprintMatrix.chromeTabTopRadius, 8);
    expect(
      File(
        'lib/src/widgets/goal_blueprint_matrix.dart',
      ).readAsStringSync().contains('AppTokens.chromeTabTopRadius'),
      isTrue,
      reason: 'goal_blueprint_matrix.dart 必须引用共享 token '
          'AppTokens.chromeTabTopRadius（本文件不再另写一份 8）',
    );
  });

  test('B136 W1 · 站会小标签圆角收口到 AppTokens.radius', () {
    final String src = File(
      'lib/src/widgets/standup_section.dart',
    ).readAsStringSync();
    expect(src.contains('circular(8)'), isFalse);
    expect(src, contains('circular(AppTokens.radius)'));
  });

  test('B136 W1 · 全仓 lib/src 无 ≥6 圆角字面量', () {
    final Map<String, List<String>> hits = <String, List<String>>{};
    for (final File file in _allSourceFiles()) {
      if (file.path.replaceAll('\\', '/').endsWith(
        'lib/src/theme/app_tokens.dart',
      )) {
        continue;
      }
      final List<String> bad = largeRadiusLiterals(file.readAsStringSync());
      if (bad.isNotEmpty) hits[file.path] = bad;
    }
    expect(hits, isEmpty, reason: '全仓 lib/src 仍有 ≥6 圆角字面量：$hits');
  });

  test('B136 W1 · 全仓 lib/src 无 Colors.<非 transparent> 色值字面量', () {
    final List<String> hits = <String>[];
    for (final File file in _allSourceFiles()) {
      final String src = file.readAsStringSync();
      for (final RegExpMatch m in _colorsUse.allMatches(src)) {
        final String name = m.group(1)!;
        if (name != 'transparent') hits.add('${file.path}: Colors.$name');
      }
    }
    expect(
      hits,
      isEmpty,
      reason: '全仓 lib/src 仍有非 transparent 的 Colors 字面量：$hits',
    );
  });

  test('B136 W1 · 全仓 lib/src 无带引号的字体族字面量', () {
    final List<String> hits = <String>[];
    for (final File file in _allSourceFiles()) {
      if (_quotedFontFamily.hasMatch(file.readAsStringSync())) {
        hits.add(file.path);
      }
    }
    expect(
      hits,
      isEmpty,
      reason: '全仓 lib/src 仍有带引号的 fontFamily 字面量：$hits',
    );
  });

  testWidgets('B136 W1 · 学习页页签与 3px 指示条顶部圆角实测 == 8', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: l10nScope(
          MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: const Scaffold(
              body: SingleChildScrollView(child: LearningPage()),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    // 页签按钮：shape = RoundedRectangleBorder，顶部两角圆角实测 8、底部 0。
    final TextButton tabButton = tester.widget<TextButton>(
      _key('learning-tab-manage'),
    );
    final OutlinedBorder? shape = tabButton.style?.shape?.resolve(
      <WidgetState>{},
    );
    expect(shape, isA<RoundedRectangleBorder>());
    final RoundedRectangleBorder border = shape! as RoundedRectangleBorder;
    expect(border.borderRadius, isA<BorderRadius>());
    final BorderRadius tabRadius = border.borderRadius as BorderRadius;
    expect(tabRadius.topLeft.y, 8);
    expect(tabRadius.topRight.y, 8);
    expect(tabRadius.bottomLeft.y, 0);

    // 3px 指示条：顶部圆角实测 8，高度实测 3。
    final Container indicator = tester.widget<Container>(
      _key('learning-tab-indicator-manage'),
    );
    final BoxDecoration decoration = indicator.decoration! as BoxDecoration;
    expect(decoration.borderRadius, isA<BorderRadius>());
    final BorderRadius indicatorRadius =
        decoration.borderRadius! as BorderRadius;
    expect(indicatorRadius.topLeft.y, 8);
    expect(tester.getSize(_key('learning-tab-indicator-manage')).height, 3);

    expect(tester.takeException(), isNull);

    await _flushTimers(tester);
  });

  test('B136 W1 · 浅色 / 深色两档 colorScheme.error 逐字等于 tokens.accentInk', () {
    final ThemeData light = AppTheme.light(DensityProfile.comfortable);
    final ThemeData dark = AppTheme.dark(DensityProfile.comfortable);
    final ThemeTokens lightTokens = light.extension<ThemeTokens>()!;
    final ThemeTokens darkTokens = dark.extension<ThemeTokens>()!;
    expect(light.colorScheme.error, lightTokens.accentInk);
    expect(dark.colorScheme.error, darkTokens.accentInk);
  });
}
