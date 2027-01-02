# FluxLog 收口交接 · 1.2.30 发布 + B137/B138 可实施批次全部完成（2027-01-02）

> 本节为「授权全部执行」一轮的收口交接卡。台账权威记录：`docs\b81-ledger.md` §108–§118；计划：`docs\b137-spacing-plan.md`、`docs\b138-font-scale-plan.md`；发布链交接：`docs\handoff-release-1.2.30-20270102.md`。

## §1 背景与目标

用户在本会话先后要求：① 接力读 AGENTS/文档后自行掌握背景（未授权前禁 git 写、重新打包/安装版复验、单实例脚本、装系统软件）；② 「授权全部执行」——重新打包含「今日页空写修复」的 Windows 安装包并做安装版复验、跑 `reports\p0-single-instance-verify.ps1` 与全量门禁；新版本条件下按同一流程重采 ETL，对照旧轮 GPU 链 63.84 MiB 是否仍现；依次执行 Android 重建、B137 剩余批次、B138；授权含 git 写（commit/push/tag/GitHub Release）、版本抬升、重新打包、站内发布、安装版复验、Android 重建、ETL 重采、B137/B138 实施。**B138-S4、B137-S4 密度轴、B136 观感三项需用户签收，不在授权内。**

## §2 已完成（全部落地并 push 到 `origin/main`）

### 2.1 1.2.30+28 发布链（2027-01-02 早段）
- 版本抬升 1.2.30+28（commit `bda9995`、tag `v1.2.30`、GitHub Release 已发、站内发布 PASS）。详见 `docs\handoff-release-1.2.30-20270102.md`。
- Windows 安装包 `release\fluxlog-Setup-1.2.30.exe`（24,241,147 B / sha16 `2A4FCF983EFC3F6A`）；Android APK 44,230,438 B（versionCode=28）。
- 安装版复验 PASS（切走今日页 `oplog`/`day_log.rev`/`sync_state.lamport` 不变）；`reports\p0-single-instance-verify.ps1` PASS；全量门禁 PASS（当时期望 2210）。

### 2.2 S1 ETL 重采（新版本条件）
- 报告 `reports\release-130\s1\s1-recapture-130-summary.md`：旧轮 GPU 链 63.84 MiB **未复现**。

### 2.3 B137 全部剩余批次（§108–§114；期望 2210 → 2219）
| 节 | 批次 | 改动规模 | 提交 |
|---|---|---|---|
| §108 | S1c | `EdgeInsets.only` + `fromLTRB`：44 文件 / 151 字面实参 | `459e379` |
| §109 | S2 | 发丝档 0/1/2/3/5：41 文件 / 71 处 | `b002d90` |
| §110 | S3 | 例外档 6…36：61 文件 / 182 处 | `78fc4c4` |
| §111 | S3b | 主阶梯残值 {4,8,12,16,24,32}：43 文件 / 84 处 | `73dd155` |
| §112 | S5 | B 类 `SizedBox`：S5a 93 文件 / 480 处替换；S5b 125 行 / 53 文件留案 | `26b0b71` |
| §113 | S6 | 新增 `apps/desktop/test/b137_spacing_tokens_test.dart`（K=9），2210→2219 | `508d0d1` |
| §114 | S3c | 多行 `EdgeInsets` 漏检补收 7 文件 / 13 处；冻结测试白名单 18→5 | `9f40c44` |

