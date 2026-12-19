# B104 派工书 · 导出文档 / 启用日期 / 循环任务不回填

- 批次号：**B104**（承接 B103）
- 立项日期：2026-12-18
- 立项依据：用户 2026-12-18 当轮亲列三条需求 + 当轮三项裁决（见 §2）
- 上一棒交接：`docs/handoff-b103-20261217.md`
- 上一批台账：`docs/b81-ledger.md` §58
- 开工基线：`reports/b104/baseline.txt`（HEAD=54805e6，工作树 79 行）

---

## 1. 背景与目标

B103 收口后，三条用户当轮需求尚无任何实现：

1. **导出记录为文档**：可选择导出的内容、时间范围，格式支持 pdf / word / md。
2. **设置里加「启用日期」**：默认日期 = 第一次填写内容的日期。
3. **循环任务不做历史回填**：填写循环任务后，不要在计划主页面回填历史日期，而是从**添加循环任务当日**开始填入。

本批目标：三条需求全部落地，desktop 全量用例通过、`flutter analyze` 逐字 `No issues found!`、写集越界 0 项、真机取证有据。

### 1.1 事实基线（盘上回读，来源 `explore` 子会话结论 + controller 复核）

| 事实 | 落点 |
|---|---|
| 全仓**无任何导出功能**（`export` 仅命中 Dart `export` 指令） | — |
| `day_log` / `plan_item` / `habit_checkin` 有真正的 SQL 区间查询 | `packages/core_data/lib/src/repositories.dart:100` / `:331` / `:1907` |
| `Todo.due_date` 可空；`Project` / `Goal` 为 UTC epoch ms 口径 | 需另写过滤 |
| `GoalStore` / `ProjectStore` 只在 `apps\desktop`，故导出器必须放桌面端才能覆盖全域 | `apps/desktop/lib/src/data/goal_store.dart:319` / `project_store.dart:319` |
| `docx` / `docx_templates` 在 pub.dev 与镜像 **均为 404（包不存在）** | Word 导出必须**手写 OOXML + zip** |
| `pdf` / `file_selector` / `archive` 在镜像 `pub.flutter-io.cn` 均 HTTP 200 | 可 `pub get` |
| `archive-3.6.1` 已在本机 pub cache | zip 打包可用 |
| `settings` KV 表存在，**无需 schema 迁移**，且在 oplog 同步白名单内 | `packages/core_db/lib/src/tables.dart:113-153`、`packages/core_db/lib/src/oplog_writer.dart:45-62` |
| 全仓**无** `firstUse` / `installDate` / `activationDate` 概念，也**无**「取最早记录」查询 | — |
| `day_log` **不可**用作「第一次填写内容」来源（`ensureByDate` 访问某天就自动建空行） | `packages/core_data/lib/src/repositories.dart:127-160` |
| 循环回填三根因：① 桌面弹窗把**当前选中日**当默认起始日 ② 域层对 `start_date IS NULL` **跳过起点判定** ③ `materializeDate` 只处理单日、访问一个过去日就物化那一天 | `apps/desktop/lib/src/widgets/recurring_task_dialog.dart:136,143`；`packages/core_domain/lib/src/recurring_task.dart:152-170`；`packages/core_data/lib/src/recurring.dart:481-516` |

---

## 2. 当轮裁决（用户已确认，不得再问）

| # | 裁决 | 落点 |
|---|---|---|
| D1 | 「启用日期」用途 = **作为统计与导出的默认起点**（不做全应用历史下界裁剪） | §4.2 |
| D2 | PDF = **引入 `pdf` 包**（允许联网 `pub get`） | §4.1 |
| D3 | 导出落点 = **弹「另存为」对话框**（引入 `file_selector`） | §4.1 |

---

## 3. 范围与不做清单

### 3.1 本批做

1. 导出：内容类别多选 + 时间范围 + 格式（pdf / word / md）+ 另存为对话框。
2. 启用日期：设置页可读可改；默认 = 第一次填写内容的日期；作为导出默认起点，并接入已有区间统计入口（接入清单见 §4.2.3）。
3. 循环任务：新建规则一律从「创建当日」起生效，不再向历史日期物化；老规则（`start_date IS NULL`）以创建日为下界。

### 3.2 本批**不做**（越界即判负）

- 不改 `packages/core_db` schema（`settings` KV 已够）。
- 不做全应用历史下界裁剪。
- 不清理**已物化**的历史行（属用户数据，只增不删）。
- 不 commit / push / tag / 发 Release / 换站内包 / 抬版本号（R3 未授权）。
- 不动左导航「日志 / Journal」术语裁决（B103）：用户可见文案用「日志」，源码注释里 11 处「今日页」**故意保留**。
- 不新增设置标签页；导出入口放设置页既有 `other` 标签区。

