import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';

/// 月历网格（方案 A「脊线格」）。
///
/// 每格三层信息，全部来自 `packages/core_data` 的同一份口径：
///
/// 1. **四段闭环脊线** —— 计划 · 回填 · 复盘 · 心态，已闭合的段填 `ink`，
///    未闭合的段留 `hair`（灰脊线）。形状（哪几段满）先于颜色（铺多深）；
/// 2. **四档洗底** —— 底色只表达「今天闭了几段」（1–4 档），0 段不铺底；
/// 3. **赭石批注线** —— 有记录但没闭满的日子，日号**正下方**一条 18×2 的
///    赭石短线（格内自上而下：日号 → 批注线 → 脊线）。
///
/// 三个例外各自走一条**互不抢**的通道：今天 = 整格 `ink` 墨环 + 「今」角标；
/// 完全未记录（过去日）= 1px `hairStrong` 描边空格；未来日 = 日号 `faint`，
/// 不铺底、不画脊线、不画批注线（未来只可预排，没有闭环可谈）。
///
/// 格子之间仍然**不画网格线**：描边只出现在「未记录」与「今天」两种语义上，
/// 不是每格一圈。
///
/// 网格上方有一行**月度小结**（已过 / 完全闭合 / 缺口 / 未记录），网格下方有
/// 一行**图例**（脊线四位 + 赭石批注线 + 未记录描边）—— 图例必须有图形示意：
/// 只写文字等于让用户自己猜「填墨的是哪一段」。
class CalendarMonthView extends StatelessWidget {
  /// 创建月历。
  const CalendarMonthView({
    super.key,
    required this.month,
    required this.days,
    this.today,
    this.onPickDay,
    this.festivalLabels = const <String, List<String>>{},
    this.contactLabels = const <String, List<String>>{},
  });

  /// 月份 `YYYY-MM`。
  final String month;

  /// 逐日摘要。
  final List<CalendarDaySummary> days;

  /// 今天（用于墨环与「今」角标）。
  final String? today;

  /// 点某天的回调。
  final void Function(String date)? onPickDay;

  /// 日期 `YYYY-MM-DD` ⇒ 当天**已本地化**的节日名（B94）。
  ///
  /// 已关掉的节日、英文态下的农历/节气节日，都在上游（日历页 + W1 的
  /// `festivalsOn(includeLunar:)`）就滤掉，控件只负责画。空/缺项 ⇒ 该行不渲染。
  final Map<String, List<String>> festivalLabels;

  /// 日期 `YYYY-MM-DD` ⇒ 当天**已本地化**的联系人纪念日短标签（B94）。
  ///
  /// 形如 `张三·生日`；多条由控件用 `、` 连接并省略号截断。空/缺项 ⇒ 不渲染。
  final Map<String, List<String>> contactLabels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.tokens;
    final AppLocalizations l10n = _l10nOf(context);
    final DensityProfile density = _densityOf(theme);
    final byDate = <String, CalendarDaySummary>{
      for (final day in days) day.date: day,
    };
    final grid = buildMonthGrid(month, today: today ?? '');
    final pick = onPickDay;
    final CalendarMonthTally tally = CalendarMonthTally.of(days, month);

