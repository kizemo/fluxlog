# B108 派工书 · 导出内容补 Project / Goal（handoff B107 §9 第 3 项）

- 批次：**B108**（承接 B107）
- 日期：2026-12-19
- 唯一实现契约：本文件（R8）
- 选题：`docs\handoff-b107-20261219.md` §9 第 3 项「导出内容补 Project / Goal」（B104 遗留）
- 开工基线（控制器盘上回读）：`HEAD=223b5cb`，工作树 119 行 dirty，desktop 基线 **2024**，core_data **523**，唯一可分发包 `release\fluxlog-Setup-1.2.23.exe`（23,681,175 B / sha16 `4D46EE1C449C8C05`）
- 本批**不做**：重打包 / 发布 / commit / push / tag / 抬版本号（R3 未授权）；不改 `core_data` / `core_db` / `core_domain` / `core_sync`（零包改动）；不改 `tools\build\*`；不动既有 4 类导出的输出顺序与内容。

---

## 1. 背景

B104 给设置页加了「导出记录为文档」（Markdown / Word / PDF），内容类别 4 类：日志 / 计划项 / 习惯打卡 / 待办。当时明确把 **Project / Goal** 排除在外，遗留原因写的是「epoch ms 口径须先定，且数据源只在桌面 store」。本批补上这两类，并把口径拍死。

盘上现状（控制器回读）：
- `apps\desktop\lib\src\export\export_models.dart`：`ExportCategory { journal, plan, habit, todo }`，`ExportSection` / `ExportEntry` / `ExportField` 格式无关；`ExportLabels` 由 UI 从 l10n 注入。
- `apps\desktop\lib\src\export\export_service.dart`：`buildDocument` 按勾选类别依次拼分区，`_journalSection` / `_planSection` / `_habitSection` / `_todoSection`；只依赖 `FluxLogRepositories`。
- `apps\desktop\lib\src\export\export_dialog.dart`：类别 `FilterChip`（key `export-dialog-category-<enum.name>`），默认勾 journal / plan / habit；`exportLabelsFromLocalizations` 拼文案表与 `statusLabels` 映射。
- 项目数据在桌面 store：`apps\desktop\lib\src\data\project_store.dart` 的 `ProjectStore(repositories).listProjects()` ⇒ `List<ProjectRow>`；`ProjectRow` 有 `name` / `goal`（目标描述）/ `startDate` / `endDate`（`YYYY-MM-DD` 或 null）/ `status`（`active`/`paused`/`done`/`cancelled`）/ `domain` / `milestones`，派生 getter `effectiveStartDate`（任务最早 `startDate ?? targetDate`，无任务回落自身 `startDate`，可空）与 `effectiveEndDate`（任务最晚 `targetDate`，回落 `endDate`，可空）。
- 目标数据在桌面 store：`apps\desktop\lib\src\data\goal_store.dart` 的 `GoalStore(repositories).listGoals(...)` ⇒ `List<GoalRow>`；`GoalRow` 有 `title` / `note` / `keywords` / `domain` / `kind` / `horizon` / `facet` / `status`（`GoalStatus` 枚举）/ `periodStart`（**UTC 毫秒**）/ `periodEnd`（UTC 毫秒，可空）/ `dueDate`（UTC 毫秒，可空）/ `selfScore` / `reviewNote` / `improveNote` / `createdAt` 等。

---

## 2. 当轮口径裁决（控制器拍板，R8）

| # | 裁决 |
|---|---|
| D1 | `ExportCategory` 末尾追加 `project`、`goal` 两项；分区顺序固定为 **日志 → 计划项 → 习惯打卡 → 待办 → 项目 → 目标**。未勾选新类别时，既有 4 类导出行为与输出字节不变。 |
| D2 | **日期口径（epoch ms 统一转本地日历日）**：毫秒时间戳一律 `DateTime.fromMillisecondsSinceEpoch(ms).toLocal()` 后格式化为 `YYYY-MM-DD`（与 `project_store.dart:1506` 同一写法）。**项目**归属日期 = `effectiveStartDate ?? effectiveEndDate`，两者皆空 ⇒ 不进导出；**目标**归属日期 = `periodStart` 的本地日历日。区间过滤与待办相同：`date` 字典序落在 `[start, end]` 闭区间内才进正文。 |
| D3 | **项目条目**：`headline = project.name`；字段（空值不进正文，复用既有字段标签，不新增字段类 l10n 键）：`labels.fieldStatus` ← 状态文案；`labels.fieldDetail` ← `project.goal`（目标描述）；`labels.fieldNote` ← 任务摘要（有任务时按序拼「标题（开始日~目标日）」或「标题（目标日）」/「标题（未排期）」，多任务用 `；` 分隔；无任务不写）。状态码 `active`/`paused`/`done`/`cancelled` 走 `labels.statusLabels`（缺键原样透出）。 |
| D4 | **目标条目**：`headline = goal.title`；字段：`labels.fieldStatus` ← 状态文案（`GoalStatus` 的 code/name 经 `labels.statusLabels`，缺键原样透出）；`labels.fieldDetail` ← `goal.note`；`labels.fieldResult` ← 若 `improveNote` 非空写改进措施（否则不写）；`labels.fieldNote` ← 若 `reviewNote` 非空写复盘备注（否则不写）。不导出 `GoalLinkRow`、不自评打分格式化。 |
| D5 | **数据来源**：只读桌面 store；`ExportService` 内部用 `ProjectStore(repositories)` / `GoalStore(repositories)`（或与原构造兼容的等价写法），**不改** `FluxLogRepositories`、不改任何包、不改 schema。`listGoals` 若带过滤参数，传「全量」语义（含已归档/已完成，worker 需按 `listGoals` 签名核实并把归档目标的处理写进报告；默认全量，不额外裁剪）。 |
| D6 | **新增 l10n 键只加 2 个类别名**：`settings-export-category-project` / `settings-export-category-goal`（中英各一份，`l10n_keys.dart` + `parts/settings.dart` 及其 getter/映射，按现有命名规律）；分区 heading 复用这两个类别文案；`export_dialog.dart` 的 `ExportLabels` 新增 `projectHeading` / `goalHeading` 两个必填字段，由 `exportLabelsFromLocalizations` 注入；旧测试里直接构造 `ExportLabels` 的地方按需补这两字段（仅补字段，不改断言）。 |
| D7 | **UI**：导出对话框类别 `Wrap` 末尾追加两枚 `FilterChip`，key 沿用 `export-dialog-category-${category.name}`（即 `-project` / `-goal`），默认不勾选；其余布局 / 范围 / 格式逻辑不动。 |
| D8 | **渲染器**：`export_markdown.dart` / `export_docx.dart` / `export_pdf.dart` 若已对 `sections` 通用循环则**零改动**；只有硬编码 4 分区时才改为通用（并报明）。 |
| D9 | 不改 `tools\**`、不改 `release\**`、不改任何 `packages\**`；测试只新增 `apps/desktop/test/b108_export_project_goal_test.dart`，既有测试只允许为 `ExportLabels` 新必填字段做最小补字段（如确有构造点）。 |

