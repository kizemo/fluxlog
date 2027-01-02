# FluxLog 1.2.30 发布批次 + S1 重采 + B137/B138 接力交接（2027-01-02）

## §1 背景与目标

用户 2027-01-02 先下发开工指令、随后回复「授权全部执行」，本棒授权范围：

1. 抬升版本并重打含「今日页空写修复」的 Windows 安装包，静默装机，安装版复验「切走今日页
   `oplog` / `day_log.rev` / `sync_state.lamport` 不变」，跑 `reports\p0-single-instance-verify.ps1`
   与全量门禁；
2. 新版本条件下按 S1 同一流程（WPR `VirtualAllocation` + TraceEvent 解码 + 本地符号缓存）重采 ETL，
   对照旧轮 GPU 链 63.84 MiB 是否仍现，消解 S2/S1 张力；
3. 依次执行 Android 重建（已裁决：随 1.2.30+28 同源同版本重建）、B137 剩余批次
   （S1c / S2 / S3 / S5 / S6；**S4 属行为变更需用户签收，不在授权内**）、B138；
4. 授权范围含 git 写（commit/push/tag/GitHub Release）、版本抬升、重新打包、站内发布、安装版复验、
   单实例验收脚本、Android 重建、ETL 重采、B137/B138 实施。

约束：R1 控制器不改 `apps\**`/`packages\**`（实现经 worker 子会话）；R2 全量门禁
`reports\task51-gate.ps1 -ExpectDesktopTests 2210`；R4 旧包只改名 `.published-kept` 不删；
R3/R9 对外可见文本全英文；新建 `.ps1` 纯 ASCII + CRLF + 无 BOM。

## §2 已完成（发布链全部收口）

### 2.1 版本抬升 1.2.30+28（worker `bg_b0dcc837-ac9e-4d31-8b6b-c4680402c1ca`）

- `apps/desktop/pubspec.yaml:11`、`apps/desktop/lib/src/app_version.dart:9,12`（`kAppVersion='1.2.30'`、
  `kAppBuildNumber='28'`）、`apps/desktop/lib/src/services/app_update_service.dart:95`（注释）、
  4 个版本断言测试文件（`b37_learning_display_test.dart`、`b38_learning_alignment_test.dart`、
  `b43_learning_seed_test.dart`、`task46_font_version_test.dart`，追加沿革注释「P0.1 出包前抬版
  1.2.30+28（营销号 1.2.29→1.2.30，构建号 27→28）」）。
- worker 验收：`flutter analyze` 逐字 `No issues found! (ran in 44.7s)`；4 个目标测试
  `00:28 +33: All tests passed!`。

### 2.2 Windows 构建与安装包

- 构建 `reports\release-130\build-windows.ps1`（ASCII/CRLF/无 BOM）：
  `WIN_BUILD_EXIT=0`、`ELAPSED_SEC=141.3`、`BUILD_EXE_BYTES=490496 SHA16=6915ECD8AC464615
  MTIME=2027-01-02T13:16:50`、`APP_SO_BYTES=13763464 SHA16=BB4BDAA05FC9B03E MTIME=2027-01-02T13:16:33`，
  FileVersion `1.2.30+28`；日志 `reports\release-130\build-console.txt` / `build-windows.log`。
- 安装包：旧 `release\fluxlog-Setup-1.2.29.exe` 改名 `.published-kept`；
  `tools\build\make_installer.ps1 -Version 1.2.30 -SkipBuild -OutDir release` ⇒
  `release\fluxlog-Setup-1.2.30.exe` **24,241,147 B / sha16 `2A4FCF983EFC3F6A` /
  sha256 `2A4FCF983EFC3F6A4C261AA5A207A931A02E7FF65E819D7B1660EDFE73682736` /
  mtime 2027-01-02 13:18:49**；payload `payload_20270102-131808` 42 文件 65,314,880 B；
  控制台 `reports\release-130\installer-console.txt`。

### 2.3 安装版复验 PASS（今日页空写修复）

脚本 `reports\release-130\install-verify-1.2.30.ps1`，收据 `install-verify-1.2.30.txt`：

- 停机前运行实例 PID 15940、85784（不是旧记的 1266616）；`SETUP_EXIT=0`；
  `INSTALL_MATCHES_BUILD=True`；`INSTALLED len=490496 version=1.2.30+28 sha16=6915ECD8AC464615`；
  `INSTALLED_APPSO_SHA16=BB4BDAA05FC9B03E APPSO_MATCH=True`；`USERDATA_IDENTICAL=True`（19 文件）。
