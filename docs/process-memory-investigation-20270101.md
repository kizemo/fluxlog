# FluxLog 进程组内存异常 · 调查与优化计划（2027-01-01）

> 现场：任务管理器显示 `fluxlog (5)` 合计 544.3 MB，其中翼下出现 Bugly-Windows SDK、微信输入法、微信输入法 UI、微信输入法引擎；另有第二个 fluxlog 107.6 MB。
> 本文件只记录本次只读取证结论与后续优化计划；未修改任何 `apps/` / `packages/` 源码。

## 1. 实时取证（2027-01-01，本机实测）

### 1.1 进程树（`Win32_Process` + `Win32_PerfFormattedData_PerfProc_Process`）

| PID | 进程 | ParentPID | 启动时间 | Private WS | WS | 线程 | 身份 |
|---|---|---|---|---|---|---|---|
| 16344 | fluxlog.exe | 9276 (explorer) | 08:17:01 | 163.5 MB | 253.3 MB | 96 | FluxLog 第 1 个实例 |
| 120376 | fluxlog.exe | 70548 (explorer) | 08:35:17 | 107.8 MB | 173.1 MB | 80 | FluxLog 第 2 个实例 |
| 8392 | wetype_update.exe | **16344** | 08:17:03 | 100.3 MB | 154.6 MB | 68 | 微信输入法（FileDescription=微信输入法） |
| 13560 | wetype_server.exe | **16344** | 08:17:03 | 238.9 MB | 385.5 MB | 82 | 微信输入法引擎 |
| 16324 | wetype_renderer.exe | **16344** | 08:17:03 | 40.9 MB | 89.7 MB | 26 | 微信输入法 UI |
| 16264 | crashpad_handler.exe | **8392** | — | 2.5 MB | 20.2 MB | 10 | WeType 自带的 Bugly 崩溃上报（任务管理器显示 Bugly-Windows SDK） |
| 5044 | wetype_service.exe | 1536 (services.exe) | 08:16:42 | 1.5 MB | 11.8 MB | 4 | WeType Management Service（系统服务） |