---

## 3. 写集（R1）

| 棒 | 独占路径 |
|---|---|
| Worker B108 | `apps\desktop\lib\src\export\export_models.dart`、`export_service.dart`、`export_dialog.dart`（仅 D7 与 `ExportLabels` 接线）、`apps\desktop\lib\src\l10n\l10n_keys.dart`、`apps\desktop\lib\src\l10n\parts\settings.dart`、`apps\desktop\test\b108_export_project_goal_test.dart`（新建）、必要时的 `apps\desktop\test\b104_export_test.dart`（仅补 `ExportLabels` 新字段构造） |
| Worker B108（收口补，2026-12-19 追加） | `apps\desktop\test\l10n_base_test.dart`（同步 byGetter / l10nAccessors 计数 1050→1052、总键数 1135→1137）、`apps\desktop\test\l10n_harness.dart`（补 `exportCategoryProject` / `exportCategoryGoal` accessor）——D6 新增 2 个 l10n 键的计数/accsessor 同步测试，首轮未列入写集，控制器显式追加并留档（先例：Task 21「收口补」行）。 |
| 控制器 | `docs\b108-plan.md`、`docs\handoff-b108-*.md`、`docs\b81-ledger.md` §63、`AGENTS.md` §7.32、`reports\task51-gate.ps1`（仅 B108 白名单登记）、`reports\b108\*` |

---

## 4. 实施步骤

- **S1（Worker）**：读上述 export 文件、`b104_export_test.dart`（照它的内存库 / harness 写法）、`parts/settings.dart` 的 export 文案段、`GoalStore.listGoals` 与 `GoalStatus` 定义；按 D1–D9 实现。
- **S2（Worker）**：新增 `apps\desktop\test\b108_export_project_goal_test.dart`，至少覆盖：
  - T1 勾选 `project`：区间内项目进正文（含状态/目标描述/任务摘要字段），区间外与被排除的旧类别不出现；
  - T2 勾选 `goal`：`periodStart`（用本地日历日反推的毫秒构造，避免时区漂移）落在区间的目标进正文，区间外不进，状态/说明字段正确；
  - T3 默认（不勾新类别）导出的 Markdown 不含「项目 / 目标」分区标题，既有 4 类顺序不变；
  - T4 对话框存在 `export-dialog-category-project` / `-goal` 两枚芯片且默认未选（如现有 dialog 测试 harness 可复用）；
  - T5 至少一种格式（Markdown）端到端文本包含新分区标题与条目标题。
- **S3（Worker）**：`flutter analyze`（apps\desktop，逐字 `No issues found!`）+ 定向 `flutter test` 跑 `b108_export_project_goal_test.dart` 与 `b104_export_test.dart`，全部通过；把改动文件 / 指标 / 用例数 / 命令结果写进 `reports\b108\worker-report.md`。
- **S4（控制器）**：盘上回读 diff，亲跑权威门禁 `reports\task51-gate.ps1 -ExpectDesktopTests <2024+新增用例数>`（先 `Rename-Item` 挪走 `apps\desktop\build\test_cache\build`），再从 `reports\task51-gate\summary.txt` 回读 `RUN_AT` 与终值；收口台账 §63 / `AGENTS.md` §7.32 / `docs\handoff-b108-20261219.md`。

---

## 5. 门禁

```powershell
Rename-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' 'build_stale_b108_gate1'
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests <新总数>
```

期望：`GATE_VERDICT=PASS`、`GATE_FAILURES=0`、`DESKTOP_TESTS=<新总数>=DESKTOP_EXPECTED`、`CORE_DATA_TESTS=523`、`VIOLATIONS=0`、`OUT_OF_SET=0`、五处 analyze 全 `VERBATIM`。`reports\task51-gate.ps1` 已登记 B108 白名单（仅登记，未改计数 / 阈值）。
