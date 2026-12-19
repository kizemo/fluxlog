// =============================================================================
// B41 · 习惯管理页（增 / 删 / 改 + 打卡 + 完成记录折线图 + 导航第 8 项 / Ctrl+8）
// =============================================================================
// 本文件是**新页** `HabitManagerPage` 的第一份测试，覆盖派工书 T10 十项：
//  1. 新增后出现在列表并落库；
//  2. 编辑改名称与频率当场生效；
//  3. 删除后列表不再出现，且是**软删**（库里仍有行、`deleted_at` 非空）；
//  4. 打卡后当天状态变已完成，断言落到**可观察状态**（勾选值 + 名称删除线）；
//  5. 频率成对校验被拦下且不崩（空次数 / 超上限 / 合法值放行）；
//  6. 「完成记录」有折线图，切 7 / 30 / 90 档后**坐标与数据点数都变**；
//  7. 导航第 8 项「习惯」存在且可点进习惯管理页；
//  8. `Ctrl+8` 落到习惯管理页；
//  9. 导航无 `01`–`08` 序号；
// 10. 底部「设置」= 齿轮 + 文字，齿轮左缘与导航文字左缘差 ≤ 1px。
//
// 口径分工：导航去序号 / 齿轮对齐的**渲染细节**已由 B1 的
// `b41_nav_no_number_test.dart` 锁住；本文件只在**壳内整机**再钉一遍
// 「点得进去」与 `Ctrl+8` 的落点，避免同一断言两处漂移。
//
// 判别性：任意一项写错都会真红 —— 断言读的是**仓储回读值**、`LedgerCheckbox.value`、
// `HabitCompletionChart` 的公开字段（`startDate` / `series`），不是「控件存在即通过」。
// =============================================================================
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/pages/habit_manager_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/habits/habit_completion_chart.dart';
import 'package:fluxlog/src/widgets/ledger_checkbox.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

/// 固定「今天」。折线图三档的横轴端点由此推出，改这个值必须同步改断言里的日期。
const String _today = '2026-11-09';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos, this.db);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b41-habit-manager-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos, db);
  }

  /// 直接落一条习惯（用于「已经存在」的起点，避免每条用例都先点新增）。
  Future<String> addHabit(
    String name, {
    HabitFrequencyUnit? unit,
    int? times,
  }) {
    return repos.habit.createHabit(
      name: name,
      frequencyUnit: unit,
      frequencyTimes: times,
      startDate: '2026-11-01',
    );
  }

  /// 挂习惯管理页本身。新页是壳**内容体**，需要主题（`context.tokens`）与
  /// `Material` 祖先 —— 但不需要 `LedgerShell`：本文件测的是页内行为。
  Future<void> mountPage(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: const Scaffold(body: HabitManagerPage()),
          ),
        ),
      ),
    );
  }

  /// 挂整机（含左导航与键条），用于「第 8 项可点进」与 `Ctrl+8`。
  Future<void> mountHost(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(const MaterialApp(home: ShellHost())),
      ),
    );
  }
}

/// 撑高测试面：壳层自带导航与键条，默认 800×600 会溢出。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来；刻意不用 `pumpAndSettle`（加载动画可能永不静止）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅，避免 tearDown 撞 pending timer。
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

Key _key(String value) => ValueKey<String>(value);

/// 行内名称文本。折线图图例同样渲染习惯名，全局 `find.text` 会命中两处。
Finder _rowName(String habitId, String name) => find.descendant(
  of: find.byKey(_key('habit-manager-row-$habitId')),
  matching: find.text(name),
);

/// 打开「新增」对话框（已 settle 到可输入状态）。
Future<void> _openAddDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(_key('habit-manager-add')));
  await tester.pump();
  await _settle(tester);
  expect(
    find.byKey(_key('habit-manager-name-field')),
    findsOneWidget,
    reason: '点「新增」必须弹出编辑对话框',
  );
}

