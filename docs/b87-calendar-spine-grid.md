# B87 · 日历「脊线格」方案 A 实现规格（2026-12-14）

> 本文件是实现规格与验收判据的**唯一真源**，供 worker 子会话照单执行、供控制器复核。
> 上游：`design-demos\calendar-2026-12-14\README.md`（三稿对比）、`design-demos\calendar-2026-12-14\a-spine-grid.html`（已批准的方案 A 稿）。
> 下游台账：`docs\b81-ledger.md`。

## 1. 背景与目标

现行日历每格用「完成度洗底 + 形状徽标」编码，真机上四档肉眼无差、徽标读不出断在哪个子系统。
已批准把日历页换成 **方案 A · 脊线格**：每格用四条竖痕（计划 / 回填 / 复盘 / 心态）表示四个子系统的闭环与否，
配四档离散洗底、赭石批注线标记「有记录但没闭合」、今天用墨环、未记录用细描边空格。

## 2. 硬约束（不可协商）

| 编号 | 约束 |
|---|---|
| C1 | 四通道判定**只能**复用 `packages\core_data\lib\src\day_stats.dart` 的 `computeDayStats` / `DayStats`，不得另写一套判定。 |
| C2 | `DayStats` 的两条边界必须守住：`0/0` 不算 100%；`planDone == 0` 时回填段不闭合。 |
| C3 | **不新增任何查询**：四通道位用 `calendarMonthProvider` 已取到的行算，不得引入 N+1。 |
| C4 | `LedgerShell` 等**共享壳骨架不动**；本轮所有改动收敛在 `apps\desktop\lib\src\pages\calendar_page.dart` 与 `apps\desktop\lib\src\widgets\calendar_*` 范围内。 |
| C5 | 既有测试锚点全部保留：`month-grid` / `day-<date>` / `calendar-cell-today` / `calendar-cell-weekend` / `calendar-today-marker` / `calendar-spine` / `calendar-spine-0..3` / `calendar-gap-line`。今天标记的 `key` **名字保留**（语义从实心方块变为整格墨环）。 |
| C6 | 新增文案中英各一份，落在 `apps\desktop\lib\src\l10n\parts\calendar.dart`。 |
| C7 | 颜色只用 `ThemeTokens`（`theme_tokens.dart` 的 `LightPalette` / `DarkPalette`），不得写死十六进制。 |
| C8 | 尺寸下限：正文 ≥14px、标签 ≥12px（`design-demos\DESIGN.md` §5）；对比度 ≥4.5:1；状态不得只靠颜色区分（每种编码都要有形状或文字佐证）。 |

## 3. 三批次实施内容

### 第一批（已落盘并过门禁）

1. `packages\core_data\lib\src\day_stats.dart`：新增 `ChannelClosures`（字段 `plan` / `backfill` / `review` / `mood`，固定顺序 `bits` / `count` / `sealed`，`ChannelClosures.none`）。
2. `packages\core_data\lib\src\calendar_summary.dart`：`CalendarDaySummary` 新增**带默认值**的可选字段 `backfilled`、`reviewDone`，派生 `channels` / `closedChannels` / `hasRecords`；`badge` getter 未动。
3. `apps\desktop\lib\src\providers.dart`：`calendarMonthProvider` 用已取到的 `resultNote` / `good` / `improve` / `learning` / `mood1..8` 算四通道位。
4. `apps\desktop\lib\src\theme\theme_tokens.dart`：新增 `calendarWash1..4`（浅色 `#F1EEE8 / #EAE6DD / #E1DCD1 / #D6D0C3`，暗色 `#221E1A/#292420/#312B25/#3A332B`），浅绿、浅蓝及其暗色档各有等价四档；`ThemeTokens` 构造 / `lerp` / `copyWith` 全部补齐。
5. `apps\desktop\lib\src\theme\app_tokens.dart`：脊线几何常量 `calendarSpineWidth=4 / Height=11 / Gap=4 / Radius=1 / StackGap=3 / GapLineGap=2 / GapLineWidth=18 / GapLineHeight=2`。
6. `apps\desktop\lib\src\widgets\calendar_month_view.dart`：整文件重写为脊线格。
7. `apps\desktop\lib\src\l10n\parts\calendar.dart`：新增 `calendarCellSemantics(String date, int closed)`（中英各一份）。

### 第二批（收口中）

