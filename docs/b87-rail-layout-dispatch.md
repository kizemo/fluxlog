# B87-W4 · 派工书：日历右栏「并列」版式在壳的真实正文宽度内可达（2026-12-14 · 控制器）

> 本文件是本轮**唯一实现契约**（AGENTS.md §2 R8）。worker 照单执行，不得自行扩大范围。
> 规格真源 `docs\b87-calendar-spine-grid.md` §3 第三批；台账 `docs\b81-ledger.md` §39 / §40；
> 上一棒交接 `docs\handoff-b87-20261214.md`。

## 1. 为什么有这一轮（控制器裁决）

B87 第三批按批准稿 A 做了「网格 + 300px 右栏」，但接线断点写死 `calendarRailBreakpoint = 1100`，
而共享壳把页面正文封顶在 `LedgerPaper.standardMaxWidth = 770`（视口 ≥1920 时 `wideMaxWidth = 860`）
⇒ 页面 `LayoutBuilder` 的 `maxWidth` **永远小于 1100** ⇒ 真机上并列分支**不可达**，
右栏永远落到网格下方。真机证据：`reports\b87-accept\calendar2.png`（1440×900）/
`side.png`（1900×1000）—— 两档窗口都是「右栏在下方」。

堆叠版的两个实测问题：

1. 右栏的键值行被拉成 770px 宽的稀疏长行（截图里「完全闭合 …… 0 天」中间约 500px 空白）；
2. 「要补的」缺口清单整段掉到**首屏之下**，本月最该看的动作项要滚动才看得到。

**控制器裁决**：保留批准稿 A 的「右栏在右侧」版式（用户已选定 A，批准稿里右栏就在右侧），
把并列分支的判定从「视口 ≥1100」改成「**在壳的真实正文宽度内算得下就并列**」，
并用**列距下限**守住网格可读性。不动共享壳（`LedgerShell` / `LedgerPaper` 零改动），
不新增任何查询，不改任何数据口径。

## 2. 版式规则（worker 必须逐字实现）

在 `calendar_page.dart` 的 `LayoutBuilder` 里按**可用正文宽度**算：

```
available = constraints.maxWidth - AppTokens.gapCard        // gapCard = 12
minGrid   = 7 * AppTokens.calendarCellMinPitch              // 60 ⇒ 420
railMin   = AppTokens.calendarRailMinWidth                  // 240
railMax   = AppTokens.calendarRailMaxWidth                  // 300
```

- 若 `available - railMin < minGrid` ⇒ **堆叠**：右栏整体落到网格下方（保持现状行为，列 `gapCard` 间距）。
- 否则 **并列**：
  - `rail = clamp(available - minGrid, railMin, railMax)`
  - `grid = available - rail`
  - 布局 = `Row(crossAxisAlignment: start, [Expanded(grid), SizedBox(gapCard), SizedBox(rail)])`
- **不允许**把网格挤到列距 < `calendarCellMinPitch`（60px）；那就不是并列，是压扁。

由此得到的真机数值（供 worker 自检）：

| 壳正文宽度 | available | rail | grid | 列距 | 版式 |
|---|---|---|---|---|---|
| 770（1440 窗口，实测） | 758 | **300**（= 批准稿宽度） | 458 | ≈65.4 | 并列 |
| 860（视口 ≥1920） | 848 | **300** | 548 | ≈78.3 | 并列 |
| 700 | 688 | 268 | 420 | 60.0 | 并列（贴下限） |
| 672 | 660 | 240 | 420 | 60.0 | 并列（rail 到下限） |
| 660 | 648 | — | — | — | 堆叠（阈值 ≈672） |

新增 token（写进 `AppTokens`，命名可微调但语义必须一致）：

- `calendarRailMinWidth = 240`
- `calendarRailMaxWidth = 300`
- `calendarCellMinPitch = 60`
- 旧的 `calendarRailBreakpoint = 1100` **作废**：请替换成上面这套语义（可保留常量名但必须改成新语义，或删除并同步所有引用）。

## 3. 硬约束（不可协商）

