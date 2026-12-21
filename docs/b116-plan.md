# B116 计划 · 1.2.26 全量发布（Windows + Android arm64 · 站内 + GitHub Release + tag · commit / push）

- 批次号：**B116**（承接 B115）
- 开工日期：2026-12-21
- 上棒交接：`docs\handoff-b115-20261221.md`
- 上批台账：`docs\b81-ledger.md` §70
- 本批台账：`docs\b81-ledger.md` §71
- 开工基线：`HEAD=0b9c10d`（= `origin/main`），工作树带 B115 未提交改动（7 个版本文件 + `AGENTS.md` §7.39 + `docs\b81-ledger.md` §70 + `docs\b115-plan.md` + `docs\handoff-b115-20261221.md`）
- 本批性质：**控制器单棒**（零 `apps\**` / `packages\**` 源码改动；B115 的 7 个版本文件改动已在工作树）

---

## 1. 当轮授权口径（R3 / git 写）

用户 2026-12-21 当轮确认：

| 动作 | 本棒授权 | 说明 |
|---|---|---|
| `git add` / `commit` / `push`（origin/main） | ✅ | 当轮明确授权 |
| Android 1.2.26 arm64 APK 构建 | ✅ | 用户选「Windows + Android 一起发」 |
| aiec.fun 站内替换（Windows exe + Android APK） | ✅ | R3 当轮放行 |
| annotated tag `v1.2.26` + 推送 | ✅ | R3 当轮放行 |
| GitHub Release（英文标题 / 说明 / 资产 exe + apk） | ✅ | R3 当轮放行 |
| README / 发布说明 / 台账 / AGENTS / handoff 更新 | ✅ | 随发布同步 |
| 界面肉眼观感验收 / 安卓真机装机 / 安卓签名 / 桌面全局检索 | ❌ | 不在本棒范围 |

---

## 2. 写集表（R1）

| 行 | 拥有者 | 路径（相对仓库根） | 动作 |
|---|---|---|---|
| W1（B115 遗留） | worker（已交付） | 7 个 `apps\desktop` 版本文件（`pubspec.yaml`、`app_version.dart`、`app_update_service.dart`、`b37_learning_display_test.dart`、`b38_learning_alignment_test.dart`、`b43_learning_seed_test.dart`、`task46_font_version_test.dart`） | 本棒**不改**，随产品批入库 |
| C | 控制器 | `docs\b116-plan.md` | 本计划 |
| C | 控制器 | `docs\b81-ledger.md` | 新增 §71（B116 收口台账） |
| C | 控制器 | `AGENTS.md` | 新增 §7.40（B116 收口快照） |
| C | 控制器 | `docs\handoff-b116-20261221.md` | 本棒交接 |
| C | 控制器 | `reports\task51-gate.ps1` | **仅** `$patterns` 追加 B116 白名单段（不改计数 / 阈值 / 判红规则） |
| C | 控制器 | `reports\b116\*` | 本棒证据（构建日志、发布证据、门禁副本、GitHub 回读） |
| C | 控制器 | `tools\publish\release-notes-1.2.26.txt` | 站内中文发布说明 |
| C | 控制器 | `tools\publish\release-notes-en-1.2.26.tmpl` | GitHub 英文发布说明模板（占位符回填） |
| C | 控制器 | `README.md` / `README.zh-CN.md` | 安装包块 / 归档清单 / 站内版本 / latest tag 更新为 1.2.26 |
| C | 控制器 | `release\fluxlog-Setup-1.2.26.exe`、`release\fluxlog-android-1.2.26-arm64.apk`、旧包改名 `.published-kept` | R4 只改名不删；`release\` 不入库 |

**边界（如实登记）**
1. 本棒零 `apps\**` / `packages\**` 源码改动（版本抬升已在 B115 由 worker 完成）。
2. 界面逐页肉眼观感验收仍未做（B110 遗留），需用户在 1.2.26 上肉眼过。
3. Android 真机装机验收不在本棒；安卓 release 仍 debug 签名。
4. `release\`、`reports\` 整目录被 `.gitignore` 忽略，不入库；门禁白名单登记是本机状态。

---

## 3. 执行步骤

1. **Android APK**：`flutter build apk --release --target-platform android-arm64`（镜像环境变量进程内设置）⇒ `APK_BUILD_EXIT=0`；`aapt2 dump badging` 核对 `versionCode=24` / `versionName=1.2.26`；复制到 `release\fluxlog-android-1.2.26-arm64.apk`。
2. **Windows 包落位**：复用 B115 已验收候选 `release\_candidate-1.2.26-b115\fluxlog-Setup-1.2.26.exe`（24,217,225 B，sha256 `E46D6BED…`），保留候选目录；复制到 `release\fluxlog-Setup-1.2.26.exe`。
3. **R4 归档**：`fluxlog-Setup-1.2.25.exe` → `.published-kept`；`fluxlog-android-1.2.25-arm64.apk` → `.published-kept`；核对 `release\` 顶层 exe = 1、apk = 1。
4. **发布说明**：写 `release-notes-1.2.26.txt`（中文，站内）与 `release-notes-en-1.2.26.tmpl`（英文，GitHub），内容覆盖 1.2.26 的 B111–B113 修复。
5. **站内发布**：`publish_site_delta.py --release-exe release\fluxlog-Setup-1.2.26.exe --apk release\fluxlog-android-1.2.26-arm64.apk --version 1.2.26 --notes tools\publish\release-notes-1.2.26.txt` 先 `--dry-run`（exit 2）再真发（exit 0）；证据落 `reports\b116\`；复跑 `b53-site-version-check.py` 判 `SITE_VERSION_CHECK=PASS`。
6. **README**：回填 1.2.26 的字节数 / sha16 / sha256 / built 时间、归档清单加 1.2.25、站内版本与 latest tag 改 1.2.26。
7. **权威门禁**：先把 `apps\desktop\build\test_cache\build` 用 `Rename-Item` 改名 `build_stale_b116_gate1`（只改名不删）；跑 `reports\task51-gate.ps1 -ExpectDesktopTests 2043`；以 `reports\task51-gate\summary.txt` 的 `RUN_AT` 复核并留副本。
8. **git / GitHub**：产品批（7 个版本文件 + README 中英文 + 2 份发布说明，subject 英文）→ push；annotated tag `v1.2.26`（英文注解）→ push；GitHub Release（英文标题/说明，资产 exe + apk）→ 回读服务端 digest；文档批（AGENTS / 台账 / B115+B116 计划与交接）→ push。
9. **收口**：更新台账 §71、AGENTS §7.40、`docs\handoff-b116-20261221.md`，在回答正文给出下一棒一句话 prompt 与非技术进度总结。

（数值起点：`-ExpectDesktopTests 2043`；desktop 2043 / core_data 523 / core_db 238 / core_domain 110 / core_sync 177；源码版本 `1.2.26+24`；Windows 候选包 24,217,225 B / sha256 `E46D6BED5A332FC844FF4820FF5BAB809A242420FCA6E932C8EA029D6EFFEB93`。）
