export 'theme_tokens.dart';

/// B 版「墨径 · 账页流」的设计 token。
///
/// 唯一真源是 `design-demos/TOKENS.md`；改这里之前必须先改那份口径文件。
/// 颜色值一律从该文件抄录，不凭记忆改写。
///
/// **分工（Task 41）**：颜色已全部迁到解析式 token 包 `ThemeTokens`
/// （随 `ThemeData.extensions` 按浅色 / 深色下发）；本类只保留**尺寸**，
/// **不再持有任何颜色** —— 想写静态浅色色值会直接编译失败。
/// `export 'theme_tokens.dart';` 让既有的 `import .../theme/app_tokens.dart`
/// 无需新增 import 就能用 `context.tokens`。
class AppTokens {
  const AppTokens._();

  // --- 尺寸 token（与亮度无关，留在本类） ---

  /// 圆角（卡片、按钮、输入框、面板）。禁止大圆角卡。
  static const double radius = 4;

  /// 页签顶角圆角（浏览器标签轮廓）—— **页签顶角族在册例外**（8 > `radius` 4）。
  ///
  /// 母题：「页签 / 文件夹凸耳」（B12 第 2 条 Chrome/Edge 标签参照）。
  /// 只用于标签**顶部**两角（`BorderRadius.vertical(top: …)`）；
  /// 其余圆角一律 `AppTokens.radius`。
  ///
  /// 由 `widgets\goal_blueprint_matrix.dart`（蓝图矩阵四档页签）与
  /// `pages\learning_page.dart`（学习页页签 + 3px 指示条）**共用同一个常量**，
  /// 避免同一母题在两处各写一个 8。
  static const double chromeTabTopRadius = 8;

  /// 卡片之间呼吸。
  static const double gapCard = 12;

  /// 段内元素间距（密度三档变量，舒适档值）。
  static const double gapSec = 22;

  /// 时间轴节点列宽。
  static const double tlWidth = 64;

  /// 时间轴列与正文列间距。
  static const double tlGap = 12;

  /// 窄视口（`< tlNarrowBreakpoint`）时间轴节点列宽（`TOKENS.md:238`）。
  static const double tlWidthNarrow = 52;

  /// 窄视口（`< tlNarrowBreakpoint`）时间轴列与正文列间距（`TOKENS.md:239`）。
  static const double tlGapNarrow = 10;

  // --- 方格时间轴 · 刻度尺（`task36-a-roulette.html` `.ax-hour` / `.ax-half`） ---
  // 只做刻度长度，颜色一律复用 `hair` / `hairStrong`：刻度是装饰线，
  // 不承载信息，也不进语义树。**只增不改**，既有 token 一个不动。

  /// 刻度尺 · 整点刻度长度（原型 `.ax-hour{width:6px}`）。
  static const double axisTickHour = 6;

  /// 刻度尺 · 半点刻度长度（原型 `.ax-half{width:3px}`）。
  static const double axisTickHalf = 3;

  // --- 月历脊线 · 方案 A「脊线格」（`design-demos\calendar-2026-12-14`） ---
  // 脊线是**图形语言**，尺寸跟着批准稿走：四段等宽小竖条，段宽 4、段高 11、
  // 段距 4、圆角 1。只在这里写一次像素，控件里一律引用本组常量。

  /// 脊线单段宽。
  static const double calendarSpineWidth = 4;

  /// 脊线单段高。
  static const double calendarSpineHeight = 11;

  /// 脊线段与段之间的间距。
  static const double calendarSpineGap = 4;

  /// 脊线单段圆角。
  static const double calendarSpineRadius = 1;

  /// 日号行与其下**第一段**（赭石批注线或脊线）之间的竖直间距。
  ///
  /// 设计稿里赭石批注线紧贴日号下方（表示「这天有缺口」），所以这一档
  /// 管的是「日号 → 批注线」；当天没有缺口时，它就是「日号 → 脊线」。
  static const double calendarStackGap = 3;

  /// 赭石批注线与脊线之间的竖直间距。
  static const double calendarGapLineGap = 2;

  /// 赭石批注线宽（「有记录但没闭合」）。
  static const double calendarGapLineWidth = 18;

  /// 赭石批注线高。
  static const double calendarGapLineHeight = 2;

  /// 图例 · 「未记录」描边方块的边长。
  ///
  /// 图例要画出与格子里**同一种**描边，方框太小就看不出是描边而不是
  /// 一块实心色块。
  static const double calendarLegendBoxSize = 10;

  /// 图例 · 相邻两项之间的间距。
  static const double calendarLegendGap = 8;

  /// 日历页右栏的**最小**宽度。
  ///
  /// 并列版式下右栏不会窄于这个值：再窄下去键值行的读数会贴到标签上，
  /// 缺口清单的日期行也要折两次。
  static const double calendarRailMinWidth = 240;

  /// 日历页右栏的**最大**宽度（批准稿 `.rail` 的 300px）。
  ///
  /// 正文宽度富余时右栏也不跟着变胖：读数行拉成一条稀疏长行反而更难
  /// 扫（B87-W4 之前的堆叠版就是这个毛病：770px 宽的行中间空出一大片）。
  static const double calendarRailMaxWidth = 300;

  /// 日历网格单列的最小列距。
  ///
  /// 并列的**前提**是网格还算得开：7 列 × 60px = 420px 是格子里脊线
  /// （28px）与今天墨环还能留住的最小宽度。正文宽度算不出这个列距时就
  /// 堆叠，不把网格压扁去换一个「看起来并排」的版式。
  static const double calendarCellMinPitch = 60;
}
