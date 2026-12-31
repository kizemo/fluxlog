# B136 · 视觉 token 残项收口（方案书）

- 批次：B136（承接 B135 W2/W3 收口，2026-12-31）
- 编制：控制器（root session）· 2026-12-31
- 状态：**方案已定，待派工**（worker 1 名；写集 = 6 个源文件 + 1 个新测试文件）
- 基线门禁：`reports\task51-gate\summary.txt` → `RUN_AT=2026-12-30 17:02:17` / `GATE_VERDICT=PASS` / `GATE_FAILURES=0` / `DESKTOP_TESTS=2189` / `VIOLATIONS=0` / `OUT_OF_SET=0`
- 上一棒结论：用户当轮口述「视觉反馈满意」⇒ B135 W2/W3 视觉项结账 PASS

---

## 1. 目标（用户当轮原话）

「视觉反馈满意，继续推进其他优化。」

⇒ 在 B135 的统一与优化之后，继续清掉 **AGENTS.md §7.1 真源下的剩余硬编码**，并补一条**全仓扫描型防回归守卫**，让这些残项不会再次长回来。

## 2. 真源与优先级（AGENTS.md §6）

冲突时优先级：**用户当轮决定 > 派工书 > 计划正文 > handoff > README**；证据优先级：**实测 > 运行时产物 > 源码 > 文档转述**。

| 真源 | 文件 | 管辖内容 |
|---|---|---|
| 圆角 | `apps\desktop\lib\src\theme\app_tokens.dart` | `AppTokens.radius = 4`（唯一硬边线口径，**禁胶囊化**） |
| 字体族 | `apps\desktop\lib\src\theme\app_fonts.dart` | `display` / `body` / `mono` 三族 + 各自 fallback 链 |
| 颜色 | `apps\desktop\lib\src\theme\theme_tokens.dart`（抬头明文：色值一律从 `design-demos\TOKENS.md` 抄录，不凭记忆改写） | 全部色值 |
| 形状与图标禁令 | `design-demos\TOKENS.md` L304-308、`DESIGN.md` §5 L88-96 | 禁彩色 emoji 当图标、禁紫渐变、禁圆角卡 + 左彩色竖条、禁 SVG 人物插画 |

## 3. 审计实证（2026-12-31 实跑 grep，非文档转述）

| 编号 | 位置 | 实测内容 | 判定 |
|---|---|---|---|
| A1 | `apps\desktop\lib\src\widgets\standup_section.dart:217` | `borderRadius: BorderRadius.circular(8)`（`_MiniTag` 小标签，padding 6×1、fontSize 12） | **违规**：≥6 且不在册例外；且 8px 圆角落在 ≈17px 高的 chip 上 ≈ 胶囊化（§7.1 禁胶囊化） |
| A2 | `apps\desktop\lib\src\pages\learning_page.dart:133` | `BorderRadius.vertical(top: Radius.circular(8))`（页签按钮 shape） | **登记失真**：与在册例外 `chromeTabTopRadius` 同族，但 §7.1 只登记了蓝图矩阵一处 ⇒「唯一在册例外」表述已不成立 |
| A3 | `apps\desktop\lib\src\pages\learning_page.dart:159` | `BorderRadius.vertical(top: Radius.circular(8))`（3px 顶部指示条） | 同 A2 |
| A4 | `apps\desktop\lib\src\mobile\mobile_todo_sheet.dart:532` / `:535` | `Colors.red.shade600`（删除图标 / 删除文案） | **违规**：全仓唯一离色系色值；违反「色值一律从 theme_tokens.dart 抄录」 |
| A5 | `apps\desktop\lib\src\mobile\mobile_learning_reader.dart:310` | `const TextStyle(fontFamily: 'monospace', fontSize: 13)` | **违规**：裸字面量；真源是 `AppFonts.mono` + `AppFonts.monoFallback` |

**已核实为零命中（B136 不必再查）**：

- `Color(0x...)` 在 `theme_tokens.dart` 之外 **0 命中**（B135 W2 已收口干净）。
- 圆角：全仓 `circular(<数字 ≥6>)` 只有 A1 / A2 / A3 三处（`goal_blueprint_matrix.dart` 的 8 是**在册例外**）。
- 字体：`fontFamily: '<字面量>'` 全仓只有 A5 一处。
- 色值：`Colors.<非 transparent>` 全仓只有 A4 两处。

**既有守卫现状（不得破坏）**：`b10_blueprint_matrix_done_test.dart:346` 与 `b17_tab_layout_test.dart:108` 断言 `chromeTabTopRadius == 8` ⇒ 本批只改**取值来源**（改引用共享 token），**不改值**，两条守卫原样继续有效。

## 4. 方案总览

