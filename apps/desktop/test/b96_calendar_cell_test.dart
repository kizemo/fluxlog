// =============================================================================
// B96 · 桌面日历：去掉「未记录」描边（U1）+ 格内竖直对齐与加高（U2）
// =============================================================================
// 覆盖派工书 `docs\b96-dispatch-w1-calendar-cell.md` 的 T1–T3：
//
//   * U1：除「今天」外**任何格子都不描边** —— 历史的「未记录的过去日」不再套
//     一圈黑框（当前月与历史月份观感一致）；底部图例里的「未记录描边」示意
//     同步删除（图例留着而格子不画，就是撒谎）。
//   * U2：格高抬到 **76 / 84 / 92**（B100 起为 84 / 92 / 100）；格内内容**竖直对齐** —— 日号行、节日行、
//     纪念日行、脊线四者的基线在整张月历里一致，**与这一天有没有节日 /
//     纪念日无关**。
//
// B97 修订（中文态多一行农历 ⇒ 副文本两行变三行）：
//   * 中文态格高改走 `calendarCellExtentWithLunar`（B100 起 97 / 107 / 117），
//     英文态维持 `calendarCellExtent`（B100 起 84 / 92 / 100）。
//   * 本文件用的是 `l10nScope`（**中文态**）⇒ 槽位顺序变成
//     「日号 → 农历 → 节日 → 纪念日 → 脊线」，下面的槽位偏移**按中文态重算**。
//     英文态的槽位口径（无农历行）一个字都没动。
//
// 坑 51：desktop 测试不预载字体 ⇒ 一律断言结构与几何矩形，不比字形 / 像素。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

const String _month = '2026-11';

/// 今天（格内保留 `ink` 墨环 —— 日期语义，不是「未记录」的替代品）。
const String _today = '2026-11-03';

/// 节日 + 纪念日都有的一天。
const String _both = '2026-11-05';

/// 只有纪念日的一天。
const String _contactOnly = '2026-11-06';

/// 只有节日的一天。
const String _festivalOnly = '2026-11-07';

/// 什么都没有的一天（但**有记录**，脊线照常画 ⇒ 槽位高度可比）。
const String _none = '2026-11-08';

/// 参与基线对比的五格（内容各不相同）。
const List<String> _cells = <String>[
  _today,
  _both,
  _contactOnly,
  _festivalOnly,
  _none,
];

