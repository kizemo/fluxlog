# B138 字号阶梯真源（AppFonts）与分批收敛计划

> **本文件是 B138 的口径与批次计划**。逐行盘点见 `reports/b138/fontsize-rows.csv`，分类汇总见
> `reports/b138/fontsize-classified.txt`，扫描装置见 `reports/b138/scan-fontsize-literals.ps1`。
> **本棒只做只读扫描与计划/清单**，未改 `apps/desktop/**` 下任何文件。
> 数字快照：当前工作树（含其他 worker 未提交改动；扫描时 `git rev-parse --short HEAD` = `bda9995`，`git status --short` 52 行）。

## 1. 目标与边界

**目标**：让「字号」在全项目只有一个静态出处——`apps/desktop/lib/src/theme/app_fonts.dart` 的
`AppFonts`（现有类，当前只有字体族常量，见 `app_fonts.dart:30-69`）内新增 `static const double`
字号阶梯令牌；口径真源同步到 `design-demos/TOKENS.md` §2；使用点只引用令牌、不写裸数字。

**边界**：

1. 只收编 `fontSize:` 数字字面量及其**间接来源**（本地 style helper 默认值/调用实参、命名常量、fallback、helper 返回值、widget 默认参数），共 **338 处 / 64 文件**（A 333 / B 4 / E 1）。
2. **不动密度轴**：`DensityProfile.bodySize / labelSize / h2Size` 及日历字号（`density.*` 直指 27 处 / 4 文件）已是独立真源，不迁入静态阶梯；静态轴与密度轴不耦合（同 B137 §3.3）。
3. **不改渲染值**（N1）：S1–S3 全部逐字等值替换；任何改渲染的归并（9.5 / 13.5）单列 S4 并需用户签收。
4. 不改 `AppTokens` / `ThemeTokens` / `MotionTokens` / `SpacingTokens` / `DensityProfile`，不新增同类文件（N4）。
5. 本棒不跑 `flutter build`，不做 git 写（N3）。

### 1.1 铁律（沿用 B137 的 N1–N7 编号，每批必须守住）

