# P3 收尾交接（2027-01-01，控制器单棒；S4 触发点定位 + S1 工具盘点 + 1.2.29 装机核对）

## 1. 本轮来源与范围

- 用户当轮指令（要点）：先完整阅读 `AGENTS.md`、`docs\b81-ledger.md` §101–§103、`docs\handoff-p3-memory-attribution-20270101.md`、`docs\handoff-release-1.2.29-20270101.md` 与 `reports\p3\p3-report.md`，按 `reports\p3\p3-report.md` §5 与 `docs\handoff-p3-memory-attribution-20270101.md` §5 推进 P3 收尾：**S1 调用栈归因**（WPA 打开 `reports\p3\s1\p3-s1-virtualalloc.etl` 或换 `Heap` profile 重采）、**定位 `day_log` upsert 触发点**、**需要时做 1.2.29 装机复验**；遵守控制器不改 `apps\**`/`packages\**`、证据落盘，收口更新 handoff + `docs\b81-ledger.md` + `AGENTS.md` 快照；未获当轮授权不做 git 写 / 分发 / 重打包。
- 写集：仅 `docs\handoff-p3-closeout-20270101.md`（本文件）、`docs\b81-ledger.md` §104、`AGENTS.md` §5/§7、`reports\p3\p3-report.md` §10、`reports\p3\gate-closeout-console.txt`。**零源码改动、零 git 写**。

## 2. 结论（先看）

1. **S4「day_log upsert」触发点已定位到死证**：不是 `ensureByDate`，而是**离开今日页（today）时 `ReviewSection.dispose()` 与 `MoodSection.dispose()` 无条件各落一次库**（空的复盘草稿 `saveReview` + 空的心态草稿 `saveMood`）。整轮巡检只在第 1 步（启动停在今日页 → 点 inbox 切走）产生 2 次写，正好对上 S4 的 2 条 oplog（lamport 401/402）、day_log rev 3→5、lamport 400→402。
2. **S1 调用栈归因未完成（本机缺解码工具，非流程问题）**：本机无 WPA / xperf / PerfView / cdb / windbg，`Windows Kits\10\Windows Performance Toolkit` 不存在；`tracerpt` 的 `-of` 仅接受 `CSV|EVTX|XML`（上一轮 `-of TEXT` 非法正是 `E_INVALIDARG` 的来源），且它只导事件不聚栈 ⇒ 无法给出模块/分配器归因。已决定**不**在无解码器的情况下重采 Heap（只会再占 ~396 MB 级磁盘），ETL 原样保留待工具就位。
3. **1.2.29 装机核对通过（只读）**：`D:\Program Files\fluxlog\fluxlog.exe` 已是 `1.2.29+27`（490,496 B / sha16 `08E618B975E48EE3` = 1.2.29 构建产物），且有该路径运行中的用户实例（PID 1266616，17:44:31 启动）。**未**重跑 `reports\p0-single-instance-verify.ps1`（避免打扰用户在用的实例），**未**在 1.2.29 上重测 P3 的 S1–S4 数值（沿用 1.2.28+26 口径）。
4. **发现一个真实产品缺陷（本棒按约束未改代码）**：今日页只读打开再离开 = 2 次空写（写库 + 2 条 oplog + lamport 推进 + 同步脏标）。修复方案与回归判据见 §3.5。

## 3. S4 根因：离开今日页的两个 dispose 空写

### 3.1 盘上证据（`reports\p3\logs\wal-rowdiff.txt`）

- `day_log` 行 `id=01a2ce9b-7467-787a-b09f-ec8b3ef29b31` / `date=2027-01-01`：`rev` 3→5、`updated_at` 1798769202284→1798789397090（内容列全空不变：learning/good/improve/controllable/uncontrollable/mood_note/next_action 都是 `''`、mood_1..8 全 NULL、mood_failed 0）。
- `oplog` 400→402 新增 2 条（`entity_table=day_log`，`entity_id` 同上，`op=upsert`，`created_at=1798789397091` 同一毫秒）：
  - 401 `payload={"learning":"","good":"","improve":"","controllable":"","uncontrollable":""}` ⇒ 复盘五段空写；
  - 402 `payload={"mood_failed":0,"mood_note":"","next_action":""}` ⇒ 心态空写。
- `sync_state.lamport` 400→402、`sqlite_sequence` seq 400→402。

### 3.2 代码链（行号为本轮盘上回读）

