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
  // 月视图抬头「格律」稿（B101 · 稿件 A「格律 Ruled Ledger」）
  // ---------------------------------------------------------------------------
  // 抬头从「一行小结句」改成两栏：左栏大月份号（月份主视觉），
  // 右栏四格统计（已过 / 完全闭合 / 缺口 / 未记录）。
  // 四个读数仍取既有的 `CalendarMonthTally`，这里只负责**标签文案**。

  /// 月份名：`2026-12` → `十二月` / `December`。
  ///
  /// 抬头左栏的副标题用这一条（**不是** [calendarMonthLabel]：中文态那条
  /// 原样返回 `yyyy-MM`，与左栏的「年份 + 大月份号」重复）。
  /// 解析失败时原样返回（与 [calendarMonthLabel] 同口径：不猜、不崩）。
  String calendarMonthName(String yearMonth);

  /// 四格统计 · 已过。
  String get calendarStatElapsed;

  /// 四格统计 · 完全闭合。
  String get calendarStatSealed;

  /// 四格统计 · 有缺口。
  String get calendarStatGaps;

  /// 四格统计 · 未记录日。
  ///
  /// 口径 = 「已过但什么都没记」的天数（与 `CalendarMonthTally.unrecorded`
  /// 同源）。
  String get calendarStatUnrecorded;

  /// 图例 · 未记录示意（四段全灰脊线）的说明。
  ///
  /// 与 [calendarStatUnrecorded] 是**两处不同位置**的同一件事：抬头那格是
  /// 读数，这一条是图例里那段灰脊线的图注。
  String get calendarLegendUnrecorded;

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

  // ---------------------------------------------------------------------------
  // 当日计划列表（widgets\calendar_day_plan.dart，B90 需求 3）
  // ---------------------------------------------------------------------------
  // 为什么标题走方法：要带日期串（`12 月 14 日的计划`），无参 getter 装不下。

  /// 列表标题：`2026-12-14` → `12 月 14 日的计划`。
  String calendarDayPlanTitle(String date);

  /// 列表空态：这一天还没有计划。
  String get calendarDayPlanEmpty;

  /// 行内时段占位：这条计划没排时段。
  String get calendarDayPlanNoTime;

  /// 来源标签：手工添加。
  String get calendarDayPlanSourceManual;

  /// 来源标签：从待办池拉入。
  String get calendarDayPlanSourceTodo;

  /// 来源标签：习惯回填。
  String get calendarDayPlanSourceHabit;

  /// 来源标签：学习计划加入。
  String get calendarDayPlanSourceLearning;

  /// 来源标签：循环任务生成。
  String get calendarDayPlanSourceRecurring;

  /// 来源标签：项目增量。
  String get calendarDayPlanSourceProject;

  /// 来源标签：增量（其它增量来源）。
  String get calendarDayPlanSourceIncrement;

  /// 状态标签：已完成。
  String get calendarDayPlanStatusDone;

  /// 状态标签：已取消。
  String get calendarDayPlanStatusCancelled;

  /// 状态标签：已推迟。
  String get calendarDayPlanStatusDeferred;

  /// 动作位：在日志页打开这一天（B103 · D2 日历编辑闭环）。
  String get calendarDayPlanOpenToday;

  // ---------------------------------------------------------------------------
  // 节日名（B94：日历格副文本 + PC/移动端节日设置页）
  // ---------------------------------------------------------------------------
  // 25 条与 `packages\core_data` 的 `kFestivalDefinitions[].key` **一一对应**：
  // getter 名 = key 转大驼峰再加 `calendarFestival` 前缀（`new_year` →
  // `calendarFestivalNewYear`），key ⇒ getter 的直译表见
  // `app_localizations.dart` 的 `festivalLabel`。
  //
  // 英文态同样实现农历/节气 13 条 —— **实现**不等于**展示**：英文态日历与英文态
  // 节日设置页都不显示农历组（`includeLunar: false`），但 l10n 漏一条就是编译期
  // 错误，也会让 `l10n_base_test` 的计数断言红。

  /// 节日：元旦（公历 1-1）。
  String get calendarFestivalNewYear;

  /// 节日：情人节（公历 2-14）。
  String get calendarFestivalValentinesDay;

  /// 节日：妇女节（公历 3-8）。
  String get calendarFestivalWomensDay;

  /// 节日：植树节（公历 3-12）。
  String get calendarFestivalTreePlantingDay;

  /// 节日：愚人节（公历 4-1）。
  String get calendarFestivalAprilFoolsDay;

  /// 节日：劳动节（公历 5-1）。
  String get calendarFestivalLabourDay;

  /// 节日：青年节（公历 5-4）。
  String get calendarFestivalYouthDay;

  /// 节日：儿童节（公历 6-1）。
  String get calendarFestivalChildrensDay;

  /// 节日：教师节（公历 9-10）。
  String get calendarFestivalTeachersDay;

  /// 节日：国庆节（公历 10-1）。
  String get calendarFestivalNationalDay;

  /// 节日：平安夜（公历 12-24）。
  String get calendarFestivalChristmasEve;

  /// 节日：圣诞节（公历 12-25）。
  String get calendarFestivalChristmasDay;

  /// 节日：春节（农历正月初一）。
  String get calendarFestivalSpringFestival;

  /// 节日：元宵节（农历正月十五）。
  String get calendarFestivalLanternFestival;

  /// 节日：龙抬头（农历二月初二）。
  String get calendarFestivalDragonHeadDay;

  /// 节日：端午节（农历五月初五）。
  String get calendarFestivalDragonBoatFestival;

  /// 节日：七夕节（农历七月初七）。
  String get calendarFestivalQixiFestival;

  /// 节日：中元节（农历七月十五）。
  String get calendarFestivalGhostFestival;

  /// 节日：中秋节（农历八月十五）。
  String get calendarFestivalMidAutumnFestival;

  /// 节日：重阳节（农历九月初九）。
  String get calendarFestivalDoubleNinthFestival;

  /// 节日：腊八节（农历腊月初八）。
  String get calendarFestivalLabaFestival;

  /// 节日：小年（农历腊月廿三，北方口径）。
  String get calendarFestivalXiaonian;

  /// 节日：除夕（农历腊月最后一天）。
  String get calendarFestivalChuxi;

  /// 节日：清明（节气，公历 4-4/4-5）。
  String get calendarFestivalQingmingFestival;

  /// 节日：冬至（节气，公历 12-21/12-22）。
  String get calendarFestivalWinterSolstice;

  // ---------------------------------------------------------------------------
  // 联系人纪念日的事件类型（B94：日历格副文本 / 设置页 / 提醒标题共用）
  // ---------------------------------------------------------------------------
  // 只有两种，与 `com.fluxlog.app/contacts` 通道的 `eventType` 取值一一对应
  // （`birthday` / `anniversary`）。取值 ⇒ 文案的直译表见
  // `app_localizations.dart` 的 `contactEventTypeLabel`。

  /// 事件类型：生日（`eventType == 'birthday'`）。
  String get calendarContactEventBirthday;

  /// 事件类型：纪念日（`eventType == 'anniversary'`）。
  String get calendarContactEventAnniversary;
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

  /// 中文态月份名：`2026-12` → `十二月`。
  @override
  String calendarMonthName(String yearMonth) {
    final int? month = _monthOf(yearMonth);
    if (month == null) {
      return yearMonth;
    }
    return _zhMonths[month - 1];
  }

  @override
  String get calendarStatElapsed => '已过';

  @override
  String get calendarStatSealed => '完全闭合';

  @override
  String get calendarStatGaps => '有缺口';

  /// 抬头那格写「未记录**日**」而不是裸的「未记录」——
  /// 裸词要留给格子的状态词与语义标签（`calendarStateUnrecorded`），
  /// 两处同词不同物会让人以为抬头那格读的是状态而不是天数。
  @override
  String get calendarStatUnrecorded => '未记录日';

  /// 图例那项写「整天没记」：图例里画的是**一格整天没记**的样子
  /// （四段全灰），与右栏既有的「整天没记」同一套词。
  @override
  String get calendarLegendUnrecorded => '整天没记';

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

  // 当日计划列表：中文态用「12 月 14 日的计划」，与右栏的月日写法同源。

  @override
  String calendarDayPlanTitle(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return '$date 的计划';
    }
    return '${parsed.month} 月 ${parsed.day} 日的计划';
  }

  @override
  String get calendarDayPlanEmpty => '这一天还没有计划';

  @override
  String get calendarDayPlanNoTime => '未排时段';

  @override
  String get calendarDayPlanSourceManual => '手工';

  @override
  String get calendarDayPlanSourceTodo => '待办拉入';

  @override
  String get calendarDayPlanSourceHabit => '习惯回填';

  @override
  String get calendarDayPlanSourceLearning => '学习加入';

  @override
  String get calendarDayPlanSourceRecurring => '循环任务';

  @override
  String get calendarDayPlanSourceProject => '项目';

  @override
  String get calendarDayPlanSourceIncrement => '增量';

  @override
  String get calendarDayPlanStatusDone => '已完成';

  @override
  String get calendarDayPlanStatusCancelled => '已取消';

  @override
  String get calendarDayPlanStatusDeferred => '已推迟';

  @override
  String get calendarDayPlanOpenToday => '在日志页打开这一天';

  @override
  String get calendarFestivalNewYear => '元旦';

  @override
  String get calendarFestivalValentinesDay => '情人节';

  @override
  String get calendarFestivalWomensDay => '妇女节';

  @override
  String get calendarFestivalTreePlantingDay => '植树节';

  @override
  String get calendarFestivalAprilFoolsDay => '愚人节';

  @override
  String get calendarFestivalLabourDay => '劳动节';

  @override
  String get calendarFestivalYouthDay => '青年节';

  @override
  String get calendarFestivalChildrensDay => '儿童节';

  @override
  String get calendarFestivalTeachersDay => '教师节';

  @override
  String get calendarFestivalNationalDay => '国庆节';

  @override
  String get calendarFestivalChristmasEve => '平安夜';

  @override
  String get calendarFestivalChristmasDay => '圣诞节';

  @override
  String get calendarFestivalSpringFestival => '春节';

  @override
  String get calendarFestivalLanternFestival => '元宵节';

  @override
  String get calendarFestivalDragonHeadDay => '龙抬头';

  @override
  String get calendarFestivalDragonBoatFestival => '端午节';

  @override
  String get calendarFestivalQixiFestival => '七夕节';

  @override
  String get calendarFestivalGhostFestival => '中元节';

  @override
  String get calendarFestivalMidAutumnFestival => '中秋节';

  @override
  String get calendarFestivalDoubleNinthFestival => '重阳节';

  @override
  String get calendarFestivalLabaFestival => '腊八节';

  @override
  String get calendarFestivalXiaonian => '小年';

  @override
  String get calendarFestivalChuxi => '除夕';

  @override
  String get calendarFestivalQingmingFestival => '清明';

  @override
  String get calendarFestivalWinterSolstice => '冬至';

  @override
  String get calendarContactEventBirthday => '生日';

  @override
  String get calendarContactEventAnniversary => '纪念日';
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

  /// English month name: `2026-12` → `December`.
  @override
  String calendarMonthName(String yearMonth) {
    final int? month = _monthOf(yearMonth);
    if (month == null) {
      return yearMonth;
    }
    return _enMonthsFull[month - 1];
  }

  @override
  String get calendarStatElapsed => 'Elapsed';

  @override
  String get calendarStatSealed => 'Fully closed';

  @override
  String get calendarStatGaps => 'With gaps';

  @override
  String get calendarStatUnrecorded => 'Unrecorded';

  @override
  String get calendarLegendUnrecorded => 'Nothing recorded';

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

  // Day plan list: `Dec 14`, same month-name table as the rail gap dates.

  @override
  String calendarDayPlanTitle(String date) {
    final DateTime? parsed = parseIsoDate(date);
    if (parsed == null) {
      return 'Plan for $date';
    }
    return 'Plan for ${_enMonths[parsed.month - 1]} ${parsed.day}';
  }

  @override
  String get calendarDayPlanEmpty => 'No plans on this day';

  @override
  String get calendarDayPlanNoTime => 'No time set';

  @override
  String get calendarDayPlanSourceManual => 'Manual';

  @override
  String get calendarDayPlanSourceTodo => 'From to-do';

  @override
  String get calendarDayPlanSourceHabit => 'Habit';

  @override
  String get calendarDayPlanSourceLearning => 'From study';

  @override
  String get calendarDayPlanSourceRecurring => 'Recurring';

  @override
  String get calendarDayPlanSourceProject => 'Project';

  @override
  String get calendarDayPlanSourceIncrement => 'Increment';

  @override
  String get calendarDayPlanStatusDone => 'Done';

  @override
  String get calendarDayPlanStatusCancelled => 'Cancelled';

  @override
  String get calendarDayPlanStatusDeferred => 'Deferred';

  @override
  String get calendarDayPlanOpenToday => 'Open this day in Journal';

  // ---------------------------------------------------------------------------
  // 节日名（B94）。English 态同样实现全部 25 条（守卫要求“接口成员必须有实现”），
  // 但英文态 UI 不展示农历/节气组 —— 该过滤由日历页的 `includeLunar` 决定，
  // 不靠文案缺失来实现。
  // ---------------------------------------------------------------------------

  @override
  String get calendarFestivalNewYear => 'New Year\'s Day';

  @override
  String get calendarFestivalValentinesDay => 'Valentine\'s Day';

  @override
  String get calendarFestivalWomensDay => 'Women\'s Day';

  @override
  String get calendarFestivalTreePlantingDay => 'Arbor Day';

  @override
  String get calendarFestivalAprilFoolsDay => 'April Fools\' Day';

  @override
  String get calendarFestivalLabourDay => 'Labour Day';

  @override
  String get calendarFestivalYouthDay => 'Youth Day';

  @override
  String get calendarFestivalChildrensDay => 'Children\'s Day';

  @override
  String get calendarFestivalTeachersDay => 'Teachers\' Day';

  @override
  String get calendarFestivalNationalDay => 'National Day';

  @override
  String get calendarFestivalChristmasEve => 'Christmas Eve';

  @override
  String get calendarFestivalChristmasDay => 'Christmas Day';

  @override
  String get calendarFestivalSpringFestival => 'Spring Festival';

  @override
  String get calendarFestivalLanternFestival => 'Lantern Festival';

  @override
  String get calendarFestivalDragonHeadDay => 'Dragon Head Raising Day';

  @override
  String get calendarFestivalDragonBoatFestival => 'Dragon Boat Festival';

  @override
  String get calendarFestivalQixiFestival => 'Qixi Festival';

  @override
  String get calendarFestivalGhostFestival => 'Ghost Festival';

  @override
  String get calendarFestivalMidAutumnFestival => 'Mid-Autumn Festival';

  @override
  String get calendarFestivalDoubleNinthFestival => 'Double Ninth Festival';

  @override
  String get calendarFestivalLabaFestival => 'Laba Festival';

  @override
  String get calendarFestivalXiaonian => 'Little New Year';

  @override
  String get calendarFestivalChuxi => 'Lunar New Year\'s Eve';

  @override
  String get calendarFestivalQingmingFestival => 'Qingming Festival';

  @override
  String get calendarFestivalWinterSolstice => 'Winter Solstice';

  @override
  String get calendarContactEventBirthday => 'Birthday';

  @override
  String get calendarContactEventAnniversary => 'Anniversary';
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

/// 英文月份全名（1 月起；抬头左栏的副标题用）。
const List<String> _enMonthsFull = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// 中文月份名（1 月起；抬头左栏的副标题用）。
const List<String> _zhMonths = <String>[
  '一月',
  '二月',
  '三月',
  '四月',
  '五月',
  '六月',
  '七月',
  '八月',
  '九月',
  '十月',
  '十一月',
  '十二月',
];

/// 从 `yyyy-MM` 里取月份（1–12）；格式不对时返回 null（不猜、不崩）。
///
/// 与 [calendarMonthLabel] 的解析口径同源：非法输入一律回落到原串。
int? _monthOf(String yearMonth) {
  final List<String> parts = yearMonth.split('-');
  if (parts.length != 2) {
    return null;
  }
  final int? month = int.tryParse(parts[1]);
  if (month == null || month < 1 || month > 12) {
    return null;
  }
  return month;
}
