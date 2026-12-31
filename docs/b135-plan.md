# B135 · UI 统一与优化 + 左侧导航滑动式指示器（方案书）

- 批次：B135（承接 B134 收口，2026-12-30）
- 编制：控制器（root session）· 2026-12-30
- 状态：**W1 / W2 / W3 均已实现并收口**；门禁 run1 代码判据全绿（唯一 PS1_ASCII 项已修），run2 复核最终字节；候选包已静默装机并重启，待用户视觉验证
- 基线门禁：`reports\task51-gate\summary.txt` → `RUN_AT=2026-12-30 11:15:38` / `GATE_VERDICT=PASS` / `DESKTOP_TESTS=2169` / `VIOLATIONS=0` / `OUT_OF_SET=0`（跑前已按 R2 由门禁脚本把 `apps\desktop\build\test_cache\build` 改名挪走：`CACHE_MOVED=...\build_moved_20261230-112356`，`CACHE_TRIM_RESULT=OK`）

---

## 1. 目标（用户当轮原话）

1. 调用 `/ui-ux-pro-max` 对软件 UI **再次统一与优化**，**先出具方案**（本文件即方案）。
2. 为 UI **左侧导航**添加**滑动式指示器**的交互效果。

## 2. 真源与优先级（AGENTS.md §6）

冲突时的优先级：**用户当轮决定 > 派工书 > 计划正文 > handoff > README**；证据优先级：**实测 > 运行时产物 > 源码 > 文档转述**。

设计真源（AGENTS.md §7.1）优先级高于任何通用设计库的建议：

| 真源 | 文件 | 管辖内容 |
|---|---|---|
| 颜色 | `apps\desktop\lib\src\theme\theme_tokens.dart` | 全部色值 |
| 圆角 | `apps\desktop\lib\src\theme\app_tokens.dart` → `AppTokens.radius = 4` | 唯一圆角口径（禁胶囊化；在册唯一例外 `chromeTabTopRadius = 8`） |
| 密度 | `apps\desktop\lib\src\theme\density_profile.dart` | 间距/字号/密度档（明文禁止在 widget 里逐处写死像素） |
| 形状与图标禁令 | `design-demos\TOKENS.md` L304-308 | 禁 SVG 人物插画、禁彩色 emoji 当图标、禁紫渐变、**禁圆角卡 + 左彩色竖条** |
| 活动页签口径 | AGENTS.md §7.1（B14） | 活动页签 = `tokens.inkWash` 洗底 + 顶部 3px `tokens.ink` 指示条 + 字重 w600 |

## 3. 与 `/ui-ux-pro-max` 的取舍声明（重要）

本轮实跑了 `ui-ux-pro-max` skill（Python 3.14.6，脚本 `...\skills\ui-ux-pro-max\scripts\search.py`），检索结论如下：

**采纳（规则层）**

| 编号 | 规则 | 检索来源 |
|---|---|---|
| R-A | 活动态必须有**独立可见指示**（Active State / Navigation） | `--domain ux "active navigation indicator animation transition"` → Result 1 |
| R-B | 快速连续切换必须**取消/替换在途动画**；状态正确性**不得**挂在 `animationend` 之类回调上 | 同上 → Result 2（Cancellable State Transitions） |
| R-C | 必须尊重 `prefers-reduced-motion`（Flutter 侧 = `MediaQuery.disableAnimationsOf(context)`） | `--domain ux "reduced motion animation respect"` → Reduced Motion (High) |
| R-D | 使用**共享 motion token**；不得把 150–300ms 当普适值 | 同上 → Duration Timing；`--domain ux "motion duration easing shared token"` |
| R-E | 简单过渡优先**隐式动画**（`AnimatedContainer` / `AnimatedPositioned` / `AnimatedOpacity`）；复杂编排才上 `AnimationController + Ticker`，且必须 dispose | `--stack flutter "implicit animation state layout"` |
| R-F | 每视图动画元素 ≤ 1–2 个；入场用 ease-out | `--domain ux "reduced motion animation respect"` → Excessive Motion (High)；Easing Functions |
| R-G | 禁：彩色 emoji 当图标、紫渐变、SVG 人物插画、圆角卡 + 左彩色竖条 | 与本项目 §7.1 四条禁令同向 |

**不采纳（外观层）**

