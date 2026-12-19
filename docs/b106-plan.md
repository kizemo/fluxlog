# B106 派工书 · habitProgressProvider 单周进度接启用日期下界

- 批次：B106（承接 B105，来源 `docs/handoff-b105-20261218.md` §9 第 7 项）
- 计划文件：本文件 `docs/b106-plan.md`
- 控制器：root（不改 `apps/**` / `packages/**`）
- 新测试文件：`apps/desktop/test/b106_enable_date_progress_test.dart`
- 验收日期锚点：`2026-11-11`（周三）

## 1. 目标

`habitProgressProvider` 的**周口径**遵守启用日期下界：启用日之前的打卡不得计入本周完成度。
日口径**不接**启用日期下界（单日实时完成度显示，非区间聚合，与 B105 E1 一致）。

## 2. 现状（盘上回读）

- `apps/desktop/lib/src/pages/habit_manager_page.dart:149-174`：
  - 周口径：`start = _mondayOf(query.date)`，`end = _shiftIsoDate(start, 6)`，`done = checkinCountInRange(habitId, start, end)`。
  - 日口径：`done = checkinCount(habitId, date)`。
  - 当前无 `enableDateProvider` 夹取。
- `habitProgressProvider` 被 `habit_manager_page.dart:655` 与 `today_page.dart:992` watch。
- 启用日期唯一真源：`apps/desktop/lib/src/providers.dart:1150` `enableDateProvider`（`FutureProvider<String?>`，读 `settingsKeyEnableDate = 'enable_date'`，`providers.dart:433`）。
- `checkinCountInRange`：`packages/core_data/lib/src/repositories.dart:2865`（闭区间、只算活行、`from > to` 返回 0）。
- 新增测试样式参照 `apps/desktop/test/b105_enable_date_stats_test.dart`（`_Harness`：`openInMemoryFluxLogDatabase()` + `FluxLogRepositories(db, deviceId:)` + `ProviderContainer(overrides: [...])` + `repos.settings.set(settingsKeyEnableDate, date)`）。

## 3. 口径裁决（写死，Worker 不得自行更改）

- **D1**：仅周口径接启用日期下界；日口径不改。
- **D2**：唯一夹法 `start = max(monday, enableDate)`；若 `start > sunday（monday+6）` ⇒ 返回 `HabitProgress(done: 0, total: query.target, weekly: true)`，不抛错。日期一律 ISO `YYYY-MM-DD` 字符串比较。
- **D3**：一律 `await ref.watch(enableDateProvider.future)` 读取，不新增第二套取值逻辑；`habitProgressProvider` 保持 `FutureProvider`（或等价 `FutureProviderFamily`），family key `HabitProgressQuery` 不变；`enableDate == null` 时行为与现状完全相同。
- **D4**：分母 `query.target` 不变（只裁计数区间起点，不改用户每周目标）。
- **D5**：`calendarMonthProvider` / `providers_p1.dart:187,260`（显示面 E1）、`mobile_data.dart:82/113`（移动端口径未定）、`goal_balance_wheel`（月初部分月口径未定且渲染已下线）本批不接，登记遗留。

## 4. 写集（R1）

| 角色 | 路径 | 动作 |
|---|---|---|
| Worker A | `apps/desktop/lib/src/pages/habit_manager_page.dart` | 仅改 `habitProgressProvider`（周口径夹 `enableDate`，加中文注释说明 D1–D4） |
| Worker A | `apps/desktop/test/b106_enable_date_progress_test.dart` | 新建 5 个用例 |
| 控制器 | `docs/b106-plan.md`、`docs/b81-ledger.md`、`docs/handoff-b106-20261219.md`、`AGENTS.md`、`reports/task51-gate.ps1`（仅白名单登记）、`reports/b106/**` | 台账/报告 |
| 禁止 | 其它 `apps/**` / `packages/**` | 不得改动 |
| 禁止 | 既有测试文件 | 不得修改；若转红由 Worker 停手回报，控制器裁决 |

## 5. 验收判据（S1–S7）