- `apps\desktop\lib\src\widgets\review_section.dart:114-127`：`dispose()` 在 `_seededLogId != null && _repo != null` 时**无条件** `unawaited(_persistTo(repo, logId))`；`:142-144` `_persistTo` 即 `repo.saveReview(logId, _draft)`，`_draft` 取三个输入框 + `_controllable/_uncontrollable`（都来自 `_seed`，未编辑时=库内原值）。
- `apps\desktop\lib\src\widgets\mood_section.dart:52-63`：`dispose()` 同样无条件 `unawaited(_persistTo(repo, logId))`；`:73-79` `_persistTo` 即 `repo.saveMood(logId, summary, nextAction: _nextAction.text.trim())`。
- 两个 `_persistTo` 都没有「与 seed 基线比对」的脏检查。
- `packages\core_data\lib\src\repositories.dart:297-317` `_patch` → `writeWithOplog`：每次 `saveReview`/`saveMood` 都打 `rev+1` + 插 1 条 oplog + 推 lamport ⇒ 两次调用正好 rev 3→5、2 条 oplog、lamport +2。
- **排除 `ensureByDate`**：`providers.dart:185-191` 的 `dayLogProvider` 先 `ensureByDate`，但 `repositories.dart:141-144` 在行已存在时直接返回不写；该行 `created_at=1798762624103` 早于本轮，预扫描已是 rev 3 ⇒ 本轮不由 `ensureByDate` 写。

### 3.3 时间线为什么恰好 2 次写

`p2-baseline.ps1` pages 模式启动后**首页就是今日页**（`$navTargets` 顺序 `inbox → habit_manager → blueprint → goals → projects → learning → calendar → mood → settings → today`，`:606-617`；`:823-836` 依次点击）。启动后今日页已挂载并 `_seed` 完毕（`dayLog` 数据到达时设 `_seededLogId`）；step01 点 inbox ⇒ 今日页卸载 ⇒ 两个 dispose 同毫秒各写 1 次。step10 再点回今日页只挂载（不写），随后进程退出，所以整轮只多这 2 条 —— 与 S4 证据完全吻合。

### 3.4 影响

- 纯巡检/离开今日页（用户一个字没打）⇒ 2 次 SQLite 写事务 + 2 条 oplog + lamport 推进 + `synced=0` 脏标；同步端会把这 2 条“内容与原来相同”的空写当变更传输/回放。WAL 被改写、S4 现象由此而来（不是 checkpoint 维护、不是后台任务）。
- 反向也有浪费：`mood_section`/`review_section` 的 `_persistTo` 写的是内存里再拼的 summary，空写还可能把 `next_action` 之类字段重写（值相同，但同步日志多一条）。

### 3.5 修复方向（下一棒，须 worker + 当轮授权；本棒未改）

1. 两个 widget 在 `_seed` 时存一份基线（5 段文本 / mood 列 JSON），`dispose()` 前与基线比较，**无变化不写**；`_persistTo` 也只在有变化时调用（含 700 ms 防抖回调）。保留「关窗/切页前把真改动冲掉」的原意（`review_section.dart:117` 注释）。
2. 回归判据（必须判别性）：新建数据副本 → 启动到今日页 → 直接切 inbox → 断言 `oplog` 行数不变、`day_log.rev` 不变、`sync_state.lamport` 不变；再在复盘框输入 1 字 → 切走 → 断言恰好 1 条 oplog（且 payload 只含新值）。现有「关窗不丢字」测试须仍绿。
3. 涉及文件：`apps\desktop\lib\src\widgets\review_section.dart`、`mood_section.dart`（必要时 + 测试文件）。需走 worker 子会话，控制器只审写集/门禁。

## 4. S1 调用栈归因：本轮盘点与结论

