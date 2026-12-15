# B90-W2 派工书：日历页去掉「本月 / 要补的 / 图例」+ 当日计划列表

> 批次：**B90**（用户 2026-12-14 新提三条需求中的第 3 条）
> 本派工书只覆盖需求 3。需求 1、2（提醒开关 + 循环起止日期）由 **W1** 负责，见 `docs\b90-reminders-recurring-dates-dispatch.md`。
> **W2 必须串行在 W1 完成之后开始**（两者都会改 `l10n_keys.dart` / `l10n_harness.dart` / `l10n_base_test.dart`）。
> 控制器写集：`docs/`、`reports/`、`tools/`、`AGENTS.md`。**apps/** 与 **packages/** 只能由 worker 改。

---

## 0. 目标（用户原话第 3 条，逐字）

> 「日历界面，去除本月、要补的、图例模块。默认显示当日添加到计划中的列表，切换日期，则显示该日期的列表。」

**版式已由用户 2026-12-14 拍板**：**月历网格保留在主区，当日计划列表加在网格下方**（不是「列表取代网格」，也不是「列表为默认视图、网格可切换」）。

---

## 1. 硬约束（与 W1 同款 C1–C9）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动，最后用 `git status --porcelain=v1 -uall` 逐行自查并在回报里贴出。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`、`tools/**`、`apps/desktop/pubspec.yaml`、根 `pubspec.yaml`、根 `pubspec.lock`。不写 `.ps1`。不新增依赖。 |
| C3 | **不永久删除任何文件**（R4）。处置死代码见 §3 D-5。**不 commit / push / tag / 发版 / 出包 / 上站**。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（不删），否则 OS Error 183 挂死。 |
| C6 | Flutter 镜像**进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C7 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C8 | **不动 `packages/**`**（本批口径 A 下 `packages/` 零改动）。 |
| C9 | **不动 W1 的写集**（`pages/todo_pool_page.dart`、`widgets/timeline/**`、`widgets/learning/**`、`widgets/recurring_task_dialog.dart`、`mobile/mobile_recurring_sheet.dart`、`reminders/**`、`l10n/parts/dialog.dart`、`l10n/parts/common.dart`、`mobile/mobile_strings.dart`）。 |

---

## 2. 现状（控制器 + 只读探查于 2026-12-14 勘察，行号可能有偏移，**以实际代码为准**）

### 2.1 三个模块 = 右栏的三个小节（同一个文件）

`apps/desktop/lib/src/widgets/calendar_side_rail.dart`（B87 新建，17,426 B）里的 `CalendarSideRail`：

| 模块 | 实现 | 标题 getter |
|---|---|---|
| 本月 | `_monthSection` :90-167（`:72` 挂载） | `calendarRailTitleMonth`（中文「本月」） |
| 要补的 | `_todoSection` :173-218（`:76` 挂载） | `calendarRailTitleTodo`（中文「要补的」） |
| 图例 | `_legendSection` :297-338（`:80` 挂载） | `calendarRailTitleLegend`（中文「图例」） |

⇒ **三段就是整个 `calendar_side_rail.dart` 文件**。

### 2.2 日历页骨架

`apps/desktop/lib/src/pages/calendar_page.dart`（`Scaffold`/`AppBar` 由 `LedgerShell` 承担）：

```
SingleChildScrollView (:63)
└─ Column (:64)
   ├─ DateBar (:68)                       ← 读 selectedDateProvider，随选中日变化
   ├─ Row 页头 (:70-126)  ← 标题 + 月份副标题 + 上月/下月/今天三个按钮
   └─ summary.when(...) (:128-202)
       └─ LayoutBuilder (:151)
           ├─ CalendarMonthView(month, days, today, onPickDay) (:153-158)   ← 42 格月历网格（纯展示）
           ├─ CalendarSideRail(...) (:161-166)                              ← 三模块在这里
           └─ 并列 / 堆叠判定 (:167-199)：available < 420+240 ⇒ 堆叠，否则 rail 宽 240..300
```

- `selectedDateProvider`（`providers.dart:180-182`，`StateProvider<String>`，初值 = `todayProvider`）= **选中日唯一真源**。
- `_pickDay`（`calendar_page.dart:234-245`）写 `selectedDateProvider` 后**立刻调 `onDayPicked`**；
  壳内 `onDayPicked` = `() => setState(() => _nav = ShellHost.kTodayNavId)`（`apps/desktop/lib/src/app.dart:375-377`）
  ⇒ **点月历格子会把用户弹回今日页**（与新需求冲突）。
- `_month`（`calendar_page.dart:43`）= 视图月份，与选中日解耦；`_goToday`（`:220-226`）**只挪视图、不改选中日**。

### 2.3 「当日列表」的数据源（现成，零新查询）

| 符号 | 位置 | 说明 |
|---|---|---|
| `planItemsProvider` | `apps/desktop/lib/src/providers.dart:193-196` | `StreamProvider<List<PlanItemData>>`，**绑定 `selectedDateProvider`** → `planItem.watchByDate(date)`；注释 `:192`「当日计划条目（含习惯回填行），已按收口沉底+优先级权重+创建时间排好序」 |
| `PlanItemRepository.listByDate` | `packages/core_data/lib/src/repositories.dart:315-318` | 按 `plan_item.date` 查，未删 |
| `PlanItemData` | `packages/core_db/lib/src/connection.g.dart:4054-4157` | 字段含 `date` / `title` / `plannedStart` / `plannedEnd` / `status` / `sourceType` / `sourceId` / `sourceTodoId` / `isHabitRef` / `originRef` |
| `PlanSourceType` | `packages/core_domain/lib/src/enums.dart:549-563` | manual / todo / habit / project / increment（**五值 CHECK 冻结**） |
| `origin_ref` | `connection.g.dart:4121-4132`（v9 新增） | 细分来源：`recurring:<taskId>` = 循环任务物化；`learning:<materialId>:<sectionId>` = 学习加入计划；空 = 手工/待办/习惯回填 |

### 2.4 移动端

**移动端没有日历页**（`apps/desktop/lib/src/mobile/**` 无 calendar 页面）⇒ **不动 `mobile_strings.dart`**。

### 2.5 l10n 现状

- 右栏专属 key **21 个**：16 getter（`calendarRailTitleMonth/Todo/Legend`、`calendarRailLabelGap/Streak`、`calendarRailRateUnit`、`calendarRailReasonNothing`、`calendarRailShapeFilled/Empty/GapLine/Today`、`calendarRailMeaningFilled/Empty`、`calendarRailActionFill/Review`、`calendarRailNoGaps`）+ 5 method（`calendarRailDays/GapDate/MissingChannels/DetailPlans/MoreDays`）。
- 声明 `apps/desktop/lib/src/l10n/parts/calendar.dart`（抽象 + zh + en 三处）；常量与 `byGetter`/`byMethod` 登记在 `apps/desktop/lib/src/l10n/l10n_keys.dart`。
- 访问器在 `apps/desktop/test/l10n_harness.dart`；**计数常量在 `apps/desktop/test/l10n_base_test.dart:32-33`（`byGetter.length` 与 `l10nAccessors.length`）、`:48-49`（`byMethod.length`）**。
- 键前缀白名单在 `apps/desktop/test/l10n_base_test.dart:165-206`（`calendar-` 在白名单内）。
- **不能删的 key**（别处共用）：`calendarStateSealed`、`calendarStateUnrecorded`、`calendarToday`、`domainPlanLabel`/`domainBackfillLabel`/`domainReviewLabel`/`domainMoodLabel`。

---

## 3. 控制器裁决（**已拍板，worker 不得推翻**）

### D-1 「图例」的范围 = **只删右栏第三段**

用户点的三个名字（「本月」「要补的」「图例」）与右栏三段的标题**一一对应**。
月视图底部那条形状说明带（`calendar_month_view.dart:135 _legend`，key `calendar-legend`）**没有标题**，不是「图例」⇒ **保留不动**。

### D-2 口径 = **A：计划日期落在当天**（`plan_item.date == 选中日`）

- 用户后半句「切换日期，则显示该日期的列表」明确指向 A。
- A 有现成 provider（`planItemsProvider`）、现成索引、现成排序 ⇒ **`packages/` 零改动、零新查询**。
- **不做**「按 `created_at`（添加动作发生日）」的口径 B —— 那要新增查询与索引、动 `packages/core_db` 的 schema 与迁移版本。

### D-3 点月历格子**不再跳回今日页**

`_pickDay` 只写 `selectedDateProvider`，**不再调用 `onDayPicked`**；`app.dart:375-377` 的 `onDayPicked` 回调随之改为不再导航（保留参数或改 `null`，二者都可，**必须二选一并保持编译通过**）。
⇒ `apps/desktop/test/calendar_page_test.dart:120` 与 `:197` 里 `find.byType(CalendarPage)` `findsNothing` 的断言**必须改成**「页面仍在 + 列表已换成那一天」。**这两个用例是预期必红的旧判据，按新契约改写，不许放宽成恒真断言。**

### D-4 版式 = 单列

```
DateBar
页头（标题 + 月份副标题 + 上月 / 下月 / 今天）
CalendarMonthView（月历网格，主区，全宽）
当日计划列表（网格下方）
```

- 右栏的并列 / 堆叠判定（`calendar_page.dart:167-199`）随右栏一起删。
- `AppTokens.calendarRailMinWidth`（`:93`）/ `calendarRailMaxWidth`（`:99`）变成死常量 ⇒ **保留不删**（R4）。
- `CalendarMonthTally.gapDays`（`calendar_month_view.dart:296`）与 `CalendarGapDay`（`:365`）变成死代码 ⇒ **保留不删**；`CalendarMonthTally` 本体仍被月视图 `_summaryLine` 使用，**不得删**。

### D-5 死代码处置（R4 合规）

本批后 `apps/desktop/lib/src/widgets/calendar_side_rail.dart` 与 `apps/desktop/test/calendar_side_rail_test.dart` **无人引用**。

- **首选**：**可恢复删除**（进回收站）—— 顶层**单条**命令、命令内只放字面量绝对路径：
  `rm -- "F:\soft\00selfmade\fluxlog\apps\desktop\lib\src\widgets\calendar_side_rail.dart" "F:\soft\00selfmade\fluxlog\apps\desktop\test\calendar_side_rail_test.dart"`
- 若该通道被本地策略拒绝 ⇒ **改名归档**：`calendar_side_rail.dart.superseded-b90`、`calendar_side_rail_test.dart.superseded-b90`（改名后测试文件不再被收集，跑测试不受影响）。
- **严禁**：`Remove-Item -Recurse -Force`、清空回收站、任何绕过本地策略的写法（R4：永久删除一律禁止）。
- **必须在回报里写明实际用了哪条通道。**
- 连带效果：该测试文件的用例**不再计入 desktop 用例数**（约 15 例），回报里要写清「本批 desktop 用例净变化 = 新增 − 删除」。

### D-6 l10n：**右栏 21 个 key 全部保留不删**

- 先例：B18「展示口径收紧，数据层与 l10n getter 全部保留」；R4 不删。
- ⇒ `l10n_base_test.dart` 的三个计数常量（`byGetter.length` / `l10nAccessors.length` / `byMethod.length`）**因右栏 key 不变**；`l10n_harness.dart` 的 16 条右栏访问器**不删**。
- **新增**「当日计划列表」的标题 / 空态 key，**前缀必须以 `calendar-` 开头**（白名单强制）；新增后要**同步改** `l10n_base_test.dart:32-33` 的两个计数，并在 `l10n_harness.dart` 补访问器。
- ⚠️ **所有计数必须从盘上现读**：W1 已新增过 l10n key，**不得沿用任何历史数字**（包括本派工书里出现的任何数字）。开始前先读 `apps/desktop/lib/src/l10n/l10n_keys.dart` 与 `apps/desktop/test/l10n_base_test.dart` 的当前值。

### D-7 列表内容与形态

- 新 widget：`apps/desktop/lib/src/widgets/calendar_day_plan.dart`（新文件），读 `planItemsProvider`。
- 每行（一条 `PlanItemData`）显示：**标题**、**时段**（`planned_start`–`planned_end`，无 `planned_start` 时显示「未排时段」）、**来源标签**（按 `source_type` + `origin_ref` 区分：手工 / 待办拉入 / 习惯回填 / 学习加入 / 循环任务 / 项目 / 增量）、**完成状态**。
- 列表**只读展示**：本批**不加**勾选、编辑、拖拽、右键菜单等交互。
- 控件 key（供测试定位）：`calendar-day-plan-title`、`calendar-day-plan-empty`、`calendar-day-plan-item-{planItemId}`。
- 空态：该日无计划条目 ⇒ 显示空态文案。
- 标题措辞要**口径自明**（例如「12 月 14 日的计划」而不是「当日添加」），避免与「添加动作发生日」混淆。

### D-8 移动端不动

`apps/desktop/lib/src/mobile/**` 零改动。

---

## 4. 写集表（**只有这些文件可以改**）

| # | 路径 | 预期改动 |
|---|---|---|
| S1 | `apps/desktop/lib/src/pages/calendar_page.dart` | 删右栏与并列/堆叠判定；`_pickDay` 不再导航；插入当日列表 |
| S2 | `apps/desktop/lib/src/widgets/calendar_day_plan.dart` | **新文件**：当日计划列表 widget |
| S3 | `apps/desktop/lib/src/app.dart` | `onDayPicked` 不再跳今日页 |
| S4 | `apps/desktop/lib/src/l10n/parts/calendar.dart` | **只新增**当日列表的 getter（抽象 + zh + en 三处同改）；右栏的 21 个 key **不删不改** |
| S5 | `apps/desktop/lib/src/l10n/l10n_keys.dart` | **只新增**当日列表的 key 常量 + `byGetter` 登记；右栏的**不删** |
| S6 | `apps/desktop/test/l10n_harness.dart` | 新增当日列表的访问器；右栏 16 条**不删** |
| S7 | `apps/desktop/test/l10n_base_test.dart` | 同步新增 key 带来的计数变化；方法名白名单若涉新方法也要同步 |
| S8 | `apps/desktop/test/calendar_page_test.dart` | 改写 `:120` / `:197` 两条旧判据（按 D-3） |
| S9 | `apps/desktop/test/calendar_day_plan_test.dart` | **新文件**：当日列表用例 |
| S10 | `apps/desktop/lib/src/widgets/calendar_side_rail.dart` | 按 D-5 处置（可恢复删除 或 改名归档） |
| S11 | `apps/desktop/test/calendar_side_rail_test.dart` | 按 D-5 处置（可恢复删除 或 改名归档） |
| S12 | `reports/b90/**` | **自验日志与产物**（允许写） |

**写集外零改动。** 特别地：`packages/**`、`widgets/calendar_month_view.dart`、`theme/app_tokens.dart`、
`widgets/timeline/**`、`widgets/learning/**`、`pages/todo_pool_page.dart`、`reminders/**`、
`mobile/**`、`AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`、`tools/**` **一律不得碰**。

---

## 5. 行为契约（验收判据，逐条可测）

1. 日历页**不再出现**「本月」「要补的」「图例」三个标题文本（`find.text('本月')` / `find.text('要补的')` / `find.text('图例')` 在日历页 `findsNothing`）；英文态同理（`'This month'` / `'To fill'` / `'Legend'` findsNothing）。
2. 日历页**仍然显示月历网格**（`month-grid` key 存在，42 格可点）。
3. 网格**下方**出现当日计划列表（`calendar-day-plan-title` key 存在），且位置在网格之后。
4. 列表内容 = `selectedDateProvider` 当天的 `plan_item`：造 3 条不同日期的条目，切到某天后列表**只**显示那天的条目。
5. 切日期的方式：**点月历格子**后，页面**仍停在日历页**（不再跳今日页），列表立刻换成该日的条目。
6. 日期条 `‹` / `›` 切换后，列表同步变化（`DateBar` 读写 `selectedDateProvider`，天然满足，但要有用例覆盖）。
7. 该日无条目时显示空态（`calendar-day-plan-empty` 存在），不显示空标题。
8. 英文态下标题 / 空态随 locale 变，中文一处不残留。

---

## 6. 单测要求

| 组 | 文件 | 至少覆盖 |
|---|---|---|
| T1 | `apps/desktop/test/calendar_day_plan_test.dart`（新） | 列表渲染当天条目；不同日期切换后内容替换；空态；来源标签；完成状态；英文态 |
| T2 | `apps/desktop/test/calendar_page_test.dart`（改） | ①改写 `:120` / `:197`（页面不跳走 + 列表换成那天）；②三模块标题 findsNothing；③网格仍在且列表在其下 |
| T3 | `apps/desktop/test/l10n_base_test.dart`（改） | 计数常量与实际 key 数一致 |

> 被 D-5 处置掉的 `calendar_side_rail_test.dart`（约 15 例）**不再计入**用例数，回报里写清净变化。

---

## 7. worker 自验（W1–W7）

| # | 命令 | 期望 |
|---|---|---|
| W1 | `flutter analyze`（cwd=`apps/desktop`） | stdout 逐字 `No issues found!` |
| W2 | `flutter test --reporter compact`（cwd=`apps/desktop`） | 全绿；报出**确切用例数**（W1 收口基线见 W1 回报，本批还要减去 D-5 处置掉的用例数） |
| W3 | `flutter test test/calendar_day_plan_test.dart --reporter expanded` | 逐例通过 |
| W4 | `flutter test test/calendar_page_test.dart --reporter expanded` | 逐例通过 |
| W5 | 形态自查（改动 Dart 的行尾 / BOM / `print(`） | LF、无 BOM、`print(`=0 |
| W6 | `git status --porcelain=v1 -uall` | **逐行**对照写集表 S1–S12，无越界 |
| W7 | `git diff --stat` | 只有 S1–S12 的文件 |

- 跑 W1/W2 前先按 **C5** 挪走 `apps/desktop/build/test_cache/build`。
- stdout 与 stderr **都要落盘**到 `reports/b90/`。
- **门禁实参**：回报里必须写明 `-ExpectDesktopTests <W2 实测数>`。

---

## 8. 回报格式（严格照抄这五节）

1. **实际改动文件清单**：路径 / 字节数 / sha256 前 16 / 形态（LF、BOM、`print(` 计数）。
2. **写集外零改动**：`git status --porcelain=v1 -uall` 完整输出 + HEAD sha。
3. **W1–W7 逐条**：命令 / 退出码 / 逐字关键行（测试给最终计数行）。
4. **契约逐条对照**：§5 的 1–8 条各一句「已满足 / 未满足（原因）」。
5. **未做 / 未验证 / 已知限制 / 踩到的坑**，其中必须包含：**D-5 实际用了哪条处置通道**、
   **desktop 用例数的净变化（新增 − 删除）**、**l10n 三个计数从盘上读到的真实值**。

> 复选框由**控制器**打，worker 不要改 `docs/`。