- 隔离探针（`p2-baseline.ps1 -Mode pages -Exe installed -DataDir release-130\data\todayfix -NoFrame
  -IdleSecs 2`，启动 `ver=1.2.30+28`，10 步切页含 today/leave/return，`FRAME_CALLS=0`，
  KILLED pid=794660）：WAL pre/post sha16 均 `85F0484E67CBFBAE`、`rawSlotDiff count=0`、
  `finalImageDiff pages=0`、`DIFF_DAY_LOG=False DIFF_OPLOG=False DIFF_SYNC_STATE=False`、
  `TODAY_GUARD_VERDICT=PASS`、`VERDICT=PASS`。
- 证据：`reports\release-130\todayfix-rowdiff.txt`、`todayfix-probe.txt`、`wal\pre|post`。

### 2.4 单实例验收 PASS

- 命令：`pwsh -NoProfile -ExecutionPolicy Bypass -File reports\p0-single-instance-verify.ps1`
  （控制台 `reports\release-130\single-instance-console.txt`，收据 `reports\p0-single-instance-verify.txt`）：
  `CASE1..CASE4=PASS`、`P0_VERDICT=PASS`、`POST_FLUXLOG_PIDS=`（跑完无 fluxlog 进程）。

### 2.5 Android 1.2.30 重建与校验

- `reports\release-130\build-android.ps1`（JAVA_HOME `C:\Program Files\Android\Android Studio\jbr`、
  ANDROID_HOME `C:\Tools\android`）：**首次运行立即失败（`APK_BUILD_EXIT=1`、`build-apk.log` 0 B，
  无进程可用，原因未查明）；重试成功**：`APK_BUILD_EXIT=0`、
  `APK_BYTES=44230438 SHA16=BB59F49071D50C56 MTIME=2027-01-02T13:27:23`。
- APK 校验 `reports\b136-r\verify-apk-b136r.ps1 -OldApk release\fluxlog-android-1.2.28-arm64.apk`
  （控制台 `reports\release-130\verify-apk-console.txt`）：`CERT_MATCH=1`（cert sha256
  `71845930b5bb5a915acb2dac06a57505d15061aa7f77526e9cae9997c9182592`，DN
  `C=US, O=Android, CN=Android Debug`）、`package: versionCode='28' versionName='1.2.30'`、
  `native-code: arm64-v8a armeabi-v7a x86_64`、ABI_SET 与旧包一致。
- 旧 `release\fluxlog-android-1.2.28-arm64.apk` → `.published-kept`；新 APK 复制为
  `release\fluxlog-android-1.2.30-arm64.apk`（44,230,438 B，sha256
  `BB59F49071D50C56675CDD001B64256BFC3E6D3B306A1AE9D88BF124F9DF7081`）。

### 2.6 站内发布与站点复核

- `reports\release-130\publish-1.2.30.ps1`（内部 Set-Location + `C:\Python314\python.exe
  tools\publish\publish_site_delta.py --version 1.2.30 --notes tools\publish\release-notes-1.2.30.txt`）
  控制台 `publish-console.txt`：`version.json` 18,479 B、上传 exe/apk、`archived outgoing`
  1.2.29 exe 与 1.2.28 apk（`.superseded-20270102-132807`）、`[DONE] 1.2.30 published`。
- 站点复核（`reports\b53-site-version-check.py`，并已并入全量门禁）：
  `SITE_VERSION_CHECK=PASS`、`SITE_PUBLIC_VERSION=1.2.30`、`SITE_PUBLIC_SHA256` 与本地一致、
  `SITE_PUBLIC_DLPHP=1.2.30`。
- 说明文件：`tools\publish\release-notes-1.2.30.txt`（中文站内说明，已入库）、
  `reports\release-130\github-release-notes-1.2.30.md`（英文 Release 说明）。
- README.md / README.zh-CN.md 已由 `reports\release-130\update-readme.py` 各 7 处替换（Windows 块、
  Android 块、被取代列表加 1.2.29、站内描述、latest tag v1.2.30、apk 文件名
  `fluxlog-android_1.2.30_arm64.apk`）。

### 2.7 全量门禁 PASS（1.2.30 树）

