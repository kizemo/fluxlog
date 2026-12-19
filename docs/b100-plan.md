# B100 计划 · 日历竖向留白再调（2026-12-17）

> 本文件是 B100 的权威计划正文。冲突时优先级：用户当轮决定 > 派工书 > 本计划正文 > handoff > README。
> 证据优先级：实测 > 运行时产物 > 源码 > 文档转述。

## 1. 用户当轮指令（逐字）

- B99 收口后用户在问卷里回复：**「还要再调令牌」**。
- 控制器发问卷问「今日标记怎么改 / 间距要不要再动」，用户逐字回复：
  - **「周和下面的横线举例过近；日期和容器顶部举例过近，行间距过小」**（“举例” = “距离”，语音输入笔误）
  - 间距：**「再松到 16」**
- 用户**没有**再提今日标记的配色 ⇒ 本轮 **不动任何颜色令牌**。

## 2. 控制器判读（源码 + 像素证据，非猜测）

| # | 用户原话 | 真因（源码定位） | 改前实测 |
|---|---|---|---|
| U1 | 周和下面的横线距离过近 | `calendar_month_view.dart` L148-154：横线是「呼吸间距」容器的 **`Border(top:)`**，即容器顶边 ⇒ 横线紧贴周标题行 | 改前帧 `reports\b99\b99-01-calendar-zh.png`：周文字带止于 **Y=254**，细线在 **Y≈255-256** ⇒ 间距 **≈0-1px** |
| U2 | 日期和容器顶部距离过近 | 格内 `Container` 的 `vertical: density.calendarCellPadV` = **3**（舒适档）⇒ 日号几乎贴着格顶 | 改后帧量测 `after-zh-sample.txt`：日号带起于 **Y=275**，格高 99 ⇒ 距格顶 ≈ **4px** |
| U3 | 行间距过小 | 网格行距 = `mainAxisExtent`（99 / 84），格内余量只有 **12 / 15 / 16**px（`b94_calendar_festival_test.dart` 判据）⇒ 行与行之间几乎无额外空气 | 相邻两周日号带起点之差 = 格高 99 / 84，无额外行距 |
| U4 | 间距再松到 16 | `calendarWeekHeaderGap` 三档 10/14/18 ⇒ 舒适档 14 | 用户问卷明确选定 |

**结论**：本轮是**竖向留白批次**，改的是**密度令牌 + 一处结构拆分**，颜色令牌一行不动。

## 3. 目标与验收口径

| # | 目标 | 口径（可像素量测） |
|---|---|---|
| G1 | 周标题 ↔ 细线 | 横线从「间距容器的上边框」改为「周标题留白之后的独立 1px 细线」⇒ 间距 **≥ 10px**（改前 ≈0-3） |
| G2 | 细线 ↔ 第一行日号 | 细线下方新增独立留白 ⇒ **线底 ↔ 格顶 = `calendarWeekHeaderLineGap`（6/8/10，精确等值）**，**线底 ↔ 第一行日号 = `lineGap + padV`（11/14/17）且 ≥ 10**（改前 ≈19，拆分后不得小于 10） |
| G3 | 日号 ↔ 格顶 | `calendarCellPadV` 舒适档 3 → **6** ⇒ 距格顶 **≥ 5px**（今日格因 1px 柔环经 `decoration.padding` 再 +1） |
| G4 | 行间距 | `calendarCellExtent` / `calendarCellExtentWithLunar` 各 **+8** ⇒ 相邻两周日号带起点之差 **+8px**（中文 99→107 / 英文 84→92） |
| G5 | 星期行间距 | `calendarWeekHeaderGap` 三档 10/14/18 → **12/16/20**（用户选定舒适档 **16**） |
| G6 | 不破既有预算 | 格内余量 12/15/16 → **16/17/18**（**只增不减**，不许放宽阈值） |

> **口径订正（控制器，2026-12-17）**：本表初稿的 G6 写 14/17/18，根因是把紧凑档旧 `calendarCellPadV` 误记为 2 —— 盘上旧值实为 **3**（旧余量 12 = 89−6−14−39−18）。按新值实算：紧凑 97−10−14−39−18 = **16**、舒适 107−12−15−45−18 = **17**、宽松 117−14−16−51−18 = **18**。**16/17/18 ≥ 14/17/18**，方向是收紧而非放宽，worker 已按实测值做**精确等值**断言（未放宽阈值）。
> G2 初稿写「线底 ↔ 第一行**格顶** ≥ 10px」，与 `calendarWeekHeaderLineGap` 6/8/10（紧凑/舒适 < 10）冲突；本表已按计划正文原意改为「线底 ↔ **第一行日号**」，并同时锁定「线底 ↔ 格顶 = `lineGap` 精确等值」。

## 4. 批次编排与写集（守 R1 / R8）

严格串行：**W1（worker 实现）→ W2（控制器亲跑门禁 / 构建 / 装机 / 真机取证 / 收口）**。
控制器**零改动** `apps\**` / `packages\**`。

