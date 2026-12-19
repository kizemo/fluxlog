# B105 派工书 · 统计侧接启用日期下界

- 批次号：**B105**（承接 B104）
- 立项日期：2026-12-18
- 立项依据：B104 交接 `docs\handoff-b104-20261218.md` §9 **第 2 项**（「统计侧接启用日期下界」）
- 上一棒交接：`docs/handoff-b104-20261218.md`
- 上一批台账：`docs/b81-ledger.md` §59
- 开工基线：`reports/b105/baseline.txt`（HEAD=`223b5cb`，工作树 N 行）

---

## 1. 背景与目标

B104 已把「启用日期」（`settings` KV 键 `enable_date`）落盘，并把它的**派生默认值**（第一次填写内容的日期）算出来：

- `apps/desktop/lib/src/providers.dart:1150` `enableDateProvider` = 显式 KV → `plan_item` 最早内容日 → `habit_checkin` 最早打卡日 → 今天。
- B104 只在**导出**侧接上了它（`export_dialog.dart:90/262` + `rangeSummaryProvider:1234`）。

B104 台账 §59.9④ 与交接 §9.2 明确登记为**遗留**：**统计侧还有三个区间入口没接启用日期下界** ——
`habitManagerRangeCheckinsProvider`（`apps/desktop/lib/src/pages/habit_manager_page.dart:47`）、
`buildHabitChartSeries`（`apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart:123`）、
`calendarMonthProvider`（`apps/desktop/lib/src/providers.dart:255`）。

本批目标：**接上习惯统计这两处**，并把「日历为什么接」的口径**写死**（控制器裁决，见 §3.1）；
同时产出**完整的区间入口接入清单 / 未接入清单**（交接 §4.2 要求「接入清单与未接入清单都必须在回报里列全」）。

### 1.1 事实基线（控制器盘上回读，2026-12-18）

| 事实 | 落点 |
|---|---|
| 习惯区间查询下界 = `today - (days-1)`，**与启用日期无关** | `apps/desktop/lib/src/pages/habit_manager_page.dart:47-52` |
| 折线图横轴 = `[endDate-(rangeDays-1), endDate]`，归一化 `center/(rangeDays-1)` | `apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart:141-143,210` |
| 图表控件自己吃 `startDate` / `endDate` 两个标签 | `apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart:231-251` |
| 页面把 `_rangeDays` / `today` 同时喂给 provider 与图表 | `apps/desktop/lib/src/pages/habit_manager_page.dart:314-315,352-369` |
| `buildHabitChartSeries` 的既有用例只传 `rangeDays`/`endDate`（无起始日参数） | `apps/desktop/test/b42_habit_chart_test.dart:108,166`、`b43_b_forms_chart_mood_test.dart:229,238` |
| 日历月历摘要按**月份**取区间 | `apps/desktop/lib/src/providers.dart:255-267` |
| 目标平衡轮按**月**取习惯打卡 | `apps/desktop/lib/src/widgets/goal_balance_wheel.dart:95` |
| 计划/时间线类 provider 按固定窗口取区间 | `apps/desktop/lib/src/providers_p1.dart:187,260` |
| `enableDateProvider` 已是「显式值 / 派生值」二者取一 | `apps/desktop/lib/src/providers.dart:1150-1160` |

---

## 2. 当轮裁决（控制器已拍板，不得再问）

| # | 裁决 | 落点 |
|---|---|---|
| E1 | 启用日期**只作用于统计 / 数据聚合入口**，**不作用于历史显示面** ⇒ `calendarMonthProvider` **本批不接**（D1 明说「不做全应用历史下界裁剪」） | §3.1 |
| E2 | 夹法固定为 `effectiveStart = max(区间起点, enableDate)`；`effectiveStart > 区间终点` ⇒ **空集**（不抛错、不回退到未夹的起点） | §3.2 |
| E3 | 显式设置的启用日期与派生默认值**同样生效**；**不得**新增第二套取值逻辑，一律读 `enableDateProvider` | §3.3 |
| E4 | 折线图横轴**随之收缩**到 `effectiveStart`（不画「启用日期之前」的空桶）；实现 = `buildHabitChartSeries` 增加**可选**参数，不传时行为与 B104 **逐字一致** | §3.4 |
| E5 | `goal_balance_wheel`（按月聚合）**本批不接** ⇒ 登记为遗留 + **口径待裁决**（月初桶是否允许部分月）；`providers_p1.dart:187/260`（固定窗口的显示用 provider）**本批不接** ⇒ 登记为「显示面」 | §3.1、§7 |

