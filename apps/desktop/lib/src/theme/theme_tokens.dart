import 'package:flutter/material.dart';

/// 配色档（设置页「配色」三选一）。
///
/// 只换**纸面与中性阶**：赭石三件套（[ThemeTokens.accent] /
/// [ThemeTokens.accentWash] / [ThemeTokens.accentInk]）三档恒定 ——
/// 它承载「缺口 / 警示」语义，跟着变绿变蓝会跟「正常 / 成功」撞车。
enum AppAccent {
  /// 墨（默认）：B13 及之前的唯一配色，米纸 + 暖墨。
  ink,

  /// 浅绿：纸面带极淡绿相的浅色档 + 墨绿深色档。
  green,

  /// 浅蓝：纸面带极淡蓝相的浅色档 + 墨蓝深色档。
  blue,
}

/// B 版「墨径 · 账页流」的**解析式**设计 token 包（浅色 + 深色两套）。
///
/// 唯一真源是 `design-demos/TOKENS.md`；改这里之前必须先改那份口径文件。
/// 颜色值一律从该文件抄录，不凭记忆改写。
///
/// 与 [AppTokens] 的分工：**颜色**全部在这里（随 `ThemeData.extensions`
/// 下发到渲染点），**尺寸**留在 `AppTokens`（与亮度无关，`static const`）。
///
/// 为什么做成 `ThemeExtension` 而不是「按 `Theme.of(context).brightness` 推断」：
/// 颜色在装配期就随 `ThemeData` 一起定好，渲染点拿到的就是选定那一套，
/// 不会出现「brightness 翻转了但色板还在插值」的错位，也不引入全局可变状态。
class ThemeTokens extends ThemeExtension<ThemeTokens> {
  const ThemeTokens({
    required this.paper,
    required this.card,
    required this.sunken,
    required this.dock,
    required this.keybg,
    required this.inkWash,
    required this.accentWash,
    required this.ink,
    required this.ink2,
    required this.meta,
    required this.faint,
    required this.hair,
    required this.hairSoft,
    required this.hairStrong,
    required this.accent,
    required this.accentInk,
    required this.slotPlan,
    required this.slotDone,
    required this.slotBackfill,
    required this.slotHabit,
    required this.slotHabitCheckin,
    required this.slotRecurring,
    required this.slotLearning,
    required this.slotPlanInk,
    required this.slotDoneInk,
    required this.slotBackfillInk,
    required this.slotHabitInk,
    required this.slotHabitCheckinInk,
    required this.slotRecurringInk,
    required this.slotLearningInk,
    required this.gridSectionMorning,
    required this.gridSectionNoon,
    required this.gridSectionEvening,
    required this.shadowTint,
    required this.calendarWash1,
    required this.calendarWash2,
    required this.calendarWash3,
    required this.calendarWash4,
    required this.calendarCellFill,
    required this.calendarTodayFill,
    required this.calendarTodayRing,
    required this.calendarTodayBadge,
  });

  // --- 别名承载常量 ---
  // 四态前景（`slotXxxInk`）与三段底色（`gridSectionXxx`）是**别名**，不是独立
  // 色值。这里用常量承载同一份字面量，浅色 / 深色两档各自引用：
  // 改 `ink` 时三个前景别名必然跟着改，杜绝「格底换色、格内文字没换」式的
  // 半截改动（`TOKENS.md` §8.4 的教训）。
  //
  // 浅色档的字面量集中在 [LightPalette]（见文件末尾同名类）：`ThemeTokens.light`
  // 与迁移期别名 `AppTokens.*` 都从那一份取，保证「浅色值只有一个字面量来源」。

  static const Color _darkInk = Color(0xFFECE5DA);
  static const Color _darkMeta = Color(0xFFBFB6A7);
  static const Color _darkCard = Color(0xFF221E1A);
  static const Color _darkPaper = Color(0xFF1A1714);
  static const Color _darkSunken = Color(0xFF141210);

  /// 页面唯一背景（浅色 = 米纸；深色 = 暖墨深褐）。
  final Color paper;

  /// 卡片底（比纸略亮，用于抬起）。
  final Color card;

  /// 下沉区（hover 底、输入区底；深色下比纸更暗）。
  final Color sunken;

  /// 吸底习惯条底。
  final Color dock;

  /// 键帽底。
  final Color keybg;

  /// 「当前/选中」浅洗底（浅色 = 米赭洗底；深色下「洗」= 提亮）。
  final Color inkWash;

  /// 「警示/缺口」浅洗底（赭石系）。
  final Color accentWash;

  /// 主墨色：正文、标题、勾选框、当前页。
  ///
  /// 浅色 = 暖墨黑（对 `paper` 12.69:1）；深色 = 暖米白（对 `paper` 14.27:1）。
  final Color ink;

  /// 强次级（备注、行动项芯片）。浅色对 `paper` 9.19:1。
  final Color ink2;

  /// 次级文字（徽标、优先级、时间刻度）。
  final Color meta;

  /// 弱文字（副标、刻度数字、占位符）。
  final Color faint;

  /// 分隔线（段头下沿、栏边）。**只允许承载纯装饰线。**
  final Color hair;

  /// 卡片边（最弱）。**只允许承载纯装饰线。**
  final Color hairSoft;

  /// 可交互边界（卡片 hover 边、输入框边、日历格边、复选框边）。
  ///
  /// 浅色落地值 `#8A8170`（原型实测值 `#B9AE96` 仅 2.00:1，已废）；
  /// 两档都要求对 7 个底面 ≥ 3:1。
  final Color hairStrong;

  /// 赭石，**仅**作图形填充（缺口节点、缺口比例条、警示边框）。
  final Color accent;

  /// 赭石文字版（缺口状态文字、警示文案）。
  final Color accentInk;

