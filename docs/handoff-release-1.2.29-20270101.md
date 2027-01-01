# Release 交接：1.2.29 发版（Windows 单实例保护 · 2027-01-01）

日期 2027-01-01 ｜ 本棒 = 控制器 + worker A（`mvs_2e565a51b765426e86ccaf875fe10a47`，版本抬升 7 文件）+ worker B（`mvs_64f34109b3f54498b401df2d18168a60`，P3 测量，见 `docs\handoff-p3-memory-attribution-20270101.md`）｜ 授权 = 用户当轮「修改后升级版本号打包发版、commit/push 提交到 GitHub 仓库、更新 README 文档」

## 1. 版本与写集

- 版本 `1.2.28+26` → **`1.2.29+27`**，worker A 写集 7 文件：`apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart`、`apps\desktop\lib\src\services\app_update_service.dart`（1 处注释）、4 个版本字面量测试（`b37_learning_display_test.dart` / `b38_learning_alignment_test.dart` / `b43_learning_seed_test.dart` / `task46_font_version_test.dart`）；沿革注释统一追加「P0 出包前抬版 1.2.29+27（营销号 1.2.28→1.2.29，构建号 26→27）」。R8：worker 显式 `effort=high`，不覆盖 model key（继承）。
- 本轮"修改"= 已在树中的 **P0 单实例保护**（`apps\desktop\windows\runner\main.cpp`，`Local\com.fluxlog.app.single`，第二次启动恢复并置前已有窗口、从托盘恢复；探针/`--data-dir` 旁路）+ 两个日期边界测试修复（`b112_recurring_date_error_test.dart`、`b136_date_picker_helper.dart`）。**Android 不重建**（无 Dart 产品代码改动，P0 只动 Windows runner），安卓通道保持 1.2.28。
- 未提交的历史树改动随本轮一并入库：`AGENTS.md`、`docs\b81-ledger.md`、`docs\handoff-p0-single-instance-20270101.md`、`docs\handoff-p0-update-install-20270101.md`、`docs\handoff-p1-memory-baseline-20270101.md`、`docs\handoff-p2-page-switch-attribution-20270101.md`、`docs\p0-single-instance-plan.md`、`docs\process-memory-investigation-20270101.md`（均在 B136-R 之后产生、此前未获 git 授权）。`.workbuddy-ai/` 未入库（工具目录）。

## 2. 构建 / 安装包 / 归档

