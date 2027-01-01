# P0 交接：Windows runner 单实例保护（`Local\com.fluxlog.app.single` + 已有实例窗口恢复）

日期 2027-01-01 ｜ 本棒 = 控制器 + worker 子会话（`mvs_fe5c35085f6e47238c8fec2a57d87fc9`）+ 只读 verifier 子会话（`mvs_7fc32822077a458b96dc10abee9775f4`）｜ **零 git 写、零版本抬升、零安装包重打、零 tag / Release / 站内清单**

## 1. 背景与目标

- 用户当轮指令（逐字）：「请先完整阅读 F:/soft/00selfmade/fluxlog/AGENTS.md 与 F:/soft/00selfmade/fluxlog/docs/process-memory-investigation-20270101.md，然后按该文档的 P0（Windows runner 单实例保护）组织 worker 子会话实现并完成验收。」
- 来源 = `docs/process-memory-investigation-20270101.md` §2 P0：现场两个 `fluxlog.exe` 同时存活（各自冷启动），关窗只是隐藏到托盘，用户再点快捷方式就起第二条实例 ⇒ 双写同一 SQLite、重复提醒、双托盘图标。
- 计划与写集表 `docs/p0-single-instance-plan.md`（控制器落盘）。

## 2. 写集与实现

| 角色 | 路径 | 内容 |
|---|---|---|
| worker（独占 `apps/**` 写集） | `apps/desktop/windows/runner/main.cpp` | 唯一实现文件：新增匿名命名空间辅助函数 + `wWinMain` 开头守卫（+144 / −3 行；19129 B / sha16 `E86CEF785282CDE3`；CRLF=457、裸 LF=0、非 ASCII=0） |
| 控制器 | `docs/p0-single-instance-plan.md`、`docs/handoff-p0-single-instance-20270101.md`、`docs/b81-ledger.md` §99、`AGENTS.md` §5 / §7.68、`reports/p0-*` | 计划、交接、台账、快照、验收脚本与证据 |

- **实现要点（main.cpp）**：
  - `wWinMain` 最前面（`AttachConsole` / `CoInitializeEx` / `SetCurrentProcessExplicitAppUserModelID` / `DartProject` / `FlutterWindow` 之前）解析一次 `GetCommandLineArguments()`（同一份向量随后传给 `project.set_dart_entrypoint_arguments`）。
  - **探针 / 显式数据目录绕过**：命令行 `--selftest` / `--selftest=*`、`--toast-probe` / `--toast-probe=*`、`--data-dir` / `--data-dir=*`；环境变量 `FLUXLOG_/ACTLOG_/PRACTILOG_DATA_DIR`（trim 后非空）；`FLUXLOG_/ACTLOG_/PRACTILOG_SELFTEST` 与 `..._TOAST_PROBE`（trim + ASCII 小写匹配 `1` / `true` / `yes`）⇒ 不建互斥，正常启动。
  - **正常启动**：`CreateMutexW(nullptr, TRUE, L"Local\\com.fluxlog.app.single")`。空句柄 ⇒ fail-open（无单实例保护也照常启动）；新建成功 ⇒ 句柄保持到进程退出（OS 释放）。
  - **已有实例**（`GetLastError() == ERROR_ALREADY_EXISTS`）：`FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr)`，未找到时 40 次 × 50 ms（≈1.95 s）重试覆盖并发冷启动竞态；找到后 `IsIconic` ⇒ `SW_RESTORE`，否则 `SW_SHOW`（从托盘隐藏态恢复），再 `SetForegroundWindow`；随后 `CloseHandle` 并在创建 COM / DartProject / 窗口之前以 `EXIT_SUCCESS (0)` 退出；重试耗尽未找到窗口同样退出码 0。
  - 字符串字面量与注释纯 ASCII（该文件编译不带 `/utf-8`）；工作树 CRLF 保持、无 BOM。
- **门禁白名单登记**：`reports/p0-patch-gate-patterns.ps1` 向 `reports/task51-gate.ps1` 的 `$patterns` 追加 4 条控制器路径模式（`docs/p0-*`、`docs/handoff-p0-*`、`docs/process-memory-investigation-*`、`reports/p0-*`），备份 `reports/p0-gate-backup/task51-gate.ps1.bak-before-p0`（R4 不删）；`main.cpp` 本就在 `$patterns:325`，无需登记；`PARSE_ERRORS=0 / CRLF=2554 / LF_ONLY=0 / NON_ASCII_BYTES=0 / LEN=141038`。**判据 / 阈值 / 计数规则未动**。

## 3. 验收证据

### 3.1 构建（控制器亲跑）

- `flutter build windows --release`（apps\desktop）⇒ `BUILD_EXIT=0` / `Building Windows application... 270.7s`；产物 `apps\desktop\build\windows\x64\runner\Release\fluxlog.exe`（490496 B，mtime 2027-01-01 11:31:17）。日志 `reports\p0-single-instance-build.txt`。仅构建，不出安装包。

