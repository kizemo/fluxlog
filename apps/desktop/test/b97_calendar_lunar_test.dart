// =============================================================================
// B97 · 桌面日历：格内农历行 + 四类文本字号/颜色分层 + 跨格垂直对齐
// =============================================================================
// 覆盖派工书 `docs\b97-dispatch-w2-calendar-cell.md` §4 的八条判据：
//
//   1. 中文态格内有**农历行**（独立的一行），文本 = `lunarDayLabel(该格日期)`；
//   2. 英文态**没有**农历行，格高仍是 `calendarCellExtent`（84 / 92 / 100）；
//   3. 中文态格高 = `calendarCellExtentWithLunar`（97 / 107 / 117），三档密度
//      各验一次，且零 RenderFlex 溢出；
//   4. 跨格垂直对齐：有节日 / 无节日 / 有纪念日 / 无纪念日 / **补白格**这五类格
//      的农历行顶边落在同一基线（容差 0.01），节日行 / 纪念日行 / 脊线同理；
//   5. 四类文本的**字号**两两不同且顺序 = 日号 > 节日 > 农历 > 纪念日；
//      **墨色**两两不同且顺序 = `ink` > `ink2` > `meta` > `faint`
//      （浅色 / 深色两套色板各验一次）；
//   6. 农历月首日显示**月名**（含闰月的「闰」前缀）；
//   7. 越界年份（1899 / 2101）不崩，农历槽位留空；
//   8. 红样本：去掉农历行（或把农历字号改成与节日相同）⇒ 判据转红；
//      恢复后转绿（过程见本棒回报）。
//
// 坑 51：desktop 测试不预载字体 ⇒ 一律断言结构与几何矩形，不比字形 / 像素。
//
// 农历标签的期望值**一律从 `core_data` 取**（不手抄）：农历表换版本后，
// 手抄的「初一」会跟着红，而从 `lunarDayLabel` / `solarToLunar` 取的期望值
// 永远是同一份口径。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

/// 主fixture 月份。
const String _month = '2026-11';

/// 今天（2026-11-03 是周二 —— 工作日，不与周末弱化那条通道撞车）。
const String _today = '2026-11-03';

/// 四类文本齐备的一天：有记录 + 有节日 + 有纪念日 + 有农历。
///
/// 工作日 + 有记录 ⇒ 日号是 `ink`（不是 `faint` / `meta`），判据 5 才能
/// 把「日号 / 节日 / 农历 / 纪念日」四行的墨色排成一列递减。
const String _busy = '2026-11-05';

/// 只有节日的一天。
const String _festivalOnly = '2026-11-06';

/// 只有纪念日的一天。
const String _contactOnly = '2026-11-09';

/// 什么都没有的一天（但**有记录** ⇒ 脊线照画，槽位高度才可比）。
const String _plain = '2026-11-10';

/// 参与基线对比的摘要（有记录 ⇒ 脊线块出现）。
const List<CalendarDaySummary> _days = <CalendarDaySummary>[
  CalendarDaySummary(date: _today, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _busy, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _festivalOnly, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _contactOnly, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _plain, planDone: 1, planTotal: 1),
];

// --- 跨格垂直对齐用的第二套 fixture（2026-06）------------------------------
//
// 选 2026-06 是因为 2026-06-01 是**周一** ⇒ 42 格 = 06-01..07-12，第 5 周
// （06-29 起）里既有**本月格**又有**补白格**（07-01..07-05）
// ⇒ 「补白格与本月格落在同一基线」可以直接量绝对 y，不必绕。
const String _alignMonth = '2026-06';

/// 今天的格（带 1px 墨环 ⇒ 内容列比别的格内缩 1px，判定时单独算）。
const String _alignToday = '2026-06-10';

/// 有节日 + 有纪念日 + 有记录。
const String _alignBusy = '2026-06-29';

/// 有节日 + 无纪念日 + 有记录。
const String _alignFestivalOnly = '2026-06-30';

/// 无节日 + 有纪念日 + 有记录。
const String _alignContactOnly = '2026-06-09';

/// 无节日 + 无纪念日 + 有记录。
const String _alignPlain = '2026-06-16';

/// **补白格**（2026-06 的最后一周，落在 7 月）。
const String _alignPadding = '2026-07-01';

