# B98 计划：日历界面再美化（星期标题行呼吸 + 今日标记柔化 + 日卡低对比底色）

> 批次：**B98**（2026-12-16，接 B97 收口棒）
> 上游权威文档：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 236/254/270/275–280、§7.1 设计标准真源、§7.21）、`docs\handoff-b97-20261215.md`、`docs\b81-ledger.md` §52、`docs\b97-plan.md`
> 控制器写集：`docs\` `reports\` `tools\`、`AGENTS.md`。**`apps\**` 与 `packages\**` 只能由 worker 子会话改（R1）。**
> 设计依据：本轮 `/impeccable`（polish / colorize 口径 + craft-floor 质量底线），**改造现有视觉世界，不换世界**。
> 真源优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 现状快照（2026-12-16 盘上回读）

| 项 | 值 |
|---|---|
| HEAD | `54805e6`（B97 未 commit，R3 未授权 ⇒ 沿用） |
| 工作树 | B95 + B96 + B97 未提交成果（本棒不动其语义） |
| 源码版本 | 1.2.24+22（本棒**不抬版本**） |
| `release\` 顶层 | `fluxlog-Setup-1.2.23.exe`（**唯一可分发包**，本棒零对外分发） |
| 门禁基线（B97 收口） | desktop **1940** / core_data **507** / core_db **238** / core_domain **110** / core_sync **177** |
| 台账下一节 | **§53**（`docs\b81-ledger.md` 现有末节 = §52） |
| AGENTS.md 下一坑号 | **281**（现有末坑 = 280） |

---

## 1. 用户当轮需求（原文）

> 请调用 /impeccable 再次对日历界面进行美化。当前，日历卡的标题周，和下面的日卡举例过近。当日的深色边框配色很难看，每日卡片，可以设置一个对比不强烈的对比色。

拆成三条可验收子项：

| # | 子项 | 源码事实（盘上回读） | 本棒处置 |
|---|---|---|---|
| **U1** | 日历卡的**标题周**（星期标题行 `周一…周日`）和下面的**日卡**距离过近 | `calendar_month_view.dart` L117–127：星期标题 `Row` 与 `GridView.count` **直接相邻，中间零间距** ⇒ 标题行的视觉重量压到第一行日卡上 | W2：两者之间插入**密度令牌**间距（`calendarWeekHeaderGap`） |
| **U2** | **当日的深色边框**配色很难看 | `_DayCell._border` = `Border.all(color: t.ink)` —— 纯墨色实线整圈；叠加「今」badge 的 `t.ink` 实心块 ⇒ 当日格是全表唯一的「黑框黑块」，与「格子之间不画网格线」的克制语言冲突 | W1 出柔化令牌 + W2 换用（柔和环色 + 今日底色 + badge 换色） |
| **U3** | **每日卡片**可以设置一个**对比不强烈**的对比色 | `BoxDecoration.color` = `_marksVisible ? _washOf(t) : null` ⇒ **只有「有记录且闭合」的格有底**，其余全是纸色 ⇒ 月历读起来是一张无结构的表格，不是「一堆卡片」 | W1 出中性低对比底色 + W2 给**每个本月日卡**铺上该底色（闭合档位 wash 仍优先） |

### 1.1 范围边界（本棒裁决，防 worker 越界）

- **只做视觉层**：不改格高令牌、不改农历/节日/纪念日的四层字号墨色分层、不改竖向对齐结构、不改 l10n、不改 `packages\core_data`。
- **不改既有色板**：只**新增**令牌，既有令牌的值一个都不许改（改值会让既有对比度判据与视觉世界漂移）。
- **补白格不铺底**：上/下月补白格保持纸色（保留「不属于本月」的弱化语义），只给**本月格**铺底。
- **英文态同样生效**：本棒三条子项都不是中文态专属 ⇒ 浅/深、两种语言、四档…（实为三档密度）全都要成立；英文态**格高不变**（76/84/92）。
- **零对外分发**（R3 未授权）：不 commit / push / tag / GitHub Release / 站内发布，`release\` 顶层不动。

---

## 2. 目标（验收口径）

1. **G1** 星期标题行底边与第一行日卡顶边之间的垂直间距 ≥ **8px**（三档密度各验一次），且标题行与网格之间**有一道 1px 分隔线**（若色板内无现成分隔色，则以间距为准，分隔线可省）。
2. **G2** 今日格**不再使用纯墨色描边**：描边色 = 新令牌 `calendarTodayRing`（≠ `t.ink`），今日格底色 = `calendarTodayFill`，「今」badge 底色 = `calendarTodayRing`。
3. **G3** 每个**本月日卡**都有底色 = `calendarCellFill`（低对比）；**有记录**的格仍用 `calendarWash1..4`（闭合档位编码不被吞掉）；**补白格**保持纸色（`null`）。
4. **G4** 对比度硬判据：`calendarCellFill` 对 `paper` 的对比度 ∈ **[1.01, 1.12]**（=「对比不强烈」的量化口径）；`ink` / `ink2` / `meta` / `faint` 四类墨色落在 `calendarCellFill` 上 **≥ 4.5:1**；`calendarTodayRing` 对 `calendarTodayFill` **≥ 3:1**（非文本 UI 组件）。浅色与深色两套各自成立。
5. **G5** 结构不回归：三档密度零 RenderFlex 溢出；中文态格高仍 89/99/109、英文态仍 76/84/92；42 格农历行同一基线（B97 判据 4 继续绿）。
6. **G6** 门禁全绿：五包 analyze 逐字 `No issues found!`；desktop = **1940 + N**（控制器亲跑实测后回填）、core_data **507** / core_db **238** / core_domain **110** / core_sync **177**；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` / `SITE_VERSION_CHECK=PASS`。
7. **G7** 收口：台账 §53 + `AGENTS.md` §5 新坑 + §7.22 + 本计划复选框 + `docs\handoff-b98-20261216.md`。

