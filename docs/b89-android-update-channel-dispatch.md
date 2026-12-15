# B89 派工书 · 安卓在线升级「版本真源收口」（防 Windows 发版打断安卓升级通道）

> 本派工书是**唯一实现契约**（AGENTS.md R8）。worker 不得自行扩大范围。
> 控制器（root session）不写 `apps/**` 与 `packages/**`，实现只经本派工。
> 来源：B88 收工时 `docs/handoff-b88-20261214.md` §9「下一步建议」第 3 项
> （版本真源收口）。真机取证项（建议 1/2）本轮因设备离线（`adb devices` 为空，坑 229）不可做。

---

## 0. 本批要修的两个真实缺陷（控制器已坐实，不是重构洁癖）

线上清单 `https://www.aiec.fun/fluxlog/version.json` 现状（2026-12-14 回读）：

```json
{
  "version": "1.2.22",                  // ← 顶层版本 = **Windows** 版
  "platforms": {
    "windows-x86_64": { "url": ".../fluxlog-Setup_1.2.22_x64-setup.exe", "signature": "" },
    "android-arm64": {
      "url": ".../fluxlog-android_1.2.22_arm64.apk",
      "bytes": 42180033,
      "sha256": "68b1dec5...",
      "signature": ""
      // ← **没有 version 字段** ⇒ 客户端无从知道「安卓侧现在是哪个版本」
    }
  },
  "history": [ ... ]
}
```

| 编号 | 缺陷 | 根因（已定位到行） | 后果 |
|---|---|---|---|
| **D1** | **Windows-only 发版会把 `android-arm64` 键整个丢掉** | `tools/publish/publish_site_delta.py` 的 `build_manifest()` 每次**重建** `platforms` 字典，只在 `apk` 参数非空时写 `android-arm64`；`--apk` 缺席 ⇒ 该键消失 | 下一版只要是 Windows-only 发布，**安卓应用内升级通道当场断掉**（客户端 `parseManifest()` 见 `platforms['android-arm64']` 缺失即返回 null ⇒ 永不提示更新），且 Android 用户**再也无法自更新**，只能手动下载 APK |
| **D2** | **客户端拿 Windows 版本跟安卓本地版本比** | `apps/desktop/lib/src/services/app_update_service.dart` 的 `parseManifest()` 读顶层 `decoded['version']`（= Windows 版）再 `compareVersions(serverVersion, currentVersion)` | Windows 发版把顶层版本抬高（如 1.2.23）后，安卓端（1.2.22）会误判「有新版本」→ 弹更新提示 → 下载**同版本** APK（假提示 + 白下 42 MB）；D1 即使修好（保留块），D2 仍会误触 |

**本批的修法（控制器已裁决，worker 不要自创协议）**：让「安卓版本」成为**平台块自己的字段**，
客户端按**安卓版本**判定，发布脚本**保证该字段存在且不被 Windows-only 发布抹掉**。

---

## 1. 目标（本 worker 负责的部分 = W1）

| 编号 | 交付 | 验收判据（硬） |
|---|---|---|
| **W1** | 客户端版本判定改用**安卓平台自己的版本** | `flutter analyze` 逐字 `No issues found!`；`test/app_update_service_test.dart` 全绿且**新增用例 ≥ 6 条**；全量 `flutter test` 全绿并报出最终通过数 |

**不属于本 worker**：发布脚本 `tools/publish/publish_site_delta.py` 的改动、夹具验证、
门禁全量复跑、上站、出包、commit/push —— 全部由控制器做。

---

## 2. 写集表（只有这些路径可写；越界即违规）

| 行 | 独占路径 | 内容 |
|---|---|---|
| **S1** | `apps/desktop/lib/src/services/app_update_service.dart` | 版本判定逻辑（见 §3） |
| **S2** | `apps/desktop/test/app_update_service_test.dart` | 单测扩充（见 §4） |
| **S3** | `reports/b89/`（仅 worker 自己的日志：`b89w1-*.log` / `b89w1-*.txt`） | 证据落盘；控制器已登记门禁白名单 |