Future<void> _pump(
  WidgetTester tester, {
  DensityProfile density = DensityProfile.comfortable,
  Map<String, List<String>> festivalLabels = const <String, List<String>>{},
  Map<String, List<String>> contactLabels = const <String, List<String>>{},
}) async {
  tester.view.physicalSize = const Size(1100, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    l10nScope(
      MaterialApp(
        theme: AppTheme.light(density),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarMonthView(
              month: _month,
              days: const <CalendarDaySummary>[
                // 有记录 ⇒ 脊线块出现，格内高度取满，槽位高度才可比。
                CalendarDaySummary(date: _today, planDone: 1, planTotal: 1),
                CalendarDaySummary(date: _both, planDone: 1, planTotal: 1),
                CalendarDaySummary(
                  date: _contactOnly,
                  planDone: 1,
                  planTotal: 1,
                ),
                CalendarDaySummary(
                  date: _festivalOnly,
                  planDone: 1,
                  planTotal: 1,
                ),
                CalendarDaySummary(date: _none, planDone: 1, planTotal: 1),
              ],
              today: _today,
              festivalLabels: festivalLabels,
              contactLabels: contactLabels,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 取某一格最外层那个 `Container`（底色与描边都挂在它身上）。
Container _cellBox(WidgetTester tester, String date) {
  return tester.widget<Container>(
    find
        .descendant(
          of: find.byKey(ValueKey('day-$date')),
          matching: find.byType(Container),
        )
        .first,
  );
}

/// 某一格的装饰（描边挂在 `decoration.border`）。
BoxDecoration _decoration(WidgetTester tester, String date) =>
    _cellBox(tester, date).decoration! as BoxDecoration;

/// 某一格自身的顶边（用来把「格内相对位置」与「格在网格里的行」解耦）。
double _cellTop(WidgetTester tester, String date) =>
    tester.getRect(find.byKey(ValueKey('day-$date'))).top;

/// 某一格内容列（格内那棵 `Column`）的顶边。
///
/// 内容列顶边 = 格顶 + 上内边距 +（今天格）墨环宽度。跨格比「相对内容列」的
/// 位置才是同口径：今天那 1px 墨环属于描边，不该混进「有没有对齐」的判定。
double _columnTop(WidgetTester tester, String date) {
  return tester
      .getRect(
        find
            .descendant(
              of: find.byKey(ValueKey('day-$date')),
              matching: find.byType(Column),
            )
            .first,
      )
      .top;
}

/// 某一格内某个 y 坐标相对**内容列顶边**的偏移。
double _inColumn(WidgetTester tester, String date, double y) =>
    y - _columnTop(tester, date);

/// 某一格日号文本的顶边。
double _numberTop(WidgetTester tester, String date) {
  final int day = int.parse(date.substring(8));
  return tester
      .getRect(
        find.descendant(
          of: find.byKey(ValueKey('day-$date')),
          matching: find.text('$day'),
        ),
      )
      .top;
}

/// 某一格里某一行副文本的顶边（`calendar-festival-row` / `calendar-contact-row`）。
double _rowTop(WidgetTester tester, String date, String rowKey) {
  return tester
      .getRect(
        find.descendant(
          of: find.byKey(ValueKey('day-$date')),
          matching: find.byKey(ValueKey(rowKey)),
        ),
      )
      .top;
}

/// 某一格脊线的顶边。
double _spineTop(WidgetTester tester, String date) {
  return tester
      .getRect(
        find.descendant(
          of: find.byKey(ValueKey('day-$date')),
          matching: find.byKey(const ValueKey('calendar-spine')),
        ),
      )
      .top;
}

void main() {
  // ---------------------------------------------------------------- U1 ----
  testWidgets('U1：整张月历只有今天有框，未记录的过去日不再描边', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
    expect(grid.length, 42, reason: '月历是 6×7 的网格');

    int bordered = 0;
    for (final CalendarCell cell in grid) {
      final BoxDecoration deco = _decoration(tester, cell.date);
      if (cell.isToday) {
        bordered++;
        expect(deco.border, isNotNull, reason: '今天必须有墨环：${cell.date}');
        final Border border = deco.border! as Border;
        expect(border.isUniform, isTrue, reason: cell.date);
        expect(
          border.top.color,
          ThemeTokens.light.calendarTodayRing,
          reason: cell.date,
        );
      } else {
        // 过去日 / 有记录日 / 未来日 / 补白格：一律无框。
        expect(
          deco.border,
          isNull,
          reason: '除今天外不许有描边（${cell.date}）',
        );
      }
    }
    expect(bordered, 1, reason: '全月只允许今天这一格有框');
  });

  testWidgets('U1：图例只剩脊线与赭石批注线两项，「未记录描边」示意已删', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    final Finder legend = find.byKey(const ValueKey('calendar-legend'));
    expect(legend, findsOneWidget);

    expect(
      find.descendant(of: legend, matching: find.text('未记录')),
      findsNothing,
      reason: '格子不画「未记录」描边，图例里也不许留着这一项',
    );
    expect(
      find.byKey(const ValueKey('calendar-legend-empty')),
      findsNothing,
    );

    // 留下来的两项照旧有图形示意。
    expect(
      find.descendant(
        of: legend,
        matching: find.byKey(const ValueKey('calendar-legend-spine')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: legend,
        matching: find.byKey(const ValueKey('calendar-legend-gap-line')),
      ),
      findsOneWidget,
    );
  });

  // ---------------------------------------------------------------- U2 ----
  test('B96：三档格高抬到 84 / 92 / 100', () {
    expect(DensityProfile.compact.calendarCellExtent, 84);
    expect(DensityProfile.comfortable.calendarCellExtent, 92);
    expect(DensityProfile.roomy.calendarCellExtent, 100);
    // B100：`calendarCellExtent` 保留 = **英文态**格高；中文态格高走
    // `calendarCellExtentWithLunar`（= 英文态格高 + 一行副文本行高）。
    expect(DensityProfile.compact.calendarCellExtentWithLunar, 97);
    expect(DensityProfile.comfortable.calendarCellExtentWithLunar, 107);
    expect(DensityProfile.roomy.calendarCellExtentWithLunar, 117);
  });

  testWidgets('B97：三档格高等于 calendarCellExtentWithLunar，且格内不溢出', (
    WidgetTester tester,
  ) async {
    for (final DensityProfile density in DensityProfile.values) {
      await _pump(
        tester,
        density: density,
        festivalLabels: <String, List<String>>{
          _both: <String>['春节、元宵节、龙抬头'],
        },
        contactLabels: <String, List<String>>{
          _both: <String>['欧阳某某·结婚纪念日'],
        },
      );

      final Finder cell = find.byKey(const ValueKey<String>('day-$_both'));
      expect(cell, findsOneWidget, reason: density.name);
      expect(
        tester.getSize(cell).height,
        density.calendarCellExtentWithLunar,
        reason: density.name,
      );
      expect(tester.takeException(), isNull, reason: density.name);
    }
  });

  testWidgets('U2：日号行 / 节日行 / 纪念日行 / 脊线在整张月历里同一基线', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      festivalLabels: <String, List<String>>{
        _both: <String>['元旦'],
        _festivalOnly: <String>['中秋'],
      },
      contactLabels: <String, List<String>>{
        _both: <String>['张三·生日'],
        _contactOnly: <String>['李四·生日'],
      },
    );

    final DensityProfile d = DensityProfile.comfortable;

    // ① 日号行：恒贴在内容列的顶边（顶对齐；居中会被整列顶偏）。
    for (final String date in _cells) {
      expect(
        _inColumn(tester, date, _numberTop(tester, date)),
        closeTo(0, 0.01),
        reason: '日号行不在内容列顶端：$date',
      );
    }

    // ② 节日行：恒在第 2 行槽位（B97：中文态第 1 槽是农历行，日号行之下）。
    for (final String date in <String>[_both, _festivalOnly]) {
      expect(
        _inColumn(
          tester,
          date,
          _rowTop(tester, date, 'calendar-festival-row'),
        ),
        closeTo(d.calendarDaySize + d.calendarSubRowExtent, 0.01),
        reason: '节日行不在第 2 行槽位：$date',
      );
    }

    // ③ 纪念日行：恒在第 3 行槽位（节日行之下）。
    for (final String date in <String>[_both, _contactOnly]) {
      expect(
        _inColumn(
          tester,
          date,
          _rowTop(tester, date, 'calendar-contact-row'),
        ),
        closeTo(d.calendarDaySize + 2 * d.calendarSubRowExtent, 0.01),
        reason: '纪念日行不在第 3 行槽位：$date',
      );
    }

    // ④ 脊线：恒在三行副文本之下（B97：农历 / 节日 / 纪念日）—— 没有节日 /
    // 没有纪念日的那天**不许**因此抬高。
    final double spineOffset =
        d.calendarDaySize +
        3 * d.calendarSubRowExtent +
        AppTokens.calendarStackGap +
        AppTokens.calendarGapLineHeight +
        AppTokens.calendarGapLineGap;
    for (final String date in _cells) {
      expect(
        _inColumn(tester, date, _spineTop(tester, date)),
        closeTo(spineOffset, 0.01),
        reason: '脊线错位：$date',
      );
    }

    // ⑤ 跨格：内容列在格内的起始位置一致（今天格因 1px 墨环内缩，最多差 1px）。
    final List<double> columnOffsets = <double>[
      for (final String date in _cells)
        _columnTop(tester, date) - _cellTop(tester, date),
    ]..sort();
    expect(
      columnOffsets.last - columnOffsets.first,
      lessThanOrEqualTo(1.01),
      reason: '内容列在格内的起始位置错开了：$columnOffsets',
    );

    // ⑥ 顺序：日号 < 节日 < 纪念日 < 脊线。
    expect(
      _inColumn(tester, _both, _numberTop(tester, _both)),
      lessThan(
        _inColumn(
          tester,
          _both,
          _rowTop(tester, _both, 'calendar-festival-row'),
        ),
      ),
    );
    expect(
      _inColumn(
        tester,
        _both,
        _rowTop(tester, _both, 'calendar-festival-row'),
      ),
      lessThan(
        _inColumn(
          tester,
          _both,
          _rowTop(tester, _both, 'calendar-contact-row'),
        ),
      ),
    );
    expect(
      _inColumn(
        tester,
        _both,
        _rowTop(tester, _both, 'calendar-contact-row'),
      ),
      lessThan(_inColumn(tester, _both, _spineTop(tester, _both))),
    );

    // ⑥ 空槽不冒充「有内容」：没节日 / 没纪念日的那天不渲染这两行。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-$_none')),
        matching: find.byKey(const ValueKey('calendar-festival-row')),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-$_none')),
        matching: find.byKey(const ValueKey('calendar-contact-row')),
      ),
      findsNothing,
    );
  });
}