| 棒 | 角色 | 写集 |
|---|---|---|
| W1 | worker | `apps\desktop\lib\src\theme\density_profile.dart`、`apps\desktop\lib\src\widgets\calendar_month_view.dart`、`apps\desktop\test\**`（受影响判据文件） |
| W2 | 控制器 | `docs\` / `reports\` / `AGENTS.md` / 计划复选框 / 门禁白名单 |

派工书：`docs\b100-dispatch-w1-calendar-vertical.md`。

## 5. 决策（D1–D9）

- **D1** 间距继续走独立密度令牌，**不复用**全局 `gapCard`；`calendarWeekHeaderGap` 三档 **12/16/20**（用户当轮选定 16）。
- **D2** 新增令牌 `calendarWeekHeaderLineGap` 三档 **6/8/10**，承载「细线 ↔ 网格」的留白；细线仍是既有 `hairSoft`、仍 1px、仍**不做底色横幅**（D2 旧口径不变）。
- **D3** 细线从「间距容器的上边框」改为「周标题留白之后的独立 1px 细线」——这是本轮唯一的结构改动，只动间距与线的位置，**不改格内结构、不改格内三行副文本槽位顺序**。
- **D4** `calendarCellPadV` 三档 **3/3/4** → **5/6/7**：日号离格顶从 3px 变 6px（紧凑 +2 / 舒适 +3 / 宽松 +3）。
- **D5** `calendarCellExtent` 76/84/92 → **84/92/100**、`calendarCellExtentWithLunar` 89/99/109 → **97/107/117**（各 +8）：吸收 padding 增量并把余量从 12/15/16 抬到 **16/17/18**（实测精确等值，见 §3 口径订正），行距因此 +8。
- **D6** 颜色令牌**一行不动**：`calendarTodayRing` / `calendarTodayBadge` / `calendarCellFill` / `calendarTodayFill` 全部保持 B99 值（含六套 palette）。
- **D7** 不改格内字号 / 墨色分层 / l10n 文案 / 农历口径 / `todayMarkSize` / 角标与描边语义；不新增色相。
- **D8** 新值只落 `density_profile.dart`；widget 内**不写死像素**（间距一律读密度令牌）。
- **D9** 网格总高会涨（中文态 6 行 × 8 = +48px）：日历部件已自带 `SingleChildScrollView`（L120 注释已登记「宽松档会溢出 52px」的既有事实），页面级滚动仍由 `LedgerPaper` 提供 ⇒ 允许，但**必须如实登记总高增量**。

## 6. 边界（如实登记，不得记 PASS）

- **观感项仍未闭合**：像素读数只证「三段竖向间距的量化口径达成」，**界面美观仍须用户在 Default 桌面肉眼裁决**（AGENTS 硬口径）。
- **深色三套 palette 仍无真机取帧**（本轮不动颜色，故此项不因本轮变化）。
- 网格总高 +48px（中文态）/ +48px（英文态）在 600 高窄视口下需要滚动才能看全月 —— 这是本轮**已知代价**，须在收口文档登记。

## 7. 真源

台账 `docs\b81-ledger.md` §55｜交接 `docs\handoff-b100-20261217.md`｜计划 `docs\b100-plan.md`｜派工 `docs\b100-dispatch-w1-calendar-vertical.md`｜证据 `reports\b100\`。

## 8. 收口清单（复选框只由控制器打，R6）

- [x] 用户当轮指令判读（问卷：间距 = 再松到 16；颜色不动 ⇒ 竖向留白批次）
- [x] 计划与派工书落盘（`docs\b100-plan.md`、`docs\b100-dispatch-w1-calendar-vertical.md`）
- [x] W1 worker 棒交付（密度令牌 + 细线拆分 + 新判据 `b100_calendar_vertical_test.dart`）
- [x] W1 鉴别力自证（变异 1 **2 处判红**、变异 2 **4 处判红**、字节级还原后复跑全绿）
- [x] 控制器亲跑权威门禁（`-ExpectDesktopTests 1976` ⇒ `GATE_VERDICT=PASS` / `GATE_FAILURES=0`）
- [x] 构建候选包（隔离 `release\_candidate-1.2.24-b100\`，`BUILD_EXIT=0`，`app.so` sha16 **B60997AB392CE388**）
- [x] 静默装机（`INSTALL_EXIT=0` / `USERDATA_HASH_SAME=1` / `PAYLOAD_MATCH=1`）
- [x] 真机抓帧（zh / en，同装置同参数；sha16 **D07F5F1C5705B81B** / **BE7BBC487B49553F**）
- [x] 三段竖向间距像素量测（G1 **18 px**、G2 **17 px**、G3 **8 px**、G4 **107 px**）
- [x] 收口落盘（台账 §55 / `AGENTS.md` §7.24 + §5 坑 297–303 / `docs\handoff-b100-20261217.md` / 本清单）
- [x] R3 零对外分发（零 commit / push / tag / Release / 站内发布；`release\` 顶层 **未顶替未删**，`RELEASE_TOP_EXE_COUNT=1`）
- [ ] **待用户肉眼裁决「界面美观」**（观感项不得据契约 / 像素读数记 PASS）
- [ ] 深色三套 palette 真机取帧（另开批次）
- [ ] 安卓侧 1.2.24 构建装机（另开批次）