`ui-ux-pro-max` 的 `--design-system` 推荐给的是 **teal `#0D9488` + orange `#EA580C`、Plus Jakarta Sans、无渐变无阴影** 的通用 SaaS 口味。这与本项目 §7.1「墨纸编辑感」真源（`theme_tokens.dart` 墨色系、`TOKENS.md`、`Fraunces + Inter + JetBrains Mono` 三栈字体）**直接冲突**。按 §6 优先级，**项目真源优先**，故本批 **不改配色、不改字体、不改既有渐变语义**（左栏那条 `sunken → paper` 纵向渐变是原型 `linear-gradient(180deg,#F3F1EA 0%,var(--paper) 46%)` 的既有还原，不在禁紫渐变之列，保留）。

**检索留证**：icons 域两次检索（`icon size consistency stroke alignment`、`iconography`）均 **0 命中** —— 该库无可用 icon 域条目，图标统一一律回到 §7.1 口径（单色、语义明确、有文字/tooltip 伴生）。

## 4. 审计实证（全部实跑 grep，方案只基于实测）

### 4.1 圆角散落（非 `AppTokens.radius`）

`grep 'BorderRadius\.circular\([0-9]+\.?[0-9]*\)'` 命中（节选）：

| 文件:行 | 写死圆角 | 性质 |
|---|---|---|
| `pages\habits_page.dart:82` | 10 | 卡片级 ⇒ 应收口 |
| `mobile\contacts_page.dart:272` | 10 | 卡片级 ⇒ 应收口 |
| `mobile\mobile_entry_row.dart:51` | 8 | 卡片级 ⇒ 应收口 |
| `pages\projects_page.dart:1560` | 6 | 卡片级 ⇒ 应收口 |
| `mobile\mobile_learning_tab.dart:329 / 290` | 12 / 10 | 卡片级 ⇒ 应收口 |
| `mobile\mobile_today_tab.dart:174` | 10 | 卡片级 ⇒ 应收口 |
| `widgets\habit_section.dart:105` | 8 | 卡片级 ⇒ 应收口 |
| `mobile\mobile_learning_reader.dart:305` | 8 | 卡片级 ⇒ 应收口 |
| `mobile\mobile_review_sheet.dart:451` | 8 | 卡片级 ⇒ 应收口 |
| `widgets\date_bar.dart:219 / 222 / 269` | 3 | 装饰级（分段控件） |
| `widgets\ledger_checkbox.dart:129` | 3 | 装饰级 |
| `pages\mood_page.dart:468` | 1.5 | 微装饰 |
| `widgets\loop_progress_ring.dart:363` | 2.5 | 微装饰（环） |
| `pages\projects_page.dart:1085` | 2 | 微装饰 |
| `pages\goal_form_dialog.dart:506` / `widgets\goal_blueprint_band.dart:331` | 4 | **已合规** |
| `widgets\calendar_month_view.dart:669 / 1186 / 1264` | 1 / 2 / 1 | 微装饰 |
| `widgets\gantt_chart.dart:571 / 637` | 2 | 微装饰 |

⇒ **不是一刀切**：卡片/容器级（≥6）收口到 `AppTokens.radius`；≤3 的点、环、进度、分段控件等微装饰**保持原值**（改它们会破坏既有像素断言且收益为负）。

### 4.2 硬编码色值

`grep 'Color\(0x[0-9A-Fa-f]{8}\)'` 共 **209** 处：`theme_tokens.dart` 198（合规真源）+ **`pages\mood_page.dart` 10（不合规）** + `mobile\mobile_timeline.dart` 1。

`mood_page.dart:519-532` 是五维心情色板（fulfillment / efficiency / positiveMind / selfEfficacy / contribution，各浅深两档）⇒ 应收进 `theme_tokens.dart` 成为具名 token。

### 4.3 动画现状

- `grep 'AnimatedContainer|AnimatedAlign|AnimatedPositioned|AnimatedSwitcher'` 仅 2 处：`widgets\focus_ring.dart:140`、`widgets\section_card.dart:82`。
- `grep 'Duration\(milliseconds'` 共 16 处，散在 16 个文件 ⇒ **无共享 motion token**。
- `MediaQuery.disableAnimations` 仅 `widgets\marquee_line.dart:170` 一处使用（该文件 L16 注释已写明口径）⇒ 降级支持是**局部**的，全局缺失。

### 4.4 导航结构与既有守卫契约

`apps\desktop\lib\src\widgets\shell\nav_rail.dart`（604 行）关键事实：

