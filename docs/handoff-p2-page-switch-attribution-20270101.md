# P2 第一步交接：切页内存归因（不取帧切页对照 + VMMap/VirtualQueryEx 地址空间差分）

日期 2027-01-01 ｜ 控制器（root）+ worker 子会话 `mvs_5cc06cca3e7343989c9378a84cabb4a4`（写集仅 `reports\p2\**`）｜ **零 git 写、零产品代码改动、零版本抬升、零安装包重打、零站内/tag/Release**

## 1. 背景与目标

- 用户当轮指令（要点）：先完整阅读 `AGENTS.md`、`docs\b81-ledger.md` §100–§101、`docs\handoff-p1-memory-baseline-20270101.md`、`docs\handoff-p0-update-install-20270101.md` 与 `reports\p1\p1-report.md`；组织 worker 子会话按 `reports\p1\p1-report.md` §5 第 4 条推进 **P2 第一步**——①不取帧切页对照（分离 `PrintWindow` 副作用）；②巡检前后 `VirtualQueryEx`/VMMap 地址空间分类差分，归因切页后 WSPrivate **+36.5 MiB** 增量与 **468 MiB** 提交；收口更新 handoff + `docs\b81-ledger.md` + `AGENTS.md` 快照；未获当轮授权不做 git 写/分发/重打包。
- 被测版本：已安装 Release **1.2.28+26**（`D:\Program Files\fluxlog\fluxlog.exe`，490,496 B，sha16 `03A17757B82BF71C`；本轮结束复核不变）。
- 隔离：被测实例一律 `CreateDesktopW` 新建后台桌面 + 独立 `--data-dir`（数据来自用户活库只读副本）；每轮只读记录 `PREEXISTING_FLUXLOG_PIDS`（三轮均 943732），结束只杀自己的 PID，复核 `POST_FLUXLOG_PIDS=943732`；用户实例全程只读未触碰。除 pagesframe 对照的 12 次显式取帧外全程 `FRAME_CALLS=0`。

## 2. 核心数据（全部回读自 `reports\p2\logs\*.txt` 与 `reports\p2\p2-report.md`）

### 2.1 进程级三跑对照（Release 1.2.28+26，默认 GPU 渲染，DPI 168，t600 真等满 10 分钟）

| 运行 / 时点 | WorkingSetPrivate | WS | 提交 PrivateMemorySize64 | 取帧次数 |
|---|---|---|---|---|
| 冷启动 t600（`native-cold.txt`，PID 无帧） | 102.04 MiB（106,999,808 B） | 165.29 MiB（173,322,240） | 469.63 MiB（492,441,600） | 0 |
| 不取帧切页 pre_switch（`native-noframe.txt`） | 102.54 MiB（107,515,904） | 165.41 MiB（173,441,024） | 470.07 MiB（492,904,448） | 0 |
| 不取帧切页 page_t0 | 138.12 MiB（144,830,464） | 202.49 MiB（212,328,448） | 540.54 MiB（566,800,384） | 0 |
| 不取帧切页 page_t600 | **138.35 MiB（145,072,128）** | **203.03 MiB（212,889,600）** | **540.51 MiB（566,763,520）** | 0 |
| 取帧切页 page_t0（`native-pagesframe.txt`） | 142.32 MiB（149,225,472） | 206.65 MiB（216,686,592） | 546.73 MiB（573,292,544） | 12 |
| 取帧切页 page_t600 | **142.57 MiB（149,491,712）** | **207.25 MiB（217,321,472）** | **546.70 MiB（573,259,776）** | 12 |

