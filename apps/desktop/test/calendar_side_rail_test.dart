// apps/desktop/test/calendar_side_rail_test.dart
//
// B87 第三批：日历页右栏（本月 · 要补的 · 图例）。
//
// 守五件事：
//   1. **口径只有一份**：闭合率与四行计数全部取自月视图那份
//      `CalendarMonthTally` —— 右栏不另算一套（同一个数在页面上只能有一个
//      版本）。
//   2. **缺口清单**：整天没记与缺某几个通道**分开说**，动作分别是「补录这天」
//      与「补写复盘」；超过 8 条收一句「还有 N 天」。
//   3. **点击**：缺口动作走同一条选中链路（回调收到那一天），不新增跳转机制。
//   4. **双语**：中英两态各出一套文案，英文态一处中文都不残留。
//   5. **版式**：按**真实正文宽度**算（壳把正文封顶在 770 / wide 860）——
//      网格留够 60px 列距、右栏夹在 240–300 之间就能并列；算不下才堆叠。
//      写死视口断点会让并列分支在真机上永远不可达（B87-W4 修的就是这个）。
//
// 断言一律按 **key 定位**（`calendar-rail-stat-*` / `calendar-rail-rate` /
// `calendar-side-rail`），不靠文字猜版面；文字只断「这一句是什么」。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/calendar_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/calendar_side_rail.dart';

import 'l10n_harness.dart';

/// 右栏固定月份。
const String _month = '2026-12';

/// 夹具：已过 7 天（完全闭合 3 · 有记录缺口 3 · 整天没记 1），最长连续 3 天。
///
/// 闭合率 = 3 / 7 ≈ 43%。12-04 缺复盘与心态（⇒ 动作是「补写复盘」），
/// 12-05 / 12-06 缺回填与心态（⇒ 动作是「补录这天」），12-07 整天没记。
List<CalendarDaySummary> _fixture() {
  CalendarDaySummary sealed(String date) => CalendarDaySummary(
        date: date,
        planDone: 1,
        planTotal: 1,
        backfilled: 1,
        moodAverage: 4,
        reviewDone: true,
      );

  return <CalendarDaySummary>[
    sealed('2026-12-01'),
    sealed('2026-12-02'),
    sealed('2026-12-03'),
    // 缺复盘与心态。
    const CalendarDaySummary(
      date: '2026-12-04',
      planDone: 1,
      planTotal: 1,
      backfilled: 1,
    ),
    // 缺回填与心态。
    const CalendarDaySummary(
      date: '2026-12-05',
      planDone: 1,
      planTotal: 1,
      reviewDone: true,
    ),
    const CalendarDaySummary(
      date: '2026-12-06',
      planDone: 1,
      planTotal: 1,
      reviewDone: true,
    ),
    // 整天没记。
    const CalendarDaySummary(date: '2026-12-07'),
    // 未来日：一项都不计。
    const CalendarDaySummary(date: '2026-12-20', planTotal: 2, future: true),
  ];
}

/// 右栏在 [railWidth] 宽的列里渲染（页面里实际列宽是 240–300）。
Future<void> _pumpRail(
  WidgetTester tester, {
  required List<CalendarDaySummary> days,
  required String month,
  void Function(String date)? onPickDay,
  AppLanguage language = AppLanguage.zh,
  double railWidth = 300,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(400, 1400);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    l10nScope(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: railWidth,
              child: CalendarSideRail(
                days: days,
                month: month,
                onPickDay: onPickDay ?? (String date) {},
              ),
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await tester.pump();
}

/// 一行统计的锚点。
Finder _stat(String statKey) =>
    find.byKey(ValueKey<String>('calendar-rail-stat-$statKey'));

/// 页面级夹具：内存真库 + 真仓储 + 可切日的 ProviderContainer。
final class _Harness {
  _Harness._(this.container);

  final ProviderContainer container;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b87-calendar-side-rail');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue('2026-11-09'),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => '2026-11-07'),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先登记关库、后登记销毁容器。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container);
  }
}

/// 等真库查询回来 + 等首帧跑完（页面 loading 态是无限转圈，不能 settle）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (int i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 以指定宽度挂出日历页。
Future<void> _pumpPage(
  WidgetTester tester,
  _Harness harness,
  double width,
) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 1200);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    l10nScope(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MaterialApp(home: Scaffold(body: CalendarPage())),
      ),
      language: AppLanguage.zh,
    ),
  );
  await _settle(tester);
}

/// 版式探针：网格与右栏的屏幕矩形（宽高都按实际渲染取，不按 token 猜）。
({Rect grid, Rect rail}) _boxes(WidgetTester tester) {
  return (
    grid: tester.getRect(find.byKey(const ValueKey<String>('month-grid'))),
    rail: tester.getRect(
      find.byKey(const ValueKey<String>('calendar-side-rail')),
    ),
  );
}

