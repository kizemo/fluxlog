# B96 · W2 派工书：日志页清单编辑 / 任务详情 —— 起止时刻改下拉 + 删「持续时间」「清除时刻」

> 你是 **worker 子会话**，只实现本派工书写集内的内容。派工书是唯一实现契约（AGENTS.md §2 R8）。
> **模型口径（R8 偏离，已由控制器登记）**：本棒**不覆盖模型 = 继承控制器会话模型**，`effort=max`。
> 不要猜模型键、不要改模型、不要改仓库根任何配置文件。

---

## 0. 背景（最小上下文）

FluxLog（知行日志）是 Flutter 桌面应用，仓库根 `F:\soft\00selfmade\fluxlog`，桌面端在 `apps\desktop`。
日志页（时间轴 / 今日页）里，计划条目（任务）的**详情弹窗**在
`apps\desktop\lib\src\widgets\timeline\plan_item_detail_dialog.dart`。
它有两个入口：**未排时段带（清单）与时间轴方格（任务详情）** —— 两处调的是**同一个弹窗**，改一处即两处生效。

用户当轮对该弹窗的诉求（原文）：

> 日志页面，清单编辑、任务详情中，去除**持续时间**、**清除时刻**按钮；开始和结束时间，在小时和分钟点击，要求可以弹出下拉对数字进行点击选择。

拆成三条可验收的子需求：

- **U3-a**：不再有「持续时间」区块（标签 + 两个 −/+ 步进行 + 总时长文本）。
- **U3-b**：不再有「清除时刻」按钮（那个 `TextButton`）。
- **U3-c**：**开始**与**结束**两个时刻**都**改成「点小时弹下拉、点分钟弹下拉」的数字选择器。

---

## 1. 盘面事实（控制器已回读源码，逐条属实）

`plan_item_detail_dialog.dart` 现在的 §⑤ 区块（自上而下）：

1. `Text(l10n.timelineDurationLabel, ...)` —— 标签文案 zh「持续时间」/ en「Duration」。
2. `TimeField(minuteOfDay: startMinute, onChanged: _onStartPicked)` —— **只有开始**是小时/分钟下拉。
   `TimeField`（`apps\desktop\lib\src\widgets\time_field.dart`）= 小时 `DropdownButton`（0..23）+ 分钟 `DropdownButton`（0..59）
   + 一个自带的清除图标 ⊗（key `time-field-clear`，tooltip「清除时间 / Clear time」，`onChanged(null)`）。
3. `startMinute == null` 时显示「未排时段」空态文本（key `plan-detail-unscheduled`）。
4. 两个 `_DetailStepperRow`（开始 / 结束）：只有 `−` / `+` 步进按钮（15 分钟粒度），**没有下拉**；
   key `plan-detail-start` / `plan-detail-end`。
5. 总时长文本 `l10n.timelineTotalMinutes(endMinute - startMinute)`（key `plan-detail-duration`）。
6. 「清除时刻」`TextButton`（key `plan-detail-clear-time`，文案 `l10n.todayClearTime`，`onPressed: _clearTime`）。
7. 其后是 `ReminderCheckboxes`（`enabled: startMinute != null`）与删除按钮。

既有语义（**不许破坏**）：

- **提醒语义**：没有开始时刻 ⇒ 没有提醒时刻 ⇒ 提醒勾选禁用（B5 / B79 口径）。
- `_clearTime()`（B95 引入）：清时刻的**同时**把两个提醒勾选归零。
- 保存语义（`plan_item_detail_save.dart`）：已排 + 清空 ⇒ 走 `store.clearSchedule`（两列置 NULL，行不删不软删，走 oplog）；
  未排 + 未选 ⇒ **不写**时刻列。
- `endMinute` 可空；`resolvedEnd = end ?? start + kSlotMinutes`。

---

## 2. 写集（**唯一**允许改动的路径；越界即违规）

- `apps\desktop\lib\src\widgets\timeline\plan_item_detail_dialog.dart`
- `apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart`（**仅在**保存分支必须跟着改时才动；不动也要在报告里说明理由）
- `apps\desktop\test\timeline_plan_detail_test.dart`
- `apps\desktop\test\b95_clear_time_test.dart`
- `apps\desktop\test\b93_plan_detail_reminder_test.dart`
- `apps\desktop\test\b96_detail_time_picker_test.dart`（**新建**）