- 与截图逐项对得上：微信输入法 99.7 ≈ wetype_update 100.3；微信输入法 UI 41.1 ≈ wetype_renderer 40.9；微信输入法引擎 237.6 ≈ wetype_server 238.9；Bugly-Windows SDK 2.5 = `C:\Program Files\Tencent\WeType\3.0.4.40\bugly\x64\crashpad_handler.exe`（命令行含 `process_display_name=微信输入法`、`app_id=a51be74e08`、`com.tencent.wetype.windows`）。
- 三个 wetype 进程均在 fluxlog.exe(16344) 启动后 2 秒、以 fluxlog.exe 为父进程创建。
- 安装目录 `D:\Program Files\fluxlog\` 只有 fluxlog 自身与常规插件 DLL，**没有** Bugly 文件；源码 grep 也没有 bugly/crashpad/sentry 接入。

### 1.2 为什么微信输入法挂在 fluxlog 进程组下

- fluxlog.exe(16344) 进程内加载了：`MSCTF.dll`、`C:\WINDOWS\system32\wetype_tip.dll`、`C:\Program Files\Tencent\WeType\WetypeCore_3.0.4.40\x64\wetype_tip_core.dll`，以及 `SogouTSF.ime` / `SogouPY.ime`（本机同时装了微信输入法 + 搜狗输入法）。
- 可确认的事实：两个 fluxlog 实例（16344、120376）的进程内都加载了 `wetype_tip.dll` / `wetype_tip_core.dll`；三个 wetype 进程的 ParentPID 都是先启动的 16344（见 §1.1）。任务管理器按父进程树分组，于是它们显示在 `fluxlog (5)` 下。
- 推断（未用 ProcMon 抓栈实证）：按 Windows TSF 机制，输入法 TIP DLL 被加载进启用 TSF 的应用进程后，由该 DLL 在宿主进程内拉起自己的 worker 进程（wetype_update / wetype_server / wetype_renderer），ParentPID 因此是宿主应用。第二实例同样加载了 TIP DLL 但未再拉起新 worker（已有进程复用）。
- 结论：**这 3 个微信输入法进程 + Bugly crashpad 的代码与内存都属于微信输入法（实时 Private WS 合计 100.3+238.9+40.9+2.5 = 382.6 MB；截图对应值 99.7+41.1+237.6+2.5 = 380.9 MB），不是 FluxLog 的内存占用**。FluxLog 源码与安装目录都没有 Bugly。
- 微信输入法自身版本 3.0.4.40，wetype_server 一进程 238.9 MB Private WS / 385.5 MB WS，体积异常偏大，属输入法侧行为。

### 1.3 FluxLog 自身查出的真实问题

1. **双实例同时运行（无单实例保护）**
   - 两个 fluxlog.exe 同时存活：PID 16344（08:17:01）与 PID 120376（08:35:17），各自从 explorer 正常启动。
   - `fluxlog_startup.log` 里 08:17:03 与 08:35:20 各有一整套完整启动序列（data.layout → shell.start → window shown → tray ready → hide on close），证明是两次独立冷启动，不是单进程多窗口。
   - 源码检索：`windows/runner/main.cpp` 与 Dart 侧都没有单实例互斥（无命名 Mutex / FindWindow / 锁文件）；应用关窗只是 `WM_CLOSE → ShowWindow(SW_HIDE)` 隐藏到托盘（`flutter_window.cpp`），用户再点快捷方式就会起第二条实例。
   - 代价：第二条实例额外 ~107.8 MB Private WS / ~477 MB 提交内存 / 80 线程；两个实例同时写同一个 SQLite（`D:\Program Files\fluxlog\userdata\fluxlog.db`）、各挂一个每分钟 `ReminderScheduler` 定时器 → 提醒可能重复弹、托盘出现两个图标、双写同一库。
2. **FluxLog 进程本身体量与线程数需进一步剖析**
   - 第一实例 163.5 MB Private WS / 253.3 MB WS / 96 线程；第二实例 107.8 MB / 173.1 MB / 80 线程。两者 Get-Process `PrivateMemorySize64`（提交）分别 554 MB / 477 MB，偏高，需 Dart 堆 / 图形表面 / 图片缓存剖面确认占主因者。
   - 应用启动确实存在 `autofocus: true`（`lib/src/app.dart:292`），但它是壳级普通 `Focus`（快捷键宿主 `_shellFocus`），不是文本输入框，不会主动弹输入法。
   - 代码里唯一周期性任务：`ReminderScheduler` 每分钟查一次库（`lib/src/reminders/reminder_scheduler.dart:91`），查询量很小。
   - 资源盘点：图片资产只有 8 张（最大 webdav 帮助图 93 KB，`Image.asset` 只在 3 处用），图片解码不像是大头（未设 `imageCache` 上限，但收益预计有限）；字体是大头候选——`NotoSansSC-Regular.ttf` 10.3 MB + `NotoSerifSC-Regular.ttf` 13.2 MB，其余 Inter/Fraunces/JetBrains Mono 合计 ~0.4 MB，CJK 两字体合计约 23.8 MB 磁盘体积，加载进内存后需实测。
   - 未发现 FluxLog 自启动项（HKCU Run 无 fluxlog），08:17:01 是用户（或外部）主动启动。

### 1.4 已排除 / 待验证

- 已排除：Bugly 不是 FluxLog 集成（无源码、无安装文件、命令行指向 WeType）。
- 已排除：微信输入法进程不是 FluxLog 自己的代码创建的（WeType TIP DLL 在两实例进程内都被加载，符合系统 TSF 注入特征）。
- **推断（未实证）**：WeType 在 fluxlog 启动后 2 秒被拉起，最可能是 MSCTF 加载 WeType TIP DLL 到 fluxlog 进程时由 WeType 侧触发；FluxLog 启动时没有打开文本输入框（`app.dart:292` 的 autofocus 只是快捷键 Focus 节点，不是 TextField）。验证办法：ProcMon 过滤 `Process Create` + `wetype_update.exe`，看创建者堆栈；或用只带 Flutter 窗口的最小工程对照。
- 待确认：96 线程里 Flutter/Dart 引擎 vs 第三方插件/IME DLL 线程各占多少；提交内存 554 MB 的分布。

## 2. 优化计划（按优先级）

### P0 · 单实例保护（改动在 Windows runner，收益最大、风险低）
- 改 `apps/desktop/windows/runner/main.cpp`：`wWinMain` 最前面建命名 Mutex（如 `Local\com.fluxlog.app.single`；带 `--data-dir` 的探针/自测需按目录区分或不启用互斥，`--selftest` / `--toast-probe` 不受影响，避免打断现有测试脚本）。
- 已有实例时：用 `FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", nullptr)` 或 runner 注册私有窗口消息，把已有实例从托盘/最小化状态恢复并置前（`ShowWindow(SW_RESTORE)` + `SetForegroundWindow`），新进程退出码 0。
- 验收：① 正常启动后再启动 → 仅 1 个 fluxlog.exe，已有窗口出现；② 关窗到托盘后再启动 → 仅 1 个实例，窗口显示；③ 并发双启（同时起两个）→ 仍只 1 个存活；④ `--selftest` / `--toast-probe` / 门禁用 `--data-dir` 仍可独立运行；⑤ `flutter analyze` + 全量门禁基线不回退。
- 预期收益：消除第二条实例（约 108–173 MB Private WS / 477 MB 提交 / 80 线程）与双写 SQLite、重复提醒风险。
- 按 R1，实现必须走 worker 子会话；控制器只落文档与验收。