| 棒次 | 范围 | 风险 | 本轮 |
|---|---|---|---|
| **B136-W1** | 五处残项收口（E1–E5）+ 全仓扫描守卫用例（10 条断言） | 低-中 | **本轮派工** |

## 5. W1 详细方案

### 5.1 逐条改法

| 编号 | 文件 | 动作 |
|---|---|---|
| E1 | `apps\desktop\lib\src\theme\app_tokens.dart` | **新增** `static const double chromeTabTopRadius = 8;`（页签顶角族共享 token，值仍是 8） |
| E2 | `apps\desktop\lib\src\widgets\goal_blueprint_matrix.dart` | `chromeTabTopRadius` 改为引用 `AppTokens.chromeTabTopRadius`（**值不变**，既有断言继续绿）；L15–16 / L170–173 注释同步 |
| E3 | `apps\desktop\lib\src\pages\learning_page.dart` | 两处 `Radius.circular(8)` ⇒ `Radius.circular(AppTokens.chromeTabTopRadius)`（**视觉零变化**，8→8） |
| E4 | `apps\desktop\lib\src\widgets\standup_section.dart` | `_MiniTag` 圆角 8 ⇒ `AppTokens.radius`（4） |
| E5 | `apps\desktop\lib\src\mobile\mobile_todo_sheet.dart` | `Colors.red.shade600` ×2 ⇒ `Theme.of(context).colorScheme.error` |
| E6 | `apps\desktop\lib\src\mobile\mobile_learning_reader.dart` | `fontFamily: 'monospace'` ⇒ `AppFonts.mono` + `fontFamilyFallback: AppFonts.monoFallback` |
| E7 | `apps\desktop\test\b136_visual_tokens_test.dart` | **新建** 10 条守卫断言 |

### 5.2 四条口径裁决（需要判断的点，本批已决，不再回头问）

**裁决 1 —— learning_page 的两个 8 不降成 4。**
它们是**页签顶角母题**（B12 第 2 条 Chrome/Edge 标签参照），并与 B14 的「顶部 3px `tokens.ink` 指示条」配套；降成 4 会把页签顶角变方、与母题相悖。**做法**：把在册例外升格为**共享 token** `AppTokens.chromeTabTopRadius = 8`，蓝图矩阵与学习页共用同一常量；§7.1 的登记从「蓝图矩阵一处例外」改为「页签顶角族共享 token（值 8，两处共用）」。

**裁决 2 —— `_MiniTag` 的 8 降到 4。**
它不是页签顶角母题，且 8px 圆角落在 ≈17px 高的 chip 上已接近胶囊化（§7.1 禁胶囊化）⇒ 收口到 `AppTokens.radius`。

**裁决 3 —— 不新造红色 token，直接用 Material 的 `error` 槽。**
`theme_tokens.dart` 抬头明文「色值一律从 `design-demos\TOKENS.md` 抄录，不凭记忆改写」，而 TOKENS.md **没有**红色 token；`app_theme.dart` L66 / L180 已把 `colorScheme.error` 钉死为 `tokens.accentInk` ⇒ 直接引用 `colorScheme.error`：**零新色值、零字面量、随主题走**。视觉后果：删除项由红转墨/赭石（`accentInk` 随配色档），全仓唯一离色系色值消失，更贴「墨纸编辑感」。

**裁决 4 —— 字体族照真源走。**
`AppFonts.monoFallback` 的兜底链末项本就是 `'monospace'` ⇒ 改成 `AppFonts.mono` + `AppFonts.monoFallback` 后，缺字时仍能回退到系统等宽，**不会**出现豆腐块。

### 5.3 新增守卫用例（`apps\desktop\test\b136_visual_tokens_test.dart`）

| # | 断言 |
|---|---|
| T1 | `AppTokens.radius == 4` |
| T2 | `AppTokens.chromeTabTopRadius == 8` |
| T3 | `learning_page.dart` 源文无 ≥6 圆角字面量，且含 `AppTokens.chromeTabTopRadius` ≥2 处 |
| T4 | `GoalBlueprintMatrix.chromeTabTopRadius == 8`（既有守卫重复钉一次）+ `goal_blueprint_matrix.dart` 源文引用 `AppTokens.chromeTabTopRadius` |
| T5 | `standup_section.dart` 源文无 `circular(8)`，且含 `circular(AppTokens.radius)` |
| T6 | **全仓** `lib/src/**` 扫描：`circular(<数字 ≥6>)` 零命中（`theme/app_tokens.dart` 除外） |
| T7 | **全仓** `lib/src/**` 扫描：`Colors.<非 transparent>` 零命中 |
| T8 | **全仓** `lib/src/**` 扫描：无带引号的 `fontFamily:` / `fontFamilyFallback:` 字面量 |
| T9 | widget 级：学习页页签按钮 shape 与 3px 指示条的顶部圆角实测 == 8（证明 token 真的落到 widget，不是只写在文件里） |
| T10 | 浅色 / 深色两档下 `colorScheme.error == tokens.accentInk`（证明 error 槽不是红） |