1. 赭石批注线竖直位置改回设计稿顺序：**日号 → 赭石线 → 脊线**。
2. 网格**上方**月度小结行：`已过 N 天 / 完全闭合 N 天 / 缺口 N 天 / 未记录 N 天`。口径只算**本月且非未来**。
3. 网格**下方**四通道图例：真画四段小竖条 + 赭石短线 + 描边方块示意，中英文案。
4. 去重四通道判定：`CalendarDaySummary` 暴露 `DayStats get dayStats`，`channels => dayStats.channels`。

### 第三批（右栏，本文件新增，需派工）

按已批准稿 `a-spine-grid.html` 的 `<aside class="rail">`，在**日历页内部**（不动共享壳）加一条 300px 右栏，三段：

**第一段「本月」**
- 大字闭合率：`46` + `% 闭合率`（em 为主数，i 为单位说明）。
- 四行键值：完全闭合 / 未闭合 / 未记录 / 最长连续。

**第二段「要补的」**
- 按缺口严重度列出本月缺口日，每条三行：`<日期> · <一句话说明>` / `<细节>` / `补录这天 ▸`（或 `补写复盘 ▸`）。
- 说明文案要区分两类：**整天没记**（hasRecords == false）与**缺某几个通道**（列出缺哪几个，如「缺复盘与心态」）。
- 入口动作复用现有 `onDayPicked` 链路（`selectedDateProvider` + `widget.onDayPicked`），不新增跳转机制。
- 缺口列表上限：最多 8 条，超出显示「还有 N 天」。

**第三段「图例」**
- 四行键值：脊线实心=已填 / 脊线留白=未填 / 赭石批注线=未闭合 / 墨环=今天。
- 第二批已在网格下方做了四通道图例，右栏这一段是**另一种口径的速查**（形状 → 含义），两者都要有；不要互相替代。

**版式**：右栏与网格并排成 `Row`（网格 `Expanded`，右栏固定 300px），宽度不足时（如 <1100px）右栏整体下移到网格下方，避免挤压。右栏不得改变 `LedgerShell` 的任何布局参数。

## 4. 口径定义（计数与闭合率）

以**今天 = 2026-12-14（周一）**、12 月已过 13 天为示例：

| 指标 | 定义 | 示例值 |
|---|---|---|
| 已过天数 | 本月日期 < 今天的日期数 | 13 |
| 完全闭合 | 四通道位全满（closedChannels == 4） | 6 天 |
| 缺口 | 有记录但未全满（hasRecords && closedChannels < 4） | 6 天 |
| 未记录 | 无任何记录（hasRecords == false） | 1 天（12-04） |
| 闭合率 | 完全闭合 ÷ 已过天数 | 6 / 13 = 46% |
| 最长连续 | 已过区间内连续「完全闭合」的最长段 | 3 天（12.06–12.08） |
| 未来日 | 本月日期 > 今天 | 不铺底、不画脊线、日期号用 `faint` |

分母取**已过天数**，不是本月总天数；`0/0` 显示为「—」而不是 100%。

## 5. 验收判据（必须逐条回读盘上证据）

1. `flutter analyze`（在 `apps\desktop`）输出**逐字** `No issues found!`。
2. `flutter test --reporter compact`（在 `apps\desktop` 与 `packages\core_data`）`All tests passed!`，且通过数**只增不减**（基线：desktop 1797、core_data 385；第一批后：desktop 1802、core_data 389）。
3. 跑测试前必须把 `apps\desktop\build\test_cache\build` 与 `packages\core_data\build\test_cache\build` 用 `Move-Item` **改名挪走**（不删），路径用字面量。
4. 真机截图：`reports\b87-calendar-capture.ps1`（纯 ASCII、CRLF）抓帧，输出进 `reports\b87-capture\`；抓帧前确认当前线程桌面名为 `Default`。
5. 任何「已完成」的自述都不采信，一律以 `git status --porcelain=v1 -uall` + `git diff` 的盘上内容为准。

## 6. 已知偏差

1. 演示稿里 9.5–11.5px 的微型标注低于 §5 的「标签 ≥12px」；真机实现走 theme token，不沿用演示稿像素值。
2. 演示稿的示例数值是构造值，不是活库真值；真机跑出来与演示稿不一致是正常的（活库数据不同），**不得**为了对上草图而改判定逻辑。
3. `planDone == 0` 时回填段按 `DayStats` 口径不闭合；这是既有口径，不是本轮引入的偏差。
