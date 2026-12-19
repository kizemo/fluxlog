// =============================================================================
// B94 · 桌面日历：格高、副文本两行与排版预算
// =============================================================================
// 覆盖派工书 B1.1–B1.4 与 §5.1 前四条：
//   * 三档 `calendarCellExtent` = 84 / 92 / 100，副文本行高 = 13 / 15 / 17；
//   * 排版预算：格高 − 上下 padding − 日号行 − 脊线块 ≥ 2×副文本行高（三档都
//     留出正余量），并且**实测算出来**的余量与算式一致（不是只有纸面数字）；
//   * 节日行 / 纪念日行各自渲染；同一行多条用 `、` 连接；空则不渲染该行；
//   * 紧凑档塞满长文案也不 overflow（84px 是最紧的一档，它过不了别的档更过不了）；
//   * `festivalsOn` 的农历口径：中文态含农历、英文态不含、被关掉的不返回。
//
// B96：用户当轮要求「增加每个日期格的高度」，三档格高由 68 / 76 / 84 抬到
// 76 / 84 / 92。**「余量为正」的判据不放宽**：纸面余量 12 / 15 / 16 > 0。
//
// B97：中文态格内多一行**农历**（农历 / 节日 / 纪念日三行副文本）⇒ 中文态
// 格高改走 `calendarCellExtentWithLunar`，纸面余量算式里的副文本槽位由
// 2 行改成 3 行。**余量判据一样不放宽**。
//
// B100：竖向留白再调 —— `calendarCellPadV` 3/3/4 → 5/6/7，英文态格高
// 84 / 92 / 100，中文态格高 **97 / 107 / 117**；纸面余量实测基线
// **16 / 17 / 18**（精确等值断言，未放宽）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

const String _month = '2026-11';
const String _day = '2026-11-05';

/// 格内脊线块总高：日号后的间距 + 批注线 + 批注线后的间距 + 脊线。
///
/// 缺口日改用同高的占位块（`_DayCell` 的注释写明了为什么位置恒定），所以
/// 无论当天闭没闭满，这一块的高度都是同一个定值。
final double _spineBlock =
    AppTokens.calendarStackGap +
    AppTokens.calendarGapLineHeight +
    AppTokens.calendarGapLineGap +
    AppTokens.calendarSpineHeight;

/// 纸面余量 = 格高 − 上下 padding − 日号行 − 脊线块 − **三行**副文本槽位。
///
/// B97：中文态格内多了**农历行**（农历 / 节日 / 纪念日三行），所以格高走
/// `calendarCellExtentWithLunar`、副文本槽位算 3 行。**余量判据不放宽**：
/// 期望值 B100 实测基线 = 16 / 17 / 18（只增不减）。
///
/// 这是**上界**：算式里的脊线块没算 `calendarSpineGap`（4）；判据仍要求
/// 实测余量 ≥ 0 且不超过纸面余量。
double _staticSlack(DensityProfile d) =>
    d.calendarCellExtentWithLunar -
    2 * d.calendarCellPadV -
    d.calendarDaySize -
    _spineBlock -
    3 * d.calendarSubRowExtent;

