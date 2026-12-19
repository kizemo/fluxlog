// =============================================================================
// B98 · W2：桌面日历三处视觉修复（星期标题行呼吸 / 今日标记柔化 / 日卡低对比底色）
// =============================================================================
// B99 · W2 续：今日标记**拆成两个语义** —— 今日格描边 `calendarTodayRing`、
// 「今」角标底色 `calendarTodayBadge`（角标是**字载体**，要压得住反白字；
// 描边是**线**，要浅而细）。判据 8 随之改判，其余判据语义不变。
//
// 覆盖派工书 `docs\b98-dispatch-w2-calendar-visual.md` §5 的十条判据：
//
//   1. 星期标题行底边 ↔ 第一行日卡顶边的垂直间距 **≥ 8px**（三档密度各一次，
//      且等于 `calendarWeekHeaderGap + 1 + calendarWeekHeaderLineGap`
//      —— B100 把细线拆成独立 1px 后，标题↔网格 = 两段留白 + 线本身）；
//   2. 今日格描边色 == `tokens.calendarTodayRing`，且 **≠** `tokens.ink`
//      （浅色 + 深色各一次）；
//   3. 今日格底色 == `tokens.calendarTodayFill`；
//   4. 本月**无记录**格底色 == `tokens.calendarCellFill`；**补白格**底色 == `null`；
//   5. 本月**有记录**格底色仍 ∈ {`calendarWash1..4`}（闭合档位编码没被新底色吞掉）；
//   6. `calendarTodayRing` 对 `calendarTodayFill` 对比度 ≥ **3:1**（浅 / 深两套）；
//   7. `calendarCellFill` 对 `paper` 对比度 ∈ **[1.01, 1.12]**；
//      `ink` / `ink2` / `meta` / `faint` 落在 `calendarCellFill` 上 **≥ 4.5:1**
//      （浅 / 深两套）；
//   8. 「今」badge 底色 == `tokens.calendarTodayBadge`，且 **≠** `tokens.calendarTodayRing`；
//   9. 零 RenderFlex 溢出 + 中文态格高 97/107/117、英文态 84/92/100
//      （三档密度 × 两语言；B100 新基线）；
//  10. 竖向对齐不回归：42 格农历行同一基线（0.01 容差，复用 B97 判据 4 的写法）；
//  11. 鉴别力兜底：整月逐格扫 —— 只有今天有框、环色恒为 ring 令牌；补白格恒为
//      `null`；本月格恒有底色。
//
// 对比度口径**照抄既有装置**：`src\theme\contrast.dart` 的 `contrastRatio`
// （W1 的 `b98_theme_tokens_test.dart` 用的就是同一个函数，本文件不另造一套）。
//
// 坑 51：desktop 测试不预载字体 ⇒ 一律断言结构与几何矩形，不比字形 / 像素。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/contrast.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/theme/theme_tokens.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

/// 主 fixture 月份。
const String _month = '2026-11';

/// 今天（2026-11-03 是周二 —— 工作日，不与周末弱化那条通道撞车）。
const String _today = '2026-11-03';

/// 四档洗底各一天（闭 1 / 2 / 3 / 4 段）。
const String _wash1 = '2026-11-09';
const String _wash2 = '2026-11-10';
const String _wash3 = '2026-11-11';
const String _wash4 = '2026-11-12';

/// 有记录但**闭 0 段**的一天（闭 0 段没有洗底档位 ⇒ 落回中性底色）。
const String _zeroClosed = '2026-11-04';

/// 完全没有摘要的一天（本月格、无记录 ⇒ 中性底色）。
const String _plain = '2026-11-16';

/// 未来日（本月格、无记录 ⇒ 中性底色；日号仍是 `faint`）。
const String _future = '2026-11-20';

