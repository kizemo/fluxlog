// apps/desktop/test/task61_calendar_today_badge_test.dart
//
// Task 61 W2 曾用「逐像素基线」钉死「今天」格的两个矩形；B80 W3 把它改成
// 「墨色实心方块 + 反白日号 + 方块下方角标」，逐像素基线随之作废。本轮（方案 A
// 脊线格）再次重做该格：实心方块被**整格墨环**取代，「今」角标从「方块下方
// 独立一行」移到**日号同一行右侧**。本文件因此第三次改断言，保留当年真正要守
// 的**意图**，改成与造型无关的几何关系：
//
//   1. 格内每一块内容（日号 / 「今」角标 / 脊线 / 赭石批注线）都完整落在本格内；
//   2. 这些内容彼此不重叠，且都不碰到上下左右的邻格（原缺陷的核心）；
//   3. 「今」角标在日号**右侧同一行**，不与日号重叠；
//   4. 中英两态都成立（英文单词更长，靠 `FittedBox(scaleDown)` 一行放下）；
//   5. 信息最密的一天（今天 + 洗底 + 脊线 + 批注线）也不挤爆。
//
// 断的都是**布局矩形**，不断字形：desktop 测试不预载字体（坑 51），
// 所以这里只比相对关系（内嵌 / 相交 / 左右），不比任何绝对像素基线。
//
// 判别力由文件末尾的 `_OverflowingCellContent` 提供：同一套「内嵌」断言作用在
// 「内容故意画到格宽 3 倍」的复刻件上必须判红。
import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/widgets/calendar_month_view.dart';

import 'l10n_harness.dart';

/// 固定月份。
const String _month = '2026-11';

/// 固定「今天」（2026-11-24 是周二）。
const String _today = '2026-11-24';

/// 「今天」格的日号字面量（`2026-11-24` → `24`，不补零）。
const String _dayNumberText = '24';

/// 扫描用的容器宽度（逻辑像素）。
const List<int> _widths = <int>[420, 600, 800, 1680];

/// 邻格：昨天、明天、上周同一天（周历首列为周一，2026-11-24 在第二列）。
const List<String> _neighborDates = <String>[
  '2026-11-23',
  '2026-11-25',
  '2026-11-17',
];

/// 信息最密的一天：闭 2 段 ⇒ 洗底 + 四段脊线 + 赭石批注线同时出现。
const List<CalendarDaySummary> _denseToday = <CalendarDaySummary>[
  CalendarDaySummary(
    date: _today,
    planDone: 1,
    planTotal: 2,
    backfilled: 1,
    moodAverage: 4,
  ),
];

/// 一格「今天」的实测几何（全部是布局矩形，不含字形信息）。
class _Geometry {
  const _Geometry({
    required this.language,
    required this.containerWidth,
    required this.cell,
    required this.dayNumber,
    required this.badge,
    required this.spine,
    required this.neighbors,
  });

  /// 语言（中 / 英）。
  final AppLanguage language;

  /// 容器宽度（逻辑像素）。
  final double containerWidth;

  /// 「今天」格本身。
  final Rect cell;

  /// 格内日号。
  final Rect dayNumber;

  /// 格内「今 / Today」角标。
  final Rect badge;

  /// 格内四段脊线整体（无脊线时为 null）。
  final Rect? spine;

  /// 三个邻格。
  final List<Rect> neighbors;

  /// 日号是否越出本格。
  bool get dayNumberEscapesCell => !_contains(cell, dayNumber);

  /// 角标是否越出本格。
  bool get badgeEscapesCell => !_contains(cell, badge);

  /// 脊线是否越出本格。
  bool get spineEscapesCell => spine != null && !_contains(cell, spine!);

  /// 日号或角标是否与任一邻格相交。
  bool get contentHitsNeighbor =>
      neighbors.any((Rect r) => r.overlaps(dayNumber) || r.overlaps(badge));

  /// 角标是否压在日号上。
  bool get badgeOverlapsDayNumber => badge.overlaps(dayNumber);

  /// 角标是否在日号右侧（同一行）。
  bool get badgeRightOfDayNumber => badge.left >= dayNumber.right - 0.01;

  /// 单行摘要（写进断言失败信息里）。
  String describe(String label) {
    String r(Rect rect) =>
        '[${rect.left.toStringAsFixed(2)},${rect.top.toStringAsFixed(2)},'
        '${rect.right.toStringAsFixed(2)},${rect.bottom.toStringAsFixed(2)}]';
    return '$label ${language.name} W=${containerWidth.toStringAsFixed(0)} '
        'cell=${r(cell)} day=${r(dayNumber)} badge=${r(badge)} '
        'spine=${spine == null ? 'null' : r(spine!)} '
        'neighbors=${neighbors.map(r).join(',')} '
        'escapes=${dayNumberEscapesCell || badgeEscapesCell || spineEscapesCell} '
        'hitsNeighbor=$contentHitsNeighbor';
  }
}

