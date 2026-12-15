# B93-W3 派工书：主页计划落点 + 未排时段可见性 + 循环任务列表与编辑（apps 页面侧）

> 批次：**B93**（用户 2026-12-15 当轮亲列 5 条需求中的第 1、2、5 条）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`。**`apps/**` 与 `packages/**` 只能由 worker 改**（R1）。
>
> **前置依赖（Wave 2 才可开工）**：W1 的 `packages/core_data` 改动与 W2 的桌面控件改动**必须已落盘**。
> W3 需要用到：
> - W1：`repos.todo.findTodoPlan(todoId)` → `TodoPlanState?`（含 `date` / `plannedStart` / `notifyPc` / `notifyMobile`）；
>   `repos.recurring.update(...)`（循环任务更新）。
> - W2：`TimeField`（`apps/desktop/lib/src/widgets/time_field.dart`）；
>   `savePlanItemDetails({ref, item, result})`（`apps/desktop/lib/src/widgets/timeline/plan_item_detail_save.dart`）；
>   `showTodoPlanDialog(..., initialReminder: ReminderSelection)`。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §6 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`；不写 `.ps1`；不改任何 `pubspec.yaml`；不新增依赖。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站（本批 **R3 未授权**）。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | **不得改 `packages/**`**（核心库由 W1 改，已完成；W3 只**调用**其 API）。 |
| C6 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（`Move-Item`，**不删**），否则 OS Error 183 挂死。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7）。 |
| C10 | **l10n 独占给 W2**：W3 **一个字都不许改** `apps/desktop/lib/src/l10n/**`；需要文案时用 §5 里 W2 已落好的键。 |

---

## 2. 现状（控制器 2026-12-15 已核对，行号以实际代码为准）

### 2.1 缺陷现象（真机 DB 证据，控制器已取证）

待办「版权法律事务」（`due_date=2026-12-16`）名下有**两条**计划行：
`#1 date=2026-12-16 planned_start=null`（与 todo 同一毫秒创建）与
`#2 date=2026-12-15 planned_start=540`（晚 74 秒，用户第二次「加入主页计划」时选的 12-15 09:00）。
⇒ 日历 12-16 显示 #1「未排时段」，主页面（12-15）显示 #2 ⇒ 用户看到的「日历有、主页面没有」。

### 2.2 落点错位（需求 1、5 的根因之一）

`apps/desktop/lib/src/pages/todo_pool_page.dart:445`：

```dart
await repos.todo.pullToPlan(todoId, dueDate ?? ref.read(todayProvider));
```

⇒ **落点 = 待办自己的到期日**，不是日志主页面当前显示的那一天。
主页面（`apps/desktop/lib/src/pages/today_page.dart`）的日期来源是
`selectedDateProvider`（`apps/desktop/lib/src/providers.dart`，**W3 不许改 providers.dart**，只引用），
未手动切日时等于今天。

`apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart:146-184` 的 `_planToMain`：

```dart
final TodoPlanResult? result = await showTodoPlanDialog(
  context,
  title: todo.title,
  initialDate: todo.dueDate ?? ref.read(todayProvider),   // ← 同样落到到期日
);
...
await ref.read(repositoriesProvider).todo.pullToPlan(
  todo.id, result.date, plannedStart: result.plannedStart,
  notifyPc: result.notifyPc, notifyMobile: result.notifyMobile,
);
```

### 2.3 无时刻条目不在首屏（需求 5 的第三根因）

- `apps/desktop/lib/src/widgets/timeline/slot_state.dart::gridEntriesOf`：**无起止的条目不进方格**（`continue`）。
- `apps/desktop/lib/src/widgets/timeline/unscheduled_strip.dart`：无时刻条目只出现在
  「未排期带」（芯片 + 可拖拽），而该带位于 `today_page.dart` 第 154 行 = **方格时间轴下方**（首屏之外）
  ⇒ 用户在主页面「看不到这条」。

### 2.4 循环任务现状

- `apps/desktop/lib/src/widgets/recurring_task_dialog.dart`：现仅「新建」；字段 = 标题 / 星期 / 开始时刻 / 时长 / 备注。
- `apps/desktop/lib/src/providers_recurring.dart`、`apps/desktop/lib/src/widgets/recurring_rail_panel.dart`：
  循环任务目前只挂在**今日页右轨**，**待办页面没有**循环任务列表。

---

## 3. 行为契约

### C1. 需求 1 + 5 之一：「加入主页计划」的落点 = 日志主页面当前日期

**语义定稿**：「加入主页计划」= 把待办放进**日志主页面正在显示的那一天**（`selectedDateProvider`）。
待办的到期日 `todo.due_date` **仍然独立保留**（待办池照旧显示「截止 YYYY-MM-DD」），二者互不覆盖。

要改的两处：

1. `apps/desktop/lib/src/pages/todo_pool_page.dart:445` ⇒

   ```dart
   await repos.todo.pullToPlan(todoId, ref.read(selectedDateProvider));
   ```

   （`dueDate` 仍照原样传给 `repos.todo.create(dueDate: dueDate, …)`，**不得**因此丢到期日。）
2. `apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart::_planToMain` ⇒
   `initialDate` 改为 **该待办既有计划行的日期**（`findTodoPlan` 返回非 null ⇒ 用它的 `date`），
   否则用 `ref.read(selectedDateProvider)`。
   - `showTodoPlanDialog` 调用时把既有提醒状态回填：`initialReminder: ReminderSelection(notifyPc: st.notifyPc, notifyMobile: st.notifyMobile)`
     （`st` = `findTodoPlan` 的返回值；无既有行 ⇒ 传 `ReminderSelection.none`）。
   - `ReminderSelection` 的构造参数名以 `apps/desktop/lib/src/reminders/reminder_selection.dart` 实际为准。
   - 确认后仍调 `pullToPlan(todo.id, result.date, plannedStart: result.plannedStart,
     notifyPc: result.notifyPc, notifyMobile: result.notifyMobile)`。

### C2. 需求 5 之二：同一条待办只允许一条计划行

由 W1 的 `pullToPlan` 幂等改期实现（已完成）。W3 侧要求：

- **不得**在任何 UI 路径里用「先删后建」或「新建一条」的方式绕过它。
- `todo_rail_panel` 现在靠 `catch (StateError)` 弹 SnackBar（「已经捞进 X 的计划」）：
  该分支**保留**（其它 StateError 仍要走），但**文案不得**再宣称「已经捞进计划」是错误结局
  ⇒ 若 W1 已去掉该 StateError，W3 不必改文案，但**不得**引入新的重复行路径。
- 待办池行内的「加入主页计划」按钮（键 `todo-plan-<todoId>`，l10n `dialogPoolAddToToday` = 「加入主页计划」/「Add to today's plan」）
  **必须走同一个 `pullToPlan`**（幂等改期），不得自建计划行。

### C3. 需求 5 之三：主页面「未排时段」必须首屏可见 + 可点开编辑

1. **位置**：把「未排时段」条目从**方格时间轴下方**移到**方格时间轴上方**。
   - `apps/desktop/lib/src/pages/today_page.dart`：调整 `UnscheduledStrip`（约第 154 行）相对 `DayGrid` 的位置，
     改成**先 `UnscheduledStrip` 后 `DayGrid`**。
   - `apps/desktop/lib/src/widgets/timeline/unscheduled_strip.dart`：条目区**加可见标题**
     = l10n `unscheduledStripTitle`（未排时段 / Unscheduled）+ 条数（例如 `未排时段 (3)`）。
   - **无条目时不显示标题**（不留空档）。
2. **可点开编辑**：点条目 ⇒ 打开 `showPlanItemDetailDialog(...)` ⇒ 返回 `PlanItemDetailResult` ⇒
   调 W2 的 `savePlanItemDetails(ref: ref, item: item, result: result)` 落库。
   - `item` 取该条目的 `PlanItem` 实体（若当前 strip 拿到的是别的类型，自行在 widget 内换算，**不得改** W2 的文件）。
   - 落库成功后 `ref.invalidate(planItemsProvider)` 等相关 provider，使主页面立即刷新。
   - **对话框现有的拖拽 / 芯片交互保持不变**，只是多了一个点击入口。
3. 既有 `unscheduled_strip.dart` 的单元行为（芯片文案、拖拽回调）**不得回归**。

### C4. 需求 2：待办页面显示「循环任务」列表并可编辑

1. **新文件** `apps/desktop/lib/src/widgets/recurring_task_section.dart`：
   - 区块标题 = l10n `todoPoolRecurringTitle`（循环任务 / Recurring tasks）；区块头部有「添加」按钮
     （键 `recurring-add`，l10n `recurringTaskAddAction`）⇒ 打开 `showRecurringTaskDialog`（新建模式）。
   - 列表：取 `recurring_task` 中 `active = 1 AND deleted_at IS NULL` 的规则，按标题排序。
     每行显示：标题 + 星期摘要 + 开始时刻（HH:mm）+ 时长。
   - 每行**行尾**有「编辑」按钮（键 `recurring-edit-<recurringTaskId>`，l10n `recurringTaskEditAction`）；
     **且行本身（标题）也可点**⇒ 打开编辑对话框（「循环任务也应该可以直接点击编辑」）。
   - 空列表 ⇒ 显示区块标题 + 添加按钮，不留空行。
2. **改** `apps/desktop/lib/src/widgets/recurring_task_dialog.dart`：
   - 增加**编辑模式**：`showRecurringTaskDialog(context, {RecurringTask? existing})`
     —— `existing == null` = 新建（**现有行为一字不改**），非 null = 编辑。
   - 编辑模式载入既有值：标题、备注、星期集合、开始时刻、时长、起止日期、PC/手机提醒开关。
   - 保存：编辑 ⇒ 调 **W1 的 `repos.recurring.update(...)`**；新建 ⇒ 调既有 `repos.recurring.create(...)`。
   - **开始时刻 / 时长的输入一律用 W2 的 `TimeField`**（本棒需求 3：时间编辑都要下拉，不手填）；
     时长若是「分钟数」输入而非「时刻」，**保持现状**（时长不是时刻），但若是 `HH:mm` 式输入必须改成下拉。
   - PC/手机提醒：复用 `ReminderCheckboxes`（键 `reminder-pc-checkbox` / `reminder-mobile-checkbox`）。
   - 对话框标题：新建 = l10n `recurringTaskAddTitle`（新建循环任务），编辑 = l10n `recurringTaskEditTitle`（编辑循环任务）。
   - 编辑模式**不得**改动物化逻辑（不改已生成的 `plan_item` 实例，与 W1 口径一致）。
3. **改** `apps/desktop/lib/src/pages/todo_pool_page.dart`：把 `RecurringTaskSection` 插入**待办表格上方**（独立区块）。
4. **改** `apps/desktop/lib/src/providers_recurring.dart`：
   - 若已有循环任务列表 provider ⇒ 直接复用；
   - 否则新增一个（watch `recurring_task` 表的 `active=1 AND deleted_at IS NULL` 规则），供 section 使用。

### C5. 移动端

`apps/desktop/lib/src/mobile/**` 本棒**不动**（需求 2 的「待办页面」指桌面待办池页；
且安卓真机链路当前不可用 ⇒ 本棒移动端不取证，也不得写 PASS）。

---

## 4. l10n 键（**W2 已落好，W3 只引用，不得改 l10n 文件**）

| getter | 中文 | English | 用途 |
|---|---|---|---|
| `todoPoolRecurringTitle` | 循环任务 | Recurring tasks | C4 区块标题 |
| `recurringTaskAddTitle` | 新建循环任务 | New recurring task | C4 新建对话框标题 |
| `recurringTaskEditTitle` | 编辑循环任务 | Edit recurring task | C4 编辑对话框标题 |
| `recurringTaskEditAction` | 编辑 | Edit | C4 行内编辑按钮 |
| `recurringTaskAddAction` | 添加循环任务 | Add recurring task | C4 区块添加按钮 |
| `unscheduledStripTitle` | 未排时段 | Unscheduled | C3 未排时段标题 |
| `timeFieldSelectHour` / `timeFieldSelectMinute` / `timeFieldClear` / `timeFieldHourLabel` / `timeFieldMinuteLabel` | — | — | W2 的 `TimeField` 内部使用，W3 不直接用 |

---

## 5. 写集（唯一允许改动的文件）

| # | 文件 | 动作 |
|---|---|---|
| 1 | `apps/desktop/lib/src/pages/todo_pool_page.dart` | 改（C1.1 / C4.3） |
| 2 | `apps/desktop/lib/src/pages/today_page.dart` | 改（C3.1） |
| 3 | `apps/desktop/lib/src/widgets/timeline/unscheduled_strip.dart` | 改（C3.1 / C3.2） |
| 4 | `apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart` | 改（C1.2） |
| 5 | `apps/desktop/lib/src/widgets/recurring_task_dialog.dart` | 改（C4.2） |
| 6 | `apps/desktop/lib/src/widgets/recurring_task_section.dart` | **新增**（C4.1） |
| 7 | `apps/desktop/lib/src/providers_recurring.dart` | 改（C4.4） |
| 8 | `apps/desktop/test/b93_main_page_plan_test.dart` | **新增**（测试） |
| 9 | `apps/desktop/test/b93_recurring_section_test.dart` | **新增**（测试） |

**写集外一律零改动**（特别是 `packages/**`、`apps/desktop/lib/src/providers.dart`、
`apps/desktop/lib/src/l10n/**`、`apps/desktop/lib/src/mobile/**`、
`apps/desktop/lib/src/widgets/time_field.dart`、`apps/desktop/lib/src/widgets/timeline/plan_item_detail_dialog.dart`、
`apps/desktop/lib/src/widgets/timeline/day_grid.dart`、`AGENTS.md`、`docs/**`、`reports/**`）。

---

## 6. 验收判据（必须逐条给证据）

### 6.1 新增单测

`b93_main_page_plan_test.dart`：

1. **落点**：新建一条**带到期日**的待办（到期日 ≠ 主页面当前日期）⇒ 计划行的 `date` **等于主页面当前日期**，
   且 `todo.due_date` **仍等于**填写的到期日（两者互不覆盖）。
2. **主页面当前日期 ≠ 今天**时（把 `selectedDateProvider` 设为别的日期），落点跟随**主页面当前日期**。
3. **幂等**：同一待办连续两次「加入主页计划」⇒ `plan_item` 里该 todo 的**有效行仍为 1**，`date` 被改写。
4. **可见性**：主页面存在「未排时段」标题（含条数），且该条目的条目在**方格之前**（断言 widget 树中的先后次序）。
5. **可点开编辑**：点未排时段条目 ⇒ 打开计划条目编辑对话框（出现 `time-field-hour` / `time-field-minute`）。

`b93_recurring_section_test.dart`：

6. 待办池页出现「循环任务」区块（标题文本 = 循环任务）。
7. 区块列出既有循环任务（标题可见）；**点行标题**能打开编辑对话框（对话框标题 = 编辑循环任务），
   且对话框里既有值已载入（标题输入框内容、星期、时刻）。
8. 编辑保存 ⇒ `recurring_task` 行的标题 / 时刻 / 时长 / 双端提醒**回读一致**。
9. 「添加」按钮打开新建对话框（标题 = 新建循环任务），保存能新增一行。

### 6.2 鉴别力自证（R5）

至少两条能判红的红样本，例如
① 把 `todo_pool_page.dart` 的落点改回 `dueDate ?? today` ⇒ 判据 1/2 必红；
② 把 `unscheduled_strip` 放回 `DayGrid` 之后 ⇒ 判据 4 必红。
回报里贴**红样本**与**恢复后绿样本**两份日志。

### 6.3 静态与既有基线

- `flutter analyze`（**进程内设镜像**）⇒ 逐字 `No issues found!`。
- `flutter test --reporter compact`（**先挪走** `apps/desktop/build/test_cache/build`）⇒ **全绿**；
  跑前 / 跑后用例数都要写进回报（控制器按真实数字对齐门禁期望值，**不得**沿用旧基线）。
- 既有待办池 / 右轨 / 主页面 / 日历相关用例必须**逐字全绿**（不许改既有断言）。

---

## 7. 回报格式（worker → 控制器）

1. 改了什么：逐文件一句。
2. `git status --porcelain=v1 -uall` 全文。
3. 测试：跑前 / 跑后用例数、失败数、`flutter analyze` 原文（stdout+stderr 落盘路径）。
4. 鉴别力：红样本命令 + 关键输出 + 恢复后绿样本输出。
5. 需求 1 / 2 / 5 逐条的**代码级落点**（文件 + 行号 + 关键片段）。
6. 未做 / 未验证 / 风险（移动端未动、无真机取证；安卓真机链路当前不可用）。
