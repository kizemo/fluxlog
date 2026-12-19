# B95 派工书 W1：core_data 「清除时刻」仓储入口

> 批次：B95 · Worker：W1（无依赖，最先派）
> 上游真源：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 244–271）、`docs\b95-plan.md`（§1 D-①、§4 D1、§5 写集表、§6 验收）、`docs\b95-dispatch-w2-desktop-clear-time.md`（下游）
> 冲突优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 口径声明（先读）

- 你是 **B95 的 W1 worker**。仓库根：`F:\soft\00selfmade\fluxlog`（Windows，shell = pwsh）。
- **模型口径（R8 偏离，已被 B94 W5 接受）**：派工方**不覆盖模型**，你继承父会话模型 + `effort=max`。R8 登记的 `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 已于 2026-12-15 从运行时目录移除，且本运行时要求 `provider/model` 语法 ⇒ **不要猜任何 provider/model 键**，也不要改运行时配置。
- **证据纪律（R5）**：结论必须落在**运行时产物**上（测试输出、DB 状态、日志文件）；「grep 0 命中」「代码看起来对」不算证明。
- **禁止**：不 commit、不 push、不打 tag、不发任何包（R3）；不删任何文件（要清旧产物一律 `Move-Item` 改名归档，R4）；不出项目目录、不执行别的项目任务（R7）。

---

## 1. 写集（**唯一**允许改动的路径）

| 允许改 | 说明 |
|---|---|
| `packages\core_data\lib\src\repositories.dart` | 加 `clearSchedule` |
| `packages\core_data\test\b95_clear_schedule_test.dart` | **新建，恰好这一个新文件** |

**其余一律不许改。** 特别禁止：

- 不得改 `apps\**`（那是 W2 的写集；你只是提前知道它的存在）
- 不得改 `packages\core_db\**`、`packages\core_domain\**`、`packages\core_sync\**`、`packages\core_data\pubspec.yaml`
- 不得新增第三方依赖
- 不得改 `apps\desktop\lib\src\providers.dart`
- **新测试文件恰好一个**（名字如上）：门禁白名单只做**精确登记**，通配不生效（坑 254）

> 若你判断必须改写集外的文件才能完成 ⇒ **停下来**，把原因写进报告回报控制器，**不要自行扩写集**。

---

## 2. 任务：给 `PlanItemRepository` 加「清除时刻」入口

### 2.1 背景（已坐实，不必重新论证）

`apps\desktop\lib\src\widgets\timeline\plan_item_detail_save.dart:82-93` 的源码注释自认：仓储没有「清除 `planned_start`」的入口（`TimelineStore.reschedule` 两参都非空）⇒ 用户在详情窗清掉时刻后保存，`planned_start` / `planned_end` **仍保持旧值**，「清除时刻」等于无效。根因在**数据层缺入口**。

### 2.2 接口

在 `PlanItemRepository` 上新增（注释用英文；命名/异常/日志风格**照抄本文件既有写法**）：

```dart
/// Clears the scheduled start/end minutes of a plan item (both set to NULL).
///
/// Throws [StateError] when [id] does not exist.
/// No-op (no DB write, no oplog entry) when both columns are already NULL.
Future<void> clearSchedule(String id) async { ... }
```

返回类型/是否 `Future` 可按本文件既有方法风格调整，但**语义必须一致**。

### 2.3 行为要求（逐条实现）

1. 把目标行的时刻两列同时置 **NULL**。
2. **行不存在 ⇒ 抛 `StateError`**（消息里带上 `id`）。
3. **无变化不写**：若该行两列已是 NULL，直接返回，**不产生任何 DB 写入、不产生 oplog 记录**。
4. **必须走 oplog**：清除动作要能被同步侧收到 ⇒ 用本文件里**既有「写 null」方法所用的同一套 oplog writer 机制**（例如设置 quadrant 为 null 的那条路径），**照抄既有写法，不要自己发明第二条通道**。
5. **不删行、不软删、不动其它列**。

### 2.4 实现前必做（别凭派工书字面值下笔）

- 通读 `packages\core_data\lib\src\repositories.dart`：`PlanItemRepository` 的既有方法、既有「写 null」示例、既有 oplog 写入路径、既有错误处理与日志。
- **以 schema 为准**确认 `plan_item` 表时刻列的真实列名（可能是 `planned_start` / `planned_end` 或项目里的其它命名）——**不要照抄派工书字面串**。
- 确认 oplog 写入口径、以及是否有幂等键要求。

---

## 3. 测试（`packages\core_data\test\b95_clear_schedule_test.dart`）

沿用 `packages\core_data\test\` 既有测试风格（怎么建库、怎么用内存/临时文件 DB、怎么断言 oplog 行）。

至少覆盖 4 条：

| # | 断言 |
|---|---|
| 1 | 已有时刻的行 → `clearSchedule` 后时刻两列皆 NULL，**行仍在**（未删、未软删），其它列不变 |
| 2 | 不存在的 id → 抛 `StateError` |
| 3 | 两列已是 NULL 的行再调一次 → **幂等**，**oplog 记录数不变** |
| 4 | 正常清除**确实产生了 oplog 记录**（证明同步侧收得到，与第 1 条配套） |

### 3.1 鉴别力自证（R5 / 计划 §6「红样本」要求）

- 先造**红样本**：临时把实现改坏（例如：不写 oplog / 或只清 `planned_start` 不清 `planned_end`），跑测试 ⇒ **必须失败**；把失败输出**存进报告**。
- 再恢复正确实现 ⇒ 跑测试 ⇒ **必须全绿**；把输出存进报告。
- 恢复后**必须确认源码已改回正确实现**（别把坏改动留在盘上）。

---

## 4. 怎么跑（坑 270 / 256）

- 先看 `packages\core_data\pubspec.yaml` 是否依赖 flutter：有 flutter 依赖用 `flutter test`，纯 Dart 用 `dart test`。
- **只能在 `packages\core_data` 内跑**，不要去跑 desktop 的测试。
- **绝对不要**在同一 workspace 里同时起第二个 `dart test`（`.dart_tool\lib\sqlite3.dll` 独占 ⇒ 启动期 `PathAccessException OS Error 5`，坑 270）。
- **绝对不要**与 `flutter build` 并发（原生 dll 文件锁，坑 256）。
- 建议顺序：先跑新测试文件 → 再跑全包 → 跑 `flutter analyze`（该包）。

---

## 5. 交付物

1. 源码改动 + 新测试文件。
2. `packages\core_data` 全包测试跑通，**记下最终通过用例数**（基线 487 ⇒ 收口后 = 487 + 你新增的用例数，控制器要用它填门禁期望值）。
3. 报告写盘：**`reports\b95-w1-report.md`**，内容依次为：
   背景一句话 / 改动清单（文件 + 函数名 + 行号）/ 关键实现要点（**列名真值**、oplog 口径、幂等判断、`StateError` 触发条件）/ 测试清单与最终通过数 / **红样本失败输出摘录** / **绿样本输出摘录** / 鉴别力自证结论 / 未做与遗留 / 你踩到的坑。
4. 回给控制器的**正文只写四行**：状态（DONE / DONE_WITH_CONCERNS / NEEDS_CONTEXT / BLOCKED）+ 改动文件清单 + 一行测试结论（例：`core_data 全包 492 passed`）+ 疑虑点。**不要在回复里贴长输出、整段代码或日志**。

---

## 6. 控制器验收口径（盘上复核）

- 接口存在且语义符合 §2.3；
- 行不存在确实抛 `StateError`；
- 无变化确实不写（oplog 计数不变）；
- 正常清除确实有 oplog 记录；
- 红样本曾判红、绿样本已全绿；
- 写集之外零改动（`git status --short -uall` 复核）。
