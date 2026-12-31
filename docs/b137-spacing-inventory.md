# B137 间距字面量盘点表

> **本文件是 B137 的实测盘点记录**——所有数字来自磁盘扫描，不凭记忆。
> 阶梯口径与分批计划见 `docs/b137-spacing-plan.md`；
> 落地真源见 `apps/desktop/lib/src/theme/spacing_tokens.dart` + `design-demos/TOKENS.md` §3。
> 派工依据：`docs/handoff-b136-w-20261231.md` §6（B137：间距字面量收敛，须先立间距 token 真源再逐点替换）。

## 1. 盘点范围与口径

- **扫描面**：`apps/desktop/lib`（递归全部 `.dart` 文件，共 **197** 个）。
- **扫描装置**：`reports/b137/scan-spacing-literals.ps1`（纯 ASCII / CRLF / 无 BOM），可重复执行。
- **统计单位**：**行**（同一行内多次命中只记一行）；另有「值出现处」口径时单独标注。
- **排除规则**：注释行与块注释行不计；行尾 `//` 之后的内容不计；`gap:8px` 这类原型 CSS 记法不计（原型值只作口径参照，见 `design-demos/TOKENS.md` §3「派生间距（实测）」）。

### 1.1 两类口径

| 类别 | 定义 | 判定理由 |
|---|---|---|
| **A 类 · 明确间距语义** | `EdgeInsets.all` / `symmetric` / `only` / `fromLTRB` 的数值参数；`spacing:` / `runSpacing:` / `mainAxisSpacing:` / `crossAxisSpacing:` / `gap:` 的数值 | 这些参数的语义就是「元素之间的间隔」，落在**间距轴**上 |
| **B 类 · 尺寸候选** | `SizedBox(width: n)` / `SizedBox(height: n)` 的数值 | 同一写法既可能是「间隔」（spacer），也可能是「控件尺寸」（图标、按钮、输入框、画布格），必须逐处人工判别，**不与 A 类混同批次** |

> B 类不进本棒收敛范围：它与「字号阶梯」（B138）同属**尺寸轴**，混进来会让间距真源失焦。

## 2. 总览

| 指标 | 数值 | 证据 |
|---|---|---|
| 扫描文件数 | **197** | `spacing-summary.txt` |
| 命中行合计 | **1077** | 同上 |
| **A 类 · 明确间距语义** | **473 行 / 102 文件** | 同上 |
| └ `EdgeInsets` 合计 | 313 行（`all` 35 + `symmetric` 141 + `only` 96 + `fromLTRB` 41） | 同上 |
| └ 其中**首参直接是数字** | **74 行 / 45 文件** | `A_EDGEINSTS_NUMERIC_FIRST` |
| **B 类 · 尺寸候选** | **604 行 / 102 文件** | 同上 |
| └ `SizedBox(height ≤ 48)`（spacer 候选） | 479 行 / 92 文件 | `BSP_ROWS` |
| └ `SizedBox(width)` | 124 行 / 52 文件 | `BY_KIND` |
| └ `SizedBox(height > 48)` | 1 行 / 1 文件 | 同上 |

## 3. A 类 · 按形态分布

| 形态 | 行数 | 文件数 | 主阶梯值行 | 偏离值行 |
|---|---|---|---|---|
| `EdgeInsets.symmetric` | 141 | 66 | 54 | 87 |
| `EdgeInsets.only` | 96 | 51 | 49 | 47 |
| `spacing:` | 80 | 42 | 57 | 23 |
| `runSpacing:` | 78 | 41 | 59 | 19 |
| `EdgeInsets.fromLTRB` | 41 | 31 | 24 | 17 |
| `EdgeInsets.all` | 35 | 23 | 25 | 10 |
| `mainAxisSpacing:` | 1 | 1 | 1 | 0 |
| `crossAxisSpacing:` | 1 | 1 | 1 | 0 |
| **合计** | **473** | **102（去重）** | **270** | **203** |

「主阶梯值 / 偏离值」的判定：**该行出现的每一个数值都落在 4/8/12/16/24/32 内**才算主阶梯行；只要有一个数值偏离就算偏离行。
- 主阶梯行 **270 行 / 77 文件**
- 偏离行 **203 行 / 76 文件**
- 文件维度：**26** 个文件的 A 类行**全部**在主阶梯上、**51** 个混合、**25** 个全部偏离。

## 4. A 类 · 按值分布

### 4.1 直方图（按**值出现处**，共 692 次 / 473 行）

| 值 | 出现处 | 值 | 出现处 | 值 | 出现处 | 值 | 出现处 |
|---|---|---|---|---|---|---|---|
| 0 | 8 | 1 | 10 | 2 | 45 | 3 | 13 |
| 4 | 86 | 5 | 3 | 6 | 76 | 7 | 8 |
| 8 | **159** | 9 | 4 | 10 | 57 | 11 | 2 |
| 12 | 59 | 13 | 2 | 14 | 10 | 16 | 88 |
| 18 | 11 | 20 | 6 | 22 | 1 | 24 | 36 |
| 26 | 4 | 30 | 1 | 32 | 2 | 36 | 1 |

### 4.2 主档 vs 偏离

| 桶 | 值出现处 | 占比 |
|---|---|---|
| **主阶梯**（4 / 8 / 12 / 16 / 24 / 32） | **430** | 62.1% |
| 偏离主阶梯 | 262 | 37.9% |
| 合计 | 692 | 100% |

> 行维度同样倾向主阶梯：270/473 行（57.1%）**整行**都在主阶梯上。

### 4.3 偏离值明细（值 | 值出现处 | 涉及文件数 | 性质初判）