- 构建脚本 `reports\release-129\build-windows.ps1`（纯 ASCII/CRLF/无 BOM，内部 `Set-Location apps\desktop`、镜像 `PUB_HOSTED_URL=https://pub.flutter-io.cn` / `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`）：`WIN_BUILD_EXIT=0`，`ELAPSED_SEC=259.5`；产物 `apps\desktop\build\windows\x64\runner\Release\fluxlog.exe` = **490,496 B / sha16 `08E618B975E48EE3` / mtime 2027-01-01 16:53:41 / FileVersion 1.2.29+27**；`data\app.so` = 13,763,464 B / sha16 `DEE04E92FFC13F50`（同长度，不同哈希 ⇒ 真重编）。日志 `reports\release-129\build-windows.log`。
- 安装器：`tools\build\make_installer.ps1 -Version 1.2.29 -SkipBuild -OutDir release` ⇒ makensis exit 0；**`release\fluxlog-Setup-1.2.29.exe` 24,238,251 B / sha16 `66D3E2989908FF48` / sha256 `66D3E2989908FF480733E09FBA03FF99F74D36163F1B5103A83DD16E8755A60B` / built 2027-01-01 16:54:35**；payload `release\payload_20270101-165353` = 42 文件 / 65,314,880 B，excluded 5 项（userdata 写入探针、startup log、db/shm/wal —— 不含用户数据）。控制台 `reports\release-129\installer-console.txt`。
- 归档（R4 只改名不删除）：`release\fluxlog-Setup-1.2.28.exe` → `release\fluxlog-Setup-1.2.28.exe.published-kept`；`release\` 顶层现存 **1 exe + 1 apk**：`fluxlog-Setup-1.2.29.exe`、`fluxlog-android-1.2.28-arm64.apk`（44,230,434 B，未重建）。

## 3. 站内发布与复核

- `tools\publish\release-notes-1.2.29.txt` 已写（中文站内惯例、纯 LF、无 BOM、642 B）：单实例保护 + 测试装置修复 + 安卓保持 1.2.28 说明。
- `python tools\publish\publish_site_delta.py --release-exe release\fluxlog-Setup-1.2.29.exe --version 1.2.29 --notes tools\publish\release-notes-1.2.29.txt`（Windows-only，未加 `--apk`）⇒ `[DONE] 1.2.29 published`；站内 1.2.28→**1.2.29**；上传 `version.json` 两份（17,695 B，md5 `7286af842f2b867ff993790a4cceba56`）+ `fluxlog-Setup_1.2.29_x64-setup.exe`（md5 `5761b38d8624b3974c7e3f9e93d801be`）；staging 侧旧包改名 `.superseded-20270101-165451`（不删）。控制台 `reports\release-129\publish-console.txt`。
- 复核 `python reports\b53-site-version-check.py`：`SITE_VERSION_CHECK=PASS`，`SITE_PUBLIC_VERSION=1.2.29`、size 24,238,251、sha256 与上一致、`download.php` 302 → 1.2.29；staging `version.json` `platforms['android-arm64']` 仍 `version=1.2.28 bytes=44230434`（保留旧安卓块）。

## 4. README（中英双语，纯 LF 无 BOM）

- `README.md`：Windows 包块 → `fluxlog-Setup-1.2.29.exe` 24,238,251 B / version 1.2.29 (build 27) / sha16 `66D3E2989908FF48` / sha256 全值 / built 2027-01-01 16:54:35；被取代包列表补 1.2.28；站内描述版本 1.2.29；latest tag `v1.2.29`；安卓块保持 1.2.28。
- `README.zh-CN.md`：同上对应位置。两文件 `CRLF=0 / BOM=False`（47,125 B / 40,822 B）。

## 5. 全量门禁（控制器亲跑）

- 命令 `reports\task51-gate.ps1 -ExpectDesktopTests 2201`，控制台 `reports\release-129\gate-console.txt`，真源 `reports\task51-gate\summary.txt` 副本 `reports\release-129\gate-summary.txt`（4,333 B / sha16 `DCCA37809E9FEAAF`）。
- `RUN_AT=2027-01-01 17:08:39`：**`GATE_VERDICT=PASS / GATE_FAILURES=0`**；`DESKTOP_TESTS=2201 = DESKTOP_EXPECTED=2201`（基线 1401，delta 800，attempts 1 / retry NONE）；`CORE_DATA_TESTS=523 / CORE_DB_TESTS=238 / CORE_DOMAIN_TESTS=110 / CORE_SYNC_TESTS=177`；五处 analyze 全 `VERBATIM`；`VIOLATIONS=0 / OUT_OF_SET=0 / GATE_EXCLUDED=8 / STATUS_LINES=22`；`HEAD=d028478 / AHEAD=0 / GIT_EXIT=0`；`PS1_SCANNED=1012 / PS1_ASCII_VIOLATIONS=0`；`ANDROID_GATE=SKIP`；`SITE_PKG_COUNT=1 / SITE_PKG=fluxlog-Setup-1.2.29.exe / SITE_VERSION_CHECK=PASS`；`CACHE_TRIM_RESULT=OK`（`CACHE_MOVED=...build_moved_20270101-165715`）。
- 说明：门禁在站点切到 1.2.29、release 顶层换成 1.2.29、README 改完之后跑；跑时 HEAD 仍为 `d028478`（改动未提交）。门禁通过后立即做 commit 1（`f4e1ed4`，工作树内容逐字节相同）；随后新增的收口文档（本文件、`docs\handoff-p3-memory-attribution-20270101.md`、台账 §103、AGENTS §7.72）都是**门禁白名单已注册**的 markdown（`docs\handoff-release-*` / `docs\handoff-p3-*` 在跑门禁前已登记，备份 `reports\release-129\gate-backup\task51-gate.ps1.bak-before-release129`）⇒ 沿用 B136-R「closure write touches only whitelisted markdown, run stands」口径，不重跑门禁。

## 6. Git / tag / GitHub Release

- commit 1 **`f4e1ed4`**（"release: FluxLog 1.2.29 for Windows (single-instance protection)"，13 文件：7 版本文件 + main.cpp + 2 测试修复 + README 双语 + release-notes-1.2.29.txt），已 push `origin/main`（`d028478..f4e1ed4`）。
- annotated tag **`v1.2.29`**（英文注解，`reports\release-129\tag-message-1.2.29.txt`；tag 对象 `b974dab277646295501d26ab5a7c96747dc8064f`），已 push。
- GitHub Release **`v1.2.29`**（标题 `FluxLog 1.2.29`，英文说明 `reports\release-129\github-release-notes-1.2.29.md`）：资产 `fluxlog-Setup-1.2.29.exe`（24,238,251 B）+ `fluxlog-android-1.2.28-arm64.apk`（44,230,434 B，随版本发布但版本保持 1.2.28）；`gh release view` 回读 `draft=false`、两资产 `state=uploaded`、列表标记 Latest。**坑**：`gh release create` 一次带两个资产时因 44 MB 安卓包上传超 300 s 命令上限被中断、留下 draft（exe 已传）；改为 `gh release upload` 单独补传（900 s 超时）+ `gh release edit --draft=false`。
- commit 2 = 收口文档提交（`AGENTS.md`、`docs\b81-ledger.md` §103、`docs\handoff-p3-memory-attribution-20270101.md`、本文件，以及历史未提交的 P0/P1/P2 交接、计划、调查原文），push `origin/main`。commit 正文英文（R9），subject 如 `docs: record the 1.2.29 release batch and P3 measurements`。

## 7. 未做 / 未验证

- 本轮**未做装机验收**：`D:\Program Files\fluxlog\fluxlog.exe` 仍是 1.2.28+26（sha16 `03A17757B82BF71C`），新包 `fluxlog-Setup-1.2.29.exe` 未在本机静默升级；单实例行为在 1.2.28+26 装机版上已验收（`docs\handoff-p0-update-install-20270101.md`），1.2.29 的差集只在版本字面量 + 同一份 main.cpp，**但 1.2.29 装机版行为未实测**。
- Android 未重建（有意）；真机在线升级未重验（站内安卓块仍是 1.2.28，手机无新版本可升）。
- 用户实例 PID 943732 运行中（1.2.28+26），新包需用户自行安装。

## 8. 下一阶段目标

1. 如需要，把 1.2.29 装机到本机（`Start-Process -Wait` 静默安装或手动双击）并复跑单实例验收（`reports\p0-single-instance-verify.ps1`）。
2. P3 续做见 `docs\handoff-p3-memory-attribution-20270101.md` §5：WPA 打开 ETL 或 `Heap` profile 重采；查 `day_log` upsert 触发点。
3. B137 间距批次与 B138 按 `docs\b137-spacing-plan.md` 排队。

## 9. 证据路径

- 版本：`apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart` ｜ worker A 报告（摘要见 §1）
- 构建：`reports\release-129\build-windows.ps1` / `build-windows.log` / `build-console.txt`
- 安装器：`reports\release-129\installer-console.txt` ｜ payload `release\payload_20270101-165353`
- 站点：`reports\release-129\publish-console.txt` ｜ `tools\publish\release-notes-1.2.29.txt`
- 门禁：`reports\release-129\gate-console.txt` ｜ `reports\release-129\gate-summary.txt` ｜ 真源 `reports\task51-gate\summary.txt`
- Git：commit `f4e1ed4` ｜ tag `v1.2.29` ｜ Release `https://github.com/kizemo/fluxlog/releases/tag/v1.2.29`
- 台账 `docs\b81-ledger.md` §103 ｜ AGENTS.md §7.72 ｜ 前任发版交接 `docs\handoff-b136-r-20261231.md`