---

## 3. 不做项（明写）

- 不做对外分发、不 commit、不抬版本号（沿用 1.2.24+22）。
- 不改 `packages\**`（含 `core_data` 的农历表与标签函数）。
- 不改 `apps\desktop\lib\src\l10n\**`（零新增 / 零删除 getter）。
- 不改既有色板既有令牌的值；不新造色相（AGENTS §7.1：赭石只承载「缺口 / 警示」语义，格内新底色**不得**引入赭石语义）。
- 不改格高 / 不动竖向对齐机制 / 不动四类文本的字号墨色分层。
- 不做安卓侧（本棒只做 `apps\desktop`）。
- 不做「今天改成反白实心块」那类回退设计（B96 已把实心块换成墨环；本棒是**柔化**，不是换方向）。

---

## 4. 设计决策（D1–D9）

| # | 决策 | 理由 |
|---|---|---|
| **D1** | 星期标题行与网格之间加**密度令牌** `calendarWeekHeaderGap`（紧凑 8 / 舒适 10 / 宽松 12），**不**复用 `AppTokens.gapCard`（12，全局常量、不随密度变） | 项目硬规：widget 里不写死像素，一律读密度枚举；间距也要跟密度档走 |
| **D2** | 间距只用「空白 + 可选分隔线」，**不加底色块**把星期行做成一条横幅 | 万年历惯例：星期行是**标尺**，不是容器；给它上底色会与「日卡有底色」抢层级 |
| **D3** | 今日标记由「纯墨环 + 纯墨 badge」改为「**柔环 + 今日底**」双通道：环色 `calendarTodayRing`（`ink2` 同色相柔化一档）、底色 `calendarTodayFill`（介于中性底与 `calendarWash1` 之间） | 用户原话「当日的深色边框配色很难看」；纯黑框是全表唯一的硬边，且与「格子之间不画网格线」的克制语言冲突。环+底的组合仍能一眼认出今天，但不再刺眼 |
| **D4** | 「今」/「Today」badge 底色同步从 `t.ink` 换成 `calendarTodayRing`（反白字色不变） | 今日格的「硬黑」有两个来源，只改环不改块 ⇒ 观感不解决 |
| **D5** | **每个本月日卡**铺 `calendarCellFill`（极浅中性底）；**有记录**的格仍走 `calendarWash1..4`；**补白格**保持纸色 | 用户原话「每日卡片，可以设置一个对比不强烈的对比色」：一列卡片要有统一的底，才能读成「卡片」；但闭合档位的编码不能被新底色吞掉，补白格不能被误读成本月卡片 |
| **D6** | `calendarCellFill` 对 `paper` 的对比度锁在 **[1.01, 1.12]** | 「对比不强烈」要可判据化：比 `calendarWash1`（对 paper 1.05:1）还要再浅一档，肉眼几乎只是「纸面有一点温度」，但卡片边界因此可读 |
| **D7** | 新底色**不用赭石**（`accent` / `accentInk`），只在各 palette 自己的中性色相里再浅一档派生；每个 palette 变体各自给值，深浅两套**分别构图**（不机械反转） | AGENTS §7.1：赭石只承载「缺口 / 警示」语义；色相不新增 ⇒ 既有视觉世界不被稀释 |
| **D8** | 新令牌落在 `theme_tokens.dart`（语义色）与 `density_profile.dart`（密度尺寸），**widget 内不写死 hex / 像素** | 与 B97 同构（新增 `calendarCellExtentWithLunar` 等令牌），且门禁的越界比对与 analyze 判据都要求「无硬编码」 |
| **D9** | 今日底色**优先于**闭合 wash；今日格既 today 又 closed 时，底色 = `calendarTodayFill`，闭合信息仍由**脊线 / 赭石批注线**承载 | 避免两个底色互相打架；「今天」是日期语义，优先级高于「闭合档位」（与 B96「今天优先于一切」的既有裁决同向） |

