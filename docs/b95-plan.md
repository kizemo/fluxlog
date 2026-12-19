# B95 计划：B93 遗留缺陷修复棒（清除时刻落库 + 未排期条目不再被静默排 09:00）+ 1.2.24 候选包

> 批次：**B95**（2026-12-15，接 B94 收口棒）
> 上游权威文档：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 244–271、§7.18）、`docs\handoff-b94-20261215.md`、`docs\b81-ledger.md` §48.7 / §49、`docs\b94-plan.md`
> 控制器写集：`docs\` `reports\` `tools\` `AGENTS.md`、仓库根 `README.md`。**`apps\**` 与 `packages\**` 只能由 worker 子会话改（R1）。**
> 真源优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 现状快照（2026-12-15 盘上回读，非凭记忆）

| 项 | 值 |
|---|---|
| HEAD | `54805e6`（`docs: record B94 gate round 7 on final clean tree`） |
| 工作树 | **干净**（`git status --short -uall` = 0 条） |
| 源码版本 | 1.2.23+21（`apps\desktop\pubspec.yaml` / `lib\src\app_version.dart`） |
| `release\` 顶层 | `fluxlog-Setup-1.2.23.exe` 23,681,175 B、`fluxlog-android-1.2.23-arm64.apk` 42,507,793 B（各 1 个，符合 R3） |
| 站内 | 1.2.23 |
| 门禁基线（第 7 轮 `reports\b94\gate-round7.txt`） | desktop **1906** / core_data **487** / core_db **238** / core_domain **110** / core_sync **177** |
| B95 已有登记 | **无**（仓库内无 `b95*` 计划 / 派工 / 台账节） |

---

## 1. 缺陷事实（盘上回读，非转述；三条均坐实）

### D-①「清除时刻」不能真正清掉 `plan_item.planned_start`（**坐实**）

`apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart:82-93` 源码注释自认：

> 仓储没有「清除 planned_start」的入口（`TimelineStore.reschedule` 两参都非空），所以 `result.startMinute == null` 时只能什么都不写。

连带事实：`TimelineStore.reschedule`（`timeline_store.dart:225`）要求 `startMinute` / `endMinute` 均非空；`PlanItemDetailResult.startMinute` 已是 `int?`（B93 起可清空），但 `endMinute` 仍是**非空 `int`**；`showPlanItemDetailDialog` 的 `defaultStart` / `defaultEnd` 也是必填非空 `int`。

⇒ 用户在详情窗清掉时刻后保存，`planned_start` / `planned_end` **保持旧值**，界面上的「清除时刻」等于无效。根因在数据层缺「清空时刻」入口。

### D-② 未排期条目点开保存被**静默排到 09:00**（**坐实**）

`apps\desktop\lib\src\widgets\timeline\unscheduled_strip.dart:34`（`_fallbackStartMinute = 9 * 60`）、`:132-138`：

```
final int start = row.plannedStart ?? _fallbackStartMinute;
... defaultStart: start, defaultEnd: row.plannedEnd ?? start + _fallbackDurationMinutes
```

详情窗的 `defaultStart` 必填非空 ⇒ 未排期条目（`planned_start` / `planned_end` 皆空）点开后必然带 09:00；用户不动直接保存 ⇒ `savePlanItemDetails` 判定 `start != item.plannedStart`（540 ≠ null）⇒ 触发 `store.reschedule(09:00)` ⇒ **该条被写成 09:00 并离开未排期带**。

⚠️ **位置订正**：台账 §48.7 ③ 记为「移动端…（`unscheduled_strip.dart:34/:37`）」，但该文件在 `apps\desktop\lib\src\widgets\timeline\`，只被 `today_page.dart` 引用 ⇒ **缺陷在桌面端**，台账归错位置。缺陷本身成立，本棒修。

### D-③ 台账 §48.7 ④「移动端无循环任务列表入口」**不成立（台账订正项）**

`apps\desktop\lib\src\mobile\mobile_more_tab.dart:124` 渲染 `const MobileRecurringSection()`；`mobile_recurring_tab.dart` 内该组件是真 DB 列表（`mobileRecurringRulesProvider` → `recurring.watchAll()`）+ 「+ New rule」新建入口 + 空态；B93 安卓真机帧 `reports\b93\adb-more-tab.png` 已拍到「Recurring plans / + New rule / No recurring rules yet」。

⇒ 本棒**不改代码**，只在台账里订正该条。

---

## 2. 目标

1. **G1** 详情窗「清除时刻」真正落库：清空后 `planned_start` / `planned_end` 置空，行不删、不软删，同步侧能收到（走 oplog）。
2. **G2** 未排期条目点开详情窗**不再回落 09:00**：窗口显示「未排期」空态；不选时间直接保存 ⇒ 保持未排期；选时间 ⇒ 照常写入。
3. **G3** 台账订正 D-③ 与 §48.7 ③ 的位置归属。
4. **G4** 抬版本到 **1.2.24+22**，出**候选包**（落 `release\_candidate-1.2.24\`，**不进 `release\` 顶层**）+ 本机静默安装 + 真机抓帧取证（清除时刻后条目回到未排期带）。
5. **G5** B94 遗留①「真机通讯录整链」如实登记**未取证**，并备好「用户填完生日后一键补证」的装置。

---

## 3. 范围与不做项

**做**：上列 5 条。

**不做（明写，避免 worker 越界）**：
- **不做对外分发**（R3 + relay 人工验收点）：不抬 `release\` 顶层包、不上站内、不打 tag、不发 GitHub Release、**不 commit / push**。候选包与源码版本变更**留在工作树**，收口时如实登记。
- 不动 `apps\desktop\lib\src\providers.dart`（B93 建立的护栏）。
- `packages\core_db\**` 本棒**零改动**（schema 仍 v14）。
- 不改 `docs\schema_v1.sql`（v1 FROZEN 参考件，14 表）。
- 不扩 `reminder.target_type`（守 B90 裁决）。
- 不新增任何第三方依赖。
- 不做日历 / 节日 / 通讯录相关改动（B94 已结账）。
- 不顺手改 `sortPlanItemsForDisplay` 生产零调用（B94 已登记「只记不改」）。

---

## 4. 设计决策（D1–D8）

| # | 决策 | 理由 |
|---|---|---|
| **D1** | 清除时刻的落库入口放 **core_data `PlanItemRepository.clearSchedule(String id)`**：写 `planned_start = NULL` / `planned_end = NULL`，走 oplog writer（与 `setQuadrant` 写 null 同款），行不存在抛 `StateError`，无变化则不写。 | 根因在数据层；UI 层直接改库会破分层。桌面侧只调它，不复制数据逻辑。 |
| **D2** | 详情窗「清除时刻」控件**复用既有 l10n getter `todayClearTime`**（zh「清除时刻」/ en「Clear time」），**不新增 getter**。 | l10n 三处计数断言（`test\l10n_base_test.dart:36/:37/:156` = 1004 / 1004 / 1088）保持不变，规避 B94 踩过的「计数三处漏改即红」。 |
| **D3** | `PlanItemDetailResult.endMinute` 由 `int` 改为 `int?`（清时刻 ⇒ 起止同时为空）；`showPlanItemDetailDialog` 的 `defaultStart` / `defaultEnd` 同步改可空。 | 清空时刻必须能表达「起止皆空」，否则无法落库。 |
| **D4** | 未排期条目打开详情窗 ⇒ 传 `defaultStart = null` / `defaultEnd = null` ⇒ 窗口显示「未排期」空态（**不回落 09:00**）。 | 直击 D-② 根因：默认值不再由调用方硬塞 09:00。 |
| **D5** | 保存语义分两条：<br>① 原条目**已排时刻** 且用户清空 ⇒ 调 `clearSchedule`（回未排期带）；<br>② 原条目**未排** 且用户未选时间 ⇒ **不写时刻列**（保持未排期）；选了时间 ⇒ 照既有 `reschedule` 写入。 | 与「没改不写」「没有开始时刻就没有提醒时刻」（B5 / B79）两条既有口径一致。 |
| **D6** | 时刻为空 ⇒ 提醒侧不变：既有活提醒落墓碑、不新建提醒。 | 沿用 B5 / B79 契约，本棒不改提醒语义。 |
| **D7** | 桌面侧改动集中在 `apps\desktop\lib\src\widgets\timeline\`（`plan_item_detail_dialog.dart` / `plan_item_detail_save.dart` / `unscheduled_strip.dart` / `timeline_store.dart`）+ 全部受 `endMinute` 可空影响的调用方（worker 自行 grep 全仓引用点逐一修）。 | 写集 = `apps\desktop\lib\**` + `apps\desktop\test\**`（与 B94 W2 同款）。 |
| **D8** | 抬版本 **1.2.24+22**，**严格在 W2 收工后**串行（与 B94 W4 同序：W2 也写 `apps\desktop\test\**`）。 | 写集重叠必须串行（R8）。 |

---

## 5. 任务分解与写集表（写集互斥）

| Worker | 范围 | 写集（唯一允许改动的路径） | 依赖 |
|---|---|---|---|
| **W1** | core_data：清除时刻的仓储入口 + 包级单测 | `packages\core_data\lib\src\repositories.dart`、`packages\core_data\test\b95_*.dart` | 无 |
| **W2** | 桌面 Dart：详情窗「清除时刻」控件 + 未排期不再回落 09:00 + desktop 单测 | `apps\desktop\lib\**`、`apps\desktop\test\**` | **W1**（调 `clearSchedule`） |
| **W3** | 抬版本 1.2.24+22 | `apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart`、`apps\desktop\lib\src\l10n\parts\about.dart`（zh+en）、`apps\desktop\test\task46_font_version_test.dart`、`b37_learning_display_test.dart`、`b38_learning_alignment_test.dart`、`b43_learning_seed_test.dart` | **W2**（串行） |

**护栏**：`apps\desktop\lib\src\providers.dart` 任何 worker 都不许改；`packages\core_db\**` 本棒零改动。

**派工书**：`docs\b95-dispatch-w1-core-clear-schedule.md`、`docs\b95-dispatch-w2-desktop-clear-time.md`、`docs\b95-dispatch-w3-version.md`。

**模型（R8）**：R8 登记的 `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 已于 2026-12-15 从运行时目录移除，且本运行时要求 `provider/model` 语法 ⇒ 键不可用时**不猜键**：改为「**不覆盖模型 = 继承本会话模型**」+ 显式 `effort=max`，并在派工书首段向 worker 声明该口径（B94 W5 已接受此偏离）。