const List<CalendarDaySummary> _alignDays = <CalendarDaySummary>[
  CalendarDaySummary(date: _alignToday, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _alignBusy, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _alignFestivalOnly, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _alignContactOnly, planDone: 1, planTotal: 1),
  CalendarDaySummary(date: _alignPlain, planDone: 1, planTotal: 1),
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
        theme: dark
            ? AppTheme.dark(density)
            : AppTheme.light(density),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarMonthView(
              month: month,
              days: days,
              today: today,
              festivalLabels: festivalLabels,
              contactLabels: contactLabels,
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await tester.pumpAndSettle();
}

/// 某一格的顶边。
double _cellTop(WidgetTester tester, String date) =>
    tester.getRect(find.byKey(ValueKey('day-$date'))).top;

/// 某一格内容列（格内那棵 `Column`）的子部件列表。
///
/// **不能**拿内容列的总高当「槽位占没占满」的证据：内容列被格子的紧约束
/// **拉伸**到满格高（今天格另扣 2px 墨环内缩），量不出各槽位的真实高度。
/// 子部件列表才看得出「日号行 + 农历行 + 节日槽 + 纪念日槽」这四件在不在、
/// 各占多高。
List<Widget> _columnChildren(WidgetTester tester, String date) => tester
    .widget<Column>(
      find
          .descendant(
            of: find.byKey(ValueKey('day-$date')),
            matching: find.byType(Column),
          )
          .first,
    )
    .children;

/// 某一格内某一行（按 key）的顶边。
double _rowTop(WidgetTester tester, String date, String rowKey) => tester
    .getRect(
      find.descendant(
        of: find.byKey(ValueKey('day-$date')),
        matching: find.byKey(ValueKey(rowKey)),
      ),
    )
    .top;

/// 某一格脊线的顶边。
double _spineTop(WidgetTester tester, String date) => tester
    .getRect(
      find.descendant(
        of: find.byKey(ValueKey('day-$date')),
        matching: find.byKey(const ValueKey('calendar-spine')),
      ),
    )
    .top;

/// 某一格里某段文字的 `Text` 控件。
Text _text(WidgetTester tester, String date, String text) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey('day-$date')),
        matching: find.text(text),
      ),
    );

/// 墨色强度：离纸色越远 = 墨色越重。
///
/// 浅色档 = 越暗越重，深色档 = 越亮越重 ⇒ 用「亮度差」的绝对值统一量，
/// 免得判据把方向写死（换 palette 就要改测试）。
double _inkStrength(ThemeTokens t, Color color) =>
    (color.computeLuminance() - t.paper.computeLuminance()).abs();