  // --- 方格时间轴四态底（`TOKENS.md` §8「方格时间轴四态」） ---
  // 只做格子填充，不承载文字与边框；判定顺序见
  // `widgets/timeline/slot_state.dart`（habit → backfill → done → plannedOpen）。

  /// 四态 · 已排未做（`status` 非 done 且不在「现在」之前）。
  final Color slotPlan;

  /// 四态 · 计划已完成（`status='done'` 且非回填）。
  ///
  /// 有意退居背景：若前景仍用 [ink]，完成态会比未完成态更抢眼 —— 语义就反了。
  /// 退后的手段是**去彩度**而不是「贴近格底色」：Task 54 之前取 `#F6F6F3`，
  /// 与中午段底色 [gridSectionNoon]（= [paper]）只差 1.5% 对比度，打勾后整块
  /// 直接融进格底、看起来像空格。现在明档取 `#EBEBE5`、暗档取 `#383734`，
  /// 彩度降到 [slotPlan] 的 41% / 21%，同时拉出 0.03 / 0.024 的相对亮度差，
  /// 于是「已完成」是安静的灰块，「未完成」仍带暖黄彩度、先被看见。
  final Color slotDone;

  /// 四态 · 回填（计划起点已过，或整日已成过去）。
  final Color slotBackfill;

  /// 四态 · 习惯入格（`source_type='habit'` + `is_habit_ref=1`）。
  final Color slotHabit;

  // --- 方格时间轴 · 来源底色（B44，`TOKENS.md` §8.5） ---
  // 只用于「这一行从哪来」的区分，不改变四态判定顺序（判定仍见
  // `widgets/timeline/slot_state.dart`）。**不改 [slotHabit] 的语义** ——
  // 该 token 仍被心情页与习惯管理页复用，网格内的习惯回填改用
  // [slotHabitCheckin]，两者不是同一个概念。

  /// 来源底 · 习惯打卡回填（网格内 `source_type='habit'`）。
  final Color slotHabitCheckin;

  /// 来源底 · 循环任务物化出的日程（`origin_ref='recurring:*'`）。
  final Color slotRecurring;

  /// 来源底 · 学习计划落到日程的行（`origin_ref='learning:*'`）。
  final Color slotLearning;

  // --- 方格时间轴四态前景（`TOKENS.md` §8.2「四态形状 + 文字双通道」） ---
  // 只承载**条目内的可读信息**：字形、状态词、左缘 2px 竖条、完成态删除线。
  // 「赭石纪律」不破：四态**不得**取 [accent] / [accentWash]。

  /// 四态前景 · 已排未做（= [ink]）。
  final Color slotPlanInk;

  /// 四态前景 · 计划已完成（= [meta]）。
  final Color slotDoneInk;

  /// 四态前景 · 回填（= [ink]）。
  final Color slotBackfillInk;

  /// 四态前景 · 习惯打卡（= [ink]）。
  final Color slotHabitInk;

  /// 来源前景 · 习惯打卡回填（= [ink]）。
  final Color slotHabitCheckinInk;

  /// 来源前景 · 循环任务（= [ink]）。
  final Color slotRecurringInk;

  /// 来源前景 · 学习计划（= [ink]）。
  final Color slotLearningInk;

  // --- 方格时间轴 · 三段底色（`TOKENS.md` §8.3） ---
  // 06:00–12:00 / 12:00–18:00 / 18:00–24:00 各一层极淡底，让人一眼分出
  // 「上午 / 下午 / 晚上」。**只取既有中性阶，不新造 hex、不引入新色相**：
  // 赭石（[accent] / [accentWash]）在方格区仍然禁用。

  /// 三段底色 · 06:00–12:00（= [card]）。
  final Color gridSectionMorning;

  /// 三段底色 · 12:00–18:00（= [paper]）。
  final Color gridSectionNoon;

  /// 三段底色 · 18:00–24:00（= [sunken]）。
  final Color gridSectionEvening;

  /// 硬投影色（气泡 / 浮层的投影**颜色本体**，用方自行加 alpha）。
  ///
  /// 不能拿 [ink] 顶替：深色档 `ink` 是浅米白，投影会变成「发光」。
  /// 浅色 `#322B23` @ 9% 逐字节等于历史硬编码 `0x17322B23`；
  /// 深色 `#0D0A07`（暖近黑）。
  final Color shadowTint;

  // --- 月历脊线 · 四档洗底（方案 A「脊线格」） ---
  //
  // 为什么是**四个命名档**而不是「一层 inkWash 按比例调 alpha」：脊线把一天
  // 拆成四个独立通道，底色要表达的也是「今天闭了几段」（0–4），刻度是离散的
  // 0/1/2/3/4，连续 alpha 既对不齐刻度，又会在相邻两档之间糊成一片。四个
  // 落值让「闭 2 段」和「闭 3 段」是两档能分辨的纸色，而不是 0.5 与 0.75
  // 的不透明度。
  //
  // 闭合数 0 → **不铺底**（不存在 `calendarWash0`），空格保持纸色。

  /// 月历洗底 · 闭 1 段。
  final Color calendarWash1;

  /// 月历洗底 · 闭 2 段。
  final Color calendarWash2;

  /// 月历洗底 · 闭 3 段。
  final Color calendarWash3;

  /// 月历洗底 · 闭 4 段（四段全闭）。
  final Color calendarWash4;

  // --- 月历 · B98 语义底色（低对比底 + 今日环） ---
  //
  // 这一组是 B98 新增的**语义底色**，不是新的洗底档位：洗底表达「闭了几段
  // 脊线」（离散四档），这里表达「这是哪一天」（今天 / 非今天）。
  //
  // 派生纪律（三条，缺一不可）：
  //   1. 同色相 —— 只在各自 palette 自己的色相里派生，不引入新色相；
  //   2. 不取赭石 —— [accent] / [accentInk] 只承载「缺口 / 警示」语义；
  //   3. 只增不改 —— 既有的 ink / ink2 / meta / faint / paper /
  //      calendarWash1..4 一个值都不动。

