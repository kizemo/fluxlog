# P3 交接：内存归因测量 S1 / S2 / S3 / S4（2027-01-01）

日期 2027-01-01 ｜ 本棒 = 控制器 + worker B（`mvs_64f34109b3f54498b401df2d18168a60`，写集仅 `reports\p3\**`，后段 failed，见 §2）｜ 与发版同轮：1.2.29 发版交接见 `docs\handoff-release-1.2.29-20270101.md` ｜ 报告 `reports\p3\p3-report.md`

## 1. 目标与来源

- 用户当轮指令（逐字）：「继续推进下一阶段任务，如需要进行方向选择，不要询问，自动采用你的推荐方案。修改后，请升级版本号打包发版，commit/push/提交到GitHub仓库，更新readme文档。完成本轮任务后，使用非技术语言简要描述任务进度和下一阶段要完成的任务目标。」
- 来源 = `reports\p2\p2-report.md` §8 下阶段优先序：**S1** 分配归因（优先）、**S2** 补 Run C `noframe-sw`、**S3** 同数据副本复测 2 次、**S4** SQLite/WAL 核对（低优先）。
- 控制器定方向：方向选择不问，按推荐方案 = S2→S3→S4→S1（S1 受本机无 WPA 限制，做到"采集完成"）；同时把树中尚未发版的 P0 单实例保护抬成 1.2.29+27 发版（Android 不重建）。

## 2. 执行与写集

- 被测对象 = 已安装 Release **1.2.28+26**（`D:\Program Files\fluxlog\fluxlog.exe`，490,496 B，sha16 `03A17757B82BF71C`）；独立后台桌面 + 独立 `--data-dir`；用户实例 PID 943732 全程只读未触碰（每轮 `POST=943732`）；`FRAME_CALLS=0 NOFRAME=1`；`apps/**` `packages/**` 零改动。
- worker B（继承模型，未覆盖 model key，未显式 effort —— R8 偏离登记）：写集 `reports\p3\**`；完成 **S2**（`noframe-sw` 完整 600 s 运行）、**S4**（WAL 离线分析脚本 + 结论）、写好 `p3-compare.py`、`p3-s1-etw.py`、`p3-run-chain.ps1`；结束 turn 时其自启的后台条件链尚未收尾 ⇒ 运行时判 `Child Bash shutdown is not confirmed`（status failed），链在 S3a 刚启动时被中断。
- 控制器补跑 `reports\p3\p3-run-s3-s1.ps1`（纯 ASCII / CRLF / 无 BOM，顺序执行）：S3a（17:16:17–17:19:09）→ S3b（17:19:55–17:21:55）→ `p3-compare.py`（exit 1，解析坑见 §6）→ S1 ETW（17:21:57–17:26:09，wpr start rc=0 / stop rc=0，ETL 396,361,728 B）。控制器另写 `p3-compare2.py`（权威对比 `logs\compare-fixed.txt`）并落盘 `reports\p3\p3-report.md`。
- 门禁白名单已在发版前登记 `docs/p3-*`、`docs/handoff-p3-*`、`docs/handoff-release-*`（备份 `reports\release-129\gate-backup\task51-gate.ps1.bak-before-release129`）。

## 3. 结果（真源 `reports\p3\logs\compare-fixed.txt`，全文表见 `reports\p3\p3-report.md`）

- **S2 软件渲染对照（`noframe-sw`）**：pre_switch→page_t0 WSPrivate **+35.12 MiB**、WS +36.63、提交私有 **+54.52**；page_t0→t600 −0.74 / −1.34 / +0.47；t600 = 136.11 / 199.89 / 525.84。对照 p2-noframe（+35.59 / +70.47）与 p2-pagesframe（+40.67 / +75.73）⇒ **切页 WSPrivate 跳升与 GPU 路径无关；提交私有增量中约 16 MiB 属渲染路径**；快照 MAPPED 每次固定 +32.05 MiB（3 个字体映射），IMAGE 0 变化。
- **S3 同副本复测（GPU、不取帧）**：s3a +37.74 / +75.46；s3b +36.25 / +73.24（WSPrivate / 提交私有）；与 p2-noframe（+35.59 / +70.47）合成 n=3：均值 36.53 / 73.06，极差 2.15 / 4.99 MiB；含带 WPR 录制的 s1-etw（+42.55 / +76.86，作上界）n=4 均值 38.03，sd 3.14。`page_t0→静置末` 全部 ≈0（t20/t600）⇒ 无泄漏形态。
- **S1 ETW**：WPR `VirtualAllocation` 在 `T0_WINDOW_VISIBLE → label=s1-etw-step01-inbox` 窗口采集成功，ETL `reports\p3\s1\p3-s1-virtualalloc.etl`（396,361,728 B + `.NGENPDB`）；**解码未完成**：本机无 WPA/xperf，`tracerpt -summary` 两种参数均返回 `E_INVALIDARG (0x80070057)`。
- **S4 WAL**：切页运行在 WAL 追加 **21 帧 / 2 提交**（有效帧 99→120，提交 8→10），改写 **11 页**（sqlite_sequence / sync_state / oplog / day_log / idx_day_log_updated_at / 4 个 idx_oplog_* + idx_oplog_synced）；行级 = 新增 2 条 oplog（day_log upsert，lamport 401/402）、sync_state.lamport 400→402、day_log rev 3→5、sqlite_sequence 400→402；db 主文件 173 页未动；cold 零写入；本轮 noframe-sw / s3a / s3b / s1-etw 四个副本 WAL 均被改写（各不同 salt）。
- **对 P2 结论修正**：P2 的「取帧贡献 +4.2 MiB」不成立为单独归因（软件渲染不取帧的 S2 与 GPU 取帧差异同量级）⇒ 改写为「取帧/渲染路径混杂，未分离」；"+36.5 MiB" 改写为「约 35–38 MiB（同机 n=3 极差 2.15 MiB）」。