---

## 3. 实现细则（唯一实现契约，R8）

### 3.1 适用范围：统计面 vs 显示面

- **统计面**（本批接入）：以「区间」为输入、输出**聚合结果**的入口。
- **显示面**（不接）：把库里已有条目**按位置铺出来**的界面（日历月历、计划主页面、时间线）。
  夹下界会让用户**看不到自己的历史**，与 D1「不做全应用历史下界裁剪」直接冲突。

### 3.2 夹下界的统一算法

```
effectiveStart = max(区间起点, enableDate)
effectiveEnd   = 区间终点
若 effectiveStart > effectiveEnd ⇒ 空集（空列表 / 空序列），不抛错、不回退
```

日期比较用**字符串比较**（`YYYY-MM-DD` 定长且字典序 = 时间序），不要用 `DateTime` 解析再格式化。

### 3.3 启用日期的取值

一律 `ref.watch(enableDateProvider.future)`（provider 内）或 `ref.watch(enableDateProvider)`（widget 内）。
**不得**再写一套「显式 KV / 派生默认值」的取值逻辑（那是 B104 已定的单一真源）。

### 3.4 两处落点

**落点 1 · 区间统计查询**（`apps/desktop/lib/src/pages/habit_manager_page.dart:47-52`）

```
final habitManagerRangeCheckinsProvider =
    FutureProvider.family<List<HabitCheckinData>, int>((ref, int days) async {
  final String today = ref.watch(todayProvider);
  final String enableDate = await ref.watch(enableDateProvider.future);
  final String rangeStart = _shiftIsoDate(today, -(days - 1));
  final String start = rangeStart.compareTo(enableDate) >= 0 ? rangeStart : enableDate;
  if (start.compareTo(today) > 0) return const <HabitCheckinData>[];
  return ref.watch(repositoriesProvider).habit.listCheckinsRange(start, today);
});
```

**family key 仍是「区间天数」**（不改成日期），避免既有调用方与缓存语义变化。

**落点 2 · 折线图序列**（`apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart:123`）

- `buildHabitChartSeries` 增加**可选**参数 `String? startDate`（默认 `null`）。
- `startDate == null` ⇒ **行为与 B104 逐字一致**（既有 b42 / b43 用例不得红）。
- `startDate != null` ⇒ 生效区间 = `[max(endDate-(rangeDays-1), startDate), endDate]`；
  横轴起点 = 该生效区间首日，桶数 = 生效区间天数（含两端），归一化分母随之改成 `生效天数 - 1`；
  **启用日期之前的打卡不计入任何桶**；生效区间为空（`startDate > endDate`）⇒ 返回空序列。

**落点 3 · 页面接线**（`apps/desktop/lib/src/pages/habit_manager_page.dart:314-369`）

- 页面计算一次 `effectiveStart`（同一算法），同时喂给 provider 与图表 ⇒ 数据与横轴**必然一致**。
- 图表控件的 `startDate:` 标签也要改成 `effectiveStart`（否则轴标签与桶对不上）。
- 启用日期变化 ⇒ 相关 provider / 图表必须重建（`enableDateProvider` 是 `FutureProvider`，watch 即生效）。

### 3.5 不做清单（越界即判负）

- **不改** `packages\**`（本批零包改动 ⇒ `core_data` / `core_db` / `core_domain` / `core_sync` 用例数**不变**）。
- **不改** `pubspec.yaml` / `pubspec.lock`（不新增依赖）。
- **不改** l10n（**不新增任何 l10n 键**；如确需新文案，**停手回报**，不得自行加键）。
- **不接** `calendarMonthProvider` / `goal_balance_wheel` / `providers_p1.dart:187,260`（见 E1 / E5，登记为遗留）。
- **不改** `apps/desktop/lib/src/providers.dart`（`enableDateProvider` 等已是现成的，只读调用）。
- **不做**导出侧改动（B104 已接）、**不做** Project / Goal 导出、**不做**发布。
- **不 commit / push / tag / Release / 站内替换 / 抬版本号**（R3 未授权）。

---

## 4. 写集表（R1 判据；越界 = `VIOLATIONS > 0`）