| 编号 | 不变式 | 依据 |
|---|---|---|
| N1 | **不改任何渲染值**：S1–S3 全部「逐字等值替换」，替换前后数值必须相等 | 用户当轮未授权任何观感变更 |
| N2 | **不删文件** | R4 |
| N3 | **不做 git 写**（不 add / commit / push / tag），需当轮明确授权 | R3 / R9 |
| N4 | **不新增第二个真源**：字号令牌只进 `AppFonts`；`AppTokens` / `ThemeTokens` / `MotionTokens` / `DensityProfile` / `SpacingTokens` 一个都不改，不新增同类文件 | `app_tokens.dart` 文件头口径 + R1 |
| N5 | **改 `apps\` / `packages\` 必须经 worker 子会话**，控制器只写台账与权威文档 | R1 |
| N6 | **每批亲跑全量门禁**：控制器执行 `reports\task51-gate.ps1 -ExpectDesktopTests <期望数>`（当前 **2210**，S5 新增测试后上调），并以 `reports\task51-gate\summary.txt` 的 `GATE_VERDICT=PASS` 与 `RUN_AT` 复核 | R2 + 用户偏好 |
| N7 | **例外档只减不增**：例外档只在建表时一次性登记；之后新增例外必须走用户签收 | 同 B137 §3.4 |

> 编码纪律：新建或修改 `.ps1` 必须**纯 ASCII + CRLF + 无 BOM**（本扫描脚本已实测满足：`NONASCII=0`、`CRLF=408`、`BARE_LF=0`）；`.md` / `.txt` / `.csv` 沿用仓库口径 UTF-8 无 BOM（`.md` 为 CRLF）。

## 2. 实测盘点（全部来自刚跑的扫描，可复核）

复核命令（脚本内 `$root` 为绝对路径，任意 cwd 可跑）：

```powershell
& 'F:\soft\00selfmade\fluxlog\reports\b138\scan-fontsize-literals.ps1'
```

最近一次实跑的控制台输出（与 `fontsize-classified.txt` 一致）：

```
FILES_SCANNED=198
CSV_ROWS_TOTAL=397
DIRECT_FONTSIZE_ROWS=272
DIRECT_LITERAL_ROWS=213
DIRECT_NONLITERAL_ROWS=59
INDIRECT_LITERAL_ROWS=125
LITERAL_ROWS_TOTAL=338
A_LITERAL=333
B_LITERAL=4
E_LITERAL=1
```

### 2.1 汇总数字

- 扫描范围：`apps/desktop/lib` 下 `.dart` 共 **198** 文件。
- 直接 `fontSize:` 出现：**272 行 / 65 文件**；其中数字字面量 **213 / 57**，非字面 **59 / 21**。
- 间接字号字面量（写在 `fontSize:` 右边以外、但决定字号）：**125 处 / 16 文件**：
  - `indirect-helper-call`（本地 style helper 数值实参，如 `_bodyStyle(size: 11.5)`）98 / 8 文件
  - `indirect-helper-default`（helper 形参默认值，如 `double size = 12`）15 / 8 文件
  - `indirect-const`（命名常量定义：`KeyCap.fontSize = 11.5`、`_navLabelFontSize = 14.5`、`_tabFontSize = 15`）3 / 3 文件
  - `indirect-fallback`（主题派生 fallback：`?? 12.5` / `?? 11.5` / `?? 14`）5 / 3 文件
  - `indirect-widget-default`（`PriorityMarks` 的 `this.size = 10`，同时喂 Icon 与 fontSize）1 / 1 文件
  - `indirect-helper-return`（`_headingFontSize` 返回 22 / 18 / 15.5）3 / 1 文件
- **字面量合计 338 处 / 64 文件**（direct numeric 213 + indirect 125）。
- 分类（仅字面处）：**A = 333 / 63 文件，B = 4 / 4 文件，E = 1 / 1 文件**。
- 分类（CSV 全部 397 行）：A = 333 / 63，B = 4 / 4，E = 60 / 21（59 条非字面 `fontSize:` + 1 条 `fontSize: 0`）。
- 非字面 59 条原因：密度轴 `DensityProfile` **27**（4 文件：`labelSize` 15、`bodySize` 5、`h2Size` 1、日历 6 字段各 1）；style helper 形参 / 主题派生 `labelSize` **27**（16 文件）；命名常量引用 **3**（2 文件）；`_headingFontSize(...)` 调用 **1**（1 文件）；`widget.labelSize` **1**（1 文件）。

### 2.2 值分布（字面量 338 处）

| 值 | 归类 | token | 处数 | 文件 | 直接 | 间接 |
|---|---|---|---|---:|---:|---:|
| 10 | 主阶梯 | `AppFonts.fs10` | 15 | 8 | 14 | 1 |
| 11 | 主阶梯 | `AppFonts.fs11` | 42 | 27 | 31 | 11 |
| 12 | 主阶梯 | `AppFonts.fs12` | 73 | 37 | 60 | 13 |
| 13 | 主阶梯 | `AppFonts.fs13` | 55 | 28 | 34 | 21 |
| 14 | 主阶梯 | `AppFonts.fs14` | 13 | 10 | 12 | 1 |
| 15 | 主阶梯 | `AppFonts.fs15` | 12 | 11 | 11 | 1 |
| 16 | 主阶梯 | `AppFonts.fs16` | 7 | 6 | 7 | 0 |
| 18 | 主阶梯 | `AppFonts.fs18` | 2 | 2 | 1 | 1 |
| 19 | 主阶梯 | `AppFonts.fs19` | 1 | 1 | 1 | 0 |
| 20 | 主阶梯 | `AppFonts.fs20` | 1 | 1 | 1 | 0 |
| 24 | 主阶梯 | `AppFonts.fs24` | 2 | 2 | 2 | 0 |
| 10.5 | 在册例外 | `AppFonts.fs10_5` | 10 | 6 | 4 | 6 |
| 11.5 | 在册例外 | `AppFonts.fs11_5` | 45 | 17 | 12 | 33 |
| 12.5 | 在册例外 | `AppFonts.fs12_5` | 52 | 23 | 18 | 34 |
| 14.5 | 在册例外 | `AppFonts.fs14_5` | 1 | 1 | 0 | 1 |
| 15.5 | 在册例外 | `AppFonts.fs15_5` | 1 | 1 | 0 | 1 |
| 22 | 在册例外 | `AppFonts.fs22` | 1 | 1 | 0 | 1 |
| 9.5 | **B 待签收** | 待定 | 1 | 1 | 1 | 0 |
| 13.5 | **B 待签收** | 待定 | 3 | 3 | 3 | 0 |
| 0 | **E 例外** | 不入表 | 1 | 1 | 1 | 0 |
| **合计** | | | **338** | **64** | **213** | **125** |

最高频值：`12`（73 处 / 37 文件）、`13`（55 / 28）、`12.5`（52 / 23）、`11.5`（45 / 17）、`11`（42 / 27）。

### 2.3 高频文件（按字面处数 top 12；全量按文件明细见 `fontsize-classified.txt` 末节）

`today_page.dart` 20、`projects_page.dart` 18、`todo_pool_page.dart` 18、`habit_quick_dialog.dart` 17、
`quick_todo_dialog.dart` 16、`recurring_task_dialog.dart` 13、`global_search_dialog.dart` 12、
`priority_hover_bubble.dart` 12、`timeline/todo_rail_panel.dart` 12、`habit_manager_page.dart` 11、
`recurring_rail_panel.dart` 11、`timeline/plan_item_detail_dialog.dart` 11。

> CSV 口径约定的说明：`fontsize-rows.csv` 共 397 行 = 272 条 `fontSize:` 出现（其中 59 条非字面记为
> `class=E`，note 以 `NONLITERAL:` 开头）+ 125 条间接字面量行（note 以 `INDIRECT` 开头）。
> `class` 只对字面处判 A/B/E；`E` 同时覆盖「非字面（不迁移）」与「例外登记（如 0）」，note 区分。

## 3. 阶梯口径与真源

### 3.1 真源链路

```
design-demos/TOKENS.md §2（口径：--fs-body / --fs-label / --fs-h2 / 密度三档 / 已知例外）
        ↓ 逐条对应
