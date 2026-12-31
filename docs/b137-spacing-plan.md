# B137 间距 token 真源与分批收敛计划

> **本文件是 B137 的口径与批次计划**。盘点数据见 `docs/b137-spacing-inventory.md`。
> 落地真源：`apps/desktop/lib/src/theme/spacing_tokens.dart`（常量）+
> `design-demos/TOKENS.md` §3（口径）。
> 派工依据：`docs/handoff-b136-w-20261231.md` §6（B137）。

## 1. 目标与不变式

**目标**：让「间距」在全项目只有一个出处——口径在 `design-demos/TOKENS.md` §3，常量在
`apps/desktop/lib/src/theme/spacing_tokens.dart`，使用点只引用常量、不写裸数字。

**本棒（B137）只做三件事**：① 盘点（已完成，见盘点表）；② 立真源（新建常量文件 + 同步口径）；
③ 给分批收敛计划。**本棒不替换任何字面量**。

### 1.1 铁律（每一批都必须守住）

| 编号 | 不变式 | 依据 |
|---|---|---|
| N1 | **不改任何渲染值**：S1–S3 全部是「逐字等值替换」，替换前后数值必须相等 | 用户当轮未授权任何观感变更 |
| N2 | **不删文件** | R4 |
| N3 | **不做 git 写**（不 add / commit / push / tag），需当轮明确授权 | R3 / R9 |
| N4 | **不新增第二个真源**：`AppTokens` / `ThemeTokens` / `MotionTokens` / `DensityProfile` 一个都不改、不新增同类文件 | `app_tokens.dart` 文件头口径 + R1 |
| N5 | **改 `apps\` / `packages\` 必须经 worker 子会话**，控制器只写台账与权威文档 | R1 |
| N6 | **每批亲跑全量门禁**并以 `reports\task51-gate\summary.txt` 的 `RUN_AT` 复核 | R2 + 用户偏好 |
| N7 | **例外档只减不增**：新增例外必须走用户签收 | §3.4 |

## 2. 真源链路

```
design-demos/TOKENS.md §3          ← 口径真源（人读；改 Dart 前必须先改它）
        ↓ 逐条对应
apps/desktop/lib/src/theme/spacing_tokens.dart
        ↓ 引用
