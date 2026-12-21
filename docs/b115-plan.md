# B115 计划 · 1.2.26+24 版本抬升 + 候选安装包 + 本机装机验收

- 批次号：**B115**（承接 B114）
- 开工日期：2026-12-21
- 上棒交接：`docs\handoff-b114-20261221.md`（§7 第 2 项「发版 1.2.26（需用户 R3 授权）」的前半段）
- 上批台账：`docs\b81-ledger.md` §69
- 本批台账：`docs\b81-ledger.md` §70
- 开工基线：`HEAD=0b9c10d`（= `origin/main`），工作树干净，AHEAD/BEHIND = 0 0
- 本批性质：**控制器 + 1 个 worker 子会话**（唯一 `apps\**` 改动 = 版本抬升）

---

## 1. 当轮授权口径（R3 边界）

用户 2026-12-21 问卷选定：**「出 1.2.26 候选包装机验收（推荐）」**。

| 动作 | 本棒授权 | 说明 |
|---|---|---|
| 版本抬升 `1.2.25+23` → `1.2.26+24` | ✅ | 本棒目标本体 |
| `flutter build windows --release` + NSIS 出候选 exe | ✅ | 用户明选「出候选包」 |
| 本机静默装机 + 盘上回读验收 | ✅ | 用户明选「装机验收」 |
| 站内包替换 / GitHub Release / tag / push | ❌ | **未授权**，须另行取得 R3 授权 |
| `git add` / `commit` / `push`（任何 git 写操作） | ❌ | 本棒无 git 写授权（§7 第 5 项延续） |
| 观感验收（逐页肉眼） | ❌ | 仍欠 B110 的账，需用户肉眼过 |

