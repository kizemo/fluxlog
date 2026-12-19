/// 密度三档（TOKENS.md §2.1）。
///
/// 机制：只换这一组变量，正文列宽 / 时间轴宽度 / 栏宽**不动**。
/// 禁止在 widget 里逐处写死像素 —— 一律读本枚举。
enum DensityProfile {
  /// 紧凑档。
  compact(
    bodySize: 14,
    lineHeight: 1.5,
    labelSize: 12,
    h2Size: 17,
    padH: 11,
    padV: 9,
    gapSec: 16,
    calendarCellExtent: 84,
    calendarCellExtentWithLunar: 97,
    calendarCellPadH: 2,
    calendarCellPadV: 5,
    calendarWeekHeaderGap: 12,
    calendarWeekHeaderLineGap: 6,
    calendarMonthNumberSize: 30,
    calendarStatNumberSize: 18,
    calendarDaySize: 14,
    calendarSubRowExtent: 13,
    calendarSubTextSize: 9,
    calendarLunarTextSize: 10,
    calendarFestivalTextSize: 11,
    todayMarkSize: 20,
    controlMinSize: 28,
  ),

  /// 舒适档（默认）。
  comfortable(
    bodySize: 15,
    lineHeight: 1.66,
    labelSize: 12.5,
    h2Size: 19,
    padH: 14,
    padV: 12,
    gapSec: 22,
    calendarCellExtent: 92,
    calendarCellExtentWithLunar: 107,
    calendarCellPadH: 3,
    calendarCellPadV: 6,
    calendarWeekHeaderGap: 16,
    calendarWeekHeaderLineGap: 8,
    calendarMonthNumberSize: 34,
    calendarStatNumberSize: 20,
    calendarDaySize: 15,
    calendarSubRowExtent: 15,
    calendarSubTextSize: 10,
    calendarLunarTextSize: 11,
    calendarFestivalTextSize: 12,
    todayMarkSize: 22,
    controlMinSize: 32,
  ),

  /// 宽松档。
  roomy(
    bodySize: 16.5,
    lineHeight: 1.84,
    labelSize: 13.5,
    h2Size: 21,
    padH: 18,
    padV: 16,
    gapSec: 28,
    calendarCellExtent: 100,
    calendarCellExtentWithLunar: 117,
    calendarCellPadH: 4,
    calendarCellPadV: 7,
    calendarWeekHeaderGap: 20,
    calendarWeekHeaderLineGap: 10,
    calendarMonthNumberSize: 38,
    calendarStatNumberSize: 22,
    calendarDaySize: 16,
    calendarSubRowExtent: 17,
    calendarSubTextSize: 11,
    calendarLunarTextSize: 12,
    calendarFestivalTextSize: 13,
    todayMarkSize: 24,
    controlMinSize: 36,
  );

  /// 构造密度档位；各字段含义见下方同名成员。
  const DensityProfile({
    required this.bodySize,
    required this.lineHeight,
    required this.labelSize,
    required this.h2Size,
    required this.padH,
    required this.padV,
    required this.gapSec,
    required this.calendarCellExtent,
    required this.calendarCellExtentWithLunar,
    required this.calendarCellPadH,
    required this.calendarCellPadV,
    required this.calendarWeekHeaderGap,
    required this.calendarWeekHeaderLineGap,
    required this.calendarMonthNumberSize,
    required this.calendarStatNumberSize,
    required this.calendarDaySize,
    required this.calendarSubRowExtent,
    required this.calendarSubTextSize,
    required this.calendarLunarTextSize,
    required this.calendarFestivalTextSize,
    required this.todayMarkSize,
    required this.controlMinSize,
  });

  /// 正文字号。
  final double bodySize;

  /// 正文行高。
  final double lineHeight;

  /// 标签字号。
  final double labelSize;

  /// 段标题字号。
  final double h2Size;

  /// 卡片内边距横向。
  final double padH;

  /// 卡片内边距纵向。
  final double padV;

  /// 段间距。
  final double gapSec;

  /// 月历单格高度（`TOKENS.md §2.1` 之外的日历专用档位）。
  ///
  /// 月历曾把 `52` 写死在 `GridView.count(mainAxisExtent:)` 里，密度三档
  /// 对它完全失效；换成这一档后三种密度各自给出「一行日号 + 两行副文本 +
  /// 一行脊线」的足够行高。
  ///
  /// B94：日号下方新增两行副文本（节日 / 联系人纪念日），格高因此从
  /// 48 / 56 / 64 抬到 68 / 76 / 84 —— 抬升量 20 = 2 × 副文本行高（13 / 15 / 17）
  /// 再留 6 / 6 / 6 的余量给行间呼吸。
  ///
  /// B96：两行副文本改成**恒占定高槽位**（没有内容的那天也留同高空槽），
  /// 每一格的内容列高度恒定；用户当轮要求「增加每个日期的高度」，格高再抬
  /// 8。排版预算（`AppTokens` 常量实测值）：