### 3.2 运行时验收（控制器亲跑，独立后台桌面）

装置 `reports\p0-single-instance-verify.ps1`（纯 ASCII / CRLF / 无 BOM）→ 证据 `reports\p0-single-instance-verify.txt`（`TIME=2027-01-01 11:33:26`，`P0_VERDICT=PASS`）。

- **环境隔离**：Default 桌面上有两个**旧构建**用户在跑的 `fluxlog.exe`（PID 16344 / 120376，investigation §1.1 现场），本脚本**不触碰**它们（`PREEXISTING_FLUXLOG_PIDS=16344,120376`、`POST_FLUXLOG_PIDS=16344,120376` 前后一致）；全部用例在 `CreateDesktop` 创建的后台桌面 `fluxlog-p0-113327` 上启动本轮构建 exe（带 `--enable-software-rendering`），窗口判据 = `EnumDesktopWindows` + `IsWindowVisible` + `IsIconic` + `GetWindowThreadProcessId` 归属核对。
- **CASE1（正常启动后再启动）PASS**：A=PID 812172 窗口可见（`visible=True iconic=False title=FluxLog`）；B=PID 809660 `EXITED=True CODE=0`；A 存活；桌面仅 1 个 runner 窗口（812172:True:False）。
- **CASE2（关窗到托盘后再启动）PASS**：先从启动日志等到 `hide on close armed`（`CASE2_HIDE_ON_CLOSE_ARMED=True`），向 A 窗口发 `WM_CLOSE` ⇒ 窗口隐藏且进程存活（`CASE2_HIDDEN=True PROCESS_ALIVE=True TRAY_HIDE_VIA_WM_CLOSE=1`，走真实托盘隐藏路径而非模拟）；C=PID 813744 `EXITED=True CODE=0`；A 仍存活且窗口重新可见（`812172:True:False`）。
- **CASE3（并发双启）PASS**：同时起 PID 813416 / 813420 ⇒ `CASE3_BOTH_EXITED=False SURVIVOR=813416 EXITED_CODE=0`，幸存者存活且唯一窗口可见（`813416:True:False`）。
- **CASE4（探针 / `--data-dir` 独立运行）PASS**（在正常实例 A=PID 810416 存活期间）：
  - `--selftest --data-dir=...\selftest`：`EXITED=True CODE=0 REPORT=True RESULT PASS (10/10)`，A 仍存活；
  - `--toast-probe --data-dir=...\toast`：`EXITED=True CODE=0 REPORT=True result = OK`；
  - 完整实例 `--data-dir=...\full`：存活 + 窗口可见，与正常实例并存（2 窗：`812392:True;810416:True`）⇒ `CASE4C=PASS`；
  - 环境变量 `FLUXLOG_DATA_DIR` 启动的完整实例：存活 + 窗口可见，与正常实例并存（2 窗：`805636:True;810416:True`）⇒ `CASE4D=PASS`。
- 汇总：`CASE1_VERDICT=True / CASE2_VERDICT=True / CASE3_VERDICT=True / CASE4_VERDICT=True / P0_VERDICT=PASS`。

### 3.3 独立只读 verifier

- 首个 verifier（`mvs_fcffe07d4eb846d3a03d07269c992e4d`）运行 7+ 分钟无输出，已 `task_stop`（沿用 B137 先例：不引用未回收的自证）；改派精简只读 verifier（`mvs_7fc32822077a458b96dc10abee9775f4`）：
  - **VERDICT: PASS**，未发现阻断缺陷；核对 Dart 侧语义一致（`selftest.dart:37-53`、`toast_probe.dart:49-65`、`app_paths.dart:28-53`）、类名一致（`win32_window.cpp:19`）、编码/行尾（19129 B / CRLF=457 / 裸 LF=0 / 非 ASCII=0）、`git diff` 仅 `main.cpp`（+144/−3）。
- **R8 偏离登记**：派工未显式指定 model key（沿用「不覆盖模型 = 继承本会话模型」口径）+ 显式 `effort=high`；verifier 同样继承模型。

### 3.4 全量门禁（控制器亲跑）

