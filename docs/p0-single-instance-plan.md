# P0 · Windows runner 单实例保护（计划与写集表，2027-01-01）

> 来源：`docs/process-memory-investigation-20270101.md` §2 P0。
> 现场事实：两个 `fluxlog.exe` 同时存活（旧构建，无单实例保护）各自冷启动；关窗只是隐藏到托盘，用户再点快捷方式就起第二条实例。
> 本批只做 P0，不动 P1 / P2 / P3；不改 Dart 侧逻辑；不抬版本；不重打安装包；不写 git（未获当轮 commit/push 授权）。

## 1. 目标

在 Windows runner 入口 `wWinMain` 最前面加命名互斥，保证正常使用场景下只有一个 `fluxlog.exe` 实例存活；再次启动时把已有实例的窗口从隐藏/最小化恢复并置前，新进程以退出码 0 退出。

## 2. 写集表（独占路径）

| 角色 | 独占写集 | 说明 |
|---|---|---|
| worker 子会话 | `apps/desktop/windows/runner/main.cpp` | 唯一实现文件；`main.cpp` 已在门禁 `$patterns` 白名单（`reports\task51-gate.ps1:325`），无需改门禁登记 |
| worker 子会话（收口补，2027-01-01 追加重登记） | `apps/desktop/test/b136_date_picker_helper.dart`、`apps/desktop/test/b112_recurring_date_error_test.dart` | 全量门禁在 2027-01-01（跨年/1 号）暴露的既有日期边界测试缺陷修复：① 共享选日装置的 `find.byKey(ValueKey<DateTime>(day))` 在目标日为 1 号时与 Material `_DayPicker` 的 `ValueKey<DateTime>(month)` 撞键（`findsOneWidget` 变 2）；② b112 自带的旧 `_pickDateField` 只 `pump()` 一帧、跨月/跨年（昨天 = 2026-12-31）翻页未完成，改走共享装置。仅测试代码，不改产品逻辑 |
| 控制器 | `docs/p0-single-instance-plan.md`、`docs/handoff-p0-single-instance-20270101.md`、`docs/b81-ledger.md`、`AGENTS.md`、`reports/p0-*` | 计划 / 交接 / 台账 / 状态快照 / 验收装置与证据 |

写集之外任何 `apps/**`、`packages/**` 改动 = 违规（期望 `VIOLATIONS=0 / OUT_OF_SET=0`）。

## 3. 实现契约（派工书要点，按 investigation §P0）

1. **位置**：`wWinMain` 最前面（`CoInitializeEx`、`SetCurrentProcessExplicitAppUserModelID`、`DartProject`、`FlutterWindow` 之前）；命令行参数用 `GetCommandLineArguments()` 解析（可复用同一份结果传给 `project.set_dart_entrypoint_arguments`）。
2. **命名互斥**：`CreateMutexW(nullptr, TRUE, L"Local\\com.fluxlog.app.single")`。新实例创建成功则句柄保持到进程生命周期结束（OS 退出时自动释放）。`CreateMutexW` 失败（空句柄）⇒ 放行启动（fail-open，不用单实例保护拖死应用）。
3. **探针 / 自测绕过（不建互斥、不拦启动）**，满足 Dart 侧同名开关（含旧名兼容）：
   - 命令行：`--selftest` / `--selftest=*`、`--toast-probe` / `--toast-probe=*`、`--data-dir` / `--data-dir=*`；
   - 环境变量：`FLUXLOG_DATA_DIR` / `ACTLOG_DATA_DIR` / `PRACTILOG_DATA_DIR` 任一非空；
   - 环境变量：`FLUXLOG_SELFTEST` / `ACTLOG_SELFTEST` / `PRACTILOG_SELFTEST`、`FLUXLOG_TOAST_PROBE` / `ACTLOG_TOAST_PROBE` / `PRACTILOG_TOAST_PROBE` 任一为 `1` / `true` / `yes`（trim + 忽略大小写）。
4. **已有实例分支**：`GetLastError() == ERROR_ALREADY_EXISTS` 时：
   - `FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr)` 找已有主窗；找不到则短暂重试（上限约 2 秒，覆盖并发双启时首个实例尚未建窗的竞态）；
   - 找到后：最小化（`IsIconic`）⇒ `ShowWindow(hwnd, SW_RESTORE)`，否则 `ShowWindow(hwnd, SW_SHOW)`（从托盘隐藏态恢复）；再 `SetForegroundWindow(hwnd)`（可辅以 `BringWindowToTop`）；不改变窗口尺寸/位置；
   - 新进程以退出码 **0** 退出（不建 COM、不建窗口、不建 DartProject）；重试结束仍未找到窗口也以 0 退出。
5. **编码约束**：`main.cpp` 编译不带 `/utf-8` ⇒ 字符串字面量 / 注释一律纯 ASCII；工作树行尾 CRLF 保持；UTF-8 无 BOM；除必要的单实例代码外不改动现有行为与无关注释。

## 4. 验收判据（对应 investigation §P0 ①–⑤）

| 编号 | 判据 | 装置 / 期望 |
|---|---|---|
| ① | 正常启动后再启动 | 仅 1 个本测试构建的 `fluxlog.exe` 存活；第 2 个进程退出码 0；已有实例窗口可见（非隐藏、非最小化） |
| ② | 关窗到托盘（或隐藏）后再启动 | 仍 1 个实例；已有实例窗口重新可见 |
| ③ | 并发双启 | 两个同时启动后仍只 1 个存活；另一个退出码 0；窗口可见 |
| ④ | 探针独立运行 | 在 ① 实例存活时：`--selftest --data-dir=<tmp>` 与 `--toast-probe --data-dir=<tmp>` 能独立跑完并留下各自报告；另 `--data-dir=<tmp2>` 的完整实例可与 ① 并存（2 个进程） |
| ⑤ | 静态与全量门禁 | `flutter analyze` 逐字 `No issues found!`；`reports\task51-gate.ps1 -ExpectDesktopTests 2201` ⇒ `GATE_VERDICT=PASS / GATE_FAILURES=0 / VIOLATIONS=0 / OUT_OF_SET=0 / PS1_ASCII_VIOLATIONS=0`，五包测试数不回退 |

**验收环境说明**：本机 `Default` 桌面上有两个**旧构建**的 `fluxlog.exe`（PID 16344 / 120376，investigation §1.1 现场）在跑，它们不持互斥且隐藏窗口类名相同。验收脚本不得结束/触碰这两个用户进程；单实例行为验收在**独立后台桌面**（`CreateDesktop`）上启动本轮构建的 exe 进行，窗口判据用 `EnumDesktopWindows` + `IsWindowVisible` + `GetWindowThreadProcessId` 归属核对。验收构建 = `flutter build windows --release`（仅构建，不出安装包），只测试本轮构建树内的 exe 与其自己的 `userdata` 目录。

## 5. 非目标

- 不修 Dart 侧托盘/窗口状态机；不改 `flutter_window.cpp` / `win32_window.cpp`；不加测试到 Dart 测试集（C++ runner 行为由运行时验收脚本取证）；
- 不做 P1 内存量测、P2 优化、P3 微信输入法说明；
- 不 commit / push / tag / Release / 站内发布 / 重打安装包 / 抬版本。

## 6. 真源

本计划 = `docs/p0-single-instance-plan.md` ｜ 来源 `docs/process-memory-investigation-20270101.md` ｜ 实现 `apps/desktop/windows/runner/main.cpp` ｜ 交接 `docs/handoff-p0-single-instance-20270101.md` ｜ 台账 `docs/b81-ledger.md` §99 ｜ 证据 `reports/p0-*`