### P1 · 先量测再对 FluxLog 本体内存下手
- 用 debug/profile 构建 + Flutter DevTools VM service 采样：Dart heap（新生/老生代）、`PaintingBinding.instance.imageCache.currentSizeBytes`、已加载字体（Inter 3 字重 + Fraunces 3 + JetBrains Mono 2 + Noto Sans SC + Noto Serif SC 全量 TTF）、drift 查询缓存、Widget 树常驻页面数量。
- 给进程留可重复基准：冷启动后静置 10 分钟、切遍主要页面后再静置 10 分钟，各记一次 Private WS / 提交 / 线程数 / Dart heap。
- 产出：按占用从大到小的 Top 清单，再决定 P2 做什么，避免盲改。

### P2 · 基于 P1 数据的常规优化候选（按需取用）
1. **中文字体**（P1 优先核实项）：`NotoSansSC-Regular.ttf` 10.3 MB + `NotoSerifSC-Regular.ttf` 13.2 MB 全量 CJK 字体，是除引擎/Dart 堆外最可能的常驻内存大头；可按常用字集子集化或按需加载，同时减小安装包。需先量化其运行时内存占比再动。
2. 页面懒加载与状态释放审计：桌面壳各页切换时释放非当前页的重型列表/图表状态；检查 Riverpod provider 是否合理 `autoDispose`。
3. 复核每次重建/滚动分配、图表重绘缓存。
4. `imageCache` 上限（FluxLog 图片资产很小，最多 93 KB，低优先级，仅在 P1 显示图片缓存占用大时再做）。
5. 线程审计：对比「WeType 启用 vs 停用」下的线程数，找清 96/80 线程来源后再决定是否需要收线程池；无数据前不做盲目改动。

### P3 · 微信输入法侧（不是 FluxLog 代码问题）
- 记录并对外说明：任务管理器 fluxlog 组里的「微信输入法 / 微信输入法 UI / 微信输入法引擎 / Bugly-Windows SDK」是微信输入法 TSF 注入宿主进程后拉起的自有进程，归 WeType 所有；FluxLog 未集成 Bugly。
- 临时缓解（用户侧）：结束这三个 wetype 进程可立即回收其约 382 MB 内存（对 FluxLog 无影响，对其他正在使用微信输入法的程序的影响未逐一验证），但下次打字输入法会重新拉起；根治只能停用/卸载微信输入法（改用系统自带拼音）或等输入法版本更新。FluxLog 侧不尝试屏蔽系统输入法。
- 可选验证：ProcMon 抓 `wetype_update.exe` 创建者，确认是否是 TSF 注入触发，写进结论留档。

## 3. 证据与方法（可复现）
- `Get-CimInstance Win32_Process`：父进程关系与启动时间。
- `Win32_PerfFormattedData_PerfProc_Process`：`WorkingSetPrivate` 与任务管理器「内存」列逐项吻合。
- `(Get-Process -Id <fluxlog>).Modules`：确认 wetype_tip.dll / wetype_tip_core.dll / MSCTF.dll / SogouTSF.ime 加载进 fluxlog.exe。
- `fluxlog_startup.log`：两次完整启动序列的时间戳。
- 代码检索：`apps/desktop/windows/runner/main.cpp`、`flutter_window.cpp`、`lib/main.dart`、`lib/src/app.dart`、`lib/src/reminders/reminder_scheduler.dart`。
