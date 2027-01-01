# P1 交接：FluxLog 内存量测基线（冷启动静置 10 分钟 / 切页后静置 10 分钟 + Dart/字体/drift/常驻页面剖面）

日期 2027-01-01 ｜ 控制器（root）+ worker 子会话 `mvs_b292346acf7c4a34be9f64f468fef675`（写集仅 `reports\p1\**`）｜ **零 git 写、零产品代码改动、零版本抬升、零安装包重打、零站内/tag/Release**

## 1. 背景与目标

- 用户当轮指令（要点）：确认 P0 收口后按 `docs\process-memory-investigation-20270101.md` §2 推进 P1（内存量测）：组织 worker 子会话，先建「冷启动静置 10 分钟 / 切页后静置 10 分钟」基准（DevTools 采样 Dart heap、`imageCache.currentSizeBytes`、字体加载、drift 缓存、常驻页面），拿到数据后再决定 P2。
- 被测基线版本：已安装并复验过 P0 的 Release **1.2.28+26**（`D:\Program Files\fluxlog\fluxlog.exe`，490,496 B，sha16 `03A17757B82BF71C`，与构建树一致）。测量期间用户实例 PID 943732 全程只读未触碰；测试实例全部在 `CreateDesktop` 后台桌面 + 独立 `--data-dir` 副本（活库 `fluxlog.db`+WAL 只读拷贝，`PRAGMA integrity_check=ok`），结束后全部已终止（`POST_FLUXLOG_PIDS=943732`）。

## 2. 核心数据（全部来自 `reports\p1\p1-report.md` 与 `reports\p1\logs\*`）

### 2.1 原生进程基线（Release 1.2.28+26，默认 GPU 渲染，DPI 168）

| 指标（静置到 t10） | 冷启动 t10（PID 980312） | 切页后 t10（PID 990664） | 差值 |
|---|---|---|---|
| WorkingSetPrivate（任务管理器「内存」同口径） | **101.09 MiB**（106,004,480 B） | **137.59 MiB**（144,269,312 B） | **+36.50 MiB** |
| WorkingSet64 | **164.16 MiB**（172,138,496 B） | **201.66 MiB**（211,451,904 B） | **+37.50 MiB** |
| 提交 PrivateMemorySize64 | **468.09 MiB**（490,831,872 B） | **526.00 MiB**（551,542,784 B） | **+57.91 MiB** |
| 峰值 WS | 165.61 MiB | 217.48 MiB（巡检期） | +51.87 MiB |
| 线程 / 句柄 | 74 / 792 | 73–74 / 798–804 | ≈0 / +6～12 |
| 启动耗时（launch→窗口可见） | 3.115 s | 3.220 s | +0.105 s |

