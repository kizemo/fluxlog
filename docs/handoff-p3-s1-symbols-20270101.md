# Handoff · P3 S1 函数级符号补全（2027-01-01）

## 0. 一句话
在 FluxLog P3 S1 归因上补齐**微软模块的函数级符号**：模型机预取 9 个微软 PDB 到本地缓存、修好 TraceEvent 的 System.Memory/DIA 依赖与本地缓存路径后，同一窗口（PID 1253676，t=41.5–44.8 s）0.9 s 内完成符号化，把 58% GPU 链落到 `dxgmms2.sys!VIDMM_RECYCLE_HEAP/VIDMM_GLOBAL::CommitLocalBackingStore → dxgkrnl!DxgkCreateAllocation → d3d11!NDXGI::CDevice::AllocateCB`，42% Flutter 链落到 `ntdll!RtlpHpAllocVirtBlockCommitFirst` / `kernelbase!VirtualAlloc2`，并识别 2 条 1.00 MiB 线程栈分配；`nvwgf2umx`（NVIDIA）与 `flutter_windows.dll` 在 msdl 404 仍只能模块+偏移。**口径 = 微软模块部分符号化，不是函数级归因完成。**

## 1. 背景与目标
- 前棒（`docs\handoff-p3-s1-decode-20270101.md`）已解出完整 ETLX（310,116,813 B / 1,733,352 事件）并把 step01 切页窗口的 109.96 MiB VirtualAlloc 归到两条模块链（GPU 58% / Flutter 42%），当时函数级符号未得，且把原因写成「SymbolReader 走 msdl 卡死」。
- 本轮用户指令：继续推进下一阶段任务，方向选择自动采用推荐方案（= handoff §9 第 2 项 S1 函数级符号补全）；收口用非技术语言简述进度和下一阶段目标。用户此前明确「暂不授权，保持现状」——重新打包/装机复验、`reports\p0-single-instance-verify.ps1`、git 写、WPT/ADK 安装均未做。

