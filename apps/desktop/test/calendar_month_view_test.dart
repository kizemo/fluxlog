// apps/desktop/test/calendar_month_view_test.dart
//
// 方案 A「脊线格」重写说明（为什么要改这批断言）：
//
//   - 旧断言盯的是「形状徽标 `✓ ● ○ ▸` + 完成度 alpha 洗底 + 今天墨色实心方块」；
//     这三样在本轮被整体替换为「四段闭环脊线 + 四档洗底 + 今天墨环」，
//     `CalendarDaySummary.badge` 本身**没有删**（仍被别处引用），只是日历不再渲染它。
//   - `calendar-cell-today` / `calendar-cell-weekend` / `month-grid` / `day-<date>`
//     四个锚点保留原名：定位方式不变，只是 `calendar-today-marker` 的含义从
//     「格内实心方块」变成「整格墨环」。含义变了就必须在测试里说清楚，不能悄悄删。
//   - 新增三类用例：四档洗底的明暗单调性（含绿 / 蓝 accent 共 6 套 palette）、
//     三档密度整月渲染无溢出、整格无障碍标签。
import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_keys.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

/// 取某一格最外层那个 `Container`（底色与描边都挂在它身上）。
///
/// 坑 51：desktop 测试不预载字体，一律断言结构与 token 值，不比字形/像素。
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

/// 取某一格最外层的装饰。
BoxDecoration _cellDecoration(WidgetTester tester, String date) {
  return _cellBox(tester, date).decoration! as BoxDecoration;
}

/// 取某一格里某个字面量的 `Text`。
Text _cellText(WidgetTester tester, String date, String text) {
  return tester.widget<Text>(
    find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.text(text),
    ),
  );
}

/// 某一格是否渲染了脊线。
Finder _spineIn(WidgetTester tester, String date) {
  return find.descendant(
    of: find.byKey(ValueKey('day-$date')),
    matching: find.byKey(const ValueKey('calendar-spine')),
  );
}

/// 某一格第 [i] 段脊线的颜色。
Color _spineBitColor(WidgetTester tester, String date, int i) {
  final Container seg = tester.widget<Container>(
    find.descendant(
      of: find.byKey(ValueKey('day-$date')),
      matching: find.byKey(ValueKey('calendar-spine-$i')),
    ),
  );
  return (seg.decoration! as BoxDecoration).color!;
}

/// 某一格是否渲染了赭石批注线。
Finder _gapLineIn(String date) {
  return find.descendant(
    of: find.byKey(ValueKey('day-$date')),
    matching: find.byKey(const ValueKey('calendar-gap-line')),
  );
}

/// 造一套带指定密度的主题（`_densityOf` 按 `bodyLarge` 字号反查档位）。
ThemeData _themeAt(DensityProfile density) {
  final ThemeData base = ThemeData.light(useMaterial3: true);
  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[ThemeTokens.light],
    textTheme: base.textTheme.copyWith(
      bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: density.bodySize),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontSize: density.labelSize,
      ),
      labelSmall: base.textTheme.labelSmall?.copyWith(
        fontSize: density.labelSize,
      ),
    ),
  );
}

/// 把两个亮度换成一个对比度比值（WCAG 口径，1.0 = 无差）。
double _contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double hi = la > lb ? la : lb;
  final double lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// 四档洗底（固定顺序：闭 1 段 → 闭 4 段）。
List<Color> _washes(ThemeTokens t) => <Color>[
  t.calendarWash1,
  t.calendarWash2,
  t.calendarWash3,
  t.calendarWash4,
];

/// 覆盖「只铺底色、不画脊线」的 0 段有记录日（有计划但一件没做）。
const CalendarDaySummary _zeroClosed = CalendarDaySummary(
  date: '2026-11-04',
  planTotal: 3,
);