---

## 4. 实现细则（唯一实现契约，R8）

### 4.1 需求 1：导出记录为文档

**落点（必须新建文件，不要塞进既有大文件）**

```
apps/desktop/lib/src/export/export_service.dart   # 数据组装 + 格式分发
apps/desktop/lib/src/export/export_models.dart    # 导出选项/结果模型
apps/desktop/lib/src/export/export_markdown.dart  # md 生成
apps/desktop/lib/src/export/export_docx.dart      # 手写 OOXML + zip
apps/desktop/lib/src/export/export_pdf.dart       # pdf 包 + 内嵌 CJK 字体
apps/desktop/lib/src/export/export_dialog.dart    # 导出对话框 UI
```

入口：`apps/desktop/lib/src/pages/settings_page.dart` 的 `other` 标签区（`:782-872`）新增一行「导出记录为文档…」。

**内容类别（可多选，至少 3 类）**

| 类别 | 数据源 | 区间字段 |
|---|---|---|
| 日志 | `DayLogRepository.listRange` | `day_log.date` |
| 计划项 | `PlanItemRepository.listRange` | `plan_item.date` |
| 习惯打卡 | `HabitRepository.listCheckinsRange` | `habit_checkin.date` |
| 待办（可选） | `Todo` | `due_date` 可空，只能取非空且落在区间内者 |

`Project` / `Goal` 为 epoch ms 口径且只在 `apps\desktop` 的 store 里，**本批不纳入导出**，在台账登记为遗留（不得假装覆盖）。

**时间范围**：起止日期两个选择器。起点默认值 = **启用日期**（D1）；终点默认 = 今天。选中的区间若与启用日期矛盾以用户选择为准。

**格式实现**

- **md**：纯文本拼装，UTF-8。
- **word**：**手写 OOXML**，用 `archive` 包打 zip。至少包含 `[Content_Types].xml`、`_rels/.rels`、`word/document.xml`、`word/_rels/document.xml.rels`；正文段落须转义 `& < >`；文件必须是合法 zip（`.docx`）。
- **pdf**：`pdf` 包，**必须内嵌仓库内随包的中文字体**（`NotoSansSC-Regular.ttf` / `NotoSerifSC-Regular.ttf`，见 `apps/desktop/pubspec.yaml:98-108`）。若字体文件实际不在仓库内，**停手并回报**，不要用会出乱码的默认字体凑数。

**落盘**：优先 `file_selector` 的另存为对话框（D3）。若 Windows 端不可用，退路 = 写入 `app_paths.resolveDataDirectory` 下的 `exports` 子目录并调 `Process.start('explorer', ...)`（范式见 `apps/desktop/lib/src/widgets/learning/learning_download_service.dart:51-53`），并**在回报里写明走了退路**。

**依赖**：`apps/desktop/pubspec.yaml` 增 `pdf`、`file_selector`、`archive`；需 `flutter pub get`（镜像，进程内设环境变量）。

### 4.2 需求 2：设置里加「启用日期」

**落点**

- `apps/desktop/lib/src/providers.dart`：新增键常量 `settingsKeyEnableDate`（并入 `:404-426` 键常量区）、`AppPreferences` 新字段 + `defaults` + `copyWith`、`PreferencesStore.setEnableDate` 写入口、`appPreferencesProvider` 读快照。
- 持久化：`settings` KV 表，键名 `enable_date`（**不新增 schema**）。
- 「第一次填写内容的日期」查询：放 `packages/core_data/lib/src/repositories.dart`（`PlanItemRepository` 上新增方法），口径 =
  - `MIN(plan_item.date)`，**排除** `origin_ref LIKE 'recurring:%'`（循环物化行不算用户手填）；
  - 若 plan_item 无内容行，退 `MIN(habit_checkin.date)`；
  - 再无 → 视为「尚未填写」，启用日期默认 = 今天。
  - **不得**用 `day_log` 做来源（见 §1.1）。
- 设置页 `apps/desktop/lib/src/pages/settings_page.dart` 新增一行「启用日期」，显示当前值 + 可改（日期选择器）。

**统计接入（D1）**：启用日期 = 统计与导出的默认起点。导出侧强制接入（§4.1）。统计侧：凡**已接受日期区间参数**的统计入口，默认下界改读 `enableDateProvider`；本批**至少**接入导出对话框 + 已有的区间统计入口，接入清单与未接入清单都必须在回报里列全，并在台账登记未接入项为「未做 + 遗留」。不改统计口径本身的历史数据。