**鉴别力（判据必须有前红样本）**：E1（加 token，无行为变化）→ 写测试 → **跑出红**（T3/T5/T6/T7/T8/T9/T10 在未改代码上必红，落盘 `reports\b136\control-red.txt`）→ E2–E6 → **跑出绿**（落盘 `reports\b136\control-green.txt`）。

### 5.4 写集

| 路径 | 动作 | 门禁登记 |
|---|---|---|
| `apps\desktop\lib\src\theme\app_tokens.dart` | 改 | 已在册（`theme/*` glob） |
| `apps\desktop\lib\src\widgets\goal_blueprint_matrix.dart` | 改 | 已在册 |
| `apps\desktop\lib\src\pages\learning_page.dart` | 改 | 已在册 |
| `apps\desktop\lib\src\widgets\standup_section.dart` | 改 | 已在册 |
| `apps\desktop\lib\src\mobile\mobile_todo_sheet.dart` | 改 | 已在册（`mobile/*` glob） |
| `apps\desktop\lib\src\mobile\mobile_learning_reader.dart` | 改 | 已在册（`mobile/*` glob） |
| `apps\desktop\test\b136_visual_tokens_test.dart` | 新建 | **本批新增登记** |
| `docs\b136-*` / `docs\handoff-b136-*.md` / `reports\b136-*` / `reports\b136\*` | 控制器台账与证据 | **本批新增登记** |

登记只影响 `OUT_OF_SET` 判定，**不改任何计数、阈值或判据规则**。

### 5.5 验收判据（控制器亲跑）

- desktop `flutter analyze` 逐字 `No issues found!`。
- desktop 全量 `flutter test` 全绿，用例数 = **2189 + 本批新增**（以 worker 实测值为准，控制器带实测数跑门禁）。
- core 四包**本批不动**（523 / 238 / 110 / 177）。
- `reports\task51-gate.ps1 -ExpectDesktopTests <实测数>` ⇒ `GATE_VERDICT=PASS` / `VIOLATIONS=0` / `OUT_OF_SET=0`。
- 出候选包（隔离目录）→ 静默装机 → userdata 前后 size+sha16+mtime 全等 → 交用户肉眼验证。

## 6. 本批不做（已登记为后续棒次，不得在本批顺手扩写集）

| 编号 | 项 | 实测量 | 归属 |
|---|---|---|---|
| G | 间距字面量 `EdgeInsets.*(数字)` | ≈28 处 / 15 文件 | B137 |
| F | 通用字号阶梯 token（硬编码 `fontSize:`） | ≈230+ 处 / 58 文件 | B138（须先立阶梯再分批收口） |

F 项工作量大、回归面宽，且本项目**没有**通用字号阶梯 token 真源（`density_profile.dart` 只有 `bodySize / lineHeight / labelSize / h2Size / padH / padV / gapSec`）⇒ 不在本批冒进。

## 7. 风险与回退

| 风险 | 处置 |
|---|---|
| 共享 token 改值 ⇒ 既有 `chromeTabTopRadius == 8` 断言红 | 值**一字不改**，只改引用来源；E2 后立即复跑 `b10` / `b17` |
| `_MiniTag` 圆角变化影响既有像素断言 | 改前先跑全量测试记录基线；若既有守卫因**字面量**断言而红，**停并报告**，由控制器裁决，不自行改既有测试 |
| `colorScheme.error` 在移动端 shell 下拿不到 theme | `mobile_learning_reader.dart` 已用 `theme.colorScheme.surfaceContainerHighest` ⇒ theme 通道可用；worker 需实跑验证并交证据 |
| 字体族换成 JetBrains Mono ⇒ 字宽变化，代码块换行不同 | 属预期（贴真源）；需在装机后由用户肉眼确认可读 |
| 写集越界 | 门禁 `$patterns` 已预登记全部路径；收口前 `VIOLATIONS=0` / `OUT_OF_SET=0` |

**回退**：本批只动 6 个源文件 + 1 个新测试文件；若验收不过，`Move-Item` 改名归档即可整体回退（不删文件，R4）。

## 8. 证据与真源指针

- 基线门禁：`reports\task51-gate\summary.txt`（`RUN_AT=2026-12-30 17:02:17`）
- 上一棒交接：`docs\handoff-b135-w2w3-20261230.md`
- 派工书：`reports\b136\brief-b136-w1.md`
- 台账：`docs\b81-ledger.md` 第 92 节（B136）
- 守卫用例：`apps\desktop\test\b10_blueprint_matrix_done_test.dart`、`b17_tab_layout_test.dart`、`b19_learning_page_test.dart`、`b35_learning_study_test.dart`、`b135_w2_tokens_test.dart`