  /// ```text
  /// 槽位内容高 = 2×calendarCellPadV + calendarDaySize + 2×calendarSubRowExtent
  ///             + calendarStackGap + calendarGapLineHeight
  ///             + calendarGapLineGap + calendarSpineHeight
  /// 紧凑 = 10 + 14 + 26 + 18 = 68 → 格高 84 ⇒ 余量 16
  /// 舒适 = 12 + 15 + 30 + 18 = 75 → 格高 92 ⇒ 余量 17
  /// 宽松 = 14 + 16 + 34 + 18 = 82 → 格高 100 ⇒ 余量 18
  /// ```
  ///
  /// 余量是格底多出来的呼吸空间（内容列顶对齐 ⇒ 余量落在格底）；**不许**靠
  /// 缩小 `calendarSubRowExtent` / 日号字号 / 批注线高度去省这份高度。
  ///
  /// B97：中文态格内多一行**农历**（农历行 / 节日行 / 纪念日行三行副文本），
  /// 格高因此改走 [calendarCellExtentWithLunar]（97 / 107 / 117）；
  /// **英文态格高不变**（这一档仍 = 英文态格高）。两态排版预算（`18` =
  /// `calendarStackGap + calendarGapLineHeight + calendarGapLineGap +
  /// calendarSpineHeight`）：
  ///
  /// ```text
  /// 英文态（无农历带）：2×padV + daySize + 2×subRow + 18
  ///   紧凑 = 10 + 14 + 26 + 18 = 68 → 格高 84 ⇒ 余量 16
  ///   舒适 = 12 + 15 + 30 + 18 = 75 → 格高 92 ⇒ 余量 17
  ///   宽松 = 14 + 16 + 34 + 18 = 82 → 格高 100 ⇒ 余量 18
  /// 中文态（带农历带）：2×padV + daySize + 3×subRow + 18
  ///   紧凑 = 10 + 14 + 39 + 18 = 81 → 格高 97 ⇒ 余量 16
  ///   舒适 = 12 + 15 + 45 + 18 = 90 → 格高 107 ⇒ 余量 17
  ///   宽松 = 14 + 16 + 51 + 18 = 99 → 格高 117 ⇒ 余量 18
  /// ```
  ///
  /// B100：用户逐字指出「日期和容器顶部距离过近，行间距过小」——
  /// [calendarCellPadV] 由 3 / 3 / 4 抬到 **5 / 6 / 7**，格高再各 +8
  /// （英文态 84 / 92 / 100、中文态 97 / 107 / 117）⇒ 纸面余量
  /// **16 / 17 / 18**（两态相同，只增不减）。
  final double calendarCellExtent;

  /// 月历单格高度（**中文态**：带农历带）。
  ///
  /// B97：中文态格内在日号下面多一行农历日期（`lunarDayLabel`），副文本从
  /// 两行变三行 ⇒ 格高 = [calendarCellExtent] + 一个 [calendarSubRowExtent]
  /// （84 + 13 / 92 + 15 / 100 + 17 = **97 / 107 / 117**）。
  ///
  /// 抬升量恰好等于一个副文本行高 ⇒ **纸面余量两态相同**（B100 起
  /// 16 / 17 / 18），B94 的余量判据不必放宽、语义不变。
  ///
  /// 英文态**不走**这一档（整格不带农历带，格高也不涨）。
  final double calendarCellExtentWithLunar;

  /// 月历单格横向内边距。
  ///
  /// 只做呼吸，不做网格线：格子之间靠留白分隔（无边框），内边距因此
  /// 比一般卡片更小。
  final double calendarCellPadH;

  /// 月历单格纵向内边距（B100）。
  ///
  /// 用户指出「日期和容器顶部距离过近」⇒ 日号离格顶的距离即本档：
  /// 三档 **5 / 6 / 7**（紧凑 / 舒适 / 宽松）。上下各一份计入格高预算，
  /// 见 [calendarCellExtent]。
  final double calendarCellPadV;

  /// 月历 · 星期标题行 ↔ 细线的间距（B98，B100 语义收窄）。
  ///
  /// B98：用户指出星期标题行（月 / 二 / 三 …）与下方日卡过近，标题几乎贴住
  /// 第一行格子，读起来像「标题属于上面那一格」。这一档把标题行与网格撑开
  /// 8 / 10 / 12（随密度档递增，与 [calendarCellPadV] 同属密度变量）。
  ///
  /// B99：用户看完真机仍觉「星期行贴着第一行日卡」—— 三档整体上移一档
  /// ⇒ **10 / 14 / 18**（紧凑 / 舒适 / 宽松）。
  ///
  /// B100：用户逐字指出「周和下面的横线距离过近」—— 根因是横线画在间距
  /// 容器的**上边框**上、紧贴标题行。本轮把细线拆成独立 1px 线：这一档
  /// 专管「星期标题行 ↔ 细线」，三档 **12 / 16 / 20**（舒适档 16 = 用户
  /// 当轮选定值）；细线 ↔ 网格的另一段留白由 [calendarWeekHeaderLineGap]
  /// 承载。两段都**不占格高**。
  final double calendarWeekHeaderGap;