**写集之外任何文件被改动 = 违规**（控制器用 `git status --porcelain=v1 -uall` 前后比对 + mtime 复核双判据检查，AGENTS.md 坑 223）。
若确实必须改写集外的文件：**停手、回报控制器**，由控制器在派工书里追认补登后再改。

---

## 3. W1 契约（照此实现，别自创协议）

### 3.1 判定口径

- **安卓版本 = `platforms['android-arm64'].version`**（新字段，由发布脚本写入）。
- **该字段缺失时回退到顶层 `version`** —— 这是**必须的兼容路径**，不是可选优化：
  线上清单当前**还没有**这个字段（要等下一版发布才带上），若不回退，
  安卓 1.2.21 的机器会**失去**升级到 1.2.22 的通道 = 回归。回退后行为与今天完全一致。
- 判定「有新版本」= `compareVersions(androidVersion, currentVersion) > 0`，
  其中 `androidVersion` 是上面那条「平台块优先、缺失才回退」的版本号。
- 版本号格式校验沿用既有 `kAppUpdateVersionPattern`（纯数字段 `^\d+(\.\d+)*$`）；
  平台块里的 `version` 若不是合法数字段 ⇒ 视为**该字段无效**，按「缺失」处理（回退顶层），
  **不要**整个判 null（那会让「平台块里 version 是脏数据」把升级通道一并关掉）。
- `AppUpdateInfo.version` = **安卓版本**（不是顶层 Windows 版本）。弹层显示的就是它。

### 3.2 判定顺序（保持既有健壮性口径不变）

1. `decoded` 不是 Map ⇒ null
2. `decoded['platforms']` 不是 Map ⇒ null
3. `platforms['android-arm64']` 不是 Map ⇒ null（本站没有安卓包 ⇒ 静默跳过，**沿用既有口径**）
4. 安卓版本 = 平台块 `version`（合法数字段时）否则顶层 `version`（合法数字段时）；
   两者都不合法 ⇒ null
5. `compareVersions(安卓版本, currentVersion) <= 0` ⇒ null
6. 平台块 `url` 缺失 / 不可解析 / 无 authority / scheme 非 http(s) ⇒ null
7. 其余（`bytes` / `sha256` / `notes`）沿用既有取值口径，**不要改**

### 3.3 不得改动的东西

- `checkForUpdate()` 的「任何异常都返回 null、绝不抛给 UI」契约 —— 一字不动。
- `downloadApk()` 的落盘 / 校验 / `.part` → rename / 失败不留半截文件逻辑 —— **一字不动**。
- 纯 Dart `_Sha256` 实现 —— **一字不动**。
- 版本比较仍**必须复用** `lib/src/app_version.dart` 既有 `compareVersions(a, b)`，**不许**另写一套。
- 零新依赖（`dart:io` 的 `HttpClient`，不引 `http` / `crypto`）。
- 清单 URL 常量 `kAppUpdateManifestUrl` 不变（本批**不改**清单地址，控制器已在服务器侧解决）。

### 3.4 注释口径

文件头注释里「唯一真源 = 站内清单」那段要更新为：**安卓版本以平台块 `version` 为准，
缺失时回退顶层 `version`（兼容旧清单）**。注释用中文，与该文件既有风格一致。

---

## 4. 单测（`test/app_update_service_test.dart`，在既有 16 例基础上新增 ≥ 6 例）

新增用例**必须覆盖**以下语义（每条一个 `test(...)`，group 名沿用既有 `::B88-U5::` 风格，
本批用 `::B89-U*::` 前缀）：