---

## 5. 任务分解与写集表（写集互斥 ⇒ 串行派工，R8 + 坑 270/256）

| Worker | 范围 | 写集（唯一允许改动的路径） | 依赖 |
|---|---|---|---|
| **W1** | 语义令牌 + 密度令牌 | `apps\desktop\lib\src\theme\theme_tokens.dart`、`apps\desktop\lib\src\theme\density_profile.dart`、`apps\desktop\test\b98_theme_tokens_test.dart`（新）、`apps\desktop\test\theme_tokens_test.dart`（仅断言值过期时） | 无 |
| **W2** | 日历格视觉（三条需求落地） | `apps\desktop\lib\src\widgets\calendar_month_view.dart`、`apps\desktop\test\b98_calendar_visual_test.dart`（新）、既有日历测试（仅断言值过期时：`b94_*` / `b96_*` / `b97_*` / `calendar_month_view_test` / `task61_*`）、`reports\b98\*`（红/绿样本日志） | W1 |
| **W3** | 门禁 / 打包 / 装机 / 取证 / 收口（**控制器亲跑，不派工**） | `reports\task51-gate.ps1`（只改期望数 + 精确登记新文件）、`reports\b98\*.ps1`（新）、`docs\b81-ledger.md`、`AGENTS.md`、本计划复选框 | W2 |

**串行理由**：W1 / W2 都要跑测试进程，同 workspace 内并发会撞 `apps\desktop\build\test_cache\build`（OS Error 183）与 native asset 独占锁（坑 270 / 256）。**严格串行**。