⇒ **1.2.26 候选包只落在隔离目录 `release\_candidate-1.2.26-b115\`**，
`release\` 顶层唯一 exe 仍是已发布的 `fluxlog-Setup-1.2.25.exe`（B75 候选包隔离先例）。
这样站内版本一致性检查（`reports\b53-site-version-check.py`，要求 `release\` 顶层恰好一个包且与站内 version.json 匹配）保持 PASS。

---

## 2. 写集表（R1；实现只能经 worker 子会话）

| 行 | 拥有者 | 路径（相对仓库根） | 动作 |
|---|---|---|---|
| W1 | **worker 子会话** | `apps\desktop\pubspec.yaml` | `version: 1.2.25+23` → `version: 1.2.26+24` |
| W1 | **worker 子会话** | `apps\desktop\lib\src\app_version.dart` | `kAppVersion` → `'1.2.26'`；`kAppBuildNumber` → `'24'` |
| W1 | **worker 子会话** | `apps\desktop\lib\src\services\app_update_service.dart` | 第 95 行注释示例 `1.2.25` → `1.2.26`（仅注释） |
| W1 | **worker 子会话** | `apps\desktop\test\b37_learning_display_test.dart` | 版本字面量 + 组标题 + 版本阶梯注释 |
| W1 | **worker 子会话** | `apps\desktop\test\b38_learning_alignment_test.dart` | 同上 |
| W1 | **worker 子会话** | `apps\desktop\test\b43_learning_seed_test.dart` | 同上 |
| W1 | **worker 子会话** | `apps\desktop\test\task46_font_version_test.dart` | 同上 |
| C | 控制器 | `docs\b115-plan.md` | 本计划 + §3 派工书（唯一实现契约） |
| C | 控制器 | `docs\b81-ledger.md` | 新增 §70（B115 收口台账） |
| C | 控制器 | `AGENTS.md` | 新增 §7.39（B115 收口快照） |
| C | 控制器 | `docs\handoff-b115-20261221.md` | 本棒交接 |
| C | 控制器 | `reports\task51-gate.ps1` | **仅** `$patterns` 追加 B115 白名单段（不改计数 / 阈值 / 判红规则） |
| C | 控制器 | `reports\b115\*` | 本棒证据（门禁副本、构建日志、装机回读） |
| C | 控制器 | `release\_candidate-1.2.26-b115\*` | 候选安装包 + payload 暂存（`.gitignore` 已忽略，不入库） |

**边界（须如实登记，不得记 PASS）**
1. `release\` 顶层唯一可分发包仍是 **1.2.25**（已发布、站内同版本）；本棒**不产**新的可分发包。
2. 本棒**不 commit、不 push、不打 tag、不发 GitHub Release、不替换站内包**（R3 / git 写授权未取得）。
3. 本棒**不做**界面肉眼观感验收。
4. Android APK **未构建**、真机 **未装**（本棒范围 = Windows 本机；安卓列为下阶段项）。
5. `packages\**` 零改动。
6. 门禁脚本与 `reports\` 证据不入库（`.gitignore` 第 57 行 `reports/`、第 58 行 `.superpowers/`）⇒ `$patterns` 白名单是**本机状态**，新机器 / 新会话须重新登记，否则 `OUT_OF_SET` 判红。

---

## 3. 派工书 · W1（唯一实现契约）

> **给 worker 子会话的口径声明（R8）**：本子会话**未覆盖模型**（继承本会话模型）+ **显式 `effort=max`**。
> 依据 AGENTS.md §2 R8 末句：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 键已于 2026-12-15 从运行时目录移除，
> 且本运行时要求 `provider/model` 语法、拒绝 `custom_provider:` 前缀形式 ⇒ 按 R8 规定**不猜键重试**，
> 改用「不覆盖模型 + 显式 effort」，并在台账登记这是对 R8 的偏离（B115 唯一一次 R8 偏离）。

**目标**：把应用版本从 `1.2.25+23` 抬到 `1.2.26+24`，让源码常量、`pubspec.yaml` 与既有版本守卫测试四者逐字同源。

**写集（只许写这 7 个文件，一个字节都不许多写）**
1. `apps\desktop\pubspec.yaml`
2. `apps\desktop\lib\src\app_version.dart`
3. `apps\desktop\lib\src\services\app_update_service.dart`（**只改第 95 行注释里的示例版本号**）
4. `apps\desktop\test\b37_learning_display_test.dart`
5. `apps\desktop\test\b38_learning_alignment_test.dart`
6. `apps\desktop\test\b43_learning_seed_test.dart`
7. `apps\desktop\test\task46_font_version_test.dart`

**改动内容（逐处）**
- `pubspec.yaml`：`version: 1.2.25+23` → `version: 1.2.26+24`（行首无缩进，逐字替换）。
- `app_version.dart`：`const String kAppVersion = '1.2.25';` → `'1.2.26'`；`const String kAppBuildNumber = '23';` → `'24'`。
- `app_update_service.dart` 第 95 行：`/// **安卓侧**的新版本号（如 \`1.2.25\`，已 \`trim\`）。` → `1.2.26`。
- 四个测试文件：把版本字面量 `1.2.25` → `1.2.26`、`23` → `24`、`1.2.25+23` → `1.2.26+24`，
  以及组标题 / 测试名里的版本串一并同步；**版本阶梯历史注释**（那段「B43 抬版 1.2.7+8 → … → B109 出包前抬版 1.2.25+23」）**保持原样不改**，只在**末尾追加**一条：
  `B115 出包前抬版 1.2.26+24（营销号 1.2.25→1.2.26，构建号 23→24）`。