| 编号 | 约束 |
|---|---|
| D1 | **共享壳零改动**：`apps\desktop\lib\src\widgets\shell\**` 一律不碰（`LedgerShell` / `LedgerPaper` / `ledger_paper.dart` 的 `standardMaxWidth = 770` / `wideMaxWidth = 860` 保持原样）。 |
| D2 | **右栏在 770 正文宽度下取 300px**（批准稿宽度），不得为了塞下而私自缩到 260/240 当默认档。 |
| D3 | **网格列距下限 60px**，低于则堆叠；不许为了并列把格子压到 60 以下。 |
| D4 | **零溢出**：右栏在 240–300px 宽度、中英两种语言下都不得抛 `RenderFlex overflowed`；网格在 60px 列距下不得溢出。B87 第二批的图例英文溢出（`overflowed by 97 pixels`）不得复现。 |
| D5 | **既有测试锚点全部保留**：`month-grid` / `day-<date>` / `calendar-cell-today` / `calendar-cell-weekend` / `calendar-today-marker` / `calendar-spine` / `calendar-spine-0..3` / `calendar-gap-line`。今天标记的 `key` **名字保留**。 |
| D6 | **不许改测试放水**：`apps\desktop\test\task61_l10n_calendar_test.dart` **禁止修改**（B87 的诚实性锚点）。改测试只允许为了「旧断点语义已被新规则取代」而更新断言，且必须**同时补上等价或更强的新断言**。 |
| D7 | **不新增查询**：本轮只动版式，不碰 provider / 数据层 / 口径。 |
| D8 | **不碰 `packages\**`**（`core_data` 的 `DayStats.channels` 口径不动）。 |
| D9 | **不新增任何取数或统计口径**：右栏三段的数据仍全部取自 `CalendarMonthTally`。 |
| D10 | 中文/英文文案沿用现有 l10n；**尽量不新增文案**。确需新增时才允许改 `apps\desktop\lib\src\l10n\l10n_keys.dart` 与 `apps\desktop\lib\src\l10n\parts\calendar.dart`，且必须是纯增量登记（新增 getter + 注册 + 中英各一份），改完在回报里逐条列出。 |

## 4. 写集（worker 只能写这些文件）

| 文件 | 允许的改动 |
|---|---|
| `apps\desktop\lib\src\theme\app_tokens.dart` | 新增/替换 §2 的版式常量与断点语义。 |
| `apps\desktop\lib\src\pages\calendar_page.dart` | `LayoutBuilder` 里的并列/堆叠判定按 §2 重写。 |
| `apps\desktop\lib\src\widgets\calendar_side_rail.dart` | 右栏内部布局适配 240–300px（中英都不溢出）。**不得**改右栏的口径与三段结构。 |
| `apps\desktop\test\calendar_side_rail_test.dart` | 更新旧断点用例；新增 §5 用例。 |
| `apps\desktop\test\calendar_month_view_test.dart` | 新增「窄宽不溢出」用例（仅当 §5 需要）。 |
| `apps\desktop\lib\src\widgets\calendar_month_view.dart` | **条件性**：只有当 60px 列距下格子真的溢出时，才允许调内部间距/最小宽度；**不得**改编码（脊线/四档洗底/今天墨环/赭石批注线）与任何 `key`；若不需要改就别动。 |

写集之外出现任何改动 = 违规（AGENTS.md §2 R1）。若确实需要改写集外的文件，**停下来回报**，不要自己动手。

## 5. 验收用例（worker 必须写进 `calendar_side_rail_test.dart` / `calendar_month_view_test.dart`）

1. 正文宽 **770** ⇒ 右栏与网格**并排**（同一 `Row`），右栏宽 **300**，网格宽 **458**。
2. 正文宽 **860** ⇒ 右栏 **300**，网格 **548**。
3. 正文宽 **672** ⇒ 并列，右栏 **240**（下限），网格 **420**。
4. 正文宽 **660** ⇒ **堆叠**（右栏在网格下方）。
5. 正文宽 **700** ⇒ 并列，网格 **420**（列距贴 60 下限，不许更小）。
6. 右栏在 **240px** 宽度下、**英文态**渲染**不抛 RenderFlex overflow**（中英文各一遍）。
7. 网格在列距 **60px**（正文 420）下渲染**不抛 overflow**，且 `month-grid` / `calendar-spine` 等锚点仍可命中。
8. 既有右栏用例（闭合率口径 / 「—」负例 / 缺口分类与动作 / 上限 8 / 空态 / 点击回调 / 图例四形状 / 英文态阴性对照）**全部保持绿**，不得删。

## 6. worker 自验（必须跑，并在回报里贴原始输出）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
# 跑测试前必须先改名挪走缓存（字面量路径，不删）
Move-Item -LiteralPath 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' -Destination 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_b87w4'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze          # 必须逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact test\calendar_side_rail_test.dart test\calendar_month_view_test.dart
```

- **不要**跑全量 `flutter test`（控制器会跑全量门禁），但你负责的用例必须全绿。
- 回报里必须给：① `flutter analyze` 的**逐字**输出行；② 两个测试文件的**通过数**；③ 改后每个文件的**字节数**；
  ④ `git status --porcelain=v1 -uall` 里你碰过的文件清单（确认没有写集外的 `apps\`/`packages\` 文件）；
  ⑤ 若 §2 的数字与你的实现有出入，说明你实测的口径。

## 7. 不做的事

- 不抬版本、不出包、不打 tag、不发 Release、不替换站内包（**零分发**）。
- 不改 `packages\**`、不改共享壳、不改数据口径、不新增查询、不新增统计口径。
- 不碰 `docs\` / `reports\` / `release\`（台账与证据由控制器写）。