  /// 月历 · 细线 ↔ 日卡网格的间距（B100）。
  ///
  /// 细线（`hairSoft`，1px）画在 [calendarWeekHeaderGap] 之后，本档是线下方
  /// 到第一行日卡网格顶边的留白：三档 **6 / 8 / 10**（紧凑 / 舒适 / 宽松），
  /// 与 [calendarCellPadV] 共同把「细线 ↔ 第一行日号」撑到 ≥ 10px。
  ///
  /// **不占格高**：与 [calendarWeekHeaderGap] 一样是标题区下方的额外留白，
  /// 不动 [calendarCellExtent] / [calendarCellExtentWithLunar] 的排版预算。
  final double calendarWeekHeaderLineGap;

  /// 月历抬头的**大月份号**字号（B101）。
  ///
  /// 月份号是抬头的**主视觉**（左栏），比格内日号大一个量级：三档
  /// **30 / 34 / 38**（紧凑 / 舒适 / 宽松），舒适档 34 = 设计稿「格律」稿
  /// `.lh-main` 的实测值。字体走 `display` 族（衬线），与年月的等宽小字
  /// 拉开层级。
  final double calendarMonthNumberSize;

  /// 月历抬头四格统计的**大数字**字号（B101）。
  ///
  /// 三档 **18 / 20 / 22**（紧凑 / 舒适 / 宽松），舒适档 20 = 设计稿
  /// `.stat b` 的实测值。字体走 `mono` 族（数字等宽），四格读数才能对齐。
  final double calendarStatNumberSize;

  /// 月历日号字号。
  ///
  /// 日号是格子里的主体信息，`labelLarge`（= [labelSize]，12–13.5px）在
  /// 68–84px 的格里明显偏小；这一档让日号落到正文级（14–16px），
  /// 与 `DESIGN.md`「正文 ≥14px」一致。
  final double calendarDaySize;

  /// 月历副文本（**农历行 / 节日行 / 联系人纪念日行**）的单行行高。
  ///
  /// **固定行高而不是让文字自己撑**：格高是 `GridView` 的 `mainAxisExtent`，
  /// 文字一旦按字号自然行高排，副文本就会把格子撑破（RenderFlex
  /// overflow）。所以副文本一律包在 `SizedBox(height: 本令牌)` 里，
  /// 字号再另由 [calendarSubTextSize] / [calendarLunarTextSize] /
  /// [calendarFestivalTextSize] 给，行高的预算才是可算的常量。
  ///
  /// B97：农历行**复用**这一个行高令牌（不新增行高令牌）—— 农历行与节日行、
  /// 纪念日行同高，三行的槽位边界才可能在整张月历里对齐。
  final double calendarSubRowExtent;

  /// 月历**纪念日行**字号。
  ///
  /// 比 [labelSize]（12–13.5px）更小一档：副文本是辅助信息，且要在
  /// 七分之一屏宽里塞下「春节、情人节」这种多节日串。9 / 10 / 11px 是
  /// 桌面缩放下仍可读的下限，放大用 `MediaQuery` 文本缩放兜（不在这里加码）。
  ///
  /// B97：四类文本改成分层字号（**日号 > 节日 > 农历 > 纪念日**），
  /// 这一档**只给纪念日行**用 —— 纪念日是四类里最弱的辅助信息。
  final double calendarSubTextSize;

  /// 月历**农历行**字号。
  ///
  /// B97：农历日期是格内的第二层信息，字号排在节日行之下、纪念日行之上 ——
  /// 10 / 11 / 12px。字号互不相同是这一层的**第一通道**（颜色是第二通道：
  /// 日号 `ink` > 节日 `ink2` > 农历 `meta` > 纪念日 `faint`）。
  final double calendarLunarTextSize;

  /// 月历**节日行**字号。
  ///
  /// B97：节日比农历更重要（万年历惯例：节日比农历醒目），字号排在日号之下、
  /// 农历之上 —— 11 / 12 / 13px。节日用 `ink2` + w600，**不用赭石**
  /// （`accent` / `accentInk` 只承载「缺口 / 警示」语义，格内赭石已由
  /// 缺口批注线承载）。
  final double calendarFestivalTextSize;

  /// 今天标记的实心方块边长。
  ///
  /// 今天 = `ink` 实心方块 + `paper` 反白日号（颜色 × 形状双通道）。方块
  /// 尺寸必须随密度档一起变，否则宽松档里方块会显得比日号还小。
  final double todayMarkSize;

  /// 控件最小可点尺寸（翻月 / 今天按钮）。
  ///
  /// 取代控件内写死的 `28`：紧凑档 28 保住窄屏，宽松档 36 让点击目标
  /// 与放大后的日号同比例。
  final double controlMinSize;
}
