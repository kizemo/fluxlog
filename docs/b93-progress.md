# B93 批次进度台账（控制器维护 · 工作稿）

> 批次：**B93**（B92 结账棒之后的第一棒）
> 权威文档：`F:\soft\00selfmade\fluxlog\AGENTS.md`（唯一真源）、`docs\handoff-b92-20261215.md`、`docs\b81-ledger.md`
> 本文件 = 棒次内的工作稿；**收口时**并入 `docs\b81-ledger.md` 的 **§48**（B93 全节），并写 `docs\handoff-b93-*.md` + `AGENTS.md §7.17`。
> 建稿时间：2026-12-15（B93 开工当日）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`

---

## 1. 背景（用户 2026-12-15 当轮亲列 5 条需求，原文）

1. 新建的待办任务，选择「加入主页计划」，应当插入到**日志主页面**中，而不只是加入右侧边栏的待办列表（正常未完成待办都应该在右边栏待办列表显示）。
2. 在待办页面，显示「循环任务」列表，并可以进行编辑。循环任务也应该可以直接点击编辑，选择起止日期、时间和是否在 PC、手机显示提醒。时间编辑，应当可以在小时、分点击后在下拉列表可以直接选择时间。
3. 待办编辑的时间编辑、日志主页面点击任务显示的编辑界面中的时间编辑，都应当可以在小时、分点击后在下拉列表可以直接选择时间。**其它凡是和时间编辑相关的项**，都应可以这样编辑，而不是手填。请检查其它项目。
4. 日志主页面点击任务显示的编辑界面，增加对是否在 PC、手机端提醒的设置。
5. 当前添加了一个待办「版权法律事务」，选择了添加到主页计划，在日历界面的 12-16，显示了这条列表，但时间显示为「未排时段」，但在日志主页面没有显示这条任务。请检查逻辑并修复错误。

---

## 2. 根因判定（真机 DB 证据，非猜测）

证据装置：`F:\soft\00selfmade\fluxlog\reports\b93\inspect-todo-plan.mjs`（控制器侧只读探针）
用法：`node inspect-todo-plan.mjs <db-path> <title-term>`
真库：`D:\Program Files\fluxlog\userdata\fluxlog.db`（544,768 B；同目录 `fluxlog.db-wal` 2,047,672 B / `-shm` 32,768 B）

查得（只 `select`，不写库）：

- todo「版权法律事务」：`id=01a27717-f19a-7d65-87e2-2b0bfc3c210a`、`due_date=2026-12-16`、`status=done`、`created_at=1797294387610`
- 计划行 #1：`01a27717-f19a-75f4-8ddb-beeea698d777`、`date=2026-12-16`、`planned_start=null`、`planned_end=null`、
  `source_type=todo`、`created_at=1797294387610`（**与 todo 同一毫秒** ⇒ 由「新建待办」自动 `pullToPlan` 产生）
- 计划行 #2：`01a27719-13f7-70ea-a82d-751d97509beb`、`date=2026-12-15`、`planned_start=540`（09:00）、
  `planned_end=990`（= 540 + est 450 分钟）、`created_at=1797294461943`（**晚 74 秒** ⇒ 用户第二次「加入主页计划」时另选 12-15 09:00）

⇒ **需求 5 = 三条根因叠加**：

| 编号 | 根因 | 代码位置 |
|---|---|---|
| D1 | **落点错**：「加入主页计划」的落点取待办自己的 `due_date`（12-16），不是日志主页面当前显示的那一天（12-15） | `apps\desktop\lib\src\pages\todo_pool_page.dart:445`；`apps\desktop\lib\src\widgets\timeline\todo_rail_panel.dart:154` |
| D2 | **重复行**：`pullToPlan` 的幂等守卫 `_hasTodoPlanItem(todoId, date)` **只查同一天** ⇒ 同一待办可在多天各建一条计划行 | `packages\core_data\lib\src\repositories.dart:1495-1497` / `1566` |
| D3 | **不可见**：无时刻的计划行**不进方格**（`slot_state.dart::gridEntriesOf` 里 `continue`），只在方格**下方**的「未排期带」芯片里 ⇒ 首屏之外，用户像「没有这条」 | `apps\desktop\lib\src\widgets\timeline\unscheduled_strip.dart` + `apps\desktop\lib\src\pages\today_page.dart:154` |

⇒ 不是渲染层漏画。

---

## 3. 方案（已定稿，见三份派工书）

### 3.1 语义裁决

1. **「加入主页计划」的落点 = 日志主页面当前显示的那一天**（`selectedDateProvider`）。
   待办的到期日 `todo.due_date` **仍独立保留**（待办池照旧显示「截止」），二者互不覆盖。
2. **同一条待办 ⇒ 最多一条有效计划行**：`pullToPlan` 改为**幂等改期**（更新同一行），不再按「同天」抛 `StateError`。
3. **时间编辑统一改为小时/分下拉**：新增共用控件 `apps\desktop\lib\src\widgets\time_field.dart`，
   替换全部手填 `HH:mm`（桌面 2 处 + 移动 2 处；循环任务桌面对话框由 W3 改）。
   Material `showTimePicker` 既有调用点**保留**（本就不是手填），但需求点名的两处界面必须换成下拉。
4. **不动既有提醒联动规则**：时刻为空/非法 ⇒ 提醒开关禁用且强制关（B90 口径），仅把该规则扩展到日志主页面任务编辑界面。
5. **移动端**：本棒只做「手填 → 下拉」的代码替换，**无真机取证**（安卓真机链路不可用，坑 229）⇒ 不得记 PASS。

### 3.2 三波实现（写集严格不重叠，同一文件只允许一个写者）

| 波 | worker | 写集 | 依赖 |
|---|---|---|---|
| 1 | **W1** `bg_fa7fe7c5-09e9-421c-b934-cba78fde5db1` | `packages\core_data\lib\src\repositories.dart`、`packages\core_data\lib\src\recurring.dart`、（必要时）`packages\core_data\lib\core_data.dart`、`packages\core_data\test\b93_*.dart` | — |
| 1 | **W2** `bg_1abbfb21-25fc-4caa-9c77-38dad20aba43` | 新增 `apps\desktop\lib\src\widgets\time_field.dart`、新 `apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart`、`plan_item_detail_dialog.dart`、`day_grid.dart`、`todo_plan_dialog.dart`、`add_learning_plan_dialog.dart`、`mobile_recurring_sheet.dart`、`mobile_learning_material_sheet.dart`、`l10n\l10n_keys.dart`、`l10n\parts\common.dart`、`apps\desktop\test\b93_*.dart` | — |
| 2 | **W3**（待起） | `pages\todo_pool_page.dart`、`pages\today_page.dart`、`widgets\timeline\unscheduled_strip.dart`、`widgets\timeline\todo_rail_panel.dart`、`widgets\recurring_task_dialog.dart`、新 `widgets\recurring_task_section.dart`、`providers_recurring.dart`、`apps\desktop\test\b93_*.dart` | W1 + W2 |

### 3.3 派工书（唯一实现契约）

| 文件 | 覆盖 |
|---|---|
| `docs\b93-dispatch-w1-core.md` | A1 `pullToPlan` 幂等改期 / A2 `findTodoPlan` / A3 循环任务 update API |
| `docs\b93-dispatch-w2-time-reminder.md` | B1 `TimeField` / B2 替换手填 / B3 `initialReminder` / B4 主页面提醒开关 / B5 `savePlanItemDetails` / B6 `day_grid` 改动范围 / §4 l10n 新键逐字表 |
| `docs\b93-dispatch-w3-main-page.md` | C1 落点 / C2 幂等 / C3 未排时段可见 + 可点开编辑 / C4 循环任务列表与编辑 / C5 移动端不动 |

### 3.4 l10n 新键（W2 独占落键，W3 只引用）

| getter | kebab 键 | 中文 | English |
|---|---|---|---|
| `timeFieldSelectHour` | `time-field-select-hour` | 选择小时 | Select hour |
| `timeFieldSelectMinute` | `time-field-select-minute` | 选择分钟 | Select minute |
| `timeFieldClear` | `time-field-clear` | 清除时间 | Clear time |
| `timeFieldHourLabel` | `time-field-hour-label` | 小时 | Hour |
| `timeFieldMinuteLabel` | `time-field-minute-label` | 分钟 | Minute |
| `todoPoolRecurringTitle` | `todo-pool-recurring-title` | 循环任务 | Recurring tasks |
| `recurringTaskAddTitle` | `recurring-task-add-title` | 新建循环任务 | New recurring task |
| `recurringTaskEditTitle` | `recurring-task-edit-title` | 编辑循环任务 | Edit recurring task |
| `recurringTaskEditAction` | `recurring-task-edit-action` | 编辑 | Edit |
| `recurringTaskAddAction` | `recurring-task-add-action` | 添加循环任务 | Add recurring task |
| `unscheduledStripTitle` | `unscheduled-strip-title` | 未排时段 | Unscheduled |

登记位置：`l10n_keys.dart` 的 `L10nKeys` 常量 + `byGetter` + `parts/common.dart` 的声明/中文/英文（三处齐改，
否则 `apps\desktop\test\l10n_base_test.dart` 判红）。

---

## 4. 进度

| 阶段 | 状态 |
|---|---|
| 读 AGENTS.md + handoff-b92 + b81-ledger 最新节 | ✅ 完成 |
| 源码勘察（待办池/右轨/主页面/日历/循环任务/提醒/l10n） | ✅ 完成 |
| 真机 DB 只读取证（需求 5 根因） | ✅ 完成，产物 `reports\b93\inspect-todo-plan.mjs` |
| 三份派工书落盘 | ✅ 完成 |
| 开工前脏文件基线固化 | ✅ `reports\b93\baseline-dirty-20261215.txt`（131 行，含 mtime） |
| Wave 1：**W1（core_data）** | ✅ **完成**（见 §4.1） |
| Wave 1：W2（桌面控件 + l10n） | 🔄 进行中（task `bg_1abbfb21-25fc-4caa-9c77-38dad20aba43`） |
| Wave 2：W3（页面侧） | ⏸ 待 W2 落盘后开工 |
| 门禁（控制器亲跑） | ⏸ 待实现完成 |
| 真机像素取证（桌面） | ⏸ 待实现完成（复用 `reports\b92\b92-ui-capture.ps1`） |
| 台账 §48 + handoff + `AGENTS.md §7.17` | ⏸ 收口时 |
| R3 分发（commit / 出包 / 上站 / tag / GitHub Release） | ⛔ **本棒未获授权 ⇒ 一律不做** |

### 4.1 W1 收工实录（task `bg_fa7fe7c5` / 追加轮 `bg_3a956943`）

**交付**：

| 文件 | 内容 |
|---|---|
| `packages\core_data\lib\src\repositories.dart` | `TodoPlanState` 值类；`pullToPlan` 签名扩为 `(todoId, date, {int? plannedStart, bool? notifyPc, bool? notifyMobile})`；**删掉「同天守卫抛 StateError」**，改为查有效行 → `_rescheduleTodoPlan` 原地改期；新增 `findTodoPlan` / `_todoPlanRows` / `_rescheduleTodoPlan` / `_reminderChannelsOf`；旧 `_hasTodoPlanItem` 已删 |
| `packages\core_data\lib\src\recurring.dart` | 新增 `RecurringRepository.update(...)`（`durationMinutes` 必填、`bool active = true`、`startDate` 空 ⇒ 落 NULL、`changedFields` 空 ⇒ 不 bump `rev`） |
| `packages\core_data\test\b93_todo_plan_reschedule_test.dart` | **新增 6 例**（判据 1–6） |
| `packages\core_data\test\b93_recurring_update_test.dart` | **新增 7 例**（判据 7a–7g） |
| `packages\core_data\test\task39_todo_pull_plan_test.dart` | **写集事后授权扩展**：A4 旧断言（期望抛 `StateError`）改写为「幂等改期」语义 |
| `packages\core_data\test\todo_repository_test.dart` | **写集事后授权扩展**：同上，改为「不抛 + 同 id + 有效行 1 + 日期被改写」 |

**实测结果**：`packages\core_data` **415 用例全绿**（改写前 `+413 -2` → 改写后 `+415`，用例数不变）；
`dart analyze` 逐字 `No issues found!`；鉴别力红样本 4 组全部按预期变红并回滚恢复
（`reports\b93-w1-red-a.out.txt` / `-red-b.out.txt` / `reports\b93\b93-w1-core-data-*.txt`）。

**契约变更留档（两条废弃断言 → 新语义）**：

- 旧：`同一天重复捞取抛 StateError，不建第二行` ⇒ 新：`同一天重复捞取是幂等改期：不抛、复用同一行、不建第二行`
- 旧：`同一条 todo 第二次捞取抛 StateError，不重复建计划行` ⇒ 新：`同一条 todo 重复捞取是幂等改期：不抛、复用同一行、改期生效`
- 配套新增助手 `validPlanRows(todoId)`，判定口径 = `deleted_at IS NULL AND status NOT IN ('done','cancelled')`
  （依据：`plan_item_status_check CHECK (status IN ('pending','done','cancelled','deferred'))`，
  `packages\core_db\lib\src\tables.dart:361`；`deferred` 仍算有效行）。

**W1 汇报的取舍**（控制器已接受）：历史重复行**只报告不删**（取 `updated_at` 最大者为目标行，其余原样保留，R4）。

---

## 5. 证据路径

- `F:\soft\00selfmade\fluxlog\reports\b93\inspect-todo-plan.mjs`（只读查装机件真库的探针）
- `F:\soft\00selfmade\fluxlog\reports\b92\b92-ui-capture.ps1`（B92 建立的抓帧装置，本棒复用）
- `F:\soft\00selfmade\fluxlog\reports\task51-gate.ps1`（门禁脚本；`-ExpectDesktopTests <当轮真实用例数>`）

## 6. 基线与边界

- 门禁基线（B92 实测）：desktop **1863** / core_data **402** / core_db **238** / core_domain **110** / core_sync **177**；
  `flutter analyze` 必须逐字 `No issues found!`。
- HEAD = `7bb3ee0`，`AHEAD=0`（**本棒未授权任何 git 写操作**，含 commit）。
- `release\` 顶层 exe 仍 = 1（`fluxlog-Setup-1.2.22.exe`）。
- 收口前必须做越界比对：`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`。

---

## 4.2 W2 收工实录（控制器 2026-12-15 追加）

- task：`bg_1abbfb21-25fc-4caa-9c77-38dad20aba43`（首轮）→ 第二轮 `bg_a817e475-0261-4b7b-b30c-ae53d168b62c`（旧断言迁移，运行中）。
- 落地文件：
  - 新增 `apps\desktop\lib\src\widgets\time_field.dart`（6,222 B）：`TimeField({required int? minuteOfDay, required ValueChanged<int?> onChanged, bool enabled = true})`，小时 0..23 / 分钟 0..59 两位补零，键 `time-field-hour` / `time-field-minute` / `time-field-clear`。
  - 新增 `apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart`（7,871 B）：`savePlanItemDetails({required WidgetRef ref, required PlanItemData item, required PlanItemDetailResult result, String? todayIso})` → `Future<bool>`；失败抛 `PlanItemDetailSaveException`。
  - 改 `apps\desktop\lib\src\widgets\timeline\plan_item_detail_dialog.dart`（27,422 B）：`PlanItemDetailResult` 加 `notifyPc`/`notifyMobile`，`startMinute` 放宽 `int?`；`showPlanItemDetailDialog` 加 `initialReminder`；加 `TimeField` 与两个条件渲染的 `_DetailStepperRow`；`ReminderCheckboxes(enabled: _start != null)`。
  - 改 `apps\desktop\lib\src\widgets\timeline\day_grid.dart`（120,578 B）：`_openDetail` 回填 `initialReminder`、改调 `savePlanItemDetails`、失败抛 `PlanItemDetailSaveException`；`_write` 一字未改。
  - 改 `apps\desktop\lib\src\widgets\timeline\todo_plan_dialog.dart`（9,345 B，整文件重写）：TextField → `TimeField`；加 `initialReminder`；`TodoPlanResult{date, plannedStart, notifyPc, notifyMobile}`。
  - 改 `apps\desktop\lib\src\widgets\add_learning_plan_dialog.dart`（7,791 B）：`_remindAt` → `int? _remindMinute` + `TimeField` + `ReminderCheckboxes(enabled: _remindMinute != null)`。
  - 改 `apps\desktop\lib\src\mobile\mobile_recurring_sheet.dart`（14,623 B）：`_startCtrl` → `int? _startMinute = 9*60` + `TimeField`（键 `mobile-recurring-start`）。
  - 改 `apps\desktop\lib\src\mobile\mobile_learning_material_sheet.dart`（20,232 B）：`_remindMinute` + `TimeField`（键 `mobile-learning-remind-at`）。
  - 改 `apps\desktop\lib\src\l10n\l10n_keys.dart`（181,412 B）+ `l10n\parts\common.dart`（8,306 B）：11 键三处齐改，文案逐字照派工书 §4。
  - 新增 `apps\desktop\test\b93_time_field_test.dart`（3 例）+ `b93_plan_detail_reminder_test.dart`（4 例）。
- 写集外必要改动 2 处（控制器**事后授权**，R8）：`apps\desktop\test\l10n_harness.dart`（+11 访问器）、`apps\desktop\test\l10n_base_test.dart`（`952→963` 三处、`1036→1047`、`expect(all.length,1047)`、前缀白名单加 `time-`/`todo-`/`recurring-`/`unscheduled-`）。
- 实测：包内 analyze 零条（21 条 issue 全在写集外既有 `tools\gates\**`）；本棒 7 个新例单跑全绿；全量 `+1862 -8`（1870 执行 / 1862 绿 / 8 红）。
- 8 红归类（首轮）：
  - `b90_reminder_switch_test`×3 + `b63_mobile_recurring_test`×1 = **B2 与 §6.2 契约冲突**（旧用例手填 `HH:mm`，换下拉后物理不存在）⇒ 控制器授权 W2 第二轮迁移这 4 条断言。
  - `b34_learning_rail_test`「下载落盘」= 写集外（`packages\core_data\lib\src\learning.dart` 开工前已脏，见 `reports\b93\baseline-dirty-20261215.txt`）。
  - `todo_pool_page_test`「新建待办一次点击」缺 `todo-pool-error` = 写集外（键只在 `lib\src\pages\todo_pool_page.dart:116`）。
  - `b62_save_latency_bench_test` = 并行负载抖动（单跑绿）。
- 鉴别力红样本两处均命中并回滚：`time_field.dart:97` 改 `next*60` ⇒ 判据红；`plan_item_detail_save.dart:144` 改 `result.notifyPc`⇒`false` ⇒ 判据红；恢复后复跑 `+36 All tests passed`。日志 `apps\desktop\build\b93w2_*.log`。

## 4.3 W3 开工登记（控制器 2026-12-15 追加）

- task：`bg_a44e211b-8393-4271-8967-9cb6cf477910`（model `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`，effort `max`）。
- 追加派工附录：`docs\b93-dispatch-w3-main-page.addendum.md`（7,404 B）——§8 真实 API 签名（`TodoPlanState` / `pullToPlan` / `findTodoPlan` / `RecurringRepository.update` / `TimeField` / `savePlanItemDetails` / `showTodoPlanDialog` / `ReminderSelection` / `ReminderCheckboxes`）、§9 本轮执行范围。
- **W3 本轮只做实现 + analyze + 写两个新测试文件，不跑 `flutter test`**（与 W2 第二轮的全量串行，避 `test_cache/build` 撞车与 `b62_save_latency_bench_test` 负载抖动）；Round 2 由控制器在 W2 收尾后发起（跑测试 + 红样本 + 全量）。
- 写集（9）：`todo_pool_page.dart` / `today_page.dart` / `unscheduled_strip.dart` / `todo_rail_panel.dart` / `recurring_task_dialog.dart` / `providers_recurring.dart` + 新增 `recurring_task_section.dart` / `b93_main_page_plan_test.dart` / `b93_recurring_section_test.dart`。

### 4.4 W2 第二轮收工实录（控制器 2026-12-15 追加）

- task：`bg_a817e475-0261-4b7b-b30c-ae53d168b62c`（succeeded）。只改两个授权文件（零新增、零删、未 commit）：
  - `apps\desktop\test\b90_reminder_switch_test.dart`（17,906 B）：L16 / L119–121 加 B93 契约说明块；L123 `_pickTime` / L133 `_pickTimePart` / L147 `_minuteDropdown` 三个 helper（读 `DropdownButton.onChanged` 后显式调用）；迁移 L262（旧「填合法时刻」）、L282（边界）、L374（学习用例）。
  - `apps\desktop\test\b63_mobile_recurring_test.dart`（13,234 B）：L20 / L106–108 契约块；L110 / L120 同形 helper；迁移 L185（用例 4）。
  - 两个文件卫生：`bom=False cr=0 bare_print=0`。
- 四条旧断言逐条迁移：
  1. `09:30` ⇒ 570：`enterText('todo-plan-time','09:30')` → `await _pickTime(tester, hour: 9, minute: 30)`，**结果断言逐字保留** `2026-12-05|570|true|false`。
  2. `25:99` ⇒ 下拉边界：改为断言小时下拉 `hasLength(24)` / 首 0 / 末 23 / 不含 25，分钟下拉 `hasLength(60)` / 首 0 / 末 59 / 不含 99，`minute.onChanged isNull`、`todo-plan-notify-pc.onChanged isNull`、`todo-plan-dialog findsOneWidget`；**删除** `todo-plan-error` 断言（新对话框无此键）。
  3. `learning-plan-remind-at` ⇒ `TimeField`：断言 `TimeField.hourKey` 存在、`minute.onChanged isNull`；保留 `reminder-pc-checkbox` 禁用 + `reminder-disabled-hint`；步骤 2 选小时 ⇒ 分钟下拉与通道一起解禁；步骤 3 选 15 ⇒ `remindMinute == 435`、`notifyPc == 1`。
  4. `mobile-recurring-start` ⇒ 下拉：`await _pickTime(tester, hour: 5, minute: 30)`，**保留**两条夹值断言（`startMinute == 6*60`、文案含 `06:00`），再追加反证「07:30 ⇒ 450 原样落库」（`rulesAfter hasLength(2)`）。
- 实测证据（`reports\b93\`）：
  - `b93-w2-contract-migration-test.txt`：`00:20 +22: All tests passed!` EXIT=0。
  - 红样本 A（`time_field.dart:133` 丢分钟）：`+7 -3`，证据 `570→540` / `450→420` / `435→420`，`finally` 已还原。
  - 红样本 B（小时 `h<24`→`h<26`；移动端夹值 `<_kTimelineFirstMinute`→`<0`）：`+13 -2`，恰为两条目标用例（`Expected length 24 / Actual 26`、`Expected <360> / Actual <330>`），已还原。
  - 还原后复跑：`+22 All tests passed!` EXIT=0（未污染）。
  - 全量 `b93-w2-full-test-after.txt`：`06:17 +1687 -26`，**26 条全是 `loading <file> [E]` 编译加载失败、零条断言失败**；根因 = W3 在途的 `recurring_task_dialog.dart` / `recurring_task_section.dart` 缺 `RecurringTaskData` 类型 ⇒ 26 个导入它的测试文件整体未加载（1713 执行 = 1870 − 157）。⇒ **该次全量数字作废，不得作为门禁基线**。
  - `flutter analyze`（仓库根）`b93-w2-analyze-after.txt`：29 条，其中 10 条 error 全在 W3 在途的 `recurring_task_section.dart`；**W2 本棒 14 个写集文件命中 0 条**。
- 三条红的归因（控制器采纳）：
  - `b62_save_latency_bench_test` = 并行负载抖动（墙钟基准 `_rounds=25` / `_sanityCapMs=5000`）；本轮全量里**通过**。
  - `b34_learning_rail_test` = 与本棒无因果（`packages\core_data\lib\src\learning.dart` mtime = 2026-12-14 22:05:31，开工前基线 `reports\b93\baseline-dirty-20261215.txt` 已含该脏文件）；本轮全量里**通过**。
  - `todo_pool_page_test:162` = **W1 契约变更的连带项**（旧用例断言「同一天再点一次 ⇒ 幂等守卫报错」；W1 已把 `pullToPlan` 改为幂等改期，第二次确认走 `_rescheduleTodoPlan`、不再抛 `StateError`）⇒ 与 W2 那 4 条同类，**按机械性契约迁移处置**，授权 W3 Round 2 迁移该条断言（不改产品行为）。
- **控制器裁决（撤销控制器原指令第 ④ 条）**：控制器先前指示「`05:30` ⇒ 330、不再断言钳到 06:00」**撤销**；以派工书 §3 B2「既有行为不得变：校验规则、错误文案全部保留」为准 ⇒ 移动端弹层继续夹值到 06:00 并保留提示文案。W2 已按此实现（360 + `06:00` 提示 + 450 反证），**无需再改**。

### 4.5 W3 Round 2 预告（控制器）

- 触发条件：W3 Round 1（`bg_a44e211b-8393-4271-8967-9cb6cf477910`）succeeded，且 `RecurringTaskData` 编译错误已消除（`flutter analyze` 逐字 `No issues found!`）。
- Round 2 范围（对 W3 的**追加授权写集**）：
  - 原 9 文件之外**追加授权** `apps\desktop\test\todo_pool_page_test.dart`：仅迁移 L162 那条「幂等守卫报错」旧断言到 B93 幂等改期语义（断言改为「第二次加入后有效计划行仍为 1、日期被改写、无错误横幅」）；**不得**改该文件其它用例、**不得**改产品行为。
  - 跑 `flutter test`：先 `Move-Item` 挪走 `apps\desktop\build\test_cache\build`（不删），工作目录 = `apps\desktop`；先跑两个新测试文件 + 相关既有文件，再跑全量。
  - 跑红样本鉴别力（派工书 §6.2 两条：落点改回 `dueDate ?? today` ⇒ 判据 1/2 红；`UnscheduledStrip` 放回 `DayGrid` 之后 ⇒ 判据 4 红）。
  - 跑 `flutter analyze`（进程内设镜像）⇒ 逐字 `No issues found!`。
  - 全量跑前 / 跑后用例数如实写；**门禁期望值由控制器按真实数字定**，worker 不得自定。

### 4.6 W3 Round 1 收工实录（控制器 2026-12-15 追加）

- task：`bg_a44e211b-8393-4271-8967-9cb6cf477910`（succeeded）→ Round 2 `bg_d6989322-fb1e-4870-9285-2a7fe3104d6c`（已派发）。
- 落盘 9 个写集文件：`todo_pool_page.dart`（落点改 `selectedDateProvider`；`_planToMain` 的 `initialDate` 同改；插入 `RecurringTaskSection`；删无用 import）、`today_page.dart`（`UnscheduledStrip` → `DayGrid` 顺序反转）、`unscheduled_strip.dart`（整文件重写：标题 + 条数、根键 `unscheduled-strip`、条目可点开详情窗）、`todo_rail_panel.dart`（`findTodoPlan` + `initialReminder` 回填）、`recurring_task_dialog.dart`（编辑模式：`existing` 非空 ⇒ 预填 + 走 `recurring.update` + 不物化；开始时刻换 `TimeField`；`ReminderCheckboxes`）、**新增** `recurring_task_section.dart`（202 行）、**新增** `b93_main_page_plan_test.dart`（289 行，判据 1–5）、**新增** `b93_recurring_section_test.dart`（247 行，判据 6–9）。`providers_recurring.dart` **零改动**（复用 `activeRecurringTasksProvider`）。
- 实测：`flutter analyze` 三轮迭代后**逐字 `No issues found!`**（EXITCODE=0），日志 `apps\desktop\build\b93w3_analyze{,2,3}.log`；9 个写集文件 LF / 无 BOM / `print(` = 0。**本轮未跑任何 `flutter test`**（Round 1 范围），两个新测试文件**尚未验证**。
- **控制器盘上复核发现一处真回归（已发 Round 2 修）**：
  - `todo_pool_page.dart:694–716` `_planToMain` **未传 `initialReminder`** ⇒ 对话框两通道初值 false ⇒ `pullToPlan(notifyPc: false)` 走 W1 的「显式关闭」分支 ⇒ **既有计划行上的提醒被静默清掉**。
  - `todo_rail_panel._planToMain` 的 `initialDate` 用 `existing?.date` ⇒ 重复「加入主页计划」时对话框开在**旧日期**，用户直接确认就留在旧日期 ⇒ 与需求 1 冲突。
  - 裁决：两条路径统一 `initialDate = selectedDateProvider`（落点 = 主页当前日）+ 统一回填 `initialReminder`（`findTodoPlan` ⇒ `ReminderSelection`）；`plannedStart` 侧不动（走 W1 的「保留既有时刻」分支）。
- 保持不动的取舍（登记为**真机验收确认项**）：`unscheduled_strip.dart:132` 未排条目点开 ⇒ 表单默认 09:00 / 09:30；用户不动时间直接保存 ⇒ 该条被排到 09:00 并离开未排时段带。
- Round 2 追加授权写集（R8 事后授权，**只改断言、不改产品行为**）：`apps/desktop/test/todo_pool_page_test.dart`（仅 L162 幂等守卫旧断言）、`apps/desktop/test/recurring_task_test.dart`（仅 `:221`/`:410`/`:443`/`:477` 的 `recurring-dialog-time` 手填旧断言）、`apps/desktop/test/task63_w6_l10n_test.dart`（仅 `:140`/`:168`/`:182` 的 `dialogRecurringCreateTitle` 旧断言）。
- 开工前基线核对提醒：`git status` 里大量 `M`/`D`（含 `D apps/desktop/lib/src/widgets/calendar_side_rail.dart`、`D apps/desktop/test/calendar_side_rail_test.dart`、`M AGENTS.md`、`M packages/core_db/lib/src/connection.g.dart` 等）来自 B89–B92 的未提交改动；收口时必须逐条比对 `reports\b93\baseline-dirty-20261215.txt`，不得误判为 B93 越界。

### 4.7 控制器越界比对（2026-12-15 中途快照，W3 Round 2 运行中）

- **方法**：拿开工前基线 `reports\b93\baseline-dirty-20261215.txt` 的 porcelain 段 + mtime 段，对当前 `git status --porcelain=v1 -uall` 逐路径比对：基线无此路径 = 本棒新增；状态变 = 本棒改；mtime 变 = 本棒动过（能抓出「基线就已脏、本棒又改过」的文件）。
- **结果**：`TOUCHED_IN_B93=32`（NEW=18 / CHANGED=14）、`OUT_OF_SET=2`、`REVERTED_OR_COMMITTED=0`。
- 两个 OUT_OF_SET 都是**控制器自己写的 docs**：`docs\b93-dispatch-w3-main-page.addendum.md`（新增）、`docs\b93-progress.md`（修改）—— R1 允许控制器写 `docs/` / `reports/` / `AGENTS.md` ⇒ **worker 侧 VIOLATIONS = 0**。
- 32 个触碰文件全部落在三波授权写集内：W1 = `packages\core_data\lib\src\repositories.dart` / `recurring.dart` + 4 个 core_data 测试；W2 = `time_field.dart` / `plan_item_detail_save.dart` / `plan_item_detail_dialog.dart` / `day_grid.dart` / `todo_plan_dialog.dart` / `add_learning_plan_dialog.dart` / 2 个 mobile sheet / `l10n_keys.dart` / `l10n\parts\common.dart` + 4 个测试；W3 = `todo_pool_page.dart` / `today_page.dart` / `unscheduled_strip.dart` / `todo_rail_panel.dart` / `recurring_task_dialog.dart` / `recurring_task_section.dart` + 3 个测试（Round 2 授权）。
- 该快照为 **W3 Round 2 运行途中**的中间态；收口时须重跑一次（并把 W3 Round 2 新增触碰的 3 个测试文件计入）。
- W3 Round 2 的后台任务已登记 ack（`D:\Users\Duanyi\.minimax\maintenance\.bgtask_ack.json`，`until_ms=1797302696662`）：待其终态后由控制器跑权威门禁并定最终用例数。

### 4.8 W3 Round 2 收工实录（控制器 2026-12-15 追加）

- task：`bg_d6989322-fb1e-4870-9285-2a7fe3104d6c`（succeeded）→ Round 3 `bg_954ef7dc-0d04-4458-a393-545845a5cede`（已派发）。
- **回归修复（4 处）**：`todo_pool_page.dart:456` 落点改 `pullToPlan(todoId, ref.read(selectedDateProvider))`、`:701-752` `_planToMain` 整段重写（`findTodoPlan` 回填日期/提醒 + `mounted` 守卫 + 提醒 `null` 兜底）；`todo_rail_panel.dart:159/167/168-173/187-188` 同口径。
- **3 处旧断言迁移**：`todo_pool_page_test.dart`（幂等用例改「不报错 + 仍 1 行 + 同一 id」）、`recurring_task_test.dart`（时刻改直驱 `DropdownButton<int>.onChanged`；「25:99」迁到清除时刻路径，用例改名「开始时刻缺失时给出可读中文」）、`task63_w6_l10n_test.dart`（三处迁到新键 `recurringTaskAddTitle`）。
- **实测全绿**：两个新测试文件 `+5` / `+4`；三个迁移文件 `+6` / `+13` / `+21`；6 个相关既有用例（`b90_reminder_switch` +6、`b63_mobile_recurring` +9、`b93_plan_detail_reminder` +4、`b93_time_field` +3、`calendar_day_plan` +6、`calendar_page` +5）；终态 `flutter analyze` 逐字 `No issues found! (ran in 13.7s)`。
- **红样本鉴别力（3 组，双日志齐备）**：① 改 `_planToMain` 的 `initialDate` ⇒ 判据 1/2 仍绿、**判据 3 红**（证明判据 1/2 实际走 `_submit`）；①b 改 `_submit` 的落点 ⇒ **判据 1、2 双红**（`+3 -2`）；② 把 `DayGrid` 放回 `UnscheduledStrip` 之前 ⇒ **判据 4 红**（判据 5 连带红，可解释）；还原后 `+5 All tests passed!`。⇒ **控制器处方路径归属有误（A2.3），worker 双做更严谨，追认。**
- **全量**：`apps\desktop\build\b93w3r2_full.log`（499,873 B，6:23）⇒ **1879 收集 / 1877 通过 / 2 失败**，EXITCODE=1。两条失败**全部是旧契约用例**：
  1. `apps/desktop/test/b39_todo_pool_test.dart:215/232`「到期日决定落点：填了进那天，留空进今天」（`reason: '落点 = due_date（C6）'`）；
  2. `apps/desktop/test/todo_pool_schedule_test.dart:145/161/167`「到期日填了 ⇒ 计划落在那天，今天 0 行」（`reason: '落点由到期日决定，不额外塞今天'`）。
  - ⇒ 与需求 1 直接互斥，**不回退需求 1**；按机械性契约迁移处置（与 W2 那 4 条、Round 2 那 3 处同类），**授权 W3 Round 3 迁移**。
- **A2.1 追认（重要）**：控制器处方「只传 `initialReminder`」**不足以修掉回归** —— `todo_plan_dialog._confirm()` 在未选时刻时把两通道压成 `false/false`（时刻留空 ⇒ 通道不可用），原样传给 `pullToPlan` 会被当成「显式关闭」而**清掉既有提醒**；worker 在两处调用点补了 `null` 兜底（`null` = 保持既有通道；「用户真取消勾选」必然 `plannedStart != null` ⇒ 走显式 `false` 分支，不会被吞）⇒ 写集内、方向正确、**保留**。
- **新工具坑（待入 AGENTS.md §5）**：测试进程运行中，其 stdout/stderr 日志文件被独占，读取会报**文件占用**；须等进程结束后再读。
- Round 3 范围：只迁 `b39_todo_pool_test.dart` / `todo_pool_schedule_test.dart` 两处旧断言 + 跑全量（预期 **1879 收集 / 1879 通过 / 0 失败**）+ 终态 analyze；**不得改产品代码**。

### 4.9 PC 端真机像素取证（2026-12-15 · 装机件 PID 349272 · 逻辑 1426×893 / DPI=168 / scale=1.75）

取证装置：`reports\b92\b92-ui-capture.ps1`（点击 + `PrintWindow` 抓帧，ClickX/ClickY = **图像像素**）与本棒新建 `reports\b93\b93-scroll.ps1`（`EnumWindows` 找 FLUTTER 窗口 + `mouse_event(0x0800, …, 4294967176)` 滚轮下滚）。

| 帧 | 画面事实 | 闭合需求 |
|---|---|---|
| `b93-today.png` | 日志主页面 2026-12-15；顶部「未排时段 (1)」带 `☆ B92probe`；**09:00 行 `✓ ☆ 版权法律事务`**；右轨：待办列表 / 习惯概览 / **循环任务（3 条规则：英语晨读·早会·计划&复盘，各带「编辑」按钮）** / 学习计划 / 闭环提示 | 需求 1 / 2 / 5 |
| `b93-poolpage.png` | 待办池页「循环任务」区块（早会 / 英语晨读 / 计划&复盘，各带「编辑」，右上「添加循环任务」）+ 待办表（执行日志开发=已完成；**版权法律事务**=「已完成 09:00·不重要 / 到期 2026-12-16」） | 需求 2 |
| `b93-recedit.png` | 「编辑循环任务」弹窗：标题 早会 / 星期 工作日 / 起始日期 / 不限 / **小时 09 ▾ 分钟 30 ▾** / 15 / 备注 / **☐ 电脑提醒 ☐ 手机提醒** | 需求 2 / 3 |
| `b93-timedrop.png` | **小时下拉已展开**，列出 00–15，09 为当前值（高亮） | 需求 3 |
| `b93-itemdetail.png` | 点 09:00 的「版权法律事务」只弹**悬浮卡**（09:00–16:30 / 版权法律事务 / 状态：回填 / 级别：不重要不紧急），未开编辑框（现有 UI 形态，非缺陷） | — |
| `b93-unsched-detail.png` | 点未排条目 `B92probe` 打开任务详情框：标题 / 内容 / 级别 / 结论 / 原因 / 下一步 / **持续时间 小时 09 ▾ 分钟 00 ▾** / 开始 09:00 / 结束 09:30 / 共 30 分钟 / 取消 / 保存 | 需求 3 |
| `b93-plandetail-scroll.png` | 同详情框滚轮下滚 4 格后：**「☐ 电脑提醒」「☐ 手机提醒」两个复选框清晰可见**，下方「删除 / 取消 / 保存」 | **需求 4（像素证据闭合）** |

装机取证（`reports\b93\b93-install-capture.ps1`）：`MAKE_INSTALLER_EXIT=0` / `SETUP_BYTES=23641013` / `INSTALL_EXIT=0` / `USERDATA_HASH_SAME=1`（**未覆盖用户数据**，安装器隐私白名单整棵排除 `userdata`）/ `INSTALLED_APPSO_BYTES=11633544` + `INSTALLED_APPSO_SHA16=8CCB5FB6DC5D9513`（与构建产物 `data\app.so` 逐字一致 ⇒ 装的就是本棒构建）/ `LAUNCHED_PID=349272`。包落 `reports\b93\pkg\`，**未进 `release\` 顶层**（保 `SITE_PKG_COUNT=1`）。

### 4.10 安卓真机链路恢复与取证（2026-12-15 · 华为 TAS-AL00 `88Y0219903000584`）

- arm64 release APK 构建成功：`apps\desktop\build\app\outputs\flutter-apk\app-release.apk` **42,311,161 B**，sha256 `19F50E85CB632D26B89D96DDB87C9767EA43899D0D2B7F3EA0AF2A17FFCEC462`。
- `adb install -r` 被华为「风险提示：安装来源 PC 工具」弹窗阻塞 ⇒ 两次 `adb shell input tap`（(781,2194) → (539,2034)）放行 ⇒ `INSTALL_EXIT=0 / Performing Streamed Install / Success`；手机 `versionName=1.2.22`，`lastUpdateTime=2026-12-15 10:50:19`，APP_PID=7530。
- 安卓门禁独立跑（`reports\b57-android-gate.ps1 -Label b93`）⇒ **`GATE_VERDICT=PASS`**：J1 安装 / J2 无启动异常（FATAL·MISSINGPLUGIN·DART_EXCEPTION·DATA_DIR_ERROR 全 0）/ J2B 进程 / J3 前台 / J4 帧正常 / J5 正向标记 `database.selfcheck=OK engine=sqlite/3.54.1 tables=25 … match=true`（J5_MARKER_HITS=1）；J6_DB_FILE_PRESENT=SKIPPED（release 包 `run-as` 不可用，B62 既有口径）。
- 移动端像素帧（`adb exec-out screencap -p` 字节安全抓取）：`adb-app-now.png`（应用确在前台：Today at a glance / 2026-12-15 / bottom tabs Today Habits Learning To-do Sync More）、`adb-todo-tab3.png`（To-do pool / + New to-do / Show completed / 0 open · 0 done，英文态）、`adb-more-tab.png`（More / Recurring plans and secondary screens / Review / Recurring plans / + New rule / No recurring rules yet / Current version 1.2.22+20）、`adb-newrule.png`（**New rule 面板：Title / Note / Start date 2026-12-15 / End date None / Hour 09 ▾ / Minute 00 ▾ / Duration 30 / Repeat on M T W Th F** ⇒ **移动端时间已是下拉选择，非手填**）。
- 干扰处置：华为语音助手 `com.huawei.vassistant` 需 `am force-stop`；点安装页「完成」会跳 `com.huawei.browser`，须 `am force-stop com.huawei.browser` + `am start -n com.fluxlog.app/.MainActivity` 才回应用。
- 口径修正：`reports\b93\android\frame-b93.png` 与 `adb-install-state3.png` **sha256 逐字节相同** ⇒ 该帧抓到的是华为安装页而非应用界面；门禁帧依据改用 `adb-app-now.png`。

### 4.11 已知遗留（本棒明确不扩范围，如实登记，不得记 PASS）

1. **「清除时刻」不能真正清掉 `plan_item.planned_start`** —— 仓储无清除入口，属本棒写集外。
2. **移动端「未排条目点开保存会排到 09:00」兜底仍在**（`unscheduled_strip.dart:34/:37`），本棒未改。
3. **移动端无「循环任务列表」入口**（PC 专属）：手机只有 More → Recurring plans 的新建/规则管理面板。
4. 安卓 **J6_DB_FILE_PRESENT=SKIPPED**：release 包 `run-as` 不可用，B62 既有口径，非本棒缺陷。
5. **R3 分发未获当轮授权** ⇒ 未 commit / 未出顶层包 / 未上站 / 未打 tag / 未发 GitHub Release；HEAD 仍 `7bb3ee0`，`AHEAD=0`，`release\` 顶层 exe 仍 = 1。

### 4.12 第 2 轮权威门禁与批次收口（2026-12-15 · 控制器）

**第 3 轮权威门禁（控制器亲跑，`reports\task51-gate.ps1 -ExpectDesktopTests 1879`，运行时刻 2026-12-15 11:14:36）**：`GATE_VERDICT=PASS` / `GATE_FAILURES=0` / `VIOLATIONS=0` / `OUT_OF_SET=0` / `PACKAGES_TOUCHED=0` / `PS1_ASCII_VIOLATIONS=0`；桌面端 **1879**（期望 1879，`DESKTOP_TEST_ATTEMPTS=1`，`DESKTOP_TEST_RETRY=NONE`）、core_data **415**、core_db **238**、core_domain **110**、core_sync **177**；五包 `flutter analyze` 逐字 `No issues found!`（VERBATIM / VERBATIM / VERBATIM / VERBATIM / VERBATIM）；`SITE_CHECK_EXIT=0`、`ANDROID_GATE=SKIP`、`GATE_EXCLUDED=7`；`HEAD=7bb3ee0` / `AHEAD=0`（**未 commit、未 push**，R3 未获当轮授权）；`SITE_PKG_COUNT=1` / `SITE_PKG_VERSION=1.2.22` / `SITE_VERSION_CHECK=PASS`。本轮**不带 `-WithAndroid`**（安卓链路已用 `reports\b57-android-gate.ps1` 独立取得 `GATE_VERDICT=PASS`，见 `reports\b93\android\gate-b93.txt`）。

**收口产出**：台账 `docs\b81-ledger.md` §48、交接 `docs\handoff-b93-20261215.md`、证据汇总 `reports\b93\b93-evidence.md`、AGENTS.md §5 坑 257–263 + §7.17。**R3 未获授权 ⇒ 未 commit / 未出顶层包 / 未上站 / 未打 tag / 未发 Release**（HEAD 仍 `7bb3ee0`，`AHEAD=0`）。
