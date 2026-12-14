# B88 派工书 · 版本抬升 1.2.22+20 + 安卓版在线升级（自动检测 / 自动升级）

> 本派工书是**唯一实现契约**（AGENTS.md R8）。worker 不得自行扩大范围。
> 控制器（root session）不写 `apps/**` 与 `packages/**`，实现只经本派工。
> 用户当轮指令原文（2026-12-14）：「1. 升级版本号打包安装文件，commit、push，提交到Github和aiec；
> 2. 安卓版安装文件也上传到aiec.fun，在安装页面，添加安装版文件apk下载路径；
> 3. 安卓版增加在线升级功能，可以自动检测版本、自动升级。」

---

## 1. 目标（本 worker 负责的部分）

| 编号 | 交付 | 验收判据（硬） |
|---|---|---|
| **W1** | 源码版本抬到 **`1.2.22+20`**（营销号 1.2.21→1.2.22，构建号 19→20） | `pubspec.yaml` 逐字 `version: 1.2.22+20`；`kAppVersion='1.2.22'`、`kAppBuildNumber='20'`、`kAppVersionFull='1.2.22+20'`；既有版本一致性测试全绿 |
| **W2** | **安卓版在线升级**：自动检测版本 + 自动升级 | 服务层有单测；`flutter analyze` 逐字 `No issues found!`；release arm64 APK 能构建出包（Kotlin + Dart 编译通过） |

**不属于本 worker**：出 Windows 安装包、上站、GitHub Release、commit/push/tag、门禁全量复跑 —— 全部由控制器做。

---

## 2. 写集表（只有这些路径可写；越界即违规）

| 行 | 独占路径 | 内容 |
|---|---|---|
| **S1** | `apps/desktop/pubspec.yaml` | 仅 `version:` 一行 → `1.2.22+20` |
| **S2** | `apps/desktop/lib/src/app_version.dart` | 仅 `kAppVersion` / `kAppBuildNumber` 两个常量 |
| **S3** | `apps/desktop/test/b37_learning_display_test.dart`<br>`apps/desktop/test/b38_learning_alignment_test.dart`<br>`apps/desktop/test/b43_learning_seed_test.dart`<br>`apps/desktop/test/task46_font_version_test.dart` | 仅把版本字面量 `1.2.21` / `19` / `1.2.21+19` 抬到 `1.2.22` / `20` / `1.2.22+20`；**不得**改这些文件里的任何断言结构或其它用例 |
| **S4** | `apps/desktop/lib/src/services/app_update_service.dart`（**新建**） | 版本检测 + APK 下载服务 |
| **S5** | `apps/desktop/lib/src/mobile/mobile_update_sheet.dart`（**新建**） | 「发现新版本」弹窗 + 下载进度 + 安装触发 |
| **S6** | `apps/desktop/lib/src/mobile/mobile_more_tab.dart` | 移动端「更多」页加「检查更新」入口 + 启动后自动检测的接线 |
| **S7** | `apps/desktop/lib/src/mobile/mobile_strings.dart` | 新增文案键（中文态 + 英文态各一份） |
| **S8** | `apps/desktop/android/app/src/main/kotlin/com/fluxlog/app/MainActivity.kt` | MethodChannel「安装 APK」 |
| **S9** | `apps/desktop/android/app/src/main/AndroidManifest.xml` | `REQUEST_INSTALL_PACKAGES` 权限 + FileProvider 声明 |
| **S10** | `apps/desktop/android/app/src/main/res/xml/file_paths.xml`（**新建**） | FileProvider 路径配置 |
| **S11** | `apps/desktop/test/app_update_service_test.dart`（**新建**） | 服务层单测 |

**写集之外任何文件被改动 = 违规**（控制器会用 `git status --porcelain=v1 -uall` 前后比对 + mtime 复核双判据检查，AGENTS.md 坑 223）。
若确实必须改写集外的文件：**停手、回报控制器**，由控制器在派工书里追认补登后再改。

