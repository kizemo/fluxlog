// apps/desktop/test/b101_calendar_ruled_test.dart
//
// B101 W1 · 日历「格律」稿（A 稿）的判据用例。
//
// 派工书 `docs\b101-dispatch-w1-calendar-ruled.md` §4 的判据逐条落成用例：
//   ① 竖栏线存在且是 6 条、画在列边界   ② 未记录日四段全 `hair`
//   ③ 全闭日四段全 `ink` 且无赭石线     ④ 有缺口日有赭石线且未闭段 `hair`
//   ⑤ 未来日无脊线                     ⑥ 补白格无脊线
//   ⑦ 抬头四数字 == `CalendarMonthTally` ⑧ 图例「未记录」示意四段全灰
//   ⑨ 英文态不崩、不溢出               ⑩ 今天的标记一个字不许改
//
// 断言只比对**令牌值**（`ThemeTokens`）与**结构**（key / 段数 / 位置），
// 不比对像素、不比字形 —— 桌面测试不预载字体（既有测试的同一条纪律）。
import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

/// 被测月份。
const String _month = '2026-11';

/// 本月夹具：闭满 / 有缺口 / 整天没记 / 闭了三段 / 未来日。
const List<CalendarDaySummary> _days = <CalendarDaySummary>[
  // 闭 4 段 ⇒ 完全闭合。
  CalendarDaySummary(
    date: '2026-11-03',
    planDone: 1,
    planTotal: 1,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  // 有记录、计划没全做完 ⇒ 缺口（计划段留灰，其余留白）。
  CalendarDaySummary(date: '2026-11-04', planDone: 1, planTotal: 2),
  // 什么都没有 ⇒ 未记录（本月、非未来、有摘要、零记录）。
  CalendarDaySummary(date: '2026-11-05'),
  // 闭了三段（计划没全做完）⇒ 第 0 段 `hair`，其余三段 `ink`。
  CalendarDaySummary(
    date: '2026-11-11',
    planDone: 1,
    planTotal: 2,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  // 未来日：只可预排，不画闭环。
  CalendarDaySummary(date: '2026-11-20', planTotal: 2, future: true),
];

/// 造一个装着月历的应用外壳（中文态）。
Widget _app({String today = '', List<CalendarDaySummary> days = _days}) {
  return MaterialApp(
    home: Scaffold(
      body: CalendarMonthView(month: _month, days: days, today: today),
    ),
  );
}

/// 某格是否渲染了脊线。
Finder _spineIn(WidgetTester tester, String date) => find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(const ValueKey('calendar-spine')),
    );

/// 某格第 [i] 段脊线的颜色。
Color _spineBitColor(WidgetTester tester, String date, int i) {
  final Container seg = tester.widget<Container>(
    find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(ValueKey('calendar-spine-$i')),
    ),
  );
  return (seg.decoration! as BoxDecoration).color!;
}

/// 某格是否渲染了赭石批注线。
Finder _gapLineIn(String date) => find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(const ValueKey('calendar-gap-line')),
    );

/// 某格是否挂了「未记录」key。
Finder _unrecordedKeyIn(String date) => find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(const ValueKey('calendar-spine-unrecorded')),
    );

/// 抬头某一格统计里的**数字**（格子里第一个 `Text` 是数字，第二个是标签）。
Text _statText(WidgetTester tester, String key) => tester.widget<Text>(
      find
          .descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text))
          .first,
    );

