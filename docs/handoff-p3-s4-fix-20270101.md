# P3 · S4 修复交接：今日页离页空写脏检查（2027-01-01，控制器单棒 + worker 执行）

## 1. 来源与范围

- 上一棒交接 `docs\handoff-p3-closeout-20270101.md` §10 推荐第 1 项：修今日页空写缺陷（worker + 判别性测试）。
- 用户当轮指令：「继续推进下一阶段任务，如需要进行方向选择，不要询问，自动采用你的推荐方案」。
- 本轮授权范围：改动 `apps\**` 经 worker 执行；**未获** git 写（add/commit/push/tag）、重新打包/发版、安装系统软件（WPT/ADK）授权；这些均未做。

## 2. 结论（先看）

- 缺陷已修：反思/心情两个区块在 `_seed` 存基线，`dispose()`、700ms 防抖、`_persistTo` 先比基线，**内容无变化不再调 `saveReview` / `saveMood`**（此前每次离开今日页必写 2 次、多 2 条空 oplog、`day_log.rev` +2、`sync_state.lamport` +2）。
- 新增 9 条真库判别性测试全部通过；全量门禁 PASS，桌面测试 2210 = 期望 2210（第一遍即过）。
- 未打包、未装机复验；S1 调用栈归因仍缺工具；无 git 写。

## 3. 改动（worker 产物，控制器只审写集）

### 3.1 `apps\desktop\lib\src\widgets\review_section.dart`（+130 行）

- `_ReviewSnapshot`（19–25）；`_baseline` / `_pendingLogId` / `_pendingSnapshot` / `_pendingWrite`（103–114）。
- `dispose()` 仅 `_isDirty` 才 `unawaited(_persistTo(...))`（139–153）；`_persist` 加 `_seededLogId != logId` 守卫（179–184）。
- `_persistTo` 无变化直接返回；`force` 仅显式按钮 `_saveToDay` 使用（191–203、270–274）。
- `_writeSnapshot` / `_doWriteSnapshot` 按 (logId, snapshot) 在途去重，写成功且 `_seededLogId == logId` 才更新 `_baseline`（207–243）。
- `_seed` 在 logId 变化时先取旧快照、取消防抖、按旧 id 冲掉旧日志脏改动，再覆盖输入框并重置基线（303–327）。

### 3.2 `apps\desktop\lib\src\widgets\mood_section.dart`（+160 行）

- `_MoodSnapshot`（20–25，scores 经 `_scoresKey` 摊平以保证值相等）；字段（57–68）。
- `dispose()` 脏检查（78–90）；`_persist` logId 守卫（92–97）；`_summaryNow` / `_snapshotOf` / `_snapshot` / `_isDirty`（110–132）。
- `_persistTo` 无变化返回（141–149）；在途去重与写后更新基线（153–199）；`_seed` 切日志先冲旧（213–245）。

### 3.3 `apps\desktop\test\today_section_dirty_guard_test.dart`（新增，9 条）

真 in-memory 库，断言 `oplog`（`entity_table='day_log'`）条数、`day_log.rev`、`sync_state['lamport']` 与回库列值：

1. 复盘：预置内容只读打开再离开，day_log 一条 oplog 都不多
2. 心态：预置内容只读打开再离开，day_log 一条 oplog 都不多
3. 复盘：改一个字后不等防抖就离开，dispose 恰好补写 1 次
4. 心态：改一个字后不等防抖就离开，dispose 恰好补写 1 次
5. 复盘：防抖只在有改动时写 1 次；改回基线不写、写后再卸载不重复写
6. 心态：打分后防抖到点写 1 次，写成功后再等或卸载都不重复写
7. 心态：打分后清回原值，防抖到点一次仓储都不调
8. 复盘：切换日志时旧日志的脏改动按旧 id 冲掉，新日志不被旧值污染
9. 心态：切换日志时旧日志的脏改动按旧 id 冲掉，新日志不被旧值污染

### 3.4 行为例外（有意保留）

- 复盘「保存到今日」显式按钮 `_saveToDay` 传 `force: true`（`review_section.dart:270-274`）：既有测试 `review_section_test.dart:140-201` 在**未编辑文本**时点按钮仍期望走仓储并显示报错原话；写集不允许改它。自动路径（dispose / 防抖 / `_seed`）严格脏检查。

## 4. 局部验证（worker）