---

## 3. W1 版本抬升口径

- 抬到 **`1.2.22+20`**（营销号 +1、构建号 +1）。理由：本次含新功能（在线升级），按前例（B49/B50/B52/B66/B74/B80）营销号随功能抬。
- 常量源唯一 = `apps/desktop/lib/src/app_version.dart`（**手写常量**，不引 `package_info_plus`）。
- `test/task39_about_version_test.dart` 是**结构化**断言（读 pubspec 与常量比对），**不需要改**，改错反而红 —— 先跑一遍确认它是否仍绿。
- 既有 4 个含字面量的测试文件里，版本字面量出现在 group 名、注释、`expect(...)`、`reason:` 里 —— **全部**要抬到新版本，保持语义一致。
- `lib/src/providers.dart:1004` 的 `currentVersion = kAppVersion` 是常量引用，**不改**。

---

## 4. W2 安卓在线升级：契约（照此实现，别自创协议）

### 4.1 版本清单来源（唯一真源）

- URL：`https://www.aiec.fun/fluxlog/version.json`（**站内**根清单，HTTPS）
- 结构（控制器会保证线上就是这个样子）：

```json
{
  "version": "1.2.22",
  "sha256": "<windows exe sha256>",
  "bytes": 23411201,
  "pub_date": "2026-12-14T00:00:00Z",
  "release_url": "https://www.aiec.fun/fluxlog/study/software/",
  "notes": "版本说明",
  "platforms": {
    "windows-x86_64": { "url": ".../fluxlog-Setup_1.2.22_x64-setup.exe", "signature": "" },
    "android-arm64": {
      "url": "https://www.aiec.fun/fluxlog/study/software/fluxlog-android_1.2.22_arm64.apk",
      "bytes": 41755536,
      "sha256": "<apk sha256>",
      "signature": ""
    }
  },
  "history": [ ... ]
}
```

- **本批只支持 `android-arm64` 单架构**（与线上的 APK 一致）。`platforms['android-arm64']` 缺失 ⇒ 视为「本站没有安卓包」⇒ **不弹窗、不报错**（静默跳过）。

### 4.2 服务层（`app_update_service.dart`）

- **不新增任何 pub 依赖**（本项目当前 `pubspec.yaml` 里没有 `http`）⇒ 用 `dart:io` 的 `HttpClient`；用 `path_provider`（已有）取缓存目录。
- 对外 API（名字可微调，**行为必须等价**）：

```dart
class AppUpdateInfo {
  final String version;      // 服务端版本，如 1.2.23
  final String url;          // APK 直链
  final int? bytes;          // 期望字节数
  final String? sha256;      // 期望 sha256（小写）
  final String? notes;       // 版本说明（可空）
}

class AppUpdateService {
  // 构造函数允许注入 fetcher / 目录路径 ⇒ 单测不需要真网络
  AppUpdateService({Future<String> Function(Uri uri)? fetchText, Directory? cacheDir});

  Future<AppUpdateInfo?> checkForUpdate();   // 无更新 / 数据异常 ⇒ 返回 null（绝不抛给 UI）
  Future<File> downloadApk(AppUpdateInfo info, {void Function(int received, int total)? onProgress});
}
```

- 版本比较**必须复用** `lib/src/app_version.dart` 里已有的 `compareVersions(a, b)`（返回 1/‑1/0），不要另写一套。
- 判定「有新版本」= `compareVersions(serverVersion, kAppVersion) > 0`。
- **健壮性硬要求**（都要有单测覆盖）：
  - 网络失败 / 超时 / 非 200 ⇒ 返回 `null`，**不抛异常**；
  - JSON 解析失败 / 缺 `version` / `platforms['android-arm64']` 缺失 ⇒ 返回 `null`；
  - `version` 不是数字段（脏数据）⇒ 不崩，返回 `null`；
  - 下载失败（中途断流）⇒ 抛可读异常，由 UI 显示「下载失败，请稍后重试」，**不得静默**。