void main() {
  // ------------------------------------------------------------ 判据 1 ----
  testWidgets('判据 1：中文态格内有农历行，文本 = lunarDayLabel(该格日期)', (
    WidgetTester tester,
  ) async {
    // 给「四类文本齐备」的那一天备上节日与纪念日标签（判据 1 要逐行核对）。
    await _pump(
      tester,
      festivalLabels: <String, List<String>>{
        _busy: <String>['元旦'],
      },
      contactLabels: <String, List<String>>{
        _busy: <String>['张三·生日'],
      },
    );

    // 整月逐格核对：农历文本 = core_data 的口径（期望值**从 core_data 取**）。
    final List<CalendarCell> grid = buildMonthGrid(_month, today: _today);
    expect(grid.length, 42, reason: '月历是 6×7 的网格');

    for (final CalendarCell cell in grid) {
      final Finder row = find.descendant(
        of: find.byKey(ValueKey('day-${cell.date}')),
        matching: find.byKey(const ValueKey('calendar-lunar-row')),
      );
      expect(row, findsOneWidget, reason: '缺农历行：${cell.date}');

      final String expected = lunarDayLabel(parseIsoDate(cell.date)!);
      expect(expected, isNotEmpty, reason: '2026 年的农历标签不该为空');
      expect(
        find.descendant(
          of: find.byKey(ValueKey('day-${cell.date}')),
          matching: find.text(expected),
        ),
        findsOneWidget,
        reason: '农历文本与 core_data 口径不符：${cell.date}',
      );
    }

    // 农历行必须是**独立的一行**，不许塞进节日行 / 纪念日行：
    // 三行各自独立成行，且农历文本**只**在农历行里。
    final String lunarText = lunarDayLabel(parseIsoDate(_busy)!);
    final Finder busy = find.byKey(ValueKey('day-$_busy'));
    final Finder lunarRow = find.descendant(
      of: busy,
      matching: find.byKey(const ValueKey('calendar-lunar-row')),
    );
    final Finder festivalRow = find.descendant(
      of: busy,
      matching: find.byKey(const ValueKey('calendar-festival-row')),
    );
    final Finder contactRow = find.descendant(
      of: busy,
      matching: find.byKey(const ValueKey('calendar-contact-row')),
    );
    expect(lunarRow, findsOneWidget);
    expect(festivalRow, findsOneWidget);
    expect(contactRow, findsOneWidget);
    // 农历文本只在农历行里，节日行 / 纪念日行里没有它。
    expect(
      find.descendant(of: lunarRow, matching: find.text(lunarText)),
      findsOneWidget,
      reason: '农历文本必须落在自己的那一行里',
    );
    expect(
      find.descendant(of: festivalRow, matching: find.text(lunarText)),
      findsNothing,
      reason: '农历文本不许塞进节日行',
    );
    expect(
      find.descendant(of: contactRow, matching: find.text(lunarText)),
      findsNothing,
      reason: '农历文本不许塞进纪念日行',
    );
  });

  // ------------------------------------------------------------ 判据 2 ----
  testWidgets('判据 2：英文态没有农历行，格高仍是 calendarCellExtent', (
    WidgetTester tester,
  ) async {
    for (final DensityProfile density in DensityProfile.values) {
      await _pump(tester, density: density, language: AppLanguage.en);

      expect(
        find.byKey(const ValueKey('calendar-lunar-row')),
        findsNothing,
        reason: '${density.name} 英文态不许有农历行',
      );
      final Finder cell = find.byKey(ValueKey('day-$_busy'));
      expect(cell, findsOneWidget, reason: density.name);
      expect(
        tester.getSize(cell).height,
        density.calendarCellExtent,
        reason: '${density.name} 英文态格高不许变',
      );
      expect(tester.takeException(), isNull, reason: density.name);
    }
  });

  // ------------------------------------------------------------ 判据 3 ----
  testWidgets('判据 3：中文态格高 = calendarCellExtentWithLunar（三档），零溢出', (
    WidgetTester tester,
  ) async {
    for (final DensityProfile density in DensityProfile.values) {
      await _pump(
        tester,
        density: density,
        festivalLabels: <String, List<String>>{
          _busy: <String>['春节、元宵节、龙抬头'],
        },
        contactLabels: <String, List<String>>{
          _busy: <String>['欧阳某某·结婚纪念日'],
        },
      );

      final Finder cell = find.byKey(ValueKey('day-$_busy'));
      expect(cell, findsOneWidget, reason: density.name);
      expect(
        tester.getSize(cell).height,
        density.calendarCellExtentWithLunar,
        reason: '${density.name} 中文态格高',
      );
      expect(tester.takeException(), isNull, reason: '${density.name} 零溢出');
    }
  });

  // ------------------------------------------------------------ 判据 4 ----
  testWidgets('判据 4：农历行 / 节日行 / 纪念日行 / 脊线在整张月历里同一基线', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      month: _alignMonth,
      days: _alignDays,
      today: _alignToday,
      festivalLabels: <String, List<String>>{
        _alignBusy: <String>['元旦'],
        _alignFestivalOnly: <String>['中秋'],
      },
      contactLabels: <String, List<String>>{
        _alignBusy: <String>['张三·生日'],
        _alignContactOnly: <String>['李四·生日'],
      },
    );

    final DensityProfile d = DensityProfile.comfortable;
    // 格内固定偏移：格顶 → 内容列（+padV）→ 日号行（+daySize）→ 农历行
    // （+subRow）→ 节日行（+subRow）→ 纪念日行（+subRow）。
    final double lunarOffset = d.calendarCellPadV + d.calendarDaySize;
    final double festivalOffset = lunarOffset + d.calendarSubRowExtent;
    final double contactOffset = festivalOffset + d.calendarSubRowExtent;
    final double spineOffset =
        contactOffset +
        d.calendarSubRowExtent +
        AppTokens.calendarStackGap +
        AppTokens.calendarGapLineHeight +
        AppTokens.calendarGapLineGap;

    // ① 农历行：**整月 42 格**（含补白格）都落在同一相对位置。
    //    今天那格多 1px —— 那是墨环描边的内缩（B96 已备案），单独算。
    for (final CalendarCell cell in buildMonthGrid(
      _alignMonth,
      today: _alignToday,
    )) {
      final double offset =
          _rowTop(tester, cell.date, 'calendar-lunar-row') -
          _cellTop(tester, cell.date);
      expect(
        offset,
        closeTo(cell.isToday ? lunarOffset + 1 : lunarOffset, 0.01),
        reason: '农历行错位：${cell.date}',
      );
    }

    // ② 节日行：在农历行**之下**一格。
    for (final String date in <String>[_alignBusy, _alignFestivalOnly]) {
      expect(
        _rowTop(tester, date, 'calendar-festival-row') -
            _cellTop(tester, date),
        closeTo(festivalOffset, 0.01),
        reason: '节日行错位：$date',
      );
    }

    // ③ 纪念日行：在节日行**之下**一格。
    for (final String date in <String>[_alignBusy, _alignContactOnly]) {
      expect(
        _rowTop(tester, date, 'calendar-contact-row') -
            _cellTop(tester, date),
        closeTo(contactOffset, 0.01),
        reason: '纪念日行错位：$date',
      );
    }

    // ④ 脊线：在纪念日行之下（位置恒定，不因有没有节日 / 纪念日而变）。
    for (final String date in <String>[
      _alignBusy,
      _alignFestivalOnly,
      _alignContactOnly,
      _alignPlain,
    ]) {
      expect(
        _spineTop(tester, date) - _cellTop(tester, date),
        closeTo(spineOffset, 0.01),
        reason: '脊线错位：$date',
      );
    }

    // ⑤ **补白格也占满同一组槽位**：内容列 = 日号行 + 农历行 + 节日槽 +
    //    纪念日槽（空槽也占高）。少了任何一槽，补白格的下面几行就会整体上移。
    //    （量的是内容列的**子部件**，不是内容列总高 —— 后者被拉伸到满格高。）
    final List<Widget> paddingChildren = _columnChildren(tester, _alignPadding);
    expect(
      paddingChildren.length,
      4,
      reason: '补白格 = 日号行 + 农历行 + 节日槽 + 纪念日槽',
    );
    for (final Widget child in paddingChildren.skip(1)) {
      expect(
        (child as SizedBox).height,
        closeTo(d.calendarSubRowExtent, 0.01),
        reason: '补白格的副文本槽位高度',
      );
    }
    // 本月格（有记录 ⇒ 额外一条脊线块）的前四件与补白格同构。
    final List<Widget> plainChildren = _columnChildren(tester, _alignPlain);
    expect(
      plainChildren.length,
      greaterThanOrEqualTo(4),
      reason: '本月格至少要有「日号 + 三行副文本槽」',
    );
    for (int i = 1; i < 4; i++) {
      expect(
        (plainChildren[i] as SizedBox).height,
        closeTo(d.calendarSubRowExtent, 0.01),
        reason: '本月格的第 $i 个副文本槽位高度',
      );
    }

    // ⑥ **同一周内**（2026-06 第 5 周 = 06-29 · 06-30 · 07-01 … 07-05）：
    //    本月格与补白格的农历行**绝对 y** 逐字相等 ⇒ 首 / 末周不比中间的周
    //    矮一截。
    final double busyLunar = _rowTop(tester, _alignBusy, 'calendar-lunar-row');
    for (final String date in <String>[
      _alignFestivalOnly,
      _alignPadding,
      '2026-07-02',
      '2026-07-03',
      '2026-07-04',
      '2026-07-05',
    ]) {
      expect(
        _rowTop(tester, date, 'calendar-lunar-row'),
        closeTo(busyLunar, 0.01),
        reason: '同一周内农历行不在同一基线：$date',
      );
    }

    // ⑦ 顺序：日号 < 农历 < 节日 < 纪念日 < 脊线。
    expect(
      _rowTop(tester, _alignBusy, 'calendar-lunar-row'),
      lessThan(_rowTop(tester, _alignBusy, 'calendar-festival-row')),
    );
    expect(
      _rowTop(tester, _alignBusy, 'calendar-festival-row'),
      lessThan(_rowTop(tester, _alignBusy, 'calendar-contact-row')),
    );
    expect(
      _rowTop(tester, _alignBusy, 'calendar-contact-row'),
      lessThan(_spineTop(tester, _alignBusy)),
    );
  });

  // ------------------------------------------------------------ 判据 5 ----
  testWidgets('判据 5：四类文本的字号与墨色两两不同且严格递减（浅色 / 深色各一次）', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      final String tag = dark ? '深色' : '浅色';
      await _pump(
        tester,
        dark: dark,
        festivalLabels: <String, List<String>>{
          _busy: <String>['元旦'],
        },
        contactLabels: <String, List<String>>{
          _busy: <String>['张三·生日'],
        },
      );

      final ThemeTokens t = dark ? ThemeTokens.dark : ThemeTokens.light;
      final DensityProfile d = DensityProfile.comfortable;

      final Text day = _text(tester, _busy, '5');
      final Text festival = _text(tester, _busy, '元旦');
      final Text contact = _text(tester, _busy, '张三·生日');
      final String lunarText = lunarDayLabel(parseIsoDate(_busy)!);
      final Text lunar = _text(tester, _busy, lunarText);

      // ① 字号：日号 > 节日 > 农历 > 纪念日，四档两两不等。
      final double daySize = day.style!.fontSize!;
      final double festivalSize = festival.style!.fontSize!;
      final double lunarSize = lunar.style!.fontSize!;
      final double contactSize = contact.style!.fontSize!;
      expect(daySize, greaterThan(festivalSize), reason: '$tag 日号 vs 节日');
      expect(festivalSize, greaterThan(lunarSize), reason: '$tag 节日 vs 农历');
      expect(lunarSize, greaterThan(contactSize), reason: '$tag 农历 vs 纪念日');
      expect(
        <double>{daySize, festivalSize, lunarSize, contactSize}.length,
        4,
        reason: '$tag 四档字号必须两两不同',
      );
      // 字号取自密度令牌（不许在 widget 里写死像素）。
      expect(daySize, d.calendarDaySize, reason: tag);
      expect(festivalSize, d.calendarFestivalTextSize, reason: tag);
      expect(lunarSize, d.calendarLunarTextSize, reason: tag);
      expect(contactSize, d.calendarSubTextSize, reason: tag);

      // ② 墨色：日号 `ink` > 节日 `ink2` > 农历 `meta` > 纪念日 `faint`。
      expect(day.style!.color, t.ink, reason: '$tag 日号墨色');
      expect(festival.style!.color, t.ink2, reason: '$tag 节日墨色');
      expect(lunar.style!.color, t.meta, reason: '$tag 农历墨色');
      expect(contact.style!.color, t.faint, reason: '$tag 纪念日墨色');
      expect(
        <Color>{
          day.style!.color!,
          festival.style!.color!,
          lunar.style!.color!,
          contact.style!.color!,
        }.length,
        4,
        reason: '$tag 四档墨色必须两两不同',
      );
      // ③ 顺序：离纸色越远 = 墨色越重，四档严格递减（浅色 / 深色同一顺序）。
      final double dayInk = _inkStrength(t, t.ink);
      final double festivalInk = _inkStrength(t, t.ink2);
      final double lunarInk = _inkStrength(t, t.meta);
      final double contactInk = _inkStrength(t, t.faint);
      expect(dayInk, greaterThan(festivalInk), reason: '$tag ink vs ink2');
      expect(festivalInk, greaterThan(lunarInk), reason: '$tag ink2 vs meta');
      expect(lunarInk, greaterThan(contactInk), reason: '$tag meta vs faint');

      // ④ 节日用 `ink2` + w600，**不用赭石**（赭石只承载「缺口 / 警示」）。
      expect(festival.style!.fontWeight, FontWeight.w600, reason: tag);
      expect(festival.style!.color, isNot(t.accent), reason: tag);
      expect(festival.style!.color, isNot(t.accentInk), reason: tag);
    }
  });

  // ------------------------------------------------------------ 判据 6 ----
  testWidgets('判据 6：农历月首日显示月名（闰月带「闰」前缀）', (
    WidgetTester tester,
  ) async {
    await _pump(tester);

    // 在 2026-11 里找出农历月首日（期望值从 core_data 取，不手抄）。
    String? monthStart;
    String? expected;
    for (int day = 1; day <= 30; day++) {
      final LunarDate lunar = solarToLunar(2026, 11, day);
      if (lunar.day == 1) {
        monthStart = '2026-11-${day.toString().padLeft(2, '0')}';
        expected = lunarMonthName(lunar.month, isLeapMonth: lunar.isLeapMonth);
        break;
      }
    }
    expect(monthStart, isNotNull, reason: '2026-11 应当有农历月首日');
    expect(expected, isNotNull);

    // core_data 的组合口径与月名口径一致。
    expect(lunarDayLabel(parseIsoDate(monthStart!)!), expected);
    // 格内显示的就是这个**月名**（不是「初一」）。
    expect(
      find.descendant(
        of: find.byKey(ValueKey('day-$monthStart')),
        matching: find.text(expected!),
      ),
      findsOneWidget,
      reason: '农历月首日必须显示月名',
    );
    expect(
      find.descendant(
        of: find.byKey(ValueKey('day-$monthStart')),
        matching: find.text(lunarDayName(1)),
      ),
      findsNothing,
      reason: '农历月首日不许显示日名',
    );

    // 闰月：2026 年若有闰月，它的月首日必须带「闰」前缀。
    String? leapStart;
    String? leapExpected;
    for (int month = 1; month <= 12 && leapStart == null; month++) {
      for (int day = 1; day <= 31; day++) {
        if (DateTime(2026, month, day).month != month) {
          continue;
        }
        final LunarDate lunar = solarToLunar(2026, month, day);
        if (lunar.day == 1 && lunar.isLeapMonth) {
          leapStart = '2026-${month.toString().padLeft(2, '0')}-'
              '${day.toString().padLeft(2, '0')}';
          leapExpected = lunarMonthName(lunar.month, isLeapMonth: true);
          break;
        }
      }
    }
    if (leapStart != null) {
      await _pump(
        tester,
        month: leapStart.substring(0, 7),
        days: const <CalendarDaySummary>[],
        today: _today,
      );
      expect(lunarDayLabel(parseIsoDate(leapStart)!), leapExpected);
      expect(leapExpected!.startsWith('闰'), isTrue, reason: '闰月带「闰」');
      expect(
        find.descendant(
          of: find.byKey(ValueKey('day-$leapStart')),
          matching: find.text(leapExpected),
        ),
        findsOneWidget,
        reason: '闰月首日必须显示「闰X月」',
      );
    }
  });

  // ------------------------------------------------------------ 判据 7 ----
  testWidgets('判据 7：越界年份不崩，农历槽位留空', (WidgetTester tester) async {
    for (final String month in <String>['1899-12', '2101-01']) {
      await _pump(
        tester,
        month: month,
        days: const <CalendarDaySummary>[],
        today: _today,
      );
      expect(
        find.byKey(const ValueKey('month-grid')),
        findsOneWidget,
        reason: month,
      );
      expect(tester.takeException(), isNull, reason: '$month 越界年份不许崩');
    }

    // 1899-12 的 42 格（1899-11-26..1900-01-06）**全部**越界 ⇒ 一个农历标签
    // 都没有，但**槽位仍然占满**（格高照旧、内容列仍是三行副文本）。
    await _pump(
      tester,
      month: '1899-12',
      days: const <CalendarDaySummary>[],
      today: _today,
    );
    expect(
      find.byKey(const ValueKey('calendar-lunar-row')),
      findsNothing,
      reason: '越界年份不许渲染农历文本',
    );
    final DensityProfile d = DensityProfile.comfortable;
    final List<Widget> children = _columnChildren(tester, '1899-12-01');
    expect(
      children.length,
      4,
      reason: '越界年份也要占满槽位（否则整月会错位）',
    );
    for (final Widget child in children.skip(1)) {
      expect(
        (child as SizedBox).height,
        closeTo(d.calendarSubRowExtent, 0.01),
        reason: '越界年份的副文本槽位高度',
      );
    }
  });

  // ------------------------------------------------------- 鉴别力兜底 ----
  testWidgets('鉴别力兜底：农历行的挂载数 = 整月格数（少一行即判红）', (
    WidgetTester tester,
  ) async {
    await _pump(tester);
    expect(
      find.byKey(const ValueKey('calendar-lunar-row')),
      findsNWidgets(42),
      reason: '整月 42 格都必须挂农历行',
    );
  });
}
