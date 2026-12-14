# B82-W1 派工书 · GitHub README 品牌全量改名 + 标题海报换图

> **合同性质**：本文件是本棒**唯一实现契约**。与 `docs\b81-webdav-decisions.md` 冲突时以本文件为准；与用户当轮原话冲突时以**用户当轮原话**为准。
> **上游真源（必读）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 **R4（不删文件 / 只可改名归档）**、**R9（对外可见文本一律英文）**、**R1（写集纪律）**
> 2. 用户 2026-12-12 当轮原话：「Github readme文档中，旧的产品名 actlog，请进行全量检查，都修改为 FluxLog。readme文档标题上的海报图，替换为附图」
> 3. `F:\soft\00selfmade\fluxlog\docs\b65-site-rename-report.md`（B65 已把 GitHub 仓库改名为 `kizemo/fluxlog`，URL 基址以它为准）

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B82 · README 品牌批**（与 B81 WebDAV 并行，写集不重叠） |
| 写集（唯一拥有者） | `README.md`；`README.zh-CN.md`；`docs\assets\fluxlog-hero.png`（新增）；`docs\assets\fluxlog-hero-zh.jpg`（由 `actlog-hero-zh.jpg` 改名）；`docs\assets\fluxlog-hero-legacy-20261212.png`（由 `actlog-hero.png` 改名归档） |
| 明确**不写** | `apps\**`、`packages\**`、`tools\**`、`reports\**`、`AGENTS.md`、任何门禁脚本 |

## 1. 目标

GitHub 仓库首页（`README.md` = 英文默认页，`README.zh-CN.md` = 中文页）**不再以旧产品名 actlog 对外**，并把标题海报换成用户 2026-12-12 提供的**附图**。

## 2. 逐条交付要求

### 2.1 海报换图（用户当轮原话，最高优先）

1. 把用户本轮提供的附图**原样**落盘为 `docs\assets\fluxlog-hero.png`
   （源文件路径：`D:\Users\Duanyi\.minimax\v2\assets\2026\12\12\08-57-01-964-asset_20261212-085701-964_48d8bca6b203_d96455b2-image.png`，1318×736 PNG）。
   - **落地后必须回读核对**：字节数、SHA256、像素尺寸、PNG 魔数（`89 50 4E 47`），并在报告里写出来。
2. `README.md` 第 3 行海报引用改为 `docs/assets/fluxlog-hero.png`；alt 文本改为 **FluxLog** 描述（例如 `FluxLog hero poster - Log the Action. Compound the Growth. Time Grid, Learning Vault, 8D Mindset, Unified Review`）。
3. `README.zh-CN.md` 的中文海报**保留原字节**（中文界面截图 + 中文 alt 文本），仅把文件名改为 `docs/assets/fluxlog-hero-zh.jpg`，引用同步更新；中文 alt 文本里的旧品牌字样按 §2.2 处理。
   > 附图是英文版海报；中文页继续用中文海报（附图本身无法承载中文排版）。**若你认为应把附图同时用在中文页，先在报告里说明理由，由控制器裁决，不得擅自替换中文页海报。**

### 2.2 旧产品名全量检查（`actlog` / `Actlog` / `ACTLOG`）

对 `README.md` 与 `README.zh-CN.md` **逐处**过一遍，按下表口径处理，**并在报告里逐条列出处置结果**：

| 情形 | 处置 | 示例位置 |
|---|---|---|
| **A. 当前产品名展示**（标题、正文自称、目录锚点） | **改为 FluxLog**（中文页用「FluxLog」/「知行日志」），并**同步修正目录锚点**（标题文字改了 ⇒ `#what-actlog-is-for` 这类锚点必须一起改，否则目录链接失效） | `README.md` 第 5 行 `# Actlog`；第 30/42/60/93 行 |
| **B. 仓库 URL / 徽章 URL** | **改为 `kizemo/fluxlog`**（B65 已把仓库改名，现链接已失效） | `README.md` 第 12 行 CI 徽章 `github.com/kizemo/actlog/...` |
| **C. 当前安装目录树** | **改为 `fluxlog/`**（当前安装落点是 `fluxlog`；见 AGENTS.md §7 与 B65） | `README.md` 第 292 行 `actlog/` |
| **D. 代码字面量 / 历史事实叙述** | **保留原样**（改了会破坏可验证性或篡改历史），并在报告里逐条说明保留理由 | `ACTLOG_MIGRATE=RENAME_OK`（安装器真实输出字面量，AGENTS.md 与 `tools\installer\install_post.ps1` 均以此为准）；「关于产品改名（`practilog` → `actlog`）这是就地改名而非重建」这类历史叙述 |
| **E. 其它** | 逐条判断并写进报告，不许静默处理 | 徽章里的 `Flutter`/`Dart` 等无关词、截图 alt 文本 |

> **口径**：本棒**只改 README 面向用户的品牌叙述**；`docs\` 台账、`AGENTS.md`、`tools\installer\install_post.ps1` 的历史字面量**一律不动**（避免与迁移证据、安装器行为脱节）。

### 2.3 改名与归档纪律（R4：不删文件）

- `docs\assets\actlog-hero.png`（281,186 B）⇒ **不删**，改名归档为 `docs\assets\fluxlog-hero-legacy-20261212.png`（**字节不变**，仅改名 + 留档）。
- `docs\assets\actlog-hero-zh.jpg`（106,170 B）⇒ **不删**，改名为 `docs\assets\fluxlog-hero-zh.jpg`（字节不变）。
- `git mv` 优先（保留历史）；若不可用则用 `Rename-Item`。**不得**用删除再新建的方式「替换」文件。

## 3. 硬判据（必须实测并把输出贴进报告）

1. 两份 README 里 **不再出现** `actlog` / `Actlog` 作为**产品名展示**（类别 A/B/C 清零）；保留项（类别 D）逐条列出。
2. 两份 README 的**所有相对链接与图片路径**在盘上**真实存在**（逐个 `Test-Path` 回读 ⇒ 全部命中）。
3. 两份 README 的图片引用**逐个**核对：被引用的图片文件存在且字节数 > 0。
4. `docs\assets\` 下**没有**任何文件名仍含 `actlog`（改名做完了）。
5. 报告里给出：新海报的字节数 / SHA256 / 尺寸 / 魔数；两份 README 的行数与字节数变化。
6. **越界比对**：`git status --porcelain -uall` 的改动**必须全部落在写集内**。

## 4. 不做清单（越界即违规）

- ❌ 不改 `docs\**` 的其它文件（台账 / 计划 / handoff 一律不动，那是控制器的）。
- ❌ 不改 `AGENTS.md`、`.github\**`、`apps\**`、`packages\**`、`tools\**`、`reports\**`。
- ❌ 不删任何文件（只可改名）。
- ❌ 不做 git 写操作（commit / push / tag 一律不做）。
- ❌ 不改代码字面量（`ACTLOG_MIGRATE=RENAME_OK` 等）。
- ❌ 不重写整篇 README 的结构 / 文风（只做品牌替换与海报替换，**不做无关润色**）。

## 5. 报告格式

1. 逐处 `actlog` 清单：行号 → 原文摘要 → 类别（A/B/C/D）→ 处置结果。
2. 海报换图的回读证据（字节 / SHA256 / 尺寸 / 魔数 / 路径）。
3. 链接与图片路径 `Test-Path` 回读结果（逐个）。
4. 两份 README 的行数/字节数前后对比 + `git status` 越界比对结果。
5. 诚实边界：哪些保留未改、哪些未验证。