| Worker | 可写文件（且仅限这些） |
|---|---|
| **A（实现 + 新测试）** | `apps/desktop/lib/src/pages/habit_manager_page.dart`<br>`apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart`<br>`apps/desktop/test/b105_enable_date_stats_test.dart`（新） |
| **C（收口补 · 既有夹具修复）** | `apps/desktop/test/b41_habit_manager_test.dart`（**控制器 §5.2 追加授权**，范围见该节） |
| **控制器（root）** | `docs/b105-plan.md`、`docs/b81-ledger.md`、`docs/handoff-b105-*.md`、`AGENTS.md`、`reports/**`、`reports/task51-gate.ps1` |

**门禁装置登记（控制器做）**：`reports/task51-gate.ps1` 的 `$patterns` 需追加
`apps/desktop/lib/src/pages/habit_manager_page.dart`、
`apps/desktop/lib/src/widgets/habits/habit_completion_chart.dart`、
`apps/desktop/test/b105_*.dart`、`docs/b105-*`、`docs/handoff-b105-*.md`、`reports/b105-*`、`reports/b105/*`。
**只登记路径，不改任何计数、阈值或判定规则**（沿用 B80 / B81 / B98 / B104 先例）。

---

## 5. 判据（验收编号，逐条要有证据）

| # | 判据 | 证据落点 |
|---|---|---|
| S1 | 习惯区间统计查询的返回集**不含启用日期之前**的打卡行 | 新测试 |
| S2 | 启用日期**早于**区间起点 ⇒ 返回集与「不夹」时一致（不夹过头） | 新测试 |
| S3 | 启用日期**晚于**今天 ⇒ 返回**空列表**，不抛异常 | 新测试 |
| S4 | `buildHabitChartSeries(..., startDate: 启用日期)` 的横轴起点 = 启用日期，桶数 = 启用日期→今天的天数（含两端），**启用日期前的打卡不计入任何桶** | 新测试（纯函数级，**不依赖 widget 泵页**） |
| S5 | **不传** `startDate` 时 `buildHabitChartSeries` 行为与 B104 逐字一致 | 既有 `b42_habit_chart_test.dart` / `b43_b_forms_chart_mood_test.dart` 全绿 |
| S6 | 既有 `b104_export_test.dart` / `b104_enable_date_test.dart` / `b41_habit_manager_test.dart` / `b90_reminder_switch_test.dart` 等**不得**因本批转红 | 定向跑，全绿 |
| S7 | `flutter analyze`（在 `apps\desktop` 下）**逐字** `No issues found!` | 控制器复跑 |

### 5.1 C 棒扩权说明（控制器追加，2026-12-18 · A 棒交付后）

A 棒已交付并回报：实现侧 3 个文件落盘、`flutter analyze` 逐字 `No issues found!`、新增套件 **6/6** 绿
（定向套件合计 `+46 -1`）；但**既有**文件 `apps/desktop/test/b41_habit_manager_test.dart` 的 **1 条**用例转红：

- 用例 = 「`B41 完成记录折线图 有图例与折线；切 7 / 30 / 90 档后坐标与点数都变`」
- 失败点 = `b41_habit_manager_test.dart:491` ⇒ `expect(chart().startDate, '2026-10-11')`，**实得 `'2026-11-09'`**。

**根因**：b41 夹具（`:468-470`）建 1 条习惯 + 1 条 `2026-11-09` 的打卡，**从不显式设置 `enable_date`**
⇒ 派生启用日期 = 最早打卡日 = 该夹具的「今天」⇒ 新契约把 7 / 30 / 90 三档全压成 1 天。
该用例断言的是**旧语义**（统计区间不以启用日期为下界），正是本批要去掉的行为 ⇒ 与 B104 的 C 棒同类，须修。

**授权范围** = 上表 C 行那 **1 个文件**。**允许**：在该用例的夹具里**显式**落一个**早于区间起点**的
`enable_date`（`settings` KV，键 `enable_date`，写入值早于 `2026-10-11`），使夹具回到「不夹」口径，
从而保住该用例本来的判别力（切档后坐标与点数都变）。**禁止**：改断言语义 / 期望值 / 用例标题 /
`skip` / 弱化断言；改该文件以外的任何文件；改 `apps\desktop\lib\**`、任何 `pubspec`、任何 l10n。

**必须做到**：

1. 断言值与改前**逐字相同**（`chart().startDate == '2026-10-11'` 仍成立）；
2. 夹具里加一句注释，写明「启用日期必须**显式**落 KV，否则派生值 = 最早打卡日 = 今天，会把窗口压成 1 天」；
3. **不得**触碰启用日期的派生逻辑本身（`enableDateProvider` / `earliestContentDate` 等一律不动）。

