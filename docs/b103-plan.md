# B103 派工书 · D2 日历 → 今日页编辑闭环

> 生成：2026-12-17｜批次：**B103**｜上游计划：`docs\b102-plan.md` §5（候选二）｜调研底稿：`docs\b102-research-20261217.md`｜台账：`docs\b81-ledger.md` §57
> 上一棒：`docs\handoff-b102-20261217.md`
> **本文件是本批唯一实现契约（R8）。** 实现全部由 worker 子会话执行；控制器不改 `apps\**` / `packages\**`（R1）；分发、commit、tag 全部禁止（R3）。
> 用户 2026-12-17 已拍板：**本棒做 D2（日历编辑闭环）**。

---

## 1. 目标

在日历页选中的那一天，给用户一个**动作位**：「在今日页打开这一天」。

点击后：

1. 跳到**今日页**（壳层页签 = `today`）；
2. 今日页显示的仍是**被点的那一天**（不是今天）；
3. 该日可以正常编辑既有条目（今日页时间轴交互零回退）。

**MVP 依据**：`core-requirements-mvp.md` §四 模块 6「日历视图，点击日期查看、**编辑**历史日志」。

**本批不做**（越界即判负）：不改日历格视觉（B101 已裁决收口）· 不新增数据源 · 不改 `packages\**` · 不做检索 / 导出 / 复盘页 / 导航 IA / 发布。

---

## 2. 事实基线（控制器盘上回读，行号为准；worker 若发现不一致，**先回报再改**）

| 事实 | 位置 | 含义 |
|---|---|---|
| 今日页的日期是**全局 Riverpod 态** | `apps\desktop\lib\src\providers.dart:180` `selectedDateProvider`；`providers.dart:174` `todayProvider` | **今日页不需要新增任何参数** —— 它 `watch(selectedDateProvider)`（`today_page.dart:60`） |
| 今日页「回到今天」通道 | `today_page.dart:87-90` `Ctrl+T` → 写 `selectedDateProvider = todayProvider` | 既有通道，不许被新路径破坏 |
| 日历页点格**已经**写 `selectedDateProvider` | `apps\desktop\lib\src\pages\calendar_page.dart` `_pickDay(String date)` | 缺口**不是**「点格切日」，而是「切过去后跳到今日页编辑」 |
| 当日列表自己 watch `selectedDateProvider` | `apps\desktop\lib\src\widgets\calendar_day_plan.dart:31` | 列表与点格共用一个 provider，切换自动重建 |
| 当日列表当前**只读** | `calendar_day_plan.dart:20-21` 注释 | 本批在它旁边**加一个动作位**，不改它只读的事实 |
| 壳层页签是 `ShellHostState._nav` | `apps\desktop\lib\src\app.dart:226`；`LedgerShell(currentNavId: _nav, onNavSelected: _go)`（`app.dart:299-300`） | 切页 = 写 `_nav` |
| 今日页导航 id 常量 | `app.dart:219` `ShellHost.kTodayNavId = 'today'` | 目标页 id |
| **跨页回调的既有范式** | `app.dart:383-385` `ProjectsPage(onOpenDayLog: () => setState(() => _nav = ShellHost.kTodayNavId))` | **照抄这个范式**，不要发明新架构 |
| 日期条只挂今日页 | `app.dart:360-365` `_pinnedHeader`：仅 `_nav == kTodayNavId` 时给 `DateBar` | 跳到今日页后日期条才会出现 —— 这是判据 2 的天然落点 |
| 日历页当前构造无参数 | `calendar_page.dart:30-32` `const CalendarPage({super.key});`；`app.dart:376` `'calendar' => const CalendarPage()` | 需要加一个回调参数并透传 |
| 今日页正文 1615 行 / 日历页 398 / 当日列表 290 | `today_page.dart` / `calendar_page.dart` / `calendar_day_plan.dart` | `today_page.dart` **本批零改动** |

> **计划修正（对 `docs\b102-plan.md` §5.2 的事实订正）**：原计划写「`today_page.dart` 接受初始日期」。盘上回读证明日期态是全局 provider，**该文件本批零改动**；`app.dart` 的改动也仅是 `case 'calendar'` 传一个回调。写集因此比原计划更小。

---

## 3. 写集表（R1：实现只由 worker 写；控制器只写台账 / 快照 / 复选框）