Future<void> _pump(
  WidgetTester tester, {
  DensityProfile density = DensityProfile.comfortable,
  Map<String, List<String>> festivalLabels = const <String, List<String>>{},
  Map<String, List<String>> contactLabels = const <String, List<String>>{},
  AppLanguage language = AppLanguage.zh,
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
                // 有记录 ⇒ 脊线块出现，格内高度取满，余量才是真实余量。
                CalendarDaySummary(date: _day, planDone: 1, planTotal: 1),
              ],
              today: _day,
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

void main() {
  test('三档格高与副文本行高按 B1.1 / B1.2 落表，纸面余量为正', () {
    expect(DensityProfile.values.length, 3);
    // B100：中文态格高 97 / 107 / 117；`calendarCellExtent`（84 / 92 / 100）
    // 保留 = 英文态格高。
    expect(DensityProfile.compact.calendarCellExtentWithLunar, 97);
    expect(DensityProfile.comfortable.calendarCellExtentWithLunar, 107);
    expect(DensityProfile.roomy.calendarCellExtentWithLunar, 117);
    expect(DensityProfile.compact.calendarCellExtent, 84);
    expect(DensityProfile.comfortable.calendarCellExtent, 92);
    expect(DensityProfile.roomy.calendarCellExtent, 100);

    expect(DensityProfile.compact.calendarSubRowExtent, 13);
    expect(DensityProfile.comfortable.calendarSubRowExtent, 15);
    expect(DensityProfile.roomy.calendarSubRowExtent, 17);

    // 副文本字号必须小于行高，否则两行会互相咬住（行高不够时 Text 会溢出）。
    for (final DensityProfile d in DensityProfile.values) {
      expect(d.calendarSubTextSize, lessThan(d.calendarSubRowExtent));
      // B97：农历 / 节日两档字号也必须小于行高。
      expect(d.calendarLunarTextSize, lessThan(d.calendarSubRowExtent));
      expect(d.calendarFestivalTextSize, lessThan(d.calendarSubRowExtent));
    }

    // B100：中文态格高 97 / 107 / 117、padV 5 / 6 / 7 ⇒ 纸面余量实测基线
    // 16 / 17 / 18（精确等值，不放宽）。
    expect(_staticSlack(DensityProfile.compact), 16);
    expect(_staticSlack(DensityProfile.comfortable), 17);
    expect(_staticSlack(DensityProfile.roomy), 18);
    for (final DensityProfile d in DensityProfile.values) {
      expect(_staticSlack(d), greaterThanOrEqualTo(0), reason: d.name);
    }
  });

  testWidgets('三档实测算出的余量与算式一致，且不 overflow', (WidgetTester tester) async {
    for (final DensityProfile density in DensityProfile.values) {
      await _pump(
        tester,
        density: density,
        festivalLabels: <String, List<String>>{
          _day: <String>['元旦'],
        },
        contactLabels: <String, List<String>>{
          _day: <String>['张三·生日'],
        },
      );

      final Finder cell = find.byKey(const ValueKey<String>('day-$_day'));
      expect(cell, findsOneWidget, reason: density.name);

      final double cellHeight = tester.getSize(cell).height;
      expect(
        cellHeight,
        density.calendarCellExtentWithLunar,
        reason: density.name,
      );

      // 格内直接子 Column 的总高（日号 + 三行副文本 + 脊线块）。
      final Finder column = find
          .descendant(of: cell, matching: find.byType(Column))
          .first;
      final double columnHeight = tester.getSize(column).height;

      final double remaining =
          cellHeight - 2 * density.calendarCellPadV - columnHeight;
      // ignore: avoid_print
      debugPrint(
        'b94.calendar.budget=${density.name} cell=$cellHeight '
        'column=$columnHeight remaining=$remaining',
      );

      expect(remaining, greaterThanOrEqualTo(0), reason: density.name);
      expect(
        remaining,
        lessThanOrEqualTo(_staticSlack(density) + 0.5),
        reason: '${density.name} 的实测余量不该超过纸面余量',
      );
      expect(tester.takeException(), isNull, reason: density.name);
    }
  });

  testWidgets('节日行与纪念日行各自渲染，多条用顿号连接', (WidgetTester tester) async {
    await _pump(
      tester,
      festivalLabels: <String, List<String>>{
        _day: <String>['元旦', '腊八节'],
      },
      contactLabels: <String, List<String>>{
        _day: <String>['张三·生日', '李四·结婚纪念日'],
      },
    );

    expect(
      find.byKey(const ValueKey<String>('calendar-festival-row')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-contact-row')),
      findsOneWidget,
    );
    // B1.4：多条用 `、` 连接，再由省略号截断，不许只留第一条。
    expect(find.text('元旦、腊八节'), findsOneWidget);
    expect(find.text('张三·生日、李四·结婚纪念日'), findsOneWidget);
  });

  testWidgets('没有节日也没有纪念日时不渲染副文本行', (WidgetTester tester) async {
    await _pump(tester);

    expect(
      find.byKey(const ValueKey<String>('calendar-festival-row')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('calendar-contact-row')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('紧凑档塞满长文案：单行 + 省略号，不溢出', (WidgetTester tester) async {
    await _pump(
      tester,
      density: DensityProfile.compact,
      festivalLabels: <String, List<String>>{
        _day: <String>['春节', '元宵节', '龙抬头', '上巳节', '寒食节'],
      },
      contactLabels: <String, List<String>>{
        _day: <String>['欧阳某某·结婚纪念日'],
      },
    );

    expect(tester.takeException(), isNull);
    final Text text = tester.widget<Text>(
      find.text('春节、元宵节、龙抬头、上巳节、寒食节'),
    );
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
    expect(text.overflow, TextOverflow.ellipsis);

    // 行高由外层 SizedBox 写死，不受字体 ascent/descent 影响。
    final Finder row = find.byKey(
      const ValueKey<String>('calendar-festival-row'),
    );
    expect(tester.getSize(row).height, 13);
  });

  test('festivalsOn：中文态含农历，英文态只公历，关掉的不返回', () {
    // 不写死「春节是哪一天」：在 2026 年里扫出第一个命中春节的日期，
    // 免得农历数据表换版本后这条测试跟着红。
    String? springDate;
    for (int month = 1; month <= 12 && springDate == null; month++) {
      for (int day = 1; day <= 31 && springDate == null; day++) {
        final DateTime probe = DateTime(2026, month, day);
        if (probe.month != month) {
          continue;
        }
        final String ymd =
            '2026-${month.toString().padLeft(2, '0')}-'
            '${day.toString().padLeft(2, '0')}';
        if (festivalsOn(ymd, includeLunar: true).contains('spring_festival')) {
          springDate = ymd;
        }
      }
    }
    expect(springDate, isNotNull, reason: '2026 年应当有春节');

    // 中文态（includeLunar = true）显示农历节日。
    expect(
      festivalsOn(springDate!, includeLunar: true),
      contains('spring_festival'),
    );
    // 英文态（includeLunar = false）不显示任何农历/节气。
    expect(
      festivalsOn(springDate, includeLunar: false),
      isNot(contains('spring_festival')),
    );
    // 用户关掉的节日一律剔除。
    expect(
      festivalsOn(
        springDate,
        includeLunar: true,
        disabledKeys: const <String>{'spring_festival'},
      ),
      isNot(contains('spring_festival')),
    );
  });
}
