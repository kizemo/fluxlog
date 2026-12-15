# B93-W1 派工书：`pullToPlan` 幂等改期 + 循环任务更新 API（packages 侧）

> 批次：**B93**（用户 2026-12-15 当轮亲列 5 条需求，需求 5 的根因修复在本派工书）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`。**`apps/**` 与 `packages/**` 只能由 worker 改**（R1）。

---

## 0. 一句话目标

让「一条待办 ⇒ 最多一条计划行」成立：重复「加入主页计划」不再建出第二条计划行，而是**改期改时刻**；
并给循环任务补上**更新（编辑）**能力。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`；不写 `.ps1`；不改任何 `pubspec.yaml`；不新增依赖。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站（本批 **R3 未授权**）。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | drift 生成物 `packages/core_db/lib/src/connection.g.dart` **只能**由 `dart run build_runner build` 产生，**不得手改**。build_runner 阻塞 ⇒ **立刻回报控制器**，不要手改生成代码。 |
| C6 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（`Move-Item`，**不删**），否则 OS Error 183 挂死。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7：建目录/写文件前逐字符比对仓库根）。 |

---

## 2. 现状（控制器 2026-12-15 已核对，行号以实际代码为准）

### 2.1 缺陷现象（真机 DB 证据）

装机件真库 `D:\Program Files\fluxlog\userdata\fluxlog.db` 里，待办「版权法律事务」
（`id=01a27717-f19a-7d65-87e2-2b0bfc3c210a`，`due_date=2026-12-16`，`status=done`）
名下**有两条计划行**：

| 行 | id | date | planned_start | planned_end | created_at |
|---|---|---|---|---|---|
| #1 | `01a27717-f19a-75f4-8ddb-beeea698d777` | 2026-12-16 | null | null | 1797294387610 |
| #2 | `01a27719-13f7-70ea-a82d-751d97509beb` | 2026-12-15 | 540 | 990 | 1797294461943 |

#1 与 todo `created_at` **同一毫秒** ⇒ 由「新建待办」路径自动 `pullToPlan(todoId, due_date)` 产生；
#2 晚 74 秒 ⇒ 用户第二次「加入主页计划」时另选了 12-15 与 09:00。
⇒ **同一条待办在两个日期各有一条计划行**（日历 12-16 看到 #1「未排时段」，主页面 12-15 看到 #2）。

### 2.2 现有代码（`packages/core_data/lib/src/repositories.dart`）

`TodoRepository.pullToPlan`（L1467–1563）：

```dart
Future<String> pullToPlan(
  String todoId,
  String date, {
  int? plannedStart,
  bool notifyPc = false,
  bool notifyMobile = false,
}) async {
  ...
  if (row.status != TodoStatus.open.code) { throw StateError(...); }
  // 幂等守卫：只查**同一天**
  if (await _hasTodoPlanItem(row.id, date)) {
    throw StateError('todo $todoId 已经捞进 $date 的计划');   // L1495-1497
  }
  final planItemId = uuidV7();
  ... INSERT plan_item ...                // L1510-1548
  if (remindAt != null) { await _reminder.upsertForPlanItem(...); }  // L1552-1559
  return planItemId;
}
```

`_hasTodoPlanItem(todoId, date)`（L1566 起）**只查同一天** ⇒ 换一天就能再建一条 ⇒ 缺陷根因之一。

`plan_item` 表（`packages/core_db/lib/src/tables.dart` L263 起）关键列：
`id` / `date` / `title` / `detail` / `source_type` / `source_id` / `source_todo_id` /
`quadrant` / `priority_abc` / `domain` / `est_minutes` / `planned_start` / `planned_end` /
`status`（默认 `'pending'`）/ `done_at` / `result_note` / `is_habit_ref` /
`created_at` / `updated_at` / `deleted_at` / `origin_device_id` / `rev` / `source_ref`。
索引：`idx_plan_item_date`、`idx_plan_item_date_status`、`idx_plan_item_source_todo`、
`idx_plan_item_source`、`idx_plan_item_updated_at`。

`recurring_task` 表（L1089 起）关键列：
`id` / `title` / `note` / `weekday_mask` / `start_minute` / `duration_minutes` / `active` /
`created_at` / `updated_at` / `deleted_at` / `origin_device_id` / `rev` /
`start_date` / `end_date` / `notify_pc` / `notify_mobile`。
（日期列与提醒列 schema v13 已存在，**不需要改表**。）

---

## 3. 行为契约（唯一实现契约，worker 不得自行扩大范围）

### A1. `TodoRepository.pullToPlan` 改为「幂等改期」

签名改为（**新增两个可空形参**；既有调用 `pullToPlan(id, date)` / `pullToPlan(id, date, notifyPc: true)` 仍可编译）：

```dart
Future<String> pullToPlan(
  String todoId,
  String date, {
  int? plannedStart,
  bool? notifyPc,
  bool? notifyMobile,
}) async
```

行为（按顺序）：

1. **既有前置校验全部保留**：`_requireCalendarDate(date)`、`plannedStart` 必须在 `0..1439`
   （越界抛 `ArgumentError`）、todo 必须存在（否则 `StateError`）、未删除、`status == open`（否则 `StateError`）。
2. **删掉「同一天已捞过 ⇒ 抛 StateError」的守卫**（L1495-1497）。
3. 查该待办的**有效计划行**：
   - 条件：`source_todo_id = todoId AND source_type = 'todo' AND deleted_at IS NULL AND status <> 'done'`。
   - `status` 的终态集合以 `plan_item` 表 `customConstraints` 实际允许值为准（W1 自查并在回报里写明；
     若还有 `'cancelled'` 之类终态，一并排除）。
   - **若有多条有效行（历史脏数据）**：取 `updated_at` 最大的一条作「目标行」；
     **其余行一律不动、不删**（R4 不删文件/数据），并在回报里报告重复条数。
4. **无有效行** ⇒ 完全走既有建行逻辑（`INSERT` + 有时刻才写 reminder），返回新 `planItemId`。语义不变。
5. **有有效行** ⇒ **改期**（幂等，**不新建行**）：
   - `date` ← 新 `date`。
   - 时刻：
     - `plannedStart != null` ⇒ `planned_start` ← `plannedStart`；
       `planned_end` ← `plannedStart + (estMinutes ?? 0)`（与建行同口径，且不得 `planned_end < planned_start`）。
     - `plannedStart == null` ⇒ **保留既有 `planned_start` / `planned_end` 不变**
       （不静默抹掉用户已设的时刻；「清空时刻」由桌面端计划条目编辑对话框负责）。
   - 提醒：
     - 生效时刻 `effectiveStart` = 改期后该行的 `planned_start`（可能为 null）。
     - `effectiveStart == null` ⇒ 不写 reminder（与既有「时刻为空 ⇒ 不写 reminder」一致）。
     - `effectiveStart != null` ⇒ `remindAt = remindAtMillis(date: <新 date>, startMinute: effectiveStart)`，
       调 `_reminder.upsertForPlanItem(planItemId: <目标行 id>, remindAt: remindAt, notifyPc: ..., notifyMobile: ...)`。
     - 通道取值：`effectiveNotifyPc = notifyPc ?? <既有 reminder 行的 notify_pc>`、
       `effectiveNotifyMobile = notifyMobile ?? <既有 reminder 行的 notify_mobile>`
       （**传 `null` = 不改动既有通道；传 `false` = 显式关闭**；既有调用不传 ⇒ `null` ⇒ 保持不变）。
       无既有 reminder 行时，`?? false`。
   - 写库必须走 oplog（`_oplog.writeWithOplog`），`changedFields` 只含**真正变化**的字段
     （`date` / `planned_start` / `planned_end`），并更新 `updated_at`。
   - 返回**目标行**的 `planItemId`（既有行 id 或新行 id）。
6. 既有 `StateError` 文案与其它异常语义保留（`todo_rail_panel` 靠 `StateError` 兜 SnackBar）。

### A2. `TodoRepository.findTodoPlan(String todoId)`（新增只读查询）

```dart
/// 该待办当前的有效计划行状态；无有效行 ⇒ 返回 null。
Future<TodoPlanState?> findTodoPlan(String todoId);
```

`TodoPlanState` 定义在 `packages/core_data/lib/src/repositories.dart` 内（同文件导出），字段：

```dart
class TodoPlanState {
  final String planItemId;
  final String date;          // 'YYYY-MM-DD'
  final int? plannedStart;    // null = 未排时段
  final int? plannedEnd;
  final bool notifyPc;
  final bool notifyMobile;
}
```

- 有效行判定同 A1.3。
- `notifyPc` / `notifyMobile` 取自该 plan_item 对应的 reminder 行；无 reminder 行 ⇒ `false` / `false`。
- 若 `packages/core_data/lib/core_data.dart` 没有导出 `src/repositories.dart`，W1 **可以**改该 barrel 文件把它导出去
  （此文件列入写集）。

### A3. `RecurringRepository` 增加更新 API（`packages/core_data/lib/src/recurring.dart`）

```dart
Future<void> update(
  String id, {
  required String title,
  String note = '',
  required int weekdayMask,
  required int startMinute,
  required int durationMinutes,
  String? startDate,
  String? endDate,
  bool notifyPc = false,
  bool notifyMobile = false,
  bool active = true,
}) async
```

- 校验与 `create` 同口径：`weekdayMask` 在 `0..127`、`startMinute` 在 `0..1439`、
  `durationMinutes > 0`、`startDate` / `endDate` 若非空必须是合法日历日（`YYYY-MM-DD`）且 `startDate <= endDate`；
  非法一律抛 `ArgumentError`。
- 行不存在 ⇒ `StateError`；已删除（`deleted_at` 非空）⇒ `StateError`。
- 写 oplog（表 `recurring_task`），`changedFields` 只含变化字段，更新 `updated_at`。
- **不动物化逻辑**：编辑规则**不回溯**改写已物化出来的 `plan_item` 实例（与 B90 口径一致）；回报里要写明这一点。
- `active` 置 0 只影响后续物化，已生成的实例保留（表注释口径）。

---

## 4. 写集（唯一允许改动的文件）

| # | 文件 | 动作 |
|---|---|---|
| 1 | `packages/core_data/lib/src/repositories.dart` | 改（A1 / A2） |
| 2 | `packages/core_data/lib/src/recurring.dart` | 改（A3） |
| 3 | `packages/core_data/lib/core_data.dart` | 改（**仅当**需要导出 A2 的类型） |
| 4 | `packages/core_data/test/b93_todo_plan_reschedule_test.dart` | **新增**（测试） |
| 5 | `packages/core_data/test/b93_recurring_update_test.dart` | **新增**（测试） |

**写集外一律零改动**：不得改 `apps/**`、`packages/core_domain/**`、`packages/core_db/**`、`docs/**`、
`AGENTS.md`、`reports/**`、任何 `pubspec.yaml`。

---

## 5. 验收判据（必须逐条给证据）

### 5.1 单测（`packages/core_data/test/b93_*.dart`，新增）

必须覆盖：

1. 同一待办**连续两次 `pullToPlan`（不同日期）** ⇒ `plan_item` 中该 todo 的有效行**仍为 1**，
   且 `date` 被改写为第二次的日期；返回的 `planItemId` **等于第一次**（同一行）。
2. 同一待办**同一天**重复 `pullToPlan` ⇒ **不抛 `StateError`**、行数仍为 1、`date` 不变。
3. 改期且带 `plannedStart` ⇒ `planned_start` / `planned_end` 被更新，
   reminder 的 `remind_at` **跟随新日期**（断言具体毫秒值或与 `remindAtMillis` 一致）。
4. 改期**不带** `plannedStart`（`null`）⇒ 既有 `planned_start` **保留不变**。
5. `notifyPc` / `notifyMobile` 传 `null` ⇒ 既有提醒通道**保持不变**；传 `false` ⇒ 通道被关闭；
   传 `true` ⇒ 通道被打开。
6. `findTodoPlan`：有有效行时返回正确的 `planItemId` / `date` / `plannedStart` / 通道；
   无有效行时返回 `null`；`deleted_at` 非空或 `status='done'` 的行**不算**有效行。
7. `RecurringRepository.update`：改标题 / 星期 / 时刻 / 时长 / 起止日期 / 双端提醒后**回读一致**；
   非法参数抛 `ArgumentError`；不存在或已删除的 id 抛 `StateError`。
8. **鉴别力自证（R5）**：每个测试组至少有一条**能判红的红样本**，例如
   ① 把 A1.5 的「改期」临时改回「同天守卫 ⇒ 抛 `StateError`」⇒ 判据 1/2 必红；
   ② 把 `plannedStart == null ⇒ 保留既有时刻` 改成「清空」⇒ 判据 4 必红。
   回报里贴出**红样本**与**恢复后绿样本**两份日志（落盘到 `reports/` 下由控制器指定的目录，或回报正文给指针）。

### 5.2 静态与既有基线

- `dart analyze`（在 `packages/core_data` 目录内，**进程内设镜像**）⇒ 逐字 `No issues found!`。
- `dart test`（`packages/core_data`）⇒ **全绿**；把**跑前**用例数与**跑后**用例数都写进回报
  （控制器要按真实数字对齐门禁期望值，**不得**沿用旧基线）。
- `packages/core_domain` / `packages/core_db` / `packages/core_sync` **零改动**（用 `git status` 自证）。

---

## 6. 回报格式（worker → 控制器）

1. 改了什么：逐文件一句 + 关键 API 的最终签名。
2. `git status --porcelain=v1 -uall` 全文。
3. 测试：跑前/跑后用例数、失败数、`dart analyze` 原文（stdout+stderr 落盘路径）。
4. 鉴别力：红样本命令 + 关键输出 + 恢复后绿样本输出。
5. **A1.3 里判定的「有效行」终态集合**（查 `plan_item.customConstraints` 的实际结论）。
6. 发现的历史重复行数量与处置（只报告、不删）。
7. 未做 / 未验证 / 风险。