| 行 | 路径 | 改什么 |
|---|---|---|
| W1 | `apps\desktop\lib\src\app.dart` | `case 'calendar'` 改为 `CalendarPage(onOpenToday: () => setState(() => _nav = ShellHost.kTodayNavId))`，**照 `case 'projects'`（383-385）的范式** |
| W1 | `apps\desktop\lib\src\pages\calendar_page.dart` | 加 `final VoidCallback? onOpenToday;` 构造参数（`super.key` 保留），并透传给 `CalendarDayPlan` |
| W1 | `apps\desktop\lib\src\widgets\calendar_day_plan.dart` | 加**唯一**动作位「在今日页打开这一天」，key 写死 `ValueKey<String>('calendar-day-plan-open-today')`；点击 → 写 `selectedDateProvider = date`（该日）→ 调 `onOpenToday` |
| W1 | `apps\desktop\lib\src\l10n\l10n_keys.dart` + `parts\calendar.dart` | 新增 l10n 键**中英各一份**（中文如「在今日页打开这一天」/ 英文如 `Open this day in Today`）；命名沿用既有前缀风格 |
| W1 | `apps\desktop\test\b103_calendar_open_today_test.dart`（新建） | 本批判据用例（见 §4） |
| 扩写 | `apps\desktop\test\l10n_harness.dart` / `l10n_base_test.dart` | **机械计数更新**（新增键 ⇒ 键总数变）；**不得删、不得弱化任何既有断言** |
| **禁碰（零改动）** | `packages\**` · `apps\desktop\lib\src\pages\today_page.dart` · `apps\desktop\lib\src\theme\theme_tokens.dart` · `apps\desktop\lib\src\widgets\calendar_month_view.dart`（B101 视觉部分） · 既有测试文件（除上表两项扩写） · `release\` · `docs\`（文档归控制器） | — |

- 动作位放在**当日列表区**（`CalendarDayPlan` 内，标题附近），不要放到日历格子上、不要改网格视觉。
- 动作位在**中英双语态都必须可见**、文案不得溢出。
- 回调缺失（`onOpenToday == null`）时该动作位必须**安全退化**（隐藏或禁用），不许崩。

---

## 4. 判据（写死，不许事后放宽）

1. **唯一动作位**：日历点格后，当日列表区存在**恰好一个** key = `calendar-day-plan-open-today` 的动作位。
2. **跳页 + 带日期**：点击后壳层当前页签 == `today`（**行为判据优先于像素**），且 `selectedDateProvider` == 被点的那一天。
3. **该日可编辑**：今日页在选中日下渲染该日时间轴，既有条目交互零回退（既有 day_grid / 今日页用例全绿）。
4. **回得到今天**：从该路径进入今日页后，既有 `Ctrl+T`（GoToday）通道仍能把 `selectedDateProvider` 拉回今天。
5. **英文态**：英文文案存在、无中文残留、无布局溢出。
6. **回归保护**：未点该动作位时，日历页行为与 B101 基线**逐字一致**（既有 `calendar_month_view_test.dart` 等用例零回退 + 新增「未点仍在 calendar 页」用例）。
7. **既有全部用例零回退**（当轮用例总数由控制器亲跑实测后写死；worker 只报自己新增的用例数）。

---

## 5. worker 必须自跑的门禁（R2）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
Set-Location F:\soft\00selfmade\fluxlog\apps\desktop    # 必须在 apps\desktop 下跑，不要在仓库根
# 跑前先把 build\test_cache\build 改名挪走（OS Error 183 挂死）：
#   Move-Item build\test_cache\build build\test_cache\build_moved_b103
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze          # 期望逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test test\b103_calendar_open_today_test.dart --reporter compact
```

- `analyze` **必须在 `apps\desktop` 下**跑（仓库根会把 `tools\gates\**` 的 20 条既有问题算进来 ⇒ 假红）。
- **全量 `flutter test` 由控制器亲跑**，worker 不跑全量（省时间），但**必须**保证自跑用例全绿。
- 挪走的 `test_cache\build` **改名留盘，不删**（R4）。

---

## 6. 取证纪律（R5）

- **widget test 截图不算真机证据**；真机帧由控制器在 worker 交付后统一取（`flutter build windows --release` → `reports\b100\b100-capture.ps1 -Tag b103`，沙箱 `FLUXLOG_DATA_DIR`，**真实用户库全程不开**）。
- **观感项不得据契约或像素读数记 PASS**，须用户在 Default 桌面肉眼裁决。
- 结论必须打在**运行时产物**上；「搜 X 得 0 命中」不能单独当结论（须先自证判据有效）。
- 拿不到证据如实回报「未做 + 遗留」，**不许用替代手段充数**，不许把未做记成缺陷。

---

## 7. 硬约束（违反即判负）