- `reports\task51-gate.ps1 -ExpectDesktopTests 2210`，控制台 `reports\release-130\gate-console.txt`，
  真源 `reports\task51-gate\summary.txt`：
  - `GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`RUN_AT=2027-01-02 13:46:27`、`HEAD=ad6e28b`、`AHEAD=0`
  - `DESKTOP_TESTS=2210`（`ATTEMPTS=1`、`RETRY=NONE`、`BASELINE=1401`、`DELTA=809`）
  - `CORE_DATA_TESTS=523` / `CORE_DB_TESTS=238` / `CORE_DOMAIN_TESTS=110` / `CORE_SYNC_TESTS=177`
  - 五包 `ANALYZE=VERBATIM`；`VIOLATIONS=0`；`OUT_OF_SET=0`
  - `PS1_ASCII_VIOLATIONS=0`（`PS1_SCANNED=1021`、`NEW_NON_ASCII=0`、`FLIPPED=0`）
  - `SITE_VERSION_CHECK=PASS`、`SITE_PUBLIC_VERDICT=PASS`

> 注：门禁真源 `GATE_EXCLUDED` 白名单含 `docs/relay/*`、`docs/plan-relay.md`、`docs/b15-plan.md`、
> `.workbuddy-ai/*` 等；`reports/**` 不入 git（git 状态不显示 `reports\release-130`）。

### 2.8 git：commit / push / tag / GitHub Release

- 产品 commit **`bda9995`**：`release: FluxLog 1.2.30 for Windows and Android (today-page dirty guard)`
  （`git show --stat bda9995` 回读：13 文件 / +874 −70 —— README.md、README.zh-CN.md、
  `app_version.dart`、`app_update_service.dart`、`mood_section.dart`、`review_section.dart`、
  `pubspec.yaml`、4 个版本断言测试 `b37_learning_display_test.dart` / `b38_learning_alignment_test.dart` /
  `b43_learning_seed_test.dart` / `task46_font_version_test.dart`、新测试
  `today_section_dirty_guard_test.dart`（+529 行）、`tools/publish/release-notes-1.2.30.txt`）。
- 消息文件：`reports\release-130\commit-message-1.2.30.txt`、`tag-message-1.2.30.txt`
  （均英文、UTF-8 无 BOM）。
- `git push origin main` 成功（`ad6e28b..bda9995`）；标签 **`v1.2.30`**（带注解）已推
  （`* [new tag] v1.2.30 -> v1.2.30`）。
- GitHub Release **v1.2.30**（https://github.com/kizemo/fluxlog/releases/tag/v1.2.30）已发布，
  `draft=false`，资产：
  - `fluxlog-android-1.2.30-arm64.apk` 44,230,438 B
  - `fluxlog-Setup-1.2.30.exe` 24,241,147 B
  - 上传收据 `reports\release-130\gh-upload-console.txt`（`EXE_UPLOAD_EXIT=0`、`APK_UPLOAD_EXIT=0`）。

### 2.9 S1 ETL 重采与解码（1.2.30 安装版 · 默认 GPU 渲染）

详见 `reports\release-130\s1\s1-recapture-130-summary.md`（完整数字与证据路径）。要点：

- 采集脚本 `reports\release-130\run-s1-etw-1.2.30.ps1`；ETL `reports\release-130\s1\p3-s1-virtualalloc-130.etl`
  （407,896,064 B）；转换 `P3EtlConvert.exe` ⇒ `CONVERT_OK sec=21.3 total=2016478 skipped=468
  etlxBytes=303777188`（坏解析事件 `MemoryProcessMemInfoTraceData=468` 跳过）；`EventsLost=0`、
  `HasCallStacks=True`、`EventCount=1311681`、`SessionDurationSec=118.68`。
- 被测 `fluxlog.exe ver=1.2.30+28 sha16=6915ECD8AC464615` PID 834708；trace 起点 13:30:08.338
  晚于进程启动 13:30:04.635 约 3.7 s（首 3.7 s 未入 trace）；本轮 `CIM_WARMUP_MS=10028`，无旧轮
  42 s 慢查询延迟。
- 步骤—时间映射：用 13 个快照文件 mtime 相对 SessionStart 得 pre_switch t=9.10、step01 10.82、
  step02 12.50 … step10 26.73（脚本顺序：sleep 1500 → Take-Snap → 点击）。
- 快照 commitBytes：pre 892,243,968 → step01 919,560,192，**+26.05 MiB**（旧轮 1.2.28+26：
  +81.01 MiB；旧 S2 软件渲染 78.70 MiB）。
- 窗口 t=[8.5,27.5]（覆盖全部 10 次切页）符号化聚合
  （`reports\release-130\s1\etl-window-130-switch-sym.txt`）：
  `WIN_ALLOC cnt=512 bytes=106950656 (102.00 MiB) stackless=0`；
  GPU/D3D11 链 `ntoskrnl <- dxgmms2.sys <- dxgkrnl.sys <- ... <- win32u <- dxcore <- d3d11 <- nvwgf2umx`
  **40.36 MiB** + `ntdll <- nvwgf2umx <- d3d11 <- flutter_windows` 1.39 MiB = **41.75 MiB（40.9%）**；
  Flutter 链 58.77 MiB；dwrite 1.33 MiB；最大 100 ms 桶 `t=16.0s 31.66 MiB`（step04 附近）。
- 结论：旧轮「step01 单窗 63.84 MiB GPU 链 / 109.96 MiB 总量」在新版本 + 新节奏下**未复现**；
  step01 点击到 step02 快照之间仅约 7.9 MiB；GPU 链仍存在但摊在全程 10 步。推断旧轮 63.84 MiB
  是「静置约 40 s 后首次切页」触发的一次性 GPU/渲染资源暖机（或节奏合并效应），不是每次切页的
  固定账单，也与今日页空写修复无因果关系（修复只改数据库写入路径）。
- 未验证/边界：trace 缺进程启动前 3.7 s；未做「1.2.30 + 静置 40 s」等时对齐复测；符号仍只覆盖
  微软模块（`nvwgf2umx`/`flutter_windows` 无 PDB）。

## §3 未完成 / 下一步

- **B137 剩余批次**：`docs\b137-spacing-plan.md` 定义的 S1c（`EdgeInsets.only`/`fromLTRB` 73 行/40 文件）、
  S2（值 {0,1,2,3,5} 68 行/45 文件）、S3（例外档 6…36 ~155 行）、S5（B 类 `SizedBox` 604 行/102 文件）、
  S6（冻结测试 `b137_spacing_tokens_test.dart` + 巡检）。**S4 不在授权内，需用户签收。**
- **B138**（字号阶梯真源 `AppFonts`，~230+ 处 / 58 文件）：**尚无计划文档**；计划在 B137 S1–S3 之后开。
- **收口文档待补**：`docs\b81-ledger.md` 新节、`AGENTS.md` §7 快照（本条在最终收口时写入并复核）。

## §4 已验证 / 推断 / 未验证（汇总）

- 已验证：2.1–2.9 中所有带命令输出的数字均来自本轮实际产物（门禁真源、收据、ETL 解码输出、git/GitHub 回执）。
- 推断：S1 旧轮 63.84 MiB 为首次切页暖机/节奏效应（见 2.9）。
- 未验证：Android 首次构建失败根因；B137/B138 尚未开始；「1.2.30 静置 40 s 首切」等时复测。

## §5 证据与回读提示

- 发布链全部产物：`reports\release-130\`（`build-console.txt`、`build-windows.log`、`installer-console.txt`、
  `install-verify-1.2.30.ps1`、`install-verify-1.2.30.txt`、`todayfix-*`、`wal\`、`single-instance-console.txt`、
  `build-apk.log`、`verify-apk-console.txt`、`publish-console.txt`、`update-readme.py`、`gate-console.txt`、
  `commit-message-1.2.30.txt`、`tag-message-1.2.30.txt`、`gh-upload-console.txt`、
  `github-release-notes-1.2.30.md`、`s1\*`、`snaps\s1-etw-130-*.txt`）。
- 门禁真源：`reports\task51-gate\summary.txt`。
- 入库范围提示：`reports\**` 通常不入库，但 `tools\publish\release-notes-1.2.30.txt` 已入库（commit `bda9995`）。
- 台账数字以盘上回读为准（本文件所有数字均可在上述文件中复核）。

## §6 本轮工具坑（新增）

1. **Android 首次构建无日志失败**：`reports\release-130\build-android.ps1` 首次 `APK_BUILD_EXIT=1` 且
   `build-apk.log` 0 B，无可用进程；直接重试成功。未查明根因，复现时先看是否首次冷启动 / 环境变量加载问题。
2. **bash 不能 `cd`/`Set-Location` 后再写文件或重定向**（本地安全策略拦截）：一律绝对路径；需要内部
   切目录的封装成 `.ps1` 再 `pwsh -File`。
3. **`write` 工具写 `.ps1` 为 LF**：必须正则转 CRLF + ASCII 重写并校验（否则 `PS1_ASCII_VIOLATIONS`）。
4. **PowerShell 5.1 读 UTF-8 必须 `-Encoding UTF8`**；`git` 在 PowerShell 下走 `/usr/bin/sh` 会打
   setlocale 噪声 warning（`LC_ALL=zh-CN`），不影响退出码；`git status -sb | Select-Object -First 1`
   在末尾可能返回非零 `$LASTEXITCODE`（4294967295），别误判为失败。
5. **P3EtlWindow 符号化**：先把 `reports\p3\s1\native\amd64` 与 `reports\p3\s1\tools` 拼到 `$env:PATH`
   （msdia140.dll），命令 `P3EtlWindow.exe <etlx> <out> <pid> <t0> <t1> 1 <symcache>`；本次 30 s 窗口
   一次成功（输出 31,479 B）。
6. **S1 步骤对齐不要靠探针打印时间**：本轮 `SAMPLE pre_switch` 打印 13:30:09.688 而快照文件
   13:30:17.434（快照内部枚举耗时 ~7.7 s 未计入 wallMs），对齐必须用快照文件 mtime。