apps/desktop/lib/**/*.dart          ← 使用点只写 SpacingTokens.xxx
```

- 本类是**静态间距轴**；密度轴是另一条独立轴（§3.3）。
- 常量一律 `static const double` ⇒ 在 `const` 构造上下文里可直接用，不破坏现有 `const EdgeInsets(...)` 写法。

## 3. 阶梯口径

### 3.1 主阶梯（4px 栅格）—— 新代码只允许取这 6 档

| token | 值 | 含义 / 允许范围 |
|---|---|---|
| `SpacingTokens.xs` | 4 | 最小档：元素内贴边、发丝级间隔 |
| `SpacingTokens.sm` | 8 | 紧凑间隔（同组元素之间），默认档 |
| `SpacingTokens.md` | 12 | 卡片之间呼吸（对齐既有 `--gap-card` 12px） |
| `SpacingTokens.lg` | 16 | 区块内边距量级 |
| `SpacingTokens.xl` | 24 | 大块留白 |
| `SpacingTokens.xxl` | 32 | 账页横线一格（32px 一格，见口径文档 §3） |

### 3.2 在册例外档（off-ladder）—— 只减不增

| token | 值 | 现存出现处 | 处置批次 |
|---|---|---|---|
| `SpacingTokens.hairline` | 1 | 10 | S2 |
| `SpacingTokens.micro` | 2 | 45 | S2 |
| `SpacingTokens.microTight` | 3 | 13 | S2 |
| `SpacingTokens.microFine` | 5 | 3 | S2 |
| `SpacingTokens.fine` | 6 | 76 | S3 |
| `SpacingTokens.fineTight` | 7 | 8 | S3 |
| `SpacingTokens.fineWide` | 9 | 4 | S3 |
| `SpacingTokens.snug` | 10 | 57 | S3 |
| `SpacingTokens.snugTight` | 11 | 2 | S3 |
| `SpacingTokens.snugFine` | 13 | 2 | S3 |
| `SpacingTokens.snugWide` | 14 | 10 | S3 |
| `SpacingTokens.loose` | 18 | 11 | S3 |
| `SpacingTokens.looseWide` | 20 | 6 | S3 |
| `SpacingTokens.wide` | 26 | 4 | S3 |
| `SpacingTokens.wider` | 30 | 1 | S3 |
| `SpacingTokens.widest` | 36 | 1 | S3 |

> 「出现处」= 该值在 A 类里的**值出现处**次数（口径全文见盘点表 §4.3）。
> 6 / 7 两个档有原型出处（`.chips gap:6px` / `.card gap:7px`），其余为既有实现累积值。
> 命名采用「族名 + 序位」：**不臆造语义名**，语义由使用处决定；档位之间的粗细关系在常量注释里说明。

> **归并优先级（参考，不是批次定义）**：与最近主阶梯档相差 ≤1 的例外档为 `3 / 5 / 7 / 9 / 11 / 13`（其中 `7` 有原型强约束）；相差 ≥2 的为 `1 / 2 / 6 / 10 / 14 / 18 / 20 / 26 / 30 / 36`。
> 「就近归并到主阶梯」（3→4、9→8 …）**会改动渲染值**，须用户签收，**不在 S2/S3 范围内**——批次归属只看「处置批次」列。

### 3.3 两条轴不耦合

| 轴 | 载体 | 取值 | 是否随密度变 |
|---|---|---|---|
| **静态间距轴** | `SpacingTokens` | §3.1 + §3.2 | 否 |
| **密度轴** | `DensityProfile.padH` / `padV` / `gapSec` | 11/14/18、9/12/16、16/22/28 | 是 |

耦合会改渲染值（N1），故**本棒不耦合**；密度轴的归位另立 S4（需签收，见 §5）。

### 3.4 例外纪律

1. 例外档**只减不增**：每收编一批，允许的例外档数量应当单调不增；新增例外必须走用户签收（N7）。
2. `0` **不入表**：表示「无间距」，用 `EdgeInsets.zero` / `SizedBox.shrink()`。
3. `22` **不入表**：属密度轴（`DensityProfile.gapSec`），不是静态例外档。
4. **豁免名单**：确属「边框 / 偏移 / 画布定位」而非间距的字面量，允许保留裸数字，但必须逐条登记到 `design-demos/TOKENS.md` §3.4 豁免表并写明理由。豁免是**有据可查的例外**，不是漏网的字面量。

## 4. 映射规则（使用点怎么改）

判定顺序，命中即止：

1. 数值落在密度轴取值集合（11/14/18、9/12/16、16/22/28）？→ **走密度轴**（S4，需签收；本棒不处理）。
2. 数值为 `0`？→ 用 `EdgeInsets.zero` / `SizedBox.shrink()`，不设 token。
3. 数值在主阶梯 {4, 8, 12, 16, 24, 32}？→ 用对应 `xs/sm/md/lg/xl/xxl`。
4. 数值在在册例外档？→ 用对应具名常量（值等）。
5. 都不在？→ **不得就地新增常量**。逐处判别：属间距 → 走用户签收新增例外档；属非间距（边框 / 偏移 / 画布定位）→ 登记进 §3.4 豁免名单。

写法对照：

```dart
EdgeInsets.all(12)                                  ->  EdgeInsets.all(SpacingTokens.md)
EdgeInsets.symmetric(horizontal: 12, vertical: 6)   ->  EdgeInsets.symmetric(horizontal: SpacingTokens.md, vertical: SpacingTokens.fine)
Column(spacing: 8)                                  ->  Column(spacing: SpacingTokens.sm)
Wrap(runSpacing: 10)                                ->  Wrap(runSpacing: SpacingTokens.snug)
```

> 注意 `EdgeInsets.symmetric(horizontal: 12, vertical: 8)` 这种「两值不同」的写法：两个值**分别**走判定顺序，**不得**因为一个在阶梯上就整行归入主阶梯（盘点表已按「整行全在阶梯」统计）。

## 5. 分批收敛计划

批次序号 S1–S6。**棒次编号（B138 已被字号阶梯预定）由控制器在开工时确认**；本表只定范围与判据。

### S1 · 主阶梯值等收编（270 行 / 77 文件）

值全部落在 4/8/12/16/24/32 的行。拆三子批以控制单批 diff：

| 子批 | 范围 | 行数 | 文件数 |
|---|---|---|---|
| S1a | `spacing:` / `runSpacing:` / `mainAxisSpacing:` / `crossAxisSpacing:` | 118 | ~58 |
| S1b | `EdgeInsets.all` + `EdgeInsets.symmetric` | 79 | 33 |
| S1c | `EdgeInsets.only` + `EdgeInsets.fromLTRB` | 73 | ~40 |

**判据**：逐处替换前后数值相等（值等，N1）；`flutter analyze` 逐字 `No issues found!`；
desktop 全量测试数与改前**精确等值**（本棒基线 **2201**）；全量门禁 `GATE_VERDICT=PASS` 且 `GATE_FAILURES=0`。

### S2 · 发丝微调归类（68 行 / 45 文件）

值集合 {0, 1, 2, 3, 5}。

**做法**：`0` → `EdgeInsets.zero`；`1/2/3/5` 逐处判别「间距」还是「边框 / 偏移微调」。
确属非间距的**不换 token**，登记进 `design-demos/TOKENS.md` §3.4 豁免名单并写明理由。

**判据**：值集合 {0,1,2,3,5} 涉及的 **68 行全部有明确归类结论**（转为 token 或列入豁免名单），豁免名单逐条写明理由；A 类裸字面量行数下降 ≥ 25；门禁同 S1。

> 「就近归并到主阶梯」（如 3→4、5→4、9→8）会**改动渲染值**，不在 S2 范围内；该动作需要用户签收，归入 §5 的**归并优先级**参考（见 §3.2 注）。

### S3 · 例外档收编（值等，约 155 行）

| 组 | 值 | 行数 | 文件数 |
|---|---|---|---|
| G2 | 6 / 7 | 80 | 46 |
| G3 | 9 / 10 / 11 / 13 | 52 | 30 |
| G4 | 14 / 18 / 20 | 22 | 18 |
| G5 | 26 / 30 / 36（22 除外，走 S4） | 5 | 4 |

**做法**：换成 §3.2 的具名常量，**逐字等值**。

**判据**：所有替换为等值；例外档集合**不新增**（保持 16 档不变），且每档的引用处数 ≥ 盘点时的出现处数（证明是逐字等值收编，既没漏改也没改值）；门禁同 S1。

> S2 + S3 的行数按组计数会重复（同一行可能同时含发丝值与紧凑值），故合计大于 A 类行数 473 的一部分。

### S4 · 密度轴对齐（5 行 / 4 文件）—— **需用户签收**

把等于 `DensityProfile.padH/padV/gapSec` 的硬编码改为读密度轴。

**这是行为变更**：当前写死的值等于舒适档，改成读密度轴后，**紧凑档 / 宽松档下的渲染会变**（N1 被打破）。
⇒ 本棒不做；需用户明确签收后才开批。

### S5 · B 类尺寸轴（604 行 / 102 文件）—— 需人工判别

| 子批 | 范围 | 行数 | 文件数 |
|---|---|---|---|
| S5a | `SizedBox(height ≤ 48)`（spacer 候选） | 479 | 92 |
| S5b | `SizedBox(width)` + `SizedBox(height > 48)`（控件尺寸） | 125 | 53 |

**做法**：S5a 逐处判别「间隔」还是「控件」，确认是间隔的收编到主阶梯或例外档；S5b **不收编**，
登记为尺寸轴留案，与 B138（字号阶梯真源）相邻处理。

**判据**：每处 spacer 有明确归类结论；控件尺寸留案清单写入 `design-demos/TOKENS.md` §3.4。

### S6 · 冻结与巡检

1. **阶梯冻结测试**：新增 `apps/desktop/test/b137_spacing_tokens_test.dart`，断言 §3.1 + §3.2 全部 22 个常量的值，防止真源被静默改动。
2. **裸字面量巡检**：把 `reports/b137/scan-spacing-literals.ps1` 固化为门禁旁挂巡检（目标：A 类裸字面量 = 0，或仅剩豁免名单内的命中）。
3. 冻结测试会**增加** desktop 测试数，S6 起门禁期望值相应上调（等值比较仍按新基线）。

## 6. 批次一览

| 批 | 范围 | 行数 | 文件数 | 性质 | 需用户签收 | 建议棒次 |
|---|---|---|---|---|---|---|
| S1a | spacing / runSpacing / 栅格间距 | 118 | ~58 | 值等 | 否 | B138 之后顺延 |
| S1b | `EdgeInsets.all` / `symmetric` | 79 | 33 | 值等 | 否 | 同上 |
| S1c | `EdgeInsets.only` / `fromLTRB` | 73 | ~40 | 值等 | 否 | 同上 |
| S2 | 发丝档 0/1/2/3/5 | 68 | 45 | 值等 + 豁免判定 | 否 | 同上 |
| S3 | 例外档 6…36 | ~155 | ~70 | 值等 | 仅新增例外时 | 同上 |
| S4 | 密度轴 | 5 | 4 | **行为变化** | **是** | 待签收 |
| S5 | B 类 `SizedBox` | 604 | 102 | 需人工判别 | 否 | 同上 |
| S6 | 冻结测试 + 巡检 | — | — | 新增测试 | 否 | 同上 |

## 7. 风险与回滚

| 风险 | 影响 | 处置 |
|---|---|---|
| 值等替换写错数值 | 渲染漂移 | 每批**逐处核对替换前后数值相等**；测试数 + analyze 不足以发现此类漂移，必须人工/脚本核对 |
| 误把控件尺寸当间距收编 | 版面走样 | S1–S3 只碰 A 类（语义明确的间距参数），B 类留到 S5 人工判别 |
| 密度轴耦合 | 三档密度渲染全变 | S4 单独立批，先签收 |
| 双真源漂移 | 口径与代码不一致 | 改 Dart 前先改 `design-demos/TOKENS.md` §3；S6 冻结测试锁常量值 |
| 单批 diff 过大、审不动 | 质量下滑 | S1 拆三子批，每批 ≤ 120 行 |
| 回滚 | — | 每批独立提交边界（需 git 授权）；未授权前改动只在工作树，可整批丢弃重做 |

## 8. 与 B138（字号阶梯真源）的关系

B137 与 B138 是**两条正交轴**：B137 = 间距轴（`SpacingTokens`），B138 = 字号轴（`AppFonts` 体系）。
两者互不改对方的既有 token；B138 的收敛面约 230+ 处 / 58 文件，规模约为 B137 的两倍，
建议在 B137 的 S1–S3 收完后再开 B138，避免两批同时改同一批文件。

## 9. 证据路径

| 文件 | 内容 |
|---|---|
| `docs/b137-spacing-inventory.md` | 本棒盘点表（实测数据） |
| `apps/desktop/lib/src/theme/spacing_tokens.dart` | 间距 token 真源（常量） |
| `design-demos/TOKENS.md` §3 | 间距口径真源 |
| `reports/b137/` | 扫描装置与逐行明细（见盘点表 §8） |
| `reports/task51-gate/summary.txt` | 全量门禁真值 |
