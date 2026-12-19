// apps/desktop/test/calendar_page_test.dart
//
// 日历页是「进历史日 / 未来日」的唯一入口（M16-6 的另一半缺陷：月历组件
// 建好了却没有宿主页）。这里守住四件事：格子能切日且**留在本页**、翻月跨月
// 正确、「今天」只挪视图、未来日不被拦住（未来日只可预排 ≠ 不可进入）。
//
// B90 需求 3 改了口径：点格子不再退回上一页，而是把网格下方的「当日计划」
// 换成那天 —— 所以旧断言 `find.byType(CalendarPage) findsNothing` 反过来了。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/calendar_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/calendar_day_plan.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

const String _today = '2026-11-09';

/// 内存真库 + 真仓储 + 可切日的 ProviderContainer。
final class _Harness {
  _Harness._(this.container);

  final ProviderContainer container;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'calendar-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先登记关库、后登记销毁容器，
    // 实际顺序是「先 dispose 容器、再 db.close」。反过来会永久挂起。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container);
  }

  /// 挂宿主页，日历经 `Navigator.push` 进入。
  ///
  /// W3 装配后 [CalendarPage] 是内容体，能提供 `Material` 祖先与布局尺寸的
  /// 只有 [LedgerShell]，所以路由里塞的是「壳 + 日历内容体」。保留这层推入
  /// 而不是把页面当 `home`：真实路径就是这么进来的，且能把「点完格子有没有
  /// 偷偷 pop」测出来。
  Future<void> mount(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const LedgerShell(
                        content: CalendarPage(),
                        currentNavId: 'calendar',
                      ),
                    ),
                  ),
                  child: const Text('打开日历'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 等真库查询回来 + 等路由转场跑完。
///
/// 不能用 `pumpAndSettle`：日历页 loading 态是无限转圈的
/// `CircularProgressIndicator`，settle 会一直等下去。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅，否则容器销毁会挂住。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

/// 打开日历并等它查完当月摘要。
Future<void> _openCalendar(WidgetTester tester, _Harness harness) async {
  await harness.mount(tester);
  await tester.tap(find.text('打开日历'));
  await _settle(tester);
}

void main() {
  testWidgets('点格子切到那一天并留在本页：网格下方换成那天的计划', (tester) async {
    final harness = _Harness.create();
    await _openCalendar(tester, harness);

    expect(find.byType(CalendarPage), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('month-grid')), findsOneWidget);
    expect(find.byType(CalendarDayPlan), findsOneWidget);
    // 刚进来时列表跟的是选中日（= 今天）。
    expect(find.text('11 月 9 日的计划'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('day-2026-11-05')));
    await _settle(tester);

    // 选中日换了，但页面**没走**。
    expect(harness.container.read(selectedDateProvider), '2026-11-05');
    expect(find.byType(CalendarPage), findsOneWidget);
    // 列表标题跟着换成那一天 —— 这句是「列表真的换了」的硬证据。
    expect(find.text('11 月 5 日的计划'), findsOneWidget);
    expect(find.text('11 月 9 日的计划'), findsNothing);
    // 月历网格还在，而且列表在它**下方**（单列版式）。
    final Finder grid = find.byKey(const ValueKey<String>('month-grid'));
    expect(grid, findsOneWidget);
    expect(
      tester
          .getTopLeft(
            find.byKey(const ValueKey<String>('calendar-day-plan-title')),
          )
          .dy,
      greaterThanOrEqualTo(tester.getBottomLeft(grid).dy),
      reason: '当日计划列表必须排在月历网格下方',
    );

    await _flushTimers(tester);
  });

  testWidgets('右栏三个模块（本月 / 要补的 / 图例）已下线', (tester) async {
    final harness = _Harness.create();
    await _openCalendar(tester, harness);

    expect(
      find.byKey(const ValueKey<String>('calendar-side-rail')),
      findsNothing,
    );
    expect(find.text('本月'), findsNothing);
    expect(find.text('要补的'), findsNothing);
    expect(find.text('图例'), findsNothing);
    // 月视图自带的形状说明带（`calendar-legend`）不属于「图例」模块，保留。
    expect(find.byKey(const ValueKey<String>('calendar-legend')), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('翻月跨月且能翻回来', (tester) async {
    final harness = _Harness.create();
    await _openCalendar(tester, harness);

    // W3 装配后页头多了一处 mono 月份副标题，页内因此有两处同文案
    // ⇒ 断言要锚到真正权威的月历视图标题（`CalendarMonthView` 里那个），
    // 这样也顺带证明「翻月后格子所在月真的换了」。
    Finder month(String text) => find.descendant(
      of: find.byType(CalendarMonthView),
      matching: find.text(text),
    );

    expect(month('2026-11'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('calendar-next-month')));
    await _settle(tester);
    expect(month('2026-12'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('calendar-prev-month')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey<String>('calendar-prev-month')));
    await _settle(tester);
    expect(month('2026-10'), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('「今天」按钮把视图拉回当前月，且不改选中日', (tester) async {
    final harness = _Harness.create();
    await _openCalendar(tester, harness);

    Finder month(String text) => find.descendant(
      of: find.byType(CalendarMonthView),
      matching: find.text(text),
    );

    // 先翻走两个月，确认「今天」不是简单地把月份 -1。
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const ValueKey<String>('calendar-next-month')));
      await _settle(tester);
    }
    expect(month('2027-01'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('calendar-today-button')),
    );
    await _settle(tester);
    expect(month('2026-11'), findsOneWidget, reason: '「今天」回到 2026-11');
    // 只挪视图：选中日与路由都不动。
    expect(harness.container.read(selectedDateProvider), _today);
    expect(find.byType(CalendarPage), findsOneWidget);

    // 已在当前月时再点一次：幂等，不报错也不跳月。
    await tester.tap(
      find.byKey(const ValueKey<String>('calendar-today-button')),
    );
    await _settle(tester);
    expect(month('2026-11'), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('未来日也可进入：预排路径不被月历拦住', (tester) async {
    final harness = _Harness.create();
    await _openCalendar(tester, harness);

    // B97：中文态格内多一行农历 ⇒ 格高 +13/15/17px ⇒ 「11-20」那一格落到
    // 视口外了，tap 会落空（断言值与语义都不动，只是先把它滚进视口）。
    final Finder target = find.byKey(const ValueKey<String>('day-2026-11-20'));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await _settle(tester);

    expect(harness.container.read(selectedDateProvider), '2026-11-20');
    expect(find.byType(CalendarPage), findsOneWidget);
    expect(find.text('11 月 20 日的计划'), findsOneWidget);

    await _flushTimers(tester);
  });
}