- **S1**：`habit_manager_page.dart` 周口径使用 `enableDateProvider.future` 且以 `max(monday, enableDate)` 为 `checkinCountInRange` 起点。
- **S2**：启用日期落在周中（2026-11-11 周三）时，周一/周二打卡不计入，仅 11-11 起计入。
- **S3**：启用日期早于或等于周一（如 `2026-11-09` 或 `2026-11-02`）时，结果与不夹时一致。
- **S4**：启用日期晚于周日（如 `2026-11-16` 对周 `2026-11-09..2026-11-15`）时，`done == 0`，`total == target`，`weekly == true`，不抛错。
- **S5**：`total` 恒等于 `query.target`，`weekly == true`。
- **S6**：日口径 `done` 不受 `enable_date` 影响（`weekly == false` 时与现状一致）。
- **S7**：`apps/desktop` 下 `flutter analyze` 逐字 `No issues found!`；新测试 5 例全绿；受影响既有套件（至少 `test/b42_habit_manager_test.dart`、`test/b42_today_habit_checkin_test.dart`、`test/b105_enable_date_stats_test.dart`）全绿；四包（core_data 523 / core_db 238 / core_domain 110）不回归。

### 测试清单（`b106_enable_date_progress_test.dart`，固定 today = `2026-11-11`）

1. T1 周中启用：enable_date=2026-11-11，本周打卡 2026-11-09、2026-11-11 各一次（共 2 次），target=3 ⇒ `done == 1`、`total == 3`、`weekly == true`。
2. T2 启用日 <= 周一：enable_date=2026-11-02（同一周 2026-11-09 的周一之前），本周打卡 11-09、11-11 ⇒ 与不夹一致 `done == 2`。
3. T3 启用日晚于周日：enable_date=2026-11-16（today=2026-11-11 时本周 11-09..11-15 内 start > sunday）⇒ `done == 0`、`total == target`、`weekly == true`，不抛错。
4. T4 分母不变：任意 enable_date 下 `total == query.target`、`weekly == true`。
5. T5 日口径不受影响：enable_date=2026-11-11，当日打卡 2026-11-11 ⇒ `weekly == false` 时 `done == 1`（即使 enable_date 晚于当日也不夹，例如 enable_date=2026-11-16 时当日打卡仍 `done == 1`）。

所有夹具必须**显式** `repos.settings.set(settingsKeyEnableDate, ...)` 落 KV，不依赖默认值。

## 6. 门禁命令（控制器亲跑，单独一条）

```powershell
# 先改名挪走缓存（不删）
Rename-Item F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build build_stale_b106_gate1
# 单独命令
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'; pwsh -NoProfile -ExecutionPolicy Bypass -File F:\soft\00selfmade\fluxlog\reports\task51-gate.ps1 -ExpectDesktopTests 2024
```

复核 `reports/task51-gate/summary.txt`：`RUN_AT` 为本次时间、`GATE_VERDICT=PASS`、`DESKTOP_TESTS=2024`（2019+5，以 reporter 实测为准）、`VIOLATIONS=0`、`OUT_OF_SET=0`、`PS1_ASCII_VIOLATIONS=0`。

## 7. 接入清单

1. `reports/task51-gate.ps1` 白名单仅追加：`apps/desktop/test/b106_*.dart`、`docs/b106-*`、`docs/handoff-b106-*.md`、`reports/b106-*`、`reports/b106/*`（`habit_manager_page.dart` 已由 B105 登记）。复核纯 ASCII / CRLF / 无 BOM / 无裸 LF。
2. Worker 实现并自测；回报用例数、文件字节数与 SHA16。
3. verifier 独立只读复核 D1–D5 与 S1–S7。
4. 控制器跑权威门禁并回读 `summary.txt`。
5. 收口：`docs/b81-ledger.md` §61（CRLF 追加）、`AGENTS.md` §7.30、`docs/handoff-b106-20261219.md`、`reports/b106/status.md`、`reports/b106/gate-b106-run1.txt`。