- 下载时若 `info.bytes` / `info.sha256` 有值 ⇒ 落盘后**校验**（字节数 + sha256）；不匹配 ⇒ 删除临时文件并报错。
- 下载目标落在**应用缓存目录**（`getTemporaryDirectory()` 或 `getApplicationCacheDirectory()`），文件名如 `fluxlog-update-<version>.apk`；下载前先清同版本旧文件。

### 4.3 Android 侧：拉起系统安装界面（"自动升级"的落地动作）

- **不允许**做静默安装（Android 不允许）—— 口径 = **自动检测 + 自动下载 + 拉起系统安装界面，用户点确认**。台账措辞按此口径，不要写成「静默升级」。
- Dart → 原生：MethodChannel 名 `fluxlog/app_update`，方法 `installApk`，参数 `{"path": "<绝对路径>", "mimeType": "application/vnd.android.package-archive"}`。
- Kotlin（`MainActivity.kt`）实现：
  - 用 `FileProvider` 把 APK 路径转成 `content://` URI（`androidx.core.content.FileProvider.getUriForFile`），intent = `Intent(Intent.ACTION_VIEW)` + `setDataAndType(uri, mime)` + `FLAG_GRANT_READ_URI_PERMISSION` + `FLAG_ACTIVITY_NEW_TASK`；
  - `MainActivity` 里现有逻辑（通知、其它 MethodChannel）**一字不动**，只在 `configureFlutterEngine` 里**新增**一个 channel handler；
  - `resolveActivity` 为空（系统没有安装器）⇒ 返回 `{"ok": false, "error": "no-installer"}`。
- Manifest（`AndroidManifest.xml`）：
  - 加 `<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />`；
  - 加 `<provider android:name="androidx.core.content.FileProvider" android:authorities="${applicationId}.fileprovider" android:exported="false" android:grantUriPermissions="true"><meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/file_paths" /></provider>`；
  - `file_paths.xml` 至少覆盖缓存目录（`<cache-path name="cache" path="." />` 与 `<external-cache-path name="ext_cache" path="." />`）。
  - **`androidx.core` 是否已在依赖里**：先看 `apps/desktop/android/app/build.gradle(.kts)`；若没有，加 `implementation("androidx.core:core-ktx:1.13.1")`（该文件属写集外 ⇒ **先回报控制器追认**，或改用**不依赖 androidx 的写法**：`content://` 需要 FileProvider；若不想动 gradle，可改为把 APK 下载到**外部公共目录**并用 `file://` + `StrictMode` 放行 —— 但 Android 7+ 禁止 `file://` ⇒ **推荐走 FileProvider**）。**先回报再动 gradle**。

### 4.4 UI 接线（移动端）

- 入口：**移动端「更多」标签页**（`mobile_more_tab.dart`）加一条「检查更新」，点击 ⇒ 调 `checkForUpdate()`；无更新 ⇒ toast/提示「已是最新版本」；有更新 ⇒ 弹窗显示新版本号 + 说明 + 「下载并安装」/「稍后」。
- **自动检测**：App 启动后（移动端 shell 就绪后）**延迟约 2 秒**静默检测一次；发现新版本 ⇒ 弹同一个弹窗；检测失败**静默**（不打扰）。
  - ⚠️ 自动弹窗不许在桌面端出现；检测调用必须用 `defaultTargetPlatform == TargetPlatform.android` 守卫。
- 弹窗（`mobile_update_sheet.dart`）下载时显示**进度**（字节或百分比），完成后调 `installApk` 拉起系统安装界面。
- 文案走 `mobile_strings.dart`：**中文态与英文态各一份**，**英文态不许残留中文**（B87-W5 F1–F6 的教训）。新增键建议：`updateCheck` / `updateChecking` / `updateUpToDate` / `updateNewVersion` / `updateDownload` / `updateInstalling` / `updateDownloadFailed` / `updateLater`。
- **不新增设计语言**：复用移动端既有卡片 / 按钮 / 弹窗样式与 `mobile_strings.dart` 现有写法。

