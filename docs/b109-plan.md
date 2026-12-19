# B109 派工书 · 1.2.25+23 版本抬升 + 重打包发版（2026-12-19）

- 当轮用户指令（逐字）：`请升级版本号重新打包发版，commit、push，提交到Github、aiec.fun`
- 授权范围（R3 当轮已放行）：抬版本号、重新打包（Windows 安装包 + Android arm64 APK）、commit、push、GitHub Release（tag）、aiec.fun 站内替换。
- 起点：`HEAD=223b5cb`，工作树 122 行 dirty（B94–B108 成果锁在工作树）；源码版本 1.2.24+22（B95 候选包，从未发布）。
- 目标版本：**1.2.25+23**（营销号 1.2.24 → 1.2.25，构建号 22 → 23）。

## 写集（R1）

| 棒 | 写集 |
|---|---|
| Worker B109 | `apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart`、`apps\desktop\lib\src\services\app_update_service.dart`（注释示例）、`apps\desktop\test\b37_learning_display_test.dart`、`b38_learning_alignment_test.dart`、`b43_learning_seed_test.dart`、`task46_font_version_test.dart` |
| 控制器 | `reports\task51-gate.ps1`（仅 `$patterns` 追加 `docs/b109-*`、`docs/handoff-b109-*.md`、`reports/b109-*`、`reports/b109/*`）、`tools\publish\release-notes-1.2.25.txt`、`tools\publish\release-notes-en-1.2.25.tmpl`、`README.md`、`README.zh-CN.md`、`docs\b81-ledger.md` §64、`docs\handoff-b109-20261219.md`、`AGENTS.md` §7、`reports\b109\*`、`release\`（改名归档旧包 + 新包） |

## 流程

1. Worker 抬版 + analyze + 4 个版本测试文件。
2. 控制器：`flutter build windows --release` → `tools\build\make_installer.ps1 -Version 1.2.25` 产出 `release\fluxlog-Setup-1.2.25.exe`；`flutter build apk --release --target-platform android-arm64` → `release\fluxlog-android-1.2.25-arm64.apk`。
3. R4 归档：旧 `fluxlog-Setup-1.2.23.exe` / `fluxlog-android-1.2.23-arm64.apk` 就地改名加 `.published-kept`（不删）。
4. 站内发布（先 `--dry-run`，exit 2 = 预演通过，再真发）：`publish_site_delta.py`。
5. 权威门禁：挪走 test_cache build，再 `reports\task51-gate.ps1 -ExpectDesktopTests 2030`，回读 `reports\task51-gate\summary.txt` 的 RUN_AT。
6. 文档：README 数字回填、台账 §64、handoff-b109、AGENTS.md §7；再跑门禁终值。
7. git：产品 commit（含全部工作树成果，subject 英文）→ push → annotated tag `v1.2.25` → GitHub Release（资产 exe + apk，标题说明英文，英文 notes 文件 `reports\b109\gh-release-notes-1.2.25.md`）→ 文档 commit → push。