- `flutter analyze`（apps\desktop）：`No issues found!`（末次 `No issues found! (ran in 7.9s)`）。
- 8 个相关测试文件 **39 通过 / 0 失败**：新增 9、`review_section_test` 2、`today_review_layout_test` 2、`b63_mobile_review_test` 10、`mood_section_test` 5、`b43_b_forms_chart_mood_test` 4、`b44_mood_curves_test` 2、`b45_mood_palette_test` 5。
- worker 首轮一条新用例预期写错（`diligent` / `fast` 同属「效率」维度，应为 `已评 2/5 维`），修正后全绿。

## 5. 全量门禁（控制器亲跑）

- 命令：`& 'F:\soft\00selfmade\fluxlog\reports\task51-gate.ps1' -ExpectDesktopTests 2210`（2201 + 9）；控制台 `reports\p3\gate-s4fix-console.txt`；真源 `reports\task51-gate\summary.txt`。
- `RUN_AT=2027-01-01 21:53:54`、`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=2210`（`DESKTOP_EXPECTED=2210`、`DESKTOP_DELTA=809`、`DESKTOP_TEST_ATTEMPTS=1`、`DESKTOP_TEST_RETRY=NONE`）、`CORE_DATA_TESTS=523`、`CORE_DB_TESTS=238`、`CORE_DOMAIN_TESTS=110`、`CORE_SYNC_TESTS=177`、五包 analyze 均 `VERBATIM`、`VIOLATIONS=0`、`OUT_OF_SET=0`、`PS1_ASCII_VIOLATIONS=0`（扫描 1013）、`SITE_VERSION_CHECK=PASS`、`HEAD=ad6e28b`、`AHEAD=0`。

## 6. 已验证 / 推断 / 未验证

- **已验证**：`git status --porcelain=v1 -uall` 写集 = `M review_section.dart`、`M mood_section.dart`、`?? today_section_dirty_guard_test.dart`（另加前棒文档改动与前棒未跟踪 `.workbuddy-ai/memory/2026-12-21.md`）；9 条新用例与 8 个相关文件全绿；全量门禁 PASS（含新增 9 条共 2210）。
- **推断**：真实「切日期」provider 链路的 logId 切换未端到端测（用例用手动 stream 注入两条日志走 `_seed` 变化分支）；`_pendingWrite` 仅对相同 (logId, snapshot) 去重，不同 snapshot 并发写未排队；两区块无入参 ⇒ `didUpdateWidget` 不适用。
- **未验证**：未打包、未在 1.2.29 安装版验证修复（安装位仍 `1.2.29+27`）；S1 调用栈未得出（本机仍无 WPA/xperf/PerfView，WPT 未装）；未做真机界面取证。

## 7. 证据路径

- 源码：`apps\desktop\lib\src\widgets\review_section.dart`、`apps\desktop\lib\src\widgets\mood_section.dart`
- 测试：`apps\desktop\test\today_section_dirty_guard_test.dart`
- 门禁：`reports\p3\gate-s4fix-console.txt`、`reports\task51-gate\summary.txt`、`reports\task51-gate\desktop.test.txt`
- 前棒证据：`reports\p3\logs\wal-rowdiff.txt`、`reports\p3\s1\p3-s1-virtualalloc.etl`
- 报告：`reports\p3\p3-report.md` §11 ｜ 台账：`docs\b81-ledger.md` §105 ｜ 前棒交接：`docs\handoff-p3-closeout-20270101.md`

## 8. 风险与取舍

- 显式按钮保留 `force: true` 是兼容既有测试的取舍，会在「未编辑点按钮」时仍写一次库（属用户显式动作，不是离页副作用）。
- 切日志冲旧写 + 新基线更新按「写成功且 `_seededLogId == logId` 才更新基线」处理，避免旧写把新日志基线改掉。

## 9. 未获授权事项（本棒未做）

git add/commit/push/tag、重新打包/发版/站内替换、安装系统软件（WPT/ADK）、重跑会打扰用户实例的 `reports\p0-single-instance-verify.ps1`。

## 10. 下一棒建议（按需选一）

1. **S1 调用栈归因**：装 WPT（ADK）或便携 PerfView，打开 `reports\p3\s1\p3-s1-virtualalloc.etl`；必要时 `Heap` profile 同窗口重采（`reports\p3\p3-s1-etw.py` 复用）。
2. **打包 + 装机复验**：获授权后重打包新版本，装机实测「切走今日页不再空写」并复跑全量门禁与 `reports\p0-single-instance-verify.ps1`。
3. 可选加固：真实切日期链路端到端用例；并发写竞态如担心改为串行队列。
4. 仍挂账：pagesframe `maps-*.txt`、Android 1.2.29 未重建、B137 / B138 排队（`docs\b137-spacing-plan.md`）。
