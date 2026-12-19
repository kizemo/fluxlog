# B96 计划：日历格样式与对齐 + 日志页时刻下拉 + 英文态隐藏中国传统节日

> 批次：**B96**（2026-12-15，接 B95 收口棒）
> 上游权威文档：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 236/254/270/274）、`docs\handoff-b95-20261215.md`、`docs\b81-ledger.md` §50、`docs\b95-plan.md`
> 控制器写集：`docs\` `reports\` `tools\`、`AGENTS.md`。**`apps\**` 与 `packages\**` 只能由 worker 子会话改（R1）。**
> 真源优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 现状快照（2026-12-15 盘上回读）

| 项 | 值 |
|---|---|
| HEAD | `54805e6`（`docs: record B94 gate round 7 on final clean tree`） |
| 工作树 | **23 条改动**（14 M + 9 ??）= B95 未提交成果（1.2.24+22 源码版本、`clearSchedule`、清除时刻 UI 等） |
| 源码版本 | 1.2.24+22（B95 已抬，工作树内，未 commit） |
| `release\` 顶层 | `fluxlog-Setup-1.2.23.exe` 23,681,175 B（**唯一可分发包**，R3 未获授权 ⇒ 本棒零对外分发） |
| 候选包 | `release\_candidate-1.2.24\fluxlog-Setup-1.2.24.exe`（23,678,135 B，B95 产物，**未装机验证过本棒改动**） |
| 站内 | 1.2.23（`SITE_VERSION_CHECK=PASS`） |
| 门禁基线（B95 第 3 轮 `reports\b95\gate-round3.txt`） | desktop **1912** / core_data **492** / core_db **238** / core_domain **110** / core_sync **177** |

---

## 1. 用户当轮四条需求（逐条定性，盘上回读源码）

| # | 需求原文 | 源码事实（定性） | 本棒处置 |
|---|---|---|---|
| **U1** | 日历页日历卡片里，历史月份样式与当前月不同，每个日期都有黑框，应去除 | `widgets\calendar_month_view.dart` 的 `_DayCell._border()`：①今天 → `Border.all(t.ink)` 墨环；②**未记录的过去日** → `Border.all(t.hairStrong)` 描边。历史月里绝大多数日子无记录 ⇒ **每一天都套一圈描边**（当前月里只有少数无记录日有描边 ⇒ 两月观感不同）。**成立** | W1：去掉未记录日的描边（保留今天墨环），并同步删掉图例里的「未记录描边」项（图例不许撒谎） |
| **U2** | 增加每个日期的高度；有无节日/纪念日的日子要垂直对齐；节日、生日、纪念日本身也要垂直对齐 | `_DayCell` 的 `Column(mainAxisAlignment: MainAxisAlignment.center)` + 两行副文本**按有无条件渲染** ⇒ 内容多的日子整列被顶偏，日号行、节日行、纪念日行三者在同一周里**互不对齐**。三档 `calendarCellExtent` = 68 / 76 / 84，装不下「日号 + 两行副文本 + 批注线 + 脊线」的固定槽位。**成立** | W1：列改**顶对齐 + 两行副文本恒占定高槽位**，三档格高各加高到装得下固定槽位（并留余量） |
| **U3** | 日志页的清单编辑与任务详情：去除「持续时间」「清除时刻」按钮；开始/结束时间在小时和分钟上点击，弹出下拉选数字 | `widgets\timeline\plan_item_detail_dialog.dart` §⑤：标签 `timelineDurationLabel`（「持续时间」）、`TimeField`（**只有开始**是小时/分钟下拉）、两个 `_DetailStepperRow`（开始/结束只有 −/+ 步进，**没有下拉**）、`plan-detail-duration` 总时长文本、`plan-detail-clear-time`（「清除时刻」TextButton）。**「清单编辑」与「任务详情」是同一个弹窗的两个入口**（未排时段带 / 时间轴方格都调它）⇒ 改一处即两处生效。**成立** | W2：删「持续时间」区块（标签 + 两个步进行 + 总时长文本）与「清除时刻」按钮；开始/结束**都**换成 `TimeField`（小时/分钟下拉） |
| **U4** | 英文语言下不要显示中国传统节日 | 日历网格**已经**过滤（`pages\calendar_page.dart:233` `includeLunar = l10n.language == AppLanguage.zh`）⇒ 农历/节气 13 条在英文态不进网格；但**节日设置面**（`pages\festival_settings_page.dart:60/97`、`widgets\settings\festival_settings_panel.dart:76/107`）**无条件列出全部 25 条** ⇒ 英文态仍看到 `Spring Festival / Dragon Boat Festival / Qingming Festival / Laba Festival / Lunar New Year's Eve …` = 13 条中国传统节日。**成立** | W3：英文态设置面只列 12 条公历节日（按 `FestivalKind.solar` 过滤，不许手抄名单）；**开关映射仍保留 25 个 key**（切语言不得损坏用户已存的偏好） |