## 4. 已验证 / 推断 / 未验证

- **已验证（运行时产物）**：§3 全部数字自 `reports\p3\logs\compare-fixed.txt` 与 `native-*.txt`、`snaps\*.txt` 回读；`logs\p3-chain.txt`（CTRL_CHAIN_START 17:14:13 → CTRL_CHAIN_DONE 17:26:09）；`logs\s1-waiter.txt`；WAL 解析输出 `logs\wal-analysis.txt`、`wal-rowdiff.txt`；`POST_FLUXLOG_PIDS=943732` 每轮一致；exe sha16 `03A17757B82BF71C` 不变。
- **推断**：增量主体为匿名 PRIVATE 分配（P2 已有）；S2 证明它与渲染路径无关但未定位到组件；`day_log` upsert 的触发步骤未定位（推测为某页初始化/打开时写 day_log，未插桩证实）。
- **未验证 / 未做**：U1 调用栈归因（ETL 未解码；未用 `Heap` profile，未用 profile 构建 Dart VM Service）；U2 day_log upsert 触发点；U3 pagesframe `maps-*.txt`（P2 遗留）；U4 s3 只跑到 t20（600 s 静置由 noframe-sw 覆盖）；U5 tracerpt 失败原因未深究。

## 5. 下一棒（P3 之后）

1. 有 WPA 的机器上打开 `reports\p3\s1\p3-s1-virtualalloc.etl`，或在本机用 `wpr -start Heap -filemode` 于同一窗口重采（池分配栈）；目标 = 把 step01-inbox 的 +25~33 MiB WSPrivate 对应到模块/分配器。
2. 定位切页时 `day_log` upsert 的触发点（代码走查 `apps\desktop` 的 day_log 保存路径 / inbox 页初始化），确认是否每次切页都产生一条同步 oplog；若是，评估是否必要。
3. 在拿到调用栈前**不改产品代码**（维持 P2 结论）。
4. B137-S1c / S2 / S3 / S4 / S5 / S6 / B138 仍按 `docs\b137-spacing-plan.md` 独立排队。

## 6. 本轮工具坑（→ AGENTS §5 第 339–341 条）

- **339** `p2-baseline.ps1` 的 `SAMPLE` 行是**空格分隔 `KEY=VALUE`**，快照 `META|TOTAL|TYPE` 才是 `|` 分隔；把 `|` 解析器（`p2-report` 之外的 `p3-compare.py`）用在 SAMPLE 行会让进程级 DELTA 全 `MISSING` 且脚本退出 1 —— 用 `reports\p3\p3-compare2.py` / `compare-fixed.txt`，勿引用 `compare.txt` 的 DELTA。
- **340** worker 子会话若在结束 turn 前留独立后台 bash 顺序链，会被运行时判 `Child Bash shutdown is not confirmed`（failed）并中断链（本轮 S3a 被腰斩）；长链由控制器 `run_in_background` 启动并等终态，或 worker 同步等完再答。
- **341** 本机无 WPA / xperf；`tracerpt.exe -summary` 对 WPR `VirtualAllocation` ETL（396 MB）两种参数形态均立即 `E_INVALIDARG (0x80070057)`；ETW 解析需外部 WPA 或换 `Heap` profile 重采；`s1-etw` 带录制轮 WSPrivate 增量偏高（+42.55），只作上界不作方差样本。

## 7. 证据路径

- 报告 `reports\p3\p3-report.md` ｜ 权威对比 `reports\p3\logs\compare-fixed.txt`（脚本 `reports\p3\p3-compare2.py`）
- 运行日志 `reports\p3\logs\native-noframe-sw.txt` / `native-s3a.txt` / `native-s3b.txt` / `native-s1-etw.txt` ｜ 快照 `reports\p3\snaps\` ｜ 链 `reports\p3\logs\p3-chain.txt`
- S1 `reports\p3\p3-s1-etw.py` ｜ `reports\p3\logs\s1-waiter.txt` ｜ `reports\p3\s1\p3-s1-virtualalloc.etl`
- S4 `reports\p3\p3-wal-analysis.py` ｜ `reports\p3\s4\_rowdiff.py` ｜ `reports\p3\logs\wal-analysis.txt` / `wal-rowdiff.txt`
- 调度 `reports\p3\p3-run-s3-s1.ps1`（控制器）｜ `reports\p3\p3-run-chain.ps1`（worker B）
- 台账 `docs\b81-ledger.md` §103 ｜ AGENTS.md §7.72 ｜ 前任 `docs\handoff-p2-page-switch-attribution-20270101.md` ｜ 报告底稿 `reports\p2\p2-report.md`
