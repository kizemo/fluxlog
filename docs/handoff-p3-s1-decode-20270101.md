# P3 · S1 调用栈归因交接（2027-01-01，控制器单棒）

## 1. 来源与范围

- 上一棒 `docs\handoff-p3-s4-fix-20270101.md` §10 推荐第 1 项：装 WPT（ADK）或便携 PerfView，打开 `reports\p3\s1\p3-s1-virtualalloc.etl` 完成 S1 调用栈归因。
- 本棒用户指令：读 `AGENTS.md` §5 坑 339–344、§7.74，`docs\b81-ledger.md` §105，`docs\handoff-p3-s4-fix-20270101.md`，`reports\p3\p3-report.md` §11，按 handoff §10 推进下一棒：安装 WPT 或便携 PerfView 解码 ETL、完成 S1 调用栈归因；获得授权后重新打包并在安装版上复验今日页空写修复（重跑 `reports\p0-single-instance-verify.ps1` 与全量门禁）；控制器不改 `apps\**`、`packages\**`，证据写入文件，收口更新 handoff、`docs\b81-ledger.md` 与 `AGENTS.md` 快照，未获当轮授权不做 git 写、分发、重打包。
- 本轮授权范围：安装/使用便携工具（TraceEvent NuGet）与解码已有 ETL（只读分析）；**未获**重新打包/发版/站内替换、git add/commit/push/tag、重跑会打扰用户实例的 `reports\p0-single-instance-verify.ps1` 授权；这些均未做。未改任何 `apps\**` / `packages\**`。

## 2. 结论（先看）

- **S1 调用栈归因已完成（模块+偏移级）**：旧 ETL 并未截断；用 TraceEvent 4.0.2 官方引擎 + `AddDispatchHook` 跳过 `MemoryProcessMemInfoTraceData`（570 条）后解出**完整 1,733,352 事件 / 485,550 带栈事件 / 1,276 进程**（`EventsLost=0`，`HasCallStacks=True`，会话 17:23:07.032→17:25:31.193）。此前「只有 8,370 事件、0.52 s、无 fluxlog」是转换在 `MemoryProcessMemInfoTraceData` 抛 `Field extends beyond the event payload` + `ContinueOnError=true` 丢弃后续事件所致（不是 ETL 损坏）。
- **step01-inbox 切页窗口**（trace 相对时间 t=41.5–44.8 s，即 17:23:48.5–51.8；不是 17:23:07 —— `Sample` 的 CIM 慢查询把点击推迟了约 42 s）：fluxlog PID 1253676 在 17:23:49.1–49.6 一次 **97 次 alloc / 115,302,400 B（109.96 MiB）VirtualAlloc 提交突增**，同期 free 40,603,648 B（净 +71.24 MiB，近似值：窗口内 free 可能释放 trace 起点前旧分配），与快照 commitBytes 909,447,168→994,385,920（+81.0 MiB）同量级。栈归因：**63.84 MiB（58%）走 GPU/D3D11 驱动路径**（`dxgmms2.sys ← dxgkrnl.sys ← ... ← win32u ← dxcore ← d3d11 ← nvwgf2umx`，主线程 tid 1252624 占 96.97 MiB）；**46.11 MiB（42%）走 Flutter 引擎路径**（`flutter_windows.dll` 直接/经 ntdll·kernelbase·kernel32 调 VirtualAlloc，含 2×16 MiB 与 dwrite 字体 ~0.22 MiB）。无 SQLite/业务数据层分配栈。函数级符号未解析（`SymbolReader` 访问 msdl 卡住），栈为模块+偏移。
- 未重打包、未在安装版复验今日页空写修复；未重跑 `reports\p0-single-instance-verify.ps1`；未做 git 写。

## 3. 解码过程与根因