- **切页净增量（noframe t600 − cold t600）= WSPrivate +36.31 MiB / WS +37.73 MiB / 提交 +70.88 MiB**；与 P1 实测（+36.50 / +37.50 / +57.91，P1 带取帧探针）WSPrivate 一致（差 0.19 MiB），表明该增量可复现、与 `PrintWindow` 无关。
- **取帧贡献（pagesframe t600 − noframe t600）= +4.21 WSPrivate / +4.23 WS / +6.20 提交 MiB**，仅占切页 WSPrivate 增量的约 12%（4.21/36.31）；其余 88% 与取帧无关。只做内存量测继续用 `-NoFrame` 是正确选择。
- 注：P2 冷启动比 P1 基线（101.09 / 164.16 / 468.09）高 0.95–1.54 MiB，属运行间噪声；P2 noframe 相对 P1 pages 的提交多 14.52 MiB 而 WSPrivate 仅多 0.77 MiB，推断为环境/热 cache 方差。

### 2.2 地址空间（VirtualQueryEx 分类差分，`p2-addrspace.ps1` / `p2-diff-all.ps1`）

- **冷启动 t0 构成**：VAD 总提交 **869.54 MiB** = PRIVATE 432.71（298 区，常驻 97.79） + IMAGE 325.79（735 区，常驻 60.84） + MAPPED 111.03（78 区，常驻 6.14）；reserve 5323.31 MiB。两块 60.94 MiB 匿名 PRIVATE RW 大块常驻为 0。
- **冷启动 t0→t600**：仅 +348,160 B 提交，常驻 +0.49 MiB，无泄漏。
- **切页 pre_switch→page_t0**：`dcommitBytes +107,294,720`（+102.32 MiB）、`dcommitResident +38,887,424`（+37.09 MiB）。
  - 按类型：PRIVATE dBytes +73,691,136 / dRes +37,314,560；MAPPED dBytes +33,603,584 / dRes +1,306,624；IMAGE dBytes 0 / dRes +266,240。
- **常驻增量归因（ALLOC_DIFF）**：Top9 全部为 PRIVATE 匿名（`file=` 为空），dRes 合计 38,371,328 B = 总常驻增量 38,887,424 B 的 **98.67%**；top1 `allocBase 0x268DB1D0000` +16,777,216 B（16.0 MiB），top2 `0x268EAAD0000` +8,015,872 B（7.65 MiB）。
- **映射（MAP_NEW / MAP_GONE）**：切页新增 3 个字体映射（msyh.ttc 19,705,856 / seguiemj.ttf 12,935,168 / segoeui.ttf 962,560，共 32.05 MiB 提交字节、常驻仅 0.20 MiB）；`MAP_GONE=0`；IMAGE 镜像 99 条 / 341,614,592 B 前后不变，**无新 DLL**。字体总表 17→20 个 / 常驻 +0.78 MiB ⇒ 字体不是切页常驻增量来源。
- **逐页轨迹**：最大为 step01 inbox（+33.00 MiB WS / +51.93 Private / +87.88 MiB commit），step06 learning +4.88 WS / +20.13 Private，step07 calendar −9.65 WS；非单调无泄漏；`page_t0→page_t600` 常驻 +0.54 MiB、提交 −0.03 MiB。
- **口径差**：`PrivateMemorySize64` 比 VAD PRIVATE 提交恒定多约 36.6–36.8 MiB（cold-t0 36.59 / page_t0 36.78），推断为记账口径差（COW / 页文件私有提交 / 内核记账），非测量误差；报告两口径并列，勿混用。

### 2.3 归因结论（证据强度分档）

- **实测（M1–M8，可回读）**：切页增量可复现（+36.31 WSPrivate）；DLL/镜像集合不变；图体提交增量落在匿名 PRIVATE（70.28 MiB 提交 / 35.59 MiB 常驻）与 3 个字体映射（32.05 / 1.25）；Top9 匿名分配组占常驻增量 98.67%；增量集中在 step01 inbox 且非单调、10 分钟持平；取帧代价 +4.21/+6.20 MiB；冷启动无泄漏。
- **推断（I1–I5，无调用栈/分配器证据）**：
  - I1：匿名 PRIVATE 增量来自应用/引擎运行时按需分配的匿名私有内存（Flutter/Dart 堆、引擎图层/画面缓冲、系统分配器 arena），非字体/镜像/取帧；未定位到具体组件。
  - I2：PRIVATE 提交增长 70.28 MiB 中约 34.7 MiB 是"已提交未常驻"（含 21.38 / 15.25 MiB 两块 resident=0 新增 RW 匿名区），推断为预留/批量提交的堆或缓冲。
  - I3：`PrivateMemorySize64` 与 VAD PRIVATE 提交的 ~36.7 MiB 恒定差为记账口径差。
  - I4：P1/P2 心跳级差异为运行间/环境方差。
  - I5：切页运行改写了数据副本 WAL（noframe `D52CDD8D…`、pagesframe `8C90E91E…`），cold 运行 db/wal 不变；推断切页巡检触发 SQLite 写入/checkpoint，未深查。
