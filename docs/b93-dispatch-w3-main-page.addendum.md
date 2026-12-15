# B93-W3 派工书 · 附录（控制器 2026-12-15 追加）

> 本文件是《B93-W3 派工书：主页计划落点 + 未排时段可见性 + 循环任务列表与编辑》
> （`F:\soft\00selfmade\fluxlog\docs\b93-dispatch-w3-main-page.md`）的**同一份契约**的附录。
> **与主派工书冲突时，以本附录为准。**（原因：主派工书写于 W1 / W2 落盘之前，正文里的 API 签名是旧版。）
>
> 追加人：控制器（R8）。本附录只写「已落地的真实签名」与「本轮执行范围」，不新增需求。

---

## 8. API 对齐补充（真实签名，控制器盘上回读 2026-12-15）

### 8.1 `packages/core_data`（W1 已落盘，W3 只调用、不修改）

```dart
// packages/core_data/lib/src/repositories.dart
/// 一条待办当前**有效计划行**的只读快照。
/// 「有效」= 未软删 + 未进终态（status NOT IN ('done','cancelled')，deferred 仍算有效）。
final class TodoPlanState {
  const TodoPlanState({
    required this.planItemId,   // String
    required this.date,         // String（YYYY-MM-DD）
    required this.plannedStart, // int?
    required this.plannedEnd,   // int?
    required this.notifyPc,     // bool
    required this.notifyMobile, // bool
  });

  final String planItemId;
  final String date;
  final int? plannedStart;
  final int? plannedEnd;
  final bool notifyPc;
  final bool notifyMobile;
}

// TodoRepository
Future<void> pullToPlan(
  String todoId,
  String date, {
  int? plannedStart,
  bool? notifyPc,
  bool? notifyMobile,
});
```

`pullToPlan` 语义（幂等改期）：
- 同一待办只保留**一条有效行**；已存在有效行 ⇒ 原地改 `date`，不再新建。
- `plannedStart == null` ⇒ **保留既有时刻**（不静默抹掉）。
- `notifyPc` / `notifyMobile == null` ⇒ **不改动**既有通道；传 `false` ⇒ 显式关闭。
- 旧的「同一天守卫抛 `StateError`」已删除 ⇒ `todo_rail_panel` 里的 `catch (StateError)` 分支**可以保留**（其它 StateError 仍要走），但文案不得再宣称「重复加入」是错误结局。

```dart
Future<TodoPlanState?> findTodoPlan(String todoId);
```

### 8.2 `packages/core_data` 循环任务（W1 已落盘）

```dart
// packages/core_data/lib/src/recurring.dart
// RecurringRepository
Future<void> update(
  String id, {
  required String title,
  String note = '',
  required int weekdayMask,      // 0..127，且 != 0
  required int startMinute,      // 0..1439
  required int durationMinutes,  // 1..1440
  String? startDate,             // 空/空白 ⇒ NULL；非法 ⇒ 中文 ArgumentError
  String? endDate,               // 空/空白 ⇒ NULL；给了须合法且不早于 startDate
  bool notifyPc = false,
  bool notifyMobile = false,
  bool active = true,
});
```

口径：
- **不回溯物化**：已生成的 `plan_item` 实例保持原样（与 `setActive` 同口径）。
- `createdAt` 与 `id` 不变。
- 字段无变化 ⇒ 不 bump `rev`、不刷 `updated_at`（有变化则事务内重读 `rev` 后 `rev + 1`）。
- 非法输入抛**中文** `ArgumentError`，文案与 `create` 逐字一致。

### 8.3 `apps/desktop` 时间下拉（W2 已落盘）

```dart
// apps/desktop/lib/src/widgets/time_field.dart
class TimeField extends StatelessWidget {
  const TimeField({
    required int? minuteOfDay,
    required ValueChanged<int?> onChanged,
    bool enabled = true,
  });

  static const hourKey   = ValueKey<String>('time-field-hour');
  static const minuteKey = ValueKey<String>('time-field-minute');
  static const clearKey  = ValueKey<String>('time-field-clear');
}
```

- 小时下拉 0..23、分钟下拉 0..59，两位补零。
- `minuteOfDay == null` ⇒ 分钟下拉禁用 + 清除钮禁用。