apps/desktop/lib/src/theme/app_fonts.dart   （AppFonts：现有字体族 + 新增字号 static const double）
        ↓ 引用
apps/desktop/lib/**/*.dart  ← 使用点只写 AppFonts.fsNN
```

- 沿用 `AppFonts` 类（`app_fonts.dart:30-69` 当前只有 `display/displayFallback/body/bodyFallback/mono/monoFallback`，**无任何字号**），不新建 `FontSizes` 类或新文件（N4）。
- 常量一律 `static const double` ⇒ 可直接用于 `const TextStyle(...)`，也可作默认参数（`double size = AppFonts.fs12` 合法）。
- 命名采用**值派生名** `fs<值>`，小数点写 `_`（`fs10_5`）；不造语义名——语义随使用处变化，值派生名无歧义、便于巡检正则与等值断言。
- 密度轴字段（`DensityProfile.bodySize / labelSize / h2Size` 及日历字号）不迁入本表。

### 3.2 主阶梯（11 档）—— 新代码只允许取这 11 档

| token | 值 | 现值出现处（处 / 文件） | 说明 / 出处 |
|---|---|---|---|
| `AppFonts.fs10` | 10 | 15 / 8 | 小号辅助文字（含 `PriorityMarks` 默认与 1 处 helper 调用） |
| `AppFonts.fs11` | 11 | 42 / 27 | 辅助 / 微型文字主档 |
| `AppFonts.fs12` | 12 | 73 / 37 | 最高频档（`--fs-label` 12.5 邻近整数档） |
| `AppFonts.fs13` | 13 | 55 / 28 | 次高频档（正文/标签过渡） |
| `AppFonts.fs14` | 14 | 13 / 10 | 正文小档（TOKENS 正文 ≥14px 硬底线） |
| `AppFonts.fs15` | 15 | 12 / 11 | `--fs-body` 舒适档 15px |
| `AppFonts.fs16` | 16 | 7 / 6 | 正文大档 / 标题小档 |
| `AppFonts.fs18` | 18 | 2 / 2 | 标题档（`_headingFontSize` H2、`mobile_brand_head`） |
| `AppFonts.fs19` | 19 | 1 / 1 | `--fs-h2` 19px（`nav_rail.dart:594` 品牌标题） |
| `AppFonts.fs20` | 20 | 1 / 1 | PDF 导出 `pw.TextStyle`（`export_pdf.dart:76`） |
| `AppFonts.fs24` | 24 | 2 / 2 | 页头 24px（`calendar_page.dart:105`、`todo_pool_page.dart:799`） |

合计 **223 处**（直接 174 + 间接 49）。

### 3.3 在册例外档（6 档）—— 只减不增

| token | 值 | 现值出现处（处 / 文件） | 依据 |
|---|---|---|---|
| `AppFonts.fs10_5` | 10.5 | 10 / 6 | TOKENS §2.2 已知例外 `.ticks` 10.5px |
| `AppFonts.fs11_5` | 11.5 | 45 / 17 | TOKENS 已知例外 `.keybar kbd` 11.5px（含 `KeyCap.fontSize` 常量 + helper 默认/调用） |
| `AppFonts.fs12_5` | 12.5 | 52 / 23 | `--fs-label` 舒适档 / 密度舒适档 `labelSize` 12.5（含 34 处间接） |
| `AppFonts.fs14_5` | 14.5 | 1 / 1 | `.nav a` 14.5px（`_navLabelFontSize`，`nav_rail.dart:31`） |
| `AppFonts.fs15_5` | 15.5 | 1 / 1 | learning Markdown D-38-c H3 尺度（`_headingFontSize` 返回） |
| `AppFonts.fs22` | 22 | 1 / 1 | learning Markdown D-38-c H1 尺度（`_headingFontSize` 返回） |

合计 **110 处**（直接 34 + 间接 76）。例外档共 17 个令牌（11 + 6）。

### 3.4 未归类 B 类（4 处）与 E 类（1 处）

| 值 | 处数 / 文件 | 文件:行 | 现状与说明 |
|---|---|---|---|
| 9.5 | 1 / 1 | `apps/desktop/lib/src/widgets/loop_progress_ring.dart:429` | `tickStyle` 环刻度字（Mono）；无原型出处，低于 TOKENS §2.2 已登记最小例外 10.5 |
| 13.5 | 3 / 3 | `apps/desktop/lib/src/widgets/quote_banner.dart:106`、`apps/desktop/lib/src/widgets/learning/learning_study_body_markdown.dart:409`、`apps/desktop/lib/src/widgets/timeline/slot_context_menu.dart:232` | 恰等于 `DensityProfile.roomy.labelSize` 13.5，但三处均不读密度轴（分别是中文正文、Markdown 正文基样式、菜单项标签） |
| 0 | 1 / 1 | `apps/desktop/lib/src/widgets/calendar_month_view.dart:517` | `_compatText` 的 `.copyWith(fontSize: 0)` 用于隐藏文本；**不是字号档位**，不入表，登记 E 例外 |

### 3.5 例外纪律与豁免

1. 例外档只在首次建表（S1）一次性登记这 6 档，之后只减不增（N7）；新增例外必须用户签收。
2. `0` 不入表（隐藏文本技巧）。
3. `DensityProfile` 走密度轴，不登记为静态例外。
4. PDF 导出（`export_pdf.dart` 的 `pw.TextStyle`，值 12 / 15 / 20）可值等引用同一 `AppFonts` 常量（`double` 兼容），列为 A，CSV note 已标 `PDF export pw.TextStyle`。

## 4. 映射规则（使用点怎么改）

判定顺序，命中即止：

1. RHS 是 `density.*` 表达式（非字面）？→ **不动**（E 登记，已是真源；共 27 处）。
2. `fontSize: 0`？→ **不动**，登记 E 豁免（`calendar_month_view.dart:517`）。
3. 数值在主阶梯 {10, 11, 12, 13, 14, 15, 16, 18, 19, 20, 24}？→ 用 `AppFonts.fsNN`（值等）。
4. 数值在在册例外档 {10.5, 11.5, 12.5, 14.5, 15.5, 22}？→ 用 `AppFonts.fsNN` / `fsNN_NN`（值等）。
5. 都不在（9.5 / 13.5）？→ **不得就地新增常量**；走 S4 用户签收。

写法对照：

```dart
fontSize: 12                                  -> fontSize: AppFonts.fs12
double size = 12                              -> double size = AppFonts.fs12        // helper 默认参数 / const 合法
_bodyStyle(size: 11.5)                        -> _bodyStyle(size: AppFonts.fs11_5)   // helper 调用实参
static const double fontSize = 11.5;          -> static const double fontSize = AppFonts.fs11_5;  // KeyCap 保留原名别名
const double _navLabelFontSize = 14.5;        -> const double _navLabelFontSize = AppFonts.fs14_5;
labelSize ?? 12.5                             -> labelSize ?? AppFonts.fs12_5
return 22;  // _headingFontSize               -> return AppFonts.fs22;
this.size = 10  // PriorityMarks              -> this.size = AppFonts.fs10             // 值不变（Icon 与 fontSize 同受影响但值等）
```

- 每文件按现有 import 风格补 `import '.../theme/app_fonts.dart';`。
- 一行一处替换，不改同文件其他 token（间距、颜色等）。
- `KeyCap.fontSize` 保留原常量名（`key_bar.dart` 另有 3 处非字面引用），仅改其右值。

## 5. 分批收敛计划

批次序号 S1–S5；每批 ≤ 约 130 处。实现走 worker（N5），控制器亲跑门禁（N6）。
**每批通用验收命令**：

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
# 期望逐字：No issues found!

pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests 2210
# 期望 reports\task51-gate\summary.txt：
#   GATE_VERDICT=PASS  GATE_FAILURES=0  DESKTOP_TESTS=2210  DESKTOP_EXPECTED=2210
#   VIOLATIONS=0  OUT_OF_SET=0  DESKTOP_ANALYZE=VERBATIM  RUN_AT 晚于本批开工

& 'F:\soft\00selfmade\fluxlog\reports\b138\scan-fontsize-literals.ps1'
# 期望输出见各批「替换后期望计数」
```