- **run#1（2027-01-01 11:35:01 启动，`RUN_AT=2027-01-01 11:47:27`）`GATE_VERDICT=FAIL`**：`desktop.test EXIT=1 TESTS=2195 FAILS=3 / COUNT=2195 EXPECT=2201`；其余全绿（五包 analyze `VERBATIM`、core_data 523 / core_db 238 / core_domain 110 / core_sync 177、`VIOLATIONS=0 / OUT_OF_SET=0 / PS1_ASCII_VIOLATIONS=0 / SITE_VERSION_CHECK=PASS`）。
  - 3 个失败 = **既有日期边界测试缺陷**（与 P0 C++ 改动无关：本棒未改任何 Dart 产品代码；独立复跑 `b113 + b112` 稳定 3 失败）：① `b113_recurring_date_paths_test T4`（目标日 2027-01-01）报 `Found 2 widgets with key [<2027-01-01 00:00:00.000>]` —— 共享选日装置 `b136_date_picker_helper.dart` 的 `find.byKey(ValueKey<DateTime>(day))` 在目标日为 1 号时与 Material `_DayPicker` 的 `ValueKey<DateTime>(month)` 撞键；② `b112_recurring_date_error_test T1/T2`（昨天 = 2026-12-31，跨年）报找不到错误文案 —— b112 自带的旧 `_pickDateField` 只 `pump()` 一帧、未等月份翻页动画（2026-12-31 当天昨天仍在同月所以此前绿）。另 3 条 `b63_mobile_learning_test` `did not complete`（独立复跑 4/4 通过，属隔离区 flake，非真实失败）。
  - **修复（收口补，worker 子会话 `mvs_8737fc452d4e4e96b08481bd1a7d4790`，写集已由控制器在计划 §2 显式追加登记）**：`b136_date_picker_helper.dart` 日格 finder 限定为 `find.descendant(of: find.byType(GridView), matching: find.byKey(...))`；`b112_recurring_date_error_test.dart` 删除本地旧 `_pickDateField`/`_settle`，改用共享 `pickDateField` + `settleUi`（与 b113 同口径）。仅测试代码（2 文件 +20/−63），产品逻辑未动；两文件均已在门禁 `$patterns`（`apps/desktop/test/b112_*.dart` / `b136_*.dart`）。
  - **定向回归（控制器亲跑）**：`b113 + b112 + b136_date_independence` ⇒ `All tests passed!` 11/11；`b63_mobile_learning_test` 单独 ⇒ `All tests passed!` 4/4。
- **run#2（修复后全量复跑，2027-01-01 11:52:58 启动，`RUN_AT=2027-01-01 12:03:12`，控制台 `reports\p0-gate-console-run2.txt`，`GATE_EXIT=0`）`GATE_VERDICT=PASS`**：`GATE_FAILURES=0`、`DESKTOP_TESTS=2201`（`DESKTOP_TEST_ATTEMPTS=1 / DESKTOP_TEST_RETRY=NONE / DESKTOP_BASELINE=1401 / DESKTOP_DELTA=800 / DESKTOP_EXPECTED=2201`；`ITEM=desktop.test EXIT=0 TESTS=2201 FAILS=0 RESULT=PASS`）、`CORE_DATA_TESTS=523 / CORE_DB_TESTS=238 / CORE_DOMAIN_TESTS=110 / CORE_SYNC_TESTS=177`、五处 analyze 全 `VERBATIM`、`VIOLATIONS=0 / OUT_OF_SET=0 / GATE_EXCLUDED=8`、`STATUS_LINES=9`（`STATUS_PATHS` 8 条：`AGENTS.md`、`apps/desktop/test/b112_recurring_date_error_test.dart`、`apps/desktop/test/b136_date_picker_helper.dart`、`apps/desktop/windows/runner/main.cpp`、`docs/b81-ledger.md`、`docs/handoff-p0-single-instance-20270101.md`、`docs/p0-single-instance-plan.md`、`docs/process-memory-investigation-20270101.md`）、`HEAD=d028478 / AHEAD=0 / GIT_EXIT=0`、`PS1_SCANNED=994 / PS1_NEW_NON_ASCII=0 / PS1_ASCII_FLIPPED=0 / PS1_ASCII_VIOLATIONS=0`、`SITE_VERSION_CHECK=PASS`（`SITE_PKG=fluxlog-Setup-1.2.28.exe`）、`CACHE_TRIM_RESULT=OK`（`CACHE_TRIM_TOTAL=6 / KEEP=2 / TRASHED=4 / FAILED=0`）。真源 `reports\task51-gate\summary.txt` ｜ 副本 `reports\p0-gate-summary-run2.txt`。

## 4. 已验证 / 推断 / 未验证