### 8.4 `apps/desktop` 计划条目编辑（W2 已落盘）

```dart
// apps/desktop/lib/src/widgets/timeline/plan_item_detail_save.dart
Future<bool> savePlanItemDetails({
  required WidgetRef ref,
  required PlanItemData item,        // drift 行（不是域实体 PlanItem）
  required PlanItemDetailResult result,
  String? todayIso,
});
// 失败抛 PlanItemDetailSaveException。
```

`plan_item_detail_dialog.dart` 同步变化：
- `showPlanItemDetailDialog` 新增可选参数 `initialReminder`（类型 `ReminderSelection`）。
- `PlanItemDetailResult` 新增 `notifyPc` / `notifyMobile`（`bool`）。
- `PlanItemDetailResult.startMinute` 类型放宽为 `int?`。
- 对话框内的 `ReminderCheckboxes(enabled: _start != null)`。

### 8.5 `apps/desktop` 加入主页计划对话框（W2 已落盘）

```dart
// apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart
Future<TodoPlanResult?> showTodoPlanDialog(
  BuildContext context, {
  required String title,
  required String initialDate,
  ReminderSelection initialReminder = ReminderSelection.none,
});

class TodoPlanResult {
  final String date;
  final int? plannedStart;
  final bool notifyPc;
  final bool notifyMobile;
}
```

### 8.6 提醒组件（既有，本棒未改）

```dart
// apps/desktop/lib/src/reminders/reminder_selection.dart
class ReminderSelection {
  const ReminderSelection({this.notifyPc = false, this.notifyMobile = false});
  static const ReminderSelection none = ReminderSelection();
}

// apps/desktop/lib/src/reminders/reminder_checkboxes.dart
class ReminderCheckboxes extends StatelessWidget {
  const ReminderCheckboxes({
    super.key,
    required ReminderSelection value,
    required ValueChanged<ReminderSelection> onChanged,
    bool enabled = true,
  });

  static const pcKey          = ValueKey<String>('reminder-pc-checkbox');
  static const mobileKey      = ValueKey<String>('reminder-mobile-checkbox');
  static const disabledHintKey = ValueKey<String>('reminder-disabled-hint');
}
```

### 8.7 主派工书 §3 C1.2 的写法（按 8.1 / 8.5 实际签名）

```dart
final TodoPlanState? st = await repos.todo.findTodoPlan(todo.id);
final String initialDate = st?.date ?? ref.read(selectedDateProvider);
final ReminderSelection initialReminder = (st == null)
    ? ReminderSelection.none
    : ReminderSelection(notifyPc: st.notifyPc, notifyMobile: st.notifyMobile);
```

---

## 9. 本轮（Round 1）执行范围 —— 覆盖主派工书 §6.3 的「全量」部分

**背景**：W2 第二轮（迁移 4 条手填旧断言）正在跑 `apps/desktop` 全量测试。

**冲突**：`flutter test` 的任何一次运行都会写 `apps/desktop/build/test_cache/build`；
与在跑的 W2 第二轮并行 ⇒ ① 撞同一个 `Move-Item` 目标，② 放大
`b62_save_latency_bench_test` 的负载抖动（该用例已在 W2 首轮被记为抖动红）。

⇒ **W3 本轮不跑 `flutter test`，也不碰 `apps/desktop/build/test_cache/build`。**

W3 本轮交付：
1. 实现主派工书 §3 的 C1 / C2 / C3 / C4 全部契约；
2. 写好 §5 表第 8、9 项两个**新**测试文件（覆盖 §6.1 的 9 条判据），且两个文件必须通过 `flutter analyze`；
3. 跑 `flutter analyze`（进程内设镜像）⇒ 期望**逐字** `No issues found!`；
   stdout 与 stderr 都落盘到 `F:\soft\00selfmade\fluxlog\apps\desktop\build\b93w3_analyze.log`；
4. **不产出**红样本（全量与红样本在 Round 2 由控制器串行安排）。

**Round 2（控制器另行发起）**：跑两个新测试文件 + 相关既有文件的 `flutter test`、
跑红样本鉴别力、跑全量并给跑前/跑后用例数。
