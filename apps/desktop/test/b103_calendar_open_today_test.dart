// apps/desktop/test/b103_calendar_open_today_test.dart
//
// B103（D2 日历编辑闭环）：日历页「在今日页打开这一天」动作位。
//
// B90 之后日历页只**看**不改：点哪天的格子，网格下方的「当日计划」列表就地
// 换成那天的条目，但页面留在原地，用户想改还得自己再挪到今日页、还得自己
// 把日期挪回去。B103 在当日列表区补一个动作位，把「看」接上「改」：
// 点它 ⇒ 壳层切到今日页；今日页的日期态是全局 provider，所以那边显示的
// 仍然是**这一天**，那天的条目照常能编辑。
//
// 本文件守计划 §4 的七条判据里能落到 widget 层的六条：
//   判据 1：当日列表区**恰好一个**动作位（key = `calendar-day-plan-open-today`）；
//   判据 2：点它之后壳层页签 == `today`，且 `selectedDateProvider` 仍是被点那天；
//   判据 3：今日页在**选中日**渲染那天的方格时间轴，既有交互零回退
//            （行级 Enter 仍能开详情窗、标题域仍可改）；
//   判据 4：既有 `Ctrl+T`（GoToday）仍能把日期拉回今天；
//   判据 5：英文态有英文文案、无中文残留、不溢出；
//   判据 6：没点动作位时行为与 B101 基线一致（仍留在日历页）。
//   （判据 7「既有全部用例零回退」由控制器亲跑全量 `flutter test` 负责。）
//
// 断言一律断**字面量**与**真实 key**，不用 `find.text(t.xxx)`（同义反复）。
// 数据一律走真仓储（`FluxLogRepositories.planItem`），不打桩：这一层的口径
// 就是「库里那天的行」，桩掉仓储等于没测。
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
import 'package:fluxlog/src/pages/today_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

import 'l10n_harness.dart';

/// 壳层认定的「今天」。
const String _today = '2026-11-09';

/// 本批的动作目标日（选中日 = 点的那天）。
const String _day = '2026-11-05';

/// 动作位的 key（判据 1 写死的那一个）。
const String _openTodayKey = 'calendar-day-plan-open-today';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create({AppLanguage language = AppLanguage.zh}) {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b103-open-today-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        // 语言注入点：壳层自己的 `L10nScope` 读偏好（`app.dart` 的 `_buildApp`
        // 按 `prefs.language` 建 scope），外层 `l10nScope` 只对壳**外**的控件
        // 有效 ⇒ 英文态必须钉偏好，否则壳内全是中文。
        currentPreferencesProvider.overrideWithValue(
          AppPreferences.defaults.copyWith(language: language),
        ),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。反过来会挂住。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 挂完整壳宿主（导航、页签、快捷键都在壳里）。
  ///
  /// 语言两处都要给：`ShellHost` **自己不建** `L10nScope`（那是 `FluxLogApp`
  /// 的活），壳里的页面读的是外层 scope；而 `TodayPage` 走 provider
  /// （`appLocalizationsProvider`）读偏好。两边必须同语言，否则同一屏里
  /// 中文英文混排。
  Future<void> mountHost(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.zh,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(home: ShellHost()),
          language: language,
        ),
      ),
    );
    await _settle(tester);
  }

  /// 种一条**已排期**条目（入方格时间轴），返回行 id。
  Future<String> seedScheduled(String date, String title, int start) {
    return repos.planItem.createScheduled(
      date: date,
      title: title,
      plannedStart: start,
      plannedEnd: start + 30,
    );
  }

  /// 种一条**未排期**条目（落未排期带），返回行 id。
  Future<String> seedUnscheduled(String date, String title) {
    return repos.planItem.create(date: date, title: title);
  }
}

/// 撑高测试面：日历页与今日页都比默认视口高。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来（禁用 `pumpAndSettle`：日历页与今日页有无限转圈，settle 会挂）。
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

/// 动作位（判据 1 写死的那个 key）。
Finder _openTodayButton() => find.byKey(const ValueKey<String>(_openTodayKey));

/// 壳层当前页签（`NavRail.currentId` 是公开字段；宽窄两种布局都挂 `shell-nav`）。
String _shellNavId(WidgetTester tester) {
  return tester
      .widget<NavRail>(find.byKey(const ValueKey<String>('shell-nav')))
      .currentId!;
}