### 2.4 B138 可实施批次（§115–§118；期望 2219 → 2227）
| 节 | 批次 | 改动规模 | 提交 |
|---|---|---|---|
| §115 | S1 | `AppFonts` 17 令牌（主阶梯 11 + 例外 6）；值 12/13：48 文件 / 128 处（12→fs12 73、13→fs13 55）；15 新 import | `0c3799e` |
| §116 | S2 | 其余主阶梯档：41 文件 / 95 处（10:15、11:42、14:13、15:12、16:7、18:2、19:1、20:1、24:2）；3 新 import | `be2431b` |
| §117 | S3 | 在册例外档：30 文件 / 110 处（10.5×10、11.5×45、12.5×52、14.5×1、15.5×1、22×1）；1 新 import（`widgets/chip_row.dart`） | `7c3be3b` |
| §118 | S5 | 新增 `apps/desktop/test/b138_fonts_tokens_test.dart`（K=8，28,417 B）；白名单 5 行 = B 类 4 + E 类 1 | `3761a08` |

- 扫描收口（S3 后，S5 未改 lib）：`FILES_SCANNED=198`、`CSV_ROWS_TOTAL=272`、`DIRECT_FONTSIZE_ROWS=272`、`DIRECT_LITERAL_ROWS=5`、`DIRECT_NONLITERAL_ROWS=267`、`INDIRECT_LITERAL_ROWS=0`、`LITERAL_ROWS_TOTAL=5`、`A_LITERAL=0`、`B_LITERAL=4`、`E_LITERAL=1`。
- 残余 5 行：`widgets/calendar_month_view.dart:517`(0)、`widgets/loop_progress_ring.dart:429`(9.5)、`widgets/quote_banner.dart:108`(13.5)、`widgets/learning/learning_study_body_markdown.dart:410`(13.5)、`widgets/timeline/slot_context_menu.dart:233`(13.5)。
- 最终全量门禁：`RUN_AT=2027-01-02 18:04:05`、`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=2227`（`EXPECTED=2227`、`ATTEMPTS=1`、`RETRY=NONE`、`DELTA=826`）、`DESKTOP_ANALYZE=VERBATIM`、`CORE_DATA_TESTS=523`、`CORE_DB_TESTS=238`、`CORE_DOMAIN_TESTS=110`、`CORE_SYNC_TESTS=177`、`VIOLATIONS=0`、`OUT_OF_SET=0`、`PS1_SCANNED=1022`、`PS1_ASCII_VIOLATIONS=0`、`SITE_VERSION_CHECK=PASS`、`HEAD=7c3be3b`、`AHEAD=0`、`CACHE_TRIM_RESULT=OK`；真源 `reports\task51-gate\summary.txt`。

## §3 待用户签收 / 决定项（未执行，不在授权内）

1. **B138-S4**：B 类 4 行（9.5×1、13.5×3）是归并到在册档位，还是登记 `fs13_5` 例外令牌（只减不增原则需用户裁决）；计划 `docs\b138-font-scale-plan.md` §3.4 / §5 S4。
2. **B137-S4 密度轴**：5 行 / 4 文件，需用户签收后另批处理。
3. **B136 观感三项**：需用户肉眼签收。
4. **可选工程项**：`b125_global_search_v6_widget_test.dart` 用固定 100ms `_settle` 真实延时，在并发门禁下偶发失败（S5 首跑唯一 FAIL，单跑 `+3` PASS、重跑门禁 PASS）；是否改为条件 pump 等待由下一棒决定。

## §4 已验证 / 推断 / 未验证

- **已验证（盘上真源可回读）**：1.2.30 安装包、APK、Release、站内发布；安装版复验与单实例脚本 PASS；ETL 重采 63.84 MiB 未复现；B137 七个批次与 B138 四个批次均已提交并 push；最终门禁 2227 PASS（summary.txt）；S5 白名单 5 行与源码逐行一致（测试 T4/T5 断言）；analyze 逐字 `No issues found! (ran in 9.8s)`（S5）、`(ran in 11.6s)`（S3）、`(ran in 8.2s)`（S2）、`(ran in 12.4s)`（S1）。
- **推断**：S5 首跑 FAIL 为既有 b125 时序 flake（单跑通过、重跑全量通过、本批未改该测试及任何 lib 文件）。
- **未验证 / 未做**：B138-S4、B137-S4、B136 观感三项（待签收）；b125 未 stabilize；B137/B138 改动未做真机观感肉眼复验（仅测试与分析门禁）；docs 提交发生在门禁之后（md 文档不影响门禁判据，同既有惯例）。