## 2. 已验证（实测）
### 2.1 模块 → PDB 身份（`reports\p3\s1\logs\etl-modules.txt`）
窗口栈涉及 11 个模块；`P3EtlModules.exe`（新工具）从 ETLX 读出 `PdbName/PdbSignature/PdbAge`。
### 2.2 PDB 预取（`logs\pdb-fetch2.txt`、`logs\pdb-fetch-big-final.txt`、`tools\symcache\**`）
- 9 个微软 PDB 总计 **35,254,272 B（33.62 MiB）**，布局 `symcache\<pdb>\<GUID大写N><age>\<pdb>`，收口复核 9 个文件前 24 字节均为 `Microsoft C/C++ MSF 7.00` 且字节数与 Content-Range 一致：ntkrnlmp 11,554,816 / kernelbase 12,570,624 / d3d11 3,338,240 / dxgkrnl 3,026,944 / ntdll 1,929,216 / kernel32 1,069,056 / dxgmms2 806,912 / DXCore 675,840 / win32u 282,624 B。
- msdl 特性：302 跳 Azure blob（需 `curl -L`）；单连接 9.5–30 KB/s，8 路分块约 180 KB/s；`-Z` 多 URL 时 `-r` 是全局选项（必须 `--next` 分隔每段范围，否则得到错位重复内容——本轮踩过并重下修复）；长连接会在 12 KB 处停摆，需换新 URL 单段重取或 `--speed-limit`。
- 404 实测：`nvwgf2umx.pdb`（NVIDIA 私有 PDB 路径）与 `flutter_windows.dll.pdb`（fluxlog 的 key `700A6C4746784832B977375A7747070C`；另有 wetype/dingding 实例）在 msdl 均 HTTP 404。
### 2.3 「卡死」真因四层（`tools\probe-symbols.log` 31,977 B + 本轮复现）
1. .NET Framework HTTP 栈访问 msdl 302 目标 Azure blob 时 TLS `WriteHeaders` 反复 `SocketException: 远程主机强迫关闭了一个现有的连接`（`P3SymProbe.exe` 单模块 win32u、全新缓存：73.0 s、namedAddr=0/997）；curl 同 URL 正常。注：该探针运行时同时缺 `System.Memory`/DIA（日志同时含两类异常），`namedAddr=0` 不能单独归因于网络，网络是并列阻塞之一。
2. 本地打开 PDB 缺 `System.Memory 4.0.2.0`（`PEFile.PEHeader` `FileNotFoundException`）；用 NuGet `system.memory 4.6.3` 的 `lib/netstandard2.0/System.Memory.dll`（程序集版本 4.0.2.0）+ bindingRedirect 解决。
3. 原生 PDB 需 DIA `msdia140.dll`（x64），TraceEvent 固定找 `<exe 上级>\native\amd64\msdia140.dll`：从 VS BuildTools `DIA SDK\bin\amd64\msdia140.dll` 复制到 `reports\p3\s1\native\amd64\msdia140.dll`（2,698,040 B）。
4. `TraceCodeAddress.FullMethodName` 只给裸函数名（无 `模块!` 前缀）：旧 `FrameStr` 判 `IndexOf('!')` 误弃全部已解析帧；改为 `Method != null` 时拼 `模块!函数`。
### 2.4 带符号窗口结果（`logs\etl-window-step01-sym.txt`）
- `SYM_RESOLVE_DONE sec=0.9`、`SYM_DONE modules=67 sec=0.9`、`.symbols.log` `exc=0`、`NET_BLOCKED=360`（fail-fast `LocalOnlyHandler` 阻断全部网络，只吃本地缓存）。注：`SYM_DONE modules=67` 为模块条目数（工具无条件打印 RESOLVED），实际仅 9 个预取 x64 微软 PDB 缓存命中出函数名，其余条目被阻断/未命中，不影响本窗口主栈。
- 总量与无符号版逐字一致：`WIN_ALLOC cnt=97 bytes=115,302,400 (109.96 MiB) stackless=0`；`freedByWinEnd=5.61 MiB freedLater=3.50 MiB stillLiveAtTraceEnd=66.82 MiB`；模块链 63.84/46.11/5.00/2.09/2.00/2.00/1.00/0.11 MiB 不变。
- GPU 链（58%）：`dxgmms2.sys!VIDMM_RECYCLE_RANGE::Commit ← VIDMM_RECYCLE_MULTIRANGE::Commit ← VIDMM_RECYCLE_HEAP::Allocate ← VIDMM_GLOBAL::CommitLocalBackingStore ← OpenLocalAllocation ← dxgkrnl.sys!DxgkCreateAllocation ← win32u!NtGdiDdDDICreateAllocation ← dxcore!D3DKMTCreateAllocation ← d3d11!NDXGI::CDevice::AllocateCB ← nvwgf2umx+偏移`（STACK#1 38.36 MiB，trace 末仍 live；STACK#2 21.38 MiB 走 `VidMmAllocateVirtualMemory ← VIDMM_RECYCLE_BLOCK::Allocate`）。
- Flutter 链（42%）：STACK#3/#4 16.03/16.02 MiB = `ntdll!NtAllocateVirtualMemory ← ntdll!RtlpHpAllocVirtBlockCommitFirst ← RtlpAllocateHeap ← RtlAllocateHeap ← flutter_windows+0xFE7D17 / +0xFE8D64`；STACK#5 3.50 MiB / #18 0.50 MiB = `kernelbase!VirtualAlloc2 ← ntdll!NtAllocateVirtualMemoryEx ← flutter_windows+0x8A3030 链`；STACK#12 0.98 MiB = `ntdll!RtlpFindAndCommitPages ← RtlpExtendHeap ← RtlpAllocateHeap`。
- 新识别线程栈：STACK#10/#11 各 1.00 MiB = `kernel32!CreateThreadStub ← kernelbase!CreateRemoteThreadEx ← ntdll!NtCreateThreadEx ← ntoskrnl!PspCreateThread ← PspAllocateThread ← PspSetupUserStack ← RtlCreateUserStack ← MmAllocateUserStack ← flutter_windows+0xFC1C02 链`。
### 2.5 文档订正
旧「`SymbolReader` 走 msdl 卡住 >1 分钟、symcache 0 文件」是症状描述不是根因；根因见 §2.3。`docs\b81-ledger.md` §106、`docs\handoff-p3-s1-decode-20270101.md`、`reports\p3\p3-report.md` §12、`reports\p3\s1\s1-decode-summary.md` 均已追加订正；`AGENTS.md` 坑 348 已改写并新增坑 349–350、§7.76。

