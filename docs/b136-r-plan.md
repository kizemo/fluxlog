# B136-R 计划 · 1.2.28 双通道发版（Windows 安装包 + 安卓 arm64 APK · 站内 + GitHub Release + tag · commit / push）

## 1. 背景与授权

- 上一棒（B136 W1/W2）已完成视觉 token 残项收口与 b113 日期边界测试修复，控制器亲跑门禁 run 2 / run 3 全绿，并已在 `D:\Program Files\fluxlog` 静默装机，供用户肉眼验证（3 项外观变化待用户确认）。
- 用户当轮指令：「刚才没有打包安卓版安装文件，请打包。另外请检查，安卓版是否实现了在线升级功能，如没有，请添加在线升级。」叠加此前指令：升级版本号 → 打包发版 Windows + 安卓 → commit / push → 更新 README → 用非技术语言汇报进度与下一阶段目标。
- **授权范围（R3 当轮放行）**：抬版本号、重新打包（Windows 安装包 + 安卓 arm64 APK）、站内替换、commit、push、annotated tag、GitHub Release、更新 README。
- R1：控制器不改 `apps\**` / `packages\**`；版本抬升由 worker 实施，控制器只做审计、派工、门禁、出包、发布、台账。

## 2. 安卓在线升级核查结论（控制器实跑取证，非文档转述）

**结论：安卓在线升级已实现且链路完整，本轮无需新增该功能。**

| 环节 | 落点 | 状态 |
|---|---|---|
| 版本检测 + APK 下载 + 校验 | `apps\desktop\lib\src\services\app_update_service.dart`（B88 W2） | 已有：读站内清单 `https://www.aiec.fun/fluxlog/version.json`，按 `platforms['android-arm64']` 判定版本；下载后校验 bytes + sha256；失败抛 `AppUpdateException` 且不留半截文件 |
| 升级弹层 + 拉起系统安装器 | `apps\desktop\lib\src\mobile\mobile_update_sheet.dart` | 已有：版本号 / 说明 / 进度条 / 下载并安装 / 稍后 |
| 平台通道 | `MainActivity.kt`（`fluxlog/app_update` → `installApk`） | 已有 |
| 权限与 FileProvider | `android\app\src\main\AndroidManifest.xml` | 已有：`REQUEST_INSTALL_PACKAGES` + `FileProvider`（`${applicationId}.fileprovider`）+ `<queries>` 的 VIEW 意图 |
| 站内清单安卓块 | `https://www.aiec.fun/fluxlog/version.json` | 已有：`platforms['android-arm64']` = {version, url, bytes, sha256} |
| 站内发布链 | `tools\publish\publish_site_delta.py --apk` | 已有（B88/B89 起，安卓版本与 Windows 版本解耦） |

**真正的缺口不是功能，而是「安卓包没跟着发」**：站内 `platforms['android-arm64'].version` 仍是 **1.2.26**（Windows 已是 1.2.27），手机端按清单判定「已是最新」⇒ 永远收不到更新。因此本轮的核心动作是**重建并发布安卓包**，把安卓通道抬到 1.2.28。

## 3. 版本与产物

- 版本：`1.2.27+25` → **`1.2.28+26`**（营销号 1.2.27→1.2.28，构建号 25→26）。
- 落点（7 个文件，worker 实施，**只改版本字面量与那条历次抬版注释链，不放宽任何断言、不增删用例**）：`apps\desktop\pubspec.yaml`、`lib\src\app_version.dart`、`lib\src\services\app_update_service.dart`（仅注释）、`test\b37_learning_display_test.dart`、`test\b38_learning_alignment_test.dart`、`test\b43_learning_seed_test.dart`、`test\task46_font_version_test.dart`。
- 产物：`release\fluxlog-Setup-1.2.28.exe`、`release\fluxlog-android-1.2.28-arm64.apk`。
- 安卓 versionCode = 26 > 线上 1.2.26 的 24 ⇒ 允许覆盖安装；签名须与已发布的 1.2.26 同 key（用 `apksigner` 比对证书）。

## 4. 棒次

| 棒 | 内容 | 承担 | 判据 |
|---|---|---|---|
| W1 | 版本抬升 1.2.28+26（7 个文件） | worker | `flutter analyze` 逐字 `No issues found!`；定向 4 个测试文件全绿；用例总数仍 2201 |
| W2 | 控制器亲跑官方门禁 | 控制器 | `GATE_FAILURES=0`，desktop = 2201 = 期望值，core 523/238/110/177，`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` |
| W3 | Windows 构建 + 打包安装器 + 安卓 arm64 APK 构建 | 控制器 | `WIN_BUILD_EXIT=0`、`APK_BUILD_EXIT=0`；产物字节数 + SHA256 留证 |
| W4 | 站内发布（双通道）+ 清单回读 | 控制器 | `publish_site_delta.py` exit 0；线上 `version.json` 顶层 = 1.2.28 且 `platforms['android-arm64'].version` = 1.2.28 |
| W5 | git：产品批 commit → push → tag `v1.2.28` → GitHub Release（exe + apk）→ 文档批 commit → push | 控制器 | subject / 标题 / 注解一律英文（R9）；服务端 digest 回读 |
| W6 | 台账 §93 + `AGENTS.md` §7.62 + handoff 文档 | 控制器 | 数字盘上回读、落盘后独立复核 |

## 5. 门禁与顺序约束（关键）

- `-ExpectDesktopTests 2201`（版本抬升不增删用例，期望值取实测）。
- **`SITE_VERSION_CHECK` 的口径**：把站内 `version.json` 与 `release\` 下**那唯一一个** `fluxlog-Setup-*.exe` 比（版本号 + 字节数 + sha256 + 下载链接版本）。因此本地替换安装包与站内发布不能让两者错位：
  - 门禁 run 1 在**替换前**跑（站内 1.2.27 = 本地 1.2.27）；
  - 站内发布后再跑**最终门禁 run 2**（站内 1.2.28 = 本地 1.2.28）。
- `ANDROID_GATE` 默认 OFF（本轮无真机 ⇒ `ANDROID_GATE=SKIP`；设备级验收本机无法完成，如实登记为未验项）。
- `PS1_ASCII`：新建 `.ps1` 一律纯 ASCII（中文正文放 UTF-8 staging）。

## 6. R4 归档（只改名，不删除）

- `release\fluxlog-Setup-1.2.27.exe` → `release\fluxlog-Setup-1.2.27.exe.published-kept`
- `release\fluxlog-android-1.2.26-arm64.apk` → `release\fluxlog-android-1.2.26-arm64.apk.published-kept`
- `release\_candidate-b136\` → 改名归档（1.2.28 已含 B136 全部代码）
- 顶层最终：`release\fluxlog-Setup-1.2.28.exe`（唯一一个）与 `release\fluxlog-android-1.2.28-arm64.apk`

## 7. 本棒不做（留给下一棒）

- **B137** 间距字面量收口（≈28 处 / 15 文件）与 **B138** 通用字号阶梯 token 真源立项（B136 已登记；F 项本项目**没有**通用字号阶梯真源，`density_profile.dart` 只有 `bodySize / lineHeight / labelSize / h2Size / padH / padV / gapSec`）——两族都需要先立 token 真源，属设计性工作，不塞进发版批。
- 安卓真机装机验收（本机无设备）。
- B136 的 3 项外观变化仍待用户肉眼确认（不得凭 widget 契约记 PASS）。