**护栏**：任何 worker 都不许改 `apps\desktop\lib\src\providers.dart`、`apps\desktop\lib\src\l10n\**`、任何 `packages\**` 文件、`docs\`、`AGENTS.md`、任何 `.ps1`。W2 若发现 W1 令牌缺失/命名不符 ⇒ **停下回报控制器**，不得自行新增令牌。

**派工书**：`docs\b98-dispatch-w1-theme-tokens.md`、`docs\b98-dispatch-w2-calendar-visual.md`。

**模型（R8）**：worker **不覆盖模型 = 继承本会话模型** + 显式 `effort=max`（B95 / B96 / B97 已接受的 R8 偏离，沿用并在台账 §53 登记）。

---

## 6. 验收判据（控制器亲跑）

| 门禁 | 期望 |
|---|---|
| `flutter analyze`（apps\desktop）+ 四包 `dart analyze` | 逐字 `No issues found!` ×5 |
| desktop 全量测试 | **1940 + N**（N = W1/W2 真实新增用例数；控制器亲跑后回填，**按实测对齐期望值，不许放宽阈值**，坑 254 / 236） |
| `packages\core_data` / `core_db` / `core_domain` / `core_sync` | **507** / **238** / **110** / **177** |
| 越界比对 | `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`（新文件须在门禁 `$patterns` **精确登记**：`apps/desktop/test/b98_*.dart`、`reports/b98/*`） |
| 星期标题行↔网格间距 | ≥ 8px（三档密度） |
| 今日标记 | 描边色 = `calendarTodayRing`（≠ `t.ink`）、底色 = `calendarTodayFill`、badge 底色 = `calendarTodayRing` |
| 日卡底色 | 本月无记录格 = `calendarCellFill`；有记录格 = `calendarWash1..4`；补白格 = `null` |
| 对比度 | `calendarCellFill` vs paper ∈ [1.01, 1.12]；四类墨色 on `calendarCellFill` ≥ 4.5:1；`calendarTodayRing` vs `calendarTodayFill` ≥ 3:1（浅/深两套） |
| 格高 / 对齐 | 中文态 89/99/109、英文态 76/84/92 不变；零 RenderFlex 溢出；42 格农历行同基线 |
| 候选包 | `release\_candidate-1.2.24-b98\fluxlog-Setup-1.2.24.exe`（**新目录**，同名会 throw）；**`release\` 顶层 exe 仍 = 1（1.2.23）**；站内仍 1.2.23 ⇒ `SITE_VERSION_CHECK=PASS` |
| 真机像素取证 | 先跑 `reports\task29-desktop-check.ps1` 判活动桌面；`VERDICT=ON_DEFAULT_DESKTOP` ⇒ 抓帧量化「标题行间距 / 今日环色 / 日卡底色」；否则如实登记「未做」，**不得用空白帧冒充证据**（坑 279/280） |
| 鉴别力自证（R5） | 每棒至少一条**红样本**（改坏实现 → 判据必红）＋还原后绿样本日志 |

**红线**：门禁判据过期只**对齐实测基线**，**不得**放宽任何数量、阈值或判红规则。白名单只**精确登记**新文件路径。

---

## 7. 风险与已知坑

| # | 风险 | 对策 |
|---|---|---|
| 1 | 给每个日卡铺底 ⇒ 42 格全有底色 ⇒ 视觉变「糊成一片」，反而更难读 | D6 锁对比度上限 1.12（几乎不可辨）；闭合 wash 仍然更深，形成三档（纸 / 极浅底 / 闭合底） |
| 2 | 新底色让 `faint`（无记录日号）对比度掉到 4.5:1 以下 | 判据 7 强制：四类墨色 on `calendarCellFill` ≥ 4.5:1，两套主题各验；不合格就调底色深度（**只能调浅**） |
| 3 | 今日环 + 今日底 + badge 三样一起换 ⇒ 可能「今天不显眼了」 | 判据：环 vs 今日底 ≥ 3:1，且今日底 vs 普通日卡底明显可辨；今日日号仍是 `ink` w600（最重的一档） |
| 4 | 新令牌让 `theme_tokens_test.dart` / `app_theme_test.dart` 的精确计数过期 | W1 只改断言值、不改语义；控制器在门禁前对齐实测 |
| 5 | 既有日历测试断言「今天 = 墨环」等旧值 ⇒ 判红 | W2 只改断言值与算式，**不放宽阈值**；红线同 §6 |
| 6 | 门禁 `OUT_OF_SET` 因新测试文件判红（坑 254） | 控制器在两棒收工后**精确登记** `$patterns`，再复跑整轮 |
| 7 | 抓屏仍被影刀虚拟桌面挡住（坑 280） | 先跑桌面守卫；不可用就如实登记未做，观感项等用户肉眼裁决 |
| 8 | 同 workspace 两个 worker 抢测试缓存（坑 270 / 256） | **严格串行**派工（W1 → W2），控制器亲跑门禁与构建同样串行 |

---

## 8. 进度台账（**只有控制器能打勾**，R6）

- [x] W1 派工书落盘并派工
- [x] W1 收工：语义令牌 + 密度令牌 + 单测（**控制器盘上复核**：theme_tokens sha16 `42D2656BACFB3941`、density sha16 `3358D5579E1A54AF`、新测 sha16 `6AFF5B52FD81B5DD`，theme_tokens diff **+89/−0**）
- [x] W2 派工书落盘并派工
- [x] W2 收工：三条视觉需求落地 + 判据 + 鉴别力自证（**控制器盘上复核**：`calendar_month_view.dart` sha16 `3979B89030CBCF51`（diff **+302/−96**）、新判据 `b98_calendar_visual_test.dart` sha16 `602C374A86818D4A`（**11 例**）、既有断言只改值不改阈值（`calendar_month_view_test.dart` 10 处 / `b96_calendar_cell_test.dart` 1 处）；红样本两次独立变异**判红**（`+9 −2`）、`Copy-Item -Force` 字节级还原后源文件 sha16 回到 `3979B89030CBCF51` 且复跑 6 文件全绿）
- [x] 门禁白名单精确登记 → 全量门禁 PASS（控制器亲跑两轮均 PASS：**第 1 轮 16:48:40**、**收口复跑 17:08:40**）：desktop **1963** = `DESKTOP_EXPECTED`（基线 1940 **+23** = W1 12 + W2 11）/ core_data **507** / core_db **238** / core_domain **110** / core_sync **177**；五包 analyze 逐字 `No issues found!`（`ANALYZE=VERBATIM` ×5）；`GATE_VERDICT=PASS` / `GATE_FAILURES=0` / `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` / `PS1_NEW_NON_ASCII=0` / `PS1_SCANNED=886` / `HEAD=54805e6` / `AHEAD=0` / `SITE_VERSION_CHECK=PASS`；摘要 `reports\task51-gate\summary.txt` **5,851 B** / sha16 `BE956B0AAB36C9A2`（收口复跑终值））
- [x] 候选包重出（1.2.24，新候选目录）+ 静默装机 + 真机像素抓帧取证（**控制器亲跑**：BUILD_EXIT=0、`data\app.so` 11,797,384 B / sha16 `FBF8493C19BE641D`；候选包 `release\_candidate-1.2.24-b98\fluxlog-Setup-1.2.24.exe` 23,682,857 B / sha16 `89C53A9AC9B3D54E`，`release\` 顶层仍是 1.2.23 / `RELEASE_TOP_EXE_COUNT=1`；装机 `INSTALL_EXIT=0` / `USERDATA_HASH_SAME=1` / `PAYLOAD_MATCH=1`；真机同装置同参数对照 —— 间距 中文 **6 → 16 行**、英文 **7 → 17 行**；今日环 LUM **89.4 → 139.4**、「今」badge 纯墨 50,43,35 → **106,95,82**（逐字命中 `calendarTodayRing` #6A5F52）；格底纸色 94.22% → 新底 **75.83%**（调色板 新底 75.76% + 纸色 15.55% + 今日底 2.32%），对比度 新底 vs 纸色 **1.015:1**、今日底 vs 纸色 **1.049:1** 全落在 D6 锁 [1.01,1.12] 内）
- [x] 收口：台账 §53 + `AGENTS.md` §5 新坑 281–286 + §7.22 + `docs\handoff-b98-20261216.md` + 本计划复选框（**观感项按 AGENTS 口径如实登记为待用户肉眼裁决，不记 PASS**；本棒零对外分发、未抬版本号）
