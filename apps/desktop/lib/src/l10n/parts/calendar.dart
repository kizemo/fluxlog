// =============================================================================
// l10n part：日历与日期（计划 §47 W2 波次拥有本文件）
// =============================================================================
// 三件套的形状与 `parts\settings.dart` / `parts\projects.dart` 完全一致：
//   1. `CalendarL10n` 只声明成员，不带实现；
//   2. `CalendarZhL10n` / `CalendarEnL10n` 用 `mixin` 实现接口，`@override` 齐全
//      —— 少一条就是编译期错误；
//   3. 聚合在 `app_localizations.dart`（`CalendarZhL10n` / `CalendarEnL10n` 两个
//      mixin 已经在里面，本文件不需要改）。
//
// 为什么本文件**允许** `import 'package:core_data/core_data.dart'`：
// 依赖方向永远是「应用 → 包」，包层不依赖应用层。日历的几处日期算法（网格、
// 星期名、日期标题）本来就住在 `core_data`，日期标题直接复用它的 `dateTitle`
// 才能保证中文态与改动前**同源**（一字之差都不可能发生）。
//
// 为什么日期/星期这类**格式**走方法（method）而不是 getter：
//   - 「月份标题」「日期标题」都要带参数（年月串 / 日期串），无参 getter 装不下；
//   - 星期表头是**一列**词（周一起 7 个），拆成 7 个 getter 再在页面里拼是
//     反模式（骨架文件的头注释早就写明过），所以给一个 `List<String>` getter。
// 这两类成员由登记侧分别放进 `byMethod` / `byListGetter`。
//
// 中文取值一律**逐字**等于改动前的字面量（详见 `reports\task61-calendar-getters.md`）；
// 英文取值是新译文案，风格与 `parts\settings.dart` 的英文段一致：简洁名词短语。
// =============================================================================

import 'package:core_data/core_data.dart';

/// 日历与日期文案。
abstract class CalendarL10n {
  // ---------------------------------------------------------------------------
  // 日历页（pages\calendar_page.dart）
  // ---------------------------------------------------------------------------

  /// 日历页标题。
  String get calendarPageTitle;

  /// 翻月按钮：上个月。
  String get calendarPrevMonth;

  /// 翻月按钮：下个月。
  String get calendarNextMonth;

  // ---------------------------------------------------------------------------
  // 月视图（widgets\calendar_month_view.dart）
  // ---------------------------------------------------------------------------

  /// 月历格右上角的「今天」角标。
  String get calendarTodayBadge;

  // ---------------------------------------------------------------------------
  // 日期条（widgets\date_bar.dart）
  // ---------------------------------------------------------------------------

  /// 日期条左箭头：前一天。
  String get calendarPrevDay;

  /// 日期条右箭头：后一天。
  String get calendarNextDay;

  /// 日期条只读徽标：过去日（补录模式）。
  String get calendarBackfillMode;

  /// 日期条只读徽标：未来日（预排）。
  String get calendarPrePlanMode;

  // ---------------------------------------------------------------------------
  // 日期选择弹层（widgets\date_picker_sheet.dart）
  // ---------------------------------------------------------------------------

  /// 弹层翻月按钮：上一月。
  String get calendarPickerPrevMonth;

  /// 弹层翻月按钮：下一月。
  String get calendarPickerNextMonth;

  /// 快捷芯片：今天。
  String get calendarToday;

  /// 快捷芯片：昨天。
  String get calendarYesterday;

  /// 快捷芯片：前天。
  String get calendarDayBeforeYesterday;

  /// 快捷芯片：明天。
  String get calendarTomorrow;

  /// 快捷芯片：本周内。
  String get calendarThisWeek;

  /// 快捷芯片：无期限。
  String get calendarNoDeadline;

  // ---------------------------------------------------------------------------
  // 列表型与插值方法（locale 敏感格式）
  // ---------------------------------------------------------------------------

  /// 星期短名（周一起、周日末，共 7 条）。
  List<String> get calendarWeekdaysShort;

  /// 月份标题：`2026-11` → `2026-11` / `Nov 2026`。
  String calendarMonthLabel(String yearMonth);

