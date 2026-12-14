// =============================================================================
// Task 64 · 左栏「设置」齿轮化 + 新增「目标」导航项（Ctrl+6）
// =============================================================================
// 本文件锁住 Task 64 的三条口径：
//  1. 左栏项数与末项：第 6 项由「设置」换成「目标」（Task 64），第 7 项「蓝图」（Task 72）；
//  2. 「设置」沉底成**自绘齿轮**（零 Material 图标），点击仍回调 `settings`；
//  3. 快捷键清单新增第 9 条 `Ctrl+4` ⇒ 切到目标（B17 序位前移，原 `Ctrl+6`）。
//
// l10n 纪律：中英双态各断言一次，断言文案取自 [AppLocalizations] 常量，
// 不写死中文字面量，也不写「find.text('目标')」这种同义反复。
// =============================================================================

import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';

import 'package:fluxlog/src/widgets/shell/key_bar.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

/// 包一层最小宿主：只有真实高度，导航栏的 `Spacer` 才有界。
Future<void> _pumpNav(
  WidgetTester tester, {
  ValueChanged<String>? onSelected,
  AppLanguage language = AppLanguage.zh,
  bool horizontal = false,
}) async {
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(DensityProfile.comfortable),
      home: l10nScope(
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: horizontal ? 1200 : NavRail.width,
              height: 800,
              child: NavRail(
                onSelected: onSelected,
                horizontal: horizontal,
              ),
            ),
          ),
        ),
        language: language,
      ),
    ),
  );
}

void main() {
  testWidgets('左栏 9 项：07「学习」、08「日历」、09「心态」，「设置」不再是导航项',
      (WidgetTester tester) async {
    await _pumpNav(tester);

    // B76：「同步」并入设置页，左栏回到 9 项，末项是「心态」。
    expect(kShellNavItems.length, 9, reason: '左栏总项数 9（B76 撤下独立的「同步」项）');
    expect(kShellNavItems.last.id, 'mood');
    expect(kShellNavItems.last.label, '心态');
    // 常量清单是「中文快照」，必须与 l10n 的中文取值逐字一致。
    expect(kShellNavItems[7].label, AppLocalizations.zh.shellNavCalendar);

    final AppLocalizations zh = AppLocalizations.zh;
    final List<ShellNavItem> items = shellNavItemsFor(zh);
    expect(items.length, 9);
    expect(items[7].id, 'calendar');
    expect(items[7].label, zh.shellNavCalendar);
    // B41：序位 07 是「学习管理」，整序与常量清单一致。
    expect(items[6].id, 'learning');
    expect(items[6].label, zh.shellNavLearning);
    expect(
      items.map((ShellNavItem item) => item.id).toList(growable: false),
      <String>[
        'today',
        'inbox',
        'habit_manager',
        'blueprint',
        'goals',
        'projects',
        'learning',
        'calendar',
        'mood',
      ],
      reason: 'B76 序位：01 日志 / 02 待办 / 03 习惯 / 04 蓝图 / 05 目标 / 06 项目 / 07 学习 / 08 日历 / 09 心态（「同步」已并入设置）',
    );

    // 界面上有「目标」这一行；「设置」不在导航清单里，而是沉底那行（B41 起
    // 齿轮行带「设置」文字，所以文字本身能找到 1 个）。
    expect(find.text(zh.shellNavGoals), findsOneWidget);
    expect(find.text(zh.shellNavSettings), findsOneWidget);
  });

  testWidgets('英文态：导航项是 Goals，「设置」中文串不出现',
      (WidgetTester tester) async {
    await _pumpNav(tester, language: AppLanguage.en);

    final AppLocalizations en = AppLocalizations.en;
    expect(find.text(en.shellNavGoals), findsOneWidget);
    expect(find.text(AppLocalizations.zh.shellNavGoals), findsNothing);
    expect(find.text(AppLocalizations.zh.shellNavSettings), findsNothing);
  });

  testWidgets('「设置」沉底成 Material 齿轮：tooltip 是设置文案，点击回调 settings',
      (WidgetTester tester) async {
    final List<String> tapped = <String>[];
    await _pumpNav(tester, onSelected: tapped.add);

    // B41 起齿轮是 Material 图标（`Icons.settings`），按图标找，不按自绘类型找。
    final Finder gear = find.byIcon(Icons.settings);
    expect(gear, findsOneWidget);
    expect(find.byTooltip(AppLocalizations.zh.shellNavSettings), findsOneWidget);

    await tester.tap(gear);
    await tester.pump();
    expect(tapped, <String>['settings']);

    // 命中区 ≥ 24 高（图标 18 + 上下各 7 内边距）；图标本身有可见尺寸。
    final Finder gearHit = find.ancestor(of: gear, matching: find.byType(InkWell));
    expect(gearHit, findsOneWidget);
    expect(tester.getSize(gearHit).height, greaterThanOrEqualTo(24));
    expect(tester.getSize(gear).width, greaterThanOrEqualTo(16));
  });

  testWidgets('左栏可点元素 = 9 个导航项 + 1 枚齿轮',
      (WidgetTester tester) async {
    await _pumpNav(tester);

    // 导航项 9 个 InkWell + 齿轮 1 个 InkWell（B76 起「同步」不再是导航项）。
    expect(find.byType(InkWell), findsNWidgets(10));
  });

  testWidgets('横排模式：齿轮挂在行末（导航项右侧），点击同样回调 settings',
      (WidgetTester tester) async {
    final List<String> tapped = <String>[];
    await _pumpNav(tester, onSelected: tapped.add, horizontal: true);

    final Finder gear = find.byIcon(Icons.settings);
    expect(gear, findsOneWidget);
    final double gearRight = tester.getTopRight(gear).dx;
    final double lastItemRight = tester.getTopRight(
      find.text(AppLocalizations.zh.shellNavCalendar),
    ).dx;
    expect(gearRight, greaterThan(lastItemRight));

    // 横排形态也必须能进 `/settings`（竖排形态的同款断言见上一条用例）。
    await tester.tap(gear);
    await tester.pump();
    expect(tapped, <String>['settings']);
  });

  testWidgets('英文态：齿轮 tooltip 随语言切，不串中文串',
      (WidgetTester tester) async {
    await _pumpNav(tester, language: AppLanguage.en);

    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(
      find.byTooltip(AppLocalizations.en.shellNavSettings),
      findsOneWidget,
      reason: '英文态 tooltip 必须取英文文案',
    );
    expect(
      find.byTooltip(AppLocalizations.zh.shellNavSettings),
      findsNothing,
      reason: '英文态不得残留中文 tooltip',
    );
  });

  testWidgets('快捷键清单含 Ctrl+4 ⇒ 切到目标', (WidgetTester tester) async {
    expect(kShellKeyHints.length, 10);
    expect(kShellKeyHints[8].keys, <String>['Ctrl+4']);
    expect(kShellKeyHints[8].label, AppLocalizations.zh.shellKeyGoGoals);

    final AppLocalizations en = AppLocalizations.en;
    final List<ShellKeyHint> hints = shellKeyHintsFor(en);
    expect(hints.length, 10);
    expect(hints[8].keys, <String>['Ctrl+4']);
    expect(hints[8].label, en.shellKeyGoGoals);
    expect(hints[8].label, isNot(AppLocalizations.zh.shellKeyGoGoals));
  });
}