- **R1** 控制器不改 `apps\**` / `packages\**`；本批全部实现由 worker 落地。
- **R3** **禁止** commit / push / tag / GitHub Release / 站内替换 / 抬版本号（未经用户当轮明示）。`release\fluxlog-Setup-1.2.23.exe` 不得动。
- **R4** 不删文件（只可改名归档）。
- **R6** 计划复选框由控制器独占写入，worker **不得**改 `docs\b102-plan.md` / `docs\b103-plan.md` / `docs\b81-ledger.md` / `AGENTS.md` 的复选框与台账。
- **R7** 一切产出留在 `F:\soft\00selfmade\fluxlog` 项目内；**禁止**读 `D:\Users\Duanyi\.minimax\maintenance\task-state\LATEST.md`（那是别的项目的交接卡）。
- **R9** 对外可见文本一律英文（README / commit subject / Release 说明 / tag 注解）；`docs\` 内部文档不限。
- **不得**顺手提交工作树里 B94–B101 的既有改动（那是 D10 / B106，须用户当轮授权）。
- 工作树既有基线：**29 已改 + 44 未跟踪 = 73 个文件未进版本库**，`HEAD = 54805e6`；收口时用 `reports\b103\baseline.txt` 的指纹做越界比对 ⇒ `VIOLATIONS=0`。

---

## 8. 交付物（worker 回给控制器）

1. **改动文件清单**（逐个文件：路径 + 改了什么 + 关键行号）。
2. **自跑门禁原文**：`analyze` 的逐字输出（必须是 `No issues found!`）+ 本批用例的通过/失败数。
3. **判据对照表**：§4 七条判据 → 各自由哪条用例（或哪条既有断言）证明，**逐条给出用例名**。
4. **越界声明**：确认 §3 禁碰清单零改动（含 `packages\**`、`today_page.dart`）。
5. **未做 / 未验证登记**：拿不到证据的部分如实写「未做 + 遗留」，不许含糊。
6. **设计说明**（≤ 200 字）：动作位放在哪、回调怎么传、退化路径怎么处理。

## 9. 控制器收口清单（勾选与执行均由控制器，worker 不碰）

1. **写集白名单注册**：`reports\task51-gate.ps1` 的 `$patterns` 追加本批新建测试文件（至少 `'apps/desktop/test/b103_*.dart'`）⇒ 否则 `OUT_OF_SET` ⇒ `VIOLATIONS≠0`。**只登记路径，不改任何计数 / 阈值 / 判定规则。**
2. **权威门禁（控制器亲跑）**：
   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests <当轮实测数>
   ```
   期望：`DESKTOP_TESTS=` 与期望值相等 · `VIOLATIONS=0` · `PS1_ASCII_VIOLATIONS=0` · `desktop.analyze` 逐字 `No issues found!` · 四包 `ANALYZE=VERBATIM` · `core_data` / `core_db` / `core_sync` / `core_domain` 用例数与门禁内建期望一致（worker 禁碰 `packages\**` ⇒ 这四个数不应变）。
   - `-ExpectDesktopTests` **必须传当轮实测数**（沿用 1988 必假红）；若 worker 报的数与实测不符，以门禁输出的 `DESKTOP_TESTS=` 为准复跑。
   - 全量 desktop 用例的**当轮实测数**必须由控制器盘上回读，不采信任何摘要转述。
3. **真机取证**：`flutter build windows --release` → `reports\b100\b100-capture.ps1 -Tag b103 -InstallDir <构建树>`（沙箱 `FLUXLOG_DATA_DIR`，真实用户库全程不开）；抓帧前跑 `reports\task29-desktop-check.ps1`（期望 `ON_DEFAULT_DESKTOP`）。
   - **观感项不得据契约或像素读数记 PASS** ⇒ 帧拿到后交用户肉眼裁决。
4. **收口产物**：台账 `docs\b81-ledger.md` §58 ｜ `AGENTS.md` §7.27 ｜ `docs\handoff-b103-20261217.md` ｜ `reports\b103\`（门禁日志 + 帧）。
5. **复选框（R6）**：`docs\b102-plan.md` §8 的 B103 四条按等长替换 `- [ ] ` → `- [x] `，改后字节数不变、sha16 当场重测。
6. **本批不做**：不 commit / push / tag / Release / 站内替换 / 抬版本号（R3，未授权）。

## 10. 真源

上游计划 `docs\b102-plan.md` §5｜底稿 `docs\b102-research-20261217.md`（D2 证据）｜台账 `docs\b81-ledger.md` §57｜规范 `AGENTS.md`（R1–R9 / §3 装置 / §5 坑区 / §7.26）