/// 切到日历页（壳层 `Ctrl+7`）。
Future<void> _openCalendar(WidgetTester tester) async {
  _shellFocusNode(tester).requestFocus();
  await tester.pump();
  await _sendCtrl(tester, LogicalKeyboardKey.digit7);
  expect(find.byType(CalendarPage), findsOneWidget);
}

/// 点日历格（点完仍留在日历页，只写选中日）。
Future<void> _pickDay(WidgetTester tester, String date) async {
  final Finder cell = find.byKey(ValueKey<String>('day-$date'));
  expect(cell, findsOneWidget, reason: '月历网格里必须有 $date 这一格');
  await tester.ensureVisible(cell);
  await tester.pump();
  await tester.tap(cell);
  await _settle(tester);
}

/// 滚进视口再点动作位（禁用 `pumpAndSettle`：日历页有无限转圈）。
Future<void> _tapOpenToday(WidgetTester tester) async {
  final Finder target = _openTodayButton();
  expect(target, findsOneWidget, reason: '动作位必须恰好一个');
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

/// 计划行的行级焦点节点（`ValueKey('plan-row-focus-<id>')`）。
FocusNode _rowNode(WidgetTester tester, String itemId) {
  final Focus focus = tester.widget<Focus>(
    find.byKey(ValueKey<String>('plan-row-focus-$itemId')),
  );
  return focus.focusNode!;
}

/// 把焦点放到计划行上，并自证真的落上去了（否则按键会打到别处，断言失去意义）。
Future<void> _focusRow(WidgetTester tester, String itemId) async {
  final FocusNode row = _rowNode(tester, itemId);
  row.requestFocus();
  await tester.pump();
  expect(FocusManager.instance.primaryFocus, row, reason: '焦点必须真的在行上');
}

/// 滚进视口再点一个对话框按钮（详情窗是滚动容器，按钮可能落在视口外）。
Future<void> _tapDialogButton(WidgetTester tester, String key) async {
  final Finder target = find.byKey(ValueKey<String>(key));
  expect(target, findsOneWidget, reason: '详情窗里必须有 $key');
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

void main() {
  testWidgets(
    '判据 1-3：动作位恰好一个；点它 ⇒ 壳层切今日页且日期仍是那一天，今日页渲染那天的方格时间轴与既有条目',
    (tester) async {
      _useTallSurface(tester);
      final harness = _Harness.create();

      final String scheduled = await harness.seedScheduled(_day, '站会', 540);
      final String unscheduled = await harness.seedUnscheduled(_day, '写周报');
      final String todayItem = await harness.seedScheduled(_today, '今天的会', 600);

      await harness.mountHost(tester);
      await _openCalendar(tester);

      // 判据 1：当日列表区恰好一个动作位。
      expect(_openTodayButton(), findsOneWidget);
      expect(find.text('在日志页打开这一天'), findsOneWidget);

      // 先点格：选中日切到 11 月 5 日。
      await _pickDay(tester, _day);
      expect(harness.container.read(selectedDateProvider), _day);

      // 再点动作位。
      await _tapOpenToday(tester);

      // 判据 2：壳层页签 == today，日期态仍是被点的那天。
      expect(_shellNavId(tester), ShellHost.kTodayNavId);
      expect(harness.container.read(selectedDateProvider), _day);
      expect(find.byType(TodayPage), findsOneWidget);
      expect(find.byType(CalendarPage), findsNothing);

      // 判据 3：今日页渲染的是**那一天**的方格时间轴。
      expect(find.byKey(const ValueKey<String>('day-grid')), findsOneWidget);
      expect(
        find.byKey(ValueKey<String>('day-grid-entry-$scheduled')),
        findsOneWidget,
        reason: '那天的已排期条目必须入格',
      );
      expect(
        find.byKey(ValueKey<String>('day-grid-entry-$todayItem')),
        findsNothing,
        reason: '方格里不该出现「今天」那天的条目 —— 渲染的必须是选中日',
      );
      expect(
        find.byKey(ValueKey<String>('day-grid-entry-$unscheduled')),
        findsNothing,
        reason: '未排期条目不入格（它在未排期带）',
      );
      // 未排期条目落在未排期带（那里以 `Text` 渲染标题）。
      expect(find.text('写周报'), findsOneWidget);

      await _flushTimers(tester);
    },
  );

  testWidgets('判据 3：落到今日页后那一天的条目照常可编辑（行级 Enter 开详情窗，标题域可改）', (
    tester,
  ) async {
    _useTallSurface(tester);
    final harness = _Harness.create();

    final String scheduled = await harness.seedScheduled(_day, '站会', 540);
    await harness.mountHost(tester);
    await _openCalendar(tester);
    await _pickDay(tester, _day);
    await _tapOpenToday(tester);

    expect(find.byType(TodayPage), findsOneWidget);
    expect(
      find.byKey(ValueKey<String>('day-grid-entry-$scheduled')),
      findsOneWidget,
    );

    // 行级焦点 + Enter ⇒ 任务详情窗（既有交互，零回退）。
    await _focusRow(tester, scheduled);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);

    expect(
      find.byKey(const ValueKey<String>('plan-detail-title')),
      findsOneWidget,
      reason: '行级 Enter 必须打开任务详情窗',
    );
    final TextField titleField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('plan-detail-title')),
    );
    expect(
      titleField.controller!.text,
      '站会',
      reason: '详情窗改的必须是那一天那一条的标题',
    );

    // 真能改：往标题域里打字，标题内容必须跟着变（只读字段打字是进不去的）。
    await tester.enterText(
      find.byKey(const ValueKey<String>('plan-detail-title')),
      '改过的标题',
    );
    await tester.pump();
    final TextField edited = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('plan-detail-title')),
    );
    expect(edited.controller!.text, '改过的标题', reason: '标题域必须可输入');

    // 存下去：落库后库里的标题必须就是改过的那一条 —— 「可编辑」不等于
    // 「能看见一个输入框」。
    await _tapDialogButton(tester, 'plan-detail-save');
    final List<PlanItemData> rows =
        await harness.repos.planItem.listByDate(_day);
    final PlanItemData row =
        rows.firstWhere((PlanItemData item) => item.id == scheduled);
    expect(row.title, '改过的标题', reason: '改完必须落库');

    await _flushTimers(tester);
  });

  testWidgets('判据 4：落到那天的今日页后，Ctrl+T 仍能把日期拉回今天', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();

    final String scheduled = await harness.seedScheduled(_day, '站会', 540);
    final String todayItem = await harness.seedScheduled(_today, '今天的会', 600);
    await harness.mountHost(tester);
    await _openCalendar(tester);
    await _pickDay(tester, _day);
    await _tapOpenToday(tester);

    expect(harness.container.read(selectedDateProvider), _day);

    // `Ctrl+T` 的 Shortcuts 在 TodayPage 内部 ⇒ 焦点必须在今日页子树内才收得到。
    await _focusRow(tester, scheduled);
    await _sendCtrl(tester, LogicalKeyboardKey.keyT);

    expect(
      harness.container.read(selectedDateProvider),
      _today,
      reason: 'Ctrl+T 必须把日期拉回今天',
    );
    expect(
      find.byKey(ValueKey<String>('day-grid-entry-$todayItem')),
      findsOneWidget,
      reason: '拉回今天后，今天那条条目才该入格',
    );

    await _flushTimers(tester);
  });

  testWidgets('判据 5：英文态动作位是英文文案，中文一处不残留，也不溢出', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create(language: AppLanguage.en);

    await harness.mountHost(tester, language: AppLanguage.en);
    await _openCalendar(tester);

    expect(_openTodayButton(), findsOneWidget);
    expect(find.text('Open this day in Journal'), findsOneWidget);
    // 阴性对照：中文文案一处都不该在。
    expect(find.text('在日志页打开这一天'), findsNothing);
    expect(
      tester.takeException(),
      isNull,
      reason: '英文态不许抛异常（RenderFlex 溢出也是异常）',
    );

    await _flushTimers(tester);
  });

  testWidgets('判据 6：没点动作位时行为与 B101 基线一致 —— 仍留在日历页，只写选中日', (
    tester,
  ) async {
    _useTallSurface(tester);
    final harness = _Harness.create();

    await harness.mountHost(tester);
    await _openCalendar(tester);
    await _pickDay(tester, _day);

    // 页面没走，页签还是日历。
    expect(find.byType(CalendarPage), findsOneWidget);
    expect(find.byType(TodayPage), findsNothing);
    expect(_shellNavId(tester), 'calendar');
    expect(harness.container.read(selectedDateProvider), _day);
    expect(find.text('11 月 5 日的计划'), findsOneWidget);
    // 动作位还在（只是没点）。
    expect(_openTodayButton(), findsOneWidget);

    await _flushTimers(tester);
  });
}