- 本机工具现状（本轮盘上回读）：`wpa` / `xperf` / `perfview` / `cdb` / `windbg` = **缺失**；`C:\Program Files (x86)\Windows Kits\10\Windows Performance Toolkit` 不存在；`tracerpt.exe` = `C:\WINDOWS\system32\tracerpt.exe`；`wpr.exe` = 10.0.26100 CoreSystem，当前 `WPR is not recording`；`wpr -profiles` 可用含 `Heap`、`HeapSnapshot`、`VirtualAllocation`、`Pool`、`ResidentSet`、`CPU` 等。
- `tracerpt /?`：`-of` 仅 `CSV|EVTX|XML`；上一轮 `tracerpt ... -summary <out> -o <out> -of TEXT -y` 的 `E_INVALIDARG (0x80070057)` 由此而来，**不是 ETL 坏**。
- 但即使语法正确，`tracerpt` 只做事件转储不做调用栈聚合/符号化 ⇒ **无法回答「+25~33 MiB WSPrivate 归到哪个模块/分配器」**；本机也无 WPA/xperf/PerfView/cdb。
- 决策：**不重采 Heap profile**（没有解码器，只多一个 ~400 MB ETL）；原 `reports\p3\s1\p3-s1-virtualalloc.etl`（396,361,728 B）+ `.NGENPDB` 保留；F: 剩 14.25 GB / C: 剩 63.43 GB。
- 下一棒做法（工具就位后，二选一）：
  1. 装 WPT（Windows ADK 的 Windows Performance Toolkit）或便携 PerfView（TraceEvent）：直接用 WPA 打开旧 ETL（`CPU Usage`/`Memory` 视图按 stack 聚合）看 `VirtualAlloc` 的调用方模块；或
  2. 用 TraceEvent/PerfView 读旧 ETL 的 `VirtualAlloc` 事件带 StackWalk 的栈；若旧 ETL 栈不完整，再改 `reports\p3\p3-run-s3-s1.ps1:54` 的 profile 参数 `VirtualAllocation` → `Heap` 同窗口重采（脚本 `reports\p3\p3-s1-etw.py` 原样复用）。
- 在拿到调用栈前**仍不改产品代码**（`handoff-p3-memory-attribution` §5 第 3 条）；§3.5 的 S4 修复属独立缺陷，不依赖 S1 栈。

## 5. 1.2.29 装机核对（只读）

- 已安装：`D:\Program Files\fluxlog\fluxlog.exe` len=490,496 B / mtime 2027-01-01 16:53:40 / FileVersion=ProductVersion `1.2.29+27` / SHA256 `08E618B975E48EE3AA07CF7997604122D98C3104745B487A0F002EFA0CB5B657`（sha16 `08E618B975E48EE3` = §7.72 记录的 1.2.29 构建产物，一致）。
- 发布落盘：`release\fluxlog-Setup-1.2.29.exe` 24,238,251 B / sha16 `66D3E2989908FF48`（本轮重读）；`release\fluxlog-Setup-1.2.28.exe.published-kept` 仍保留。
- 运行实例：PID 1266616，路径 `D:\Program Files\fluxlog\fluxlog.exe`，StartTime 17:44:31（该实例为 1.2.29 安装后启动）。
- 未做：`reports\p0-single-instance-verify.ps1` 未重跑（用户实例在用，脚本会启动/关闭被测窗口，有打扰风险）；P3 的 S1–S4 数值未在 1.2.29 上重测（被测 exe 版本差仍记为口径限制）。

## 6. 已验证 / 推断 / 未验证

- **已验证（盘上产物回读）**：S4 的两条 oplog payload / rev 3→5 / lamport 400→402 / 同毫秒时间戳（`reports\p3\logs\wal-rowdiff.txt`）；`review_section.dart:114-127,142-144`、`mood_section.dart:52-63,73-79`、`repositories.dart:141-144,297-317`、`providers.dart:185-191` 的源码行为（read 工具逐行读）；本机工具缺失清单与 `wpr -profiles`、`tracerpt /?` 输出；安装位 exe 版本/哈希与 release 顶层文件列表。
- **推断**：S4 的 2 条 oplog 由「启动→step01 切走」触发（依据 navTargets 顺序 + dispose 时机 + 时间戳同毫秒 + 整轮只多 2 条）；每个「离今日页」动作都会产生同样 2 次空写（代码无脏检查，属静态推断，未逐路径插桩；step10 回今日页后进程退出未再切走，故无第三次写）。
- **未验证 / 未做**：S1 调用栈未得出（无 WPA/TraceEvent）；未重采 Heap；1.2.29 装机单实例验收脚本未重跑、P3 数值未在 1.2.29 上复测；pagesframe `maps-*.txt` 仍未导出；Android 未重建、真机在线升级未重验；`reports\p3` 下未新增 `.ps1` 证据脚本。

## 7. 证据路径