  /// 日期标题：`2026-11-07` → `2026-11-07 周六` / `2026-11-07 Sat`。
  String calendarDateTitle(String date);

  /// 月历格的无障碍标签：`2026-11-07` + 闭环段数 → `2026-11-07，闭环 2/4`。
  ///
  /// 为什么需要它：方案 A 把形状徽标（`✓ ● ○ ▸`）换成四段脊线，脊线是纯图形
  /// 信息 —— 划屏读不出「闭了几段」，格子对读屏用户会退化成只剩一个日号。
  /// 徽标文字当初承担的可读性由这条语义标签接管。
  String calendarCellSemantics(String date, int closed);

  // ---------------------------------------------------------------------------
  // 月视图小结行 · 图例 · 格子状态词（widgets\calendar_month_view.dart）
  // ---------------------------------------------------------------------------

  /// 格子状态词：四段全闭。
  String get calendarStateSealed;

  /// 格子状态词：有记录但没闭满（格内有赭石批注线）。
  String get calendarStateGap;

  /// 格子状态词：完全未记录（格内只有描边空格）。
  String get calendarStateUnrecorded;

  /// 格子状态词：未来日（只可预排，没有闭环可谈）。
  String get calendarStateFuture;

  /// 格子状态词：补白格（不属于本月）。
  String get calendarStateOtherMonth;

  /// 月度小结行：已过 / 完全闭合 / 缺口 / 未记录 四项计数。
  ///
  /// 四个数都由 `CalendarMonthView` 侧算 —— 只统计本月且非未来的日子。
  String calendarMonthSummary(
    int elapsed,
    int sealed,
    int gaps,
    int unrecorded,
  );

  /// 图例 · 脊线四位（后面接四位通道名，顺序即脊线从左到右）。
  ///
  /// 通道名走 `DomainL10n`（`domainPlanLabel` 等），本方法只负责「脊线四位」
  /// 这半句与四者的分隔。
  String calendarLegendSpine(
    String plan,
    String backfill,
    String review,
    String mood,
  );

  /// 月历格的无障碍标签（日期 + 状态 + 闭环段数）。
  ///
  /// 为什么要在 [calendarCellSemantics] 之外再给一条：脊线、赭石线、描边
  /// 三样都是图形，划屏读不出来。图例教给眼睛看的四个状态词，得让耳朵
  /// 也能听见 —— 否则「有记录未闭合」与「未记录」在读屏里仍是同一个 0/4。
  String calendarCellStateSemantics(
    String date,
    int closed, {
    required bool hasRecords,
    required bool future,
    required bool otherMonth,
  });

  // ---------------------------------------------------------------------------
  // 日历页右栏（widgets\calendar_side_rail.dart）
  // ---------------------------------------------------------------------------

  /// 右栏第一段标题：本月。
  String get calendarRailTitleMonth;

  /// 右栏第二段标题：要补的。
  String get calendarRailTitleTodo;

  /// 右栏第三段标题：图例。
  String get calendarRailTitleLegend;

  /// 右栏第一段键值行标签：有记录未闭合。
  String get calendarRailLabelGap;

  /// 右栏第一段键值行标签：最长连续。
  String get calendarRailLabelStreak;

  /// 右栏大字闭合率的单位说明。
  String get calendarRailRateUnit;

  /// 右栏第二段缺口原因：整天没记。
  String get calendarRailReasonNothing;

  /// 右栏第三段形状名：脊线实心。
  String get calendarRailShapeFilled;

  /// 右栏第三段形状名：脊线留白。
  String get calendarRailShapeEmpty;

  /// 右栏第三段形状名：赭石批注线。
  String get calendarRailShapeGapLine;

  /// 右栏第三段形状名：墨环。
  String get calendarRailShapeToday;

  /// 右栏第三段含义列：已填。
  String get calendarRailMeaningFilled;

  /// 右栏第三段含义列：未填。
  String get calendarRailMeaningEmpty;

  /// 右栏第二段动作：补录这天。
  String get calendarRailActionFill;

  /// 右栏第二段动作：补写复盘。
  String get calendarRailActionReview;

  /// 右栏第二段空态：本月没有缺口。
  String get calendarRailNoGaps;