### 1.1 U3 的范围边界（本棒裁决，防止 worker 越界）

- **改**：`plan_item_detail_dialog.dart`（任务详情 / 清单编辑**同一个弹窗**）。
- **不改**：`widgets\timeline\slot_range_dialog.dart`（时间轴上拖拽出来的起止编辑弹窗）—— 它**没有**「清除时刻」按钮，且 B80 已把数字做成 `PopupMenuButton` 下拉（小时 0–23 / 分钟 0/15/30/45），不属用户点名的两个界面。
- **不改**：`widgets\timeline\todo_plan_dialog.dart` —— 只有 `TimeField`，无「持续时间 / 清除时刻」。
- **保留**：`TimeField` 自带的 ⊗（清除图标，tooltip「清除时间 / Clear time」）：它是**唯一**能取消排期的入口（删掉等于把 B95 的 D-① 成果整个废掉）。用户点名的「清除时刻」按钮 = 详情窗那个 `TextButton`，本棒按字面删除。

---

## 2. 目标（验收口径）

1. **G1** 历史月份的日期格**不再每格一圈描边**；今天墨环保留；图例同步去掉「未记录描边」项。
2. **G2** 三档密度下格高加高，日号行 / 节日行 / 纪念日行 / 批注线 / 脊线**在整张月历里逐行对齐**（有无节日、有无纪念日都同一条基线），**零 RenderFlex 溢出**。
3. **G3** 详情窗：开始与结束时刻**均为小时/分钟下拉**；「持续时间」区块与「清除时刻」按钮**不存在**；`end > start` 不变式成立；提醒语义不变（无开始时刻 ⇒ 无提醒时刻）；经 `TimeField` ⊗ 清空 ⇒ 起止双空 + 提醒勾选归零 + 走 `clearSchedule`。
4. **G4** 英文态：节日设置面只列 12 条公历节日，不出现任何农历/节气节日名；中文态仍 25 条全列；偏好映射仍含 25 个 key。
5. **G5** 门禁全绿：五包 analyze 逐字 `No issues found!`；desktop = **1912 + N**（控制器亲跑实测后回填）；core_data **492** / core_db **238** / core_domain **110** / core_sync **177** 逐字不变；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` / `SITE_VERSION_CHECK=PASS`。
6. **G6** 候选包重出（**同版本 1.2.24+22**，旧候选包按 R4 改名归档不删）+ 静默装机 + 真机抓帧取证四条需求的像素证据。
7. **G7** 收口：台账 §51 + `AGENTS.md` §5 新坑 + §7.20 + 本计划复选框 + `docs\handoff-b96-20261215.md`。

---

## 3. 不做项（明写，防止 worker 越界）

- **不做对外分发**（R3 当轮未授权）：不 commit / push、不打 tag、不发 GitHub Release、不上站内、**不抬 `release\` 顶层包**。源码与候选包留工作树，如实登记。
- **不抬版本号**：本棒沿用 B95 的 **1.2.24+22**（该版本从未对外发布，用户要的四条修复并入同一候选版本）。
- `packages\**` **零改动**（`festivalsOn` / `FestivalKind` / `FestivalDefinition` 是只读消费方）。
- 不动 `apps\desktop\lib\src\providers.dart`（B93 护栏）。
- 不改 `docs\schema_v1.sql`（v1 FROZEN）。
- 不新增第三方依赖。
- 不做安卓真机取证（本棒只做 Windows 桌面端）。
- 不动 `l10n` 目录（**零新增 getter**：复用 `timelineStartLabel` / `timelineEndLabel` / `calendarStateUnrecorded` 等既有 getter；删 getter 会打红 `test\l10n_base_test.dart` 的三处计数 1004/1004/1088）。

---

## 4. 设计决策（D1–D7）

| # | 决策 | 理由 |
|---|---|---|
| **D1** | U1 只删「未记录日」的 `hairStrong` 描边，**今天墨环保留** | 用户说「每个日期都有黑框」= 每格都套框；今天那圈是日期语义（且当天无记录也要标今天），不是「每格都框」 |
| **D2** | 图例同步删掉「未记录描边」项（图例项 = 图形 + 一句话说明） | 格子不再画那圈描边，图例还留着就是撒谎（R5：结论打在运行时产物上） |
| **D3** | U2 用**顶对齐 + 恒占定高槽位**，不是「加 padding」 | 只有把两行副文本的槽位**恒定占住**，日号行/节日行/纪念日行才在整月里对齐；靠居中 + 加高只会把错位变成上下对称的错位 |
| **D4** | 三档 `calendarCellExtent` 各加高到装得下「日号 + 两行副文本 + 批注线 + 脊线」，余量 1–2 px | 用户明确「增加每个日期的高度」；槽位恒定后格子高度必须由算式决定，不许挤 |
| **D5** | U3 的结束时刻用 `TimeField`（分钟 0–59），**不**引入 15 分钟格线夹取 | 既有开始时刻就是 `TimeField`（0–59）；两个字段口径必须一致，否则同一窗里两套分钟语义 |
| **D6** | `end > start` 不变式由「越界即顺延一格」维持（与既有 `_bumpStart` / `_bumpEnd` 同口径） | 不产生零长/负长条目；不引入新的报错文案（零新增 l10n） |
| **D7** | U4 按 `FestivalKind.solar` 过滤（不是手抄 12 条名单）；偏好映射保持 25 key | 名单只有 `packages\core_data` 的 `kFestivalDefinitions` 一处权威（手抄必漂）；切语言不得损坏用户已存的开关 |

---

## 5. 任务分解与写集表（写集互斥 ⇒ 串行派工，R8 + 坑 270/256）

| Worker | 范围 | 写集（唯一允许改动的路径） | 依赖 |
|---|---|---|---|
| **W1** | U1 + U2：日历格去框 + 格高与垂直对齐 | `apps\desktop\lib\src\widgets\calendar_month_view.dart`、`apps\desktop\lib\src\theme\density_profile.dart`、`apps\desktop\test\calendar_month_view_test.dart`、`apps\desktop\test\b96_calendar_cell_test.dart`（新）、（若必要）`apps\desktop\test\task61_calendar_today_badge_test.dart` | 无 |
| **W2** | U3：详情窗起止下拉 + 删持续时间/清除时刻 | `apps\desktop\lib\src\widgets\timeline\plan_item_detail_dialog.dart`、`apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart`（仅在需要时）、`apps\desktop\test\timeline_plan_detail_test.dart`、`apps\desktop\test\b95_clear_time_test.dart`、`apps\desktop\test\b93_plan_detail_reminder_test.dart`、`apps\desktop\test\b96_detail_time_picker_test.dart`（新） | W1 |
| **W3** | U4：英文态隐藏中国传统节日 | `apps\desktop\lib\src\pages\festival_settings_page.dart`、`apps\desktop\lib\src\widgets\settings\festival_settings_panel.dart`、`apps\desktop\lib\src\mobile\mobile_more_tab.dart`（仅当它列节日）、`apps\desktop\test\b94_calendar_festival_test.dart`（仅当它锁设置面）、`apps\desktop\test\b96_festival_locale_test.dart`（新） | W1、W2 |

**串行理由**：三棒都要跑 `flutter test`，同 workspace 内并发跑测试会撞 `apps\desktop\build\test_cache\build`（OS Error 183）与 native asset 独占锁（坑 270 / 256）。本棒按 B95 先例**严格串行**。

**护栏**：任何 worker 都不许改 `apps\desktop\lib\src\providers.dart`、`packages\**`、`l10n\` 目录、`apps\desktop\pubspec.yaml`。

**派工书**：`docs\b96-dispatch-w1-calendar-cell.md`、`docs\b96-dispatch-w2-detail-time-picker.md`、`docs\b96-dispatch-w3-festival-locale.md`。

**模型（R8）**：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 已于 2026-12-15 从运行时目录移除且本运行时要求 `provider/model` 语法 ⇒ **不猜键**：worker **不覆盖模型 = 继承本会话模型** + 显式 `effort=max`（B94 W5 已接受的 R8 偏离，本棒沿用并在台账登记）。

---

## 6. 验收判据（控制器亲跑）

| 门禁 | 期望 |
|---|---|
| `flutter analyze`（apps\desktop） | 逐字 `No issues found!` |
| desktop 全量测试 | **1912 + N**（N = 三棒真实新增用例数；控制器亲跑后回填，**脚本期望值按实测对齐，不许放宽阈值**，坑 254 / 236） |
| `packages\core_data` / `core_db` / `core_domain` / `core_sync` | **492 / 238 / 110 / 177** 逐字不变（本棒 `packages\` 零改动） |
| 越界比对 | `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`（新文件须在门禁 `$patterns` **精确登记**） |
| 760 宽英文态余量 | ≥ 1.00 px（`test\b14_tab_scale_test.dart`）—— **不得放宽阈值** |
| 候选包 | `release\_candidate-1.2.24\fluxlog-Setup-1.2.24.exe`（旧候选包**改名归档**，不删，R4）；**`release\` 顶层 exe 仍 = 1（1.2.23）**；站内仍 1.2.23 ⇒ `SITE_VERSION_CHECK=PASS` |
| 装机真机 | 静默安装 → 抓帧证明 U1（历史月无黑框）/ U2（跨日垂直对齐）/ U3（下拉可选小时分钟、无持续时间与清除时刻按钮）/ U4（英文态无中国传统节日） |
| 鉴别力自证（R5） | 每棒至少一条**红样本**（改坏实现 → 判据必红）＋恢复后绿样本日志 |

**红线**：门禁判据过期只**对齐实测基线**，**不得**放宽任何数量、阈值或判红规则。白名单只**精确登记**新文件路径。

---

## 7. 风险与已知坑

| # | 风险 | 对策 |
|---|---|---|
| 1 | 加高格高 ⇒ 月历更高，窄视口溢出 | `CalendarMonthView` 外面已有 `SingleChildScrollView` 兜底；worker 必须实测三档密度都**零 RenderFlex 溢出** |
| 2 | 删掉 `plan-detail-duration` / `plan-detail-start` / `plan-detail-end` / `plan-detail-clear-time` 四个 key ⇒ 既有测试必红 | W2 先 grep 全 `apps\desktop\test\` 找引用点，逐个更新（**只改断言，不改语义**） |
| 3 | 详情窗控件变多 ⇒ `AlertDialog(scrollable: true)` 在 release 模式**静默裁剪**溢出（坑 274） | 抓帧前先滚轮下滚；弹窗高度预算由 W2 复核（删掉两个步进行 + 总时长行后净减高度） |
| 4 | 门禁 `OUT_OF_SET` 因新测试文件判红（坑 254） | 控制器在三棒收工后**精确登记** `$patterns`，再复跑整轮 |
| 5 | 英文态过滤节日 ⇒ 用户在中文态关掉的农历节日偏好被清空 | 偏好映射**保持 25 key**（D7），只过滤显示列表；W3 必须有断言兜住 |
| 6 | 改 `density_profile.dart` 影响别的页面 | W1 grep `calendarCellExtent` 全部引用点，确认只影响月历格；越界即回报 |
| 7 | 同 workspace 三个 worker 抢测试缓存（坑 270 / 256） | **严格串行**派工（W1 → W2 → W3），构建与测试同样串行 |

---

## 8. 进度台账（**只有控制器能打勾**，R6）

- [x] W1 派工书落盘并派工
- [x] W1 收工：日历格去框 + 格高与垂直对齐（**控制器盘上复核**）
- [x] W2 派工书落盘并派工
- [x] W2 收工：详情窗起止下拉 + 删持续时间/清除时刻（**控制器盘上复核**）
- [x] W3 派工书落盘并派工
- [x] W3 收工：英文态隐藏中国传统节日（**控制器盘上复核**）
- [x] 门禁白名单精确登记 → 全量门禁 PASS
- [x] 候选包重出（1.2.24）+ 静默装机 + 真机抓帧取证（U1/U2/U3/U4 四条像素证据）
- [x] 收口：台账 §51 + `AGENTS.md` §5 新坑 + §7.20 + `docs\handoff-b96-20261215.md` + 本计划复选框