- 竖排：宽 `196`（`static const double width = 196`），容器 `padding: EdgeInsets.fromLTRB(14, 18, 14, 12)`；结构 = 品牌块 + `SizedBox(8)` + `Expanded(SingleChildScrollView(Column(...)))` 9 项（每项 `Padding(top: 6)`）+ 沉底 `_SettingsRow`。
- 横排（`horizontal: true`，`<1280`）：顶栏 `Row`，整体在 `SingleChildScrollView(scrollDirection: horizontal)` 内，末位挂 `_SettingsRow`。
- 选中态：`_NavRow` 的 `Material(color: selected ? tokens.inkWash : hover ? tokens.sunken : transparent)` + `BorderRadius.circular(AppTokens.radius)`；选中字重 w500。
- 密度常量：`_navContentInsetX = 8`、`_navIconGap = 8`、`_navIconSize = 18`、`_navLabelFontSize = 14.5`、`_navLabelHeight = 1.35`。
- `kShellNavItems` 9 项 + `shellNavItemsFor(t)` 运行期清单 + `kShellNavIcons` 9 条 id→IconData + `shellNavIconFor(id)`（未登记 id 退化 `Icons.circle_outlined`）。
- 调用点：`shell\ledger_shell.dart` L167-173（横排）与 L217-222（竖排），两处均 `key: const Key('shell-nav')`。

**既有守卫用例（不得破坏）**

| 用例 | 关键断言 |
|---|---|
| `apps\desktop\test\shell_nav_rail_test.dart` | `NavRail.width == 196`；品牌块文字左缘 ≈ `rail.left + 20`；`find.byType(InkWell)` 恰 **10** 个（9 项 + 设置行）；「当前页 = ink 洗底 + ink 字 + 500 字重（不是反白）」——`find.byWidgetPredicate(w is Material && w.color == ThemeTokens.light.inkWash)` **findsOneWidget** |
| `apps\desktop\test\b42_nav_icons_test.dart` | 9 个 id 的图标两两不同；`kShellNavItems.length == 9`；第 9 项 = mood；`shellNavIconFor('no-such-nav-item') == Icons.circle_outlined` |
| `apps\desktop\test\b41_nav_no_number_test.dart` / `b17_nav_seven_test.dart` / `b16_nav_learning_test.dart` / `task64_nav_gear_test.dart` / `nav_rail_footnote_test.dart` | 序号移除、导航项集合、齿轮图标、脚注等 |

⇒ **inkWash 洗底必须保持唯一**：滑动指示器不得做成第二个 `inkWash` 的 `Material`。

## 5. 方案总览（分三棒，逐棒可独立验收）

| 棒次 | 范围 | 风险 | 本轮 |
|---|---|---|---|
| **W1** | 左侧导航**滑动式指示器** + 共享 motion token 底座 + reduced-motion 接入 | 中（碰既有守卫最多的文件） | **本轮派工** |
| W2 | 圆角收口（卡片级 ≥6 → `AppTokens.radius`）+ `mood_page.dart` 10 处硬编码色进 `theme_tokens.dart` + `mobile_timeline.dart` 1 处 | 中高（广撒、需逐用例回归） | 后续棒次 |
| W3 | 16 处散落 `Duration` 收进 motion token、动效统一 ease-out、reduced-motion 全面落地 | 低 | 后续棒次 |

---

## 6. W1 详细方案（左侧导航滑动式指示器）

### 6.1 视觉口径（受 §7.1 / B14 约束）

- 指示物 = **3px 宽的 `tokens.ink` 竖条**，贴在活动行**左缘**，与活动行同高（≈ 行高），**直角**（不胶囊化、不圆角）。
- 颜色**只允许墨系 `tokens.ink`**：§7.1 禁令「圆角卡 + 左彩色竖条」针对的是彩色装饰竖条；本指示条是**功能性的活动态指示**，且与 B14 已有的「顶部 3px ink 指示条」同一套语言 ⇒ 合规。**禁止**任何彩色/渐变指示条。
- 活动行**继续**用 `tokens.inkWash` 洗底（洗底唯一性由既有用例锁死）；指示条是**独立 widget**，不是第二个 inkWash `Material`。
- 不改图标、不改文案、不改 196 宽、不改左右内边距、不改字重口径（选中 w500 维持）。

### 6.2 几何与定位

**竖排（主场景）**：9 项在 `SingleChildScrollView` 内 ⇒ 视口级覆盖层方案不可用（会随滚动错位）。做法：

