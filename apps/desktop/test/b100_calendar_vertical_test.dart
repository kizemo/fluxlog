// =============================================================================
// B100 · W1：日历竖向留白（周标题 ↔ 细线 ↔ 网格 / 日号离格顶 / 行间距）
// =============================================================================
// 覆盖派工书 `docs\b100-dispatch-w1-calendar-vertical.md` §4.3 的六条新判据：
//
//   1. 三档密度下 `calendarWeekHeaderGap` = 12/16/20、
//      `calendarWeekHeaderLineGap` = 6/8/10、`calendarCellPadV` = 5/6/7、
//      `calendarCellExtent` = 84/92/100、`calendarCellExtentWithLunar` =
//      97/107/117，且全部**严格递增**；
//   2. 细线位置：周标题文字带底边 ↔ 细线上边 = `calendarWeekHeaderGap`
//      （≥ 10px）；细线下边 ↔ 第一行格顶 = `calendarWeekHeaderLineGap`
//      （精确等值）；细线下边 ↔ 第一行日号顶 ≥ 10px；细线只有一条、
//      颜色 = `t.hairSoft`、宽 1px、不做底色横幅；
//   3. 日号 ↔ 格顶：日号槽位距格顶 = `calendarCellPadV` 且 ≥ 5px；
//   4. 行间距：相邻两周同一列的日号行起点之差 = 对应档格高
//      （中文态 97/107/117、英文态 84/92/100；舒适档 107 / 92）；
//   5. 三档 × 中英文两态零 RenderFlex 溢出；
//   6. 颜色不变式：`calendarTodayRing` / `calendarTodayBadge` /
//      `calendarCellFill` / `calendarTodayFill` 六套 palette 与 B99 逐字相同。
//
// 用例名与 `reason:` 一律用 ASCII（落 ASCII 日志时中文会打成 '?'）。
// 坑 51：desktop 测试不预载字体 ⇒ 一律断言结构与几何矩形，不比字形 / 像素。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/theme/theme_tokens.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

const String _month = '2026-11';
const String _today = '2026-11-03';
const String _plain = '2026-11-16';