- S4：`reports\p3\logs\wal-rowdiff.txt`、`wal-analysis.txt`（上一轮）、`reports\p3\p3-wal-analysis.py`、`reports\p3\s4\_rowdiff.py`、`reports\p3\s4\_img_pre.db`
- S1：`reports\p3\s1\p3-s1-virtualalloc.etl`（396,361,728 B）、`reports\p3\p3-s1-etw.py`、`reports\p3\p3-run-s3-s1.ps1`、`reports\p3\logs\s1-waiter.txt`
- 1.2.29：`D:\Program Files\fluxlog\fluxlog.exe`、`release\fluxlog-Setup-1.2.29.exe`、`docs\handoff-release-1.2.29-20270101.md`
- 报告：`reports\p3\p3-report.md`（本轮追加 §10）
- 门禁：`reports\p3\gate-closeout-console.txt`、`reports\task51-gate\summary.txt`（本轮 RUN_AT 见 §9）
- 前棒：`docs\handoff-p3-memory-attribution-20270101.md`、`docs\b81-ledger.md` §103、`AGENTS.md` §7.72

## 8. 本轮工具坑（已并入 AGENTS §5 第 342–343 条；339–341 为上一棒遗留补登）

- `Select-String`/grep 对 SQLite 二进制（如 `_img_pre.db`）做模式扫描会吐出巨量二进制乱码并污染输出；要用 Python/`sqlite3` 读库，不要 grep `.db`。
- 同一条 bash 里 `Push-Location`（Change directory）后做写操作会被本地硬安全策略拦：`Permission denied for bash: write/delete targets cannot be verified safely after a command working directory change`；写文件用绝对路径或独立 `.ps1`。
- （承接上一棒）tracerpt `-of` 只接受 `CSV|EVTX|XML`；`-of TEXT` 必 `E_INVALIDARG`；`wpr -profilehelp` 不是有效选项（WPR 帮助用 `wpr -help profiles`）。
- 安装位 exe 版本以 `VersionInfo` + sha16 双读为准（本轮已从 1.2.28+26 变为 1.2.29+27，旧文档里的“已安装 1.2.28+26”已过期）。

## 9. 门禁

- 控制器亲跑 `reports\task51-gate.ps1 -ExpectDesktopTests 2201`，控制台 `reports\p3\gate-closeout-console.txt`；真源 `reports\task51-gate\summary.txt`（RUN_AT / 摘要副本见 §9.1）。

### 9.1 门禁回填

（已回填）：`RUN_AT=2027-01-01 21:04:21`、`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=2201`（`DESKTOP_EXPECTED=2201`、`DESKTOP_TEST_ATTEMPTS=3`、`DESKTOP_TEST_RETRY=ATTEMPT3`；前两遍为 dart test runner `did not complete` 基础设施签名，分别落在 b121_global_search_v2_widget_test / calendar_page_test，非断言失败）、`CORE_DATA_TESTS=523`、`CORE_DB_TESTS=238`、`CORE_DOMAIN_TESTS=110`、`CORE_SYNC_TESTS=177`、五包 analyze 均 `VERBATIM`、`VIOLATIONS=0`、`OUT_OF_SET=0`、`PS1_ASCII_VIOLATIONS=0`、`SITE_VERSION_CHECK=PASS`、`HEAD=ad6e28b`、`AHEAD=0`；真源 `reports\task51-gate\summary.txt`，控制台 `reports\p3\gate-closeout-console.txt`

## 10. 下一棒建议（按需选一）

1. **修今日页空写缺陷**（推荐；价值高、代价小）：按 §3.5 走 worker + 判别性测试，改 `review_section.dart` / `mood_section.dart`；控制器不碰源码，只审写集与门禁（注意坑 336：`test_cache\build` 交给门禁脚本自己处理）。
2. **补齐 S1 栈归因**：先装 WPT（ADK）或便携 PerfView，用 WPA/TraceEvent 打开旧 ETL；必要时 `Heap` profile 重采同一窗口（`reports\p3\p3-s1-etw.py` 复用）。
3. **1.2.29 全量装机复验**：在用户不占桌面时重跑 `reports\p0-single-instance-verify.ps1`，并在 1.2.29 上复测 P3 S2/S3 数值。
4. 仍挂账：pagesframe `maps-*.txt` 导出；Android 1.2.29 未重建；B137 间距批次 / B138 排队（`docs\b137-spacing-plan.md`）。

## 11. 未获授权事项（本棒未做）

git 写操作（commit/push/tag/Release）、重新打包/发版、改动 `apps\**`/`packages\**`、安装系统软件（WPT/ADK）、重跑会打扰用户实例的验收脚本。