  /// 右栏第一段的天数读数：`6` → `6 天`。
  String calendarRailDays(int count);

  /// 右栏第二段的日期读数：`2026-12-04` → `12 月 4 日`。
  String calendarRailGapDate(String date);

  /// 右栏第二段的缺通道说明：通道名列表 → `缺复盘与心态`。
  ///
  /// 通道名由调用方按「计划 · 回填 · 复盘 · 心态」的固定顺序传入（走
  /// `DomainL10n` 的 `domainPlanLabel` 等），本方法只负责「缺」字与连接词。
  String calendarRailMissingChannels(List<String> names);

  /// 右栏第二段的计划读数：当天计划总数与完成数。
  String calendarRailDetailPlans(int total, int done);

  /// 右栏第二段超出上限时的收尾读数：`8` → `还有 8 天`。
  String calendarRailMoreDays(int count);
}

/// 日历与日期文案：简体中文（逐字对齐改动前的字面量）。
mixin CalendarZhL10n implements CalendarL10n {
  @override
  String get calendarPageTitle => '日历';

  @override
  String get calendarPrevMonth => '上个月';

  @override
  String get calendarNextMonth => '下个月';

  @override
  String get calendarTodayBadge => '今';

  @override
  String get calendarPrevDay => '前一天';

  @override
  String get calendarNextDay => '后一天';

  @override
  String get calendarBackfillMode => '补录模式';

  @override
  String get calendarPrePlanMode => '预排';

  @override
  String get calendarPickerPrevMonth => '上一月';

  @override
  String get calendarPickerNextMonth => '下一月';

  @override
  String get calendarToday => '今天';

  @override
  String get calendarYesterday => '昨天';

  @override
  String get calendarDayBeforeYesterday => '前天';

  @override
  String get calendarTomorrow => '明天';

  @override
  String get calendarThisWeek => '本周内';

  @override
  String get calendarNoDeadline => '无期限';

  /// 改动前月历表头就是这 7 个单字（`widgets\calendar_month_view.dart:48`）。
  @override
  List<String> get calendarWeekdaysShort => const <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  /// 中文态的月份标题**原样返回** `yyyy-MM` —— 改动前页面里渲染的就是这个串，
  /// 逐字不变。
  @override
  String calendarMonthLabel(String yearMonth) => yearMonth;

  /// 中文态的日期标题直接复用包层 [dateTitle]（`2026-11-07 周六`）：
  /// 与改动前**同源同字**，不可能出现一字之差；非法输入的兜底行为也完全一致。
  @override
  String calendarDateTitle(String date) => dateTitle(date);

  /// 中文态：日期在前、闭环段数在后，逗号用全角（与项目里其它中文句读一致）。
  @override
  String calendarCellSemantics(String date, int closed) => '$date，闭环 $closed/4';

  @override
  String get calendarStateSealed => '完全闭合';

  @override
  String get calendarStateGap => '有记录未闭合';

  @override
  String get calendarStateUnrecorded => '未记录';

  @override
  String get calendarStateFuture => '未来';

  @override
  String get calendarStateOtherMonth => '非本月';

  /// 中文态小结行：数量在词中间（`已过 13 天`），英文态是 `13 days elapsed`，
  /// 语序不同，所以整行由方法出，控件不拼串。
  @override
  String calendarMonthSummary(
    int elapsed,
    int sealed,
    int gaps,
    int unrecorded,
  ) =>
      '已过 $elapsed 天 · 完全闭合 $sealed 天 · 缺口 $gaps 天 · 未记录 $unrecorded 天';

  @override
  String calendarLegendSpine(
    String plan,
    String backfill,
    String review,
    String mood,
  ) =>
      '脊线四位 $plan · $backfill · $review · $mood';

  /// 中文态：补白格与未来日没有闭环可谈，只报状态；过去日沿用
  /// [calendarCellSemantics] 的「闭环 N/4」，再缀上状态词。
  @override
  String calendarCellStateSemantics(
    String date,
    int closed, {
    required bool hasRecords,
    required bool future,
    required bool otherMonth,
  }) {
    if (otherMonth) {
      return '$date，$calendarStateOtherMonth';
    }
    if (future) {
      return '$date，$calendarStateFuture';
    }
    if (!hasRecords) {
      return '$date，$calendarStateUnrecorded';
    }
    final String head = calendarCellSemantics(date, closed);
    return closed >= 4 ? '$head，$calendarStateSealed' : '$head，$calendarStateGap';
  }

  @override
  String get calendarRailTitleMonth => '本月';

  @override
  String get calendarRailTitleTodo => '要补的';

  @override
  String get calendarRailTitleLegend => '图例';

  @override
  String get calendarRailLabelGap => '未闭合';

  @override
  String get calendarRailLabelStreak => '最长连续';

  @override
  String get calendarRailRateUnit => '% 闭合率';

  @override
  String get calendarRailReasonNothing => '整天没记';

  @override
  String get calendarRailShapeFilled => '脊线实心';

  @override
  String get calendarRailShapeEmpty => '脊线留白';

  @override
  String get calendarRailShapeGapLine => '赭石批注线';

  @override
  String get calendarRailShapeToday => '墨环';

  @override
  String get calendarRailMeaningFilled => '已填';

  @override
  String get calendarRailMeaningEmpty => '未填';

  @override
  String get calendarRailActionFill => '补录这天 ▸';

  @override
  String get calendarRailActionReview => '补写复盘 ▸';

  @override
  String get calendarRailNoGaps => '本月没有缺口';

  @override
  String calendarRailDays(int count) => '$count 天';

  /// 中文态的缺口日期：`2026-12-04` → `12 月 4 日`（月日，不带年）。
  @override
  String calendarRailGapDate(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return date;
    }
    return '${parsed.month} 月 ${parsed.day} 日';
  }

  /// 中文态的缺通道说明：最后一个通道用「与」连接（`缺复盘与心态`）。
  @override
  String calendarRailMissingChannels(List<String> names) {
    if (names.isEmpty) {
      return '缺记录';
    }
    if (names.length == 1) {
      return '缺${names.first}';
    }
    final String head = names.sublist(0, names.length - 1).join('、');
    return '缺$head与${names.last}';
  }

  @override
  String calendarRailDetailPlans(int total, int done) => '当天 $total 项计划完成 $done 项';

  @override
  String calendarRailMoreDays(int count) => '还有 $count 天';
}