**必跑**：`flutter test test/b41_habit_manager_test.dart`（该文件全绿）+ `flutter analyze`
（在 `apps\desktop` 下，逐字 `No issues found!`）。

---

## 6. 门禁命令（环境变量必须**进程内**设置）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
$flutter='F:\soft\flutter\flutter\bin\flutter.bat'
```

- `flutter analyze` **必须在 `apps\desktop` 目录下跑**（否则 `tools\gates\**` 的既有问题造成假红）。
- 跑全量前先 `Move-Item apps\desktop\build\test_cache\build apps\desktop\build\test_cache\build_stale_b105`（**改名挪走，不删**），否则 OS Error 183 挂死。
- 包基线（B104 收口值）：core_data **523** / core_db 238 / core_domain 110 / core_sync 177（本批**不变**）；desktop 全量 **2013**。
- 权威门禁（**控制器亲跑**）：
  `pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests <当轮实测数>`
  `-ExpectDesktopTests` 必须传**当轮实测数**（2013 + 本批新增），沿用旧数必假红。
- **门禁复跑必须单独一条命令**（复合命令里的清理步骤会顶掉退出码，造成「门禁根本没跑」的假象 —— B104 第三跑即如此）。

---

## 7. 接入清单 / 未接入清单（必须**列全**，写进台账与交接）

**已接**：`rangeSummaryProvider`（B104）、导出对话框默认起点（B104）、`habitManagerRangeCheckinsProvider`（本批）、`buildHabitChartSeries`（本批）。

**未接（本批裁决 + 原因）**：

| 入口 | 性质 | 不接的原因 |
|---|---|---|
| `calendarMonthProvider`（`providers.dart:255`） | **显示面** | E1：夹下界会让用户看不到历史月历，与 D1 冲突 |
| `goal_balance_wheel.dart:95` | 统计面（按月聚合） | E5：月初桶是否允许「部分月」需口径裁决 ⇒ 遗留 |
| `providers_p1.dart:187` / `:260` | 显示面（固定窗口） | E1：计划 / 时间线是历史显示，不是统计 |
| `mobile_data.dart:113` | 移动端区间读取 | 移动端口径未定 ⇒ 遗留 |
| 导出侧（`export_service.dart:202/228/253`） | 统计面 | **已接**（B104 导出对话框以启用日期为默认起点） |

---

## 8. 取证纪律

- 台账数字（用例数、字节数、sha、行号、节号）**一律盘上回读**，不抄摘要。
- **观感项不得据像素或契约记 PASS**（习惯管理页折线图的观感与可用性须用户在 Default 桌面肉眼裁决）。
- 真机取证走沙箱：`FLUXLOG_DATA_DIR` 指到项目内临时目录 + `reports\task29-desktop-check.ps1` 守卫；**不得**在影刀虚拟桌面抓屏。
- 所有产出留在项目内；**严禁**读 `D:\Users\Duanyi\.minimax\maintenance\task-state\LATEST.md`。

---

## 9. 硬约束（铁律摘要，R1–R9）

| 律 | 要点 |
|---|---|
| R1 | 控制器**不得**改 `apps\**` / `packages\**`；worker 只写自己那行写集 |
| R2 | `analyze` 逐字 `No issues found!`；全量用例数与阈值一致 |
| R3 | **不 commit / push / tag / Release / 站内替换 / 抬版本号** |
| R4 | 不删文件，只改名归档 |
| R5 | 拿不到证据如实登记「未做 + 遗留」 |
| R6 | 复选框**控制器独占**，且必须等长替换 |
| R7 | 产出留在项目内；不读跨项目交接卡 |
| R8 | 本派工书 = 唯一实现契约 |
| R9 | 对外可见文本（README / commit subject / Release / tag 注解）一律**英文**；`docs\` 内部不限 |

---

## 10. 复选框（**仅控制器打**，worker 不得勾选）

- [x] A 棒开工前已确认 B104 收口基线（desktop 2013 / core_data 523）
- [x] A 棒实现落盘（写集无越界）
- [x] A 棒判据 S1–S6 有测试证据
- [x] `flutter analyze` 逐字 `No issues found!`
- [x] desktop 全量用例实测数已取得（> 2013）
- [x] 权威门禁亲跑并存档 `reports/b105/`（VIOLATIONS=0）
- [x] 接入清单 / 未接入清单已列全并写进台账
- [x] `docs/b81-ledger.md` §60 收口 + `AGENTS.md` §7.29 + `docs/handoff-b105-*.md`
- [x] 接力 prompt 已写进最终回答正文
