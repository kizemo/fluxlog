# P0 更新落地交接：本机静默升级到含单实例保护的 1.2.28+26 + 安装版单实例复验（+ P1 内存量测已派工）

日期 2027-01-01 ｜ 控制器（root）亲跑 ｜ **零 git 写、零版本抬升、零安装包进 release 顶层、零站内/tag/Release** ｜ P1 由 worker 子会话 `mvs_b292346acf7c4a34be9f64f468fef675` 后台执行中

## 1. 背景与目标

- 用户当轮指令（要点）：① 任务管理器里 fluxlog 仍有多进程并占大量资源，检查原因、是否软件没有更新，并「直接替我进行更新，让我可以进行检查验证」；② 确认 P0 收口后按 `docs\process-memory-investigation-20270101.md` §2 推进 P1（内存量测）：组织 worker 子会话建立冷启动静置 10 分钟 / 切页后静置 10 分钟基准（DevTools 采样 Dart heap、imageCache.currentSizeBytes、字体加载、drift 缓存、常驻页面），拿到数据后再决定 P2。
- 先读 `docs\handoff-p0-single-instance-20270101.md`、`docs\process-memory-investigation-20270101.md`、`docs\b81-ledger.md` §99，确认 P0 已收口（门禁 run#2 `RUN_AT=2027-01-01 12:03:12`，`GATE_VERDICT=PASS`，desktop 2201）。

## 2. 原因判定（取证结论）

| 项 | 实测 |
|---|---|
| 用户机上运行的两个 fluxlog | PID 16344（08:17:01 启动，WS 257.5 MB）、PID 120376（08:35:17 启动，WS 177.6 MB），路径 `D:\Program Files\fluxlog\fluxlog.exe` |
| 已安装 exe | 486,912 B / FileVersion **1.2.27+25** / sha16 `D471B590595C10BF` / mtime 2026-12-30 10:45:34 —— **早于 P0** |
| P0 构建产物 | `apps\desktop\build\windows\x64\runner\Release\fluxlog.exe` 490,496 B / **1.2.28+26** / sha16 `03A17757B82BF71C`（2027-01-01 11:31:17 构建，含 `main.cpp` 单实例守卫） |
| 结论 | 两台旧实例都跑在不含单实例保护的 1.2.27+25 上；P0 只验证了构建树 exe，从未装机，所以「仍然多进程」= **软件没更新到含 P0 的包**，不是 P0 代码失效 |
| 任务管理器 fluxlog(5) 的另外 4 项 | 微信输入法 / 微信输入法 UI / 微信输入法引擎 / Bugly-Windows SDK = 微信输入法 TSF 注入宿主后拉起的自有进程（调查文档 §1.2），不属 FluxLog 内存 |

## 3. 更新动作与验收（控制器亲跑，证据 `reports\p0-update-install-verify.txt`，`VERDICT=PASS`）

装置 `reports\p0-update-install-verify.ps1`（纯 ASCII / 无 BOM）→ 证据 `reports\p0-update-install-verify.txt`（`TIME=2027-01-01 12:51:52`）。