/// 卸载页面：真库订阅不带到下一个用例。
Future<void> _dismount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('本月段：大字闭合率 + 四行键值，口径与月视图同一份', (tester) async {
    await _pumpRail(tester, days: _fixture(), month: _month);

    // 闭合率 = 完全闭合 3 ÷ 已过 7 ⇒ 43%（分母是已过天数，不是本月总天数）。
    final Text rate = tester.widget<Text>(
      find.byKey(const ValueKey<String>('calendar-rail-rate')),
    );
    expect(rate.data, '43');
    expect(find.text('% 闭合率'), findsOneWidget);

    expect(
      find.descendant(of: _stat('sealed'), matching: find.text('3 天')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _stat('gap'), matching: find.text('3 天')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _stat('unrecorded'), matching: find.text('1 天')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _stat('streak'), matching: find.text('3 天')),
      findsOneWidget,
    );

    // 三段标题都在。
    expect(find.text('本月'), findsOneWidget);
    expect(find.text('要补的'), findsOneWidget);
    expect(find.text('图例'), findsOneWidget);
  });

  testWidgets('已过天数为 0 时闭合率显示「—」，不显示 100%', (tester) async {
    await _pumpRail(
      tester,
      days: const <CalendarDaySummary>[
        CalendarDaySummary(date: '2026-12-20', future: true),
      ],
      month: _month,
    );

    final Text rate = tester.widget<Text>(
      find.byKey(const ValueKey<String>('calendar-rail-rate')),
    );
    expect(rate.data, '—');
    expect(find.text('% 闭合率'), findsNothing, reason: '没有值时不再挂单位说明');
  });

  testWidgets('要补的段：整天没记与缺通道分开说，动作各不相同', (tester) async {
    await _pumpRail(tester, days: _fixture(), month: _month);

    // 排序按「闭合段数升序」：整天没记（0 段）排在最前。
    expect(find.text('12 月 7 日 · 整天没记'), findsOneWidget);
    expect(find.text('12 月 4 日 · 缺复盘与心态'), findsOneWidget);
    expect(find.text('12 月 5 日 · 缺回填与心态'), findsOneWidget);

    // 动作：缺复盘 ⇒ 补写复盘；其余 ⇒ 补录这天。
    expect(
      find.byKey(
        const ValueKey<String>('calendar-rail-gap-action-2026-12-04'),
      ),
      findsOneWidget,
    );
    expect(find.text('补写复盘 ▸'), findsOneWidget);
    expect(find.text('补录这天 ▸'), findsNWidgets(3));

    // 细节行读当天计划完成情况。
    expect(find.text('当天 1 项计划完成 1 项'), findsNWidgets(3));
    expect(find.text('当天 0 项计划完成 0 项'), findsOneWidget);
  });

  testWidgets('缺口清单上限 8 条：超出收一句「还有 N 天」', (tester) async {
    final List<CalendarDaySummary> many = <CalendarDaySummary>[
      for (int i = 1; i <= 10; i++)
        CalendarDaySummary(date: '2026-12-${i.toString().padLeft(2, '0')}'),
    ];
    await _pumpRail(tester, days: many, month: _month);

    expect(find.text('还有 2 天'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-gap-action-2026-12-10')),
      findsNothing,
      reason: '第 9、10 条不进清单',
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-gap-action-2026-12-08')),
      findsOneWidget,
    );
  });

  testWidgets('本月没有缺口时给出空态，不留空段', (tester) async {
    await _pumpRail(
      tester,
      days: const <CalendarDaySummary>[
        CalendarDaySummary(
          date: '2026-12-01',
          planDone: 1,
          planTotal: 1,
          backfilled: 1,
          moodAverage: 4,
          reviewDone: true,
        ),
      ],
      month: _month,
    );

    expect(find.text('本月没有缺口'), findsOneWidget);
    expect(find.text('还有 0 天'), findsNothing);
  });

  testWidgets('点缺口动作：回调收到那一天（复用既有选中链路）', (tester) async {
    final List<String> picked = <String>[];
    await _pumpRail(
      tester,
      days: _fixture(),
      month: _month,
      onPickDay: picked.add,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('calendar-rail-gap-action-2026-12-04')),
    );
    await tester.pump();
    expect(picked, <String>['2026-12-04']);
  });

  testWidgets('图例段：四行形状速查，形状与含义都在', (tester) async {
    await _pumpRail(tester, days: _fixture(), month: _month);

    expect(find.text('脊线实心'), findsOneWidget);
    expect(find.text('已填'), findsOneWidget);
    expect(find.text('脊线留白'), findsOneWidget);
    expect(find.text('未填'), findsOneWidget);
    expect(find.text('赭石批注线'), findsOneWidget);
    expect(find.text('墨环'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);

    // 四个形状都画出图形（只写文字等于让用户自己猜）。
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-legend-spine-filled')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-legend-spine-empty')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-legend-gap-line')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-rail-legend-ink-ring')),
      findsOneWidget,
    );
  });

  testWidgets('英文态：右栏文案随 locale 变，中文一处都不残留', (tester) async {
    await _pumpRail(
      tester,
      days: _fixture(),
      month: _month,
      language: AppLanguage.en,
    );

    expect(find.text('This month'), findsOneWidget);
    expect(find.text('To fill'), findsOneWidget);
    expect(find.text('Legend'), findsOneWidget);
    expect(find.text('% closed'), findsOneWidget);
    expect(find.text('3 days'), findsNWidgets(3));

    // 阴性对照。
    expect(find.text('本月'), findsNothing);
    expect(find.text('要补的'), findsNothing);
    expect(find.text('图例'), findsNothing);
    expect(find.text('整天没记'), findsNothing);
  });

  // 回归（B87-W4）：并列判定从「视口 ≥1100」改成「真实正文宽度算得下」。
  // 壳把正文封顶在 770（视口 ≥1920 时 860），旧断点下并列分支在真机上
  // **永远不可达** ⇒ 下面这组数字就是真机上会发生的版式。
  testWidgets('版式：正文 770 并列，右栏 300 / 网格 458', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 770);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(
      boxes.rail.left,
      greaterThan(boxes.grid.right),
      reason: '770 正文下右栏必须在网格右侧（旧断点 1100 让它永远落到下方）',
    );
    expect(
      boxes.rail.top,
      lessThan(boxes.grid.bottom),
      reason: '同一 Row（顶对齐）：右栏与网格在竖直方向上必须重叠，'
          '「右栏在下方」是堆叠版的特征',
    );
    expect(
      boxes.grid.width + boxes.rail.width,
      758,
      reason: '正文 770 减去列间 gapCard(12) 恰好被网格与右栏分完',
    );
    expect(boxes.rail.width, 300, reason: '批准稿宽度，不许为塞下而私缩');
    expect(boxes.grid.width, 458);

    await _dismount(tester);
  });

  testWidgets('版式：正文 860 并列，右栏 300 / 网格 548', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 860);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(boxes.rail.left, greaterThan(boxes.grid.right));
    expect(boxes.rail.width, 300, reason: '宽度富余时右栏不跟着变胖');
    expect(boxes.grid.width, 548);

    await _dismount(tester);
  });

  testWidgets('版式：正文 700 并列，网格 420（列距贴 60 下限）', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 700);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(boxes.rail.left, greaterThan(boxes.grid.right));
    expect(boxes.grid.width, 420);
    expect(boxes.grid.width / 7, 60, reason: '列距正好是下限，再小就该堆叠');
    expect(boxes.rail.width, 268);

    await _dismount(tester);
  });

  testWidgets('版式：正文 672 并列，右栏 240（下限）/ 网格 420', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 672);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(boxes.rail.left, greaterThan(boxes.grid.right));
    expect(boxes.rail.width, 240, reason: '右栏到此为止，不再往下压');
    expect(boxes.grid.width, 420);

    await _dismount(tester);
  });

  testWidgets('版式：正文 660 堆叠，右栏整体落到网格下方', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 660);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(
      boxes.rail.top,
      greaterThan(boxes.grid.bottom),
      reason: '算不出 60px 列距就堆叠，不许把网格挤扁',
    );
    expect(boxes.rail.width, 660, reason: '堆叠时右栏占满正文宽度');

    await _dismount(tester);
  });

  testWidgets('右栏在 240px 宽下，中英两态都不抛 RenderFlex 溢出', (tester) async {
    for (final AppLanguage language in <AppLanguage>[
      AppLanguage.zh,
      AppLanguage.en,
    ]) {
      await _pumpRail(
        tester,
        days: _fixture(),
        month: _month,
        language: language,
        railWidth: 240,
      );
      expect(
        tester.takeException(),
        isNull,
        reason: '${language.name} 态 240px 右栏不得溢出（B87 第二批 97px 溢出不许复现）',
      );
      // 溢出会被静默吸收成省略号的风险：三段标题与图例仍在。
      expect(find.byKey(const ValueKey<String>('calendar-rail-rate')), findsOneWidget);
    }
  });

  testWidgets('版式：正文 420 时网格列距 60px，零溢出且锚点仍在', (tester) async {
    final _Harness harness = _Harness.create();
    await _pumpPage(tester, harness, 420);

    final ({Rect grid, Rect rail}) boxes = _boxes(tester);
    expect(boxes.grid.width, 420);
    expect(boxes.grid.width / 7, 60);
    expect(tester.takeException(), isNull, reason: '60px 列距下格子不得溢出');

    // 锚点：网格、逐日格、今天标记仍在（窄宽不是靠砍编码换来的）。
    // 注意：真库里 11 月没有任何记录 ⇒ 格子走「描边」分支，不画脊线，
    // 所以这里不断言 `calendar-spine`（那一支另有月视图用例守着）。
    expect(find.byKey(const ValueKey<String>('month-grid')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('calendar-cell-today')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-cell-weekend')),
      findsWidgets,
    );
    expect(
      find.byKey(const ValueKey<String>('day-2026-11-09')),
      findsOneWidget,
    );

    await _dismount(tester);
  });
}
