/// 字体族（TOKENS.md §2）。
///
/// 三族各给「首选族 + 兜底族列表」，顺序与 `TOKENS.md` §2 的 CSS 栈**逐字一致**：
/// - `display`：衬线（Fraunces → Noto Serif SC → 宋体），不得用 Inter/Roboto 当唯一 display 族；
/// - `body`：正文（Inter → Noto Sans SC → 微软雅黑 → Segoe UI）；
/// - `mono`：数字与键帽（JetBrains Mono → SFMono → Cascadia → Consolas → Courier New）。
///
/// Flutter 侧：`fontFamily` = 首选族，`fontFamilyFallback` = 兜底列表；
/// 首选族缺字形时 Flutter 按列表顺序回退。
///
/// **口径**：源码只写「原型规定的族名」，不写「本机装了哪个族」。
/// 反例：本机没装 JetBrains Mono，若为此把 `mono` 改写成已装的 `Consolas`，
/// 换到装了 JetBrains Mono 的机器上原型族就永远不生效 —— 机器事实会过期，代码不该记它。
///
/// **打包状态**：五族**随应用自带**，声明在 `pubspec.yaml` 的 `flutter.fonts`
/// （只声明用到的字重，不整目录声明 `assets/fonts/`）：
/// - `Inter` 400 / 500 / 600；
/// - `Fraunces` 400 / 600 / 700；
/// - `JetBrains Mono` 400 / 500；
/// - `Noto Sans SC` 400 —— 由可变字体（`wght` 100–900）**静态实例化**为 `wght=400`，
///   name 表的 subfamily 与 typo-subfamily 均为 `Regular`（不是可变字体的
///   Thin 默认实例）；
/// - `Noto Serif SC` 400 —— 取自 noto-cjk 的 `SubsetOTF` 静态实例，CFF 轮廓
///   经 `Cu2QuPen` 转二次曲线后重建成 `glyf`（31,058 字形全量保留）。
///
/// 五族均为 OFL 1.1，许可证随包分发在 `assets/fonts/licenses/`（五族各一份）。
/// `Noto Sans SC` 是 `bodyFallback` 的首项 ⇒ **中文正文不再依赖系统字体**；
/// `TOKENS.md` §8「桌面端缺字库时必须自带」的要求已满足，`144dpi` / `200%`
/// 字号验收的字库前置条件不再缺失。
///
/// **字号阶梯真源**（口径见 `design-demos/TOKENS.md` §2 与
/// `docs/b138-font-scale-plan.md` §3）：
/// - 主阶梯 11 档 `fs10`–`fs24`：新代码只允许取这 11 档；
/// - 在册例外 6 档 `fs10_5 / fs11_5 / fs12_5 / fs14_5 / fs15_5 / fs22`：只减不增（N7）；
/// - `0` 不入表（隐藏文本技巧）；密度轴（`DensityProfile` 与日历字号）独立，不迁入本表。
/// 使用点只写 `AppFonts.fsNN`，不写裸数字。
class AppFonts {
  const AppFonts._();

  /// 标题族首选：Fraunces（随包自带；缺字时回退到 Noto Serif SC → 宋体）。
  static const String display = 'Fraunces';

  /// 标题族兜底顺序：Noto Serif SC → Songti SC → Georgia → SimSun → serif。
  static const List<String> displayFallback = <String>[
    'Noto Serif SC',
    'Songti SC',
    'Georgia',
    'SimSun',
    'serif',
  ];

  /// 正文字族首选：Inter（随包自带；缺字时回退到 Noto Sans SC → 微软雅黑 → Segoe UI）。
  static const String body = 'Inter';

  /// 正文字族兜底顺序。
  static const List<String> bodyFallback = <String>[
    'Noto Sans SC',
    'PingFang SC',
    'Microsoft YaHei',
    'Segoe UI',
    'system-ui',
    'sans-serif',
  ];

  /// 数字 / 键帽族首选：JetBrains Mono（随包自带）。
  static const String mono = 'JetBrains Mono';

  /// 数字 / 键帽族兜底顺序。
  static const List<String> monoFallback = <String>[
    'SFMono-Regular',
    'Cascadia Mono',
    'Consolas',
    'Courier New',
    'monospace',
  ];

  // ---------------------------------------------------------------------------
  // 字号阶梯真源（主阶梯 11 档 + 在册例外 6 档；TOKENS.md §2 / b138-font-scale-plan.md §3）
  // 命名 = 值派生名 `fs<值>`（小数点写 `_`）；`static const double` 可直接用于
  // `const TextStyle(...)` 与默认参数。`0` 不入表；密度轴不迁入本表。
  // ---------------------------------------------------------------------------

  /// 主阶梯 · 10：小号辅助文字（含 `PriorityMarks` 默认与 1 处 helper 调用）。
  static const double fs10 = 10;

  /// 主阶梯 · 11：辅助 / 微型文字主档。
  static const double fs11 = 11;

  /// 主阶梯 · 12：最高频档（`--fs-label` 12.5 邻近整数档）。
  static const double fs12 = 12;

  /// 主阶梯 · 13：次高频档（正文 / 标签过渡）。
  static const double fs13 = 13;

  /// 主阶梯 · 14：正文小档（TOKENS 正文 ≥14px 硬底线）。
  static const double fs14 = 14;

  /// 主阶梯 · 15：`--fs-body` 舒适档 15px。
  static const double fs15 = 15;

  /// 主阶梯 · 16：正文大档 / 标题小档。
  static const double fs16 = 16;

  /// 主阶梯 · 18：标题档（`_headingFontSize` H2、`mobile_brand_head`）。
  static const double fs18 = 18;

  /// 主阶梯 · 19：`--fs-h2` 19px（`nav_rail` 品牌标题）。
  static const double fs19 = 19;

  /// 主阶梯 · 20：PDF 导出 `pw.TextStyle`（`export_pdf.dart`）。
  static const double fs20 = 20;

  /// 主阶梯 · 24：页头 24px（`calendar_page`、`todo_pool_page`）。
  static const double fs24 = 24;

  /// 在册例外 · 10.5：TOKENS §2.2 已知例外 `.ticks` 10.5px。
  static const double fs10_5 = 10.5;

  /// 在册例外 · 11.5：TOKENS §2.2 已知例外 `.keybar kbd` 11.5px（含 `KeyCap.fontSize`）。
  static const double fs11_5 = 11.5;

  /// 在册例外 · 12.5：`--fs-label` 舒适档 / 密度舒适档 `labelSize` 12.5。
  static const double fs12_5 = 12.5;

  /// 在册例外 · 14.5：`.nav a` 14.5px（`_navLabelFontSize`，`nav_rail.dart`）。
  static const double fs14_5 = 14.5;

  /// 在册例外 · 15.5：learning Markdown D-38-c H3 尺度（`_headingFontSize` 返回）。
  static const double fs15_5 = 15.5;

  /// 在册例外 · 22：learning Markdown D-38-c H1 尺度（`_headingFontSize` 返回）。
  static const double fs22 = 22;
}
