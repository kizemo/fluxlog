# B93-W2 派工书：小时/分下拉时间控件 + 日志主页面任务编辑界面的 PC/手机提醒（apps 桌面侧）

> 批次：**B93**（用户 2026-12-15 当轮亲列 5 条需求中的第 3、4 条 + 第 2 条的控件前置）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`。**`apps/**` 与 `packages/**` 只能由 worker 改**（R1）。

---

## 0. 一句话目标

新增一个**共用**的「小时下拉 + 分钟下拉」时间控件，替换**全部**手填 `HH:mm` 的时间编辑；
并让**日志主页面点开任务后的编辑界面**能设置「是否在 PC 端提醒 / 是否在手机端提醒」。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`；不写 `.ps1`；不改任何 `pubspec.yaml`；不新增依赖。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站（本批 **R3 未授权**）。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | **不得改 `packages/**`**（本棒核心库由 W1 并行改动，写集不得重叠）。 |
| C6 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（`Move-Item`，**不删**），否则 OS Error 183 挂死。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7）。 |
| C10 | **l10n 独占**：本批新增文案键由本派工书逐字指定；**只有 W2 能改 l10n 文件**（W3 只引用键名）。 |

---

## 2. 现状（控制器 2026-12-15 已核对）

### 2.1 手填 `HH:mm` 的全部位置（grep `parseMinuteOfDay`）

| 文件 | 归属 |
|---|---|
| `apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart` | **W2** |
| `apps/desktop/lib/src/widgets/learning/add_learning_plan_dialog.dart` | **W2** |
| `apps/desktop/lib/src/mobile/mobile_recurring_sheet.dart` | **W2** |
| `apps/desktop/lib/src/mobile/mobile_learning_material_sheet.dart` | **W2** |
| `apps/desktop/lib/src/widgets/recurring_task_dialog.dart` | **W3**（W2 **不许碰**；W3 会在 Wave 2 用你产出的 `TimeField` 改它） |

`apps/desktop/lib/src/pages/today_page.dart` 与 `apps/desktop/lib/src/mobile/mobile_timeline.dart`
用的是 Material `showTimePicker`（**不是**手填）⇒ 保持现状，**不改**。

### 2.2 日志主页面点任务的编辑界面

- `apps/desktop/lib/src/widgets/timeline/plan_item_detail_dialog.dart`
  → `showPlanItemDetailDialog(context, {item, todayIso, defaultStart, defaultEnd})` → 返回 `PlanItemDetailResult`。
- 落库在 `apps/desktop/lib/src/widgets/timeline/day_grid.dart` 的 `_openDetail` / `_write`（约 L1340–1360）。
- **本棒要求**：该对话框要能改「时间」（下拉）+ 选「PC / 手机端提醒」，且落库要写 reminder。

### 2.3 可复用的提醒勾选组件

`apps/desktop/lib/src/reminders/reminder_checkboxes.dart`：

- `ReminderCheckboxes({required ReminderSelection value, required ValueChanged<ReminderSelection>? onChanged, bool enabled = true})`
- 键：PC = `reminder-pc-checkbox`、手机 = `reminder-mobile-checkbox`、禁用说明 = `reminder-disabled-hint`
- 文案走既有 l10n：`commonReminderPc` / `commonReminderMobile` / `commonReminderNoStartTime`
- `ReminderSelection` 在 `apps/desktop/lib/src/reminders/reminder_selection.dart`（有 `notifyPc` / `notifyMobile` / `copyWith`）。

### 2.4 l10n 结构（**非** ARB，是自建键表）

- `apps/desktop/lib/src/l10n/l10n_keys.dart`（`L10nKeys` 抽象类）：
  每条键 = `static const String <camel> = '<kebab>';`，另需在同文件的 `byGetter` map 里加一行 `'<camel>': <camel>,`。
- `apps/desktop/lib/src/l10n/parts/<domain>.dart`：每个 getter 有三处 —— 抽象声明、中文实现、英文实现。
  例（`parts/common.dart`）：L79 声明、L151 `=> '电脑提醒'`、L223 `=> 'Desktop reminder'`。
- `apps/desktop/test/l10n_base_test.dart` 会校验「键数 == getter 数」「中英两态都非空」「除白名单外中英必须不同」
  ⇒ **新增键必须三处齐改**（`l10n_keys.dart` 常量 + `byGetter` + parts 文件的声明/中文/英文）。
- 本批新增键**一律放 `parts/common.dart`**。

---

## 3. 行为契约（唯一实现契约）

### B1. 新增共用控件 `TimeField`

新文件：`apps/desktop/lib/src/widgets/time_field.dart`

```dart
/// 「小时下拉 + 分钟下拉」时间选择控件（0..1439 的分钟数口径）。
class TimeField extends StatelessWidget {
  const TimeField({
    super.key,
    required this.minuteOfDay,   // null = 未选择时刻
    required this.onChanged,     // ValueChanged<int?>，回调新的 0..1439 或 null（清除）
    this.enabled = true,
  });

  static const ValueKey<String> hourKey   = ValueKey<String>('time-field-hour');
  static const ValueKey<String> minuteKey = ValueKey<String>('time-field-minute');
  static const ValueKey<String> clearKey  = ValueKey<String>('time-field-clear');
}
```

UI 规则（**逐条按此实现**）：

1. **小时下拉**：键 `time-field-hour`，选项 `0..23` 共 24 项，显示两位补零（`00`…`23`）。
2. **分钟下拉**：键 `time-field-minute`，选项 `0..59` 共 60 项，显示两位补零（`00`…`59`）。
3. 两个下拉**并排**（`Row`），中间各带标签：小时标签 = l10n `timeFieldHourLabel`，分钟标签 = l10n `timeFieldMinuteLabel`。
4. **未选时刻时**（`minuteOfDay == null`）：小时下拉显示 hint = l10n `timeFieldSelectHour`；
   分钟下拉**禁用**（`onChanged == null`）并显示 hint = l10n `timeFieldSelectMinute`。
5. **选了小时之后**：分钟下拉可点；分钟下拉当前值 = `minuteOfDay % 60`；小时当前值 = `minuteOfDay ~/ 60`。
6. 选小时时若已有分钟，回调传 `newHour * 60 + (minuteOfDay % 60)`；选分钟时回调传 `hour * 60 + newMinute`。
7. **清除**：一个按钮，键 `time-field-clear`，tooltip = l10n `timeFieldClear`，点击 ⇒ `onChanged(null)`。
   当 `minuteOfDay == null` 时该按钮可保持可见但禁用。
8. `enabled == false` ⇒ 整个控件不可交互（下拉禁用、清除按钮禁用）。
9. 控件**不自己持有状态**（受控组件）：一切以 `minuteOfDay` 入参为准，变化只经 `onChanged` 上抛。

### B2. 替换手填时间（4 处，全部在 W2 写集内）

对 §2.1 表中标 **W2** 的 4 个文件：把 `HH:mm` 手填 `TextField` + `parseMinuteOfDay` 换成 `TimeField`。
- 对话框打开时的初值：能取到时刻就取，取不到就 `null`（未排时段）。
- 提交时：`onChanged` 收到 `null` ⇒ 不排时段（**不写 reminder**）；收到 `int` ⇒ 写时刻。
- **既有行为不得变**：字段顺序、校验规则、错误文案、默认日期、提醒开关的禁用态
  （「时刻为空 ⇒ 提醒开关强制关且禁用」，B90 口径）全部保留。
- 删除该文件里不再使用的 `parseMinuteOfDay` 私有函数（若因此 unused ⇒ analyze 会红，必须清干净）。

### B3. `showTodoPlanDialog` 增加「初始提醒状态」形参

`apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart`：

```dart
Future<TodoPlanResult?> showTodoPlanDialog(
  BuildContext context, {
  required String title,
  required String initialDate,
  ReminderSelection initialReminder = ReminderSelection.none,   // 新增
});
```

- 复选框初值 = `initialReminder`（PC / 手机两态）。
- **不改动**既有返回类型 `TodoPlanResult` 的字段（`date` / `plannedStart` / `notifyPc` / `notifyMobile` 等保持不变）。
- W3 会用它把「该待办既有计划行的提醒状态」回填进对话框（数据来自 W1 的 `TodoRepository.findTodoPlan`）。

### B4. `plan_item_detail_dialog.dart`：时间下拉 + PC/手机提醒（需求 3、4）

1. 时间编辑改为 **`TimeField`**（替换现有手填/其它时刻输入；若无手填则新增该控件）。
2. `PlanItemDetailResult` **新增两个字段**：`bool notifyPc`、`bool notifyMobile`（默认 false）。
3. 对话框内新增提醒勾选：**复用** `ReminderCheckboxes`（键 `reminder-pc-checkbox` / `reminder-mobile-checkbox` / `reminder-disabled-hint`），
   文案走既有 `commonReminderPc` / `commonReminderMobile` / `commonReminderNoStartTime`。
   - **时刻为空** ⇒ `enabled: false`（沿用 B90 口径：没有时刻就没有提醒时刻），并显示禁用说明。
   - **时刻有值** ⇒ 可勾选；初值 = 该计划行既有 reminder 的通道状态（见 B5 的 `initialReminder` 形参）。
4. `showPlanItemDetailDialog` 增加可选命名形参：
   ```dart
   ReminderSelection? initialReminder,   // null = 取不到既有状态 ⇒ 两个开关初始都关
   ```
5. **不删**既有 `PlanItemDetailResult` 的其它字段。

### B5. 新增共享落库函数 `plan_item_detail_save.dart`（供 W3 复用）

新文件：`apps/desktop/lib/src/widgets/timeline/plan_item_detail_save.dart`

```dart
/// 把「计划条目编辑对话框」的返回值落库：改 plan_item + upsert reminder。
/// 返回 true = 已落库；false = 落库失败（调用方负责提示）。
Future<bool> savePlanItemDetails({
  required WidgetRef ref,
  required PlanItem item,
  required PlanItemDetailResult result,
});
```

- **把 `day_grid.dart` 里 `_write` 的落库逻辑搬进来**（改 `plan_item` 的标题/详情/象限/优先级/时刻等 + 写 reminder）。
- `day_grid.dart` 改为调用它 ⇒ **行为必须逐字不变**（既有用例全绿是判据）。
- 写 reminder 的口径：仅当**新的 `plannedStart` 非空**时才 `upsertForPlanItem`
  （时刻为空 ⇒ 不写 reminder，与既有 D-2 口径一致）；通道值取 `result.notifyPc` / `result.notifyMobile`。
- 落库失败要抛/返回可判定结果，不得静默吞异常。

### B6. `day_grid.dart` 的改动范围

- 只允许：**（a）** 把 `_write` 改为调用 `savePlanItemDetails`；（b）**（c）** 调用 `showPlanItemDetailDialog` 时把
  既有 reminder 状态传进 `initialReminder`。
- **其它任何行为改动都不允许**（网格渲染、拖拽、右键菜单、快捷键一律不动）。

---

## 4. l10n 新增键（W2 独占落键；逐字指定，不得改文案）

**全部放 `apps/desktop/lib/src/l10n/parts/common.dart`**，并在 `l10n_keys.dart` 的 `L10nKeys`
加常量 + 在 `byGetter` 加一行。

| getter（camel） | kebab 键 | 中文 | English |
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

- 后 6 条是**给 W3 用的**（W3 只引用，不得改 l10n）⇒ 一律由 W2 落。
- `parts/common.dart` 里每个 getter 要有**三处**：抽象声明、中文实现、英文实现。
- `l10n_base_test.dart` 必须仍然绿（键数 == getter 数、中英非空、中英不同）。

---

## 5. 写集（唯一允许改动的文件）

| # | 文件 | 动作 |
|---|---|---|
| 1 | `apps/desktop/lib/src/widgets/time_field.dart` | **新增**（B1） |
| 2 | `apps/desktop/lib/src/widgets/timeline/plan_item_detail_save.dart` | **新增**（B5） |
| 3 | `apps/desktop/lib/src/widgets/timeline/plan_item_detail_dialog.dart` | 改（B4） |
| 4 | `apps/desktop/lib/src/widgets/timeline/day_grid.dart` | 改（B6，**只允许 a/b/c**） |
| 5 | `apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart` | 改（B2 / B3） |
| 6 | `apps/desktop/lib/src/widgets/learning/add_learning_plan_dialog.dart` | 改（B2） |
| 7 | `apps/desktop/lib/src/mobile/mobile_recurring_sheet.dart` | 改（B2） |
| 8 | `apps/desktop/lib/src/mobile/mobile_learning_material_sheet.dart` | 改（B2） |
| 9 | `apps/desktop/lib/src/l10n/l10n_keys.dart` | 改（§4 新键登记） |
| 10 | `apps/desktop/lib/src/l10n/parts/common.dart` | 改（§4 新键） |
| 11 | `apps/desktop/test/b93_time_field_test.dart` | **新增**（测试） |
| 12 | `apps/desktop/test/b93_plan_detail_reminder_test.dart` | **新增**（测试） |

**写集外一律零改动**（特别是 `packages/**`、`apps/desktop/lib/src/providers.dart`、
`apps/desktop/lib/src/pages/**`、`apps/desktop/lib/src/widgets/recurring_task_dialog.dart`、
`apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart`、
`apps/desktop/lib/src/widgets/timeline/unscheduled_strip.dart`、`AGENTS.md`、`docs/**`、`reports/**`）。

---

## 6. 验收判据（必须逐条给证据）

### 6.1 新增单测（`apps/desktop/test/b93_*.dart`）

1. **`TimeField` 本体**：
   - 键 `time-field-hour` / `time-field-minute` 存在；
   - 点开小时下拉能看到 `0..23` **全部 24 项**；点开分钟下拉能看到 `0..59` **全部 60 项**；
   - 未选时刻时分钟下拉**禁用**；选小时后分钟下拉**可点**；
   - 选 `09` + `30` ⇒ `onChanged` 收到 `570`；选 `23` + `59` ⇒ 收到 `1439`；
   - 点 `time-field-clear` ⇒ `onChanged` 收到 `null`。
2. **手填已消失**：在上述 4 个对话框里，**不再存在**接受 `HH:mm` 文本输入的 `TextField`
   （断言旧输入框的 key/label 已不存在，或断言该文件源码里已无 `parseMinuteOfDay` 调用）。
3. **主页面任务编辑界面的提醒开关**（需求 4）：
   - `showPlanItemDetailDialog` 打开后，`reminder-pc-checkbox` / `reminder-mobile-checkbox` **存在**；
   - 时刻为空 ⇒ 两个开关 **disabled**（`reminder-disabled-hint` 可见）；
   - 时刻有值 ⇒ 两个开关可勾选，勾 PC 后结果 `result.notifyPc == true`；
   - 保存后 `reminder` 表里对应行的 `notify_pc` / `notify_mobile` **与勾选一致**（真落库）。
4. **`savePlanItemDetails`**：改时刻后 `plan_item.planned_start` / `planned_end` 落库正确；
   时刻清空 ⇒ 不写 reminder。
5. **鉴别力自证（R5）**：至少两条能判红的红样本，例如
   ① 把 `TimeField` 换回手填 ⇒ 判据 1/2 必红；
   ② 把 `ReminderCheckboxes` 的 `enabled` 恒写 `true` ⇒ 判据 3 的「时刻为空 ⇒ 禁用」必红。
   回报里贴**红样本**与**恢复后绿样本**两份日志。

### 6.2 静态与既有基线

- `flutter analyze`（**进程内设镜像**）⇒ 逐字 `No issues found!`。
- `flutter test --reporter compact`（**先挪走** `apps/desktop/build/test_cache/build`）⇒ **全绿**；
  跑前 / 跑后用例数都要写进回报（控制器按真实数字对齐门禁期望值，**不得**沿用旧基线）。
- 桌面既有 `day_grid` / 计划编辑 / 待办计划相关用例必须**逐字全绿**（不许改既有断言）。

---

## 7. 回报格式（worker → 控制器）

1. 改了什么：逐文件一句 + `TimeField` / `savePlanItemDetails` / `showTodoPlanDialog` 的最终签名。
2. `git status --porcelain=v1 -uall` 全文。
3. 测试：跑前 / 跑后用例数、失败数、`flutter analyze` 原文（stdout+stderr 落盘路径）。
4. 鉴别力：红样本命令 + 关键输出 + 恢复后绿样本输出。
5. l10n：新增键清单（含中文/英文各一）+ `l10n_base_test.dart` 结果。
6. 给 W3 的**接口清单**：`TimeField` 构造参数与键名、`savePlanItemDetails` 签名、
   `showTodoPlanDialog` 的 `initialReminder` 形参 —— W3 要照此调用。
7. 未做 / 未验证 / 风险（尤其：移动端本棒只有代码与单测，**无真机取证**，安卓真机链路当前不可用）。