void main() {
  group('B101 · 格律稿', () {
    testWidgets('判据 1：竖栏线存在，6 条，画在列边界，贯穿整列', (tester) async {
      await tester.pumpWidget(_app());

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('calendar-column-rules')),
      );
      final CalendarColumnRulePainter painter =
          paint.painter! as CalendarColumnRulePainter;
      expect(painter.columnCount, 7, reason: '月历恒为 7 列');
      expect(painter.ruleCount, 6, reason: '7 列之间是 6 条竖线');
      expect(
        painter.color,
        ThemeTokens.light.hairSoft,
        reason: '竖线复用既有 hairSoft，零新增色相',
      );
      // 竖线的 x 坐标 = 列边界（i/7 × width，i = 1..6）。
      expect(
        painter.ruleXs(const Size(700, 100)),
        <double>[100, 200, 300, 400, 500, 600],
      );

      // 竖线容器与网格同尺寸 ⇒ 贯穿整列（含补白格那一段）。
      final Rect rules = tester.getRect(
        find.byKey(const ValueKey('calendar-column-rules')),
      );
      final Rect grid = tester.getRect(find.byKey(const ValueKey('month-grid')));
      expect(rules.left, closeTo(grid.left, 0.01));
      expect(rules.right, closeTo(grid.right, 0.01));
      expect(rules.top, closeTo(grid.top, 0.01));
      expect(rules.bottom, closeTo(grid.bottom, 0.01));
    });

    testWidgets('判据 1b：竖线不改变格高（mainAxisExtent 不变）', (tester) async {
      await tester.pumpWidget(_app());
      final GridView grid = tester.widget<GridView>(
        find.byKey(const ValueKey('month-grid')),
      );
      final SliverGridDelegate delegate = grid.gridDelegate;
      expect(delegate, isA<SliverGridDelegateWithFixedCrossAxisCount>());
      expect(
        (delegate as SliverGridDelegateWithFixedCrossAxisCount).mainAxisExtent,
        DensityProfile.comfortable.calendarCellExtentWithLunar,
        reason: '中文态格高仍由密度令牌决定，竖线不参与计算',
      );
    });

    testWidgets('判据 2：未记录日画四段全 hair 的脊线（状态基线）', (tester) async {
      await tester.pumpWidget(_app());
      final ThemeTokens t = ThemeTokens.light;

      expect(_spineIn(tester, '2026-11-05'), findsOneWidget);
      for (int i = 0; i < 4; i++) {
        expect(
          _spineBitColor(tester, '2026-11-05', i),
          t.hair,
          reason: '未记录日的第 $i 段必须是灰',
        );
      }
      expect(
        _unrecordedKeyIn('2026-11-05'),
        findsOneWidget,
        reason: '未记录日要额外挂一个可定位的 key',
      );
      expect(
        _gapLineIn('2026-11-05'),
        findsNothing,
        reason: '未记录日没有缺口，不画赭石批注线',
      );
    });

    testWidgets('判据 3：已记录且全闭日，四段全 ink 且无赭石线', (tester) async {
      await tester.pumpWidget(_app());
      final ThemeTokens t = ThemeTokens.light;

      for (int i = 0; i < 4; i++) {
        expect(
          _spineBitColor(tester, '2026-11-03', i),
          t.ink,
          reason: '全闭日的第 $i 段必须填墨',
        );
      }
      expect(_gapLineIn('2026-11-03'), findsNothing);
      expect(
        _unrecordedKeyIn('2026-11-03'),
        findsNothing,
        reason: '全闭日不是未记录日',
      );
    });

    testWidgets('判据 4：已记录但没闭满，有赭石线且未闭段是 hair', (tester) async {
      await tester.pumpWidget(_app());
      final ThemeTokens t = ThemeTokens.light;

      expect(_gapLineIn('2026-11-11'), findsOneWidget, reason: '没闭满 ⇒ 有缺口');
      expect(
        _spineBitColor(tester, '2026-11-11', 0),
        t.hair,
        reason: '计划没全做完 ⇒ 第 0 段留灰',
      );
      for (final int i in <int>[1, 2, 3]) {
        expect(
          _spineBitColor(tester, '2026-11-11', i),
          t.ink,
          reason: '第 $i 段已闭合',
        );
      }
      // 闭 0 段但有记录：四段全灰，仍有缺口线。
      expect(_gapLineIn('2026-11-04'), findsOneWidget);
      for (int i = 0; i < 4; i++) {
        expect(_spineBitColor(tester, '2026-11-04', i), t.hair);
      }
    });

    testWidgets('判据 5：未来日不画脊线、不画赭石线', (tester) async {
      await tester.pumpWidget(_app());
      expect(_spineIn(tester, '2026-11-20'), findsNothing);
      expect(_gapLineIn('2026-11-20'), findsNothing);
    });

    testWidgets('判据 6：补白格（!inMonth）不画脊线、不画赭石线', (tester) async {
      await tester.pumpWidget(_app());
      // 2026-11-01 是周日 ⇒ 网格首格是周一 2026-10-26（补白格）。
      expect(_spineIn(tester, '2026-10-26'), findsNothing);
      expect(_gapLineIn('2026-10-26'), findsNothing);
    });

    testWidgets('判据 7：抬头四格数字与颜色都取既有 CalendarMonthTally', (
      tester,
    ) async {
      await tester.pumpWidget(_app());

      final CalendarMonthTally tally = CalendarMonthTally.of(_days, _month);
      expect(tally.elapsed, 4);
      expect(tally.sealed, 1);
      expect(tally.gaps, 2);
      expect(tally.unrecorded, 1);

      expect(_statText(tester, 'calendar-stat-elapsed').data, '${tally.elapsed}');
      expect(_statText(tester, 'calendar-stat-sealed').data, '${tally.sealed}');
      expect(_statText(tester, 'calendar-stat-gaps').data, '${tally.gaps}');
      expect(
        _statText(tester, 'calendar-stat-unrecorded').data,
        '${tally.unrecorded}',
      );

      // 颜色裁决：缺口走赭石，已过 / 完全闭合走墨色，未记录走 faint。
      final ThemeTokens t = ThemeTokens.light;
      expect(
        _statText(tester, 'calendar-stat-elapsed').style?.color,
        t.ink,
      );
      expect(_statText(tester, 'calendar-stat-sealed').style?.color, t.ink);
      expect(
        _statText(tester, 'calendar-stat-gaps').style?.color,
        t.accent,
        reason: '缺口数字本身就是缺口语义，与格内赭石批注线同源',
      );
      expect(_statText(tester, 'calendar-stat-unrecorded').style?.color, t.faint);

      // 统计区在网格上方。
      expect(
        tester
            .getRect(find.byKey(const ValueKey('calendar-month-stats')))
            .bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('month-grid'))).top,
        ),
      );
      // 兼容位：旧的月份标题与月度小结句**仍在视图里**且逐字不变
      // （不可见，但 finder 必须找得到）。
      expect(find.text('2026-11'), findsOneWidget);
      expect(
        find.text('已过 4 天 · 完全闭合 1 天 · 缺口 2 天 · 未记录 1 天'),
        findsOneWidget,
      );
    });

    testWidgets('判据 8：图例第三项「未记录」示意 = 四段全灰脊线', (tester) async {
      await tester.pumpWidget(_app());
      final ThemeTokens t = ThemeTokens.light;

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('calendar-legend')),
          matching: find.byKey(const ValueKey('calendar-legend-unrecorded')),
        ),
        findsOneWidget,
      );
      for (int i = 0; i < 4; i++) {
        final Container seg = tester.widget<Container>(
          find.byKey(ValueKey<String>('calendar-legend-unrecorded-$i')),
        );
        expect(
          (seg.decoration! as BoxDecoration).color,
          t.hair,
          reason: '图例示意的第 $i 段必须是灰',
        );
        expect(seg.constraints?.maxWidth, AppTokens.calendarSpineWidth);
        expect(seg.constraints?.maxHeight, AppTokens.calendarSpineHeight);
      }
      // 图例文案语义 = 「未记录」，但**不写裸词**「未记录」——
      // 裸词是格子状态词，既有测试禁止它出现在图例里。
      expect(find.text('整天没记'), findsOneWidget);
      expect(find.text('未记录'), findsNothing);
    });

    testWidgets('判据 9：英文态不崩、不溢出，标签逐字命中', (tester) async {
      await tester.pumpWidget(
        l10nWrap(
          const Scaffold(body: CalendarMonthView(month: _month, days: _days)),
          language: AppLanguage.en,
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Elapsed'), findsOneWidget);
      expect(find.text('Fully closed'), findsOneWidget);
      expect(find.text('With gaps'), findsOneWidget);
      expect(find.text('Unrecorded'), findsOneWidget);
      expect(find.text('November'), findsOneWidget);
      expect(find.text('Nothing recorded'), findsOneWidget);
      // 英文态的月份标题是「Nov 2026」，不是 yyyy-MM。
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(find.text('2026-11'), findsNothing);
    });

    testWidgets('判据 9b：窄视口（420）下抬头不溢出', (tester) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app());
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('calendar-column-rules')), findsOneWidget);
    });

    testWidgets('判据 10：今天的标记一个字不许改', (tester) async {
      await tester.pumpWidget(_app(today: '2026-11-07'));
      final ThemeTokens t = ThemeTokens.light;

      expect(find.byKey(const ValueKey('calendar-today-marker')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-today-badge')), findsOneWidget);

      // 环线 = `calendarTodayRing`（描边语义）。
      final Container cell = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(const ValueKey('day-2026-11-07')),
              matching: find.byType(Container),
            )
            .first,
      );
      final Border border = (cell.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color, t.calendarTodayRing);
      expect(border.top.width, 1);

      // 角标底色 = `calendarTodayBadge`（字载体语义）。
      final DecoratedBox badge = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey('calendar-today-badge')),
      );
      expect((badge.decoration as BoxDecoration).color, t.calendarTodayBadge);
    });
  });
}