### S1 · 立真源 + 最高频主阶梯档 12 / 13（128 处 / 48 文件）— 值等

**范围**：值 `12`（73 处 / 37 文件）与 `13`（55 处 / 28 文件）；直接 `fontSize:` 94 处 + 间接 34 处（helper 调用/默认参数）。

**做法**：

1. `app_fonts.dart` 的 `AppFonts` 内追加全部 17 个字号常量（§3.2 主阶梯 11 + §3.3 例外 6），文件头补「字号阶梯真源」注释。
2. 同步 `design-demos/TOKENS.md` §2：登记 Dart 侧令牌名与阶梯表（口径先行）。
3. 按 §4 替换值 12 / 13 的全部字面处（直接 + 间接）。

**变换规则**：仅把数字字面换为等值令牌（`12 → AppFonts.fs12`、`13 → AppFonts.fs13`）；不得顺手改任何其他值。

**替换后期望计数**（scan 输出）：

```
DIRECT_FONTSIZE_ROWS=272        # 不变（fontSize: 行数不变）
DIRECT_NONLITERAL_ROWS=153      # 59 + 94
DIRECT_LITERAL_ROWS=119         # 213 - 94
INDIRECT_LITERAL_ROWS=91        # 125 - 34
LITERAL_ROWS_TOTAL=210
A_LITERAL=205  B_LITERAL=4  E_LITERAL=1
```