  /// 月历 · 日卡中性底（B98）。
  ///
  /// 低对比底：每格铺一层几乎看不见的底，让「日卡」从纸面上浮起来。对
  /// [paper] 的对比度必须落在 1.01–1.12（比 [calendarWash1] 更弱）。
  ///
  /// 浅色档取**比 [paper] 略亮**的一档（不是更暗）：浅绿 / 浅蓝两个 palette
  /// 的 [faint] 对 [paper] 本身就只有 4.50 / 4.46:1，落在比纸更暗的底上必然
  /// 跌破 4.5:1（正文级 WCAG AA）。所以浅色档的 cell 底只能「抬起」到纸面
  /// 之上，四类墨色才可能同时过关。深色档独立构图（落在 paper 与 wash1 之间）。
  final Color calendarCellFill;

  /// 月历 · 今日格底（B98）。
  ///
  /// 介于 [calendarCellFill] 与 [calendarWash1] 之间：比中性底明显一档
  /// （两者对 [paper] 的对比度差 ≥ 0.03），比闭合 wash 弱一档 —— 今天的
  /// 表达主要靠 [calendarTodayRing] 的环线，底色只做「这一格是今天」的暗示。
  final Color calendarTodayFill;

  /// 月历 · 今日格描边（B98 引入 · B99 收窄语义）。
  ///
  /// 取该 palette 的 [ink2] **同色相柔化一档**：纯墨实线框（[ink]）正是
  /// 用户点名「很难看」的那一处，硬墨压在纸面上也过重。对 [calendarTodayFill]
  /// 与 [calendarCellFill] 各 ≥ 3:1（WCAG 1.4.11 非文本组件）。
  ///
  /// B99：这一档的语义**收窄为「线」** —— 它只画今日格的描边。角标底色改由
  /// [calendarTodayBadge] 承担：描边是线、角标是字载体，两者共用一个值时，
  /// 描边必然被角标「反白字要 4.5:1」的要求拽深（看着仍是「深色边框」）。
  /// 浅色档描边对 [paper] ≤ 3.6:1（不许再回到深色边框）。
  final Color calendarTodayRing;

  /// 月历 · 「今」角标底色（B99 新增）。
  ///
  /// 角标是**字载体**（底色上反白「今」/「Today」），与描边（线）语义不同：
  /// 角标要足够深才能让反白字达到 4.5:1，描边要足够浅才不像「深色边框」。
  /// 拆成两个令牌后，两条阈值互不牵连。
  ///
  /// 对 [paper] ≥ 4.5:1（反白字可读）；角标实际落在今日格底上，对
  /// [calendarTodayFill] 同样 ≥ 4.5:1；且**不等于** [calendarTodayRing]。
  final Color calendarTodayBadge;

  /// 浅色档 token（**逐字等于改造前的 `AppTokens.*`**，渲染零变化）。
  static const ThemeTokens light = ThemeTokens(
    paper: LightPalette.paper,
    card: LightPalette.card,
    sunken: LightPalette.sunken,
    dock: LightPalette.dock,
    keybg: LightPalette.keybg,
    inkWash: LightPalette.inkWash,
    accentWash: LightPalette.accentWash,
    ink: LightPalette.ink,
    ink2: LightPalette.ink2,
    meta: LightPalette.meta,
    faint: LightPalette.faint,
    hair: LightPalette.hair,
    hairSoft: LightPalette.hairSoft,
    hairStrong: LightPalette.hairStrong,
    accent: LightPalette.accent,
    accentInk: LightPalette.accentInk,
    slotPlan: LightPalette.slotPlan,
    slotDone: LightPalette.slotDone,
    slotBackfill: LightPalette.slotBackfill,
    slotHabit: LightPalette.slotHabit,
    slotHabitCheckin: LightPalette.slotHabitCheckin,
    slotRecurring: LightPalette.slotRecurring,
    slotLearning: LightPalette.slotLearning,
    slotPlanInk: LightPalette.slotPlanInk,
    slotDoneInk: LightPalette.slotDoneInk,
    slotBackfillInk: LightPalette.slotBackfillInk,
    slotHabitInk: LightPalette.slotHabitInk,
    slotHabitCheckinInk: LightPalette.slotHabitCheckinInk,
    slotRecurringInk: LightPalette.slotRecurringInk,
    slotLearningInk: LightPalette.slotLearningInk,
    gridSectionMorning: LightPalette.gridSectionMorning,
    gridSectionNoon: LightPalette.gridSectionNoon,
    gridSectionEvening: LightPalette.gridSectionEvening,
    shadowTint: LightPalette.shadowTint,
    calendarWash1: LightPalette.calendarWash1,
    calendarWash2: LightPalette.calendarWash2,
    calendarWash3: LightPalette.calendarWash3,
    calendarWash4: LightPalette.calendarWash4,
    calendarCellFill: LightPalette.calendarCellFill,
    calendarTodayFill: LightPalette.calendarTodayFill,
    calendarTodayRing: LightPalette.calendarTodayRing,
    calendarTodayBadge: LightPalette.calendarTodayBadge,
  );