- 两轮在 t1 之后都平坦（波动 ≤0.65 MiB）：冷启动无持续增长/泄漏；切页增量**一次性抬升、10 分钟不回落也不继续涨**。
- 真等满 10 分钟：冷启动 `SAMPLE tag=t600 elapsedSec=600.3`；切页 `page_t600 elapsedSec=600.0`，10 次页面点击 `posted=True` 10/10；页面身份由 Debug 实例 `debugDumpApp` 校准 10/10（同一壳代码与坐标）。
- 已知偏差：后台桌面非活动桌面 `PrintWindow` 取帧空白（probe `distinct=1`）；pages 模式 `Capture-Frame` 未建 `frames\release-pages\` 子目录导致 11 次保存失败、`frames\` 为空（不影响内存采样）；`PrintWindow` 调用副作用未量化。CIM 首次查询慢导致 t0 偏晚 9–10 s、page_t10 落盘时间晚 ~35 s（`Get-Process` 读数在目标时刻）。

### 2.2 Dart/Flutter 侧剖面

- **Dart 堆（Profile/AOT 构建，接近 Release）**：首页 heapUsage **27.55 MiB** / capacity 32.30 MiB；巡检回首页 **28.25 MiB**（+0.70 MiB）；GC 后 27.88 MiB；externalUsage 27–32 KiB。Debug/JIT 数字（155.58 → 210.34 → GC 后 180.04 MiB）仅对照，不可当 Release 值；Release 无 VM service，Dart 堆未直接测得（Profile AOT 近似）。
- **`imageCache`（debug `evaluate` 实测，靠 `flutter attach --debug-url ... --no-dds` 注册编译服务后可用）**：`currentSizeBytes=65,536`（64 KiB）、`currentSize=1`、`liveImageCount=1`、`pendingImageCount=0`、`maximumSizeBytes=100 MiB` 默认；巡检前后不变。
- **字体（`QueryWorkingSetEx` 实测）**：均为文件共享映射页，**不计入 WorkingSetPrivate**。冷启动映射 73.0 MiB / 常驻 2.13 MiB（CJK 1.47：NotoSansSC 常驻 1.18 MiB、NotoSerifSC 0.29 MiB）；切页后映射 105.05 MiB / 常驻 2.93 MiB（CJK 2.13，全部字体仅 +0.79 MiB）。⇒ **不支持「中文全量字体是常驻私有内存大头」假设**；子集化收益在安装包体积/映射地址空间，不在内存。
- **drift**：`StreamQueryStore` 只保留有监听者的流（最后监听取消后下一事件循环移除），运行时仅 12 条 `QueryStream`（浅 <2 KB）；`cachePreparedStatements=true`（原生内存未测，条目有界）。
- **常驻页面**：`app.dart:429-461` 用 `switch` 替换子树（无 IndexedStack/路由栈）；debug `debugDumpApp` 每页仅 1 个页面 widget，巡检后 `today:1`，无旧页残留；12 个根 Riverpod provider 常驻（小）。

## 3. Top 清单与对 P2 的建议（基于数据）

- 占用 Top：① 原生进程常驻（冷启动 WSPrivate 101.1 MiB / 提交 468.1 MiB；切页后 137.6 / 526.0 MiB，切页保留增量 +36.5 WSPrivate / +57.9 提交，内部构成未拆解）；② AOT Dart 堆 ~28 MiB；③ 字体映射地址空间 73→105 MiB 但常驻共享页仅 2.1–2.9 MiB；④ 图片 64 KiB、drift 流 ~几 KB、常驻页面恒 1 —— 都不是大头。
- **切页增量归因**：字体常驻 +0.79 MiB、Dart 堆 +0.70 MiB、imageCache/drift 不变 ⇒ 余额 ~35 MiB WSPrivate / ~58 MiB 提交在原生侧（候选：Skia 字形/图集与私有缓存、GPU/ANGLE 表面与命令缓冲、引擎/DLL 私有提交、SQLite prepared statement 原生内存）+ `PrintWindow` 探针副作用未分离。
- **P2 推荐（不按原 P2 优先级盲改）**：
  1. **不建议先做字体子集化省内存**（私有贡献 ≈0；可另立「减安装包」任务）；
  2. **不建议做 imageCache 上限**（64 KiB）；
  3. **暂缓页面懒加载/autoDispose 大改**（恒 1 页、无残留、Dart 堆 +0.7 MiB）；
  4. **优先做「原生内存拆解 + 切页增量归因」**：先做一次**不取帧**切页对照分离 `PrintWindow` 副作用；再对巡检前后做 `VirtualQueryEx`/VMMap 地址空间分类差分（私有匿名提交 vs 镜像 vs 映射）+ 默认 GPU vs `--enable-software-rendering` 对照；提交 468.1 MiB 成因同法拆解；
  5. 线程审计（P2-5）保留待办：需对用户实例只读模块列表（`wetype_tip*.dll` 是否加载）与「WeType 启用/停用」线程对照；
  6. 保留本轮基线为回归门槛（重跑前先把 `data\cold|cold` 换回干净 DB 副本）。

## 4. 已验证 / 推断 / 未验证

- **已验证（运行时产物）**：见 §2 全部实测数字，证据 `reports\p1\p1-report.md` 与 `reports\p1\logs\*`（时间 2027-01-01 12:59–13:39）；测试实例全部在后台桌面与独立数据目录运行、结束已清理，用户实例 PID 943732 前后一致未被触碰；Release 1.2.28+26 构建树 sha16 前后一致 `03A17757B82BF71C`；worker 写集仅在 `reports\p1\**`（git status 无 reports 条目，apps/packages/docs 无新增改动）；10 个 worker 脚本纯 ASCII/CRLF/无 BOM。
- **推断（未独立实测）**：Release 真实 Dart 堆 ≈ Profile AOT ~28 MiB（可能偏高，因含 VM service/profiling）；切页增量余额在原生侧（未拆解）；Prepared statement 原生内存 < 数 MB。
- **未验证**：切页增量中 `PrintWindow` 副作用占比；原生地址空间分类（VMMap/`VirtualQueryEx` 全量）；Skia 字形图集私有内存；降生/老生代分代堆；drift prepared statement 原生内存；96 线程 / WeType DLL 来源；切页 Release 逐页截帧（后台桌面 PrintWindow 空白 + 子目录缺陷）。
- **探针缺陷（已记录，不影响内存数据）**：pages 模式 `Capture-Frame` 只建 `frames\` 未建 `frames\release-pages\`，11 次保存 `ERR`、`frames\` 为空；重跑前建该子目录即可保存（后台桌面下仍空白）。

## 5. 下一阶段目标

1. 先按报告 §5 #4 做 P2 第一步：**不取帧切页对照 + VMMap/`VirtualQueryEx` 差分**，分离 `PrintWindow` 副作用并给切页增量与提交 468 MiB 归因；再据此决定是否改代码（R1：任何 `apps\**`/`packages\**` 改动仍须 worker 子会话）。
2. 线程审计：用户实例只读模块列表 + WeType 启用/停用对照。
3. 字体子集化若做，定位为「减小安装包」独立任务，不以省内存为名。
4. 未获当轮授权不做 git 写 / 安装包重打 / 站内发布 / tag / Release；B137-S1c/S2/S3/S4/S5/S6/B138 仍排队。

## 6. 本轮工具坑

- **VM service 表达式求值需要 `flutter_tools` 编译服务**：debug 构建直接起后 `evaluate` 报 `No compilation service available`；起后台 `flutter attach -d windows --debug-url=http://127.0.0.1:<port>/ --no-dds` 注册后 `evaluate` 可用（拿到 `imageCache` 读数）；`FLUTTER_ENGINE_SWITCHES=2` + `FLUTTER_ENGINE_SWITCH_1=vm-service-port=<port>` + `FLUTTER_ENGINE_SWITCH_2=disable-service-auth-codes=true` 可让非 release 构建开 VM service，无需 `flutter run`。
- **`getAllocationProfile` 的 `gc` 参数只能是省略或 `true`**；`gc=false` 被 VM 拒绝（`invalid 'gc' parameter: false`）。
- **跨进程 `PostMessageW` 到后台桌面窗口前不要 `CloseDesktop`**：关掉桌面句柄后返回 `False / err=1400 ERROR_INVALID_WINDOW_HANDLE`；保持句柄打开则 10/10 命中。
- **后台桌面（非活动桌面）`PrintWindow` 取帧为空白（distinct=1）**，不能作为页面身份证据；页面身份改用 debug 构建 `debugDumpApp`。
- **CIM `Win32_PerfFormattedData_PerfProc_Process` 首次/偶发查询可慢 10–35 s**（导致 t0 偏移）：采样前先热身一次查询或按 `Get-Process` 目标时刻读数。

