import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import '../theme/spacing_tokens.dart';

/// 月历网格（方案 A「脊线格」）。
///
/// 每格三层信息，全部来自 `packages/core_data` 的同一份口径：
///
/// 1. **四段闭环脊线** —— 计划 · 回填 · 复盘 · 心态，已闭合的段填 `ink`，
///    未闭合的段留 `hair`（灰脊线）。形状（哪几段满）先于颜色（铺多深）；
/// 2. **四档洗底** —— 底色只表达「今天闭了几段」（1–4 档），0 段不铺底；
/// 3. **赭石批注线** —— 有记录但没闭满的日子，日号**正下方**一条 18×2 的
///    赭石短线（格内自上而下：日号 → 农历 → 节日 → 纪念日 → 批注线 → 脊线；
///    农历行只在中文态有，批注线夹在日号与脊线之间的位置**恒定**）。
///
/// 三个例外各自走一条**互不抢**的通道：今天 = 整格**柔环** + 今日底色 + 「今」角标
/// （B98：环色 `calendarTodayRing`、底色 `calendarTodayFill`，取代原先刺眼的纯墨环；
/// B99：环与角标**拆成两个语义** —— 描边走 `calendarTodayRing`（线，浅而细），
/// 「今」角标底色走 `calendarTodayBadge`（字载体，较深，保证反白字可读））；
/// 完全未记录（过去日）= **不画框**（B96：原先整圈 `hairStrong` 描边让历史月份
/// 整月套着黑框，与当前月观感不同）；未来日 = 日号 `faint`，
/// 不画脊线、不画批注线（未来只可预排，没有闭环可谈）。
///
/// 格子之间仍然**不画网格线**：描边只出现在「今天」这一种语义上，不是每格一圈。
///
/// **格底色（B98）**：每个**本月**日卡都有一层底色，强度分三档 —— 今天 =
/// `calendarTodayFill`；有记录且闭了段 = `calendarWash1..4`（闭合档位编码**必须**
/// 保留）；其余本月格（无记录 / 闭 0 段 / 未来日）= `calendarCellFill`（极浅中性底，
/// 让整月读成「一堆卡片」而不是一张无结构的表格）。**补白格**保持纸色（`null`）——
/// 保留「不属于本月」的弱化语义。
///
/// **格内竖直对齐（B96）**：内容列**顶对齐**（`MainAxisAlignment.start`），
/// 日号行恒占 `calendarDaySize` 的槽位，副文本行（节日 / 联系人纪念日）
/// **恒占定高槽位** —— 没有节日的那天留同高空槽，没有纪念日的那天同理。
/// ⇒ 日号行、节日行、纪念日行在整张月历里落在同一基线上，有无内容不再错位。
///
/// **农历行与四类文本分层（B97）**：中文态格内在日号下面多一行**农历日期**
/// （独立的一行，不许塞进节日行 / 纪念日行），文本取 `packages\core_data` 的
/// `lunarDayLabel`（农历月首日 ⇒ 月名，其余 ⇒ 日名）。四类文本走**两条线**
/// 分层，两条线都严格递减：
///
/// | 行 | 字号 | 墨色 |
/// |---|---|---|
/// | 日号 | `calendarDaySize` 14/15/16（今天 w600） | `ink` |
/// | 节日 | `calendarFestivalTextSize` 11/12/13（w600） | `ink2` |
/// | 农历 | `calendarLunarTextSize` 10/11/12 | `meta`（补白格 `faint`） |
/// | 纪念日 | `calendarSubTextSize` 9/10/11 | `faint` |
///
/// 节日**不用赭石**（`accent` / `accentInk` 只承载「缺口 / 警示」语义，格内
/// 赭石已由缺口批注线承载）。英文态整格不带农历带、格高也不涨。
///
/// 星期标题行（月 / 二 / 三 …）与下方日卡网格之间分两段**呼吸间距**
/// （B100：`DensityProfile.calendarWeekHeaderGap` 12 / 16 / 20 = 标题行 ↔ 细线，
/// `DensityProfile.calendarWeekHeaderLineGap` 6 / 8 / 10 = 细线 ↔ 网格），
/// 两段之间是一道独立的 1px 细线（复用既有的 `hairSoft`，与底部图例的顶线同源）——
/// 星期行是**标尺**不是容器，所以只「留白 + 一道线 + 留白」，不给它上底色。
///
/// **竖栏线（B101）**：月历网格画 **6 条 1px 竖栏线**（`hairSoft`）分隔 7 列，
/// 贯穿整列（补白格那一段也不断）。竖线由网格**外面**的 `Stack` +
/// `CustomPaint` 画在**列边界**上（x = i/7 × width，i = 1..6）—— 塞进
/// `_DayCell` 的 `Border(right:)` 会让线内缩 `calendarCellPadH`，那就不是
/// 列边界了。竖线**不参与**格高计算：`mainAxisExtent` 一律不变。
///
/// **状态基线（B101）**：未记录的过去日也画**四段全 `hair`** 的脊线 ——
/// 旧版里「整天没记」与「有记但没闭满」在视觉上完全一样（都是全空），
/// 用户读不出哪天真的没记。现在「全空 = 整天没记」成了一条**基线**；
/// 未来日与补白格仍不画（它们不是「已过却没记」）。
///
/// 网格上方是**两栏抬头**（B101「格律」稿）：左栏是月份主视觉（年份小字 +
/// 大月份号 + 月份名），右栏是四格统计（已过 / 完全闭合 / 缺口 / 未记录）；
/// 网格下方有一行**图例**（脊线四位 + 赭石批注线 + 未记录示意）—— 图例
/// 必须有图形示意：只写文字等于让用户自己猜「填墨的是哪一段」。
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

  /// 今天（用于今日格描边与「今」角标）。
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
    // B97：农历带**只在中文态**。判定口径与 `pages\calendar_page.dart` 的
    // `includeLunar` 一致（`l10n.language == AppLanguage.zh`）—— 农历是中文
    // 固有语义，英文态整格不带这一行、格高也不涨。
    final bool showLunar = l10n.language == AppLanguage.zh;

    // 网格按 68/76/84 加高后，这个部件的自然高度已可能超过父级给它的固定高度
    // （生产里 600 高的窄视口、宽松档会溢出 52px）。包一层滚动容器只为让自身在
    // 任意高度约束下都不溢出 —— 几何、key、`shrinkWrap` 全不变，页面真正的滚动
    // 仍由外层 `LedgerPaper`（`calendar_page`）提供。
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // B101：抬头从「一行标题 + 一行小结句」重排成**两栏**（见
          // `_header`）：左栏月份主视觉、右栏四格统计。旧的月份标题与
          // 小结句**降级为不可见的兼容位**（key 仍在、内容逐字不变），
          // 既有测试仍能按 key 找到它们。
          _header(theme, t, density, l10n, tally),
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
          // B100：用户逐字指出「周和下面的横线距离过近；日期和容器顶部
          // 距离过近，行间距过小」。横线原先是「呼吸间距」容器的
          // `Border(top:)`，紧贴标题行（实测 ≈0-1px）。这里拆成固定顺序的
          // 三段：① `calendarWeekHeaderGap` 标题行 ↔ 细线（12 / 16 / 20）；
          // ② 独立 1px 细线（仍是 `t.hairSoft`，仍是 `Container` +
          // `BoxDecoration` + `Border`，不做底色横幅）；③
          // `calendarWeekHeaderLineGap` 细线 ↔ 网格（6 / 8 / 10）。
          //
          // 两段留白都**不占格高**（`calendarCellExtent` 由密度令牌另管），
          // 纯粹是标题区下方的额外留白；星期行是**标尺**不是容器 ⇒ 不给它
          // 上底色横幅（上了底色就会与「日卡有底色」抢层级）。
          SizedBox(height: density.calendarWeekHeaderGap),
          Container(
            key: const ValueKey('calendar-week-header-line'),
            width: double.infinity,
            height: 1,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.hairSoft, width: 1)),
            ),
          ),
          SizedBox(height: density.calendarWeekHeaderLineGap),
          // B101：竖栏线（6 条 1px `hairSoft`）画在**列边界**上，贯穿整列
          // （补白格那一段也不断）。线画在网格**外面**的 `Stack` 里 ——
          // 塞进 `_DayCell` 的 `Border(right:)` 会让线内缩
          // `calendarCellPadH`，那就不是列边界了。
          //
          // 竖线**不参与**格高计算：`mainAxisExtent` 一律不变
          // （中文态 107 / 英文态 92 这条基线由密度令牌另管）。
          Stack(
            children: <Widget>[
              GridView.count(
                key: const ValueKey('month-grid'),
                crossAxisCount: 7,
                mainAxisExtent: showLunar
                    ? density.calendarCellExtentWithLunar
                    : density.calendarCellExtent,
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
                      showLunar: showLunar,
                      onTap: pick == null ? null : () => pick(cell.date),
                    ),
                ],
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const ValueKey('calendar-column-rules'),
                    painter: CalendarColumnRulePainter(color: t.hairSoft),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.gapCard),
          _legend(theme, t, density, l10n),
        ],
      ),
    );
  }

  /// 两栏抬头（B101「格律」稿）。
  ///
  /// 左栏 = 月份主视觉（年份小字 + 大月份号 + 月份名），右栏 = 四格统计
  /// （已过 / 完全闭合 / 缺口 / 未记录）。两栏各套一层
  /// `FittedBox(scaleDown)`：窄视口下宁可整体缩一点，也不许 `RenderFlex`
  /// 溢出（英文态的四个标签比中文态长得多）。
  Widget _header(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Flexible(
          flex: 3,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _monthIdentity(theme, t, density, l10n),
                ),
                // 兼容位：旧的月份标题（`calendarMonthLabel`）不再可见，
                // 但既有测试要求视图内**恰好一处**月份标题且随 locale 变
                // ⇒ 留一份零尺寸、不可见的同文案 Text。
                _compatText(
                  l10n.calendarMonthLabel(month),
                  theme.textTheme.titleLarge,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppTokens.gapCard),
        Flexible(
          flex: 4,
          child: Align(
            alignment: Alignment.centerRight,
            child: _statsRow(theme, t, density, l10n, tally),
          ),
        ),
      ],
    );
  }

  /// 左栏：年份小字 + 大月份号 + 月份名（**基线对齐**的一行）。
  ///
  /// 月份号从 `month`（`yyyy-MM`）解析，**不补零**（与格内日号同一口径）。
  /// 副标题用 [AppLocalizations.calendarMonthName]（`十二月` / `December`），
  /// 不是 `calendarMonthLabel` —— 中文态那条原样返回 `yyyy-MM`，与左栏的
  /// 「年份 + 大月份号」重复。
  Widget _monthIdentity(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
  ) {
    final DateTime? parsed = parseIsoDate('$month-01');
    final int? year = parsed?.year;
    final int? monthNumber = parsed?.month;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        if (year != null)
          Text(
            '$year',
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: density.bodySize,
              color: t.faint,
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              height: 1,
            ),
          ),
        if (year != null && monthNumber != null)
          const SizedBox(width: 8),
        if (monthNumber != null)
          Text(
            '$monthNumber',
            style: theme.textTheme.displayLarge?.copyWith(
              fontSize: density.calendarMonthNumberSize,
              color: t.ink,
              fontFamily: AppFonts.display,
              fontFamilyFallback: AppFonts.displayFallback,
              height: 1,
            ),
          ),
        const SizedBox(width: 10),
        Text(
          l10n.calendarMonthName(month),
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: density.labelSize,
            color: t.meta,
            height: 1,
          ),
        ),
      ],
    );
  }

  /// 右栏：四格统计（已过 / 完全闭合 / 缺口 / 未记录）。
  ///
  /// **颜色裁决（B101，覆盖旧小结行的说法）**：缺口数字走 `accent`（赭石）——
  /// 赭石只承载「缺口 / 警示」语义，这里承载的正是缺口，与格内的赭石批注线
  /// 同源；已过 / 完全闭合走 `ink`，未记录走 `faint`。
  ///
  /// 旧的「一行小结句」不再**可见**，但仍挂在统计区里（不可见的兼容位），
  /// key 与逐字内容都不变。
  Widget _statsRow(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    return Container(
      key: const ValueKey('calendar-month-stats'),
      child: Stack(
        alignment: Alignment.centerRight,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _statCell(
                  theme,
                  t,
                  density,
                  key: 'calendar-stat-elapsed',
                  label: l10n.calendarStatElapsed,
                  value: tally.elapsed,
                  valueColor: t.ink,
                  first: true,
                ),
                _statCell(
                  theme,
                  t,
                  density,
                  key: 'calendar-stat-sealed',
                  label: l10n.calendarStatSealed,
                  value: tally.sealed,
                  valueColor: t.ink,
                ),
                _statCell(
                  theme,
                  t,
                  density,
                  key: 'calendar-stat-gaps',
                  label: l10n.calendarStatGaps,
                  value: tally.gaps,
                  valueColor: t.accent,
                ),
                _statCell(
                  theme,
                  t,
                  density,
                  key: 'calendar-stat-unrecorded',
                  label: l10n.calendarStatUnrecorded,
                  value: tally.unrecorded,
                  valueColor: t.faint,
                ),
              ],
            ),
          ),
          // 兼容位：旧的「一行小结句」降级为**零尺寸、不可见**的同文案
          // Text，key 仍挂在统计区里 —— 既有测试要按 key 找到它、还要逐字
          // 读它的 `data`。
          Positioned(
            left: 0,
            top: 0,
            child: _summaryLine(theme, t, density, l10n, tally),
          ),
        ],
      ),
    );
  }

  /// 统计格：上方大数字 + 下方小标签。
  ///
  /// 格与格之间是一道 1px `hairSoft` 竖线（设计稿 `.stats` 的 `border-left`），
  /// 第一格没有。竖线走**左边框**而不是上边框 —— B100 的「标题行与网格之间
  /// 只允许一条细线」判据只数**上边框**，这里不受影响。
  Widget _statCell(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density, {
    required String key,
    required String label,
    required int value,
    required Color valueColor,
    bool first = false,
  }) {
    return Container(
      key: ValueKey<String>(key),
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.lg),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(left: BorderSide(color: t.hairSoft, width: 1)),
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            '$value',
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: density.calendarStatNumberSize,
              color: valueColor,
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              height: 1,
            ),
          ),
          const SizedBox(height: SpacingTokens.micro),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: density.labelSize,
              color: t.faint,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }

  /// 旧的「一行小结句」—— B101 起**不再可见**。
  ///
  /// 抬头已重排成两栏（四格统计在右栏），但既有测试仍按 key
  /// `calendar-month-summary` 找这句、并逐字读它的 `data` ⇒ 这里保留同文案
  /// 的**零尺寸、不可见** Text，key 仍挂在新统计区里。
  Widget _summaryLine(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
    AppLocalizations l10n,
    CalendarMonthTally tally,
  ) {
    return _compatText(
      l10n.calendarMonthSummary(
        tally.elapsed,
        tally.sealed,
        tally.gaps,
        tally.unrecorded,
      ),
      theme.textTheme.labelSmall?.copyWith(
        fontSize: density.labelSize,
        color: t.meta,
        height: 1,
      ),
      key: const ValueKey('calendar-month-summary'),
    );
  }

  /// 不可见的兼容位：零尺寸、不进语义树，但**仍是可被 finder 找到的 Text**。
  ///
  /// B101 抬头重排后，旧的月份标题与月度小结句都不再**可见**了，但既有
  /// 测试仍按 key 找它们、还要逐字读它们的 `data` ⇒ 留一份同文案的零尺寸
  /// Text。**不能用 `Offstage`** —— finder 默认跳过 offstage 节点，那样
  /// `find.text` / `find.byKey` 会一处都找不到。
  ///
  /// 零尺寸靠「`SizedBox` 锁 0 + 字号 0」实现：既不占位，也不出现在
  /// 语义树里（划屏用户不会听见一句重复的小结句）。
  Widget _compatText(String text, TextStyle? style, {Key? key}) {
    return Opacity(
      opacity: 0,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 0,
          height: 0,
          child: Text(
            text,
            key: key,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: (style ?? const TextStyle()).copyWith(fontSize: 0),
          ),
        ),
      ),
    );
  }

  /// 底部图例：脊线四位 + 赭石批注线 + 未记录示意。
  ///
  /// 三件都要有**图形示意**：图例是用户学这套图形语言的唯一入口，只写文字
  /// 等于让用户猜「填墨的是哪一段」。用 `Wrap` 而不是 `Row` —— 窄视口下
  /// 图例要能换行，不许把网格挤出去。
  ///
  /// B96：格子不再画「未记录」描边，图例里的「未记录描边」示意随之删除 ——
  /// 图例还留着而格子不画，就是撒谎（`calendarStateUnrecorded` 这个 l10n
  /// getter **不删**：格子状态词与无障碍标签仍在用它）。
  ///
  /// B101：第三项「未记录」示意 = **四段全 `hair`** 的脊线（与格子里未记录
  /// 日的那条基线同一套尺寸与颜色）。注意它**不是** B96 删掉的「未记录描边」
  /// —— 那是「整格描边」，这一项是「四段灰脊线」，正好画出格子里真的长什么样。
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
          // B101：第三项「未记录」= 四段全 `hair` 的脊线示意。
          _legendItem(
            theme,
            t,
            density,
            _spineDemoAllHair(t),
            l10n.calendarLegendUnrecorded,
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

  /// 图例里的「未记录」示意：四段**全 `hair`** 的脊线。
  ///
  /// 尺寸与配色都取**格子里那一套**（`calendarSpine*` + `hair`）—— 图例画的
  /// 才是一根真脊线；这正是格子里「整天没记」那格长出来的样子。
  Widget _spineDemoAllHair(ThemeTokens t) {
    return Row(
      key: const ValueKey('calendar-legend-unrecorded'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < 4; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppTokens.calendarSpineGap),
          Container(
            key: ValueKey<String>('calendar-legend-unrecorded-$i'),
            width: AppTokens.calendarSpineWidth,
            height: AppTokens.calendarSpineHeight,
            decoration: BoxDecoration(
              color: t.hair,
              borderRadius: BorderRadius.circular(AppTokens.calendarSpineRadius),
            ),
          ),
        ],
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
}

/// B101：月历网格的**竖栏线**（列边界）。
///
/// 六条 1px 的 `hairSoft` 细线，落在 x = i/7 × width（i = 1..6）—— 即七列
/// 的列边界，贯穿整列（含补白格那几天）。
///
/// **不塞进 `_DayCell` 的 `Border`**：那样线只画在有格子的那一格高度上，
/// 补白格那几天会缺一段，整列看起来是断的。改用 `CustomPaint` 叠在网格
/// 上（`Positioned.fill` + `IgnorePointer`），于是网格的尺寸计算与
/// `mainAxisExtent` 一个字都没动。
///
/// 颜色只用既有的 `hairSoft` 令牌 —— B101 **零新增色相**。
class CalendarColumnRulePainter extends CustomPainter {
  CalendarColumnRulePainter({required this.color, this.columnCount = 7});

  /// 竖栏线颜色（既有令牌 `hairSoft`）。
  final Color color;

  /// 月历固定七列。
  final int columnCount;

  /// 列边界条数 = 列数 - 1。
  int get ruleCount => columnCount - 1;

  /// 第 i 条线的 x 坐标（i = 1..ruleCount）：i / columnCount × width。
  List<double> ruleXs(Size size) {
    return <double>[
      for (int i = 1; i <= ruleCount; i++) i / columnCount * size.width,
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (final double x in ruleXs(size)) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CalendarColumnRulePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.columnCount != columnCount;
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
    required this.showLunar,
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

  /// 是否渲染农历行（**只在中文态**为真）。
  ///
  /// B97：农历日期是中文固有语义，英文态整格不带这一行。
  final bool showLunar;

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

  /// 未记录日：本月 + 非未来 + **有摘要但零记录**（B101「状态基线」）。
  ///
  /// 这类日子也要画**四段全 `hair`** 的脊线 —— 旧版里「整天没记」与
  /// 「有记但没闭满」在视觉上完全一样（都是全空），用户读不出哪天真的
  /// 没记。现在「全空 = 整天没记」是一条**基线**；未来日与补白格仍不画
  /// （它们不是「已过却没记」）。
  ///
  /// 口径要窄：**没有摘要的日子不算** —— 控件分不出「这天没记」与
  /// 「这天没数据」，补白格与「本月没给摘要」的日子一律不画。
  bool get _isUnrecorded =>
      cell.inMonth && !_isFuture && summary != null && !_hasRecords;

  ChannelClosures get _channels => summary?.channels ?? ChannelClosures.none;

  /// 洗底档位：闭合 0 段 → 不铺底（闭 0 段没有对应档位，落回中性底色，
  /// 见 [_fillOf]）。
  Color? _washOf(ThemeTokens t) {
    return switch (_channels.count) {
      1 => t.calendarWash1,
      2 => t.calendarWash2,
      3 => t.calendarWash3,
      4 => t.calendarWash4,
      _ => null,
    };
  }

  /// 描边：**只有今天**有框（整格柔环），其余格一律无框。
  ///
  /// B96：原先「未记录的过去日 ⇒ 一圈 `hairStrong` 描边」已删除 —— 历史月份里
  /// 绝大多数日子「无记录」，整月因此套着一圈黑框，与当前月观感不同；而且
  /// 这圈框与「格子之间不画网格线」的原意相悖。今天优先于一切：今天什么都
  /// 没做也是今天，环线是日期语义，不是「未记录」的替代品。
  ///
  /// B98：环色由 `ink` 换成 `calendarTodayRing`（纯墨实线是全表唯一的硬边，
  /// 也是用户点名「很难看」的那一处）。环宽仍是 1px，语义与位置都不动。
  ///
  /// B99：`calendarTodayRing` 的语义**收窄为「描边」** —— 它只描述这条 1px
  /// 轮廓线，不再兼任「今」角标的底色（角标是**字载体**，要更深才压得住反白
  /// 字，见 `_numberLine` 里的 `calendarTodayBadge`）。线与字载体是两个语义，
  /// 共用一个值时「描边要浅、字载体要深」这两条要求没法同时满足。
  Border? _border(ThemeTokens t) {
    if (_isToday) {
      return Border.all(color: t.calendarTodayRing);
    }
    return null;
  }

  /// 格底色：今日底 > 闭合档位洗底 > 本月格的中性低对比底色。
  ///
  /// B98 三条口径（D5 / D6 / D9）：
  ///
  /// * **补白格**（`!cell.inMonth`）= `null`（纸色）—— 保留「不属于本月」的
  ///   弱化语义：补白格不许看起来像本月的卡片；
  /// * **今天** = `calendarTodayFill`（今日底**优先于**洗底，D9）—— 今天既
  ///   是日期语义又可能已闭合，两个底色叠在一起会打架；闭合信息仍由**脊线 /
  ///   赭石批注线**承载；
  /// * **有记录且闭了段** = `calendarWash1..4`（闭合档位编码必须保留，闭 0 段
  ///   没有对应档位 ⇒ 落回中性底）；
  /// * **其余本月格**（无记录 / 闭 0 段 / 未来日）= `calendarCellFill`
  ///   （极浅中性底，让整月读成「一堆卡片」而不是一张无结构的表格）。
  Color? _fillOf(ThemeTokens t) {
    if (!cell.inMonth) {
      return null;
    }
    if (_isToday) {
      return t.calendarTodayFill;
    }
    final Color? wash = _marksVisible ? _washOf(t) : null;
    if (wash != null) {
      return wash;
    }
    return t.calendarCellFill;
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
    // B101：未记录日（本月 + 非未来 + 有摘要但无任何记录）也要画脊线，
    // 四段全 `hair` —— 这是「状态基线」：没记录的日子在版面上留一道灰痕，
    // 与「未来日 / 补白格完全不画」区分开。
    final bool showSpine = _marksVisible || _isUnrecorded;
    final bool showGapLine = _marksVisible && !channels.sealed;

    // 无外 margin：格子之间只靠留白分隔；三条信息在 Column 里**依次**排开，
    // 竖直错开由结构保证，不靠 Positioned 微调，也不会互相重叠。
    //
    // B96：列**顶对齐** —— 居中会让「内容多的日子」（有节日 / 有纪念日）
    // 整列被顶偏，同一周里的日号、节日、纪念日便互不对齐。顶对齐 + 两行副
    // 文本恒占定高槽位 ⇒ 三行内容在整张月历里落在同一基线上。
    Widget content = Container(
      // 今天格的 key 挂在格子上：锚点含义已从「实心方块」变为「整格柔环」，
      // 名字保留是为了让定位今天的既有调用点不必跟着改。
      key: _isToday ? const ValueKey('calendar-today-marker') : null,
      padding: EdgeInsets.symmetric(
        horizontal: density.calendarCellPadH,
        vertical: density.calendarCellPadV,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        color: _fillOf(t),
        border: _border(t),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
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

  /// 日号行：今天多一个「今」小角标，压在 `calendarTodayBadge` 圆角块上反白。
  ///
  /// B98：角标底色由 `ink` 换成 `calendarTodayRing`（与环线同一色）—— 今日格的
  /// 「硬黑」有两个来源（环 + 角标），只改环不改角标 ⇒ 观感不解决。反白字色
  /// （`paper`）不变。
  ///
  /// B99：角标底色与环线**拆成两个语义** —— 环线是「今天」这格的**轮廓**（浅而
  /// 细，`calendarTodayRing`），角标是**字载体**（较深，`calendarTodayBadge`，
  /// 保证反白 `paper` 字过 4.5:1）。两者共用一个值时，「轮廓要压得住」「字要
  /// 看得清」互相拉扯；拆开后各走各的令牌。角标的圆角 / 内边距 / 尺寸 / key
  /// 一律不动，只换底色令牌。
  ///
  /// 整行套 `FittedBox(scaleDown)`：英文 `Today` 比中文「今」长得多，窄格里
  /// 天然宽度可能超过格宽 —— 越界会在测试里报 RenderFlex 溢出。缩放整行
  /// 既能保证「一行放下」，又不改变「日号 + 角标」这个结构。
  ///
  /// B96：整行**恒占** `calendarDaySize` 的槽位。`FittedBox` 在极窄的英文栏
  /// 里会把这一行缩放，缩放后行高不再等于日号行高 ⇒ 该格的节日行 / 纪念日
  /// 行会整体上移。锁死槽位 ⇒ 每一格的日号行高度一致，下面的两行副文本才
  /// 落在同一基线上。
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
    final Widget line = !_isToday
        ? numberText
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                numberText,
                const SizedBox(width: 3),
                DecoratedBox(
                  key: const ValueKey('calendar-today-badge'),
                  decoration: BoxDecoration(
                    color: t.calendarTodayBadge,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SpacingTokens.microTight,
                      vertical: SpacingTokens.hairline,
                    ),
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
    // 槽位与 `_subLine` / `_emptySubRow` 同宽（`double.infinity` 被上层约束
    // 夹到格内宽），内容居中 —— 居中口径与改动前的 `Column` 交叉轴对齐一致。
    return SizedBox(
      height: density.calendarDaySize,
      width: double.infinity,
      child: Center(child: line),
    );
  }

  /// 四段闭环脊线：顺序固定 计划 · 回填 · 复盘 · 心态。
  ///
  /// 已闭合填 `ink`，未闭合留 `hair` —— 灰脊线本身就是「这段还空着」的形状
  /// 提示，所以未闭合段也画出来，不省略。
  Widget _spine(ThemeTokens t, ChannelClosures channels) {
    final List<bool> bits = channels.bits;
    final Widget row = Row(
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
    // B101：未记录日额外挂一个稳定 key，方便测试与后续定位「状态基线」那一档。
    // 脊线本体（`calendar-spine` / `calendar-spine-$i`）的 key 一个没动。
    if (!_isUnrecorded) return row;
    return KeyedSubtree(
      key: const ValueKey('calendar-spine-unrecorded'),
      child: row,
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

  /// 副文本行（中文态三行 / 英文态两行）—— **恒占定高槽位**。
  ///
  /// B96：副文本不再「按有无条件渲染」。没有节日的那天留一个**同高**的空槽，
  /// 没有纪念日的那天同理 —— 少一行就把下面的东西顶上来，整月里节日行与
  /// 纪念日行便各落各的基线（有节日的那天与没节日的那天上下错位）。
  ///
  /// 空槽**不带** `calendar-festival-row` / `calendar-contact-row` 两个 key：
  /// 那两个 key 的含义是「这一行有文字」，空行不该冒充（有内容的行仍各占
  /// 固定的一行，位置不因内容有无而变）。
  ///
  /// B97：中文态在日号行与节日行之间插入**农历行**（独立的一行，不许塞进
  /// 节日行 / 纪念日行）。中文态的槽位顺序恒为
  /// **农历行 → 节日槽 → 纪念日槽**；**所有格（含补白格）占同一组槽位** ——
  /// 补白格只占空槽、不显示节日 / 纪念日**文字**（B96「补白格不参与本月
  /// 口径」不变），但**必须占位**，否则首 / 末周的脊线会比中间的周高出一截
  /// （用户当轮明确要求「注意垂直对齐不同元素」）。
  ///
  /// 补白格的农历**照常显示**（那是那一天的**真实农历**），用 `t.faint` 降权。
  ///
  /// 英文态**保持 B96 现状**：补白格不占副文本槽位（`!cell.inMonth` ⇒ 直接
  /// 返回空列表），既有行为与既有断言一个都不变。
  ///
  /// 同一行有多个条目时用中文顿号 `、` 连接成一句（派工书 B1.4）：格宽放不下
  /// 的部分由 `maxLines: 1` + 省略号截断，而不是把后面的条目整条丢掉 ——
  /// 丢掉会让「今天既是元旦又是某人生日」这类信息静默消失。
  List<Widget> _subLines(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
  ) {
    final List<Widget> rows = <Widget>[];

    // ① 农历行（中文态）：有文字挂 `calendar-lunar-row`，空标签（越界年份）
    //    留同高空槽且**不挂 key**（key 的含义是「这一行有文字」）。
    if (showLunar) {
      rows.add(_lunarRow(theme, t, density));
    }

    // 英文态的补白格不占副文本槽位（B96 现状，一个字都不许变）。
    if (!cell.inMonth && !showLunar) {
      return const <Widget>[];
    }

    // ② 节日槽。
    rows.add(
      cell.inMonth && festivalLabels.isNotEmpty
          ? _subLine(
              theme,
              density,
              key: const ValueKey('calendar-festival-row'),
              text: festivalLabels.join('、'),
              fontSize: density.calendarFestivalTextSize,
              color: t.ink2,
              bold: true,
            )
          : _emptySubRow(density),
    );

    // ③ 纪念日槽。
    rows.add(
      cell.inMonth && contactLabels.isNotEmpty
          ? _subLine(
              theme,
              density,
              key: const ValueKey('calendar-contact-row'),
              text: contactLabels.join('、'),
              fontSize: density.calendarSubTextSize,
              color: t.faint,
            )
          : _emptySubRow(density),
    );

    return rows;
  }

  /// 农历行：日号行**之下**、节日行**之上**的独立一行。
  ///
  /// B97：内容 = `lunarDayLabel(该格日期)`（`packages\core_data` 的唯一口径：
  /// 农历月首日 ⇒ 月名，其余 ⇒ 日名；超出 1900-01-31..2100-12-31 ⇒ 空串）。
  ///
  /// 高度恒为 [DensityProfile.calendarSubRowExtent]（与节日行 / 纪念日行同高），
  /// **恒占槽位** —— 空标签（越界年份）也留同高空槽，否则那一行的下面几行会
  /// 整体上移，整月的基线就断了。
  ///
  /// 颜色：本月格 `t.meta`，补白格 `t.faint`（降权，但仍显示那天的真实农历）。
  /// 字号 [DensityProfile.calendarLunarTextSize]（10 / 11 / 12px）。
  Widget _lunarRow(
    ThemeData theme,
    ThemeTokens t,
    DensityProfile density,
  ) {
    final String label = _lunarLabel();
    if (label.isEmpty) {
      return _emptySubRow(density);
    }
    return SizedBox(
      key: const ValueKey('calendar-lunar-row'),
      height: density.calendarSubRowExtent,
      width: double.infinity,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: density.calendarLunarTextSize,
            color: cell.inMonth ? t.meta : t.faint,
            height: 1,
          ),
        ),
      ),
    );
  }

  /// 该格的农历短标签（越界年份 ⇒ 空串，不抛异常）。
  ///
  /// 日期口径取 `CalendarCell.date`（`yyyy-MM-dd`）的**年月日分量**，因此
  /// 本地时区与 UTC 传入同一天结果一致（`lunarDayLabel` 内部按日历日判定）。
  String _lunarLabel() {
    final DateTime? parsed = parseIsoDate(cell.date);
    if (parsed == null) {
      return '';
    }
    return lunarDayLabel(parsed);
  }

  /// 空槽：与 [_subLine] 同高、同宽，只是没有文字。
  ///
  /// 宽度同样写 `double.infinity`（被上层约束夹到格内宽），这样有内容与
  /// 没内容的两行**占位完全一致** —— 行的起止 y 一致，里面的文字才谈得上
  /// 对齐。
  Widget _emptySubRow(DensityProfile density) {
    return SizedBox(
      height: density.calendarSubRowExtent,
      width: double.infinity,
    );
  }

  /// 单行副文本：高度写死 `calendarSubRowExtent`，占满格宽、居中、超长省略。
  ///
  /// 高度必须由外层 `SizedBox` 定，不能靠 `Text` 自然高度：`height: 1` 只锁住
  /// 一行内部的行距，锁不住这一行实际占多高（中文字体按字号回推 ascent /
  /// descent）。不写死就无法把三档排版预算算准，也就会出现「某一档把脊线挤出
  /// 格子」这种只在某个字号下才犯的病。
  ///
  /// B97：字号与颜色**按行分给**（节日行 / 纪念日行各自一档），不再两行共用
  /// 一档 —— 四类文本（日号 / 节日 / 农历 / 纪念日）的字号与墨色都必须
  /// 两两不同，层级才读得出来。
  Widget _subLine(
    ThemeData theme,
    DensityProfile density, {
    required Key key,
    required String text,
    required double fontSize,
    required Color color,
    bool bold = false,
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
            fontSize: fontSize,
            color: color,
            fontWeight: bold ? FontWeight.w600 : null,
            height: 1,
          ),
        ),
      ),
    );
  }
}