  /// 深色档 token（暖墨深褐，设计文档 §4 全表）。
  static const ThemeTokens dark = ThemeTokens(
    paper: _darkPaper,
    card: _darkCard,
    sunken: _darkSunken,
    dock: Color(0xFF1F1B17),
    keybg: Color(0xFF1C1915),
    inkWash: Color(0xFF2B2620),
    accentWash: Color(0xFF33241A),
    ink: _darkInk,
    ink2: Color(0xFFDCD4C7),
    meta: _darkMeta,
    faint: Color(0xFFA79E8F),
    hair: Color(0xFF3A342C),
    hairSoft: Color(0xFF2A251F),
    hairStrong: Color(0xFF827869),
    accent: Color(0xFFC08A4E),
    accentInk: Color(0xFFD6A366),
    slotPlan: Color(0xFF241F19),
    slotDone: Color(0xFF383734),
    slotBackfill: Color(0xFF2A2318),
    slotHabit: Color(0xFF322A20),
    slotHabitCheckin: Color(0xFF263026),
    slotRecurring: Color(0xFF222A33),
    slotLearning: Color(0xFF2B2533),
    slotPlanInk: _darkInk,
    slotDoneInk: _darkMeta,
    slotBackfillInk: _darkInk,
    slotHabitInk: _darkInk,
    slotHabitCheckinInk: _darkInk,
    slotRecurringInk: _darkInk,
    slotLearningInk: _darkInk,
    gridSectionMorning: _darkCard,
    gridSectionNoon: _darkPaper,
    gridSectionEvening: _darkCard,
    shadowTint: Color(0xFF0D0A07),
    // 深色档的「洗」= 提亮：档位越高越亮，四档逐级抬升（不是把浅色 hex 搬过来）。
    calendarWash1: Color(0xFF221E1A),
    calendarWash2: Color(0xFF292420),
    calendarWash3: Color(0xFF312B25),
    calendarWash4: Color(0xFF3A332B),
    // 深色档独立构图：cell 落在 paper 与 wash1 之间（比 wash1 更靠近纸底），
    // today 再向 wash1 走一档，环线是暖灰柔化一档（不把浅色值搬过来）。
    calendarCellFill: Color(0xFF1D1917),
    calendarTodayFill: Color(0xFF211D18),
    // B99：描边收窄为「线」（比纸面更靠近底色，降对比），角标沿用旧的亮值
    // （深色档里亮块才是可读的那个）。
    calendarTodayRing: Color(0xFF7C7468),
    calendarTodayBadge: Color(0xFFA8A093),
  );

  /// 按配色档派生的浅色 token。
  ///
  /// [AppAccent.ink] 直接返回 [light] **常量实例**（历史断言零风险）；
  /// 绿 / 蓝两档只覆盖纸面、卡面、分隔线与文字四阶，
  /// 四态底与三段底色、以及 `slotXxxInk` 别名必须显式跟着覆盖 ——
  /// 它们是**别名而非计算字段**，`copyWith` 只改 `ink` / `meta` / `card`
  /// 时别名仍是旧值，会出现「格底换色、格内文字仍旧墨」的半截配色。
  static ThemeTokens lightFor(AppAccent accent) => switch (accent) {
    AppAccent.ink => light,
    AppAccent.green => light.copyWith(
      paper: const Color(0xFFF5F8F1),
      card: const Color(0xFFFAFCF7),
      sunken: const Color(0xFFEAEFE4),
      dock: const Color(0xFFF6F8F2),
      keybg: const Color(0xFFEDF1E7),
      inkWash: const Color(0xFFE6EDDF),
      ink: const Color(0xFF232B1C),
      ink2: const Color(0xFF3B4532),
      meta: const Color(0xFF4F5A46),
      faint: const Color(0xFF6B7563),
      hair: const Color(0xFFD8DFCE),
      hairSoft: const Color(0xFFE7ECDF),
      hairStrong: const Color(0xFF8A927F),
      shadowTint: const Color(0xFF232B1C),
      // 浅绿档的洗底留在同一色相里（暖绿灰），四档逐级加深。
      calendarWash1: const Color(0xFFEFF2E9),
      calendarWash2: const Color(0xFFE7EBE0),
      calendarWash3: const Color(0xFFDDE3D6),
      calendarWash4: const Color(0xFFD2D9C9),
      calendarCellFill: const Color(0xFFF6FAF2),
      calendarTodayFill: const Color(0xFFF1F2EB),
      calendarTodayRing: const Color(0xFF808A76),
      calendarTodayBadge: const Color(0xFF656F5B),
      slotPlan: const Color(0xFFF0F3EA),
      slotDone: const Color(0xFFE8EAE2),
      slotBackfill: const Color(0xFFF1F4E9),
      slotHabit: const Color(0xFFE9EEE3),
      slotHabitCheckin: const Color(0xFFE2EEDF),
      slotRecurring: const Color(0xFFE1E9F1),
      slotLearning: const Color(0xFFE8E3EE),
      slotPlanInk: const Color(0xFF232B1C),
      slotDoneInk: const Color(0xFF4F5A46),
      slotBackfillInk: const Color(0xFF232B1C),
      slotHabitInk: const Color(0xFF232B1C),
      slotHabitCheckinInk: const Color(0xFF232B1C),
      slotRecurringInk: const Color(0xFF232B1C),
      slotLearningInk: const Color(0xFF232B1C),
      gridSectionMorning: const Color(0xFFFAFCF7),
      gridSectionNoon: const Color(0xFFF5F8F1),
      gridSectionEvening: const Color(0xFFFAFCF7),
    ),
    AppAccent.blue => light.copyWith(
      paper: const Color(0xFFF2F6FA),
      card: const Color(0xFFF8FAFD),
      sunken: const Color(0xFFE8EEF5),
      dock: const Color(0xFFF4F7FA),
      keybg: const Color(0xFFEDF2F7),
      inkWash: const Color(0xFFE3EAF3),
      ink: const Color(0xFF1E2A38),
      ink2: const Color(0xFF374759),
      meta: const Color(0xFF4A5768),
      faint: const Color(0xFF67737F),
      hair: const Color(0xFFD5DEE8),
      hairSoft: const Color(0xFFE5EBF2),
      hairStrong: const Color(0xFF8792A0),
      shadowTint: const Color(0xFF1E2A38),
      // 浅蓝档的洗底（冷灰蓝），四档逐级加深。
      calendarWash1: const Color(0xFFECF1F6),
      calendarWash2: const Color(0xFFE4EAF1),
      calendarWash3: const Color(0xFFDAE1EA),
      calendarWash4: const Color(0xFFCFD7E2),
      calendarCellFill: const Color(0xFFF4F7FD),
      calendarTodayFill: const Color(0xFFEDF1F6),
      calendarTodayRing: const Color(0xFF7C8899),
      calendarTodayBadge: const Color(0xFF616D81),
      slotPlan: const Color(0xFFEEF2F7),
      slotDone: const Color(0xFFE6E9EE),
      slotBackfill: const Color(0xFFEFF3F8),
      slotHabit: const Color(0xFFE7EDF4),
      slotHabitCheckin: const Color(0xFFE0EDE3),
      slotRecurring: const Color(0xFFE2EAF3),
      slotLearning: const Color(0xFFE9E4EF),
      slotPlanInk: const Color(0xFF1E2A38),
      slotDoneInk: const Color(0xFF4A5768),
      slotBackfillInk: const Color(0xFF1E2A38),
      slotHabitInk: const Color(0xFF1E2A38),
      slotHabitCheckinInk: const Color(0xFF1E2A38),
      slotRecurringInk: const Color(0xFF1E2A38),
      slotLearningInk: const Color(0xFF1E2A38),
      gridSectionMorning: const Color(0xFFF8FAFD),
      gridSectionNoon: const Color(0xFFF2F6FA),
      gridSectionEvening: const Color(0xFFF8FAFD),
    ),
  };