## §5 证据与回读

- 台账：`docs\b81-ledger.md`（§108@6568、§109@6600、§110@6634、§111@6669、§112@6705、§113@6743、§114@6784、§115@6829、§116@6865、§117@6900、§118@6933）。
- 计划：`docs\b137-spacing-plan.md`、`docs\b138-font-scale-plan.md`。
- 发布链：`docs\handoff-release-1.2.30-20270102.md`、`reports\release-130\`（`build-console.txt`、`install-verify-1.2.30.txt`、`single-instance-console.txt`、`publish-console.txt`、`gate-console.txt`、`gh-upload-console.txt`、`s1\s1-recapture-130-summary.md`）。
- 门禁控制台：`reports\release-130\gate-b138-s1-console.txt`、`gate-b138-s2-console.txt`、`gate-b138-s3-console.txt`、`gate-b138-s5-console.txt`（首跑 FAIL）、`gate-b138-s5-console-retry.txt`（PASS）。
- 批次报告：`.workbuddy-ai\b138-s1\`、`b138-s2\`、`b138-s3\`、`b138-s5\s5-report.md`（均不入库）。
- 关键源文件：`apps\desktop\lib\src\theme\app_fonts.dart`（17 令牌）、`apps\desktop\lib\src\theme\spacing_tokens.dart`、`apps\desktop\test\b137_spacing_tokens_test.dart`（K=9）、`apps\desktop\test\b138_fonts_tokens_test.dart`（K=8）。
- 入库范围：`reports\**`、`.workbuddy-ai\`、`design-demos\TOKENS.md` 不入库；`AGENTS.md`、`docs\**` 入 git。

## §6 本轮工具坑

1. 内联 PowerShell here-string `@"..."@` 后带字符报 ParseError ⇒ 提交消息与台账节一律用 `write` 工具落 `reports\release-130\` 再读入（提交消息转 LF 后 `git commit -F`；台账节转 CRLF 后 `[IO.File]::AppendAllText`）。
2. `git -C $repo push origin main 2>&1` 配 `$ErrorActionPreference='Stop'` 会因 `/usr/bin/sh setlocale` warning 中断脚本（commit/push 实际已成功）⇒ 不用 `2>&1`，查 `$LASTEXITCODE` 并用 `git ls-remote origin refs/heads/main` 复核。
3. 前台 `Start-Sleep` 轮询超过约 45 秒会被 yield/判失败后台任务 ⇒ 每轮 deadline 36–44 秒、sleep 6–10 秒。
4. 门禁 S5 首跑撞上既有 flaky `b125_global_search_v6_widget_test.dart:223`（固定 100ms `_settle`）⇒ 单跑该文件确认 `+3` PASS 非本批回归后原样重跑（期望 2227 未放松）。
5. `flutter test --reporter compact` 有时不打印部分测试文件路径行 ⇒ 对未确认覆盖的文件单独补跑。
6. `reports\task51-gate.ps1` 与 `reports\**` 不在 git HEAD（gitignore）；白名单改/比对用盘上文件。改动前后必跑白名单比对（`CHANGED_APPS` vs `MISSING`），本批全部 `MISSING=0`。

## §7 下一步建议

1. 用户签收 B138-S4（裁决 9.5/13.5 归并或登记 `fs13_5`）→ 签收后按同流程派 worker 实施、控制器亲跑门禁（若 K 不变仍 2227），再决定是否发 1.2.31。
2. 用户签收 B137-S4 密度轴与 B136 观感三项 → 另批实施或关闭。
3. 可选：stabilize `b125_global_search_v6_widget_test.dart`（把固定延时改条件等待），减少门禁首跑 flake。