**l10n（机械 bump，别漏）**

- `apps/desktop/lib/src/l10n/l10n_keys.dart`：加 const + 在 `byGetter` 登记（`:3092` 附近）。
- `apps/desktop/lib/src/l10n/parts/<module>.dart`：**三处**（抽象声明 + zh mixin + en mixin）。
- `apps/desktop/test/l10n_harness.dart`：加访问器。
- `apps/desktop/test/l10n_base_test.dart`：**计数必须机械 bump** —— `:38` 与 `:39` = 1010、`:160` = 1095，标题字面量在 `:27` 与 `:154`。加了几个 getter 就加几个。

### 4.3 需求 3：循环任务不做历史回填

**设计裁决（照此实现，不得自行发挥）**

1. **新建规则的下界 = 创建当日。** 创建路径把有效起始日夹到「≥ 创建当日」，即 `effectiveStart = max(用户所选起始日 ?? 创建当日, 创建当日)`。UI 默认起始日改为**今天**（不再是当前选中日），与移动端 `apps/desktop/lib/src/mobile/mobile_recurring_sheet.dart:92-96` 对齐。
2. **老规则（`start_date IS NULL`）的下界 = 该规则的 `created_at` 当日**（而不是任意过去的过去日）。域层 `isWithinRecurringRange` 语义**保持不变**，下界逻辑落在数据层（`packages/core_data/lib/src/recurring.dart`），避免影响其它调用方。
3. **不删除**已经物化出来的历史行；只阻止**新增**回填。
4. 编辑既有规则时**不得**把下界抬到今天（老规则要能继续补记其创建日之后的日期）；只有**新建**才夹。

**落点**

```
packages/core_data/lib/src/recurring.dart          # 创建时夹下界 + materializeDate 下界
apps/desktop/lib/src/widgets/recurring_task_dialog.dart   # 默认起始日 = 今天
```

若严格实现必须动 `packages/core_domain/lib/src/recurring_task.dart`，允许，但必须**保持公开 API 向后兼容**并在回报里说明理由；优先不改。

**新增 l10n 文案 = 0**：必须复用既有文案。确需新文案时**停手回报**，不要自行加 key（与 Worker B 的 l10n 写集冲突）。

---

## 5. 写集表（R1 判据；越界 = `VIOLATIONS > 0`）

| Worker | 可写文件（且仅限这些） |
|---|---|
| **A（循环回填）** | `packages/core_data/lib/src/recurring.dart`<br>`packages/core_domain/lib/src/recurring_task.dart`（仅在必要时）<br>`apps/desktop/lib/src/widgets/recurring_task_dialog.dart`<br>`packages/core_data/test/b104_recurring_backfill_test.dart`（新）<br>`packages/core_domain/test/b104_recurring_dates_test.dart`（新，仅在动了域层）<br>`apps/desktop/test/b104_recurring_backfill_test.dart`（新） |
| **B（导出 + 启用日期）** | `apps/desktop/lib/src/export/*.dart`（新目录，5–6 个文件）<br>`apps/desktop/lib/src/pages/settings_page.dart`<br>`apps/desktop/lib/src/providers.dart`<br>`apps/desktop/lib/src/l10n/l10n_keys.dart`<br>`apps/desktop/lib/src/l10n/parts/*.dart`（仅 settings / 新增模块所在 part）<br>`apps/desktop/test/l10n_harness.dart`<br>`apps/desktop/test/l10n_base_test.dart`<br>`apps/desktop/pubspec.yaml`<br>`apps/desktop/pubspec.lock`<br>`packages/core_data/lib/src/repositories.dart`<br>`packages/core_data/test/b104_enable_date_test.dart`（新）<br>`apps/desktop/test/b104_export_test.dart`（新）<br>`apps/desktop/test/b104_enable_date_test.dart`（新） |
| **C（收口补 · 既有夹具修复）** | `packages/core_data/test/recurring_test.dart`<br>`packages/core_data/test/recurring_task_test.dart`<br>`packages/core_data/test/b90_recurring_reminder_test.dart`<br>`packages/core_data/test/b93_recurring_update_test.dart`<br>`apps/desktop/test/recurring_task_test.dart`<br>`apps/desktop/test/b63_mobile_recurring_test.dart` |
| **D（收口补 · B90 旧语义断言）** | `apps/desktop/test/b90_reminder_switch_test.dart` |
| **控制器（root）** | `docs/b104-plan.md`、`docs/b81-ledger.md`、`docs/handoff-b104-*.md`、`AGENTS.md`、`reports/**`、`reports/task51-gate.ps1` |