- **未验证（U1–U5）**：
  - U1 匿名 PRIVATE 增量属哪个组件（Flutter engine / Dart heap / sqlite3.dll / 系统分配器）——未采 ETW（VirtualAlloc/Heap），Release 无 Dart VM Service，未取堆快照。
  - U2 `noframe-sw`（`--enable-software-rendering`，Run C）未跑：`SKIP x-sw-t600-vs-noframe-t600 missing=noframe-sw-page_t600`（`DONE_PAIRS=17 SKIPPED_PAIRS=1`，非脚本报错）；GPU 驱动映射（nvwgf2umx / vgpucomp / d3d10warp 占 IMAGE 提交大头）与软件渲染差异无数据。
  - U3 noframe 首次尝试（PID 1153184）在 T0 后约 1.5 s 退出，未复现。
  - U4 WAL 改写未深查。
  - U5 pagesframe 的 `maps-*.txt` 未单独导出（其 TYPE 数据来自 `diff-x-frame-t600-vs-noframe-t600.txt` 与 `per-step.txt`）。

## 3. 是否改产品代码

**暂不建议改产品代码。** 理由：①增量主体是 9 个匿名 PRIVATE 分配组，目前只归因到"匿名私有内存"一层，无组件级证据；②已排除泄漏形态（t0→t600 与冷启动都持平 ≤0.5 MiB、逐页非单调）；③先做低成本组件归因（S1）定位 top1/top2 分配组调用栈，再决定是否改产品侧（首屏建页对象、图片预加载策略等）。任何 `apps/**`/`packages/**` 改动仍须走 worker 子会话（R1）。

## 4. 下一阶段目标（优先序，来自报告 §8）

1. **S1 分配归因（优先）**：noframe 切页到 step01 inbox 时抓 ETW（Kernel-Heap / VirtualAlloc 栈，WPR/PerfView），把 dRes top2 组（0x268DB1D0000 +16 MiB、0x268EAAD0000 +8 MiB）对应到调用栈/模块；或仅在诊断用 profile/debug 构建上用 Dart VM Service 做堆对比（不改 Release 包）。
2. **S2 补 Run C `noframe-sw`**（`--enable-software-rendering`，脚本已支持）：量软件渲染 vs GPU 路径的 IMAGE/PRIVATE 差异；如需帧路径完整映射表再补导出 pagesframe 的 `maps-*.txt`。
3. **S3 回退/复测**：同数据副本再复测 2 次（冷启动 → 直点 inbox）确定方差，再评估"首屏一次性分配是否可削减"。
4. **S4 SQLite/WAL 行为核对**（低优先）：解释切页触发 WAL 改写，确认是否影响切页后 SQLite 连接缓存的内存。
5. 其他待办（承 P1）：线程审计（WeType Dll 装载/线程对照）保留；字体子集化仍定位为"减安装包"独立任务。

## 5. 证据路径与产物清单（全部在 `reports\p2\` 内）