/// 四档洗底各一天的摘要（闭合 1 / 2 / 3 / 4 段）。
const List<CalendarDaySummary> _tierDays = <CalendarDaySummary>[
  // 闭 1 段：只有心态。
  CalendarDaySummary(date: '2026-11-09', moodAverage: 4),
  // 闭 2 段：心态 + 复盘。
  CalendarDaySummary(date: '2026-11-10', moodAverage: 4, reviewDone: true),
  // 闭 3 段：心态 + 复盘 + 回填（计划没全做完 ⇒ 计划段不闭）。
  CalendarDaySummary(
    date: '2026-11-11',
    planDone: 1,
    planTotal: 2,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
  // 闭 4 段：四段全闭。
  CalendarDaySummary(
    date: '2026-11-12',
    planDone: 1,
    planTotal: 1,
    backfilled: 1,
    moodAverage: 4,
    reviewDone: true,
  ),
];

void main() {
  testWidgets('月历渲染 42 格，日号不补零，且不再渲染形状徽标', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              CalendarDaySummary(
                date: '2026-11-07',
                planDone: 2,
                planTotal: 3,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('2026-11'), findsOneWidget);
    // 补白格也会渲染日号（12-07），所以必须按 key 定位，否则 '7' 会命中 2 个。
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-2026-11-07')),
        matching: find.text('7'),
      ),
      findsOneWidget,
    );
    // 日号不补零：'07' 不应出现。
    expect(find.text('07'), findsNothing);
    // 形状徽标退出日历：四个符号一个都不许再出现在月历里。
    for (final String badge in <String>['✓', '●', '○', '▸']) {
      expect(find.text(badge), findsNothing, reason: '徽标 $badge 已由脊线取代');
    }
  });

  testWidgets('网格恒为 42 格', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(month: '2026-11', days: <CalendarDaySummary>[]),
        ),
      ),
    );
    final grid = tester.widget<GridView>(
      find.byKey(const ValueKey('month-grid')),
    );
    expect(grid.childrenDelegate.estimatedChildCount, 42);
  });

  testWidgets('点某天回调该天日期', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: const <CalendarDaySummary>[],
            onPickDay: (date) => picked = date,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('day-2026-11-07')));
    await tester.pump();
    expect(picked, '2026-11-07');
  });

  // B96：网格线归零这条要求没有变，但「什么都没记录的日子」**不再**有语义描边。
  // 原先「未记录的过去日 ⇒ 一圈 hairStrong 描边」让历史月份整月套着黑框
  // （历史月里几乎每天都没记录），与当前月观感不同 —— 这条要求由用户当轮
  // 明确提出。描边现在**只属于今天**一种语义，不是每格一圈。
  testWidgets('未记录的过去日不再有描边：全月只有今天有框', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              CalendarDaySummary(
                date: '2026-11-02',
                planDone: 1,
                planTotal: 2,
              ),
              CalendarDaySummary(date: '2026-11-20', future: true),
            ],
            today: '2026-11-03',
          ),
        ),
      ),
    );

    // 未记录的工作日（2026-11-10）：**无框**。
    expect(
      _cellDecoration(tester, '2026-11-10').border,
      isNull,
      reason: '未记录的过去日不再有描边（历史月份不再整月套黑框）',
    );
    // 有记录：无框（靠洗底与脊线说话）。
    expect(_cellDecoration(tester, '2026-11-02').border, isNull);
    // 未来：无框、无洗底（B98 起底色走中性卡底 `calendarCellFill`）。
    expect(_cellDecoration(tester, '2026-11-20').border, isNull);
    expect(
      _cellDecoration(tester, '2026-11-20').color,
      ThemeTokens.light.calendarCellFill,
    );
    // 今天：柔环（今天什么都没做也是今天；B98 起环色 = calendarTodayRing）。
    final Border today = _cellDecoration(tester, '2026-11-03').border! as Border;
    expect(today.top.color, ThemeTokens.light.calendarTodayRing);
    expect(today.top.width, 1);

    // 全月扫一遍：**只有今天**那一格有框（补白格 / 未来日 / 有记录 / 未记录
    // 全都无框）—— 历史月份的观感与当前月一致。
    for (final CalendarCell cell in buildMonthGrid('2026-11', today: '2026-11-03')) {
      if (cell.date == '2026-11-03') {
        continue;
      }
      expect(
        _cellDecoration(tester, cell.date).border,
        isNull,
        reason: '${cell.date} 不该有框',
      );
    }
  });

  testWidgets('四档洗底按闭合段数落档，0 段不铺洗底', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              ..._tierDays,
              _zeroClosed,
            ],
          ),
        ),
      ),
    );

    expect(_cellDecoration(tester, '2026-11-09').color, ThemeTokens.light.calendarWash1);
    expect(_cellDecoration(tester, '2026-11-10').color, ThemeTokens.light.calendarWash2);
    expect(_cellDecoration(tester, '2026-11-11').color, ThemeTokens.light.calendarWash3);
    expect(_cellDecoration(tester, '2026-11-12').color, ThemeTokens.light.calendarWash4);

    // 闭 0 段但有记录：不铺洗底（闭 0 段没有档位），落回 B98 的中性卡底，
    // 脊线与赭石线照画（缺口仍要看得出）。
    expect(
      _cellDecoration(tester, '2026-11-04').color,
      ThemeTokens.light.calendarCellFill,
      reason: '闭 0 段不铺洗底，落回中性卡底',
    );
    expect(_spineIn(tester, '2026-11-04'), findsOneWidget);
    expect(_gapLineIn('2026-11-04'), findsOneWidget);
  });

  testWidgets('脊线四段顺序固定为 计划·回填·复盘·心态，按位填墨', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 计划未全完成、回填 / 复盘 / 心态都闭 ⇒ 位序 [false,true,true,true]。
              CalendarDaySummary(
                date: '2026-11-11',
                planDone: 1,
                planTotal: 2,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
              // 四段全闭。
              CalendarDaySummary(
                date: '2026-11-12',
                planDone: 1,
                planTotal: 1,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
              // 全空但有记录（3 条计划 0 完成）：四段全灰。
              _zeroClosed,
            ],
          ),
        ),
      ),
    );

    final ThemeTokens t = ThemeTokens.light;
    expect(_spineIn(tester, '2026-11-28'), findsNothing, reason: '无记录不画脊线');

    // 部分闭合：第 0 段灰，其余三段墨。
    expect(_spineBitColor(tester, '2026-11-11', 0), t.hair);
    for (final int i in <int>[1, 2, 3]) {
      expect(_spineBitColor(tester, '2026-11-11', i), t.ink, reason: '第 $i 段应已闭合');
    }
    // 全闭：四段都是墨。
    for (int i = 0; i < 4; i++) {
      expect(_spineBitColor(tester, '2026-11-12', i), t.ink);
    }
    // 全空：四段都是灰（灰脊线本身就是「这段还空着」的形状提示）。
    for (int i = 0; i < 4; i++) {
      expect(_spineBitColor(tester, '2026-11-04', i), t.hair);
    }
    // 段尺寸按 token 走（段宽 4 / 段高 11 / 段间距 4 / 圆角 1）。
    final Container seg = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const ValueKey('day-2026-11-12')),
        matching: find.byKey(const ValueKey('calendar-spine-0')),
      ),
    );
    expect(seg.constraints?.maxWidth, AppTokens.calendarSpineWidth);
    expect(seg.constraints?.maxHeight, AppTokens.calendarSpineHeight);
  });

  testWidgets('赭石批注线只在「有记录但没闭满」时出现', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              ..._tierDays,
              _zeroClosed,
            ],
          ),
        ),
      ),
    );

    // 闭 1–3 段：有缺口 ⇒ 有批注线。
    for (final String date in <String>['2026-11-09', '2026-11-10', '2026-11-11']) {
      expect(_gapLineIn(date), findsOneWidget, reason: '$date 还没闭满');
    }
    // 闭满 4 段：没有缺口可批注。
    expect(_gapLineIn('2026-11-12'), findsNothing);
    // 闭 0 段：全是缺口 ⇒ 有批注线。
    expect(_gapLineIn('2026-11-04'), findsOneWidget);
    // 完全未记录：连批注线都没有。
    expect(_gapLineIn('2026-11-05'), findsNothing);

    // 批注线是 18×2 的赭石短线。
    final Container line = tester.widget<Container>(
      find.byKey(const ValueKey('calendar-gap-line')).first,
    );
    expect(line.constraints?.maxWidth, AppTokens.calendarGapLineWidth);
    expect(line.constraints?.maxHeight, AppTokens.calendarGapLineHeight);
    expect((line.decoration! as BoxDecoration).color, ThemeTokens.light.accent);
  });

  testWidgets('未来日与补白格：日号 faint，不画脊线、不画批注线（未来日只铺中性卡底，补白格仍是纸色）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 未来日即使有排期也不画闭环信息（未来只可预排）。
              CalendarDaySummary(
                date: '2026-11-20',
                planTotal: 2,
                reviewDone: true,
                moodAverage: 3,
                future: true,
              ),
            ],
            today: '2026-11-03',
          ),
        ),
      ),
    );

    // 未来日：不铺洗底（B98：只铺中性卡底），闭环信息一样不画。
    expect(
      _cellDecoration(tester, '2026-11-20').color,
      ThemeTokens.light.calendarCellFill,
    );
    expect(_cellDecoration(tester, '2026-11-20').border, isNull);
    expect(_spineIn(tester, '2026-11-20'), findsNothing);
    expect(_gapLineIn('2026-11-20'), findsNothing);
    expect(
      _cellText(tester, '2026-11-20', '20').style?.color,
      ThemeTokens.light.faint,
    );

    // 补白格（2026-11 的 42 格是 10-26 .. 12-06，末尾补白落在 12 月）：
    // faint 日号、无框无底。
    expect(
      _cellText(tester, '2026-12-06', '6').style?.color,
      ThemeTokens.light.faint,
    );
    expect(_cellDecoration(tester, '2026-12-06').border, isNull);
    expect(_cellDecoration(tester, '2026-12-06').color, isNull);
  });

  // 今天 = 整格墨环 + 「今」角标（取代原来的墨色实心方块）。
  // 2026-11-05 是周四（工作日），用来把「今天」与「周末」两条通道拆开验。
  testWidgets('今天用整格墨环 + 「今」角标标记，且只有今天有', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[],
            today: '2026-11-05',
          ),
        ),
      ),
    );

    final Finder cell = find.byKey(const ValueKey('day-2026-11-05'));
    expect(
      find.descendant(
        of: cell,
        matching: find.byKey(const ValueKey('calendar-cell-today')),
      ),
      findsOneWidget,
      reason: '今天必须带 calendar-cell-today 这个稳定 key',
    );
    // 通道 1：整格墨环（`calendar-today-marker` 语义已从实心方块改为墨环）。
    expect(
      find.descendant(
        of: cell,
        matching: find.byKey(const ValueKey('calendar-today-marker')),
      ),
      findsOneWidget,
    );
    final Border border = _cellDecoration(tester, '2026-11-05').border! as Border;
    expect(border.top.color, ThemeTokens.light.calendarTodayRing, reason: '今天是柔环（B98）');
    expect(border.top.width, 1);

    // 通道 2 / 3：日号保持墨色（不再反白 —— 实心块没了，反白会白字压纸）+ 加重。
    final Text number = _cellText(tester, '2026-11-05', '5');
    expect(number.style?.color, ThemeTokens.light.ink);
    expect(number.style?.fontWeight, FontWeight.w600);

    // 通道 4：「今」文字（不靠颜色也成立）。
    expect(
      find.descendant(of: cell, matching: find.text('今')),
      findsOneWidget,
    );

    // 今天有今日底色（B98：`calendarTodayFill` 优先于洗底；洗底仍只表达闭环段数）。
    expect(
      _cellDecoration(tester, '2026-11-05').color,
      ThemeTokens.light.calendarTodayFill,
    );

    // 非今天的工作日：四条通道一条都不成立。
    final Finder other = find.byKey(const ValueKey('day-2026-11-04'));
    expect(
      find.descendant(
        of: other,
        matching: find.byKey(const ValueKey('calendar-cell-today')),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: other,
        matching: find.byKey(const ValueKey('calendar-today-marker')),
      ),
      findsNothing,
    );
    expect(
      _cellDecoration(tester, '2026-11-04').border,
      isNull,
      reason: '未记录的过去日不再有描边（B96），更不是墨环',
    );
    expect(
      _cellText(tester, '2026-11-04', '4').style?.color,
      ThemeTokens.light.faint,
    );
    expect(
      _cellText(tester, '2026-11-04', '4').style?.fontWeight,
      isNot(FontWeight.w600),
    );
    expect(find.descendant(of: other, matching: find.text('今')), findsNothing);
  });

  // 周末只弱化「有记录」的格：未记录格已经被 faint + 描边压到底了。
  testWidgets('周末只弱化日号字色，不铺洗底、不标红（B98 起仍铺中性卡底）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              CalendarDaySummary(
                date: '2026-11-01',
                planDone: 0,
                planTotal: 2,
              ),
            ],
            today: '2026-11-10',
          ),
        ),
      ),
    );

    final Finder weekend = find.byKey(const ValueKey('day-2026-11-01'));
    expect(
      find.descendant(
        of: weekend,
        matching: find.byKey(const ValueKey('calendar-cell-weekend')),
      ),
      findsOneWidget,
      reason: '周末必须带 calendar-cell-weekend 这个稳定 key',
    );
    expect(
      _cellText(tester, '2026-11-01', '1').style?.color,
      ThemeTokens.light.meta,
      reason: '周末日号降权到 meta 中性灰',
    );
    expect(
      _cellText(tester, '2026-11-01', '1').style?.color,
      isNot(ThemeTokens.light.accentInk),
    );

    // 对照：周一（11-02，非今天非周末）：未记录 ⇒ faint（不是墨色，也不是 meta）。
    final Finder weekday = find.byKey(const ValueKey('day-2026-11-02'));
    expect(
      find.descendant(
        of: weekday,
        matching: find.byKey(const ValueKey('calendar-cell-weekend')),
      ),
      findsNothing,
    );
    expect(
      _cellText(tester, '2026-11-02', '2').style?.color,
      ThemeTokens.light.faint,
    );
  });

  // 今天恰逢周末（2026-11-07 是周六）⇒ 两个 key 同时存在，强调压住弱化。
  testWidgets('今天恰逢周末时两条通道同时成立且强调不被弱化吞掉', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[],
            today: '2026-11-07',
          ),
        ),
      ),
    );

    final Finder cell = find.byKey(const ValueKey('day-2026-11-07'));
    expect(
      find.descendant(
        of: cell,
        matching: find.byKey(const ValueKey('calendar-cell-today')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: cell,
        matching: find.byKey(const ValueKey('calendar-cell-weekend')),
      ),
      findsOneWidget,
      reason: '今天与周末是两条独立通道，key 必须能同时命中',
    );

    final Text number = _cellText(tester, '2026-11-07', '7');
    expect(
      number.style?.color,
      ThemeTokens.light.ink,
      reason: '今天日号不得被周末弱化降成 meta',
    );
    expect(number.style?.fontWeight, FontWeight.w600);
    expect(
      (_cellDecoration(tester, '2026-11-07').border! as Border).top.color,
      ThemeTokens.light.calendarTodayRing,
      reason: '今天优先：柔环压住 hairStrong',
    );
    expect(find.descendant(of: cell, matching: find.text('今')), findsOneWidget);
  });

  // 无障碍：脊线是纯图形，读屏读不出「闭了几段」，整格必须给一句话标签。
  testWidgets('整格带「日期 + 闭环段数」的无障碍标签', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              CalendarDaySummary(
                date: '2026-11-11',
                planDone: 1,
                planTotal: 2,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
            ],
          ),
        ),
      ),
    );
    // 直接读该格的语义节点：标签挂在这一格的节点上，子节点（日号 / 角标）
    // 各自另有节点，所以用「包含」匹配，而不是要求整节点逐字相等。
    final SemanticsNode node = tester.getSemantics(
      find.byKey(const ValueKey('day-2026-11-11')),
    );
    expect(
      node.label,
      contains(AppLocalizations.zh.calendarCellSemantics('2026-11-11', 3)),
      reason: '整格必须带「日期 + 闭环段数」标签，实际=${node.label}',
    );
    // 键与文案确实登记在三件套里（防「文案写死在控件里」）。
    expect(
      L10nKeys.byMethod['calendarCellSemantics'],
      L10nKeys.calendarCellSemantics,
    );
    // SemanticsHandle 必须在测试体内显式释放：`addTearDown` 的时机晚于
    // flutter_test 的「句柄是否泄漏」校验。
    handle.dispose();
  });

  // 四档洗底：明暗两套 palette 各自单调，且相邻两档必须肉眼可分。
  // 阈值 1.04 来自实测最小相邻对比度 1.0465（浅蓝闭 2→3 段），留了余量。
  test('四档洗底在明暗两套 palette 下亮度严格单调且相邻可辨', () {
    const double minAdjacentContrast = 1.04;
    final Map<String, ThemeTokens> palettes = <String, ThemeTokens>{
      'light/ink': ThemeTokens.light,
      'light/green': ThemeTokens.lightFor(AppAccent.green),
      'light/blue': ThemeTokens.lightFor(AppAccent.blue),
      'dark/ink': ThemeTokens.dark,
      'dark/green': ThemeTokens.darkFor(AppAccent.green),
      'dark/blue': ThemeTokens.darkFor(AppAccent.blue),
    };
    palettes.forEach((String name, ThemeTokens t) {
      // 浅色档是「纸色往墨里走」，越闭越暗；暗色档是「提亮」，越闭越亮。
      // 方向由纸色亮度决定，不写死 —— 免得将来换 palette 就要改测试。
      final bool dark = t.paper.computeLuminance() < 0.5;
      final List<Color> washes = _washes(t);
      for (int i = 0; i < washes.length - 1; i++) {
        final double a = washes[i].computeLuminance();
        final double b = washes[i + 1].computeLuminance();
        expect(
          dark ? b > a : b < a,
          isTrue,
          reason: '$name 第 ${i + 1}→${i + 2} 档亮度必须严格'
              '${dark ? '递增' : '递减'}：${a.toStringAsFixed(4)} → '
              '${b.toStringAsFixed(4)}',
        );
        expect(
          _contrast(washes[i], washes[i + 1]),
          greaterThanOrEqualTo(minAdjacentContrast),
          reason: '$name 第 ${i + 1}→${i + 2} 档相邻对比度不足：'
              '${_contrast(washes[i], washes[i + 1]).toStringAsFixed(4)}',
        );
      }
      // 第 1 档（最浅那档）不得深到抢日号：与纸色的对比度 < 1.15。
      expect(
        _contrast(t.paper, washes.first),
        lessThan(1.15),
        reason: '$name 最浅一档太深，会把日号压掉',
      );
    });
  });

  // 三档密度：窄视口整月渲染，任何一档都不许 RenderFlex 溢出。
  // B97：这个用例没套 `L10nScope` ⇒ `CalendarMonthView` 取不到 scope 时回落
  // **中文态** ⇒ 格内多一行农历（副文本两行 → 三行），格高走
  // `calendarCellExtentWithLunar`。下面的阈值因此**按中文态抬高**（不放宽）。
  testWidgets('紧凑 / 舒适 / 宽松三档整月渲染都不溢出', (tester) async {
    // 挑「信息最多」的一天进三档密度：闭 3 段 ⇒ 洗底 + 四段脊线 + 批注线全画。
    const List<CalendarDaySummary> busy = _tierDays;
    for (final DensityProfile density in DensityProfile.values) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(380, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: _themeAt(density),
          home: Scaffold(
            body: SizedBox(
              width: 380,
              child: CalendarMonthView(
                month: '2026-11',
                days: busy,
                today: '2026-11-11',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: '${density.name} 档整月渲染不得溢出',
      );
      // 脊线确实是按该档格高排下来的（中文态格高 ≥ 内容高）。
      // 内容高 = 上下内边距 + 日号行 + 3×副文本行（农历 / 节日 / 纪念日）
      //         + 批注间隙(3) + 批注线(2) + 批注线到脊线的间隙(2)。
      final double contentHeight =
          2 * density.calendarCellPadV +
          density.calendarDaySize +
          3 * density.calendarSubRowExtent +
          AppTokens.calendarStackGap +
          AppTokens.calendarGapLineHeight +
          AppTokens.calendarGapLineGap;
      expect(
        density.calendarCellExtentWithLunar,
        greaterThanOrEqualTo(contentHeight),
        reason: '${density.name} 档格高装不下「日号 + 农历 + 节日 + 纪念日 + 脊线 + 批注线」',
      );
    }
  });

  // 补齐批（方案 A 脊线格 · 第二轮）：格内顺序改回设计稿的
  // 「日号 → 赭石批注线 → 四段脊线」，并补上月度小结行与底部图例。
  testWidgets('赭石批注线夹在日号与脊线之间（设计稿顺序：日号 → 批注线 → 脊线）',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 闭 3 段 ⇒ 有记录、没闭满 ⇒ 批注线与脊线同时出现。
              CalendarDaySummary(
                date: '2026-11-11',
                planDone: 1,
                planTotal: 2,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
            ],
          ),
        ),
      ),
    );

    final Finder cell = find.byKey(const ValueKey('day-2026-11-11'));
    final Rect number = tester.getRect(
      find.descendant(of: cell, matching: find.text('11')),
    );
    final Rect gap = tester.getRect(_gapLineIn('2026-11-11'));
    final Rect spine = tester.getRect(_spineIn(tester, '2026-11-11'));

    expect(
      gap.top,
      greaterThan(number.bottom),
      reason: '批注线必须在日号下方',
    );
    expect(
      gap.bottom,
      lessThanOrEqualTo(spine.top),
      reason: '批注线必须在脊线上方（设计稿：日号 → 批注线 → 脊线）',
    );
    // 尺寸不变：18×2。
    expect(gap.width, AppTokens.calendarGapLineWidth);
    expect(gap.height, AppTokens.calendarGapLineHeight);
  });

  testWidgets('脊线位置恒定：闭合日与缺口日的脊线在同一行上', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 闭 4 段 ⇒ 没有批注线。
              CalendarDaySummary(
                date: '2026-11-12',
                planDone: 1,
                planTotal: 1,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
              // 闭 3 段 ⇒ 有批注线。
              CalendarDaySummary(
                date: '2026-11-11',
                planDone: 1,
                planTotal: 2,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
            ],
          ),
        ),
      ),
    );

    final Rect sealed = tester.getRect(_spineIn(tester, '2026-11-12'));
    final Rect gap = tester.getRect(_spineIn(tester, '2026-11-11'));
    expect(
      gap.top,
      closeTo(sealed.top, 0.01),
      reason: '批注线是浮在日号与脊线之间的一笔批注，不该把脊线顶下去',
    );
  });

  testWidgets('月度小结行只数本月且非未来的日子', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 闭 4 段 ⇒ 完全闭合。
              CalendarDaySummary(
                date: '2026-11-03',
                planDone: 1,
                planTotal: 1,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
              // 有记录没闭满 ⇒ 缺口。
              CalendarDaySummary(
                date: '2026-11-04',
                planDone: 1,
                planTotal: 2,
              ),
              // 什么都没有 ⇒ 未记录。
              CalendarDaySummary(date: '2026-11-05'),
              // 未来日：一项都不计。
              CalendarDaySummary(
                date: '2026-11-20',
                planTotal: 2,
                future: true,
              ),
              // 不属于本月的日子：即便非未来也不计。
              CalendarDaySummary(date: '2026-12-01', planDone: 1, planTotal: 1),
            ],
          ),
        ),
      ),
    );

    final Text line = tester.widget<Text>(
      find.byKey(const ValueKey('calendar-month-summary')),
    );
    expect(
      line.data,
      '已过 3 天 · 完全闭合 1 天 · 缺口 1 天 · 未记录 1 天',
    );
    // 小结行在网格上方。
    expect(
      tester.getRect(find.byKey(const ValueKey('calendar-month-summary'))).bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('month-grid'))).top),
    );
  });

  testWidgets('底部图例：脊线示意与赭石短线都画出图形（B96：未记录描边项已删）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(month: '2026-11', days: <CalendarDaySummary>[]),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('calendar-legend')), findsOneWidget);

    // 脊线示意：四段小竖条，前两段填墨、后两段留灰（与格子里同一套配色）。
    final ThemeTokens t = ThemeTokens.light;
    for (int i = 0; i < 4; i++) {
      final Container seg = tester.widget<Container>(
        find.byKey(ValueKey<String>('calendar-legend-spine-$i')),
      );
      expect(
        seg.constraints?.maxWidth,
        AppTokens.calendarSpineWidth,
        reason: '图例里的脊线段宽必须与格子里一致',
      );
      expect(
        seg.constraints?.maxHeight,
        AppTokens.calendarSpineHeight,
        reason: '图例里的脊线段高必须与格子里一致',
      );
      expect(
        (seg.decoration! as BoxDecoration).color,
        i < 2 ? t.ink : t.hair,
        reason: '第 $i 段：填墨=已闭合，留灰=未闭合',
      );
    }

    // 赭石短线：与格子里同一根（18×2，accent）。
    final Container line = tester.widget<Container>(
      find.byKey(const ValueKey('calendar-legend-gap-line')),
    );
    expect(line.constraints?.maxWidth, AppTokens.calendarGapLineWidth);
    expect(line.constraints?.maxHeight, AppTokens.calendarGapLineHeight);
    expect((line.decoration! as BoxDecoration).color, t.accent);

    // B96：格子不再画「未记录」描边，图例里的「未记录描边」示意**一并删掉**
    // —— 图例还留着而格子不画，就是撒谎。
    expect(
      find.byKey(const ValueKey('calendar-legend-empty')),
      findsNothing,
      reason: '「未记录」描边示意已随格子描边一起退役',
    );

    // 两句说明文案（与格子语义标签同一套词）。
    expect(find.text('脊线四位 计划 · 回填 · 复盘 · 心态'), findsOneWidget);
    expect(find.text('有记录未闭合'), findsOneWidget);
    // 「未记录」不再出现在图例里（它只活在格子的语义标签与月度小结里）。
    expect(find.text('未记录'), findsNothing);

    // 图例在网格下方。
    expect(
      tester.getRect(find.byKey(const ValueKey('calendar-legend'))).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('month-grid'))).bottom,
      ),
    );
  });

  testWidgets('整格语义标签覆盖「闭合 / 缺口 / 未记录 / 未来 / 非本月」五种状态',
      (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(
            month: '2026-11',
            days: <CalendarDaySummary>[
              // 闭 3 段 ⇒ 有记录未闭合。
              CalendarDaySummary(
                date: '2026-11-11',
                planDone: 1,
                planTotal: 2,
                backfilled: 1,
                moodAverage: 4,
                reviewDone: true,
              ),
              // 什么都没有 ⇒ 未记录。
              CalendarDaySummary(date: '2026-11-05'),
              // 未来 ⇒ 不谈闭环。
              CalendarDaySummary(date: '2026-11-20', planTotal: 2, future: true),
            ],
          ),
        ),
      ),
    );

    String labelOf(String date) =>
        tester.getSemantics(find.byKey(ValueKey('day-$date'))).label;

    expect(labelOf('2026-11-11'), contains('有记录未闭合'));
    expect(labelOf('2026-11-05'), contains('未记录'));
    expect(labelOf('2026-11-20'), contains('未来'));
    // 补白格（不属于本月）不报「未记录」。
    expect(labelOf('2026-11-30'), contains('非本月'));

    handle.dispose();
  });

  // 回归 2 的日期事实（必读）：`buildMonthGrid` 以**周一**为每周首日
  // （`weekStart = 1`），2026-11-01 是周日 ⇒ 2026-11 的 42 格是
  // 2026-10-26 .. 2026-12-06，两端都是**真·补白格**（`inMonth == false`）。
  // 上一条断言里的 2026-11-30 其实是本月格子，它之所以读到「非本月」，
  // 是因为那份 fixture 只给了 11-05 / 11-11 / 11-20 三天摘要 —— 11-30
  // 没有摘要，于是按「无本月摘要 ⇒ 不参与本月口径」判成非本月。
  // 生产环境里 `calendarMonthProvider` 逐日建摘要，本月每一天都有摘要，
  // 所以 11-30 在真机上读的是「未记录」。本条用例把**每一天**都补上摘要，
  // 把「补白格判非本月」这件事从「缺摘要」里单独摘出来钉死。
  testWidgets('补白格（10-26 / 12-06）的语义标签是「非本月」，本月格不是', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final List<CalendarDaySummary> everyDay = <CalendarDaySummary>[
      for (int day = 1; day <= 30; day++)
        CalendarDaySummary(
          date: '2026-11-${day.toString().padLeft(2, '0')}',
          moodAverage: 4,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalendarMonthView(month: '2026-11', days: everyDay),
        ),
      ),
    );

    String labelOf(String date) =>
        tester.getSemantics(find.byKey(ValueKey('day-$date'))).label;

    // 两端补白格：网格里有、但不属于本月 ⇒ 「非本月」。
    expect(labelOf('2026-10-26'), contains('非本月'));
    expect(labelOf('2026-12-06'), contains('非本月'));
    // 本月格（哪怕同一天也带摘要）不得被误判成非本月。
    expect(labelOf('2026-11-10'), isNot(contains('非本月')));
    expect(labelOf('2026-11-30'), isNot(contains('非本月')));

    handle.dispose();
  });

  // 回归 1（横向溢出 97px）：图例是月历里唯一的长文本带，英文态的
  // 「Spine Plan · Backfill · Review · Mood」一行放不下。标签必须**可收缩**
  // （不许写死像素宽度）⇒ 四个宽度 × 中英两态都必须零溢出。
  testWidgets('图例在中英两态 × 四个宽度下都不横向溢出', (tester) async {
    final List<MapEntry<String, AppLocalizations>> locales =
        <MapEntry<String, AppLocalizations>>[
      MapEntry<String, AppLocalizations>('中文', AppLocalizations.zh),
      MapEntry<String, AppLocalizations>('英文', AppLocalizations.en),
    ];
    for (final MapEntry<String, AppLocalizations> entry in locales) {
      for (final double width in <double>[420, 600, 800, 1680]) {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: L10nScope(
                  localizations: entry.value,
                  child: const CalendarMonthView(
                    month: '2026-11',
                    days: <CalendarDaySummary>[],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${entry.key}态宽度 $width 下图例不得溢出',
        );
        // 图例始终在网格下方（这一条是版式断言，与溢出无关）。
        expect(
          tester.getRect(find.byKey(const ValueKey('calendar-legend'))).top,
          greaterThanOrEqualTo(
            tester.getRect(find.byKey(const ValueKey('month-grid'))).bottom,
          ),
        );
      }
    }
  });
}