**两棒串行**：先 A 后 B。A 完工并回报前，B 不得开工（避免 `apps\desktop` 的 `pub get` 与测试缓存互撞）。

### 5.1 C 棒扩权说明（控制器追加，2026-12-18 · A 棒交付后）

A 棒已交付（`docs\b104-plan.md` §6 的 A1–A5 逐条有用例），但**新下界语义**让 22 条**既有**用例转红
（core_data 18 例 / 4 文件；desktop 4 例 / 2 文件）—— 这些用例的夹具把「今天 / 起始日」**硬编码成过去的固定日期**
（如 `'2026-11-11'`、`'2026-03-10'`），而新契约的「创建当日」取**真实时钟**，于是物化 0 行 / 截止日早于起始日。

**扩权理由**：这些用例断言的是**旧语义**（新建规则可向历史回填），正是需求 3 要去掉的行为；不修则整包门禁必红。
**授权范围** = 上表 C 行那 6 个文件；**只许改夹具里的硬编码日期**（改成「相对真实今天」的偏移量），**不得改断言语义**；
`b90_recurring_reminder_test.dart` 里「截止日早于起始日必须被拒」那条语义**必须保留**。
**禁止**：改 `packages\core_data\lib\**`、`apps\desktop\lib\**`、任何 `pubspec`、任何 l10n、任何本批新测试文件。

### 5.2 D 棒扩权说明（控制器追加，2026-12-18 · 控制器亲跑 desktop 全量后）

控制器亲跑 desktop 全量（`reports\b104\desktop-test.log`，实测 `+2012 -1`）⇒ **唯一红项**是既有文件
`apps/desktop/test/b90_reminder_switch_test.dart` 的用例「起始日默认 = **选中日**、截止日不限；勾 PC ⇒ 1/0 落库」：

- 该用例把 `_today = '2026-12-05'` 同时当作「面板选中日」和「假今天」注入 `todayProvider`（`:49` `:71`），
  并断言落库 `startDate == '2026-12-05'`（`:343`）。
- 新契约下：弹窗默认起始日 = `todayProvider`（A 棒已改 `recurring_task_dialog.dart`），而 `core_data` 的
  `create()` 又把有效起始日夹到**真实创建日**（`recurring.dart` 的 `creationDay`）⇒ 落库 `startDate = 2026-12-18`（真实当日）。
- 这条断言锁的是**旧语义**（可回填到面板选中日），正是需求 3 要去掉的行为 ⇒ 与 C 棒同类，须改。

**授权范围** = 上表 D 行那 **1 个文件**。**允许**：把该用例的期望值从「面板选中日」改为「添加当日（= 落库规则的创建日）」，
并同步更新该用例标题与文件头注释里描述旧契约的那两句。**必须做到**：

1. **不得**删 / 改名 / 弱化 / 跳过该用例（不许 `skip`、不许放宽断言）；
2. 期望值必须**由落库数据本身推导**（如 `created_at` 推导出的创建日），**不得**写死 `'2026-12-18'` 这类具体日期；
3. 断言语义必须**比改前更强**：仍须能区分「起始日 = 添加当日」与「起始日 = 面板选中日（2026-12-05）」——
   即断言值必须**不等于** `'2026-12-05'`；
4. 同文件其余用例（含「不动勾选框 ⇒ 两通道落库都是 0」）**语义不动**。

**禁止**：改 `apps\desktop\lib\**`、`packages\**`、任何 `pubspec`、任何 l10n、任何其他测试文件。
**必跑**：`flutter test test/b90_reminder_switch_test.dart`（该文件全绿）+ `flutter analyze`（在 `apps\desktop` 下，逐字 `No issues found!`）。

---

## 6. 判据（验收编号，逐条要有证据）

### 需求 3（A 棒）

| # | 判据 |
|---|---|
| A1 | 新建规则时传入「昨天」作为起始日，**落库的有效起始日 = 创建当日**（断言相等） |
| A2 | 新建规则（今天创建）后访问 **3 天前**的日期，`plan_item` 行数**不增加** |
| A3 | 老规则（`start_date IS NULL`，`created_at` = N 天前）访问 `created_at` **之前**的日期 → **不物化**；访问 `created_at` 当日 → 正常物化 |
| A4 | 起始日在未来的规则，未来之前不物化 |
| A5 | 桌面弹窗新建规则的**默认起始日 = 今天**（断言，不是观感） |

### 需求 1（B 棒）