1. 把导航项 `Column` 包进 `Stack`（`Stack` 的非定位子件 = 现有 `Column`，高度自动等于内容高度）。
2. 指示物作为 `Stack` 的**定位子件**放在**滚动内容内部** ⇒ 随内容一起滚动，绝不与视口错位。
3. 指示物位置由**选中行实测**得出：给每个 `_NavRow` 挂 `GlobalKey`，选中变化后（`postFrameCallback`）读该行 `RenderBox` 相对 `Stack` 的偏移，写入 `AnimatedPositioned` 的 `top` / `height`。这样**不依赖写死的行距常量**，也不会改动现有行高与像素布局。
   - 允许的等价实现：若 worker 能证明「行高确定且恒定」，可用确定 pitch 直接算 `top = index * pitch`；但必须由用例证明 pitch 与实测一致。
4. 旧位置 → 新位置由 `AnimatedPositioned` 过渡（这就是「滑动」的可见形态）。

**横排（`<1280` 顶栏）**：同样是横向滚动 `Row` ⇒ 指示物改为**底部 2px 横条**，用同样办法实测选中项的 `left` / `width`，`AnimatedPositioned` 滑动。

### 6.3 动效（落实 R-B / R-C / R-D / R-E / R-F）

- 新建 `apps\desktop\lib\src\theme\motion_tokens.dart`：共享 motion token（时长 fast / base / slow + easing），供全项目后续复用（W3 会全面接入）。
- 本批只让**导航指示器**使用它；不动其余 16 处散落 `Duration`（属 W3，避免本批扩大写集）。
- 时长取 token 值（建议 fast 120ms / base 180ms 档，最终值由 worker 按 §7.1 密度档定并写进 token 注释）；曲线用 **ease-out**（`Curves.easeOut`）。
- **降级**：`MediaQuery.disableAnimationsOf(context)` 为真 ⇒ 指示器时长取 `Duration.zero`（瞬时到位），口径与 `widgets\marquee_line.dart` 既有做法一致。
- **可取消（R-B）**：选中态的正确性只由 `currentId` 驱动，动画**只是视觉**；连续点击不同项时旧动画被隐式动画控制器自动替换，**不得**用 `animationend` / `addStatusListener` 之类回调去写状态。
- **动画元素数（R-F）**：本视图只有这 1 个动画元素（指示条）。

### 6.4 不得破坏的既有契约（逐条自检）

1. `NavRail.width == 196`。
2. `find.byType(InkWell)` 恰 10 个（指示条**不得**引入可点击/可聚焦控件）。
3. 活动项 inkWash `Material` **有且仅有一个**；指示条不是 inkWash `Material`。
4. 品牌块文字左缘 ≈ 20px；导航文字左缘 = 齿轮左缘（`_navContentInsetX` 不变）。
5. 9 项图标映射与退化逻辑不变；9 项顺序不变。
6. 横排模式仍可横向滚动、末位仍是「设置」行。

### 6.5 新增测试与验收判据

新增 `apps\desktop\test\b135_sliding_indicator_test.dart`（唯一新增测试文件），至少覆盖：

| # | 断言 |
|---|---|
| T1 | 竖排下存在**指示条** widget（颜色 = `tokens.ink`，宽 = 3），且活动项上时它的位置与活动行对齐（取 `RenderBox` 坐标比较，误差 ≤ 1px） |
| T2 | 切换选中项后，指示条 `top` 发生变化，变化量 ≈ 一个行距（> 0） |
| T3 | inkWash `Material` 仍 **findsOneWidget**（洗底唯一性未被指示条破坏） |
| T4 | `find.byType(InkWell)` 仍恰 10 个；`NavRail.width == 196` 仍成立 |
| T5 | reduced-motion 打开（`MediaQuery(disableAnimations: true)`）时，指示条**瞬时到位**（一帧内 `top` 已是新位置，无过渡中态） |
| T6 | 横排模式下存在底部横条指示物，且位置随选中项变化 |

**验收判据（控制器亲跑）**

- `flutter analyze`（desktop）逐字 `No issues found!`。
- `flutter test --reporter compact`（desktop）**全绿**，用例数 = 2169 + 本批新增数（以实测值为准，控制器带实测数跑门禁）。
- `reports\task51-gate.ps1 -ExpectDesktopTests <实测数>` ⇒ `GATE_VERDICT=PASS` / `VIOLATIONS=0` / `OUT_OF_SET=0`。
- `flutter analyze`（core_data / core_db / core_domain / core_sync）逐字 `No issues found!`（本批不应动这四个包）。

### 6.6 W1 写集（已登记进门禁 `$patterns`）

