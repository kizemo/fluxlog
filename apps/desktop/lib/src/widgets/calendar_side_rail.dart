import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import 'calendar_month_view.dart';

/// 日历页右栏（B87 第三批）：本月 · 要补的 · 图例。
///
/// 口径只有**一份**：闭合率、已过天数、缺口清单全部取自 [CalendarMonthTally]
/// （`widgets\calendar_month_view.dart` 里那份公开口径），本页**不另算一套**，
/// 也**不新增任何数据库查询** —— 数据还是 `calendarMonthProvider` 已经取回来
/// 的逐日摘要（`days`）。
///
/// 三段的职责（批准稿 `design-demos\calendar-2026-12-14\a-spine-grid.html` 的
/// `<aside class="rail">`）：
///
/// 1. **本月** —— 大字闭合率 + 四行键值（完全闭合 / 未闭合 / 未记录 / 最长连续）；
/// 2. **要补的** —— 本月缺口日清单，每条三行（日期 · 原因 / 细节 / 动作）；
/// 3. **图例** —— 形状速查（形状 → 含义）。它与网格下方的四通道图例**互补**：
///    网格下方那套说「哪几段填了墨」，右栏这套说「这个形状是什么意思」。
///
/// 设计约束（`design-demos\DESIGN.md` §5）：
///
///   - 不做「圆角卡片 + 左彩色 border」（批准稿 `.todo` 那种写法被禁）；
///     段与段之间只用 `hairSoft` 细分隔线。
///   - 颜色只走 `context.tokens`，不写死色值。
///   - 状态不靠颜色单独表达：形状（脊线实心 / 留白 / 批注线 / 墨环）与文字
///     两条通道都在。
///   - 正文 ≥14px、标签 ≥12px：批准稿里 9.5–11.5px 的微型标注不照抄
///     （spec §6.1 已声明这一条偏差）。
class CalendarSideRail extends StatelessWidget {
  /// 创建右栏。
  const CalendarSideRail({
    super.key,
    required this.days,
    required this.month,
    required this.onPickDay,
    this.maxGapItems = 8,
  });

  /// 本月逐日摘要（来自 `calendarMonthProvider`，本页不另查）。
  final List<CalendarDaySummary> days;

  /// 当前月份（`yyyy-MM`）。
  final String month;

  /// 点某一天：复用日历页既有的选中链路（写 `selectedDateProvider` 再交给
  /// `onDayPicked`），**不新增跳转机制**。
  final void Function(String date) onPickDay;

  /// 缺口清单上限（批准稿口径：最多 8 条，超出显示「还有 N 天」）。
  final int maxGapItems;