| 编号 | 语义 |
|---|---|
| U1 | 平台块带 `version`（如 `1.9.9`）、顶层 `version` **相同或更低** ⇒ **返回该更新**（安卓版本独立于 Windows 版本，这是本批的核心正向用例） |
| U2 | 顶层 `version` 更高（如 `1.9.9`）但平台块 `version` 与本机**相同** ⇒ 返回 **null**（**D2 回归用例：Windows 发版不得误触安卓提示**） |
| U3 | 平台块 `version` 更高 ⇒ 返回更新，且 `info.version` **等于平台块的版本**（不是顶层版本） |
| U4 | 平台块**没有** `version` 字段 ⇒ 回退顶层 `version`：顶层更高 ⇒ 返回更新（旧清单兼容路径） |
| U5 | 平台块 `version` 是**脏数据**（如 `"abc"` / `"1.2.x"`）⇒ 按「缺失」处理并回退顶层：顶层更高 ⇒ 返回更新（脏平台版本不得关掉通道） |
| U6 | 平台块 `version` 与本机**相同**、顶层更高 ⇒ 返回 null（同 U2 的另一写法，可与 U2 合并，但**必须至少覆盖 U2 语义**） |

另外建议补一条：平台块 `version` **更旧**（如本机 1.2.22、平台块 1.2.10）⇒ null（不得提示倒退升级）。

---

## 5. 硬约束（违反即打回）

1. **只写 §2 写集表内的路径**；`packages/**` 一律不写。
2. **不新增 pub 依赖**。
3. **不 commit / push / tag / 发 Release / 上站 / 出安装包** —— 这些是控制器的活。
4. Dart 源：**LF、无 BOM**、`print(` 在 `lib/` 里 = 0。
5. 不改 `apps/desktop/pubspec.yaml`（本批**不抬版本**，1.2.22+20 保持）。
6. 不改其它任何测试文件（既有全量用例数只允许**增加**，不允许改断言语义）。
7. 桌面端（Windows）编译不得因此崩（本批改动只在服务层，但 `flutter build windows` 仍要能过 `flutter analyze`）。
8. 若你认为契约本身有问题（例如回退逻辑有歧义）：**先回报控制器**，不要自行改口径。

---

## 6. worker 自验（必须跑，并把日志落盘到 `reports/b89/`）

| 项 | 命令 | 期望 |
|---|---|---|
| W6 | `flutter analyze`（在 `apps/desktop`） | **逐字** `No issues found!`，error/warning/info 全 0（**两个流都落盘**：stdout 与 stderr，坑 224） |
| W7 | `flutter test test/app_update_service_test.dart` | 全绿；报出**该文件的用例数**（既有 16 + 新增 ≥ 6） |
| W8 | `flutter test`（全量，`--reporter compact`） | 全绿；**记录最终通过数**（控制器要拿它当门禁 `-ExpectDesktopTests` 的实参） |

- 测试前若 `apps/desktop/build/test_cache/build` 存在，先 `Move-Item` **改名挪走**（不要删），否则 OS Error 183 挂死。
- 环境变量（每个新进程都要设）：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
- Flutter 路径：`F:\soft\flutter\flutter\bin\flutter.bat`
- 日志落 `reports/b89/`（如 `reports/b89/b89w1-analyze.out.log`、`b89w1-analyze.err.log`、`b89w1-test-update.log`、`b89w1-test-full.log`）。
- 镜像：`https://pub.flutter-io.cn`、`https://storage.flutter-io.cn`（**进程内设置**，不要写进仓库文件）。
- 本批**不需要**构建 APK（不出包、不发版）。

---

## 7. 回报格式（worker 最终回答必须逐条给）

1. 实际改动的文件清单（路径 + 字节数 + sha256 前 16 位），并声明**写集外零改动**；
2. W6–W8 的**逐字关键行**（`No issues found!` / 单测文件用例数 / 全量通过数 / 退出码）；
3. 新的判定口径**逐字描述**（平台块优先 / 回退 / 脏数据怎么处理），以及 `AppUpdateInfo.version` 现在装的是什么；
4. 新增单测的**清单**（编号 → 语义 → 断言要点）；
5. **未做 / 未验证 / 已知限制**（例如：本批**没有真机取证** —— 设备离线，坑 229；线上清单尚无平台块 `version` 字段，回退路径要等下一版发布才会被新清单覆盖）；
6. 若被写集或依赖问题卡住：**如实说明卡点与已试过的路**，不要绕过去硬写。