const List<CalendarDaySummary> _days = <CalendarDaySummary>[
  // 今天：闭 1 段（计划段全做满）—— 今天底色**优先于**洗底（D9）。
  CalendarDaySummary(date: _today, planDone: 1, planTotal: 1),
  // 闭 0 段但有记录：有计划、一件没做。
  CalendarDaySummary(date: _zeroClosed, planTotal: 3),
  // 闭 1 段：只有心态。
  CalendarDaySummary(date: _wash1, moodAverage: 4),
  // 闭 2 段：心态 + 复盘。
  CalendarDaySummary(date: _wash2, moodAverage: 4, reviewDone: true),
  // 闭 3 段：心态 + 复盘 + 回填（计划没全做完 ⇒ 计划段不闭）。
  CalendarDaySummary(
    date: _wash3,
    planDone: 1,
    planTotal: 2,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  // 闭 4 段：四段全闭。
  CalendarDaySummary(
    date: _wash4,
    planDone: 1,
    planTotal: 1,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  // 未来日。
  CalendarDaySummary(date: _future, future: true),
];

/// 把月视图渲染出来。
Future<void> _pump(
  WidgetTester tester, {
  DensityProfile density = DensityProfile.comfortable,
  bool dark = false,
  AppLanguage language = AppLanguage.zh,
  String month = _month,
  List<CalendarDaySummary> days = _days,
  String today = _today,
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
              month: month,
              days: days,
              today: today,
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await tester.pumpAndSettle();
}

/// 某一格最外层那个 `Container` 的装饰（底色与描边都挂在它身上）。
BoxDecoration _decoration(WidgetTester tester, String date) {
  final Container box = tester.widget<Container>(
    find
        .descendant(
          of: find.byKey(ValueKey('day-$date')),
          matching: find.byType(Container),
        )
        .first,
  );
  return box.decoration! as BoxDecoration;
}

/// 某一格某一行的顶边。
double _rowTop(WidgetTester tester, String date, String rowKey) => tester
    .getRect(
      find.descendant(
        of: find.byKey(ValueKey('day-$date')),
        matching: find.byKey(ValueKey(rowKey)),
      ),
    )
    .top;

/// 某一格的顶边。
double _cellTop(WidgetTester tester, String date) =>
    tester.getRect(find.byKey(ValueKey('day-$date'))).top;

/// 星期标题行（表头）的底边。
///
/// 表头**没有** key ⇒ 用「第一个星期短名」反查它所在的 `Row`（表头行是那行
/// 标签最近的 `Row` 祖先）。先断言该文案全树唯一，量错对象就直接判红。
double _weekHeaderBottom(WidgetTester tester, AppLanguage language) {
  final String first = AppLocalizations.forLanguage(
    language,
  ).calendarWeekdaysShort.first;
  final Finder label = find.text(first);
  expect(label, findsOneWidget, reason: '星期短名「$first」必须唯一');
  final Finder row = find
      .ancestor(of: label, matching: find.byType(Row))
      .first;
  return tester.getRect(row).bottom;
}

/// 「今」badge 的装饰。
BoxDecoration _badgeDecoration(WidgetTester tester, String date) {
  final DecoratedBox badge = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(const ValueKey('calendar-today-badge')),
    ),
  );
  return badge.decoration as BoxDecoration;
}

/// 当前主题下的令牌表（浅 / 深两套）。
ThemeTokens _tokensOf(bool dark) => dark ? ThemeTokens.dark : ThemeTokens.light;

void main() {
  // ------------------------------------------------------------ 判据 1 ----
  testWidgets('判据 1：星期标题行与日卡网格之间的垂直间距 ≥ 8px（三档密度）', (
    WidgetTester tester,
  ) async {
    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
    expect(grid.length, 42, reason: '月历是 6×7 的网格');
    final String firstCell = grid.first.date;

    for (final DensityProfile density in DensityProfile.values) {
      await _pump(tester, density: density);

      final double headerBottom = _weekHeaderBottom(tester, AppLanguage.zh);
      final double gridTop = tester
          .getRect(find.byKey(ValueKey('day-$firstCell')))
          .top;
      final double gap = gridTop - headerBottom;
      expect(
        gap,
        greaterThanOrEqualTo(8),
        reason: '${density.name} 标题行↔网格间距',
      );
      // 间距只由密度令牌给出（不许在 widget 里写死像素）。
      // B100：细线拆成独立 1px 后，标题↔网格 = 标题↔细线 + 1px 线 + 细线↔网格。
      expect(
        gap,
        closeTo(
          density.calendarWeekHeaderGap +
              1 +
              density.calendarWeekHeaderLineGap,
          0.01,
        ),
        reason: '${density.name} 间距必须等于两段密度留白 + 1px 细线',
      );
    }
  });

  // ------------------------------------------------------------ 判据 2 ----
  testWidgets('判据 2：今日格描边色 == calendarTodayRing 且 ≠ ink（浅 / 深各一次）', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(tester, dark: dark);

      final ThemeTokens t = _tokensOf(dark);
      final Border border = _decoration(tester, _today).border! as Border;
      expect(border.isUniform, isTrue, reason: tag);
      expect(border.top.color, t.calendarTodayRing, reason: '$tag 今日环色');
      expect(border.top.color, isNot(t.ink), reason: '$tag 今日环不许是纯墨');
      expect(border.top.width, 1, reason: '$tag 环宽');
    }
  });

  // ------------------------------------------------------------ 判据 3 ----
  testWidgets('判据 3：今日格底色 == calendarTodayFill（浅 / 深各一次）', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(tester, dark: dark);

      final ThemeTokens t = _tokensOf(dark);
      final Color? fill = _decoration(tester, _today).color;
      expect(fill, t.calendarTodayFill, reason: '$tag 今日底色');
      // 今日底必须与普通日卡底区分开（两套底色不许撞成同一个值）。
      expect(fill, isNot(t.calendarCellFill), reason: '$tag 今日底 ≠ 普通卡底');
    }
  });

  // ------------------------------------------------------------ 判据 4 ----
  testWidgets('判据 4：本月无记录格底色 == calendarCellFill，补白格底色 == null', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    final ThemeTokens t = ThemeTokens.light;

    // 本月格 + 无记录 ⇒ 中性低对比底色。
    expect(_decoration(tester, _plain).color, t.calendarCellFill, reason: _plain);
    expect(
      _decoration(tester, _future).color,
      t.calendarCellFill,
      reason: '未来日本月格也铺底（$_future）',
    );
    // 有记录但闭 0 段：没有洗底档位 ⇒ 落回中性底（不许冒充某一档洗底）。
    expect(
      _decoration(tester, _zeroClosed).color,
      t.calendarCellFill,
      reason: '闭 0 段落回中性底（$_zeroClosed）',
    );

    // 补白格（不属于本月）保持纸色 ⇒ 底色是 null。
    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
    final List<String> padding = <String>[
      for (final CalendarCell cell in grid)
        if (!cell.inMonth) cell.date,
    ];
    expect(padding, isNotEmpty, reason: '2026-11 的网格首末周必有补白格');
    for (final String date in padding) {
      expect(_decoration(tester, date).color, isNull, reason: '补白格 $date');
    }
  });

  // ------------------------------------------------------------ 判据 5 ----
  testWidgets('判据 5：本月有记录格底色仍 ∈ {calendarWash1..4}（闭合档位没被吞掉）', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    final ThemeTokens t = ThemeTokens.light;

    final Map<String, Color> expected = <String, Color>{
      _wash1: t.calendarWash1,
      _wash2: t.calendarWash2,
      _wash3: t.calendarWash3,
      _wash4: t.calendarWash4,
    };
    for (final MapEntry<String, Color> entry in expected.entries) {
      final Color? color = _decoration(tester, entry.key).color;
      expect(color, entry.value, reason: '${entry.key} 的洗底档位');
      expect(
        color,
        isNot(t.calendarCellFill),
        reason: '${entry.key} 不许被中性底吞掉',
      );
    }

    // 四档洗底互不相同（档位编码仍然是可辨的层级）。
    expect(
      <Color>{
        t.calendarWash1,
        t.calendarWash2,
        t.calendarWash3,
        t.calendarWash4,
      }.length,
      4,
      reason: '四档洗底必须两两不同',
    );
  });

  // ------------------------------------------------------------ 判据 6 ----
  testWidgets('判据 6：calendarTodayRing 对 calendarTodayFill 对比度 ≥ 3:1（浅 / 深两套）', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(tester, dark: dark);

      final ThemeTokens t = _tokensOf(dark);
      final double onToday = contrastRatio(
        t.calendarTodayRing,
        t.calendarTodayFill,
      );
      expect(
        onToday,
        greaterThanOrEqualTo(3.0),
        reason: '$tag ring/today=$onToday',
      );
      // 环线在**实际渲染**的今日格底色上也要够（渲染底色 = 令牌值，双保险）。
      final Color fill = _decoration(tester, _today).color!;
      final double rendered = contrastRatio(t.calendarTodayRing, fill);
      expect(
        rendered,
        greaterThanOrEqualTo(3.0),
        reason: '$tag ring/rendered=$rendered',
      );
    }
  });

  // ------------------------------------------------------------ 判据 7 ----
  testWidgets('判据 7：calendarCellFill 对 paper ∈ [1.01,1.12]，四类墨色落在它上面 ≥ 4.5:1', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(tester, dark: dark);

      final ThemeTokens t = _tokensOf(dark);
      final double cellPaper = contrastRatio(t.calendarCellFill, t.paper);
      expect(
        cellPaper,
        greaterThanOrEqualTo(1.01),
        reason: '$tag cell/paper=$cellPaper',
      );
      expect(
        cellPaper,
        lessThanOrEqualTo(1.12),
        reason: '$tag cell/paper=$cellPaper',
      );
      for (final (String label, Color fg) in <(String, Color)>[
        ('ink', t.ink),
        ('ink2', t.ink2),
        ('meta', t.meta),
        ('faint', t.faint),
      ]) {
        final double cr = contrastRatio(fg, t.calendarCellFill);
        expect(
          cr,
          greaterThanOrEqualTo(4.5),
          reason: '$tag $label on cell=$cr',
        );
      }
    }
  });

  // ------------------------------------------------------------ 判据 8 ----
  testWidgets('判据 8：「今」badge 底色 == calendarTodayBadge 且 ≠ calendarTodayRing（浅 / 深各一次）', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(tester, dark: dark);

      final ThemeTokens t = _tokensOf(dark);
      final BoxDecoration badge = _badgeDecoration(tester, _today);
      expect(badge.color, t.calendarTodayBadge, reason: '$tag badge 底色');
      // B99：描边与角标是**两个语义** —— badge 底色不许回退成描边色
      // （角标是字载体，描边是线；共用一个值就压不住反白字）。
      expect(
        badge.color,
        isNot(t.calendarTodayRing),
        reason: '$tag badge 底色 ≠ 描边色',
      );
      expect(badge.color, isNot(t.ink), reason: '$tag badge 不许是纯墨');

      // badge 只挂在今天这一格上。
      expect(
        find.byKey(const ValueKey('calendar-today-badge')),
        findsOneWidget,
        reason: tag,
      );
    }
  });

  // ------------------------------------------------------------ 判据 9 ----
  testWidgets('判据 9：零 RenderFlex 溢出 + 中文态 97/107/117、英文态 84/92/100', (
    WidgetTester tester,
  ) async {
    for (final DensityProfile density in DensityProfile.values) {
      for (final AppLanguage language in <AppLanguage>[
        AppLanguage.zh,
        AppLanguage.en,
      ]) {
        await _pump(tester, density: density, language: language);

        final Finder cell = find.byKey(ValueKey('day-$_wash4'));
        expect(cell, findsOneWidget, reason: '${density.name}/${language.name}');
        expect(
          tester.getSize(cell).height,
          language == AppLanguage.zh
              ? density.calendarCellExtentWithLunar
              : density.calendarCellExtent,
          reason: '${density.name}/${language.name} 格高',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${density.name}/${language.name} 零溢出',
        );
      }
    }
  });

  // ----------------------------------------------------------- 判据 10 ----
  testWidgets('判据 10：42 格农历行同一基线（竖向对齐不回归）', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    final DensityProfile d = DensityProfile.comfortable;
    // 格内固定偏移：格顶 → 内容列（+padV）→ 日号行（+daySize）→ 农历行。
    final double lunarOffset = d.calendarCellPadV + d.calendarDaySize;

    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
    expect(grid.length, 42);
    for (final CalendarCell cell in grid) {
      final double offset =
          _rowTop(tester, cell.date, 'calendar-lunar-row') -
          _cellTop(tester, cell.date);
      expect(
        offset,
        closeTo(cell.isToday ? lunarOffset + 1 : lunarOffset, 0.01),
        reason: '农历行错位：${cell.date}',
      );
    }
  });

  // ----------------------------------------------------------- 判据 11 ----
  testWidgets('判据 11（鉴别力兜底）：整月逐格扫 —— 框、环色、底色三态恒定', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    final ThemeTokens t = ThemeTokens.light;
    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);

    int bordered = 0;
    for (final CalendarCell cell in grid) {
      final BoxDecoration deco = _decoration(tester, cell.date);
      if (cell.isToday) {
        bordered++;
        expect(deco.border, isNotNull, reason: '今天必须有环：${cell.date}');
        final Border border = deco.border! as Border;
        expect(border.top.color, t.calendarTodayRing, reason: cell.date);
        expect(deco.color, t.calendarTodayFill, reason: cell.date);
      } else {
        expect(deco.border, isNull, reason: '除今天外不许有框：${cell.date}');
        if (cell.inMonth) {
          expect(
            deco.color,
            isNotNull,
            reason: '本月格必须有底色：${cell.date}',
          );
          expect(
            deco.color,
            isNot(t.ink),
            reason: '格底色不许是纯墨：${cell.date}',
          );
        } else {
          expect(deco.color, isNull, reason: '补白格保持纸色：${cell.date}');
        }
      }
    }
    expect(bordered, 1, reason: '全月只允许今天这一格有框');
  });
}
