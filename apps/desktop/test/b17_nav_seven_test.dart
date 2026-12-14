// apps/desktop/test/b17_nav_seven_test.dart
//
// B17 判别性测试：左导航由 B16 的 8 项收回 **7 项** ——
//   01 日志 / 02 待办 / 03 蓝图 / 04 目标 / 05 项目 / 06 学习管理 / 07 日历
//
// 本批两件事，各锁一组断言：
//  1. 「习惯」退出导航清单：常量与运行期清单里都没有 `habits`，
//     竖排不再渲染 03「习惯」/ 也不再多出 `08`；
//  2. 「学习」改称「学习管理」：中文值 `学习管理`、英文值 `Learning`，
//     且它落在 06，快捷键 `Ctrl+6` 才落到学习管理页。
//
// 与既有文件的分工（不重复锁同一件事）：
//  - `b16_nav_learning_test.dart` 只保留「学习项有真实落点 + 页面映射没变」；
//  - `shell_nav_rail_test.dart` 锁渲染细节（序号几何、选中态、可点性）；
//  - 本文件锁 **7 项整序 + 快捷键逐位重排**（B17 的判别点）。
//
// 判别性：把「习惯」加回清单 / 漏改 l10n / 快捷键表仍从 digit8 起算，
// 本文件都会红 —— 断言直接读实现的常量、运行期清单与真实按键落点。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/calendar_page.dart';
import 'package:fluxlog/src/pages/goals_blueprint_page.dart';
import 'package:fluxlog/src/pages/goals_page.dart';
import 'package:fluxlog/src/pages/habit_manager_page.dart';
import 'package:fluxlog/src/pages/habits_page.dart';
import 'package:fluxlog/src/pages/learning_page.dart';
import 'package:fluxlog/src/pages/projects_page.dart';
import 'package:fluxlog/src/pages/today_page.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/shell/key_bar.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

/// B41 的八项：id 与中文标签，逐字序（顺序 = 导航序位；Ctrl 数字位另见 key_bar 口径，
/// 「习惯管理」的快捷键是新增的 `Ctrl+8`，`Ctrl+1…7` 保持既有绑定）。
const List<String> _ids = <String>[
  'today',
  'inbox',
  'habit_manager',
  'blueprint',
  'goals',
  'projects',
  'learning',
  'calendar',
  'mood',
];
const List<String> _zhLabels = <String>[
  '日志',
  '待办',
  '习惯',
  '蓝图',
  '目标',
  '项目',
  '学习',
  '日历',
  '心态',
];

/// 内存真库 + 真仓储 + 固定今天（与 `nav_shortcut_test.dart` 同一形状）。
final class _Harness {
  _Harness._(this.container);

  final ProviderContainer container;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b17-nav-seven-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container);
  }

  Future<void> mountHost(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(const MaterialApp(home: ShellHost())),
      ),
    );
  }
}

/// 撑高测试面：壳里的页面都比默认 800×600 高。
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

/// 收尾：卸掉界面放掉 drift 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

/// 壳自己的焦点节点（`Shortcuts` 靠焦点节点收键）。
FocusNode _shellFocusNode(WidgetTester tester) {
  final List<Focus> ancestors = tester
      .widgetList<Focus>(
        find.ancestor(
          of: find.byType(LedgerShell),
          matching: find.byType(Focus),
        ),
      )
      .toList(growable: false);
  final Focus shell = ancestors.firstWhere(
    (Focus focus) => focus.canRequestFocus,
    orElse: () => throw StateError('壳宿主必须自带一个可请求焦点的节点'),
  );
  return shell.focusNode!;
}

/// 模拟 `Ctrl+<key>`：按下 Ctrl → 敲键 → 松开 Ctrl。
Future<void> _sendCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await _settle(tester);
}