  /// 按配色档派生的深色 token。
  ///
  /// 深色档只挪**暗层表面的色相**，`ink` / `ink2` / `meta` / `faint` 与赭石
  /// 全部沿用 [dark]：底色只在暗层里换色相，正文对比度不重算也不会掉。
  static ThemeTokens darkFor(AppAccent accent) => switch (accent) {
    AppAccent.ink => dark,
    AppAccent.green => dark.copyWith(
      paper: const Color(0xFF171B13),
      card: const Color(0xFF1F2419),
      sunken: const Color(0xFF12150F),
      dock: const Color(0xFF1C2117),
      keybg: const Color(0xFF181C14),
      inkWash: const Color(0xFF262E1F),
      hair: const Color(0xFF333A2B),
      hairSoft: const Color(0xFF262C20),
      hairStrong: const Color(0xFF7C8870),
      shadowTint: const Color(0xFF0A0C07),
      calendarWash1: const Color(0xFF1E2318),
      calendarWash2: const Color(0xFF252B1E),
      calendarWash3: const Color(0xFF2C3325),
      calendarWash4: const Color(0xFF343B2C),
      calendarCellFill: const Color(0xFF181E14),
      calendarTodayFill: const Color(0xFF1C2216),
      calendarTodayRing: const Color(0xFF757C6E),
      calendarTodayBadge: const Color(0xFF9EA494),
      slotPlan: const Color(0xFF1F2418),
      slotDone: const Color(0xFF363A32),
      slotBackfill: const Color(0xFF232A1B),
      slotHabit: const Color(0xFF2A3121),
      slotHabitCheckin: const Color(0xFF213022),
      slotRecurring: const Color(0xFF1E2830),
      slotLearning: const Color(0xFF292233),
      gridSectionMorning: const Color(0xFF1F2419),
      gridSectionNoon: const Color(0xFF171B13),
      gridSectionEvening: const Color(0xFF1F2419),
    ),
    AppAccent.blue => dark.copyWith(
      paper: const Color(0xFF14171B),
      card: const Color(0xFF1B1F25),
      sunken: const Color(0xFF0F1215),
      dock: const Color(0xFF181C21),
      keybg: const Color(0xFF161A1E),
      inkWash: const Color(0xFF232A33),
      hair: const Color(0xFF2F353C),
      hairSoft: const Color(0xFF232830),
      hairStrong: const Color(0xFF75808C),
      shadowTint: const Color(0xFF07090B),
      calendarWash1: const Color(0xFF1A1E24),
      calendarWash2: const Color(0xFF21262D),
      calendarWash3: const Color(0xFF282E36),
      calendarWash4: const Color(0xFF30373F),
      calendarCellFill: const Color(0xFF17191D),
      calendarTodayFill: const Color(0xFF1A1D21),
      calendarTodayRing: const Color(0xFF737C87),
      calendarTodayBadge: const Color(0xFF96A0AC),
      slotPlan: const Color(0xFF1B2026),
      slotDone: const Color(0xFF33373C),
      slotBackfill: const Color(0xFF1E242B),
      slotHabit: const Color(0xFF262C34),
      slotHabitCheckin: const Color(0xFF1E2A26),
      slotRecurring: const Color(0xFF1B2733),
      slotLearning: const Color(0xFF262233),
      gridSectionMorning: const Color(0xFF1B1F25),
      gridSectionNoon: const Color(0xFF14171B),
      gridSectionEvening: const Color(0xFF1B1F25),
    ),
  };

  /// 取当前主题的 token 包。
  ///
  /// **兜底 [light]**：既有 widget 测试里有裸 `MaterialApp()`（没有挂
  /// `extensions`），拿不到 extension ⇒ 回落浅色，测试不炸。
  static ThemeTokens of(BuildContext context) =>
      Theme.of(context).extension<ThemeTokens>() ?? ThemeTokens.light;