/// 日历与日期文案：English。
mixin CalendarEnL10n implements CalendarL10n {
  @override
  String get calendarPageTitle => 'Calendar';

  @override
  String get calendarPrevMonth => 'Previous month';

  @override
  String get calendarNextMonth => 'Next month';

  @override
  String get calendarTodayBadge => 'Today';

  @override
  String get calendarPrevDay => 'Previous day';

  @override
  String get calendarNextDay => 'Next day';

  @override
  String get calendarBackfillMode => 'Backfill';

  @override
  String get calendarPrePlanMode => 'Scheduled';

  @override
  String get calendarPickerPrevMonth => 'Previous month';

  @override
  String get calendarPickerNextMonth => 'Next month';

  @override
  String get calendarToday => 'Today';

  @override
  String get calendarYesterday => 'Yesterday';

  @override
  String get calendarDayBeforeYesterday => 'Day before yesterday';

  @override
  String get calendarTomorrow => 'Tomorrow';

  @override
  String get calendarThisWeek => 'This week';

  @override
  String get calendarNoDeadline => 'No deadline';

  /// 英文月历表头：三字母缩写（`Mon`…`Sun`），与中文的单字表头一一对应。
  @override
  List<String> get calendarWeekdaysShort => const <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  /// 英文月份标题：`2026-11` → `Nov 2026`。
  ///
  /// 解析失败时原样返回（与中文态同口径：不猜、不崩）。
  @override
  String calendarMonthLabel(String yearMonth) {
    final List<String> parts = yearMonth.split('-');
    if (parts.length != 2) {
      return yearMonth;
    }
    final int? year = int.tryParse(parts[0]);
    final int? month = int.tryParse(parts[1]);
    if (year == null || month == null || month < 1 || month > 12) {
      return yearMonth;
    }
    return '${_enMonths[month - 1]} $year';
  }

  /// 英文日期标题：`2026-11-07` → `2026-11-07 Sat`。
  ///
  /// 星期名与表头共用同一份短名表（[calendarWeekdaysShort]），两者不会走偏。
  @override
  String calendarDateTitle(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return date;
    }
    return '$date ${calendarWeekdaysShort[parsed.weekday - 1]}';
  }

  /// 英文态：`2026-11-07` → `2026-11-07, loops closed 2/4`。
  @override
  String calendarCellSemantics(String date, int closed) =>
      '$date, loops closed $closed/4';

  @override
  String get calendarStateSealed => 'Fully closed';

  @override
  String get calendarStateGap => 'Recorded, not closed';

  @override
  String get calendarStateUnrecorded => 'Not recorded';

  @override
  String get calendarStateFuture => 'Upcoming';

  @override
  String get calendarStateOtherMonth => 'Other month';

  /// English summary line: the count leads the phrase (`13 days elapsed`),
  /// the opposite order from Chinese — so the whole line comes from here
  /// instead of being assembled in the widget.
  @override
  String calendarMonthSummary(
    int elapsed,
    int sealed,
    int gaps,
    int unrecorded,
  ) =>
      '$elapsed days elapsed · $sealed days fully closed · '
      '$gaps days with gaps · $unrecorded days not recorded';

  @override
  String calendarLegendSpine(
    String plan,
    String backfill,
    String review,
    String mood,
  ) =>
      'Spine $plan · $backfill · $review · $mood';

  /// English state label: padding and future days have no closure to report,
  /// past days keep the `loops closed N/4` phrasing and add the state word.
  @override
  String calendarCellStateSemantics(
    String date,
    int closed, {
    required bool hasRecords,
    required bool future,
    required bool otherMonth,
  }) {
    if (otherMonth) {
      return '$date, $calendarStateOtherMonth';
    }
    if (future) {
      return '$date, $calendarStateFuture';
    }
    if (!hasRecords) {
      return '$date, $calendarStateUnrecorded';
    }
    final String head = calendarCellSemantics(date, closed);
    return closed >= 4
        ? '$head, $calendarStateSealed'
        : '$head, $calendarStateGap';
  }

  @override
  String get calendarRailTitleMonth => 'This month';

  @override
  String get calendarRailTitleTodo => 'To fill';

  @override
  String get calendarRailTitleLegend => 'Legend';

  @override
  String get calendarRailLabelGap => 'Not closed';

  @override
  String get calendarRailLabelStreak => 'Longest streak';

  @override
  String get calendarRailRateUnit => '% closed';

  @override
  String get calendarRailReasonNothing => 'Nothing recorded';

  @override
  String get calendarRailShapeFilled => 'Filled spine';

  @override
  String get calendarRailShapeEmpty => 'Empty spine';

  @override
  String get calendarRailShapeGapLine => 'Gap line';

  @override
  String get calendarRailShapeToday => 'Ink ring';

  @override
  String get calendarRailMeaningFilled => 'Filled';

  @override
  String get calendarRailMeaningEmpty => 'Empty';

  @override
  String get calendarRailActionFill => 'Fill this day ▸';

  @override
  String get calendarRailActionReview => 'Write review ▸';

  @override
  String get calendarRailNoGaps => 'No gaps this month';

  @override
  String calendarRailDays(int count) => '$count days';

  /// English gap date: `2026-12-04` → `Dec 4` (month name + day, no year).
  @override
  String calendarRailGapDate(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return date;
    }
    return '${_enMonths[parsed.month - 1]} ${parsed.day}';
  }

  /// English missing-channel phrase: the last channel joins with `and`
  /// (`Missing review and mood`).
  @override
  String calendarRailMissingChannels(List<String> names) {
    if (names.isEmpty) {
      return 'Nothing recorded';
    }
    if (names.length == 1) {
      return 'Missing ${names.first}';
    }
    final String head = names.sublist(0, names.length - 1).join(', ');
    return 'Missing $head and ${names.last}';
  }

  @override
  String calendarRailDetailPlans(int total, int done) =>
      '$done of $total plans done that day';

  @override
  String calendarRailMoreDays(int count) => '$count more days';
}

/// 英文月份短名（1 月起）。
const List<String> _enMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
