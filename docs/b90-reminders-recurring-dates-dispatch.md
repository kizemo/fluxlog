# B90-W1 派工书：三类条目的「PC / 移动端提醒」开关 + 循环任务起止日期

> 批次：**B90**（用户 2026-12-14 新提三条需求中的第 1、2 条）
> 本派工书只覆盖需求 1 与需求 2。需求 3（日历页改版）由 **W2** 另派，见 §8。
> 控制器写集：`docs/`、`reports/`、`tools/`、`AGENTS.md`。**apps/** 与 **packages/** 只能由 worker 改。**

---

## 0. 一句话目标

让**待办、循环任务、添加到计划中的学习**这三类条目都能在创建时设置「是否在 PC 端提醒 / 是否在移动端提醒」，
并让**循环任务**支持起止日期（留空 = 从添加当天开始、无截止日期）。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动（`git status --porcelain=v1 -uall` 逐行自查并在回报里贴出）。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/task51-gate.ps1`；不写 `.ps1`；不改 `apps/desktop/pubspec.yaml`；不新增依赖。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站（本批 R3 未授权）。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | **drift 生成物 `packages/core_db/lib/src/connection.g.dart` 只能由 `dart run build_runner build` 产生，不得手改**。若 build_runner 因网络/依赖不可用而阻塞，**立刻回报控制器**，不要手改生成代码。 |
| C6 | **新列必须追加在表定义的最后一列之后**（`ALTER TABLE ADD COLUMN` 只能追加；新建库若插在中间，两条路径物理列序不一致）。 |
| C7 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（`Move-Item` / `Rename-Item`，**不删**），否则 OS Error 183 挂死。 |
| C8 | Flutter 命令的镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C9 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224：计数与提示常在 stderr）。 |

---

## 2. 现状（控制器 + 只读探查于 2026-12-14 勘察，行号可能有偏移，**以实际代码为准**）

### 2.1 提醒能力已经存在，但没有接到这三类条目上

- `packages/core_db/lib/src/tables.dart`：`reminder` 表已有 `notify_pc` / `notify_mobile` 两列（L899 / L905）与 CHECK（L918-919）。
- `packages/core_domain/lib/src/enums.dart:426`：`ReminderTargetType` 取值 = `plan_item` / `todo` / `habit` / `project`；
  **全仓无任何一处引用 `.todo` / `.habit` / `.project`** ⇒ 现有提醒**只可能指向 `plan_item`**。
- `packages/core_data/lib/src/repositories.dart:2732`：`ReminderRepository.upsertForPlanItem({planItemId, remindAt, notifyPc, notifyMobile})`
  是**唯一**写通道，`target_type` 写死为 `plan_item`（L2766 / L2782）；双通道都 false ⇒ 落墓碑（等价于不提醒）。
- `apps/desktop/lib/src/reminders/reminder_scheduler.dart`：PC 气泡读 `notifyPc`（L114），手机排期读 `notify_mobile`（L172），
  `_titleFor`（L202-221）**只查 `plan_item` 表**取标题。
- `apps/desktop/lib/src/reminders/reminder_checkboxes.dart:18`：`ReminderCheckboxes` 组件（PC key L28-29 / 手机 key L32-33 / 禁用说明 L36-37）。
- `packages/core_domain/lib/src/entities.dart:849-850`：`Reminder.notifyPc` / `notifyMobile` 默认 **false**。
- `apps/desktop/lib/src/widgets/timeline/slot_range_dialog.dart:206`：时间轴起止弹窗**已接线**（这一路早就能设提醒）。

### 2.2 三个入口的现状（两个是「写死的禁用态」）

| 入口 | 现状 |
|---|---|
| 待办池「加入主页计划」 `apps/desktop/lib/src/pages/todo_pool_page.dart:177-181` | `ReminderCheckboxes(value: ReminderSelection.none, onChanged: null, enabled: false)` —— **写死禁用**；注释 L174-176 说明原因：`pullToPlan` 只写 `plan_item.date`，不落 `planned_start` ⇒ 没有提醒时刻。`_planToMain` 在 L445-450。 |
| 右轨待办面板 `apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart` | 全文 **0 处** reminder；动作只有 `listOpen` / `create` / `pullToPlan`（L307 注释）。 |
| 循环任务对话框 `apps/desktop/lib/src/widgets/recurring_task_dialog.dart` | 字段 = 标题 / 星期 / 开始时刻 / 时长 / 备注（L222-312），**无提醒、无日期**。保存 `_submit` L108-211 → `repos.recurring.create(...)` L185-191 → `materializeDate(date)` L193。 |
| 移动端循环弹层 `apps/desktop/lib/src/mobile/mobile_recurring_sheet.dart` | 字段 L180-239 同上，**无提醒、无日期**。 |
| 「加入学习计划」对话框 `apps/desktop/lib/src/widgets/learning/add_learning_plan_dialog.dart:152-159` | `ReminderCheckboxes(value: ReminderSelection.none, onChanged: null, enabled: false)` —— **写死禁用**；注释 L153-154 说明原因：只写 `learning_session`，不落 `plannedStart` ⇒ 没有提醒时刻。`_confirm(int? minutes)` L39-61 → `repo.createPlan(...)` L50-55 → `repo.ensureWeek(weekStart)` L56。 |

### 2.3 循环任务的数据与物化

- `packages/core_db/lib/src/tables.dart:1089-1146`：`recurring_task` 12 列，**既无日期列也无 notify 列**；
  `start_minute` 是「一天中的第几分钟」，**不是日期**。
- `packages/core_data/lib/src/recurring.dart`：`create` L106-166（`changedFields` L145-150）→
  `materializeDate(String date)` L218-247（逐条过滤在 **L231-233**，掩码不命中就 `continue`；L236-238 脏数据防御）→
  `_materializeOne` L254-320（幂等查 L265-271 → 建 `plan_item` L282-292 → 写 `recurring_occurrence` L299-318）。
  **物化链从不写 `reminder`。**
- `packages/core_domain/lib/src/recurring_task.dart`：**只有纯工具**（`WeekdayMask` L24-95、`formatMinuteOfDay` L104、`parseMinuteOfDay` L121），
  **没有循环任务的领域实体类**（行类型是 drift 生成的 `RecurringTaskData`）。
- `packages/core_db/lib/src/migrations.dart:65`：`currentSchemaVersion = 12`；
  v11 加列的既有四件套见 `tables.dart` L894-905（末列铁律注释）、`migrations.dart` L165（`schemaV11ColumnNames`）、
  L290-294（onUpgrade 分支）、L442-454（`_addReminderNotifyColumns`，纯 `addColumn` + 幂等跳过已存在列）。

### 2.4 学习模块

- `packages/core_data/lib/src/learning.dart`：`createPlan` L636、`ensureWeek` L706。
- 表：`learning_plan`（`tables.dart:1570-1611`，列 `weekday_mask` / `daily_minutes` / `start_day`）、
  `learning_session`（L1616-1663，列 `plan_id` / `day` / `section_id` / `minutes` / `sort_order` / `status`）。
- **学习链路全程不碰 `plan_item`**（`apps/desktop/lib/src/widgets/learning/**` 内 `plan_item` 命中 0）。

---

## 3. 控制器裁决（**已拍板，worker 不得推翻**；如认为不可行，在回报里提出，**不要自行改设计**）

### D-1 三类条目的提醒**一律锚在 `plan_item`**

- `reminder.target_type` **不新增取值**，`ReminderTargetType` 枚举**不改**，
  **`reminder` 表不重建**。
  理由：`reminder_target_type_check` 只在**新建库**路径存在（`tables.dart:912-914`），
  SQLite 的 `ALTER TABLE ADD COLUMN` 加不了 CHECK ⇒ 迁移库要扩取值只能重建整表；
  本仓库**没有表重建先例**，重建会连带 `enum_constraint_parity_test.dart:77`、
  `constraints_test.dart:316`、`b79_reminder_notify_migration_test.dart:152` 三处约束断言与
  `docs/schema_v1.sql`（FROZEN）口径，风险远超收益。
- 于是：**每一条待办 / 循环任务 / 学习产生的提醒，都必须挂在一个真实存在的 `plan_item` 上**
  （`target_type='plan_item'`、`target_id=<plan_item id>`），复用现成的
  `ReminderRepository.upsertForPlanItem` 与现成的 PC 气泡 / 手机排期消费链路。
  `reminder_scheduler.dart` 的 `_titleFor` 因此**不需要改**（它只查 plan_item 标题）。

### D-2 待办（「待办列表」）

- **新增共用对话框** `apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart`（新文件）：
  - 入参：待办标题（只读展示）、默认日期（`YYYY-MM-DD`）；
  - 出参：`date`、`plannedStart`（int? 毫秒）、`notifyPc`、`notifyMobile`；
  - 控件 key（供测试定位）：`todo-plan-date`、`todo-plan-time`、`todo-plan-notify-pc`、`todo-plan-notify-mobile`、`todo-plan-confirm`。
  - **「提醒时刻」留空 ⇒ `plannedStart == null` ⇒ 不写 reminder**，两个勾选框按 `ReminderCheckboxes` 的 `enabled` 语义置灰不可勾。
  - 时刻格式沿用 `HH:mm`，**复用** `packages/core_domain/lib/src/recurring_task.dart` 的
    `parseMinuteOfDay` / `formatMinuteOfDay`（域层纯函数）。
- **待办池页** `pages/todo_pool_page.dart`：删掉 L177-181 那块**写死禁用**的 `ReminderCheckboxes`，
  改由「加入主页计划」动作弹该对话框；确认后写 plan_item（含 `planned_start`）+ reminder。
- **右轨待办面板** `widgets/timeline/todo_rail_panel.dart`：「加入计划」动作同样走该对话框（同一组件、同样的 key）。
- `TodoRepository.pullToPlan`：**加可选命名形参**（`plannedStart` / `notifyPc` / `notifyMobile`，默认 null / false），
  **不破坏既有调用**；落 plan_item 后按需调 `upsertForPlanItem`。
- **PC 通道与移动端通道默认都关**（与 `Reminder` 实体默认、`SlotRangeDialog` 现状一致）。

### D-3 循环任务

- **提醒**：`recurring_task` 新增两列 `notify_pc` / `notify_mobile`（INTEGER NOT NULL DEFAULT 0）⇒ **规则级开关**；
  桌面对话框与移动弹层各加一组 `ReminderCheckboxes`。
  物化时：若规则勾了任一通道，则为**物化出的 `plan_item`** 写一条 reminder，
  `remindAt` = 当天日期 + `start_minute` 折算的毫秒。
- **起止日期**：`recurring_task` 新增两列 `start_date` / `end_date`（TEXT，可空，存 `YYYY-MM-DD`）：
  - `start_date` **留空 ⇒ 落「添加当天」**（创建时的当天 ISO 日期）；
  - `end_date` **留空 / NULL ⇒ 无截止日期**。
  - **不加 CHECK 约束**（避免新建库与迁移库口径分歧，参照 v11 的取舍）；**范围校验放在 `core_data` 仓储层**。
- **物化过滤**：`materializeDate` 的逐条判断（现 L231-233 掩码判断处）**之前**加一条日期区间判断：
  `date < start_date` 或（`end_date != null` 且 `date > end_date`）⇒ `continue`。
  **不得改 `_materializeOne` 的事务边界与幂等逻辑**。
- **UI**：桌面对话框 + 移动弹层各加「起始日」（默认今天，可清空=今天）与「截止日」（默认空，可清空=无截止）两个日期输入；
  日期选择用 `showDatePicker`（桌面/移动同一套），控件 key：
  `recurring-dialog-start-date`、`recurring-dialog-end-date`、`mobile-recurring-start-date`、`mobile-recurring-end-date`。
- **默认**：两端提醒默认**关**；起始日默认**今天**；截止日默认**空**。

### D-4 添加到计划中的学习

- **学习计划行**（`learning_plan`）新增三列：`notify_pc`（INTEGER NOT NULL DEFAULT 0）、
  `notify_mobile`（INTEGER NOT NULL DEFAULT 0）、`remind_minute`（INTEGER，可空，**一天中的分钟数**，与
  `recurring_task.start_minute` 同一口径；NULL ⇒ 不提醒）。
- 「加入学习计划」对话框：加「提醒时刻 HH:mm」输入 + 把 L152-159 那块**写死禁用**的 `ReminderCheckboxes`
  改成受控可用；**时刻为空 ⇒ 勾选框置灰、且不生成任何 plan_item**。
- **学习会话物化时同步生成 `plan_item` + reminder**（D-1 的锚点要求）：
  `ensureWeek` 物化某一天的学习会话时，若该学习计划勾了任一通道，则
  ① 为该会话生成一条 `plan_item`（`planned_start` = 该日 + `remind_minute`，`planned_end` = `planned_start` + 会话 `minutes`，
     `source_type` 用学习语义，如 `'learning'`）；
  ② 按 `notify_pc` / `notify_mobile` 写一条 reminder（锚在这个 plan_item 上）。
  **两个通道都关时，学习模块行为与今天完全一致**（不生成 plan_item、不写 reminder）。
- **已知副作用（接受）**：开启提醒后，学习会话会出现在计划列表 / 时间轴里 ——
  这与用户「添加到计划中的学习」的口径一致，且是「两通道都关则零变化」的守门。

### D-5 域层纯函数

在 `packages/core_domain/lib/src/recurring_task.dart` 增加两个纯函数（域层只放纯逻辑，与该文件既有风格一致）：

- `bool isWithinRecurringRange(String date, String? startDate, String? endDate)`
  —— 闭区间；`startDate` 为 null 视为不限、`endDate` 为 null 视为不限；**非法日期一律判 false**。
- `String effectiveRecurringStartDate(String? startDate, String today)`
  —— `startDate` 为空 / 非法 ⇒ 返回 `today`（即「留空 = 添加当天」）。

`core_data` 与 UI **共用**这两个函数，不许各写一份。

### D-6 迁移（v12 → v13，一次做完）

- `packages/core_db/lib/src/migrations.dart`：`currentSchemaVersion` **12 → 13**；
  新增 `schemaV13ColumnNames`（按表分组：`recurring_task` = {`start_date`,`end_date`,`notify_pc`,`notify_mobile`}，
  `learning_plan` = {`notify_pc`,`notify_mobile`,`remind_minute`}）；
  `onUpgrade` 加 `if (from < 13 && to >= 13) { ...; upgraded = true; }` 分支；
  实现仿 `_addReminderNotifyColumns`（L442-454）：**纯 `m.addColumn`**，
  用 `PRAGMA table_info` 跳过已存在列（**幂等**），**不重建表、不加 CHECK**。
- `packages/core_db/lib/src/tables.dart`：`RecurringTask`（L1089-1146）加 4 列、`LearningPlan`（L1570-1611）加 3 列，
  **全部追加在各自最后一列之后**（C6）。
- `packages/core_db/lib/src/connection.g.dart`：**必须** `dart run build_runner build --delete-conflicting-outputs` 重生成（C5）。
- `recurring_task` 是 v2 新表，**不在** `docs/schema_v1.sql` 的 14 张表里 ⇒ **不需要**改 `schema_consistency_test.dart`
  的白名单，也**不需要**改 `docs/schema_v1.sql`（FROZEN）。
- **既有硬编码版本断言 12 的测试文件全部要改成 13**（照 `docs/b81-ledger.md` L118 的清单逐个改）：
  `b44_origin_ref_migration_test.dart`、`b69_sync_schema_test.dart`、`b79_reminder_notify_migration_test.dart`、
  `habit_v8_frequency_test.dart`、`learning_v4_migration_test.dart`、`learning_v6_migration_test.dart`、
  `learning_v7_split_test.dart`、`migration_test.dart`。

---

## 4. 写集表（**只有这些文件可以改**）

| # | 路径 | 预期改动 |
|---|---|---|
| S1 | `packages/core_db/lib/src/tables.dart` | `RecurringTask` +4 列、`LearningPlan` +3 列（末列铁律） |
| S2 | `packages/core_db/lib/src/migrations.dart` | v13：版本号、`schemaV13ColumnNames`、onUpgrade 分支、两个 `addColumn` helper |
| S3 | `packages/core_db/lib/src/connection.g.dart` | **build_runner 生成物**（不得手改） |
| S4 | `packages/core_domain/lib/src/recurring_task.dart` | 新增 D-5 两个纯函数 |
| S5 | `packages/core_data/lib/src/recurring.dart` | `create` 加 4 形参 + `changedFields`；`materializeDate` 加区间过滤；物化时按需写 reminder |
| S6 | `packages/core_data/lib/src/learning.dart` | `createPlan` 加 3 形参；`ensureWeek` 物化时按需生成 plan_item + reminder |
| S7 | `packages/core_data/lib/src/repositories.dart` | `TodoRepository.pullToPlan` 加可选形参并写 reminder |
| S8 | `apps/desktop/lib/src/widgets/timeline/todo_plan_dialog.dart` | **新文件**：待办「加入计划」对话框 |
| S9 | `apps/desktop/lib/src/pages/todo_pool_page.dart` | 去掉写死的禁用勾选框；「加入主页计划」走新对话框 |
| S10 | `apps/desktop/lib/src/widgets/timeline/todo_rail_panel.dart` | 「加入计划」走新对话框 |
| S11 | `apps/desktop/lib/src/widgets/learning/add_learning_plan_dialog.dart` | 加「提醒时刻」+ 启用勾选框；保存带通道 |
| S12 | `apps/desktop/lib/src/widgets/recurring_task_dialog.dart` | 加提醒勾选框 + 起止日期输入；保存带 4 个新值 |
| S13 | `apps/desktop/lib/src/mobile/mobile_recurring_sheet.dart` | 同上（移动端） |
| S14 | `apps/desktop/lib/src/reminders/reminder_checkboxes.dart` | **仅在必要时**改（例如需要暴露「时刻为空即置灰」的受控用法）；不改语义 |
| S15 | `apps/desktop/lib/src/l10n/l10n_keys.dart` | 新增键常量 + 映射表 |
| S16 | `apps/desktop/lib/src/l10n/parts/dialog.dart` | 新增 getter 的抽象声明 + 中文表 + 英文表**三处同改** |
| S17 | `apps/desktop/lib/src/l10n/parts/common.dart` | 同上（若新文案放这里） |
| S18 | `apps/desktop/lib/src/mobile/mobile_strings.dart` | 移动端新文案（中英） |
| S19 | `packages/core_db/test/**`（新增 + 既有版本断言文件） | v13 迁移测试；既有 8 个版本断言 12→13 |
| S20 | `packages/core_domain/test/**` | D-5 两个纯函数的用例 |
| S21 | `packages/core_data/test/**` | recurring 起止日期、todo 带提醒、learning 带提醒的仓储用例 |
| S22 | `apps/desktop/test/**` | 三个入口 + 移动端的控件行为用例 |
| S23 | `reports/b90/**` | **自验日志与产物**（允许写；不改动 `reports/task51-gate.ps1`） |

**写集外零改动。** 下列文件**不得**碰：`AGENTS.md`、`docs/**`、
`reports/task51-gate.ps1`、`tools/**`、`apps/desktop/pubspec.yaml`、根 `pubspec.yaml`、根 `pubspec.lock`。

> 若确需写集外文件（例如 `apps/desktop/lib/src/l10n/app_localizations.dart`），
> **先在回报里说明理由，等控制器追认**，不要先改了再报。

---

## 5. 行为契约（验收判据，逐条可测）

1. 待办「加入计划」对话框：填时刻 + 勾 PC ⇒ 落库有一条 `plan_item`（`planned_start` 非空）与一条
   `reminder`（`target_type='plan_item'`、`notify_pc=1`、`notify_mobile=0`、`remind_at` = 该日该时刻）。
2. 同上但两通道都勾 ⇒ 两个 flag 都是 1。
3. 同上但时刻留空 ⇒ **不写 `reminder`**（`plan_item` 照写，`planned_start` 为空）。
4. 循环任务：勾 PC 通道后物化 ⇒ 生成的 `plan_item` 对应一条 `reminder`（`notify_pc=1`）；未勾 ⇒ 无 reminder。
5. 循环任务：`start_date` 之前 / `end_date` 之后的日期，`materializeDate` **不产生** `plan_item` 与 `recurring_occurrence`；
   区间内的正常产生。
6. 循环任务：起始日留空 ⇒ 落库 `start_date` = 创建当天（ISO）；截止日留空 ⇒ `end_date` 为 NULL 且**永久不物化截止**。
7. 学习计划：勾任一通道 + 填时刻 ⇒ `ensureWeek` 物化出的学习日各有一条 `plan_item` + 一条 `reminder`；
   两通道都关 ⇒ **既无 plan_item 也无 reminder**（学习模块与今天行为一致）。
8. 迁移：v12 库升级到 v13 ⇒ 两张表的新列齐全、**物理列序固定**、老行原样保留、
   新列取默认值（`notify_* = 0`、日期列 NULL）；重复打开幂等（再升一次不重复加列、不报错）。
9. 新建库与 v12 升级库的 `recurring_task` / `learning_plan` **列名与列序一致**。

---

## 6. 单测要求（必须新增，不得只靠自测）

| 组 | 文件 | 至少覆盖 |
|---|---|---|
| T1 | `packages/core_db/test/`（新文件，命名带 `b90`） | v13 迁移：新建库列齐全+列序、v12 夹具升级、老行保留、幂等；既有 8 个版本断言文件改 13 |
| T2 | `packages/core_domain/test/`（新文件） | `isWithinRecurringRange` / `effectiveRecurringStartDate`：边界闭区间、null 端、非法日期、留空=今天 |
| T3 | `packages/core_data/test/`（新文件或扩现有 recurring/learning/reminder 文件） | 循环任务：创建落库 4 个新值、留空=当天、区间内物化、区间外不物化、勾通道才写 reminder；待办：带时刻写 plan_item+reminder、时刻空不写；学习：勾通道物化出 plan_item+reminder、双关零产出 |
| T4 | `apps/desktop/test/`（新文件，命名带 `b90`） | 三个入口对话框/弹层的勾选框可用性（时刻空⇒置灰）、保存后参数落到仓储调用、移动端新文案中英 |

---

## 7. worker 自验（W1–W9，**逐条执行并把退出码与逐字关键行贴进回报**）

| # | 命令 | 期望 |
|---|---|---|
| W1 | `dart run build_runner build --delete-conflicting-outputs`（cwd=`packages/core_db`） | exit 0；**只有 `connection.g.dart` 变化** |
| W2 | `dart test`（cwd=`packages/core_db`） | 全绿 |
| W3 | `dart test`（cwd=`packages/core_domain`） | 全绿 |
| W4 | `dart test`（cwd=`packages/core_data`） | 全绿 |
| W5 | `dart test`（cwd=`packages/core_sync`） | 全绿（不应受影响） |
| W6 | `flutter analyze`（cwd=`apps/desktop`） | stdout 逐字 `No issues found!` |
| W7 | `flutter test --reporter compact`（cwd=`apps/desktop`） | 全绿；**报出确切用例数**（B89 收口基线 **1865**，本批增量 = 新增用例数） |
| W8 | 形态自查：改动 Dart 文件的行尾 / BOM / `print(` 计数 | LF、无 BOM、`print(`=0 |
| W9 | `git status --porcelain=v1 -uall` | **逐行**对照写集表 S1–S23，无越界 |

- 跑 W6/W7 之前先按 **C7** 挪走 `apps/desktop/build/test_cache/build`。
- W6/W7 的 stdout 与 stderr **都要落盘**到 `reports/b90/`（C9）。
- W7 的 compact 日志用 `\r` 覆盖同一行，**按文件名 grep 不到用例名**属正常；
  逐例证据请另跑该测试文件 `--reporter expanded` 留档。
- **门禁实参**：回报里必须写明 `-ExpectDesktopTests <W7 实测数>`（控制器用它跑权威门禁）。

---

## 8. 与 W2（需求 3 · 日历）的边界

W2 负责：日历页去掉「本月 / 要补的 / 图例」三段（右栏的三个小节，
l10n key = `calendarRailTitleMonth` / `calendarRailTitleTodo` / `calendarRailTitleLegend`），
并新增「当日添加到计划中的列表」（默认显示选中日期，切换日期即换列表）。

- **W2 不动** `packages/**`，**不动** `S1–S14 / S16–S18`**（W1 的写集）**；
  `apps/desktop/lib/src/l10n/l10n_keys.dart`（S15）**两棒都会碰** ⇒ **必须串行**：W1 先做完、W2 再开始，
  W2 开始前**重新读** `l10n_keys.dart` 现状再改。
- W1 **不得**改日历相关文件（`pages/calendar_page.dart`、`widgets/calendar_side_rail.dart`、
  `widgets/calendar_month_view.dart`、`l10n/parts/calendar.dart`）。

---

## 9. 回报格式（严格照抄这五节）

1. **实际改动文件清单**：路径 / 字节数 / sha256 前 16 / 形态（LF、BOM、`print(` 计数）。
2. **写集外零改动**：`git status --porcelain=v1 -uall` 的完整输出 + HEAD sha。
3. **W1–W9 逐条**：命令 / 退出码 / 逐字关键行（测试给最终计数行，如 `+1865: All tests passed!`）。
4. **契约逐条对照**：§5 的 1–9 条各一句「已满足 / 未满足（原因）」。
5. **未做 / 未验证 / 已知限制 / 遇到的坑**（含 build_runner 是否可用、是否有计划项落到不该落的表）。

> 复选框由**控制器**打，worker 不要改 `docs/`。