### S2 · 其余主阶梯档（95 处 / 41 文件）— 值等

**范围**：值 `10`（15）、`11`（42）、`14`（13）、`15`（12）、`16`（7）、`18`（2）、`19`（1）、`20`（1）、`24`（2）；直接 80 处 + 间接 15 处（含 `_navLabelFontSize` 之外的 `_tabFontSize = 15` 常量、`PriorityMarks` 默认 10、helper 返回 18 等）。

**变换规则**：同 §4；`10→fs10`、`11→fs11`、`14→fs14`、`15→fs15`、`16→fs16`、`18→fs18`、`19→fs19`、`20→fs20`、`24→fs24`。

**替换后期望计数**：

```
DIRECT_NONLITERAL_ROWS=233      # 153 + 80
DIRECT_LITERAL_ROWS=39
INDIRECT_LITERAL_ROWS=76        # 91 - 15
LITERAL_ROWS_TOTAL=115
A_LITERAL=110  B_LITERAL=4  E_LITERAL=1
```

### S3 · 在册例外档收编（110 处 / 30 文件）— 值等

**范围**：值 `10.5`（10）、`11.5`（45）、`12.5`（52）、`14.5`（1）、`15.5`（1）、`22`（1）；直接 34 处 + 间接 76 处（helper 调用 56、helper 默认 12、fallback 4、helper 返回 2、命名常量 2）。

