# B107 派工书 · 安装器清理旧版本卸载注册表键（修复「应用管理里多个 FluxLog」）

- 批次：B107（承接 B106）
- 日期：2026-12-19
- 用户当轮指令：本机「设置 → 应用」里有多个 FluxLog，查原因并解决；另问还有哪些候选任务；收口跑权威门禁（`-ExpectDesktopTests 2024`）。
- 真源：本文件 + 台账 `docs\b81-ledger.md` §62 + `docs\handoff-b107-20261219.md`。

## 1. 根因（已盘上坐实）

- `tools\build\installer.nsi:95`：`UNINST_KEY = ${UNINST_PARENT}\${APP_NAME}_${VERSION}`（即 `fluxlog_<版本>`）。
- 每次安装新版本都写一条**新键名**；`SecMain` 的 legacy 清理（`installer.nsi:552-586`）只删 `PractiLog*` 与 `actlog*` 前缀，**不删旧 `fluxlog_*` 键**。
- 2026-12-19 盘上实测 `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` 有 9 条：`fluxlog_1.2.16` … `fluxlog_1.2.24`，全部 `DisplayName=FluxLog`、`InstallLocation=D:\Program Files\fluxlog` ⇒ Windows 设置「应用」显示 9 个 FluxLog。
- 本机现场已由控制器处理：8 条旧键（1.2.16 … 1.2.23）先导出备份到 `reports\b107\backup\fluxlog_1.2.xx.reg` 再删除，仅保留当前已安装版本对应的 `fluxlog_1.2.24`；主程序 `D:\Program Files\fluxlog\fluxlog.exe` FileVersion=`1.2.24+22`。前后清单 `reports\b107\registry-before.txt` / `registry-after.txt`。

## 2. 口径裁决（控制器拍板，R8）

| # | 裁决 |
|---|---|
| D1 | 修在 `tools\build\installer.nsi` 的 `SecMain`：在写入当前版本卸载键**之前**，**无条件**枚举 `HKLM64 ${UNINST_PARENT}`，删除所有名字以 `${APP_NAME}_`（`fluxlog_`）开头的子键；每次删除后把枚举索引归零（与现有 legacy 清理循环同形）。 |
| D2 | 只删 `fluxlog_` 前缀；不改 `PractiLog` / `actlog` legacy 清理条件（仍只在 `$LegacyInstall == "1"` 时执行）。 |
| D3 | 不改卸载键命名规则 `${APP_NAME}_${VERSION}`、不改版本号、不改 `uninstall.exe` 行为、不动 `release\` 任何文件、不重打包发布。 |
| D4 | 文件编码保持 **UTF-8 with BOM**、原换行风格与既有中文文案不动。 |

## 3. 写集（R1：仅 worker 子会话改代码）

| 棒 | 路径 | 改动 |
|---|---|---|
| Worker A | `tools\build\installer.nsi` | 仅新增上述无条件清理循环（+ 中文注释说明根因） |
| 控制器 | `reports\task51-gate.ps1` | `$patterns` 末尾登记 `docs/b107-*`、`docs/handoff-b107-*.md`、`reports/b107/*`、`reports/b107-*`；不改计数/阈值/判定 |
| 控制器 | `docs\b107-plan.md`、`docs\b81-ledger.md` §62、`docs\handoff-b107-20261219.md`、`AGENTS.md` §7.31 | 台账与交接 |
| 控制器 | `reports\b107\**` | 备份、证据、编译校验产物 |

`apps\**` 与 `packages\**` 零改动。

## 4. 判据（S1–S4）

| # | 判据 | 装置 |
|---|---|---|
| S1 | `installer.nsi` 在写 `${UNINST_KEY}` 前存在无条件 `fluxlog_` 前缀清理循环 | 盘上源码复核 + worker diff |
| S2 | legacy 清理逻辑与 legacy 条件未被改动 | diff 复核 |
| S3 | `makensis` 用假 payload 编译通过（exit 0，产物落 `reports\b107\installer-compile-check.exe`，不落 `release\`） | worker 实跑记录 `reports\b107\worker-report.md` |
| S4 | 文件仍为 UTF-8 with BOM，既有内容未丢 | 字节回读 |

## 5. 门禁

控制器亲跑：先 `Rename-Item` 把 `apps\desktop\build\test_cache\build` 改名挪走，再
`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'; pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests 2024`
期望 `GATE_VERDICT=PASS / VIOLATIONS=0 / OUT_OF_SET=0`，`RUN_AT` 晚于本批开工。