## 3. 推断 / 未验证
- 推断：GPU 链是 NVIDIA D3D11 驱动经 `DxgkCreateAllocation` 做的本地 backing store 提交（VIDMM recycle heap）；Flutter 链是引擎堆（`RtlAllocateHeap`/`VirtualAlloc2`）分配，两条 1 MiB 是新建线程用户栈；**不能**定位到 Dart/Flutter 具体对象或函数（`flutter_windows`/`nvwgf2umx` 无符号）。
- 未验证：`app.so` Dart 帧；WSPrivate 驻留页归因；1.2.29 安装版重测 S1；与 S2 的 dCommit 张力（软件渲染下 63.84 MiB GPU 链是否仍出现未做对照）；微软模块其余未预取模块（ucrtbase/dwrite 等仅非顶级路径，缓存缺失时由 `LocalOnlyHandler` 阻断，属预期）。

## 4. 门禁（控制器亲跑）
- `reports\task51-gate.ps1 -ExpectDesktopTests 2210`（本轮仅文档 + `reports\p3\s1\**` 工具/日志，无源码改动）：RUN_AT=2027-01-02 00:10:48、GATE_VERDICT=PASS、GATE_FAILURES=0、DESKTOP_TESTS=2210（DESKTOP_EXPECTED=2210、DESKTOP_TEST_ATTEMPTS=1、DESKTOP_TEST_RETRY=NONE）、DESKTOP_DELTA=809、CORE_DATA_TESTS=523、CORE_DB_TESTS=238、CORE_DOMAIN_TESTS=110、CORE_SYNC_TESTS=177、五包 analyze 均 VERBATIM、VIOLATIONS=0、OUT_OF_SET=0、PS1_SCANNED=1016、PS1_ASCII_VIOLATIONS=0、SITE_VERSION_CHECK=PASS、HEAD=ad6e28b、AHEAD=0、CACHE_TRIM_RESULT=OK；真源 reports\task51-gate\summary.txt（3820 B，mtime 2027-01-02 00:10:48），控制台 reports\p3\gate-s1symbols-console.txt。

## 5. 未获授权事项（保持现状）
- git add/commit/push/tag；重新打包/发版/站内替换；`reports\p0-single-instance-verify.ps1`（会打扰运行中用户实例 PID 1266616）；安装系统软件（WPT/ADK）。均未做。

## 6. 证据路径
- 完整 ETLX：`reports\p3\s1\p3-s1-virtualalloc-full.etlx`
- 汇总：`reports\p3\s1\s1-symbols-summary.md`
- 模块清单：`reports\p3\s1\logs\etl-modules.txt`
- 下载日志：`reports\p3\s1\logs\pdb-fetch.txt`（首轮 302 无 -L 的失败记录）、`pdb-fetch2.txt`、`pdb-fetch-big.txt`、`pdb-fetch-big-final.txt`
- 符号日志：`reports\p3\s1\tools\probe-symbols.log`、`reports\p3\s1\logs\etl-window-step01-sym.txt.symbols.log`
- 最终输出：`reports\p3\s1\logs\etl-window-step01-sym.txt`
- 工具：`reports\p3\s1\tools\P3EtlModules.exe`、`P3EtlWindow.exe`（已改）、`P3SymProbe.exe`、`P3SymCheck.exe`、`_fetch_pdbs*.ps1`、`_fetch_big.ps1`、`_assemble_pdbs.py`、`_apply_sym_docs.py`
- 固有尾巴：`reports\p3\s1\native\amd64\msdia140.dll`（2,698,040 B）、`reports\p3\s1\tools\System.Memory.dll`（4.0.2.0）

## 7. 下一阶段建议（按推荐顺序）
1. **待用户授权**：重新打包含今日页空写修复的新版本 → 安装版复验（切走今日页 `oplog`/`day_log.rev`/`lamport` 不变）→ 跑 `reports\p0-single-instance-verify.ps1`（需用户不占用实例时）→ 全量门禁。
2. 如需继续消解 S2/S1 张力：在 1.2.29（或 1.2.28 软件渲染开关）按同一 S1 流程重采一次 ETL，对照 GPU 链是否仍现；或导出 `app.so` Dart 符号。
3. 挂账：pagesframe `maps-*.txt`、Android 1.2.29 未重建、B137/B138（`docs\b137-spacing-plan.md`）。