/// 孤立挂一个竖排 `NavRail`（走真实主题 + 指定语言）。
Future<void> _pumpRail(
  WidgetTester tester, {
  AppLanguage language = AppLanguage.zh,
}) async {
  tester.view.physicalSize = const Size(1300, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    l10nScope(
      MaterialApp(
        theme: AppTheme.light(DensityProfile.comfortable),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: NavRail.width,
              height: 900,
              child: const NavRail(),
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
}

void main() {
  group('导航九项（B42 九项；B76 撤下「同步」）', () {
    test('常量九项逐字序，「习惯」的 id 是 habit_manager 而不是旧的 habits', () {
      expect(kShellNavItems.length, 9, reason: 'B76 起导航是 9 项（「同步」并入设置）');
      expect(
        kShellNavItems.map((ShellNavItem i) => i.id).toList(growable: false),
        _ids,
      );
      expect(
        kShellNavItems.map((ShellNavItem i) => i.label).toList(growable: false),
        _zhLabels,
      );
      expect(
        kShellNavItems.map((ShellNavItem i) => i.id),
        isNot(contains('habits')),
        reason: '旧 `habits` 映射与 `HabitsPage` 仍保留，但不占导航编号',
      );
      expect(kShellNavItems[2].id, 'habit_manager');
      expect(kShellNavItems[7].label, '日历');
      expect(kShellNavItems[8].id, 'mood');
      expect(kShellNavItems[8].label, '心态');
      expect(
        kShellNavItems.map((ShellNavItem i) => i.id),
        isNot(contains('sync')),
        reason: 'B76：「同步」并入设置页标签，不再是导航项',
      );
      expect(kShellNavItems.first.label, '日志');
    });

    test('运行期清单 zh/en 同 id 同序；学习管理中文/英文都不是旧值', () {
      final List<ShellNavItem> zh = shellNavItemsFor(AppLocalizations.zh);
      expect(zh.length, 9, reason: 'B76 起九项（「同步」并入设置）');
      expect(zh.map((ShellNavItem i) => i.id).toList(growable: false), _ids);
      expect(
        zh.map((ShellNavItem i) => i.label).toList(growable: false),
        _zhLabels,
        reason: 'zh 态必须与常量逐字一致（常量是中文快照）',
      );
      expect(zh[6].id, 'learning');
      expect(zh[6].label, '学习');

      final List<ShellNavItem> en = shellNavItemsFor(AppLocalizations.en);
      expect(en.length, 9, reason: 'B76 起九项（「同步」并入设置）');
      expect(
        en.map((ShellNavItem i) => i.id).toList(growable: false),
        _ids,
        reason: '语言不影响 id 与顺序',
      );
      expect(en[6].id, 'learning');
      expect(en[6].label, 'Learning');
      expect(en[8].id, 'mood');
      expect(en[8].label, 'Mood');
      expect(en[6].label, isNot(zh[6].label));
      expect(en[7].label, AppLocalizations.en.shellNavCalendar);
      // 旧 id 不在任何一门语言的清单里。
      expect(
        <ShellNavItem>[...zh, ...en].map((ShellNavItem i) => i.id),
        isNot(contains('habits')),
      );
    });

    testWidgets('竖排渲染 9 项：习惯在第 3 位、学习在第 7 位，无 01–10 序号', (
      WidgetTester tester,
    ) async {
      await _pumpRail(tester);

      // B41 / B1：导航行不再渲染 mono 序号。
      for (var i = 1; i <= 10; i++) {
        final String index = i.toString().padLeft(2, '0');
        expect(find.text(index), findsNothing, reason: '不应出现序号 $index');
      }
      for (final String label in _zhLabels) {
        expect(find.text(label), findsOneWidget, reason: '缺少导航项「$label」');
      }
      // 旧口径的痕迹必须消失。
      expect(find.text('学习管理'), findsNothing, reason: '左导航不再叫「学习管理」');

      final double yInbox = tester.getCenter(find.text('待办')).dy;
      final double yHabits = tester.getCenter(find.text('习惯')).dy;
      final double yBlueprint = tester.getCenter(find.text('蓝图')).dy;
      expect(yInbox, lessThan(yHabits), reason: '「习惯」必须排在「待办」之后');
      expect(yHabits, lessThan(yBlueprint), reason: '「习惯」必须排在「蓝图」之前');

      final double yProjects = tester.getCenter(find.text('项目')).dy;
      final double yLearning = tester.getCenter(find.text('学习')).dy;
      final double yCalendar = tester.getCenter(find.text('日历')).dy;
      expect(yProjects, lessThan(yLearning), reason: '「学习」必须排在「项目」之后');
      expect(yLearning, lessThan(yCalendar), reason: '「学习」必须排在「日历」之前');
      expect(tester.takeException(), isNull);
    });

    testWidgets('英文态竖排 9 项且第 3 项是 Habits', (
      WidgetTester tester,
    ) async {
      await _pumpRail(tester, language: AppLanguage.en);

      expect(find.text('Learning'), findsOneWidget);
      expect(find.text('Mood'), findsOneWidget);
      expect(find.text('Habits'), findsOneWidget);
      expect(find.text('学习管理'), findsNothing);
      expect(find.text('习惯'), findsNothing);
      // B41 / B1：英文态同样不渲染序号。
      expect(find.text('03'), findsNothing);
      expect(find.text('08'), findsNothing);
    });

    test('键条 10 条仍成立，切页区间是 Ctrl+1…9', () {
      expect(kShellKeyHints.length, 10, reason: '条数不变，只改键帽与落点');
      expect(kShellKeyHints[6].keys, <String>['Ctrl+1…9']);
      expect(kShellKeyHints[6].label, '切页');
      // B41：Ctrl+1…7 的既有绑定不变 ⇒ 三条单条提示仍是 Ctrl+3 / 4 / 5。
      expect(kShellKeyHints[7].keys, <String>['Ctrl+3']);
      expect(kShellKeyHints[7].label, '切到蓝图');
      expect(kShellKeyHints[8].keys, <String>['Ctrl+4']);
      expect(kShellKeyHints[8].label, '切到目标');
      expect(kShellKeyHints[9].keys, <String>['Ctrl+5']);
      expect(kShellKeyHints[9].label, '切到项目');

      // 旧的 7 项区间不许残留。
      final List<String> keys = kShellKeyHints
          .expand((ShellKeyHint h) => h.keys)
          .toList(growable: false);
      expect(keys, contains('Ctrl+1…9'));
      expect(keys, isNot(contains('Ctrl+1…7')), reason: '旧的 7 项区间必须消失');
      expect(keys, isNot(contains('Ctrl+8')), reason: '单条提示不宣称 Ctrl+8');

      // 运行期英文态同形：只换文案，不换键帽。
      final List<ShellKeyHint> en = shellKeyHintsFor(AppLocalizations.en);
      expect(en.length, 10);
      expect(
        en.map((ShellKeyHint h) => h.keys).toList(growable: false),
        kShellKeyHints.map((ShellKeyHint h) => h.keys).toList(growable: false),
      );
      expect(en[7].label, AppLocalizations.en.shellKeyGoBlueprint);
      expect(en[9].label, AppLocalizations.en.shellKeyGoProjects);
    });
  });

  group('B17 快捷键逐位重排', () {
    testWidgets('Ctrl+3…7 逐位不变；新增 Ctrl+8 落到习惯管理', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      expect(find.byType(TodayPage), findsOneWidget);
      _shellFocusNode(tester).requestFocus();
      await tester.pump();

      // 03 = 蓝图（B41 恢复「习惯」为导航第 3 项，但 Ctrl 数字位不变）。
      await _sendCtrl(tester, LogicalKeyboardKey.digit3);
      expect(find.byType(GoalsBlueprintPage), findsOneWidget);
      expect(find.byType(HabitsPage), findsNothing, reason: 'Ctrl+3 不切到旧习惯页');
      expect(
        find.byType(HabitManagerPage),
        findsNothing,
        reason: 'Ctrl+3 仍是蓝图；习惯管理的快捷键是 Ctrl+8',
      );
      expect(find.byType(TodayPage), findsNothing);

      // 04 = 目标。
      await _sendCtrl(tester, LogicalKeyboardKey.digit4);
      expect(find.byType(GoalsPage), findsOneWidget);
      expect(find.byType(GoalsBlueprintPage), findsNothing);
      expect(find.byType(HabitsPage), findsNothing);

      // 05 = 项目。
      await _sendCtrl(tester, LogicalKeyboardKey.digit5);
      expect(find.byType(ProjectsPage), findsOneWidget);
      expect(find.byType(GoalsPage), findsNothing);
      expect(find.byType(HabitsPage), findsNothing);

      // 06 = 学习管理（B32 W4 起是真页面 `LearningPage`，根节点有稳定 ValueKey）。
      await _sendCtrl(tester, LogicalKeyboardKey.digit6);
      expect(find.byType(LearningPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('learning-page-root')),
        findsOneWidget,
      );
      expect(find.byType(ProjectsPage), findsNothing);
      expect(find.byType(HabitsPage), findsNothing);

      // 07 = 日历。
      await _sendCtrl(tester, LogicalKeyboardKey.digit7);
      expect(find.byType(CalendarPage), findsOneWidget);
      expect(find.byType(LearningPage), findsNothing);
      expect(find.byType(HabitsPage), findsNothing);

      // 08 = 习惯管理（B41 新增绑定）。
      await _sendCtrl(tester, LogicalKeyboardKey.digit8);
      expect(find.byType(HabitManagerPage), findsOneWidget);
      expect(find.byType(CalendarPage), findsNothing);
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });

    testWidgets('Ctrl+1 / Ctrl+2 不变；Ctrl+8 落到习惯管理且不抛异常', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      _shellFocusNode(tester).requestFocus();
      await tester.pump();

      await _sendCtrl(tester, LogicalKeyboardKey.digit2);
      expect(find.byType(TodoPoolPage), findsOneWidget);
      expect(find.byType(TodayPage), findsNothing);

      await _sendCtrl(tester, LogicalKeyboardKey.digit1);
      expect(find.byType(TodayPage), findsOneWidget);
      expect(find.byType(TodoPoolPage), findsNothing);

      // 先离开今日页，避免「本来就在今日页」掩盖落点。
      await _sendCtrl(tester, LogicalKeyboardKey.digit7);
      expect(find.byType(CalendarPage), findsOneWidget);

      // B41 起 digit8 有绑定 ⇒ 落到习惯管理页。
      await _sendCtrl(tester, LogicalKeyboardKey.digit8);
      expect(
        find.byType(HabitManagerPage),
        findsOneWidget,
        reason: 'Ctrl+8 应切到习惯管理页',
      );
      expect(find.byType(CalendarPage), findsNothing);
      expect(find.byType(HabitsPage), findsNothing, reason: '不许落到旧的 habits 页');
      expect(tester.takeException(), isNull, reason: 'Ctrl+8 不许抛异常');

      await _flushTimers(tester);
    });
  });
}