/// 共享间距 token（B137 · W1）。
///
/// 本文件是**间距 token 的唯一真源**：口径见 `design-demos/TOKENS.md` §3，
/// 改这里之前必须先改那份口径文件（沿用 `app_tokens.dart` 的同一句提示口径）。
///
/// 间距有**两条轴**，彼此**不耦合**：
/// - **静态间距轴** = 本类（固定值，不随密度档变化）；
/// - **密度轴** = `DensityProfile.padH / padV / gapSec`（随密度档变化，不在本类）。
///
/// **只增不改**：既有 `AppTokens.gapCard / gapSec / tlGap` 一个都不动，
/// 本类是**新增**的静态间距轴。
class SpacingTokens {
  const SpacingTokens._();

  // --- 主阶梯（4px 栅格）---

  /// 超小档 **4**：图标与文字之间、芯片内元素之间。
  static const double xs = 4;

  /// 小档 **8**：同组控件之间、紧凑排版。
  static const double sm = 8;

  /// 中档 **12**：卡片之间呼吸、段内元素间距。
  static const double md = 12;

  /// 大档 **16**：区块之间的分隔。
  static const double lg = 16;

  /// 加大档 **24**：页面级留白。
  static const double xl = 24;

  /// 最大档 **32**：一格账页横线这样的大尺度呼吸。
  static const double xxl = 32;

  // --- 在册例外档（off-ladder）---
  //
  // 例外档**只减不增**：只允许被主阶梯消化掉，不允许再长出新值。
  // 若确需新增例外档，必须先走**用户签收**，再登记进本节与
  // `design-demos/TOKENS.md` §3.2。

  /// 例外档 **1**：发丝级间距（现存出现处 **10** 次）；处置批次 **S2**（发丝微调归类）。
  static const double hairline = 1;

  /// 例外档 **2**：微型间距（现存出现处 **45** 次）；处置批次 **S2**（发丝微调归类）。
  static const double micro = 2;

  /// 例外档 **3**：微型紧排（现存出现处 **13** 次）；处置批次 **S2**（发丝微调归类）。
  static const double microTight = 3;

  /// 例外档 **5**：微型细排（现存出现处 **3** 次）；处置批次 **S2**（发丝微调归类）。
  static const double microFine = 5;

  /// 例外档 **6**：细排（现存出现处 **76** 次）；处置批次 **S3**（例外档收编，逐字等值）
  /// （原型 `.chips gap:6px` —— 原型出处，值等替换，不改渲染）。
  static const double fine = 6;

  /// 例外档 **7**：细排紧凑（现存出现处 **8** 次）；处置批次 **S3**（例外档收编，逐字等值）
  /// （原型 `.card gap:7px` —— 原型强约束，归并到主阶梯会改渲染，故只做值等收编）。
  static const double fineTight = 7;

  /// 例外档 **9**：细排放宽（现存出现处 **4** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double fineWide = 9;

  /// 例外档 **10**：标准紧排（现存出现处 **57** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double snug = 10;

  /// 例外档 **11**：标准紧排紧凑（现存出现处 **2** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double snugTight = 11;

  /// 例外档 **13**：标准紧排细排（现存出现处 **2** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double snugFine = 13;

  /// 例外档 **14**：标准紧排放宽（现存出现处 **10** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double snugWide = 14;

  /// 例外档 **18**：宽松（现存出现处 **11** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double loose = 18;

  /// 例外档 **20**：宽松放宽（现存出现处 **6** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double looseWide = 20;

  /// 例外档 **26**：宽（现存出现处 **4** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double wide = 26;

  /// 例外档 **30**：更宽（现存出现处 **1** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double wider = 30;

  /// 例外档 **36**：最宽（现存出现处 **1** 次）；处置批次 **S3**（例外档收编，逐字等值）。
  static const double widest = 36;
}

// --- 例外档纪律 ---
//
// - `0` **不进本类**：无边距一律用 `EdgeInsets.zero`，不另立 token。
// - `22` 属**密度轴**（读 `DensityProfile.gapSec`），**不**作为静态例外档。
// - B 类 `SizedBox(width/height)` 的控件尺寸**不属间距轴**，另案处理。