| # | 判据 |
|---|---|
| B1 | md 生成器：给定固定数据集 → 输出含标题、日期、分区标题 |
| B2 | docx 生成器：输出是**合法 zip**，含 `[Content_Types].xml` / `_rels/.rels` / `word/document.xml`，且 `document.xml` 含预期正文 |
| B3 | pdf 生成器：输出以 `%PDF` 开头、字节数 > 0、页数 ≥ 1、中文字形**随字体嵌入**（断言字体已嵌入或体积含 CJK 字体子集） |
| B4 | 时间范围过滤生效：区间外记录不出现在输出里 |
| B5 | 内容类别多选生效：只勾 1 类 → 输出只含该类 |
| B6 | 导出默认起点 = 启用日期（D1） |

### 需求 2（B 棒）

| # | 判据 |
|---|---|
| C1 | 库中最早的真实内容行日期 = 启用日期默认值（断言） |
| C2 | `origin_ref LIKE 'recurring:%'` 的物化行**不**成为最早内容日 |
| C3 | `day_log` 空行**不**成为最早内容日 |
| C4 | 无任何内容 → 默认启用日期 = 今天 |
| C5 | 设置页可读、可改，改后落 `settings` KV，重启可读回 |

---

## 7. 门禁命令（环境变量必须**进程内**设置）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
$flutter='F:\soft\flutter\flutter\bin\flutter.bat'
```

- `flutter analyze` **必须在 `apps\desktop` 目录下跑**（否则 `tools\gates\**` 的 20 条既有问题造成假红）；期望逐字 `No issues found!`。
- 跑全量前先 `Move-Item apps\desktop\build\test_cache\build apps\desktop\build\test_cache\build_stale_b104`（**改名挪走，不删**），否则 OS Error 183 挂死。
- 包基线（B103 收口值）：core_data 507 / core_db 238 / core_domain 110 / core_sync 177；desktop 全量 **1993**。
- 权威门禁（**控制器亲跑**）：
  `pwsh -NoProfile -ExecutionPolicy Bypass -File reports\task51-gate.ps1 -ExpectDesktopTests <当轮实测数>`
  `-ExpectDesktopTests` 必须传**当轮实测数**，沿用旧数必假红。
- 门禁装置 `$patterns` / `$pkgAllowed` 已由控制器登记 B104 路径（`reports/task51-gate.ps1`，注册不改变任何计数、阈值或判定规则）。

---

## 8. 取证纪律

- 真机取证走沙箱：`FLUXLOG_DATA_DIR` 指到项目内临时目录 + `reports\task29-desktop-check.ps1` 守卫；**不得**在影刀虚拟桌面抓屏（用 `PrintWindow`）。
- **观感项不得据像素或契约记 PASS**；拿不到证据就如实登记「未做 + 遗留」。
- 台账数字（用例数、字节数、sha、行号、节号）**一律盘上回读**，不抄摘要。
- 所有产出留在项目内；**严禁**读 `D:\Users\Duanyi\.minimax\maintenance\task-state\LATEST.md`（那是别的项目的交接卡）。

---

## 9. 硬约束（铁律摘要，R1–R9）

| 律 | 要点 |
|---|---|
| R1 | 控制器**不得**改 `apps\**` / `packages\**`；worker 只写自己那行写集 |
| R2 | `analyze` 逐字 `No issues found!`；全量用例数与阈值一致 |
| R3 | **不 commit / push / tag / Release / 站内替换 / 抬版本号** |
| R4 | 不删文件，只改名归档 |
| R5 | 拿不到证据如实登记「未做 + 遗留」 |
| R6 | 复选框**控制器独占**，且必须等长替换 |
| R7 | 产出留在项目内；不读跨项目交接卡 |
| R8 | 本派工书 = 唯一实现契约 |
| R9 | 对外可见文本（README / commit subject / Release / tag 注解）一律**英文**；`docs\` 内部不限 |

---

## 10. 复选框（**仅控制器打**，worker 不得勾选）

- [x] A 棒开工前已确认 `packages/core_data` / `packages/core_domain` 基线用例数
- [x] A 棒实现落盘（写集无越界）
- [x] A 棒判据 A1–A5 有测试证据
- [x] B 棒开工前已确认 A 棒完工
- [x] B 棒实现落盘（写集无越界）
- [x] B 棒判据 B1–B6、C1–C5 有测试证据
- [x] `flutter analyze` 逐字 `No issues found!`
- [x] desktop 全量用例实测数已取得（> 1993）
- [x] 权威门禁亲跑并存档 `reports/b104/`（VIOLATIONS=0）
- [x] 真机取证已做 / 已如实登记未做项
- [x] `docs/b81-ledger.md` §59 收口 + `AGENTS.md` §7.28 + `docs/handoff-b104-*.md`
- [x] 接力 prompt 已写进最终回答正文