**做法**：换成 §3.3 具名常量，**逐字等值**；`KeyCap.fontSize` 仅改右值为 `AppFonts.fs11_5`（保留字段名）。

**替换后期望计数**：

```
DIRECT_NONLITERAL_ROWS=267      # 233 + 34
DIRECT_LITERAL_ROWS=5           # 仅剩 9.5×1、13.5×3、0×1
INDIRECT_LITERAL_ROWS=0
LITERAL_ROWS_TOTAL=5
A_LITERAL=0  B_LITERAL=4  E_LITERAL=1
```

### S4 · B 类归并/取舍（4 处 / 4 文件）— **需用户签收（会改渲染）**

**清单**：见 §3.4（`loop_progress_ring.dart:429` 9.5；`quote_banner.dart:106`、`learning_study_body_markdown.dart:409`、`slot_context_menu.dart:232` 13.5）。

**选项与建议**：

- **13.5 ×3**：推荐登记为静态例外档 `AppFonts.fs13_5`（值等零渲染变化，且与密度舒适档 `labelSize` 13.5 数值对齐；代价是例外档 6 → 7 档，只在建表期一次性登记，不违反「只减不增」）。备选：按用途归并——正文两处（`quote_banner` / `learning_study_body_markdown`）→ `fs14`（满足 TOKENS 正文 ≥14px 硬底线）、菜单项 `slot_context_menu` → `fs13`；会改渲染，需目检。
- **9.5 ×1**：推荐归并到 `AppFonts.fs10`（主阶梯最小档，仅 +0.5px；TOKENS §2.2 已登记最小例外为 `.ticks` 10.5，9.5 低于该线）。备选：登记 `fs9_5` 保值等。

**纪律**：签收前本批不开工；签收后只改这 4 处。
**替换后期望计数**（按推荐方案：13.5 入例外、9.5 归并 fs10）：`LITERAL_ROWS_TOTAL=1`、`A_LITERAL=0`、`B_LITERAL=0`、`E_LITERAL=1`（仅 `fontSize: 0`）。

### S5 · 冻结与巡检（新增测试）