    // 网格按 68/76/84 加高后，这个部件的自然高度已可能超过父级给它的固定高度
    // （生产里 600 高的窄视口、宽松档会溢出 52px）。包一层滚动容器只为让自身在
    // 任意高度约束下都不溢出 —— 几何、key、`shrinkWrap` 全不变，页面真正的滚动
    // 仍由外层 `LedgerPaper`（`calendar_page`）提供。
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.calendarMonthLabel(month),
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: AppTokens.gapCard),
          _summaryLine(theme, t, density, l10n, tally),
          const SizedBox(height: AppTokens.gapCard),
          Row(
            children: [
              for (final label in l10n.calendarWeekdaysShort)
                Expanded(
                  child: Center(
                    child: Text(label, style: theme.textTheme.labelSmall),
                  ),
                ),
            ],
          ),
          GridView.count(
            key: const ValueKey('month-grid'),
            crossAxisCount: 7,
            mainAxisExtent: density.calendarCellExtent,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final cell in grid)
                _DayCell(
                  key: ValueKey('day-${cell.date}'),
                  cell: cell,
                  summary: byDate[cell.date],
                  // 按格取，**不按格 N+1 查**：两张映射都是「日期 → 已本地化
                  // 文本」，缺键即「这天没有可显示的行」，控件不回头问仓储。
                  festivalLabels:
                      festivalLabels[cell.date] ?? const <String>[],
                  contactLabels:
                      contactLabels[cell.date] ?? const <String>[],
                  onTap: pick == null ? null : () => pick(cell.date),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.gapCard),
          _legend(theme, t, density, l10n),
        ],
      ),
    );
  }

  /// 月度小结行：已过 / 完全闭合 / 缺口 / 未记录。
  ///
  /// 数字不做强调色 —— 这一行是**读数**不是**状态**，颜色通道留给赭石批注线
  /// 那条真正的「缺口」信号。行高锁 1，免得密档里多出来的行把网格顶下去。
  Widget _summaryLine(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    return Text(
      l10n.calendarMonthSummary(
        tally.elapsed,
        tally.sealed,
        tally.gaps,
        tally.unrecorded,
      ),
      key: const ValueKey('calendar-month-summary'),
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: density.labelSize,
        color: t.meta,
        height: 1,
      ),
    );
  }

  /// 底部图例：脊线四位 + 赭石批注线 + 未记录描边。
  ///
  /// 三件都要有**图形示意**：图例是用户学这套图形语言的唯一入口，只写文字
  /// 等于让用户猜「填墨的是哪一段」。用 `Wrap` 而不是 `Row` —— 窄视口下
  /// 图例要能换行，不许把网格挤出去。
  Widget _legend(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
  ) {
    return Container(
      key: const ValueKey('calendar-legend'),
      padding: const EdgeInsets.only(top: AppTokens.calendarLegendGap),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.hairSoft, width: 1)),
      ),
      child: Wrap(
        spacing: AppTokens.calendarLegendGap,
        runSpacing: AppTokens.calendarLegendGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          _legendItem(
            theme,
            t,
            density,
            _spineDemo(t),
            l10n.calendarLegendSpine(
              l10n.domainPlanLabel,
              l10n.domainBackfillLabel,
              l10n.domainReviewLabel,
              l10n.domainMoodLabel,
            ),
          ),
          _legendItem(theme, t, density, _accentLine(t), l10n.calendarStateGap),
          _legendItem(
            theme,
            t,
            density,
            _emptyBox(t),
            l10n.calendarStateUnrecorded,
          ),
        ],
      ),
    );
  }

  /// 图例的一项：一个示意图形 + 一句说明。
  Widget _legendItem(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    Widget swatch,
    String label,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        swatch,
        const SizedBox(width: AppTokens.calendarLegendGap),
        // 标签是**可收缩**的弹性子节点：英文态的
        // 「Spine Plan · Backfill · Review · Mood」比一行还长，写死宽度会
        // 报 RenderFlex 溢出。`Flexible` 让它按剩余宽度换行 —— 不写死任何
        // 像素宽度，窄栏与宽栏共用同一套。
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: density.labelSize,
              color: t.faint,
              height: 1,
            ),
          ),
        ),
      ],
    );
  }

  /// 图例里的脊线示意：四段小竖条，前两段填墨、后两段留灰。
  ///
  /// 尺寸与配色都取**格子里那一套**（`calendarSpine*` + `ink` / `hair`）——
  /// 图例画的才是一根真脊线；拿文字凑一个「▮▮▯▯」是另一套语言。
  Widget _spineDemo(ThemeTokens t) {
    return Row(
      key: const ValueKey('calendar-legend-spine'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 4; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppTokens.calendarSpineGap),
          Container(
            key: ValueKey<String>('calendar-legend-spine-$i'),
            width: AppTokens.calendarSpineWidth,
            height: AppTokens.calendarSpineHeight,
            decoration: BoxDecoration(
              color: i < 2 ? t.ink : t.hair,
              borderRadius: BorderRadius.circular(AppTokens.calendarSpineRadius),
            ),
          ),
        ],
      ],
    );
  }

  /// 图例里的赭石批注线示意：与格子里同一根（18×2，`accent`）。
  Widget _accentLine(ThemeTokens t) {
    return Container(
      key: const ValueKey('calendar-legend-gap-line'),
      width: AppTokens.calendarGapLineWidth,
      height: AppTokens.calendarGapLineHeight,
      decoration: BoxDecoration(
        color: t.accent,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }

  /// 图例里的「未记录」示意：`hairStrong` 描边空格，与格子里的描边一致。
  Widget _emptyBox(ThemeTokens t) {
    return Container(
      key: const ValueKey('calendar-legend-empty'),
      width: AppTokens.calendarLegendBoxSize,
      height: AppTokens.calendarLegendBoxSize,
      decoration: BoxDecoration(
        border: Border.all(color: t.hairStrong, width: 1),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
    );
  }
}

/// 本月口径（已过 / 完全闭合 / 缺口 / 未记录 / 最长连续 / 缺口日清单）。
///
/// 三类互斥且穷尽「已过」：闭满 4 段必有记录；没闭满但有记录 ⇒ 缺口；
/// 什么都没有 ⇒ 未记录。所以「已过 = 闭合 + 缺口 + 未记录」恒成立。
///
/// 口径只有**这一处**实现：月视图的小结行与日历页右栏都从这里取数，两边
/// 不许各算一套（否则同一个数在页面上会出现两个版本）。
class CalendarMonthTally {
  const CalendarMonthTally({
    required this.elapsed,
    required this.sealed,
    required this.gaps,
    required this.unrecorded,
    required this.longestStreak,
    required this.gapDays,
  });

  /// 本月已过的天数（不含未来日）。
  final int elapsed;

  /// 四段全闭的天数。
  final int sealed;

  /// 有记录但没闭满的天数。
  final int gaps;

  /// 什么都没记的天数。
  final int unrecorded;

  /// 已过区间内连续完全闭合的最长段（天）。
  final int longestStreak;

  /// 已过且未完全闭合的日子（按「闭合段数升序、同段按日期升序」排）。
  ///
  /// 闭合段数升序 ⇒ 整天没记（0 段）的排在最前，与设计稿一致。
  final List<CalendarGapDay> gapDays;

  /// 闭合率：完全闭合 ÷ 已过天数。
  ///
  /// 分母为 0 时给 null（页面上显示「—」），**不**当成 100%。
  double? get closedRate => elapsed == 0 ? null : sealed / elapsed;

  /// 侧算本月口径。
  ///
  /// 为什么只数「本月且非未来」：未来日只能预排，没有闭环可谈；补白格不在
  /// `days` 里（`days` 只含本月逐日摘要），本就不该计数。
  static CalendarMonthTally of(List<CalendarDaySummary> days, String month) {
    var elapsed = 0;
    var sealed = 0;
    var gaps = 0;
    var unrecorded = 0;
    var streak = 0;
    var longest = 0;
    final List<CalendarGapDay> gapDays = <CalendarGapDay>[];
    for (final CalendarDaySummary day in days) {
      if (!day.date.startsWith('$month-')) {
        continue;
      }
      if (day.future) {
        continue;
      }
      elapsed++;
      final int closed = day.closedChannels;
      if (closed == 4) {
        sealed++;
        streak++;
        if (streak > longest) {
          longest = streak;
        }
        continue;
      }
      streak = 0;
      if (day.hasRecords) {
        gaps++;
      } else {
        unrecorded++;
      }
      gapDays.add(
        CalendarGapDay(
          date: day.date,
          closedChannels: closed,
          hasRecords: day.hasRecords,
          missingChannels: _missingChannels(day),
          planTotal: day.planTotal,
          planDone: day.planDone,
        ),
      );
    }
    gapDays.sort((CalendarGapDay a, CalendarGapDay b) {
      final int byClosed = a.closedChannels.compareTo(b.closedChannels);
      return byClosed != 0 ? byClosed : a.date.compareTo(b.date);
    });
    return CalendarMonthTally(
      elapsed: elapsed,
      sealed: sealed,
      gaps: gaps,
      unrecorded: unrecorded,
      longestStreak: longest,
      gapDays: gapDays,
    );
  }
}

/// 一个「要补的」日子。
class CalendarGapDay {
  const CalendarGapDay({
    required this.date,
    required this.closedChannels,
    required this.hasRecords,
    required this.missingChannels,
    this.planTotal = 0,
    this.planDone = 0,
  });

  /// 日期（`yyyy-MM-dd`）。
  final String date;

  /// 已闭合的通道数（0–4）。
  final int closedChannels;

  /// 当天是否有任何记录（false ⇒ 整天没记）。
  final bool hasRecords;

  /// 缺失的通道下标（0 计划 · 1 回填 · 2 复盘 · 3 心态）。
  final List<int> missingChannels;

  /// 当天计划总数（右栏「细节」行的读数）。
  final int planTotal;

  /// 当天已完成计划数（右栏「细节」行的读数）。
  final int planDone;
}

/// 缺失的通道下标（顺序即脊线从左到右：计划 · 回填 · 复盘 · 心态）。
///
/// 只读 `CalendarDaySummary.channels`（`packages\core_data` 的唯一口径），
/// 不在控件里重算「什么算闭合」。
List<int> _missingChannels(CalendarDaySummary day) {
  final List<bool> bits = day.channels.bits;
  return <int>[
    for (int i = 0; i < bits.length; i++)
      if (!bits[i]) i,
  ];
}

/// 从主题反查密度档。
///
/// [DensityProfile] 只经 `AppTheme` 落成 `TextTheme` 字号，没有独立的读取
/// 入口（`app_theme.dart` 不在本单元写集内）。口径与 `widgets\section_card.dart`
/// 一致：按正文字号反查，查不到回退舒适档（测试里用的 Material 默认主题
/// 就是这样落进舒适档的）。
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
/// 既有测试（`test\calendar_month_view_test.dart`）直接在本控件外面套一个
/// `MaterialApp`、**不套** `L10nScope` ⇒ 硬取会抛 FlutterError 打挂既有测试。
/// 口径与 `widgets\shell\app_top_bar.dart` 一致：取不到 scope 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;

/// 日号（不补零）：`2026-11-07` → `7`。
String _dayNumber(String date) {
  final parsed = parseIsoDate(date);
  return parsed == null ? date : parsed.day.toString();
}

/// 单日格。
///
/// 判定一律读 [CalendarDaySummary] 的派生字段（`channels` / `closedChannels` /
/// `hasRecords`），不在控件里重算「什么算闭合」—— 那是 `packages/core_data`
/// 的 `ChannelClosures` 一家的事。今天 / 周末的判定仍复用 `CalendarCell`。
class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
    required this.cell,
    required this.summary,
    required this.festivalLabels,
    required this.contactLabels,
    required this.onTap,
  });

  final CalendarCell cell;
  final CalendarDaySummary? summary;

  /// 第一行副文本：节日名（中文态含农历节日），**已本地化**。
  ///
  /// 控件只负责「一行、最多一条、放不下省略号」；哪些节日该出现（关掉的
  /// 节日、英文态的农历节日）由上游 `calendar_page` 过滤完再传进来。
  final List<String> festivalLabels;

  /// 第二行副文本：联系人纪念日（`张三·生日`），**已本地化**。
  final List<String> contactLabels;

  final VoidCallback? onTap;

  /// 今天：`calendar-cell-today` 定位，格子本身的墨环是 `calendar-today-marker`。
  bool get _isToday => cell.isToday;

  /// 周末弱化只作用在本月格；补白格已用 `faint` 日号降权，不再叠别的东西。
  bool get _isWeekend => cell.isWeekend && cell.inMonth;

  /// 未来日：只可预排，不铺底、不画脊线、不画批注线。
  ///
  /// 取摘要里的 `future` 而不是在控件里比日期串：那条「未来 = 日期 > 今天」
  /// 的判定在 `calendarMonthProvider` 里已经过一次，两处各算就会在「今天是不是
  /// 未来」这类边界上走偏。
  bool get _isFuture => summary?.future ?? false;

  /// 当天是否有任何记录（决定「脊线 / 描边」二选一）。
  bool get _hasRecords => summary?.hasRecords ?? false;

  /// 脊线、洗底、批注线共同的可见条件：本月 + 非未来 + 有记录。
  bool get _marksVisible => cell.inMonth && !_isFuture && _hasRecords;

  ChannelClosures get _channels => summary?.channels ?? ChannelClosures.none;

  /// 洗底档位：闭合 0 段 → 不铺底。
  Color? _washOf(ThemeTokens t) {
    return switch (_channels.count) {
      1 => t.calendarWash1,
      2 => t.calendarWash2,
      3 => t.calendarWash3,
      4 => t.calendarWash4,
      _ => null,
    };
  }

  /// 描边：今天 = 墨环；未记录的过去日 = `hairStrong`；其余无框。
  ///
  /// 今天优先于「未记录」：今天什么都没做也是今天，墨环是日期语义，
  /// 不该被未记录描边顶掉。
  Border? _border(ThemeTokens t) {
    if (_isToday) {
      return Border.all(color: t.ink);
    }
    if (!cell.inMonth || _isFuture || _hasRecords) {
      return null;
    }
    return Border.all(color: t.hairStrong);
  }

  /// 日号颜色。
  ///
  /// 优先级：今天 `ink`（w600）> 非本月 `faint` > 未来 `faint` > 未记录
  /// `faint` > 周末 `meta` > 其余 `ink`。今天不再反白 —— 实心块换成墨环后，
  /// 日号压在纸色上，反白会白字压纸、直接看不见。
  Color _dayNumberColor(ThemeTokens t) {
    if (_isToday) {
      return t.ink;
    }
    if (!cell.inMonth || _isFuture || !_hasRecords) {
      return t.faint;
    }
    if (_isWeekend) {
      return t.meta;
    }
    return t.ink;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.tokens;
    final density = _densityOf(theme);
    final AppLocalizations l10n = _l10nOf(context);
    final String number = _dayNumber(cell.date);
    final ChannelClosures channels = _channels;
    final bool showSpine = _marksVisible;
    final bool showGapLine = _marksVisible && !channels.sealed;

    // 无外 margin：格子之间只靠留白分隔；三条信息在 Column 里**依次**排开，
    // 竖直错开由结构保证，不靠 Positioned 微调，也不会互相重叠。
    Widget content = Container(
      // 今天格的 key 挂在格子上：锚点含义已从「实心方块」变为「整格墨环」，
      // 名字保留是为了让定位今天的既有调用点不必跟着改。
      key: _isToday ? const ValueKey('calendar-today-marker') : null,
      padding: EdgeInsets.symmetric(
        horizontal: density.calendarCellPadH,
        vertical: density.calendarCellPadV,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        color: _marksVisible ? _washOf(t) : null,
        border: _border(t),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _numberLine(theme, t, density, l10n, number),
          ..._subLines(theme, t, density),
          if (showSpine) ...<Widget>[
            const SizedBox(height: AppTokens.calendarStackGap),
            // 批注线的位置**恒定**留出来：设计稿里赭石线是浮在日号与脊线
            // 之间的一笔批注，不占脊线的位置 —— 脊线因此在整月里始终对齐
            // 同一行，缺口日不会比闭合日矮一截。
            showGapLine
                ? _gapLine(t)
                : const SizedBox(
                    width: AppTokens.calendarGapLineWidth,
                    height: AppTokens.calendarGapLineHeight,
                  ),
            const SizedBox(height: AppTokens.calendarGapLineGap),
            _spine(t, channels),
          ],
        ],
      ),
    );

    // 两条通道各打一个稳定 key；今天恰逢周末时两个 key 同时存在（嵌套而非互斥）。
    if (_isWeekend) {
      content = KeyedSubtree(
        key: const ValueKey('calendar-cell-weekend'),
        child: content,
      );
    }
    if (_isToday) {
      content = KeyedSubtree(
        key: const ValueKey('calendar-cell-today'),
        child: content,
      );
    }

    // 脊线、赭石线、描边三样都是图形，划屏读不出来：整格给一句话的语义
    // 标签，把「闭了几段」与「到底属于哪一态」一起说清（状态词与底部图例
    // 同一套，用户在图例里学到的词，耳朵里也听得见）。
    return Semantics(
      label: l10n.calendarCellStateSemantics(
        cell.date,
        channels.count,
        hasRecords: _hasRecords,
        future: _isFuture,
        // 「不属于本月」有两个来源：网格里的补白格（`inMonth` 为假），以及
        // 本月数据里**没有这一天的摘要**（`days` 只含本月逐日摘要，补白格
        // 永远没有摘要）。两条合起来才是「这一格不参与本月口径」。
        otherMonth: !cell.inMonth || summary == null,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: content,
      ),
    );
  }

  /// 日号行：今天多一个「今」小角标，压在 `ink` 圆角块上反白。
  ///
  /// 整行套 `FittedBox(scaleDown)`：英文 `Today` 比中文「今」长得多，窄格里
  /// 天然宽度可能超过格宽 —— 越界会在测试里报 RenderFlex 溢出。缩放整行
  /// 既能保证「一行放下」，又不改变「日号 + 角标」这个结构。
  Widget _numberLine(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    String number,
  ) {
    final Text numberText = Text(
      number,
      style: theme.textTheme.labelLarge?.copyWith(
        fontSize: density.calendarDaySize,
        color: _dayNumberColor(t),
        fontWeight: _isToday ? FontWeight.w600 : null,
        // 行高锁 1：格高只有 48–64，日号行的行距抖动会直接把脊线挤出格子。
        height: 1,
      ),
    );
    if (!_isToday) {
      return numberText;
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          numberText,
          const SizedBox(width: 3),
          DecoratedBox(
            decoration: BoxDecoration(
              color: t.ink,
              borderRadius: BorderRadius.circular(2),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
              child: Text(
                l10n.calendarTodayBadge,
                softWrap: false,
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: t.paper,
                  fontWeight: FontWeight.w600,
                  height: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 四段闭环脊线：顺序固定 计划 · 回填 · 复盘 · 心态。
  ///
  /// 已闭合填 `ink`，未闭合留 `hair` —— 灰脊线本身就是「这段还空着」的形状
  /// 提示，所以未闭合段也画出来，不省略。
  Widget _spine(ThemeTokens t, ChannelClosures channels) {
    final List<bool> bits = channels.bits;
    return Row(
      key: const ValueKey('calendar-spine'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < bits.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppTokens.calendarSpineGap),
          Container(
            key: ValueKey<String>('calendar-spine-$i'),
            width: AppTokens.calendarSpineWidth,
            height: AppTokens.calendarSpineHeight,
            decoration: BoxDecoration(
              color: bits[i] ? t.ink : t.hair,
              borderRadius: BorderRadius.circular(
                AppTokens.calendarSpineRadius,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 赭石批注线：有记录但没闭满的日子，日号**正下方**一条短线。
  ///
  /// 位置按设计稿：格内自上而下是「日号 → 批注线 → 脊线」—— 批注线夹在
  /// 日号与脊线之间，表示「这天有缺口」。赭石只承载「缺口」，所以它出现在
  /// 这里而不出现在脊线里；全闭合的日子这条线不画（没有缺口可批注）。
  Widget _gapLine(ThemeTokens t) {
    return Container(
      key: const ValueKey('calendar-gap-line'),
      width: AppTokens.calendarGapLineWidth,
      height: AppTokens.calendarGapLineHeight,
      decoration: BoxDecoration(
        color: t.accent,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }

  /// 两行副文本：第一行节日、第二行联系人纪念日。
  ///
  /// 只在**本月格**渲染。补白格（上/下月的灰日）本就不参与本月口径，给它挂
  /// 节日本身就自相矛盾；而且补白格的日期串属于相邻月份，上游按本月过滤时
  /// 本来也不会给它备数据 —— 两处一起守住，免得哪天上游放松过滤就漏出来。
  ///
  /// 同一行有多个条目时用中文顿号 `、` 连接成一句（派工书 B1.4）：格宽放不下
  /// 的部分由 `maxLines: 1` + 省略号截断，而不是把后面的条目整条丢掉 ——
  /// 丢掉会让「今天既是元旦又是某人生日」这类信息静默消失。
  /// 两行都空时返回空列表，调用点据此不渲染任何副文本行。
  List<Widget> _subLines(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
  ) {
    if (!cell.inMonth) {
      return const <Widget>[];
    }
    return <Widget>[
      if (festivalLabels.isNotEmpty)
        _subLine(
          theme,
          t,
          density,
          key: const ValueKey('calendar-festival-row'),
          text: festivalLabels.join('、'),
        ),
      if (contactLabels.isNotEmpty)
        _subLine(
          theme,
          t,
          density,
          key: const ValueKey('calendar-contact-row'),
          text: contactLabels.join('、'),
        ),
    ];
  }

  /// 单行副文本：高度写死 `calendarSubRowExtent`，占满格宽、居中、超长省略。
  ///
  /// 高度必须由外层 `SizedBox` 定，不能靠 `Text` 自然高度：`height: 1` 只锁住
  /// 一行内部的行距，锁不住这一行实际占多高（中文字体按字号回推 ascent /
  /// descent）。不写死就无法把三档排版预算算准，也就会出现「某一档把脊线挤出
  /// 格子」这种只在某个字号下才犯的病。
  Widget _subLine(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density, {
    required Key key,
    required String text,
  }) {
    return SizedBox(
      key: key,
      height: density.calendarSubRowExtent,
      width: double.infinity,
      child: Center(
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: density.calendarSubTextSize,
            color: t.ink2,
            height: 1,
          ),
        ),
      ),
    );
  }
}
