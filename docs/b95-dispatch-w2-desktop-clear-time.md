# B95 派工书 W2：桌面端「清除时刻」落库 + 未排期条目不再被静默排 09:00

> 批次：B95 · Worker：W2（**依赖 W1 已收工**）
> 上游真源：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 244–271）、`docs\b95-plan.md`（§1 D-①/D-②、§4 D2–D7、§5 写集表、§6 验收）
> 冲突优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 口径声明（先读）

- 你是 **B95 的 W2 worker**。仓库根：`F:\soft\00selfmade\fluxlog`（Windows，shell = pwsh）。
- **模型口径（R8 偏离，已被 B94 W5 接受）**：派工方**不覆盖模型**，你继承父会话模型 + `effort=max`；**不要猜任何 provider/model 键**，不要改运行时配置。
- **证据纪律（R5）**：结论必须落在**运行时产物**上（测试输出、DB 状态、日志）；「代码看起来对」不算证明。
- **禁止**：不 commit、不 push、不打 tag、不发包（R3）；不删任何文件（R4，一律 `Move-Item` 改名归档）；不出项目目录（R7）。
- **前置**：W1（core_data `clearSchedule`）已由另一个 worker 落地。**你必须先在盘上读到它**（`packages\core_data\lib\src\repositories.dart` 里的 `PlanItemRepository.clearSchedule`），确认存在再用；**不要自己再实现一份**。

---

## 1. 写集（**唯一**允许改动的路径）

| 允许改 | 说明 |
|---|---|
| `apps\desktop\lib\**` | 详情窗 / 保存逻辑 / 未排期带 / desktop 侧 store |
| `apps\desktop\test\b95_clear_time_test.dart` | **新建，恰好这一个新文件** |

**禁止**：

- 不得改 `packages\**`（W1 的写集；只**调用** W1 的接口）
- 不得改 `apps\desktop\lib\src\providers.dart`（B93 建立的护栏）
- 不得新增第三方依赖
- **新测试文件恰好一个**（名字如上）：门禁白名单只做**精确登记**，通配不生效（坑 254）

> 若判断必须改写集外的文件 ⇒ **停下来**回报控制器，不要自行扩写集。

---

## 2. 要修的两条缺陷（已坐实，不必重新论证）

### 2.1 D-①「清除时刻」不落库

- `apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart:82-93` 注释自认仓储缺清除入口 ⇒ 用户清掉时刻后保存，`planned_start` / `planned_end` **仍保留旧值**。
- `TimelineStore.reschedule`（`apps\desktop\lib\src\widgets\timeline\timeline_store.dart:225`）要求两个时刻**均非空**。
- `PlanItemDetailResult.startMinute` 已是 `int?`，但 **`endMinute` 仍是非空 `int`**；`showPlanItemDetailDialog` 的 `defaultStart` / `defaultEnd` **也是必填非空 `int`**。

### 2.2 D-② 未排期条目点开保存被静默排到 09:00