- 脚本（纯 ASCII / CRLF / 无 BOM）：`reports\p2\p2-copy-data.ps1`（4,493 B）、`reports\p2\p2-addrspace.ps1`（37,382 B）、`reports\p2\p2-baseline.ps1`（42,177 B）、`reports\p2\p2-diff-all.ps1`（8,025 B）。
- 报告：`reports\p2\p2-report.md`（38,279 B / 392 行 / LF-only）§0–§10。
- 日志 `reports\p2\logs\`（33 个 `.txt`）：正式 `native-cold.txt` / `native-noframe.txt` / `native-pagesframe.txt`；失败归档 `noframe-failed-1536.txt`；诊断 `_retry-pages.txt`；smoke `_smoke-cold.txt` / `_smoke-pages.txt`；数据副本 `copy-data.txt`；差分 `diff-all-summary.txt`、`diff-cold-t0-to-t600.txt`、`diff-noframe-pre-switch-to-page-t0.txt`、`diff-noframe-page-t0-to-t600.txt`、`diff-noframe-step10-to-home.txt`、`diff-noframe-seq-01-inbox-prev.txt` … `diff-noframe-seq-10-today-prev.txt`、`diff-x-cold-t0-vs-noframe-pre-switch.txt`、`diff-x-cold-t600-vs-noframe-page-t600.txt`、`diff-x-frame-t600-vs-noframe-t600.txt`（共 17 对 + 1 对 SKIP）；映射 `maps-cold-t0.txt` / `maps-cold-t600.txt` / `maps-noframe-pre_switch.txt` / `maps-noframe-page_t0.txt` / `maps-noframe-page_t600.txt`；逐页 `per-step.txt`。
- 快照 `reports\p2\snaps\`（46 个 `.txt` + `_diag\` 13 个）：正式 `cold-t0` / `cold-t600` / `noframe-pre_switch` / `noframe-step01-inbox` … `noframe-step10-today` / `noframe-page_t0` / `noframe-page_t600` / `pagesframe-*` 对应；诊断 `_diag/rf-*`；自检 `_selftest*`；`smoke-*`。
- 帧 `reports\p2\frames\pagesframe\`（12 个 PNG，各 19,008 B，空白帧 `distinct=1`）。
- 数据副本 `reports\p2\data\`（`cold`、`noframe`、`noframe2`、`pagesframe`、`noframe-sw`、`_smoke`、`_verify`；共 26 文件）。
- 复现命令见 `reports\p2\p2-report.md` §9.2（已执行勿重复跑）。

## 6. 工具坑与偏差（写进后续脚本/交接参考）

1. noframe 首次尝试 PID 1153184 在 T0 后 ~1.5 s 退出（`logs\noframe-failed-1536.txt`，10 步全 `posted=False`，Windows 事件日志无崩溃、原因未复现）；诊断重试改写 `data\noframe` 的 WAL 后改从 `data\cold` 字节复制出 `data\noframe2` 重跑成功（两份原始 db 哈希同为 `B3FCE3092E93BAF1` / wal `498D68D95D91534B`）。
2. 切页运行改写数据副本 WAL（noframe 后 `D52CDD8DC052638E`、pagesframe 后 `8C90E91E3D1ED06C`、诊断重试 `17B8BF2FD72F230B`），db 大小 708,608 B 不变；cold 运行前后不变 ⇒ 下阶段若要同源对照，每跑都用干净副本（`p2-copy-data.ps1`）。
3. CIM 查询偶发超长：`Win32_PerfFormattedData_PerfProc_Process` 热身 18,925–26,214 ms，单次查询 `PERF_MS` 最高 57,146 ms（noframe t600），`Win32_Process` children 偶发 10–23 s；导致快照 `META time` 晚于 `SAMPLE time` 数秒至 ~23 s（两份时间如实保留，未做对齐修正）。
4. 小间隔诊断 `-IdleSecs 10` 会让 `page_t10` 看起来超时（`elapsedSec=23.5`，因 page_t0 的 Sample 内 CIM 约 23 s 把 deadline 吃掉）；600 s 正式三跑 t600 `elapsedSec` 为 600.4 / 600.1 / 600.3，正常。
5. 后台桌面 PrintWindow 取帧全空白（`ok=True bytes=19008 w=2496 h=1563 distinct=1`），只能作"取帧路径被调用"证据，不能作渲染证据。
6. 跨运行差分不能做 REGION 级匹配（基址不同）：`REGION_DIFF_SKIPPED`，`DIFF_SUMMARY` new/gone/changed 为 −1；跨运行只比 TYPE/CAT/MAP + Top 榜。
7. `maps-*.txt` 头部 `time=` 为差分生成时刻（16:07:12）不是快照采集时刻；各快照时刻见 `snaps/*.txt` 的 `META time=` 与 `per-step.txt`。
8. C# 内联 `VirtualQueryEx` 变量名冲突；PowerShell 变量大小写不敏感，差分循环 `$b`/`$a` 覆盖 `$A`/`$B` 哈希表致 null（改 `$ma`/`$mb`）；`[int]$NoFrame` 对 SwitchParameter 转换抛错（用 `.IsPresent`）；运行中读被占用 `fluxlog.db` 哈希需共享读容错；相对路径写被安全策略拦截需绝对路径。
9. `PrivateMemorySize64` 与 VAD PRIVATE 提交口径差 ≈36.6 MiB（见 §2.2），报告同时给两种口径，勿混用。

## 7. 已验证 / 推断 / 未验证汇总

- **已验证（运行时产物，控制器独立回读）**：三份 `native-*.txt` 的 t600 数值与上表一致；`FRAME_CALLS=0/0/12`、`POST_FLUXLOG_PIDS=943732`；exe sha16 仍 `03A17757B82BF71C`；系统仅剩 fluxlog PID 943732；`reports\p2\*.ps1` 全部 `nonascii=0 / lfonly=0 / bom=False`；`reports\p2` 未出现在 `git status --porcelain -uall`（被 gitignore）；`apps/**`、`packages/**`、`docs/**`、`AGENTS.md`、`release/**` 由 worker 零改动；零 git 写。
- **推断**：§2.3 I1–I5。
- **未验证**：§2.3 U1–U5；S1–S4 尚未开工；产品代码未改，切页增量削减方案未评估。

## 8. 真源

- 台账 `docs\b81-ledger.md` §102 ｜ 交接 `docs\handoff-p2-page-switch-attribution-20270101.md` ｜ 报告 `reports\p2\p2-report.md` ｜ 脚本/日志/快照 `reports\p2\*` ｜ 门禁补丁 `reports\p2\gate-backup\`（见下）｜ 前任交接 `docs\handoff-p1-memory-baseline-20270101.md` ｜ 调查原文 `docs\process-memory-investigation-20270101.md` | 全量门禁真源 `reports\task51-gate\summary.txt` ｜ AGENTS.md §7.71

## 9. 全量门禁

- 已登记门禁 `$patterns` 新增 `'docs/handoff-p2-*'`（备份 `reports\p2\gate-backup\task51-gate.ps1.bak-before-p2`；补丁脚本保持 ASCII / CRLF / 无 BOM，`PARSE_ERRORS=0`）。
- `reports\task51-gate.ps1 -ExpectDesktopTests 2201` ⇒ **`GATE_VERDICT=PASS / GATE_FAILURES=0`**，真源 `reports\task51-gate\summary.txt`（3,926 B / sha16 `961356154A513111` / `RUN_AT=2027-01-01 16:33:00`）：desktop 2201（attempts 1 / retry NONE）、core 523/238/110/177、五 analyze `VERBATIM`、`VIOLATIONS=0 / OUT_OF_SET=0 / GATE_EXCLUDED=8 / STATUS_LINES=12`、`HEAD=d028478 / AHEAD=0`、`PS1_SCANNED=1010 / PS1_ASCII_VIOLATIONS=0`、`SITE_VERSION_CHECK=PASS`（`SITE_PKG=fluxlog-Setup-1.2.28.exe`）、`CACHE_TRIM_RESULT=OK`。控制台 `reports\p2\gate-p2-console.txt`，副本 `reports\p2\gate-p2-summary.txt`。
- 说明：门禁启动在模式登记与本文档落盘之后；`docs\b81-ledger.md` §102 / `AGENTS.md` §7.71 正文在门禁运行期间及结束后追加，仅文档文字（同属允许写集），未改代码/配置/判据。
