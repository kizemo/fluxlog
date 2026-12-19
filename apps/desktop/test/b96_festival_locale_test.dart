// =============================================================================
// B96 · W3 · U4：英文语言下不显示中国传统节日
// =============================================================================
// 需求（用户当轮原话）：「英文语言下，不要显示中国传统节日。」
//
// 覆盖四组断言：
//   1. 桌面设置面板：英文态只列 12 条公历节日；农历 / 节气 13 条**一条都不许**
//      出现（按行 key 与按英文文案两种口径各查一遍，防止只藏了 key 没藏文案）。
//   2. 桌面设置面板：中文态 25 条全列（含「春节」「中秋节」「清明」）。
//   3. 移动端设置页：同 1 / 2 两条口径。
//   4. 偏好映射**不被语言裁剪**：英文态「全不选」仍写 25 个 key；用户在中文态
//      关掉的农历节日，切到英文再切回来仍是关着的（显示列表被过滤，数据源没有）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/mobile/festival_settings_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/festival_settings_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  final AppLocalizations zh = AppLocalizations.zh;
  final AppLocalizations en = AppLocalizations.en;

  /// 公历 12 条：英文态**必须**全在。
  final List<FestivalDefinition> solarDefs = kFestivalDefinitions
      .where((FestivalDefinition d) => d.kind == FestivalKind.solar)
      .toList();

  /// 农历 / 节气 13 条：英文态**一条都不许**在。
  final List<FestivalDefinition> lunarDefs = kFestivalDefinitions
      .where((FestivalDefinition d) => d.kind != FestivalKind.solar)
      .toList();

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b96-festival-locale');
  });

  tearDown(() async {
    await db.close();
  });

  /// 桌面设置面板（中文态 25 条全列，英文态只列公历 12 条）。
  Future<void> pumpPanel(WidgetTester tester, AppLanguage language) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      l10nScope(
        ProviderScope(
          overrides: <Override>[
            repositoriesProvider.overrideWithValue(repos),
            todayProvider.overrideWithValue('2026-11-25'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: const Scaffold(
              body: SingleChildScrollView(child: FestivalSettingsPanel()),
            ),
          ),
        ),
        language: language,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 移动端设置页。
  ///
  /// 视口给到 3000 高：`ListView` 只构建视口内的子节点，中文态 25 条必须**全部**
  /// 在树里才能逐条断言「没有漏列」，否则未构建的节点会被误判成「不存在」。
  Future<void> pumpMobile(WidgetTester tester, AppLanguage language) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      l10nScope(
        ProviderScope(
          overrides: <Override>[
            repositoriesProvider.overrideWithValue(repos),
            todayProvider.overrideWithValue('2026-11-25'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: const MobileFestivalSettingsPage(),
          ),
        ),
        language: language,
      ),
    );
    await tester.pumpAndSettle();
  }

  group('桌面设置面板', () {
    testWidgets('英文态只列 12 条公历节日，农历 / 节气一条都不出现', (
      WidgetTester tester,
    ) async {
      await pumpPanel(tester, AppLanguage.en);

      expect(solarDefs.length, 12);
      expect(lunarDefs.length, 13);

      for (final FestivalDefinition def in solarDefs) {
        expect(
          find.byKey(ValueKey<String>('festival-row-${def.key}')),
          findsOneWidget,
          reason: '公历节日应当列出：${def.key}',
        );
        expect(
          find.text(en.festivalLabel(def.key)),
          findsOneWidget,
          reason: '公历节日的英文名应当出现：${def.key}',
        );
      }

      for (final FestivalDefinition def in lunarDefs) {
        expect(
          find.byKey(ValueKey<String>('festival-row-${def.key}')),
          findsNothing,
          reason: '英文态不显示中国传统节日（行）：${def.key}',
        );
        expect(
          find.text(en.festivalLabel(def.key)),
          findsNothing,
          reason: '英文态不显示中国传统节日（文案）：${def.key}',
        );
      }
    });

    testWidgets('英文态不出现任何农历 / 节气的英文名', (WidgetTester tester) async {
      await pumpPanel(tester, AppLanguage.en);

      for (final String name in <String>[
        'Spring Festival',
        'Lantern Festival',
        'Dragon Boat Festival',
        'Mid-Autumn Festival',
        'Qingming Festival',
        'Laba Festival',
        'Little New Year',
        'Lunar New Year\'s Eve',
        'Winter Solstice',
      ]) {
        expect(find.text(name), findsNothing, reason: name);
      }

      // 公历节日还在。
      expect(find.text('New Year\'s Day'), findsOneWidget);
      expect(find.text('Christmas Day'), findsOneWidget);
      expect(find.text('National Day'), findsOneWidget);
    });

    testWidgets('中文态 25 条全列（含春节 / 中秋节 / 清明）', (
      WidgetTester tester,
    ) async {
      await pumpPanel(tester, AppLanguage.zh);

      expect(kFestivalDefinitions.length, 25);
      for (final FestivalDefinition def in kFestivalDefinitions) {
        expect(
          find.byKey(ValueKey<String>('festival-row-${def.key}')),
          findsOneWidget,
          reason: '中文态应当全列：${def.key}',
        );
        expect(
          find.text(zh.festivalLabel(def.key)),
          findsOneWidget,
          reason: '中文态应当显示中文名：${def.key}',
        );
      }

      expect(find.text('春节'), findsOneWidget);
      expect(find.text('中秋节'), findsOneWidget);
      expect(find.text('清明'), findsOneWidget);
    });
  });

  group('移动端设置页', () {
    testWidgets('英文态只列 12 条公历节日，农历 / 节气一条都不出现', (
      WidgetTester tester,
    ) async {
      await pumpMobile(tester, AppLanguage.en);

      for (final FestivalDefinition def in solarDefs) {
        expect(
          find.byKey(ValueKey<String>('mobile-festival-toggle-${def.key}')),
          findsOneWidget,
          reason: '公历节日应当列出：${def.key}',
        );
        expect(
          find.text(en.festivalLabel(def.key)),
          findsOneWidget,
          reason: '公历节日的英文名应当出现：${def.key}',
        );
      }

      for (final FestivalDefinition def in lunarDefs) {
        expect(
          find.byKey(ValueKey<String>('mobile-festival-toggle-${def.key}')),
          findsNothing,
          reason: '英文态不显示中国传统节日（行）：${def.key}',
        );
        expect(
          find.text(en.festivalLabel(def.key)),
          findsNothing,
          reason: '英文态不显示中国传统节日（文案）：${def.key}',
        );
      }
    });

    testWidgets('中文态 25 条全列（含春节 / 中秋节 / 清明）', (
      WidgetTester tester,
    ) async {
      await pumpMobile(tester, AppLanguage.zh);

      for (final FestivalDefinition def in kFestivalDefinitions) {
        expect(
          find.byKey(ValueKey<String>('mobile-festival-toggle-${def.key}')),
          findsOneWidget,
          reason: '中文态应当全列：${def.key}',
        );
        expect(
          find.text(zh.festivalLabel(def.key)),
          findsOneWidget,
          reason: '中文态应当显示中文名：${def.key}',
        );
      }

      expect(find.text('春节'), findsOneWidget);
      expect(find.text('中秋节'), findsOneWidget);
      expect(find.text('清明'), findsOneWidget);
    });
  });

  group('偏好映射不被语言裁剪', () {
    testWidgets('桌面面板：英文态「全不选」仍写满 25 个 key', (
      WidgetTester tester,
    ) async {
      await pumpPanel(tester, AppLanguage.en);

      await tester.tap(find.byKey(const ValueKey<String>('festival-select-none')));
      await tester.pumpAndSettle();

      final Set<String> allOff = await repos.festivalPref.disabledKeys();
      expect(allOff.length, 25);
      expect(
        allOff,
        containsAll(kFestivalDefinitions.map((FestivalDefinition d) => d.key)),
      );
    });

    testWidgets('移动端页面：英文态「全不选」仍写满 25 个 key', (
      WidgetTester tester,
    ) async {
      await pumpMobile(tester, AppLanguage.en);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-festival-select-none')),
      );
      await tester.pumpAndSettle();

      final Set<String> allOff = await repos.festivalPref.disabledKeys();
      expect(allOff.length, 25);
      expect(
        allOff,
        containsAll(kFestivalDefinitions.map((FestivalDefinition d) => d.key)),
      );
    });

    testWidgets('桌面面板：中文态关掉的农历节日，切英文再切回来仍是关着的', (
      WidgetTester tester,
    ) async {
      await pumpPanel(tester, AppLanguage.zh);

      final Finder toggle = find.byKey(
        const ValueKey<String>('festival-toggle-spring_festival'),
      );
      expect(toggle, findsOneWidget);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(await repos.festivalPref.disabledKeys(), contains('spring_festival'));

      // 英文态：这一行不显示，但偏好没被清掉。
      await pumpPanel(tester, AppLanguage.en);
      expect(
        find.byKey(const ValueKey<String>('festival-row-spring_festival')),
        findsNothing,
      );
      expect(await repos.festivalPref.disabledKeys(), contains('spring_festival'));

      // 切回中文：仍然关着。
      await pumpPanel(tester, AppLanguage.zh);
      expect(
        tester
            .widget<Checkbox>(
              find.byKey(const ValueKey<String>('festival-toggle-spring_festival')),
            )
            .value,
        isFalse,
        reason: '切语言不得损坏用户在中文态存下的开关状态',
      );
    });

    testWidgets('移动端页面：中文态关掉的农历节日，切英文再切回来仍是关着的', (
      WidgetTester tester,
    ) async {
      await pumpMobile(tester, AppLanguage.zh);

      final Finder toggle = find.byKey(
        const ValueKey<String>('mobile-festival-toggle-spring_festival'),
      );
      expect(toggle, findsOneWidget);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(await repos.festivalPref.disabledKeys(), contains('spring_festival'));

      await pumpMobile(tester, AppLanguage.en);
      expect(
        find.byKey(const ValueKey<String>('mobile-festival-toggle-spring_festival')),
        findsNothing,
      );
      expect(await repos.festivalPref.disabledKeys(), contains('spring_festival'));

      await pumpMobile(tester, AppLanguage.zh);
      final CheckboxListTile tile = tester.widget<CheckboxListTile>(
        find.byKey(
          const ValueKey<String>('mobile-festival-toggle-spring_festival'),
        ),
      );
      expect(tile.value, isFalse, reason: '切语言不得损坏开关状态');
    });
  });
}