const List<CalendarDaySummary> _days = <CalendarDaySummary>[
  CalendarDaySummary(date: _today, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: '2026-11-04', planTotal: 3),
  CalendarDaySummary(date: '2026-11-09', moodAverage: 4),
  CalendarDaySummary(date: '2026-11-10', moodAverage: 4, reviewDone: true),
  CalendarDaySummary(
    date: '2026-11-11',
    planDone: 1,
    planTotal: 2,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  CalendarDaySummary(
    date: '2026-11-12',
    planDone: 1,
    planTotal: 1,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  CalendarDaySummary(date: '2026-11-20', future: true),
];

Future<void> _pump(
  WidgetTester tester, {
  DensityProfile density = DensityProfile.comfortable,
  AppLanguage language = AppLanguage.zh,
  bool dark = false,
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
        theme: dark ? AppTheme.dark(density) : AppTheme.light(density),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarMonthView(
              month: _month,
              days: _days,
              today: _today,
              festivalLabels: const <String, List<String>>{
                '2026-11-05': <String>['Festival A'],
                '2026-11-07': <String>['Festival B', 'Festival C'],
              },
              contactLabels: const <String, List<String>>{
                '2026-11-06': <String>['Contact A'],
              },
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await tester.pumpAndSettle();
}

String _dayNumber(String date) {
  final DateTime? parsed = parseIsoDate(date);
  return parsed == null ? date : parsed.day.toString();
}

/// 星期标题行（表头）的文字带底边。
double _weekHeaderTextBottom(WidgetTester tester, AppLanguage language) {
  final String first = AppLocalizations.forLanguage(
    language,
  ).calendarWeekdaysShort.first;
  final Finder label = find.text(first);
  expect(label, findsOneWidget, reason: 'weekday label "$first" must be unique');
  return tester.getRect(label).bottom;
}

/// 日号行槽位（`SizedBox(height: calendarDaySize)`）的顶边。
///
/// 日号文字本身没有 key ⇒ 用日号文案在格内反查最近的 `SizedBox` 祖先，
/// 即 `_numberLine` 恒占的日号槽位（今天格同样走这一个槽位，FittedBox 只
/// 缩放内部行，不改槽位矩形）。
double _numberSlotTop(WidgetTester tester, String date) {
  final Finder cell = find.byKey(ValueKey('day-$date'));
  expect(cell, findsOneWidget, reason: 'cell $date');
  final String label = _dayNumber(date);
  final Finder text = find.descendant(of: cell, matching: find.text(label));
  expect(text, findsOneWidget, reason: 'day number "$label" in $date');
  final Finder slot = find.ancestor(of: text, matching: find.byType(SizedBox));
  expect(slot, findsWidgets, reason: 'day number slot in $date');
  return tester.getRect(slot.first).top;
}

/// 日号文字的顶边。
double _numberTextTop(WidgetTester tester, String date) {
  final Finder cell = find.byKey(ValueKey('day-$date'));
  final String label = _dayNumber(date);
  final Finder text = find.descendant(of: cell, matching: find.text(label));
  return tester.getRect(text).top;
}

String _hex(Color c) {
  final String r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
  final String g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
  final String b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
}

void main() {
  // ------------------------------------------------------------ 判据 1 ----
  test('B100 criterion 1: five density tokens exact and strictly increasing', () {
    const Map<DensityProfile, (double, double, double, double, double)>
    expected = <DensityProfile, (double, double, double, double, double)>{
      DensityProfile.compact: (12, 6, 5, 84, 97),
      DensityProfile.comfortable: (16, 8, 6, 92, 107),
      DensityProfile.roomy: (20, 10, 7, 100, 117),
    };
    for (final DensityProfile d in DensityProfile.values) {
      final (double gap, double lineGap, double padV, double extent,
          double extentLunar) = expected[d]!;
      expect(d.calendarWeekHeaderGap, gap, reason: '${d.name} weekHeaderGap');
      expect(
        d.calendarWeekHeaderLineGap,
        lineGap,
        reason: '${d.name} weekHeaderLineGap',
      );
      expect(d.calendarCellPadV, padV, reason: '${d.name} cellPadV');
      expect(d.calendarCellExtent, extent, reason: '${d.name} cellExtent');
      expect(
        d.calendarCellExtentWithLunar,
        extentLunar,
        reason: '${d.name} cellExtentWithLunar',
      );
    }

    // 三档必须严格递增（次序 = compact < comfortable < roomy）。
    const List<DensityProfile> order = <DensityProfile>[
      DensityProfile.compact,
      DensityProfile.comfortable,
      DensityProfile.roomy,
    ];
    for (int i = 1; i < order.length; i++) {
      final DensityProfile prev = order[i - 1];
      final DensityProfile cur = order[i];
      expect(
        cur.calendarWeekHeaderGap,
        greaterThan(prev.calendarWeekHeaderGap),
        reason: 'weekHeaderGap ascending',
      );
      expect(
        cur.calendarWeekHeaderLineGap,
        greaterThan(prev.calendarWeekHeaderLineGap),
        reason: 'weekHeaderLineGap ascending',
      );
      expect(
        cur.calendarCellPadV,
        greaterThan(prev.calendarCellPadV),
        reason: 'cellPadV ascending',
      );
      expect(
        cur.calendarCellExtent,
        greaterThan(prev.calendarCellExtent),
        reason: 'cellExtent ascending',
      );
      expect(
        cur.calendarCellExtentWithLunar,
        greaterThan(prev.calendarCellExtentWithLunar),
        reason: 'cellExtentWithLunar ascending',
      );
    }
  });

  // ------------------------------------------------------------ 判据 2 ----
  testWidgets(
    'B100 criterion 2: header->line->grid gaps and single 1px hairSoft line',
    (WidgetTester tester) async {
      final ThemeTokens t = ThemeTokens.light;
      final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
      expect(grid.length, 42);
      final String firstCell = grid.first.date;

      for (final DensityProfile density in DensityProfile.values) {
        for (final AppLanguage language in <AppLanguage>[
          AppLanguage.zh,
          AppLanguage.en,
        ]) {
          final String tag = '${density.name}/${language.name}';
          await _pump(tester, density: density, language: language);

          final double headerBottom = _weekHeaderTextBottom(tester, language);
          final Finder lineFinder = find.byKey(
            const ValueKey('calendar-week-header-line'),
          );
          expect(lineFinder, findsOneWidget, reason: '$tag single line');
          final Rect lineRect = tester.getRect(lineFinder);
          final double gridTop = tester
              .getRect(find.byKey(const ValueKey('month-grid')))
              .top;

          // ① 周标题文字带底边 ↔ 细线上边 = calendarWeekHeaderGap 且 ≥ 10。
          final double headerToLine = lineRect.top - headerBottom;
          expect(
            headerToLine,
            closeTo(density.calendarWeekHeaderGap, 0.01),
            reason: '$tag header->line=$headerToLine',
          );
          expect(
            headerToLine,
            greaterThanOrEqualTo(10),
            reason: '$tag header->line >= 10',
          );

          // ② 细线：高 1px、颜色 = hairSoft、无底色横幅、宽 1px。
          expect(lineRect.height, closeTo(1, 0.01), reason: '$tag line height');
          final Container line = tester.widget<Container>(lineFinder);
          final BoxDecoration deco = line.decoration! as BoxDecoration;
          expect(deco.color, isNull, reason: '$tag line has no banner fill');
          final Border border = deco.border! as Border;
          expect(border.top.color, t.hairSoft, reason: '$tag line colour');
          expect(border.top.width, 1, reason: '$tag line border width');

          // ③ 细线下边 ↔ 第一行格顶 = calendarWeekHeaderLineGap（精确等值）。
          final double lineToGrid = gridTop - lineRect.bottom;
          expect(
            lineToGrid,
            closeTo(density.calendarWeekHeaderLineGap, 0.01),
            reason: '$tag line->grid=$lineToGrid',
          );

          // ④ 细线下边 ↔ 第一行日号顶 ≥ 10px。
          //    几何 = lineGap + padV（11 / 14 / 17）。
          final double lineToNumber =
              _numberSlotTop(tester, firstCell) - lineRect.bottom;
          expect(
            lineToNumber,
            closeTo(
              density.calendarWeekHeaderLineGap + density.calendarCellPadV,
              0.01,
            ),
            reason: '$tag line->dayNumber=$lineToNumber',
          );
          expect(
            lineToNumber,
            greaterThanOrEqualTo(10),
            reason: '$tag line->dayNumber >= 10',
          );

          // ⑤ 标题行 ↔ 网格之间只允许一条 hairSoft 细线（不许多画）。
          final Finder borderContainers = find.descendant(
            of: find.byType(CalendarMonthView),
            matching: find.byWidgetPredicate((Widget w) {
              if (w is! Container) {
                return false;
              }
              final Decoration? d = w.decoration;
              if (d is! BoxDecoration) {
                return false;
              }
              final BoxBorder? b = d.border;
              return b is Border &&
                  b.top.width == 1 &&
                  b.top.color == t.hairSoft;
            }),
          );
          int inStrip = 0;
          for (final Element e in borderContainers.evaluate()) {
            final Rect r = tester.getRect(
              find.byElementPredicate((Element el) => el == e),
            );
            if (r.top >= headerBottom - 0.5 &&
                r.bottom <= gridTop + 0.5 &&
                r.height <= 1.5) {
              inStrip++;
            }
          }
          expect(inStrip, 1, reason: '$tag exactly one thin line in strip');
        }
      }
    },
  );

  // ------------------------------------------------------------ 判据 3 ----
  testWidgets(
    'B100 criterion 3: day number offset from cell top equals padV and >= 5',
    (WidgetTester tester) async {
      final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
      final String paddingCell = grid.first.date;
      final List<String> samples = <String>[
        paddingCell,
        _today,
        '2026-11-07',
        _plain,
      ];
      for (final DensityProfile density in DensityProfile.values) {
        for (final AppLanguage language in <AppLanguage>[
          AppLanguage.zh,
          AppLanguage.en,
        ]) {
          final String tag = '${density.name}/${language.name}';
          await _pump(tester, density: density, language: language);
          for (final String date in samples) {
            final double cellTop = tester
                .getRect(find.byKey(ValueKey('day-$date')))
                .top;
            final double slotOffset = _numberSlotTop(tester, date) - cellTop;
            // 今天格的 1px 柔环经 BoxDecoration 计入内缩（与 B98 判据 10 的
            // `+1` 同源）⇒ 今天的日号槽位 = padV + 1。
            final double expectedOffset =
                density.calendarCellPadV + (date == _today ? 1 : 0);
            expect(
              slotOffset,
              closeTo(expectedOffset, 0.01),
              reason: '$tag $date slot offset=$slotOffset',
            );
            expect(
              slotOffset,
              greaterThanOrEqualTo(5),
              reason: '$tag $date slot offset >= 5',
            );
            final double textOffset = _numberTextTop(tester, date) - cellTop;
            expect(
              textOffset,
              greaterThanOrEqualTo(5),
              reason: '$tag $date number text offset=$textOffset',
            );
          }
        }
      }
    },
  );

  // ------------------------------------------------------------ 判据 4 ----
  testWidgets(
    'B100 criterion 4: adjacent week day-number top delta equals cell extent',
    (WidgetTester tester) async {
      final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
      expect(grid.length, 42);
      for (final DensityProfile density in DensityProfile.values) {
        for (final AppLanguage language in <AppLanguage>[
          AppLanguage.zh,
          AppLanguage.en,
        ]) {
          final String tag = '${density.name}/${language.name}';
          await _pump(tester, density: density, language: language);
          final double expected = language == AppLanguage.zh
              ? density.calendarCellExtentWithLunar
              : density.calendarCellExtent;
          // 派工书点名的舒适档新基线：中文 107 / 英文 92。
          if (density == DensityProfile.comfortable) {
            expect(
              expected,
              language == AppLanguage.zh ? 107 : 92,
              reason: '$tag comfortable baseline',
            );
          }
          for (int col = 0; col < 7; col++) {
            final String upper = grid[col].date;
            final String lower = grid[7 + col].date;
            // 今天格的 1px 柔环让内容区再内缩 1px（与 B98 判据 10 同源）⇒
            // 若下方一格是今天，日号槽位顶差 = 格高 + 1。
            final double expectedNumberDelta =
                expected + (lower == _today ? 1 : 0);
            expect(
              _numberSlotTop(tester, lower) - _numberSlotTop(tester, upper),
              expectedNumberDelta,
              reason: '$tag col $col row delta ($upper -> $lower)',
            );
            final double cellDelta =
                tester.getRect(find.byKey(ValueKey('day-$lower'))).top -
                tester.getRect(find.byKey(ValueKey('day-$upper'))).top;
            expect(
              cellDelta,
              expected,
              reason: '$tag col $col cell row delta',
            );
            expect(
              tester.getSize(find.byKey(ValueKey('day-$upper'))).height,
              expected,
              reason: '$tag $upper cell height',
            );
          }
        }
      }
    },
  );

  // ------------------------------------------------------------ 判据 5 ----
  testWidgets(
    'B100 criterion 5: zero RenderFlex overflow across 3 densities x 2 languages',
    (WidgetTester tester) async {
      for (final DensityProfile density in DensityProfile.values) {
        for (final AppLanguage language in <AppLanguage>[
          AppLanguage.zh,
          AppLanguage.en,
        ]) {
          await _pump(tester, density: density, language: language);
          expect(
            tester.takeException(),
            isNull,
            reason: '${density.name}/${language.name} overflow',
          );
        }
      }
    },
  );

  // ------------------------------------------------------------ 判据 6 ----
  test('B100 criterion 6: four calendar colour tokens pinned per six palettes', () {
    final List<(String, ThemeTokens)> variants = <(String, ThemeTokens)>[
      ('light-ink', ThemeTokens.light),
      ('light-green', ThemeTokens.lightFor(AppAccent.green)),
      ('light-blue', ThemeTokens.lightFor(AppAccent.blue)),
      ('dark-ink', ThemeTokens.dark),
      ('dark-green', ThemeTokens.darkFor(AppAccent.green)),
      ('dark-blue', ThemeTokens.darkFor(AppAccent.blue)),
    ];
    const Map<String, (String, String, String, String)> expected =
        <String, (String, String, String, String)>{
      'light-ink': ('#F9F5F3', '#F0EFE8', '#8F8474', '#75695B'),
      'light-green': ('#F6FAF2', '#F1F2EB', '#808A76', '#656F5B'),
      'light-blue': ('#F4F7FD', '#EDF1F6', '#7C8899', '#616D81'),
      'dark-ink': ('#1D1917', '#211D18', '#7C7468', '#A8A093'),
      'dark-green': ('#181E14', '#1C2216', '#757C6E', '#9EA494'),
      'dark-blue': ('#17191D', '#1A1D21', '#737C87', '#96A0AC'),
    };
    for (final (String name, ThemeTokens t) in variants) {
      final (String cell, String today, String ring, String badge) =
          expected[name]!;
      expect(_hex(t.calendarCellFill), cell, reason: '$name calendarCellFill');
      expect(_hex(t.calendarTodayFill), today, reason: '$name calendarTodayFill');
      expect(_hex(t.calendarTodayRing), ring, reason: '$name calendarTodayRing');
      expect(
        _hex(t.calendarTodayBadge),
        badge,
        reason: '$name calendarTodayBadge',
      );
    }
  });
}