1. 便携 PerfView.exe（GitHub Release v4.0.2，23,360,352 B）直连下载在约 10 分钟内只到 1,257,472 B（`reports\p3\s1\tools\PerfView.exe` 为残缺文件）⇒ 改用官方同源 NuGet `Microsoft.Diagnostics.Tracing.TraceEvent 4.0.2`（5,411,905 B 秒下），解包到 `reports\p3\s1\tools\traceevent\`，用 .NET Framework `csc.exe`（4.0.30319，C# 5）编译 `P3EtlConvert.exe` / `P3EtlAnalyze.exe` / `P3EtlWindow.exe`；补 5 个依赖 DLL（Unsafe 6.0.3.0 / Immutable 10.0.0.7 / Metadata 9.0.0.8 / TypeExtensions 4.1.5.0 / Win32.Registry 5.0.0.0）+ `*.exe.config` 绑定重定向。
2. 首次转换（`ContinueOnError=true`）输出 8,370 事件、66 进程、全部 `t=[0,522.8] ms`、payload 仅 534,429 B、无 PID 1253676；`logs\etl-survey.txt.convert.log` 记录 `System.IO.InvalidDataException: Field extends beyond the event payload.` @ `TraceLog.GenerateMemInfoRecordsPerProcess(MemoryProcessMemInfoTraceData ...)`，`ContinueOnError` 中断 ProcessTrace、丢弃后续事件（1.73M）。
3. `P3EtlConvert.exe`：`ETWTraceEventSource(etl)` + `AddDispatchHook`（按类型名跳过 `MemoryProcessMemInfoTraceData`，570 条）+ `ContinueOnError=false` ⇒ `CONVERT_OK ... sec=9.7 total=2373936 skipped=570 etlxBytes=310116813`；`reports\p3\s1\p3-s1-virtualalloc-full.etlx`（310,116,813 B）。
4. `P3EtlAnalyze.exe ... valloc 1253676`：目标 PID 进程条目 `TARGET_PROC pid=1253676 name=fluxlog image=fluxlog.exe`。完整时间线显示 sec=42（17:23:49–50）alloc 115,302,400 B / free 40,603,648 B；sec=44（t=44.9 s）另起 step02-habit_manager 的 35,426,304 B，不在本窗口。
5. `P3EtlWindow.exe <full.etlx> <out> 1253676 41.5 44.8 0 <symcache>` 输出见 `logs\etl-window-step01-nosym.txt`。

## 4. S1 调用栈归因（窗口实测读数）

- 窗口总量：`WIN_ALLOC cnt=97 bytes=115302400 (109.96 MiB) stackless=0`；`WIN_ALLOC_FATE` 的 fate 字段受 BaseAddr 复用影响不可靠（仅留档）；100 ms 时间线：`t=42.1s 5.40 MiB / 42.2s 98.75 / 42.3s 0.56 / 42.4s 0.63 / 42.5s 0.13 / 42.6s 4.50`；`Free t=42.2s 33.22 / 42.6s 5.50 MiB`。
- 线程：`tid=1252624 96.97 MiB`、`tid=1252504 11.99 MiB`、`tid=1249708 1.00 MiB`。
- 模块链：`63.84 MiB` `ntoskrnl ← dxgmms2.sys ← dxgkrnl.sys ← ... ← win32u ← dxcore ← d3d11 ← nvwgf2umx`；`33.80 MiB` `ntoskrnl ← ntdll ← flutter_windows`；`5.00` `ntdll ← kernelbase ← flutter_windows+0x0`；`2.09` `ntdll ← flutter_windows+0x0`；`2.00` `ntdll ← kernelbase ← flutter_windows`；`2.00` `ntdll ← kernelbase ← kernel32 ← flutter_windows`；`1.00` `ntdll ← kernelbase ← flutter_windows ← kernel32 ← ntdll`；dwrite 路径合计 ~0.22；合计 ≈109.95/109.96 MiB。
- 头部栈：`STACK#1 38.36 MiB n=3`（dxgmms2）；`STACK#2 21.38 MiB n=1`（dxgmms2）；`STACK#3 16.03 MiB`（`ntdll+0x1666F4 ← ... ← ntdll+0x31CFB ← flutter_windows+0xFE7D17 ← flutter_windows+0x297337`）；`STACK#4 16.02 MiB`（`... ← flutter_windows+0xFE8D64 ← flutter_windows+0xFED879`）；`STACK#5 3.50 MiB n=7`（`kernelbase+0xEA411 ← flutter_windows+0x8A3030 ← flutter_windows+0x8B10EB`）；`STACK#6 1.69`、`#7 1.50`（dxgmms2）；`#8 1.05`（`flutter_windows+0xFE8D64`）、`#9 1.04`（`flutter_windows+0xFE8D64 ← flutter_windows+0xF85A6F`）。
- 典型大额事件：`t=42.25 tid=1252624 16.03 MiB base=0x14113030000`、`16.02 MiB base=0x14114040000`（Flutter/ntdll 路径）；`t=42.26 16.00 MiB base=0x1416B75F000`、`t=42.27 21.38 MiB`（dxgmms2/dxgkrnl/d3d11/nvwgf2umx）。