- **已验证（运行时产物）**：① 单实例互斥与二次启动恢复（含托盘隐藏 WM_CLOSE 路径、并发双启）在独立后台桌面全部 PASS；② `--selftest`（10/10 PASS）、`--toast-probe`（OK）、`--data-dir` 完整实例、`FLUXLOG_DATA_DIR` 环境变量完整实例均可与正常实例并存；③ 用户旧实例 PID 16344/120376 全程未被触碰；④ Windows release 构建成功（编译器 + 链接器通过）；⑤ 全量门禁 run#2 `GATE_VERDICT=PASS`（`RUN_AT=2027-01-01 12:03:12`，desktop 2201 / core_data 523 / core_db 238 / core_domain 110 / core_sync 177，`VIOLATIONS=0 / OUT_OF_SET=0 / PS1_ASCII_VIOLATIONS=0`）。
- **推断（未独立实测）**：装机包内 exe 与本次构建走同一份 `main.cpp`；本棒未重打安装包/未装机，**已安装版的新行为未验证**（旧构建实例不持互斥；升级到新包后才会生效）。前台置前（`SetForegroundWindow` 是否真正取得键盘焦点）未单列判据，验收判据为窗口「可见、非最小化」。
- **未验证**：P1（Dart 堆/字体/线程内存量测）、P2、P3 未开工；双托盘图标/重复提醒在真机界面上的目视复核未做（属行为推断）；未做 `git commit` / `push`（本棒未获当轮 git 授权）。

## 5. 下一阶段目标

1. **P1（investigation §2 P1）**：先量测再对 FluxLog 本体内存下手 —— debug/profile + DevTools 采样 Dart heap、`imageCache.currentSizeBytes`、字体加载、drift 缓存、常驻页面；建立冷启动静置 10 分钟 / 切页后静置 10 分钟基准。
2. 之后再按数据决定 P2（中文字体子集化/按需加载、页面懒加载、`autoDispose` 审计等）；P3 为对外说明与用户侧缓解（非代码）。
3. 若要把 P0 送到用户机器：需要下一棒获授权后重打安装包 + 装机验收（`tools\build\make_installer.ps1` / 装后复验单实例）。
4. B137-S1c / S2 / S3 / S4 / S5 / S6 / B138 仍按 `docs/b137-spacing-plan.md` 独立排队（本棒未动）。

## 6. 本轮工具坑（已登记 AGENTS §5：334–338）

- **338** 选日测试装置裸 `find.byKey(ValueKey<DateTime>(day))` 在目标日为 1 号时与 Material `_DayPicker` 的月份 `ValueKey<DateTime>(month)` 撞键 ⇒ 日格 finder 必须限定在 `GridView` 内（`find.descendant`）；跨月 / 跨年选日必须等 200 ms 翻页动画，复用共享 `pickDateField` + `settleUi`，不要只 `pump()` 一帧。

- **334** 跨桌面/外部进程的 `ShowWindow(SW_HIDE)` 不能当托盘隐藏判据（实测 `CASE2_HIDDEN=False`）⇒ 走真实用户路径：等启动日志出现 `hide on close armed` 后向窗口 `WM_CLOSE`（runner 的 `WM_CLOSE` 拦截会把窗口 `SW_HIDE` 且进程存活），再判 `IsWindowVisible=False` + 进程存活。
- **335** `git status --porcelain -uall` 不显示 `reports/**`（被忽略）⇒ 判断本轮写集别只看 git status，`reports\p0-*` 另列；`reports\task51-gate.ps1` 的 `$patterns` 仍要登记 docs 新文件名（本次 4 条模式）。
- **336** 内联 `Set-Location` 后 `Move-Item` / 递归 Move 会被本地硬安全策略拦（`Permission denied for bash`）⇒ 无需手动挪 `test_cache\build`：`task51-gate.ps1` 自己先 `CACHE_MOVED=...` 再用 `task51-gate-cache-trim.ps1` 可恢复清理（本轮 `CACHE_TRIM_RESULT=OK`）。
- **337** 直接 `& script.ps1` 调用后 `$LASTEXITCODE` 可能为空（非原生 exe）⇒ 判据读脚本自己落盘的输出/证据文件（`P0_VERDICT` / `summary.txt`），不要只信 `$LASTEXITCODE`；另：精简的只读 verifier 明显快于宽泛 verifier（宽泛版 7 分钟无输出已停）。

## 7. 证据路径

- 计划 `docs\p0-single-instance-plan.md` ｜ 调查原文 `docs\process-memory-investigation-20270101.md`
- 构建日志 `reports\p0-single-instance-build.txt` ｜ 验收脚本 `reports\p0-single-instance-verify.ps1` ｜ 验收真源 `reports\p0-single-instance-verify.txt`
- 门禁白名单补丁 `reports\p0-patch-gate-patterns.ps1` ｜ 门禁备份 `reports\p0-gate-backup\task51-gate.ps1.bak-before-p0` ｜ 门禁控制台 run#1 `reports\p0-gate-console.txt` / run#2 `reports\p0-gate-console-run2.txt`
- 全量门禁真源 `reports\task51-gate\summary.txt` ｜ run#2 副本 `reports\p0-gate-summary-run2.txt`（4013 B / sha16 `9F67BC910BF937A6`）｜ 台账 `docs\b81-ledger.md` §99 ｜ 状态快照 `AGENTS.md` §7.68