### 4.5 单测（`test/app_update_service_test.dart`，≥ 8 例）

必须覆盖：① 服务端版本更高 ⇒ 返回该版本与 URL；② 版本相同 ⇒ `null`；③ 服务端更旧 ⇒ `null`；④ 缺 `platforms['android-arm64']` ⇒ `null`；⑤ JSON 非法 ⇒ `null`；⑥ 抛异常（网络失败）⇒ `null`；⑦ 下载成功且 sha256/bytes 匹配 ⇒ 文件存在；⑧ sha256 不匹配 ⇒ 抛错且不留下文件。

---

## 5. 硬约束（违反即打回）

1. **只写 §2 写集表内的路径**；`packages/**` 一律不写（本批不需要动任何纯 Dart 包）。
2. **不新增 pub 依赖**；需要 HTTP 就用 `dart:io`。
3. **不 commit / push / tag / 发 Release / 上站 / 出安装包** —— 这些是控制器的活。
4. `.ps1` 不写（本批无脚本）；若不得不写，**纯 ASCII + CRLF**。
5. Dart 源：**LF、无 BOM**。
6. 中文文案只进 `mobile_strings.dart`；**英文态零中文残留**。
7. **Windows 桌面端必须仍能编译**（本批新增代码不得让 `flutter build windows` 崩）。
8. `print(` 在 `lib/` 里 = 0。
9. 桌面端**不得**出现安卓专属 UI（守卫到 `defaultTargetPlatform`）。

---

## 6. worker 自验（必须跑，并把日志落盘到 `reports/b88/`）

> `reports/b88/**` 是证据目录，worker 可写（控制器已登记门禁白名单）。

| 项 | 命令 | 期望 |
|---|---|---|
| W6 | `flutter analyze`（在 `apps/desktop`） | **逐字** `No issues found!`，error/warning/info 全 0（两个流都落盘） |
| W7 | `flutter test test/app_update_service_test.dart` | 全绿 |
| W8 | `flutter test`（全量，`--reporter compact`） | 全绿；**记录最终通过数**（控制器要拿它当门禁 `-ExpectDesktopTests` 的实参） |
| W9 | `flutter build apk --release --target-platform android-arm64` | exit 0，产出 `apps/desktop/build/app/outputs/flutter-apk/app-release.apk`；记录字节数 + sha256 |

- 构建/测试前若 `apps/desktop/build/test_cache/build` 存在，先 `Move-Item` **改名挪走**（不要删），否则 OS Error 183 挂死。
- 环境变量（每个新进程都要设）：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
- Flutter 路径：`F:\soft\flutter\flutter\bin\flutter.bat`
- 日志落 `reports/b88/`（如 `reports/b88/analyze.log`、`apk-build.log`、`test-full.log`）。
- 镜像：`https://pub.flutter-io.cn`、`https://storage.flutter-io.cn`（**进程内设置**，不要写进仓库文件）。

---

## 7. 回报格式（worker 最终回答必须逐条给）

1. 实际改动的文件清单（路径 + 字节数 + sha256 前 16 位），并声明**写集外零改动**；
2. W6–W9 的**逐字关键行**（`No issues found!` / 通过用例数 / `BUILD_EXIT=0` / APK 字节数与 sha256）；
3. 版本抬升后的三处口径（`pubspec` / `kAppVersion` / `kAppVersionFull`）逐字回读；
4. 自动升级链路的**实际行为描述**（检测时机、下载落点、校验、安装界面如何拉起、失败如何提示）；
5. **未做 / 未验证 / 已知限制**（例如：只支持 arm64 单架构；无法静默安装，需用户点系统安装确认；真机未验证 —— 本批 worker 不做真机取证，控制器随后做）；
6. 若被写集或依赖问题卡住：**如实说明卡点与已试过的路**，不要绕过去硬写。