1. **阶梯冻结测试**：新增 `apps/desktop/test/b138_fonts_tokens_test.dart`，断言主阶梯 11 + 例外档全部常量值（§3.2/§3.3），防止真源被静默改动；断言 `0` 不入表（无对应 token）。
2. **裸字面量巡检**：把 `reports/b138/scan-fontsize-literals.ps1` 固化为门禁旁挂巡检（目标：`LITERAL_ROWS_TOTAL=1`，仅剩豁免的 `fontSize: 0`；若 S4 另有签收结论按结论调整）。
3. **门禁期望上调**：新增 K 个 `test()` 后，桌面测试数由 2210 变为 `2210+K`，S5 及之后每批以 `-ExpectDesktopTests 2210+K` 为准（`summary.txt` 的 `DESKTOP_TESTS` 与 `DESKTOP_EXPECTED` 必须相等）。

## 6. 批次一览

| 批 | 范围 | 处数 | 文件数 | 直接/间接 | 性质 | 需用户签收 | 替换后 `LITERAL_ROWS_TOTAL` |
|---|---|---|---:|---|---|---|---:|
| S1 | 立真源 + 值 12 / 13 | 128 | 48 | 94 / 34 | 值等 | 否 | 210 |
| S2 | 其余主阶梯 10/11/14/15/16/18/19/20/24 | 95 | 41 | 80 / 15 | 值等 | 否 | 115 |
| S3 | 例外档 10.5/11.5/12.5/14.5/15.5/22 | 110 | 30 | 34 / 76 | 值等 | 否（首次登记） | 5 |
| S4 | B 类 9.5 / 13.5 | 4 | 4 | 4 / 0 | 归并/取舍 | **是** | 1 |
| S5 | 冻结测试 + 巡检 | — | — | — | 新增测试 | 否 | 1 |

> 文件数按各值并集计，批次之间会重叠（同一文件可出现在多批）；不要跨批相加当唯一文件数。唯一文件数：字面 64、直接 `fontSize:` 65。

## 7. 验证方式

1. **静态分析**：`flutter analyze` 期望逐字 `No issues found!`（门禁内 `DESKTOP_ANALYZE=VERBATIM`）。
2. **逐行值等价校验**：每个改动 `git diff -- apps/desktop/lib` 逐 hunk 核对——被删数字字面必须等于新令牌的值（按 §3.2 / §3.3 表）；同一行不得出现未声明的其它 token/值变化；每批结束跑 scan 脚本比对 §5 预期计数；禁止「顺手」归并数值。S5 冻结测试再以断言锁死令牌值。
3. **最小测试集**（实现后先跑，再跑门禁）：
   - 主题 / 字号相关 12 个文件 + S5 新增文件：
     `flutter test test/font_bundle_test.dart test/app_theme_test.dart test/density_profile_test.dart test/b136_visual_tokens_test.dart test/b135_w2_tokens_test.dart test/theme_tokens_test.dart test/theme_tokens_dark_test.dart test/b14_theme_test.dart test/b19_period_font_test.dart test/b50_theme_completeness_test.dart test/b98_theme_tokens_test.dart test/dark_theme_widget_test.dart --reporter compact`
   - 全量 desktop 测试数以门禁 `-ExpectDesktopTests` 为唯一判据；跑全量前若遇 `test_cache` 冲突，按 AGENTS §5 先把 `apps\desktop\build\test_cache\build` 改名挪走（门禁脚本自带 CACHE_TRIM）。