## 5. 已验证 / 推断 / 未验证

- **已验证**：ETL 完整转换（1,733,352 事件、485,550 带栈、570 跳过、`EventsLost=0`、`HasCallStacks=True`）；PID 1253676 = fluxlog.exe；step01 窗口总量/线程/模块链/大额事件读数（上述数字均来自 `logs\etl-window-step01-nosym.txt`）；时间轴由 `native-s1-etw.txt` 与 `s1-waiter.txt` 互证（`SAMPLE pre_switch` 的 time= 是 Sample 起始、CIM 慢查询约 42 s）。
- **推断**：`dxgmms2/dxgkrnl/d3d11/nvwgf2umx` 链为 NVIDIA D3D11 驱动在切页时申请 GPU 资源（纹理/画布类）；`flutter_windows` 链为引擎/Dart 侧 VirtualAlloc（含两条 16 MiB 大块，可能是栅格/图像缓冲）；未做函数级符号/堆快照对照，不能断言具体函数或对象。**与 S2 存在未解释张力**：S2 快照级 pre→step01 dCommit 软件渲染仅低约 5 MiB（83.81 vs 78.70），~16 MiB 差落在 step01→t0（18.51 vs 7.71）；S1 归给 dxgmms2/dxgkrnl/d3d11/nvwgf2umx 的 63.84 MiB 在软件渲染下是否仍出现未验证，两者不可互证。
- **未验证 / 未做**：函数级符号（`SymbolReader` 走 `srv*...*https://msdl.microsoft.com/download/symbols` 卡住 >1 分钟、symcache 0 文件被杀；可改用 curl 预取 PDB 或裁剪模块重试）；`app.so` Dart 帧未符号化；WSPrivate 驻留页归因（VirtualAllocation profile 只记 commit，不记 resident）；1.2.29 上的 S1 重测；重新打包与安装版复验今日页空写修复；`reports\p0-single-instance-verify.ps1`；git 写。

## 6. 证据路径