**禁改**：`packages\**`、`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\providers.dart`、
`apps\desktop\lib\src\widgets\time_field.dart`（共用控件，**不改它**）、`apps\desktop\pubspec.yaml`、
`apps\desktop\test\` 下**除上面四份**之外的任何文件（若别的测试文件因本改动必红，
**不要改它**，报告里点名，交控制器裁决）。

---

## 3. 任务

### T1（U3-a）删掉「持续时间」区块

从弹窗里**删除**：

- 标签行 `l10n.timelineDurationLabel`（「持续时间」/「Duration」）；
- 两个 `_DetailStepperRow`（开始 / 结束，key `plan-detail-start` / `plan-detail-end`）—— 随之 `_DetailStepperRow` 这个私有类
  若再无引用就一并删掉（不留死代码）；
- 总时长文本（key `plan-detail-duration`）。

### T2（U3-c）开始 / 结束都换成 `TimeField` 下拉

- **开始**：保留既有 `TimeField`（小时/分钟下拉），在其上方加一个小标签 `l10n.timelineStartLabel`（「开始」/「Start」）。
- **结束**：**新增**一个 `TimeField`，标签 `l10n.timelineEndLabel`（「结束」/「End」），受控值 = `endMinute`。
- **零新增 l10n getter**：只用既有 `timelineStartLabel` / `timelineEndLabel`。
- `TimeField` 的分钟列表是 0..59 ⇒ **结束时刻也用 0..59**，**不许**给结束另造一套 15 分钟格线口径
  （同一个窗里两套分钟语义会让人怀疑数据）。15 分钟格线是**网格**语义，不是**输入**语义。
- 不改 `time_field.dart` 本身。

### T3（不变式与语义）

1. **`end > start`**：用户选出的结束时刻 `<= start` ⇒ 顺延为 `start + kSlotMinutes`（与既有 `_bumpEnd` / `_bumpStart` 同口径）；
   用户改开始时刻导致 `start >= end` ⇒ 结束同步顺延。**不产生零长 / 负长条目**；不新增报错文案（零新增 l10n）。
2. **清空路径保留**：被删掉的「清除时刻」按钮，其能力由 `TimeField` 自带的 ⊗（`onChanged(null)`）承担。
   ⇒ `_onStartPicked(null)` 必须**同时**：把开始与结束**都置空**、把两个提醒勾选**归零**（等价于旧 `_clearTime` 的效果），
   保存时走既有「已排 + 清空 ⇒ `clearSchedule`」分支。
   （旧 `_clearTime` 若因此没有引用，就删掉它，但**语义必须转移到位**。）
3. **提醒语义不动**：无开始时刻 ⇒ 提醒勾选禁用（`enabled: startMinute != null`）；有开始时刻才可能设提醒时刻。
4. **「未排时段」空态**：开始为空时仍显示 `plan-detail-unscheduled`（文案复用 `l10n.unscheduledStripTitle`）。
5. 弹窗内容变矮了（原：标签 + 2 步进行 + 总时长 + 清除按钮 ⇒ 现：标签 + 2 个 TimeField）⇒ 弹窗高度**下降**，不会有新的溢出；
   但请确认 `AlertDialog(scrollable: true)` 下不出现 RenderFlex 溢出。

### T4（零 l10n 变更）

**不许**新增 l10n getter、**不许**改 `apps\desktop\lib\src\l10n\` 下任何文件。

---

## 4. 验收（你必须自证，控制器会复核）

1. **analyze**：在 `apps\desktop` 内 `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ 必须**逐字** `No issues found!`。
2. **跑测试前**挪缓存（R2）：`Move-Item apps\desktop\build\test_cache\build apps\desktop\build\test_cache\build_stale_<时间戳>`（改名，不删）；
   然后 `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ 全绿，并**如实报出最终用例总数**。
3. **既有测试更新**：`timeline_plan_detail_test.dart` / `b95_clear_time_test.dart` / `b93_plan_detail_reminder_test.dart` 里
   锁了 `plan-detail-duration` / `plan-detail-start` / `plan-detail-end` / `plan-detail-clear-time` 的断言 ⇒ 逐个改成新契约
   （**只改断言以匹配新契约，不许削弱语义**：该断言「现在没有这些东西」时要写成「找不到该 key」而不是删掉整条用例）。
   先 grep 全 `apps\desktop\test\` 找齐所有引用点，越界的在报告里点名。
4. **新用例** `b96_detail_time_picker_test.dart` 至少覆盖：
   - 弹窗里**没有** `plan-detail-duration` / `plan-detail-start` / `plan-detail-end` / `plan-detail-clear-time`；
   - **有**两个 `TimeField`（`time-field-hour` / `time-field-minute` 两个 key 各出现两次，或按你的实现给出稳定锚点）；
   - 结束时刻下拉选到 `<= start` ⇒ 顺延一格（`end == start + kSlotMinutes`）；
   - 经 ⊗ 清空 ⇒ 起止双空 + 两个提醒勾选**归零**；
   - 提醒勾选在无开始时刻时**禁用**。
5. **鉴别力自证（R5）**：至少一条**红样本**（例如把结束时刻的顺延逻辑去掉 / 把提醒归零去掉）⇒ 新用例**判红**；
   恢复后**再跑一次确认全绿**。两次日志落盘（`reports\b96-w2-red.txt` / `reports\b96-w2-green.txt`）。
6. **源码卫生**：`.dart` 文件 **LF 换行、无 BOM、无 `print(`、无 `[\x00-\x08]` 控制字符**。
7. **写报告** `reports\b96-w2-report.md`（中文即可）：逐条对 T1/T2/T3、删除/保留清单、
   「清除能力如何保留」的说明、红/绿日志路径、最终用例总数、analyze 原话、**你发现但无权修改的越界项清单**。

---

## 5. 纪律（越界即回滚）

- 只改 §2 列出的文件；**不许** commit / push / 打 tag；**不许**改版本号。
- 不许改 `packages\**`、不许改 `l10n\`、不许改 `providers.dart`、不许改 `time_field.dart`、不许改 `pubspec.yaml`。
- 结论要打在**运行时产物**上；真机像素取证由控制器做。
- 拿不到证据就如实写「未做 + 遗留」。
- 完成后**不要**碰 `AGENTS.md` / `docs\b81-ledger.md` / 计划文件的复选框（控制器独占，R6）。