  @override
  ThemeTokens copyWith({
    Color? paper,
    Color? card,
    Color? sunken,
    Color? dock,
    Color? keybg,
    Color? inkWash,
    Color? accentWash,
    Color? ink,
    Color? ink2,
    Color? meta,
    Color? faint,
    Color? hair,
    Color? hairSoft,
    Color? hairStrong,
    Color? accent,
    Color? accentInk,
    Color? slotPlan,
    Color? slotDone,
    Color? slotBackfill,
    Color? slotHabit,
    Color? slotHabitCheckin,
    Color? slotRecurring,
    Color? slotLearning,
    Color? slotPlanInk,
    Color? slotDoneInk,
    Color? slotBackfillInk,
    Color? slotHabitInk,
    Color? slotHabitCheckinInk,
    Color? slotRecurringInk,
    Color? slotLearningInk,
    Color? gridSectionMorning,
    Color? gridSectionNoon,
    Color? gridSectionEvening,
    Color? shadowTint,
    Color? calendarWash1,
    Color? calendarWash2,
    Color? calendarWash3,
    Color? calendarWash4,
    Color? calendarCellFill,
    Color? calendarTodayFill,
    Color? calendarTodayRing,
    Color? calendarTodayBadge,
  }) {
    return ThemeTokens(
      paper: paper ?? this.paper,
      card: card ?? this.card,
      sunken: sunken ?? this.sunken,
      dock: dock ?? this.dock,
      keybg: keybg ?? this.keybg,
      inkWash: inkWash ?? this.inkWash,
      accentWash: accentWash ?? this.accentWash,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      meta: meta ?? this.meta,
      faint: faint ?? this.faint,
      hair: hair ?? this.hair,
      hairSoft: hairSoft ?? this.hairSoft,
      hairStrong: hairStrong ?? this.hairStrong,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      slotPlan: slotPlan ?? this.slotPlan,
      slotDone: slotDone ?? this.slotDone,
      slotBackfill: slotBackfill ?? this.slotBackfill,
      slotHabit: slotHabit ?? this.slotHabit,
      slotHabitCheckin: slotHabitCheckin ?? this.slotHabitCheckin,
      slotRecurring: slotRecurring ?? this.slotRecurring,
      slotLearning: slotLearning ?? this.slotLearning,
      slotPlanInk: slotPlanInk ?? this.slotPlanInk,
      slotDoneInk: slotDoneInk ?? this.slotDoneInk,
      slotBackfillInk: slotBackfillInk ?? this.slotBackfillInk,
      slotHabitInk: slotHabitInk ?? this.slotHabitInk,
      slotHabitCheckinInk: slotHabitCheckinInk ?? this.slotHabitCheckinInk,
      slotRecurringInk: slotRecurringInk ?? this.slotRecurringInk,
      slotLearningInk: slotLearningInk ?? this.slotLearningInk,
      gridSectionMorning: gridSectionMorning ?? this.gridSectionMorning,
      gridSectionNoon: gridSectionNoon ?? this.gridSectionNoon,
      gridSectionEvening: gridSectionEvening ?? this.gridSectionEvening,
      shadowTint: shadowTint ?? this.shadowTint,
      calendarWash1: calendarWash1 ?? this.calendarWash1,
      calendarWash2: calendarWash2 ?? this.calendarWash2,
      calendarWash3: calendarWash3 ?? this.calendarWash3,
      calendarWash4: calendarWash4 ?? this.calendarWash4,
      calendarCellFill: calendarCellFill ?? this.calendarCellFill,
      calendarTodayFill: calendarTodayFill ?? this.calendarTodayFill,
      calendarTodayRing: calendarTodayRing ?? this.calendarTodayRing,
      calendarTodayBadge: calendarTodayBadge ?? this.calendarTodayBadge,
    );
  }

  /// 逐字段线性插值（`MaterialApp` 默认 `AnimatedTheme` 会调）。
  @override
  ThemeTokens lerp(covariant ThemeTokens? other, double t) {
    if (other == null) {
      return this;
    }
    return ThemeTokens(
      paper: Color.lerp(paper, other.paper, t) ?? paper,
      card: Color.lerp(card, other.card, t) ?? card,
      sunken: Color.lerp(sunken, other.sunken, t) ?? sunken,
      dock: Color.lerp(dock, other.dock, t) ?? dock,
      keybg: Color.lerp(keybg, other.keybg, t) ?? keybg,
      inkWash: Color.lerp(inkWash, other.inkWash, t) ?? inkWash,
      accentWash: Color.lerp(accentWash, other.accentWash, t) ?? accentWash,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      ink2: Color.lerp(ink2, other.ink2, t) ?? ink2,
      meta: Color.lerp(meta, other.meta, t) ?? meta,
      faint: Color.lerp(faint, other.faint, t) ?? faint,
      hair: Color.lerp(hair, other.hair, t) ?? hair,
      hairSoft: Color.lerp(hairSoft, other.hairSoft, t) ?? hairSoft,
      hairStrong: Color.lerp(hairStrong, other.hairStrong, t) ?? hairStrong,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentInk: Color.lerp(accentInk, other.accentInk, t) ?? accentInk,
      slotPlan: Color.lerp(slotPlan, other.slotPlan, t) ?? slotPlan,
      slotDone: Color.lerp(slotDone, other.slotDone, t) ?? slotDone,
      slotBackfill:
          Color.lerp(slotBackfill, other.slotBackfill, t) ?? slotBackfill,
      slotHabit: Color.lerp(slotHabit, other.slotHabit, t) ?? slotHabit,
      slotHabitCheckin:
          Color.lerp(slotHabitCheckin, other.slotHabitCheckin, t) ??
          slotHabitCheckin,
      slotRecurring:
          Color.lerp(slotRecurring, other.slotRecurring, t) ?? slotRecurring,
      slotLearning:
          Color.lerp(slotLearning, other.slotLearning, t) ?? slotLearning,
      slotPlanInk: Color.lerp(slotPlanInk, other.slotPlanInk, t) ?? slotPlanInk,
      slotDoneInk: Color.lerp(slotDoneInk, other.slotDoneInk, t) ?? slotDoneInk,
      slotBackfillInk:
          Color.lerp(slotBackfillInk, other.slotBackfillInk, t) ??
          slotBackfillInk,
      slotHabitInk:
          Color.lerp(slotHabitInk, other.slotHabitInk, t) ?? slotHabitInk,
      slotHabitCheckinInk:
          Color.lerp(slotHabitCheckinInk, other.slotHabitCheckinInk, t) ??
          slotHabitCheckinInk,
      slotRecurringInk:
          Color.lerp(slotRecurringInk, other.slotRecurringInk, t) ??
          slotRecurringInk,
      slotLearningInk:
          Color.lerp(slotLearningInk, other.slotLearningInk, t) ??
          slotLearningInk,
      gridSectionMorning:
          Color.lerp(gridSectionMorning, other.gridSectionMorning, t) ??
          gridSectionMorning,
      gridSectionNoon:
          Color.lerp(gridSectionNoon, other.gridSectionNoon, t) ??
          gridSectionNoon,
      gridSectionEvening:
          Color.lerp(gridSectionEvening, other.gridSectionEvening, t) ??
          gridSectionEvening,
      shadowTint: Color.lerp(shadowTint, other.shadowTint, t) ?? shadowTint,
      calendarWash1:
          Color.lerp(calendarWash1, other.calendarWash1, t) ?? calendarWash1,
      calendarWash2:
          Color.lerp(calendarWash2, other.calendarWash2, t) ?? calendarWash2,
      calendarWash3:
          Color.lerp(calendarWash3, other.calendarWash3, t) ?? calendarWash3,
      calendarWash4:
          Color.lerp(calendarWash4, other.calendarWash4, t) ?? calendarWash4,
      calendarCellFill:
          Color.lerp(calendarCellFill, other.calendarCellFill, t) ??
          calendarCellFill,
      calendarTodayFill:
          Color.lerp(calendarTodayFill, other.calendarTodayFill, t) ??
          calendarTodayFill,
      calendarTodayRing:
          Color.lerp(calendarTodayRing, other.calendarTodayRing, t) ??
          calendarTodayRing,
      calendarTodayBadge:
          Color.lerp(calendarTodayBadge, other.calendarTodayBadge, t) ??
          calendarTodayBadge,
    );
  }
}