  /// 复盘通道在脊线里的下标（计划 0 · 回填 1 · 复盘 2 · 心态 3）。
  static const int _reviewChannel = 2;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ThemeTokens t = context.tokens;
    final DensityProfile density = _densityOf(theme);
    final AppLocalizations l10n = _l10nOf(context);
    final CalendarMonthTally tally = CalendarMonthTally.of(days, month);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _monthSection(theme, t, density, l10n, tally),
        const SizedBox(height: AppTokens.gapSec),
        _divider(t),
        const SizedBox(height: AppTokens.gapSec),
        _todoSection(theme, t, density, l10n, tally),
        const SizedBox(height: AppTokens.gapSec),
        _divider(t),
        const SizedBox(height: AppTokens.gapSec),
        _legendSection(theme, t, density, l10n),
      ],
    );
  }

  /// 第一段「本月」：大字闭合率 + 四行键值。
  ///
  /// 闭合率的分母是**已过天数**；已过天数为 0 时显示「—」，**不**当成 100%
  /// （口径见 spec §4）。单位说明只在有值时出现 ——「— % 闭合率」是自相矛盾的
  /// 读法。
  Widget _monthSection(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    final double? rate = tally.closedRate;
    final String big = rate == null ? '—' : (rate * 100).round().toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(t, density, l10n.calendarRailTitleMonth),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            Text(
              big,
              key: const ValueKey<String>('calendar-rail-rate'),
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontFamilyFallback: AppFonts.monoFallback,
                fontSize: 32,
                fontWeight: FontWeight.w500,
                color: t.ink,
                height: 1,
              ),
            ),
            if (rate != null) ...<Widget>[
              const SizedBox(width: 6),
              Text(
                l10n.calendarRailRateUnit,
                style: TextStyle(
                  fontFamily: AppFonts.body,
                  fontFamilyFallback: AppFonts.bodyFallback,
                  fontSize: density.labelSize,
                  color: t.meta,
                  height: 1,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        _keyValue(
          t,
          density,
          'sealed',
          l10n.calendarStateSealed,
          l10n.calendarRailDays(tally.sealed),
        ),
        _keyValue(
          t,
          density,
          'gap',
          l10n.calendarRailLabelGap,
          l10n.calendarRailDays(tally.gaps),
        ),
        _keyValue(
          t,
          density,
          'unrecorded',
          l10n.calendarStateUnrecorded,
          l10n.calendarRailDays(tally.unrecorded),
        ),
        _keyValue(
          t,
          density,
          'streak',
          l10n.calendarRailLabelStreak,
          l10n.calendarRailDays(tally.longestStreak),
        ),
      ],
    );
  }

  /// 第二段「要补的」：本月缺口日清单，每条三行。
  ///
  /// 排序取 [CalendarMonthTally.gapDays] 的口径（闭合段数升序、同段按日期
  /// 升序）—— 整天没记（0 段）自然排在最前。超出上限时收一句「还有 N 天」。
  Widget _todoSection(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    final List<CalendarGapDay> all = tally.gapDays;
    final List<CalendarGapDay> shown = all.take(maxGapItems).toList();
    final int more = all.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(t, density, l10n.calendarRailTitleTodo),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          Text(
            l10n.calendarRailNoGaps,
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: 13,
              color: t.meta,
              height: 1.3,
            ),
          )
        else
          for (final CalendarGapDay day in shown) ...<Widget>[
            _gapItem(t, density, l10n, day),
            const SizedBox(height: 10),
          ],
        if (more > 0)
          Text(
            l10n.calendarRailMoreDays(more),
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: density.labelSize,
              color: t.meta,
              height: 1.3,
            ),
          ),
      ],
    );
  }

  /// 一条缺口：三行 —— 日期 · 原因 / 细节 / 动作。
  ///
  /// 原因分两类：**整天没记**（`hasRecords == false`）与**缺某几个通道**
  /// （列出缺哪几个）。动作沿用既有选中链路，点哪一天就选中哪一天。
  Widget _gapItem(
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarGapDay day,
  ) {
    final List<String> names = <String>[
      for (final int index in day.missingChannels) _channelName(l10n, index),
    ];
    final String reason = day.hasRecords
        ? l10n.calendarRailMissingChannels(names)
        : l10n.calendarRailReasonNothing;
    // 缺复盘 ⇒ 动作是「补写复盘」；其余（含整天没记）⇒ 「补录这天」。
    final bool reviewMissing = day.missingChannels.contains(_reviewChannel);
    final String action = day.hasRecords && reviewMissing
        ? l10n.calendarRailActionReview
        : l10n.calendarRailActionFill;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '${l10n.calendarRailGapDate(day.date)} · $reason',
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: t.ink,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          l10n.calendarRailDetailPlans(day.planTotal, day.planDone),
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: density.labelSize,
            color: t.meta,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 4),
        InkWell(
          onTap: () => onPickDay(day.date),
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              action,
              key: ValueKey<String>('calendar-rail-gap-action-${day.date}'),
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: density.labelSize,
                color: t.accentInk,
                decoration: TextDecoration.underline,
                decorationColor: t.accent,
                height: 1.2,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 第三段「图例」：形状 → 含义的四行速查。
  ///
  /// 每行都画出**那个形状本身**（实心脊线 / 留白脊线 / 赭石批注线 / 墨环），
  /// 与网格里的画法同一套 token —— 只写「脊线实心」四个字，用户仍然得自己
  /// 猜那个形状长什么样。
  Widget _legendSection(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(t, density, l10n.calendarRailTitleLegend),
        const SizedBox(height: 8),
        _legendRow(
          t,
          density,
          _spineSwatch(t, filled: true),
          l10n.calendarRailShapeFilled,
          l10n.calendarRailMeaningFilled,
        ),
        _legendRow(
          t,
          density,
          _spineSwatch(t, filled: false),
          l10n.calendarRailShapeEmpty,
          l10n.calendarRailMeaningEmpty,
        ),
        _legendRow(
          t,
          density,
          _gapLineSwatch(t),
          l10n.calendarRailShapeGapLine,
          l10n.calendarRailLabelGap,
        ),
        _legendRow(
          t,
          density,
          _inkRingSwatch(t),
          l10n.calendarRailShapeToday,
          l10n.calendarToday,
        ),
      ],
    );
  }

  /// 段标题：小字 + 字距，像批准稿的 `h3` 但按 §5 抬到标签级字号。
  Widget _sectionTitle(ThemeTokens t, DensityProfile density, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontFamilyFallback: AppFonts.bodyFallback,
        fontSize: density.labelSize,
        fontWeight: FontWeight.w500,
        letterSpacing: 1.2,
        color: t.meta,
        height: 1.2,
      ),
    );
  }

  /// 键值行：左边标签、右边读数，中间用 `hairSoft` 细线分。
  ///
  /// [statKey] 是这一行的稳定锚点（`sealed` / `gap` / `unrecorded` /
  /// `streak`）：测试按 key 定位，不按文字猜。
  Widget _keyValue(
    ThemeTokens t,
    DensityProfile density,
    String statKey,
    String key,
    String value,
  ) {
    return Container(
      key: ValueKey<String>('calendar-rail-stat-$statKey'),
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.hairSoft, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              key,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: 13,
                color: t.ink2,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              fontSize: 13,
              color: t.meta,
              height: 1.2,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  /// 图例行：形状 + 形状名 + 含义。
  Widget _legendRow(
    ThemeTokens t,
    DensityProfile density,
    Widget swatch,
    String name,
    String meaning,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          SizedBox(width: 20, height: 14, child: Center(child: swatch)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: 13,
                color: t.ink2,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            meaning,
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: density.labelSize,
              color: t.meta,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  /// 段与段之间的细分隔线（只承载装饰，不承载信息）。
  Widget _divider(ThemeTokens t) {
    return Container(height: 1, color: t.hairSoft);
  }

  /// 脊线示意：实心（`ink`）与留白（`hair`），尺寸与格子里那一套相同。
  Widget _spineSwatch(ThemeTokens t, {required bool filled}) {
    return Container(
      key: ValueKey<String>(
        filled ? 'calendar-rail-legend-spine-filled' : 'calendar-rail-legend-spine-empty',
      ),
      width: AppTokens.calendarSpineWidth,
      height: AppTokens.calendarSpineHeight,
      decoration: BoxDecoration(
        color: filled ? t.ink : t.hair,
        borderRadius: BorderRadius.circular(AppTokens.calendarSpineRadius),
      ),
    );
  }

  /// 赭石批注线示意：与格子里同一根（18×2，`accent`）。
  Widget _gapLineSwatch(ThemeTokens t) {
    return Container(
      key: const ValueKey<String>('calendar-rail-legend-gap-line'),
      width: AppTokens.calendarGapLineWidth,
      height: AppTokens.calendarGapLineHeight,
      decoration: BoxDecoration(
        color: t.accent,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }

  /// 墨环示意：今天那一格的整格墨环（描边），与格子里的画法同一套。
  Widget _inkRingSwatch(ThemeTokens t) {
    return Container(
      key: const ValueKey<String>('calendar-rail-legend-ink-ring'),
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        border: Border.all(color: t.ink, width: 1.5),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
    );
  }

  /// 通道名（顺序与脊线从左到右一致：计划 · 回填 · 复盘 · 心态）。
  String _channelName(AppLocalizations l10n, int index) {
    return switch (index) {
      0 => l10n.domainPlanLabel,
      1 => l10n.domainBackfillLabel,
      2 => l10n.domainReviewLabel,
      _ => l10n.domainMoodLabel,
    };
  }
}

/// 从主题反查密度档。
///
/// 口径与 `widgets\calendar_month_view.dart` 一致：按正文字号反查，查不到回退
/// 舒适档。
DensityProfile _densityOf(ThemeData theme) {
  final size = theme.textTheme.bodyLarge?.fontSize;
  for (final density in DensityProfile.values) {
    if (density.bodySize == size) {
      return density;
    }
  }
  return DensityProfile.comfortable;
}

/// 取当前语言的文案表。
///
/// 既有测试直接在本控件外面套一个 `MaterialApp`、**不套** `L10nScope` ⇒ 硬取
/// 会抛 FlutterError。口径与 `widgets\calendar_month_view.dart` 一致：取不到
/// scope 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;
