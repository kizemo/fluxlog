// =============================================================================
// B94 · 桌面设置页「节日设置」面板
// =============================================================================
// 覆盖 §5.1：25 条全列出且顺序 = kFestivalDefinitions；默认全勾选；取消勾选写
// enabled=0；重勾写回 enabled=1；全选 / 全不选批量生效。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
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

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b94-festival-settings');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpPanel(WidgetTester tester) async {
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
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('25 条全列出，顺序与 kFestivalDefinitions 一致且默认全勾选', (
    WidgetTester tester,
  ) async {
    await pumpPanel(tester);

    expect(kFestivalDefinitions.length, 25);
    expect(
      find.byKey(const ValueKey<String>('festival-settings-panel')),
      findsOneWidget,
    );

    double previousTop = -1;
    for (final FestivalDefinition def in kFestivalDefinitions) {
      final Finder row = find.byKey(ValueKey<String>('festival-row-${def.key}'));
      expect(row, findsOneWidget, reason: def.key);

      final double top = tester.getTopLeft(row).dy;
      expect(top, greaterThan(previousTop), reason: '顺序错位：${def.key}');
      previousTop = top;

      final Checkbox box = tester.widget<Checkbox>(
        find.byKey(ValueKey<String>('festival-toggle-${def.key}')),
      );
      expect(box.value, isTrue, reason: '默认应当全开：${def.key}');
    }

    // 「没有行 = 启用」：默认状态不该有任何落库的行。
    expect(await repos.festivalPref.disabledKeys(), isEmpty);
  });

  testWidgets('取消勾选写 enabled=0，重勾写回启用', (WidgetTester tester) async {
    await pumpPanel(tester);

    final Finder toggle = find.byKey(
      const ValueKey<String>('festival-toggle-new_year'),
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await repos.festivalPref.disabledKeys(), contains('new_year'));
    expect(
      tester.widget<Checkbox>(toggle).value,
      isFalse,
      reason: '勾选状态以库为准',
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await repos.festivalPref.disabledKeys(), isNot(contains('new_year')));
    expect(tester.widget<Checkbox>(toggle).value, isTrue);
  });

  testWidgets('全不选与全选批量生效', (WidgetTester tester) async {
    await pumpPanel(tester);

    await tester.tap(find.byKey(const ValueKey<String>('festival-select-none')));
    await tester.pumpAndSettle();
    final Set<String> allOff = await repos.festivalPref.disabledKeys();
    expect(allOff.length, 25);
    expect(
      allOff,
      containsAll(kFestivalDefinitions.map((FestivalDefinition d) => d.key)),
    );

    await tester.tap(find.byKey(const ValueKey<String>('festival-select-all')));
    await tester.pumpAndSettle();
    expect(await repos.festivalPref.disabledKeys(), isEmpty);
  });

  testWidgets('每条带「下次」文案，且用本地化的标签而不是原始 key', (
    WidgetTester tester,
  ) async {
    await pumpPanel(tester);

    final AppLocalizations zh = AppLocalizations.zh;
    expect(find.text(zh.festivalLabel('new_year')), findsOneWidget);
    expect(
      find.text('${zh.settingsFestivalNextLabel} ${zh.settingsFestivalNextNone}'),
      findsNothing,
      reason: '25 条节日都能算出下一次出现日期',
    );
    // 元旦的下一次落在 2027-01-01（today = 2026-11-25）。
    expect(find.textContaining('2027-01-01'), findsWidgets);
  });
}