/// [inner] 是否完整落在 [outer] 内（含边界，容差 0.01px）。
bool _contains(Rect outer, Rect inner) {
  const double eps = 0.01;
  return inner.left >= outer.left - eps &&
      inner.top >= outer.top - eps &&
      inner.right <= outer.right + eps &&
      inner.bottom <= outer.bottom + eps;
}

/// 以指定宽度 + 语言渲染月视图并量出「今天」格及其邻格的几何。
Future<_Geometry> _measure(
  WidgetTester tester,
  AppLanguage language,
  double width, {
  String? badgeText,
  List<CalendarDaySummary> days = const <CalendarDaySummary>[],
}) async {
  // 角标文案由语言决定：中文态是「今」，英文态是 `Today`。缺省按语言推导，
  // 避免调用方漏传时量到一个不存在的文本（会以 `Found 0 widgets` 失败）。
  final String badgeLabel =
      badgeText ?? (language == AppLanguage.en ? 'Today' : '今');
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 600);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    l10nScope(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: CalendarMonthView(month: _month, days: days, today: _today),
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await tester.pump();

  final Finder cell = find.byKey(const ValueKey<String>('day-$_today'));
  final Finder spine = find.descendant(
    of: cell,
    matching: find.byKey(const ValueKey<String>('calendar-spine')),
  );

  return _Geometry(
    language: language,
    containerWidth: width,
    cell: tester.getRect(cell),
    dayNumber: tester.getRect(
      find.descendant(of: cell, matching: find.text(_dayNumberText)),
    ),
    badge: tester.getRect(
      find.descendant(of: cell, matching: find.text(badgeLabel)),
    ),
    spine: spine.evaluate().isEmpty ? null : tester.getRect(spine),
    neighbors: <Rect>[
      for (final date in _neighborDates)
        tester.getRect(find.byKey(ValueKey<String>('day-$date'))),
    ],
  );
}

/// 一套几何关系的公共断言（两态、四宽度、密/疏两种摘要共用）。
void _expectContained(_Geometry g, String label) {
  expect(
    g.dayNumberEscapesCell,
    isFalse,
    reason: '日号必须完整落在本格内：${g.describe(label)}',
  );
  expect(
    g.badgeEscapesCell,
    isFalse,
    reason: '「今」角标必须完整落在本格内：${g.describe(label)}',
  );
  expect(
    g.spineEscapesCell,
    isFalse,
    reason: '四段脊线必须完整落在本格内：${g.describe(label)}',
  );
  expect(
    g.contentHitsNeighbor,
    isFalse,
    reason: '格内内容不得碰到上下左右的邻格：${g.describe(label)}',
  );
  expect(
    g.badgeOverlapsDayNumber,
    isFalse,
    reason: '角标不得压在日号上：${g.describe(label)}',
  );
  expect(
    g.badgeRightOfDayNumber,
    isTrue,
    reason: '角标必须在日号右侧同一行：${g.describe(label)}',
  );
}