void main() {
  group('B41 习惯管理页 · 增删改与打卡', () {
    testWidgets('新增：填名称保存后出现在列表并落库', (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountPage(tester);
      await _settle(tester);

      // 起点是空态，先钉住，否则「出现在列表」可能本来就在。
      expect(find.byKey(_key('habit-manager-empty')), findsOneWidget);

      await _openAddDialog(tester);
      await tester.enterText(
        find.byKey(_key('habit-manager-name-field')),
        '晨读',
      );
      await tester.pump();
      await tester.tap(find.byKey(_key('habit-manager-save')));
      await _settle(tester);

      final List<HabitData> rows = await harness.repos.habit.listActive();
      expect(rows, hasLength(1), reason: '保存后库里必须多一条在册习惯');
      expect(rows.single.name, '晨读');
      expect(rows.single.startDate, _today, reason: '新增的起始日就是「今天」');

      // 界面回显：行 key 用的是真 id，文案就是刚填的名字。
      expect(
        find.byKey(_key('habit-manager-row-${rows.single.id}')),
        findsOneWidget,
      );
      expect(_rowName(rows.single.id, '晨读'), findsOneWidget);
      expect(
        find.byKey(_key('habit-manager-empty')),
        findsNothing,
        reason: '有数据后空态必须消失',
      );

      await _flushTimers(tester);
    });

    testWidgets('编辑：名称与频率都就地改，当场生效', (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      final String habitId = await harness.addHabit('晨读');
      await harness.mountPage(tester);
      await _settle(tester);

      expect(_rowName(habitId, '晨读'), findsOneWidget);
      // B42 第 1 组：铅笔按钮已去掉，名称本身就是编辑入口。
      expect(
        find.byKey(_key('habit-manager-edit-$habitId')),
        findsNothing,
        reason: '不得再出现铅笔编辑按钮',
      );

      // ① 名称就地改：点名称 → 原地展开输入框 → 回车提交。
      await tester.tap(find.byKey(_key('habit-manager-name-$habitId')));
      await tester.pump();
      await _settle(tester);
      expect(
        find.byKey(_key('habit-manager-name-edit-$habitId')),
        findsOneWidget,
        reason: '点名称必须在原地展开输入框',
      );
      await tester.enterText(
        find.byKey(_key('habit-manager-name-edit-$habitId')),
        '夜读',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);

      final List<HabitData> afterName = await harness.repos.habit.listActive();
      expect(afterName, hasLength(1), reason: '就地编辑不许新增第二条');
      expect(afterName.single.id, habitId, reason: '必须改原来那一行');
      expect(afterName.single.name, '夜读');
      expect(_rowName(habitId, '晨读'), findsNothing);
      expect(_rowName(habitId, '夜读'), findsOneWidget);

      // ② 频率就地改：点频率签 → 选「每周」+ 次数 3 → 保存。
      await tester.tap(find.byKey(_key('habit-manager-freq-$habitId')));
      await tester.pump();
      await _settle(tester);
      await tester.tap(
        find.byKey(_key('habit-manager-freq-unit-week-$habitId')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(_key('habit-manager-freq-times-$habitId')),
        '3',
      );
      await tester.pump();
      await tester.tap(find.byKey(_key('habit-manager-freq-save-$habitId')));
      await _settle(tester);

      final List<HabitData> rows = await harness.repos.habit.listActive();
      expect(rows, hasLength(1));
      expect(rows.single.id, habitId);
      expect(rows.single.frequencyUnit, HabitFrequencyUnit.week.code);
      expect(rows.single.frequencyTimes, 3);

      // 频率签回显 `3次 每周`：中文单位随 l10n 走，只钉语言无关的 `3次`。
      expect(find.textContaining('3次'), findsOneWidget);

      await _flushTimers(tester);
    });

    testWidgets('删除：列表不再出现，但库中留墓碑（软删不物理删）', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      final String habitId = await harness.addHabit('晨读');
      await harness.mountPage(tester);
      await _settle(tester);

      expect(find.byKey(_key('habit-manager-row-$habitId')), findsOneWidget);

      await tester.tap(find.byKey(_key('habit-manager-delete-$habitId')));
      await tester.pump();
      await _settle(tester);
      // 先确认「取消」是真的取消（不然下面一条可能只是对话框没开）。
      expect(find.byKey(_key('habit-manager-delete-cancel')), findsOneWidget);
      await tester.tap(find.byKey(_key('habit-manager-delete-cancel')));
      await tester.pump();
      await _settle(tester);
      expect(find.byKey(_key('habit-manager-row-$habitId')), findsOneWidget);
      expect(await harness.repos.habit.listActive(), hasLength(1));

      await tester.tap(find.byKey(_key('habit-manager-delete-$habitId')));
      await tester.pump();
      await _settle(tester);
      await tester.tap(find.byKey(_key('habit-manager-delete-confirm')));
      await _settle(tester);

      // 1) 在册清单里没了。
      expect(await harness.repos.habit.listActive(), isEmpty);
      expect(find.byKey(_key('habit-manager-row-$habitId')), findsNothing);
      expect(
        find.byKey(_key('habit-manager-empty')),
        findsOneWidget,
        reason: '删空后回到空态',
      );

      // 2) 判别性：库里那一行还在，只是 `deleted_at` 有值（R4 不删数据）。
      // 类型交给推断：`core_domain` 与 `core_db` 都有 `Habit`，显式写会歧义。
      final stored = await harness.db.select(harness.db.habit).get();
      expect(stored, hasLength(1), reason: '软删不许物理删除行');
      expect(stored.single.id, habitId);
      expect(stored.single.deletedAt, isNotNull, reason: '删除必须写墓碑');

      await _flushTimers(tester);
    });

    testWidgets('打卡：每点一次累加 1，撤销回到 0（不再用勾选框）', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      final String habitId = await harness.addHabit('晨读');
      await harness.mountPage(tester);
      await _settle(tester);

      // B42/C5：打卡不是勾选框，任何 `Checkbox` 都不许出现在这一行。
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(LedgerCheckbox), findsNothing);

      final Finder check = find.byKey(_key('habit-manager-checkin-$habitId'));
      expect(check, findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(_key('habit-manager-progress-$habitId')))
            .data,
        '0/1 日',
      );
      expect(await harness.repos.habit.findCheckin(habitId, _today), isNull);

      // ① 点一次 = +1（不是「置为已完成」的布尔切换）。
      await tester.tap(check);
      await _settle(tester);
      expect(
        await harness.repos.habit.checkinCount(habitId: habitId, date: _today),
        1,
      );
      expect(
        tester
            .widget<Text>(find.byKey(_key('habit-manager-progress-$habitId')))
            .data,
        '1/1 日',
      );
      final HabitCheckinData? done = await harness.repos.habit.findCheckin(
        habitId,
        _today,
      );
      expect(done, isNotNull);
      expect(done!.status, CheckinStatus.done.code);

      // ② 点撤销 = -1，回落到未打卡（0 值仍在库里，语义由 count 表达）。
      await tester.tap(
        find.byKey(_key('habit-manager-checkin-undo-$habitId')),
      );
      await _settle(tester);
      expect(
        await harness.repos.habit.checkinCount(habitId: habitId, date: _today),
        0,
      );
      expect(
        tester
            .widget<Text>(find.byKey(_key('habit-manager-progress-$habitId')))
            .data,
        '0/1 日',
      );

      await _flushTimers(tester);
    });

    testWidgets('频率成对校验：空次数 / 超上限被拦下且不崩，合法值放行', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountPage(tester);
      await _settle(tester);

      await _openAddDialog(tester);
      await tester.enterText(
        find.byKey(_key('habit-manager-name-field')),
        '晨跑',
      );
      await tester.tap(find.byKey(_key('habit-manager-unit-day')));
      await tester.pump();

      // ① 选了单位却不填次数 ⇒ 拦下，对话框不关。
      await tester.tap(find.byKey(_key('habit-manager-save')));
      await tester.pump();
      expect(find.byKey(_key('habit-manager-form-error')), findsOneWidget);
      expect(
        find.byKey(_key('habit-manager-save')),
        findsOneWidget,
        reason: '校验失败时对话框必须仍然开着',
      );

      // ② 日频上限 24，25 越界 ⇒ 仍拦下。
      await tester.enterText(
        find.byKey(_key('habit-manager-times-field')),
        '25',
      );
      await tester.pump();
      await tester.tap(find.byKey(_key('habit-manager-save')));
      await tester.pump();
      expect(find.byKey(_key('habit-manager-form-error')), findsOneWidget);
      expect(await harness.repos.habit.listActive(), isEmpty);

      // ③ 改成合法值 8 ⇒ 放行并落库（成对字段一起写）。
      await tester.enterText(
        find.byKey(_key('habit-manager-times-field')),
        '8',
      );
      await tester.pump();
      await tester.tap(find.byKey(_key('habit-manager-save')));
      await _settle(tester);

      final List<HabitData> rows = await harness.repos.habit.listActive();
      expect(rows, hasLength(1));
      expect(rows.single.frequencyUnit, HabitFrequencyUnit.day.code);
      expect(rows.single.frequencyTimes, 8);
      expect(
        tester.takeException(),
        isNull,
        reason: '校验路径不许抛异常到框架',
      );

      await _flushTimers(tester);
    });
  });

  group('B41 完成记录折线图', () {
    testWidgets('有图例与折线；切 7 / 30 / 90 档后坐标与点数都变', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      // B105：启用日期**必须显式**落 `settings` KV。不落的话，启用日期会退化成
      // 「库里的最早内容日」= 本夹具唯一那条打卡日（= 今天 `2026-11-09`），
      // 于是统计区间被夹成 1 天 ⇒ 7 / 30 / 90 三档的横轴起点与点数全变。
      // 显式落一个**早于区间起点**的值（本夹具 90 天档起点是 `2026-08-12`，
      // 早于它 ⇒ 三档都回到「不夹」口径），本用例的判别力（切档后坐标与点数
      // 都变）保持不变。
      await harness.repos.settings.set(settingsKeyEnableDate, '2026-01-01');
      final String habitId = await harness.addHabit('晨读');
      await harness.repos.habit.upsertCheckin(habitId: habitId, date: _today);
      await harness.mountPage(tester);
      await _settle(tester);

      HabitCompletionChart chart() => tester.widget<HabitCompletionChart>(
            find.byType(HabitCompletionChart),
          );

      expect(find.byKey(_key('habit-chart')), findsOneWidget);
      expect(find.byKey(_key('habit-chart-empty')), findsNothing);
      expect(find.byKey(_key('habit-chart-legend')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(_key('habit-chart-legend')),
          matching: find.text('晨读'),
        ),
        findsOneWidget,
        reason: '图例必须列出每个习惯',
      );

      // 默认 30 天档：横轴左端 = 今天 - 29 天。
      expect(chart().startDate, '2026-10-11');
      expect(chart().endDate, _today);
      expect(chart().series, hasLength(1));
      // B42：桶宽逐习惯决。本习惯无频次 ⇒ 退化为「日」口径 ⇒ 一天一个点。
      expect(chart().series.single.bucketDays, 1);
      expect(chart().series.single.weekly, isFalse);
      expect(chart().series.single.values, hasLength(30));
      expect(chart().series.single.positions, hasLength(30));
      expect(
        chart().series.single.values.last,
        1,
        reason: '今天的打卡必须算进最后一个桶',
      );
      expect(
        chart().series.single.met.last,
        isTrue,
        reason: '日目标 1 次、当天 1 次 ⇒ 达标',
      );

      // 7 天档：逐日切 ⇒ 7 个点，左端回收。
      await tester.tap(find.byKey(_key('habit-chart-range-7')));
      await _settle(tester);
      expect(chart().startDate, '2026-11-03');
      expect(chart().series.single.values, hasLength(7));

      // 90 天档：仍是日桶 ⇒ 90 个点，左端再往前。
      await tester.tap(find.byKey(_key('habit-chart-range-90')));
      await _settle(tester);
      expect(chart().startDate, '2026-08-12');
      expect(chart().series.single.values, hasLength(90));

      // 切档真的换了数据源（不是只换标签）。
      expect(chart().series.single.values.last, 1);

      await _flushTimers(tester);
    });
  });

  group('B41 导航第 8 项与 Ctrl+8', () {
    testWidgets('导航第 8 项「习惯」存在，点得进习惯管理页', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      // B76：同步并入设置页后，左栏回到 9 项（B42 的 9 项 + B41 的习惯，
      // B69 曾加到 10 项的「同步」已撤下）。
      expect(kShellNavItems, hasLength(9), reason: 'B42 起导航 9 项；B76 起「同步」并入设置');
      // 今日页自带「习惯」小节，全局 `find.text` 会命中多处 ⇒ 限定在导航条内。
      final Finder navHabit = find.descendant(
        of: find.byType(NavRail),
        matching: find.text('习惯'),
      );
      expect(navHabit, findsOneWidget);

      await tester.tap(navHabit);
      await _settle(tester);

      expect(find.byType(HabitManagerPage), findsOneWidget);
      expect(
        find.byKey(_key('habit-manager-page')),
        findsOneWidget,
        reason: '点「习惯」必须落到新页（不是旧 HabitsPage）',
      );

      await _flushTimers(tester);
    });

    testWidgets('Ctrl+8 落到习惯管理页且不抛异常', (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      _shellFocusNode(tester).requestFocus();
      await tester.pump();

      // 先离开今日页，避免「本来就在」掩盖落点。
      await _sendCtrl(tester, LogicalKeyboardKey.digit7);
      expect(find.byType(HabitManagerPage), findsNothing);

      await _sendCtrl(tester, LogicalKeyboardKey.digit8);
      expect(find.byType(HabitManagerPage), findsOneWidget);
      expect(
        find.byKey(_key('habit-manager-page')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull, reason: 'Ctrl+8 不许抛异常');

      await _flushTimers(tester);
    });

    testWidgets('导航行不渲染 01–10 序号，10 项文案齐全', (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      for (var i = 1; i <= 9; i++) {
        final String index = i.toString().padLeft(2, '0');
        expect(
          find.descendant(
            of: find.byType(NavRail),
            matching: find.text(index),
          ),
          findsNothing,
          reason: '导航不应再出现序号 $index',
        );
      }
      // 结构性兜底：导航栏内不得有任何纯 1–2 位数字文本。
      expect(
        find.descendant(
          of: find.byType(NavRail),
          matching: find.textContaining(RegExp(r'^\d{1,2}$')),
        ),
        findsNothing,
      );
      for (final ShellNavItem item in kShellNavItems) {
        expect(
          find.descendant(
            of: find.byType(NavRail),
            matching: find.text(item.label),
          ),
          findsOneWidget,
          reason: '缺少导航项「${item.label}」',
        );
      }

      await _flushTimers(tester);
    });

    testWidgets('底部「设置」= 齿轮 + 文字，且图标左缘差 ≤ 1px', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await harness.mountHost(tester);
      await _settle(tester);

      final Finder gear = find.descendant(
        of: find.byType(NavRail),
        matching: find.byIcon(Icons.settings),
      );
      final Finder settingsText = find.descendant(
        of: find.byType(NavRail),
        matching: find.text('设置'),
      );
      expect(gear, findsOneWidget, reason: '设置入口必须是 Material 齿轮图标');
      expect(settingsText, findsOneWidget, reason: '齿轮旁必须有「设置」文字');

      final double iconLeft = tester.getRect(gear).left;
      // B42：导航项自带左侧图标 ⇒ 对齐基准从「文字左缘」改成「图标左缘」。
      for (final ShellNavItem item in kShellNavItems) {
        final Finder label = find.descendant(
          of: find.byType(NavRail),
          matching: find.text(item.label),
        );
        final Finder navIcon = find
            .descendant(
              of: find.ancestor(of: label, matching: find.byType(Row)).first,
              matching: find.byType(Icon),
            )
            .first;
        final double navIconLeft = tester.getRect(navIcon).left;
        expect(
          (iconLeft - navIconLeft).abs(),
          lessThanOrEqualTo(1),
          reason: '齿轮左缘（$iconLeft）必须与导航项「${item.label}」'
              '图标左缘（$navIconLeft）对齐',
        );
      }

      await _flushTimers(tester);
    });
  });
}