- 详版报告：`reports\p3\s1\s1-decode-summary.md`
- 报告：`reports\p3\p3-report.md` §12 ｜ 台账：`docs\b81-ledger.md` §106 ｜ 前棒：`docs\handoff-p3-s4-fix-20270101.md`
- ETL：`reports\p3\s1\p3-s1-virtualalloc.etl`（396,361,728 B）；完整 ETLX：`reports\p3\s1\p3-s1-virtualalloc-full.etlx`（310,116,813 B）
- 工具与日志：`reports\p3\s1\tools\`（`P3EtlConvert.*` / `P3EtlAnalyze.*` / `P3EtlWindow.*` / `traceevent\` / `pkgs\` / `PerfView.exe` 残缺）；`reports\p3\s1\logs\`（`etl-full-convert.log`、`etl-survey.txt.convert.log`、`etl-survey.txt`、`etl-meta.txt`、`etl-big.txt`、`etl-valloc-full.txt`、`etl-window-step01-nosym.txt`、`etl-window-step01.txt.symbols.log`）
- 基线/waiter：`reports\p3\logs\native-s1-etw.txt`、`logs\s1-waiter.txt`
- 门禁：`reports\task51-gate\summary.txt`（`RUN_AT=2027-01-01 23:07:24`、`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=2210=EXPECTED`、attempts=1/retry=NONE、core 523/238/110/177、五 analyze `VERBATIM`、`VIOLATIONS=0`、`OUT_OF_SET=0`、`SITE_VERSION_CHECK=PASS`、`HEAD=ad6e28b`、`AHEAD=0`；控制台 `reports\p3\gate-s1decode-console.txt`；门禁跑完后仅文档文字回填（AGENTS.md 961,967→961,837 B），按 run stands 口径沿用）

## 7. 本轮工具坑（已写入 AGENTS.md §5 坑 345–348）

- TraceEvent 4.0.2 `ContinueOnError=true` 遇 `MemoryProcessMemInfoTraceData` 解析异常会整段中止而非跳过；用 `AddDispatchHook` 跳过该类型 + `ContinueOnError=false` 才能解全。
- `p2-baseline.ps1` 的 `SAMPLE ... time=` 在慢 CIM 查询之前取；本轮点击在 trace t≈42 s 而非日志 time= 的 17:23:07。
- PerfView.exe 从 GitHub Release 直连下载可能极慢（~1.2 MB/10 min）；NuGet TraceEvent 5.4 MB 秒下，配 .NET Framework csc 即可用；需补 5 个依赖 DLL + 绑定重定向 config。
- TraceEvent `SymbolReader` 走 msdl 符号服务器在本机卡死；curl 直连 msdl 正常。

## 8. 未获授权事项（本棒未做）

git add/commit/push/tag、重新打包/发版/站内替换、重跑会打扰用户实例的 `reports\p0-single-instance-verify.ps1`、安装系统软件（WPT/ADK）。

## 9. 下一棒建议

1. **打包 + 安装版复验（需用户当轮明确授权）**：重打包含今日页空写修复的新版本，安装后实测「切走今日页不再空写」（对照 `oplog`/`day_log.rev`/`lamport` 不变），再跑 `reports\p0-single-instance-verify.ps1` 与全量门禁（`-ExpectDesktopTests 2210`）。
2. 可选：S1 函数级符号补全（curl 预取 ntdll/dxgmms2/dxgkrnl/d3d11 PDB 到 `reports\p3\s1\tools\symcache`，重跑 `P3EtlWindow.exe ... resolveSyms=1`）。
3. 可选加固：真实切日期链路端到端用例；并发写竞态串行队列。
4. 仍挂账：pagesframe `maps-*.txt`；Android 1.2.29 未重建；B137 / B138 排队（`docs\b137-spacing-plan.md`）。

## 10. 一句话接力 prompt（直接复制）

读 `F:\soft\00selfmade\fluxlog\AGENTS.md`（§5 坑 345–348、§7.75）、`F:\soft\00selfmade\fluxlog\docs\b81-ledger.md` §106、`F:\soft\00selfmade\fluxlog\docs\handoff-p3-s1-decode-20270101.md`，自行掌握背景目标进度，按该 handoff §9 推进下一棒（先等用户授权再重新打包并在安装版复验今日页空写修复、重跑 `reports\p0-single-instance-verify.ps1` 与全量门禁）；控制器不改 `apps/**`/`packages/**`，证据写文件，收口更新 handoff、台账与 AGENTS.md 快照，未获授权不做 git 写/分发/重打包。
## 订正（2027-01-01 S1 符号补全轮）
- 上文「函数级符号未解析 / `SymbolReader` 走 msdl 卡住 >1 分钟、symcache 0 文件」是症状，不是根因：实测为四层叠加 ——（1）.NET Framework `HttpWebRequest` 访问 msdl 302 转发的 Azure blob 时 TLS `WriteHeaders` 反复 `SocketException 远程主机强迫关闭了一个现有的连接`（单模块探针 73.0 s、`namedAddr=0/997`；curl 同 URL 正常）；（2）本地打开 PDB 缺 `System.Memory 4.0.2.0`；（3）缺 DIA `msdia140.dll`（需 `<exe 上级>\native\amd64\msdia140.dll`）；（4）`TraceCodeAddress.FullMethodName` 只返回裸函数名（无 `模块!` 前缀）。
- 预取 9 个微软 PDB（35,254,272 B，`reports\p3\s1\tools\symcache`）并补 `System.Memory.dll`（nuget `system.memory 4.6.3` netstandard2.0）+ `reports\p3\s1\native\amd64\msdia140.dll` 后，同一窗口 `P3EtlWindow.exe ... 1 symcache` 以仅本地缓存、阻断网络方式 **0.9 s** 完成符号化（`logs\etl-window-step01-sym.txt`），`WIN_ALLOC cnt=97 bytes=115,302,400` 不变。
- 新增函数级结果：58% GPU 链 = `dxgmms2.sys!VIDMM_RECYCLE_HEAP::Allocate ← VIDMM_GLOBAL::CommitLocalBackingStore ← dxgkrnl.sys!DxgkCreateAllocation ← d3d11!NDXGI::CDevice::AllocateCB ← nvwgf2umx+偏移`；42% Flutter 链 = `ntdll!RtlpHpAllocVirtBlockCommitFirst / kernelbase!VirtualAlloc2`；另有 2×1.00 MiB 线程栈 `kernel32!CreateThreadStub → PspCreateThread → RtlCreateUserStack`。`nvwgf2umx.pdb` 与 `flutter_windows.dll.pdb` 在 msdl 均 404，仍为模块+偏移 ⇒ 口径是**微软模块部分符号化**。详见 `docs\handoff-p3-s1-symbols-20270101.md` 与 `reports\p3\s1\s1-symbols-summary.md`。