void main() {
  testWidgets('四个容器宽度下：格内内容都内嵌本格，且不与任何邻格相交', (tester) async {
    for (final int width in _widths) {
      final _Geometry zh = await _measure(
        tester,
        AppLanguage.zh,
        width.toDouble(),
      );
      _expectContained(zh, 'ZH');
      // 整格墨环挂在格子上，所以它的矩形必然等于格子矩形（不是格内小方块）。
      expect(
        tester
            .getRect(
              find.descendant(
                of: find.byKey(const ValueKey<String>('day-$_today')),
                matching: find.byKey(
                  const ValueKey<String>('calendar-today-marker'),
                ),
              ),
            )
            .width,
        closeTo(zh.cell.width - 1, 1.0),
        reason: '今天标记是整格墨环（含 1px 描边内缩），不再是格内小方块：'
            '${zh.describe('ZH')}',
      );
    }
  });

  testWidgets('英文态「Today」与中文态「今」都一行放得下，几何关系一致', (tester) async {
    for (final int width in _widths) {
      final _Geometry en = await _measure(
        tester,
        AppLanguage.en,
        width.toDouble(),
      );
      final _Geometry zh = await _measure(
        tester,
        AppLanguage.zh,
        width.toDouble(),
        badgeText: '今',
      );

      // 两态各自成立；英文更长但靠 `FittedBox(scaleDown)` 一行放下，
      // 不做「逐边相同」的断言（缩放档位不同，两边宽度本就不必相等）。
      _expectContained(en, 'EN');
      _expectContained(zh, 'ZH');
      // 两态都必须与日号同一行：角标的垂直中心落在日号行内。
      for (final _Geometry g in <_Geometry>[en, zh]) {
        expect(
          g.badge.center.dy,
          closeTo(g.dayNumber.center.dy, g.dayNumber.height),
          reason: 'W=$width 角标必须与日号垂直居中对齐（同一行）：'
              '${g.describe('SAME-LINE')}',
        );
      }
    }
  });

  testWidgets('信息最密的一天（洗底 + 脊线 + 批注线）仍不重叠、不越界、不溢出', (tester) async {
    for (final int width in _widths) {
      final _Geometry en = await _measure(
        tester,
        AppLanguage.en,
        width.toDouble(),
        days: _denseToday,
      );
      _expectContained(en, 'EN+DENSE');
      expect(en.spine, isNotNull, reason: '有记录的一天必须画得出脊线');
      expect(
        tester.takeException(),
        isNull,
        reason: 'W=$width 信息最密的一天不得 RenderFlex 溢出',
      );

      final Finder cell = find.byKey(const ValueKey<String>('day-$_today'));
      for (final String key in <String>[
        'calendar-spine',
        'calendar-gap-line',
      ]) {
        final Finder f = find.descendant(
          of: cell,
          matching: find.byKey(ValueKey<String>(key)),
        );
        expect(f, findsOneWidget, reason: 'W=$width 今天该有 $key');
        expect(
          _contains(en.cell, tester.getRect(f)),
          isTrue,
          reason: 'W=$width $key 不得越出本格',
        );
      }
      // 脊线与角标也不许叠在一起（它们一上一下）。
      expect(
        en.spine!.overlaps(en.badge),
        isFalse,
        reason: 'W=$width 脊线不得与角标重叠：${en.describe('DENSE')}',
      );
      expect(
        en.spine!.overlaps(en.dayNumber),
        isFalse,
        reason: 'W=$width 脊线不得与日号重叠：${en.describe('DENSE')}',
      );
    }
  });

  testWidgets('阴性对照：英文态没有「今」，中文态没有「Today」', (tester) async {
    await _measure(tester, AppLanguage.en, 800);
    expect(find.text('今'), findsNothing, reason: '英文态不该残留中文角标');
    expect(find.text('Today'), findsOneWidget);

    await _measure(tester, AppLanguage.zh, 800, badgeText: '今');
    expect(find.text('Today'), findsNothing, reason: '中文态不该残留英文角标');
    expect(find.text('今'), findsOneWidget);
  });

  testWidgets('装置判别力：内容画到格宽 3 倍时「内嵌」断言必须判红', (tester) async {
    // 先量生产控件在同一宽度下的格宽，保证复刻件用的是同一尺寸。
    final _Geometry en = await _measure(tester, AppLanguage.en, 420);
    expect(en.dayNumberEscapesCell, isFalse, reason: '生产控件本身必须通过');

    await tester.pumpWidget(
      l10nScope(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: en.cell.width,
                child: _OverflowingCellContent(width: en.cell.width * 3),
              ),
            ),
          ),
        ),
        language: AppLanguage.en,
      ),
    );
    await tester.pump();

    final Rect fakeCell = tester.getRect(
      find.byKey(const ValueKey<String>('fake-cell')),
    );
    final Rect fakeContent = tester.getRect(
      find.byKey(const ValueKey<String>('fake-content')),
    );

    expect(
      _contains(fakeCell, fakeContent),
      isFalse,
      reason: '越界样本必须被判为「不内嵌」，否则本装置没有判别力：'
          'cell=${fakeCell.toString()} content=${fakeContent.toString()}',
    );
    expect(
      fakeContent.width,
      greaterThan(fakeCell.width),
      reason: '样本内容确实比格宽更宽',
    );
  });
}

/// 反例：格内内容故意画到格宽 3 倍（复刻「内容越界」这类缺陷）。
///
/// 只用于证明 [main] 里的内嵌断言有判别力，**不碰**生产控件。
class _OverflowingCellContent extends StatelessWidget {
  const _OverflowingCellContent({required this.width});

  /// 故意越界的内容宽度（比格宽更宽）。
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('fake-cell'),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      child: Center(
        child: OverflowBox(
          maxWidth: width,
          child: SizedBox(
            key: const ValueKey<String>('fake-content'),
            width: width,
            height: 22,
          ),
        ),
      ),
    );
  }
}