4. **门禁（N6）**：每批控制器亲跑 `pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests 2210`（S5 后为 `2210+K`），读 `reports\task51-gate\summary.txt`，期望 `GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`VIOLATIONS=0`、`OUT_OF_SET=0`，且 `RUN_AT` 晚于开工时间。
5. **装置自查**：任何新增/修改 `.ps1` 必须是纯 ASCII + CRLF + 无 BOM（`NONASCII=0`、`CRLF>0`、`BARE_LF=0`、首 3 字节非 `EF BB BF`）；本扫描脚本实测通过。

## 8. 风险与未定项

| 项 | 风险 / 未定内容 | 处置建议 |
|---|---|---|
| Theme 默认字号 | `app_theme.dart` 的 `_textTheme` 全走 `density.*` 无字面量；但 `display*/headline*/titleMedium` 等继承 Material 原值（TOKENS §8.6.2：15 role 中 7 个继承原值）。使用点 `Theme.of(context).textTheme.*` 的隐式字号不在 338 处盘点内 | 本棒只收编显式字面量；Theme 角色钉死另立事项（先盘点消费点，避免改渲染） |
| 第三方 / PDF 自绘文字 | `export_pdf.dart` 的 `pw.TextStyle(fontSize: 20/15/12)` 属 PDF 管线；其他包内自绘文字字号无法静态扫描 | PDF 3 处按 A 值等引用 token；包内文字另册，不纳入本轮 |
| `textScaler` 动态缩放 | `MediaQuery.textScaler` 等运行时缩放与静态 px 令牌正交；`fontSize: 0` 用于隐藏文本，不能替换或要求 >0 | 保持不动，`fontSize: 0` 登记 E；冻结测试不得全局断言 `fontSize > 0` |
| 密度轴边界 | `DensityProfile.bodySize/labelSize/h2Size`（14/15/16.5、12/12.5/13.5、17/19/21）及日历 6 字段（`density.*` 27 处 / 4 文件）已有三档；静态 13.5 恰等 roomy `labelSize` | 静态轴与密度轴不耦合（同 B137 §3.3）；S4 签收 13.5 处理 |
| B137 S4 未签收边界 | B137 密度轴对齐（5 行 / 4 文件）尚未签收；B137 §8 约定 B138 在其 S1–S3 后顺延，两轴同时改同一批文件会冲突 | B138 按 B137 §8 顺延；与 spacing 收编串行，不并行改同一文件 |
| `KeyCap.fontSize` 等别名 | `KeyCap.fontSize` 被 `key_bar.dart` 其它处引用（3 处非字面）；若删别名需改调用点 | S3 只改右值（`= AppFonts.fs11_5`），保留 `KeyCap.fontSize` 名称与引用 |
| `PriorityMarks.size = 10` | 同一参数同时喂 Icon size 与 `fontSize`（`priority_marks.dart:227`） | S2 值等替换（10 → fs10），只改默认值，不改 Icon 逻辑 |
| 工作树含未提交改动 | 扫描快照包含其他 worker 正在改的 spacing 相关 Dart 文件；B138 后续开工时计数可能小幅变动 | 每批开工前重跑 scan 取当时基线，不照抄本文件数字（本文件数字为 HEAD `bda9995` 快照） |
| 例外档 13.5 若登记 | 例外档 6 → 7 档，N7 只允许建表期一次登记 | 需用户签收 S4 结论后在建表批一次性决定 |

## 9. 证据路径

| 文件 | 内容 |
|---|---|
| `reports/b138/scan-fontsize-literals.ps1` | 扫描装置（纯 ASCII + CRLF + 无 BOM；实跑复核命令见 §2） |
| `reports/b138/fontsize-rows.csv` | 逐行清单 397 行（列 `path,line,value,class,note`；UTF-8 无 BOM） |
| `reports/b138/fontsize-classified.txt` | 分类汇总、值分布、按文件明细（UTF-8 无 BOM） |
| `docs/b138-font-scale-plan.md` | 本文件（口径与批次计划） |
| `apps/desktop/lib/src/theme/app_fonts.dart` | 现有 `AppFonts`（仅字体族；字号令牌 S1 追加于此） |
| `apps/desktop/lib/src/theme/density_profile.dart` | 密度轴字号字段（不迁入静态阶梯） |
| `apps/desktop/lib/src/theme/app_theme.dart` | `_textTheme` 全走 density（无字面量） |
| `design-demos/TOKENS.md` §2 | 字号设计口径（`--fs-*`、密度三档、已知例外、正文 ≥14 硬底线） |
| `docs/b137-spacing-plan.md` | B137 模板（N1–N7 编号、§8 与 B138 关系） |
| `reports/task51-gate/summary.txt` | 门禁真值（最近快照 `DESKTOP_TESTS=2210`） |