/// 语法糖：`context.tokens.paper`。
extension ThemeTokensContext on BuildContext {
  ThemeTokens get tokens => ThemeTokens.of(this);
}

/// 浅色色板的**唯一字面量来源**。
///
/// 为什么需要单独一张常量表：`ThemeTokens.light` 是 `const` **实例**，
/// 而 Dart 不允许在 const 表达式里访问 const 对象的实例字段
/// （`ThemeTokens.light.paper` ⇒ `const_eval_property_access`）。迁移期
/// `app_tokens.dart` 里 27 个 `static const Color` 别名又必须是编译期常量
/// （18 处 `const TextStyle(... color: AppTokens.x)` 依赖它），所以字面量
/// 必须以 **静态 const** 的形式存在一处，两边共同引用。
///
/// 约束：本类只描述浅色档；深色档字面量仍在 [ThemeTokens] 内私有承载。
/// 迁移收尾（删除别名）后本类可保留为浅色单一真源。
abstract final class LightPalette {
  /// 页面唯一背景。
  static const Color paper = Color(0xFFF6F4EF);

  /// 卡片底。
  static const Color card = Color(0xFFFBFAF6);

  /// 下沉区。
  static const Color sunken = Color(0xFFF0EDE5);

  /// 吸底习惯条底。
  static const Color dock = Color(0xFFF7F5F0);

  /// 键帽底。
  static const Color keybg = Color(0xFFF1EFE8);

  /// 「当前/选中」浅洗底。
  static const Color inkWash = Color(0xFFEFE9DE);

  /// 「警示/缺口」浅洗底。
  static const Color accentWash = Color(0xFFF3E8DC);

  /// 主墨色。
  static const Color ink = Color(0xFF322B23);

  /// 强次级。
  static const Color ink2 = Color(0xFF4A4036);

  /// 次级文字。
  static const Color meta = Color(0xFF5F584B);

  /// 弱文字。
  static const Color faint = Color(0xFF6E6759);

  /// 分隔线。
  static const Color hair = Color(0xFFDCD5C6);

  /// 卡片边（最弱）。
  static const Color hairSoft = Color(0xFFEAE4D9);

  /// 可交互边界。
  static const Color hairStrong = Color(0xFF8A8170);

  /// 赭石（仅作图形填充）。
  static const Color accent = Color(0xFF8C5A2B);

  /// 赭石文字版。
  static const Color accentInk = Color(0xFF7A4E24);

  /// 四态底 · 已排未做。
  ///
  /// Task 51 · 诉求 3：四态整体变浅，向 [card] 线性靠拢（t≈0.45），避免条目
  /// 在格子里糊成一块深色补丁；[slotHabit] 仍是最深的一档，四值互不相同。
  static const Color slotPlan = Color(0xFFF2EEE6);

  /// 四态底 · 计划已完成（Task 54：去彩度 + 与 [slotPlan] 拉开亮度差）。
  ///
  /// 相对亮度 `Y≈0.8274`，比 [slotPlan]（`Y≈0.8574`）暗 0.030；HSL 饱和度
  /// `13.0%` —— 只有 [slotPlan]（`31.6%`）的 41%。对 [slotDoneInk]（[meta]）
  /// 5.88:1，对中午段 [paper] 1.09:1（旧值 `#F6F6F3` 只有 1.02:1）。
  static const Color slotDone = Color(0xFFEBEBE5);

  /// 四态底 · 回填。
  static const Color slotBackfill = Color(0xFFF3EEE4);

  /// 四态底 · 习惯入格（四态中最深，优先级最高）。
  ///
  /// **语义不动**：心情页 / 习惯管理页复用本值；B44 起网格内的习惯回填
  /// 改用 [slotHabitCheckin]，两者刻意分开。
  static const Color slotHabit = Color(0xFFEDE8DE);

  /// 来源底 · 习惯打卡回填（B44，网格专用）。
  static const Color slotHabitCheckin = Color(0xFFE6EDE4);

  /// 来源底 · 循环任务（B44）。
  static const Color slotRecurring = Color(0xFFE5EBF1);

  /// 来源底 · 学习计划（B44）。
  static const Color slotLearning = Color(0xFFEBE6EF);