**硬约束**
- **不许新增 / 删除测试用例**：4 个测试文件的用例数必须保持原样（desktop 总数 = 2043 不变），只改字面量。
- **不许**改 `package:` 名、依赖、`flutter:` 段、资产登记、任何功能代码。
- **不许**改 `packages\**` 下任何文件。
- **不许**跑 `flutter build`、**不许**碰 `release\`、**不许**任何 git 写操作（add/commit/push 一律不许）。
- 行尾与编码：`.dart` = LF、无 BOM；`pubspec.yaml` 保持它现有的行尾，不要整文件重排版、不要顺手格式化。
- 禁止 `print(`（R2：Dart 源 `print(` 计数 = 0）。

**自验（worker 必做，命令照抄）**
```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact test\b37_learning_display_test.dart test\b38_learning_alignment_test.dart test\b43_learning_seed_test.dart test\task46_font_version_test.dart
```
- `flutter analyze` 必须**逐字**输出 `No issues found!`（error / warning / info 全 0）。
- 四个测试文件必须全过。
- **不许**在同一条命令里既写文件又 `Move-Item`（MCode 沙箱会拒：`recursive write/delete target cannot be verified inside the workspace`）；要挪 `apps\desktop\build\test_cache\build` 就用工作区相对路径、单独一条命令、**不 `Set-Location`**、**只改名不删**。

**交付**：worker 回报「改了哪 7 个文件、每个文件改了几处、`analyze` 逐字输出、四个测试文件的结果、desktop 用例数是否仍为 2043」。

---

## 4. 门禁与验收（控制器亲跑）

1. **挪缓存**（R2 前置，单独一条命令，只改名不删）：
   `Move-Item -Path 'apps\desktop\build\test_cache\build' -Destination 'apps\desktop\build\test_cache\build_stale_b115_gate1'`
2. **权威门禁**：`reports\task51-gate.ps1 -ExpectDesktopTests 2043`（后台跑，约 17 分钟；stdout 只在终态后可见），
   以 `reports\task51-gate\summary.txt` 的 `RUN_AT` 复核，副本存 `reports\b115\gate-b115-run1.txt`。
   判据：`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=2043` = expected、五处 analyze 全 `VERBATIM`、
   `VIOLATIONS=0`、`OUT_OF_SET=0`、`PS1_ASCII_VIOLATIONS=0`、`SITE_VERSION_CHECK=PASS`。
3. **构建**：`flutter build windows --release`（镜像环境变量须进程内设置）⇒ `WIN_BUILD_EXIT=0`；
   `make_installer.ps1 -Version 1.2.26 -OutDir release\_candidate-1.2.26-b115 -SkipBuild` ⇒
   `release\_candidate-1.2.26-b115\fluxlog-Setup-1.2.26.exe`。
   装置既有保险：`make_installer.ps1` 拒绝覆盖同名包、payload 走白名单暂存（排除 `userdata` / `*.db` / `*.log`）。
4. **装机验收**（B110 / B75 先例）：静默 `/S` 安装 ⇒ `SETUP_EXIT=0` ⇒ 落点 `D:\Program Files\fluxlog\fluxlog.exe`，
   FileVersion = ProductVersion = **1.2.26+24**、SHA256、字节数；
   HKLM 64 位 Uninstall 键**恰好 1 条** `fluxlog_1.2.26`（B107 清理旧键机制须被真机证到），
   HKLM 32 位 / HKCU 各 0 条；启动后运行中进程 ≥ 1 且路径为落点 exe。
5. **越界比对**：门禁自带 `VIOLATIONS=0` + `OUT_OF_SET=0`；另人工核对 §2 写集表无未登记文件。

---

## 5. 下阶段（留给 B116 / 需用户裁决）

1. **发布 1.2.26**（站内替换 + GitHub Release + tag + push + commit）：须用户当轮 R3 与 git 写授权。
2. **观感验收**：Windows / Android 逐页肉眼（B110 遗留）；1.2.26 含 B111–B113 改动，验收 1.2.26 才有效。
3. **Android 1.2.26**：构建 arm64 APK + 真机装机（华为机流程见 `reports\b110\android\install-1.2.25.ps1`）。
4. **安卓 release 签名规范化**：需用户提供 keystore。
5. **桌面全局检索**：需用户拍板范围。

（数值起点：`-ExpectDesktopTests 2043`；desktop 2043 / core_data 523 / core_db 238 / core_domain 110 / core_sync 177；
源码版本 `1.2.25+23` → 本棒后 `1.2.26+24`。）