| 路径 | 动作 | 备注 |
|---|---|---|
| `apps\desktop\lib\src\widgets\shell\nav_rail.dart` | 改 | 已在门禁在册 |
| `apps\desktop\lib\src\theme\motion_tokens.dart` | 新建 | 本批新增登记 |
| `apps\desktop\test\b135_sliding_indicator_test.dart` | 新建 | 本批新增登记 |
| `docs\b135-plan.md` | 新建（控制器） | 本批新增登记 |
| `docs\handoff-b135-*.md` / `reports\b135-*` / `reports\b135\*` | 收口台账（控制器） | 本批新增登记 |

`$patterns` 只影响 `OUT_OF_SET` 判定，**不改任何计数、阈值或判据规则**（与 B134 同款登记方式）。

---

## 7. W2 详细范围（后续棒次，先登记不实现）

1. **圆角收口（仅卡片/容器级 ≥6）**：`pages\habits_page.dart:82`、`mobile\contacts_page.dart:272`、`mobile\mobile_entry_row.dart:51`、`pages\projects_page.dart:1560`、`mobile\mobile_learning_tab.dart:329 / 290`、`mobile\mobile_today_tab.dart:174`、`widgets\habit_section.dart:105`、`mobile\mobile_learning_reader.dart:305`、`mobile\mobile_review_sheet.dart:451` ⇒ 改用 `AppTokens.radius`。
   - ≤3 的微装饰（点、环、进度、分段控件）**保持原值**。
   - 例外登记：唯一在册例外是 `chromeTabTopRadius = 8`，其余一律 4。
2. **硬编码色收口**：`pages\mood_page.dart` 10 处五维心情色板 ⇒ 进 `theme_tokens.dart` 具名 token；`mobile\mobile_timeline.dart` 1 处同办。
3. 回归面：上述文件涉及的既有守卫用例全部逐条复跑。

## 8. W3 详细范围（后续棒次）

1. 16 处散落 `Duration(milliseconds: …)` 收进 `motion_tokens.dart`（同档 token 替换）。
2. 动效统一 ease-out 入场；补 `MediaQuery.disableAnimationsOf` 全局降级口径（与 `marquee_line.dart` 既有注释对齐）。
3. 每视图动画元素 ≤ 1–2 的复核（重点：`section_card.dart`、`focus_ring.dart`）。

---

## 9. 风险与回退

| 风险 | 处置 |
|---|---|
| 指示条与 inkWash 洗底叠加后不满足「inkWash 唯一」断言 | 指示条**不用** `Material`，用 `DecoratedBox`/`Container`；T3 守卫 |
| 指示条在滚动容器内错位 | 指示条放进滚动内容内的 `Stack`，位置用 `RenderBox` 实测；T1/T2 守卫 |
| reduced-motion 下仍播放动画 | `MediaQuery.disableAnimationsOf(context)` ⇒ `Duration.zero`；T5 守卫 |
| 行高/像素布局被改动，连带既有断言失败 | W1 **不改**任何行高与内边距常量（`_navContentInsetX` 等一字不动），只用实测偏移定位 |
| 写集越界 | 门禁 `$patterns` 已预登记 W1 全部路径；收口前越界比对须 `VIOLATIONS=0` |

**回退**：W1 只动 `nav_rail.dart` + 新增 `motion_tokens.dart` + 新增测试文件；若验收不过，`Move-Item` 把这三个文件改名归档即可整体回退（不删文件，R4）。

## 10. 证据与真源指针

- 门禁摘要：`reports\task51-gate\summary.txt`（`RUN_AT=2026-12-30 11:15:38`）
- 门禁逐步日志：`reports\task51-gate\desktop.test.txt`（末尾 `+2169: All tests passed!`）、`core_*.analyze.txt`、`core_*.test.txt`
- 基线控制台：`reports\b135-gate-baseline-console.txt`
- 上一棒交接：`docs\handoff-b134-20261230.md`
- 台账：`docs\b81-ledger.md` 第 89 节（B134）
- 设计真源：`design-demos\TOKENS.md` L304-308、`design-demos\DESIGN.md` §5、AGENTS.md §7.1
- 主题真源：`apps\desktop\lib\src\theme\app_tokens.dart`、`theme_tokens.dart`、`density_profile.dart`、`app_fonts.dart`
- 导航源码：`apps\desktop\lib\src\widgets\shell\nav_rail.dart`、`shell\ledger_shell.dart`
- 守卫用例：`apps\desktop\test\shell_nav_rail_test.dart`、`b42_nav_icons_test.dart`、`b41_nav_no_number_test.dart`、`b17_nav_seven_test.dart`、`b16_nav_learning_test.dart`、`task64_nav_gear_test.dart`、`nav_rail_footnote_test.dart`