  /// 四态前景 · 已排未做（= [ink]）。
  static const Color slotPlanInk = ink;

  /// 四态前景 · 计划已完成（= [meta]）。
  static const Color slotDoneInk = meta;

  /// 四态前景 · 回填（= [ink]）。
  static const Color slotBackfillInk = ink;

  /// 四态前景 · 习惯打卡（= [ink]）。
  static const Color slotHabitInk = ink;

  /// 来源前景 · 习惯打卡回填（= [ink]）。
  static const Color slotHabitCheckinInk = ink;

  /// 来源前景 · 循环任务（= [ink]）。
  static const Color slotRecurringInk = ink;

  /// 来源前景 · 学习计划（= [ink]）。
  static const Color slotLearningInk = ink;

  /// 三段底色 · 06:00–12:00（= [card]）。
  static const Color gridSectionMorning = card;

  /// 三段底色 · 12:00–18:00（= [paper]）。
  static const Color gridSectionNoon = paper;

  /// 三段底色 · 18:00–24:00（= [card]，与 [gridSectionMorning] 逐字同值）。
  ///
  /// Task 51 · 诉求 3：上午段与晚上段此前一个是 [card]、一个是 [sunken]，
  /// 在浅色下能看出「早晚两个调子」；用户要求两段底色完全一致，故晚上回落
  /// 到 [card]。中间段仍是 [paper]，三段仍可区分。
  static const Color gridSectionEvening = card;

  /// 硬投影色。
  static const Color shadowTint = Color(0xFF322B23);

  // --- 月历脊线 · 四档洗底（方案 A） ---
  //
  // 浅色档四档都是「纸色往墨里走一步」的中间值，不是 inkWash 调 alpha：
  // 相邻两档亮度差约 0.06–0.09，肉眼能分出「闭 2 段」与「闭 3 段」；
  // 最浅一档（[calendarWash1]）对 [paper] 仍有 1.05:1，浅到不抢日号。

  /// 月历洗底 · 闭 1 段。
  static const Color calendarWash1 = Color(0xFFF1EEE8);

  /// 月历洗底 · 闭 2 段。
  static const Color calendarWash2 = Color(0xFFEAE6DD);

  /// 月历洗底 · 闭 3 段。
  static const Color calendarWash3 = Color(0xFFE1DCD1);

  /// 月历洗底 · 闭 4 段。
  static const Color calendarWash4 = Color(0xFFD6D0C3);

  // --- 月历 · B98 语义底色（浅·墨档） ---
  //
  // 浅色档的 cell 底**比 [paper] 略亮**：浅绿 / 浅蓝两个 palette 的 faint
  // 对 paper 本身就只有 4.50 / 4.46:1，只有更亮的底才可能让四类墨色同时
  // 过 4.5:1（详见 [ThemeTokens.calendarCellFill] 的说明）。

  /// 日卡中性底 · 浅·墨（对 paper 1.015:1）。
  static const Color calendarCellFill = Color(0xFFF9F5F3);

  /// 今日格底 · 浅·墨（对 paper 1.049:1）。
  static const Color calendarTodayFill = Color(0xFFF0EFE8);

  /// 今日格描边 · 浅·墨（对今日底 3.18:1，对中性底 3.39:1，对纸面 3.34:1）。
  ///
  /// B99：这一档从「环线 + 角标底色」共用一值收窄为**只画描边**，取值由旧的
  /// `#6A5F52`（对纸面 4.65:1，视觉上仍是「深色边框」）改浅一档。
  static const Color calendarTodayRing = Color(0xFF8F8474);

  /// 「今」角标底色 · 浅·墨（对纸面 4.86:1，对今日底 4.64:1）。
  ///
  /// B99 新增：角标是字载体（底色上反白「今」），与描边拆开取值。
  static const Color calendarTodayBadge = Color(0xFF75695B);
}

/// B135 · 心情页五维曲线色的唯一字面量来源。
///
/// `Light`/`Dark` 后缀指**纸面档**，不是色值自身的亮度：
/// `Light` = 浅纸用（取深值，保证浅纸上的对比度）；
/// `Dark` = 深纸用（同色系提亮，避免黑底压成一片）。
/// 命名与 `mood_page.dart` 的 `moodCurvePaletteLight` / `moodCurvePaletteDark`
/// 两档一一对应。ARGB 与 B135 改前页内字面量逐字相等 —— 只改引用来源，
/// 不改配色（B45 · D-45-e 的公开判据面不受影响）。
abstract final class MoodCurvePalette {
  /// fulfillment · 浅纸用。
  static const Color fulfillmentLight = Color(0xFFA9691F);

  /// efficiency · 浅纸用。
  static const Color efficiencyLight = Color(0xFF3F6B5B);

  /// positiveMind · 浅纸用。
  static const Color positiveMindLight = Color(0xFF7A4FA3);

  /// selfEfficacy · 浅纸用。
  static const Color selfEfficacyLight = Color(0xFF9C5A46);

  /// contribution · 浅纸用。
  static const Color contributionLight = Color(0xFF6B6A2F);

  /// fulfillment · 深纸用。
  static const Color fulfillmentDark = Color(0xFFD79B54);

  /// efficiency · 深纸用。
  static const Color efficiencyDark = Color(0xFF74A895);

  /// positiveMind · 深纸用。
  static const Color positiveMindDark = Color(0xFFB78FE0);

  /// selfEfficacy · 深纸用。
  static const Color selfEfficacyDark = Color(0xFFD08F79);

  /// contribution · 深纸用。
  static const Color contributionDark = Color(0xFFB3B168);
}

/// B135 · 移动时间轴图形色唯一字面量来源。
abstract final class TimelinePalette {
  /// 「现在」线色：固定红，浅/深纸共用（B135 改前页内字面量即两档直用）。
  static const Color nowLine = Color(0xFFE5484D);
}