| 值 | 出现处 | 文件数 | 性质初判 | 处置批次 |
|---|---|---|---|---|
| 0 | 8 | 5 | 无间距 | 不入 token（用 `EdgeInsets.zero`） |
| 1 | 10 | 8 | 发丝微调（边框 / 贴边偏移） | S2 |
| 2 | 45 | 31 | 贴边微调 | S2 |
| 3 | 13 | 13 | 发丝微调 | S2 |
| 5 | 3 | 3 | 微调 | S2 |
| 6 | 76 | 43 | 紧凑档（原型 `.chips gap:6px`） | S3 |
| 7 | 8 | 6 | 紧凑档（原型 `.card gap:7px`） | S3 |
| 9 | 4 | 4 | 紧凑档 | S3 |
| 10 | 57 | 28 | 紧凑档（第二大高频偏离值） | S3 |
| 11 | 2 | 2 | 低频 | S3 |
| 13 | 2 | 1 | 低频 | S3 |
| 14 | 10 | 7 | 紧凑档 | S3 |
| 18 | 11 | 9 | 宽松档 | S3 |
| 20 | 6 | 3 | 宽松档 | S3 |
| 22 | 1 | 1 | **密度轴值**（`DensityProfile.gapSec`） | S4 |
| 26 | 4 | 2 | 宽松档 | S3 |
| 30 | 1 | 1 | 低频 | S3 |
| 36 | 1 | 1 | 低频 | S3 |

## 5. A 类 · 按文件分布

A 类行数最多的文件（前 13 名；完整 102 文件清单见 `reports/b137/spacing-classified.txt`）：

| 文件 | A 类行 | 主阶梯行 | 偏离行 |
|---|---|---|---|
| `apps/desktop/lib/src/pages/sync_page.dart` | 24 | 23 | 1 |
| `apps/desktop/lib/src/widgets/habit_quick_dialog.dart` | 19 | 11 | 8 |
| `apps/desktop/lib/src/pages/settings_page.dart` | 19 | 16 | 3 |
| `apps/desktop/lib/src/pages/habit_manager_page.dart` | 13 | 7 | 6 |
| `apps/desktop/lib/src/pages/todo_pool_page.dart` | 12 | 6 | 6 |
| `apps/desktop/lib/src/pages/today_page.dart` | 12 | 6 | 6 |
| `apps/desktop/lib/src/mobile/mobile_learning_tab.dart` | 12 | 11 | 1 |
| `apps/desktop/lib/src/widgets/quick_todo_dialog.dart` | 10 | 4 | 6 |
| `apps/desktop/lib/src/widgets/global_search_dialog.dart` | 10 | 7 | 3 |
| `apps/desktop/lib/src/pages/projects_page.dart` | 10 | 6 | 4 |
| `apps/desktop/lib/src/mobile/mobile_learning_reader.dart` | 10 | 10 | 0 |
| `apps/desktop/lib/src/widgets/mood_section.dart` | 9 | 6 | 3 |
| `apps/desktop/lib/src/widgets/goal_brand_panel.dart` | 9 | 4 | 5 |

> 单文件最高 24 处 ⇒ 单批收敛必须**按形态分批 + 控制单批文件数**，不能一次全量替换。

## 6. B 类 · 尺寸候选概况

- **604 行 / 102 文件**，与 A 类文件面几乎重合（同一批文件往往同时有间距与尺寸字面量）。
- 拆分：`SizedBox(width:)` 124 行 / 52 文件；`SizedBox(height:)` 125 行，其中 **479 行高度 ≤ 48**（spacer 候选）/ 92 文件，仅 1 行高度 > 48。
- **本棒不收编 B 类**。理由：
  1. `SizedBox(width/height)` 的语义是「占位尺寸」，里面混了控件尺寸（图标 16/20/24、按钮高 29/30、输入框高）与间隔（spacer）两类，**同一个数值在不同处语义不同**，不能一刀切换 token；
  2. 控件尺寸与「字号阶梯」（B138）同轴，先把字号真源立起来再统一处理尺寸轴，顺序更省事；
  3. spacer 高度虽然最像间距（479 行 / 92 文件），但它与 `EdgeInsets` 不是同一套语义，收编时需要先判定「这个 SizedBox 是间隔还是控件」。

⇒ B 类留作 **S5 批**（人工判别后拆成「spacer 收编」与「控件尺寸留案」两路）。

## 7. 已知口径例外（不进静态阶梯）

| 例外 | 理由 | 归属 |
|---|---|---|
| `0` | 表示「无间距」，Flutter 有 `EdgeInsets.zero` | 不需要 token |
| `22` | 等于 `DensityProfile.gapSec` 的舒适档值，属**密度轴** | 读 `DensityProfile`，不设静态 token |
| `DensityProfile.padH` 11/14/18、`padV` 9/12/16、`gapSec` 16/22/28 | 随密度档变化，与静态阶梯耦合会改渲染值 | 密度轴，独立 |
| `AppTokens.gapCard` 12 / `gapSec` 22 / `tlGap` 12 | 既有语义化 token | **一个都不动**，静态阶梯是新增轴 |

## 8. 证据路径

| 文件 | 内容 |
|---|---|
| `reports/b137/scan-spacing-literals.ps1` | 扫描装置（可重跑） |
| `reports/b137/spacing-rows.csv` | 逐行明细 1077 行（类别 / 形态 / 值 / 文件 / 行号 / 源码） |
| `reports/b137/spacing-summary.txt` | 汇总数字 |
| `reports/b137/spacing-values.txt` | 值直方图（值出现处） |
| `reports/b137/spacing-value-files.txt` | 值 × 文件数 |
| `reports/b137/spacing-by-file.txt` | 逐文件计数（102 文件） |
| `reports/b137/spacing-classified.txt` | 主阶梯 / 偏离拆分 + 逐文件计数（完整 102 行） |