- **候选包（不动顶层唯一可分发）**：`tools\build\make_installer.ps1 -Version 1.2.28 -SkipBuild -OutDir release\_candidate-p0-single-instance` ⇒ `MAKENSIS_EXIT=0`；产物 `release\_candidate-p0-single-instance\fluxlog-Setup-1.2.28.exe`（**24,236,838 B**，sha16 `ADD1313B84280FC6`）。`release\` 顶层 exe 仍 = 1 个：`fluxlog-Setup-1.2.28.exe`（24,233,883 B，sha16 `91814FD46DA73100`，**未触碰**，仍是站内 SITE_VERSION_CHECK 对应包）。
- **停旧实例**：`STOPPED_PIDS=16344,120376` ⇒ `PROCS_AFTER_STOP=0`（旧实例是旧版、未持互斥；关闭后其拉起的 wetype 输入法进程仍在，属输入法侧）。
- **静默安装**：候选包 `/S` ⇒ `SETUP_EXIT=0`；`INSTALL_MATCHES_BUILD=True`。
  - 落点 `D:\Program Files\fluxlog\fluxlog.exe`：490,496 B / FileVersion **1.2.28+26** / sha16 `03A17757B82BF71C`（= P0 构建树 exe）。
  - `data\app.so` sha16 `EE1C0BF435B01246` == 构建树 ⇒ `APPSO_MATCH=True`。
  - 用户库保护：userdata 19 个文件（大小+sha16+mtime 之外的 size/sha16）安装前后逐字相同 ⇒ `USERDATA_IDENTICAL=True`（快照在停旧实例之后、安装之前取，因为旧实例持锁时 `Get-FileHash` 读 `fluxlog.db` 报 being used）。
- **启动 + 安装版单实例复验**：
  - 启动安装版 ⇒ `RUNNING_COUNT_AFTER_LAUNCH=1`，PID **943732**（start 12:53:11，WS 181.5 MB，窗口 title `FluxLog`，hwnd 5312938）。
  - 再次启动安装版 ⇒ `SECOND_LAUNCH_EXITED=True / SECOND_LAUNCH_EXITCODE=0`，`RUNNING_COUNT_AFTER_SECOND=1`，`FIRST_STILL_ALIVE=True` ⇒ **P0 单实例保护在已安装版上生效**（第二实例退出 0 并恢复已有窗口）。
- 当前状态：FluxLog 1.2.28+26 在用户 Default 桌面运行（PID 943732），用户可直接在任务管理器复核「只剩 1 个 fluxlog.exe」。

## 4. 已验证 / 推断 / 未验证

- **已验证（运行时产物）**：① 安装版为含 P0 的 1.2.28+26（exe 与 app.so 均与构建树逐字节一致）；② 静默升级保留 userdata（19 文件逐字节一致）；③ 安装版单实例：二次启动退出码 0 且只保留 1 个 fluxlog.exe + 窗口可见；④ 旧 1.2.27 两实例已停；⑤ `release\` 顶层唯一可分发包未动。
- **推断（未独立实测）**：任务管理器里 fluxlog 进程组下的微信输入法进程在旧宿主退出后会继续独立存在（属输入法自有进程，不再挂在 fluxlog 下）；P0 的 `SetForegroundWindow` 是否取得键盘焦点未单列判据。
- **未验证 / 未做**：P1 内存量测（worker 后台执行中，本文件收口时尚未回报）；P2/P3 未开工；未跑本棒终轮全量门禁（等 P1 交付与台账 §101 落盘后在最终树上跑）；未做 git commit/push/tag/Release、未替换 `release\` 顶层包、未上传站内（未获当轮 git/分发授权）。

## 5. 下一阶段目标

1. **P1（已派工 worker `mvs_b292346acf7c4a34be9f64f468fef675`，写集仅 `reports\p1\**`）**：Release 1.2.28+26 后台桌面独立 `--data-dir` 实例做「冷启动静置 10 分钟 / 切页后静置 10 分钟」原生指标基线（WS/Private WS/提交/线程/句柄）；另用 debug/profile + VM service 采样 Dart heap、imageCache.currentSizeBytes、字体加载、drift 缓存、常驻页面；产出 `reports\p1\p1-report.md` Top 清单 + P2 建议。拿到数据后再决定 P2。
2. P2 候选（待 P1 数据定序）：中文字体子集化/按需加载（NotoSansSC 10.6 MB + NotoSerifSC 13.8 MB）、页面懒加载/状态释放、`autoDispose` 审计、imageCache 上限（低优先）、线程审计。
3. 若要分发到站内/GitHub Release：需另获授权（重打 release 顶层安装包 + 更新站内 manifest/替换 1.2.28 包 + git tag）。
4. B137-S1c/S2/S3/S4/S5/S6/B138 仍按 `docs\b137-spacing-plan.md` 独立排队。

## 6. 本轮工具坑

- **userdata 哈希要在停掉旧实例之后再取**：旧 fluxlog 运行时 `Get-FileHash` 读 `D:\Program Files\fluxlog\userdata\fluxlog.db` 报 `being used by another process`（首次脚本在停进程之前做快照直接抛错，已改为停进程后再取 before 快照再对比 after）。
- **安装候选包走 `release\_candidate-*`**（沿用 B135 W2W3 先例），不要覆盖 `release\fluxlog-Setup-1.2.28.exe`（顶层唯一可分发包被站内 version.json sha256 锚定，门禁 `SITE_VERSION_CHECK` 依赖它）。
- **单实例复验要等安装后的实例真的起来**：NSIS 静默安装后可能未自动起应用，脚本先检查 `Get-Process fluxlog`，没有才手动 `Start-Process`；再起第二份判「退出码 0 + 进程数仍 1 + 首实例存活」。

## 7. 证据路径

- 调查原文 `docs\process-memory-investigation-20270101.md` ｜ P0 交接 `docs\handoff-p0-single-instance-20270101.md` ｜ P0 台账 `docs\b81-ledger.md` §99
- 更新脚本 `reports\p0-update-install-verify.ps1` ｜ 更新证据 `reports\p0-update-install-verify.txt`
- 候选安装包 `release\_candidate-p0-single-instance\fluxlog-Setup-1.2.28.exe` ｜ 顶层唯一可分发包 `release\fluxlog-Setup-1.2.28.exe`
- P1 worker 报告（待出）：`reports\p1\p1-report.md` ｜ 本节台账 `docs\b81-ledger.md` §100 ｜ 状态快照 `AGENTS.md` §7.69

## 8. 补记：版本号碰撞警示 + 安装版托盘恢复复验（2027-01-01）

- **重装风险**：已安装版 1.2.28+26（含 P0，sha16 `03A17757B82BF71C`）与顶层可分发包 `release\fluxlog-Setup-1.2.28.exe`（不含 P0，sha16 `91814FD46DA73100`）版本号字符串相同（1.2.28）；从站内或顶层包重装会静默失去单实例保护且更新检查不提示。**唯一含 P0 的安装包** = `release\_candidate-p0-single-instance\fluxlog-Setup-1.2.28.exe`（24,236,838 B / sha16 `ADD1313B84280FC6`）；对外分发需另获授权后升版本重打/替换站内包。
- **托盘恢复复验**（`reports\p0-update-install-restore-verify.txt`）：PID 943732 窗口关到托盘（hwnd=0）时再启动已安装 exe ⇒ 第二进程退出码 0、进程数仍 1、原窗口恢复（hwnd 非 0、title FluxLog）⇒ 托盘→恢复路径在安装版实测通过。
- **门禁时点**：run#2 PASS（`RUN_AT=2027-01-01 14:09:18`）跑在本次补记之前；补记仅改文档/证据文件，未改代码。