## 7. 证据路径

- 报告真源 `reports\p1\p1-report.md`（38,753 B，235 行，占位符 0）
- 日志 `reports\p1\logs\native-cold.txt` / `reports\p1\logs\native-pages.txt` / `fontmap-release-{cold,pages}.txt` / `probe-desktop.txt` / `vmservice-debug.txt` / `profile-vm.txt` / `debug-dump-{home,after-tour}.txt`
- 脚本 `reports\p1\*.ps1`（10 个，ASCII/CRLF/无 BOM）｜ 数据副本 `reports\p1\data\{cold,pages,debug,profile}\fluxlog.db`
- 门禁登记补丁 `reports\p1\patch-gate-patterns-p1.ps1` ｜ 备份 `reports\p1\gate-backup\task51-gate.ps1.bak-before-p1` ｜ 全量门禁真源 `reports\task51-gate\summary.txt`
- 台账 `docs\b81-ledger.md` §101 ｜ 状态快照 `AGENTS.md` §7.70 ｜ 前任交接 `docs\handoff-p0-update-install-20270101.md`

## 8. 全量门禁（run#1 环境瞬时失败 → run#2 PASS）

- run#1 `RUN_AT=2027-01-01 13:55:10` FAIL：`desktop.test EXIT=1`（sqlite3 native-assets hook build.dart exit 1、stderr 空、COUNT=-1）与 `core_domain.analyze EXIT=1`（0 B 日志）；复核 core_domain/desktop analyze 与单测均 exit 0，属环境瞬时失败。摘要保留 `reports\p1\gate-p1-summary-run1.txt`。
- run#2 同树复跑 **`RUN_AT=2027-01-01 14:09:18` `GATE_VERDICT=PASS / GATE_FAILURES=0`**：desktop 2201（attempts 1）、core 523/238/110/177、五 analyze VERBATIM、`VIOLATIONS=0 / OUT_OF_SET=0 / PS1_ASCII_VIOLATIONS=0 / SITE_VERSION_CHECK=PASS / HEAD=d028478 / AHEAD=0 / CACHE_TRIM_RESULT=OK`。真源 `reports\task51-gate\summary.txt`，副本 `reports\p1\gate-p1-summary-run2.txt`，控制台 `reports\p1\gate-p1-console-run2.txt`。