- `apps\desktop\lib\src\widgets\timeline\unscheduled_strip.dart:34`（`_fallbackStartMinute = 9 * 60`）、`:132-138`：`row.plannedStart ?? _fallbackStartMinute` ⇒ 未排期条目（两列皆空）点开详情窗必然带 09:00；用户不动直接保存 ⇒ 判定 `start != item.plannedStart`（540 ≠ null）⇒ 触发 `reschedule(09:00)` ⇒ **该条被写成 09:00 并离开未排期带**。
- ⚠️ 该文件在 **desktop**（`widgets\timeline\`），只被 `today_page.dart` 引用 ⇒ 缺陷在**桌面端**（台账 §48.7 ③ 归到「移动端」是错的，本棒以源码为准）。

---

## 3. 行为要求（逐条实现）

### G1 清除时刻真正落库

1. `PlanItemDetailResult.endMinute` 由 `int` 改为 `int?`（清时刻 ⇒ 起止同时为空）。
2. `showPlanItemDetailDialog` 的 `defaultStart` / `defaultEnd` 同步改为**可空**。
3. 详情窗提供「清除时刻」控件；**文案复用既有 l10n getter `todayClearTime`**（zh「清除时刻」/ en「Clear time」）。
   - **零新增 l10n getter 是硬要求**（计划 D2）：l10n 有三处计数断言（`apps\desktop\test\l10n_base_test.dart:36` / `:37` / `:156` = 1004 / 1004 / 1088），新增 getter 会让它们判红。
   - **例外与唯一例外**：若你盘点后确认**没有任何既有 getter 能表达「未排期 / Unscheduled」空态**，则允许**恰好新增 1 个** getter，并且**必须同步改那三处计数**，且在报告里**单独列一节**说明「新增了哪个 getter、计数从多少改到多少、为什么无法复用」。若能复用既有 getter ⇒ **不要新增**，在报告里写明你复用了哪个 getter。
   - 实现前**必须先盘点**既有 getter（列出你查过的候选），不要凭印象下笔。
4. 桌面侧调用链：`TimelineStore`（`apps\desktop\lib\src\widgets\timeline\timeline_store.dart`）新增一个 `clearSchedule(String id)` 之类的委托，调用 **W1 的 `PlanItemRepository.clearSchedule`**；不要在 UI 层复制数据逻辑。
5. 保存语义两条分支（计划 D5）：
   - ① 原条目**已排时刻** 且用户清空 ⇒ 调 `clearSchedule`（行回未排期带）；
   - ② 原条目**未排** 且用户**未选时间** ⇒ **不写时刻列**（保持未排期）；用户选了时间 ⇒ 照既有 `reschedule` 写入。

### G2 未排期条目不再回落 09:00

6. `unscheduled_strip.dart` 打开未排期条目时传 `defaultStart = null` / `defaultEnd = null`（**不再塞 09:00**）；`_fallbackStartMinute` 相关的回落逻辑要么删掉、要么改为仅用于「用户主动选点」的初值，不得让「未选」变成 09:00。
7. 详情窗在起止皆空时显示**「未排期」空态**（文案见第 3 条第 3 点）。
8. 未排期条目**不选时间直接保存 ⇒ 保持未排期**（不写时刻列、不写 oplog）。

### 提醒语义不变（G-⑥，硬约束）

9. **时刻为空 ⇒ 不新建提醒**；既有活提醒按 B5 / B79 既有契约落墓碑。**本棒不改提醒语义**。若你的改动会改变提醒行为 ⇒ 停下回报。

### 全仓引用点收敛

10. `endMinute` 改可空会波及所有引用点：**用 grep 把全仓 `PlanItemDetailResult` / `.endMinute` 的引用点全部找出来逐一修**（包括调用方、测试、mock），不要只修编译器先报错的那几个。

---

## 4. 测试（`apps\desktop\test\b95_clear_time_test.dart`）

沿用 `apps\desktop\test\` 既有 widget/unit 测试风格。至少覆盖：

| # | 断言 |
|---|---|
| 1 | **已排条目**在详情窗清除时刻并保存 ⇒ 时刻两列变 NULL、行未被删 |
| 2 | **未排期条目**打开详情窗 ⇒ 时刻控件显示「未排期」空态、**不含 09:00** |
| 3 | 未排期条目**不选时间直接保存** ⇒ 仍为未排期（时刻两列保持 NULL，**不触发 reschedule**） |
| 4 | 未排期条目**选了时间**保存 ⇒ 照常写入所选时刻 |
| 5 | 桌面侧确实调用了 core_data 的 `clearSchedule`（用 W1 的仓储行为或可观测副作用断言；具体手法你定，但断言要能区分「走了 clearSchedule」与「走了 reschedule(09:00)」） |

> 若某些断言在 widget 测试里难以落地（例如需要 DB），允许用单元测试直接驱动 `TimelineStore` / 保存函数；**判据必须能区分「真落库」与「只是 UI 变空」**。

### 4.1 鉴别力自证（R5 / 计划 §6「红样本」）

- 造**红样本**：临时把实现改坏（例如：把 `unscheduled_strip` 的 null 又改回 09:00 回落，或让保存分支跳过 `clearSchedule`），跑测试 ⇒ **必须失败**，输出存进报告；
- 再恢复正确实现 ⇒ 跑测试 ⇒ **必须全绿**，输出存进报告；
- 恢复后**必须确认源码已改回正确实现**。

---

## 5. 怎么跑（坑 270 / 256）

- 只在 `apps\desktop` 内跑测试。`flutter test` / `dart test` 二选一以该包既有 runner 为准（看 `apps\desktop\pubspec.yaml`）。
- **绝对不要**与别的 `dart test` 并存（坑 270）；**绝对不要**与 `flutter build` 并发（坑 256）。
- 建议顺序：先跑新测试文件 → 再跑 desktop 全量（记下最终通过数，基线 **1906**，收口后 = 1906 + 你新增用例数，控制器要用它填门禁期望值）→ 再跑 `flutter analyze`（期望逐字 `No issues found!`）。

---

## 6. 交付物

1. 源码改动 + 新测试文件。
2. desktop 全量测试跑通并记录**最终通过用例数**；`flutter analyze` 结果。
3. 报告写盘：**`reports\b95-w2-report.md`**，内容依次为：
   背景一句话 / 改动清单（文件 + 函数名 + 行号）/ 关键实现要点（**`endMinute` 可空波及的全仓引用点清单**、l10n getter 复用情况、两条保存分支、提醒语义未变的证明方式）/ 测试清单与最终通过数 / **红样本失败输出摘录** / **绿样本输出摘录** / 鉴别力自证结论 / 未做与遗留 / 你踩到的坑。
4. 回给控制器的**正文只写四行**：状态（DONE / DONE_WITH_CONCERNS / NEEDS_CONTEXT / BLOCKED）+ 改动文件清单 + 一行测试结论（例：`desktop 全量 1912 passed`）+ 疑虑点。**不要在回复里贴长输出、整段代码或日志**。

---

## 7. 控制器验收口径（盘上复核）

- 详情窗「清除时刻」真的把两列落成 NULL（DB 层证据，不是 UI 变空）；
- 未排期条目不再出现 09:00；不选时间保存后仍未排期；
- 提醒语义未变；
- l10n getter 未无谓新增（三处计数仍绿，或新增数已同步且已报告）；
- 红样本曾判红、绿样本已全绿；
- 写集之外零改动。