---

## 6. 验收判据（控制器亲跑）

| 门禁 | 期望 |
|---|---|
| `flutter analyze`（apps\desktop） | 逐字 `No issues found!` |
| desktop 全量测试 | **1906 + N2**（N2 = W2 新增用例数，控制器亲跑 `-ExpectDesktopTests <实测>`） |
| `packages\core_data` 全量 | **487 + N1**（N1 = W1 新增用例数） |
| core_db / core_domain / core_sync | 238 / 110 / 177（**本棒零改动，必须逐字不变**） |
| 越界比对 | `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` |
| 760 宽英文态余量 | ≥ 1.00 px（`test\b14_tab_scale_test.dart`）—— **不得放宽阈值** |
| 候选包 | `release\_candidate-1.2.24\fluxlog-Setup-1.2.24.exe`；**`release\` 顶层 exe 仍 = 1（1.2.23）**；站内仍 1.2.23 ⇒ `SITE_VERSION_CHECK=PASS` |
| 装机真机 | 静默安装 → 启动 → 抓帧证明「已排条目清除时刻后回到未排期带」；`release\` 顶层包不被动 |
| 鉴别力自证（R5） | 每个 worker 至少一条**红样本**（改坏实现 → 判据必红）＋恢复后绿样本日志 |

**红线**：门禁判据过期只**对齐实测基线**，**不得**放宽任何数量、阈值或判红规则（坑 254 / 236）。白名单只**精确登记**新文件路径，不放宽（坑 254）。

---

## 7. 风险与已知坑

| # | 风险 | 对策 |
|---|---|---|
| 1 | `endMinute` 改可空 ⇒ 波及所有引用点，编译面可能比预期大 | 派工书写死「grep 全仓 `PlanItemDetailResult` / `.endMinute` 引用点逐一修」，并在 analyze 报错处逐一收敛 |
| 2 | 详情窗需新增控件可能顺手加 l10n getter ⇒ l10n 三处计数红 | D2 强制**零新增 getter**（复用 `todayClearTime`）；万不得已须回报 N 并同步改三处计数 |
| 3 | 门禁 `OUT_OF_SET` 因新测试文件判红（坑 254） | 控制器在 W1/W2 收工后精确登记 `$patterns` / `$pkgAllowed`，再复跑整轮 |
| 4 | 同 workspace 两个 `dart test` 并存 ⇒ 启动期 `PathAccessException`（坑 270） | 同一包**串行**跑；构建与测试**严格串行**（坑 256） |
| 5 | worker 落盘的 `.ps1` 带中文注释 ⇒ `PS1_ASCII_VIOLATIONS` 判红（坑 271） | 派工书写死「`.ps1` 纯 ASCII + CRLF + 无 BOM，**注释必须英文**」；控制器先用 `reports\task57-ps1-ascii-scan.ps1` 秒级复扫 |
| 6 | 出包/装机耗时；`release\` 顶层动不得 | 候选包落 `release\_candidate-1.2.24\`，顶层 exe 仍 = 1（站内一致性判据不被破坏） |
| 7 | 真机抓屏受影刀虚拟桌面 / DPI / 焦点影响（坑 217/220/222/227/228/250） | 抓帧前先跑 `reports\task29-desktop-check.ps1`（期望 `ON_DEFAULT_DESKTOP`），逐页单起实例、点完比帧 sha16 |
| 8 | 装机取证时 SQLite 独占锁 ⇒ 哈希失败（坑 262） | 先 `Stop-Process` 再哈希 userdata，失败标 `LOCKED` 不当「数据被改」 |

---

## 8. 进度台账（**只有控制器能打勾**，R6）

- [x] W1 / W2 / W3 派工书落盘并派工
- [x] W1 收工：`clearSchedule` 入口 + core_data 新增用例（**控制器盘上复核**）
- [x] W2 收工：详情窗清除时刻 + 未排期不回落 09:00 + desktop 新增用例（**控制器盘上复核**）
- [x] W3 收工：版本抬到 1.2.24+22（7 个文件）
- [x] 门禁白名单精确登记（`$patterns` / `$pkgAllowed`）→ 全量门禁 PASS
- [x] 候选包出包（`release\_candidate-1.2.24\`）+ 静默装机 + 真机抓帧取证
- [x] 收口：台账 §50 + `AGENTS.md` §7.19 + 新坑登记 + `docs\handoff-b95-20261215.md` + 本计划复选框

> **遗留①（B94 真机通讯录整链）不在本棒范围**：真机通讯录仅 2 条联系人且都无生日字段，B94 裁决「不注入夹具联系人」仍然有效（避免污染用户真实通讯录与云同步）⇒ 该链继续记「**未取证 + 遗留**」，本棒只备好一键补证装置，等用户在真机自行填生日后再取。
