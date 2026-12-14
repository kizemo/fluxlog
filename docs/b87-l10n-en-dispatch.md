# B87-W5 派工书：英文态残留中文收口

> 控制器写集文件。本文件是本批**唯一实现契约**（R8）。
> 批次号 B87-W5｜模型 `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`｜effort `high`。
> 零分发（R3）：不抬版本、不出包、不打 tag、不发 Release、不替换站内包。

---

## 1. 背景与目标

用户当轮指令：**「在英文态抓帧结账前，检查在英文态下，界面中是否有残留的中文……在修改后，操作英文态抓帧结账。」**

控制器已完成英文态**逐页实机取证**（13 张帧，`reports\b87-accept-en\*.png`，release 产物 + 只读库副本 + `settings.locale='en'`）。
结论：英文态**框架文案基本已英化**，但仍有 **4 类代码级漏译** 在英文态露出中文（本文件 §3 逐条列文件行号、现象、期望）。

本批目标：**把这 4 类漏译修掉，并补上显示映射口径**，让英文态不再出现「界面框架自带的汉字」。
**不处理**用户数据 / 种子内容里的汉字（见 §4 边界）。

---

## 2. 已取证的现象（帧为证）

| 帧 | 页面 | 英文态下仍见中文 | 性质 |
|---|---|---|---|
| `en-mood.png` | 心态 | 卡片标题「履约负责/高效高质/积极思维/自我效能/利他贡献」、卡片说明「说到就做到：……」等 5 条、图表图例同上、图表小节标题「每日心态走势」「每周心态走势」 | **代码级漏译**（本批 F1） |
| `en-journal.png` / `en-a.png` | 今日 | 右轨「Learning Plan」面板里「已顺延 N 天 / 昨天未收口」类 note（源码级确认，帧上今日页该区块折叠未展开） | **代码级漏译**（F2） |
| `en-learning2.png` / `en-study-tab.png` | 学习 | 学习正文远程图无 alt 时显示「图片」 | **代码级漏译**（F3） |
| 移动端（源码级） | 移动习惯清单 / 移动回顾 | 习惯单位直接渲染落库值「次」；回顾页直接渲染 `entry.note` | **代码级漏译**（F4） |
| `en-learning2.png` | 学习 | 右轨「Learning Plan」面板计划标题被压成**逐字竖排**（一列一个字）；下面 meta 出现「1/10 sections · 1/10 sections」重复 | 英文态版式缺陷（F5） |
| `en-todo.png` | 待办池 | 表头英文单词被拦腰折断：「Importanc / e」「Reschedul / e」 | 英文态版式缺陷（F6） |

**已排除**（不得再改、不得当成缺陷上报）：

- 用户举例的「文件夹」「其它文件」「2项」：**在 `apps\` + `packages\` 全树 0 命中**，13 张英文态帧里也**从未出现** ⇒ 判定为 **Windows 侧**（资源管理器 / 系统本地化）文案，不是 FluxLog 缺陷。
- 学习分类名「语言 / 诗词文学 / 管理营销 / 行动日志」、资料标题「用日志帮助精进 —— FluxLog必读」「100小词走天下」、分节标题「一、多数人的日志，败在第三天」：属 **种子内容 / 用户数据**（`packages\core_db\lib\src\learning_seed.dart` + `apps\desktop\assets\learning\actlog_guide.md`），**不翻译**（见 §4）。
- 习惯名、目标名、项目名、计划标题里的汉字：**用户自填数据**，不翻译。
- `settings.dart` 的「简体中文」语言芯片：**语言名用本族语言书写是标准做法**，保留。

---

## 3. 必做清单（F1–F4 必须；F5–F6 必做但可报「暂不可行 + 理由」）

### F1 心态页维度文案（中文 → 按 key 映射到已有 l10n getter）

根因：`packages\core_data\lib\src\mood_dimensions.dart:88-125` 的 `label` / `description` 是**中文落库值**，
界面直接渲染它们；而 `apps\desktop\lib\src\l10n\parts\habit.dart` **已有**成对 getter（zh + en 都存在，
基线测试保证中英不同）：

| 维度 key | 已有 getter |
|---|---|
| `fulfillment` | `moodDimFulfillmentLabel` / `moodDimFulfillmentDesc` |
| `efficiency` | `moodDimEfficiencyLabel` / `moodDimEfficiencyDesc` |
| `positiveMind` | `moodDimPositiveMindLabel` / `moodDimPositiveMindDesc` |
| `selfEfficacy` | `moodDimSelfEfficacyLabel` / `moodDimSelfEfficacyDesc` |
| `contribution` | `moodDimContributionLabel` / `moodDimContributionDesc` |

- **落库值不许改**（`mood_dimensions.dart` 不在写集内）：只做**显示映射**，口径照抄
  `apps\desktop\lib\src\widgets\habit_section.dart:158` 的 `_displayUnit`（落库值 → l10n 显示值）写法。
- 显示点：`apps\desktop\lib\src\pages\mood_page.dart`（`_MoodBody` 卡片标题 / 说明、图表图例）、
  `apps\desktop\lib\src\widgets\mood_section.dart`（若它也渲染维度文案，一并改）。
- **legacy 维度名**（`core_domain` 的「认真 / 快 / 坚守承诺 / 保证完成任务 / 乐观」，l10n 已有
  `moodLegacyDiligent` 等）若在任何显示点被直接渲染，同样改成按 key 映射。
- `mood_page.dart:87` 的 `title: '每日心态走势'`、`:95` 附近的 `title: '每周心态走势'` 是**硬编码中文**
  ⇒ 新增两个 l10n getter：

  | 新键 | zh（逐字沿用旧串） | en |
  |---|---|---|
  | `moodPageCurveDailyTitle` | `每日心态走势` | `Daily mood trend` |
  | `moodPageCurveWeeklyTitle` | `每周心态走势` | `Weekly mood trend` |

### F2 站会 note（core_data 烤中文 → 应用层按 l10n 渲染）

- 根因：`packages\core_data\lib\src\standup.dart:293-294` 把 `'已顺延 ${row.carriedOverDays} 天'` /
  `'昨天未收口'` **烤进** `StandupEntry.note`；`apps\desktop\lib\src\widgets\standup_section.dart:144-146`、
  `apps\desktop\lib\src\mobile\mobile_review_sheet.dart:384-386` **直接渲染** `entry.note` ⇒ 英文态出中文。
- l10n **已有** `domain.deferredDays(int days)`（zh `已顺延 $days 天` / en `Carried over $days day(s)`），
  但**全仓无调用点** ⇒ 本批把它接上。
- 「昨天未收口」没有 getter ⇒ 新增一个（放 `parts\today.dart`，`todayStandup*` 族）：

  | 新键 | zh（逐字沿用旧串） | en |
  |---|---|---|
  | `todayStandupNotClosed` | `昨天未收口` | `Not closed yesterday` |

- **口径要求**：包层只出 id / 结构，不出文案（照 `packages\core_data\lib\src\priority.dart:86` 的既有口径）。
  ⇒ `standup.dart` 停止烤中文：`note` 只保留用户自己写的 `resultNote`（可能为空），
  「已顺延 N 天 / 昨天未收口」由**应用层**按 `carriedOverDays` 与 `note` 是否为空渲染。
  **语义必须与改前逐字等价**：
  - `carriedOverDays > 0` ⇒ 显示「已顺延 N 天」（改前即使 `resultNote` 非空也只显示这句）；
  - `carriedOverDays == 0` 且 `resultNote` 为空 ⇒ 显示「昨天未收口」；
  - `carriedOverDays == 0` 且 `resultNote` 非空 ⇒ 显示 `resultNote` 原文。
  ⇒ 改前 core_data 的产出语义（note 里烤好的文本）与改后（note 只留用户原文 + `carriedOverDays`）
  必须在**渲染层**拼回同一结果；core_data 现有断言 `packages\core_data\test\standup_test.dart:245`
  （`expect(brief.blockers.first.note, '昨天未收口')`）要按新口径改写。
- 移动端 `mobile_review_sheet.dart` 同口径（它有 `AppLocalizations` 上下文，参考同文件 `_tagOf` 的取法）。

### F3 学习正文图片 alt

- `apps\desktop\lib\src\widgets\learning\learning_study_body_markdown.dart:615`
  `'图片'` 是硬编码中文（远程图没有 alt 时的替代文本）⇒ 新增 l10n getter（放 `parts\learning.dart`）：

  | 新键 | zh | en |
  |---|---|---|
  | `learningImageAlt` | `图片` | `Image` |

### F4 移动端习惯单位

- `apps\desktop\lib\src\mobile\mobile_habits_tab.dart:149` 直接渲染 `habit.targetUnit`（落库值「次」），
  桌面端已做映射（`apps\desktop\lib\src\pages\habits_page.dart:230`：
  `stored == '次' ? t.commonUnitTimes : stored`）⇒ 移动端照同一口径改（`commonUnitTimes` 已有，zh `次` / en `times`）。
- **落库值不翻译**：`apps\desktop\lib\src\widgets\habit_quick_dialog.dart:208` 的 `targetUnit: '次'`
  **保持不动**（`parts\dialog.dart` 与 `parts\habit.dart` 的头部注释已明写「落库值不翻译」）。

### F5 学习右轨「Learning Plan」标题竖排（英文态版式）

- 现象见 `en-learning2.png` / `en-study-tab.png`：面板里计划标题被压成**一列一个字**竖排。
- 期望：标题**单行显示，超宽省略号截断**，不逐字换行；同时不得再出现「1/10 sections · 1/10 sections」这种
  明显重复的 meta（若重复是因为同一数字被渲染两次，去掉重复的那一次）。
- 取证帧：`reports\b87-accept-en\en-learning2.png`、`reports\b87-accept-en\en-study-tab.png`。
- 若 1 小时内做不到「单行省略号」的最小改动，**允许回报暂不可行 + 理由**，不得改坏右轨版式。

### F6 待办池表头英文单词硬折行

- 现象见 `en-todo.png`：表头「Importance」被拆成「Importanc / e」，「Rescheduled」被拆成「Reschedul / e」。
- 期望：**英文单词不得拦腰折断**（允许整词省略号截断或加宽列）。只改表头文本的换行/截断行为，
  不动表格数据列语义与排序。

---

## 4. 边界（不得做）

1. **不碰种子内容与用户数据**：`packages\core_db\lib\src\learning_seed.dart`、
   `apps\desktop\assets\learning\actlog_guide.md`、`packages\core_data\lib\src\mood_dimensions.dart`
   里的中文**一律不改**（分类名 / 资料标题 / 分节标题 / 维度落库值都是内容，不是界面文案）。
2. **不删文件、不改分发**：不抬版本、不出包、不改 `release\`、不打 tag。
3. **不改写集外任何文件**（含 `docs\`、`reports\`、`AGENTS.md` —— 那三处是控制器的）。
4. **不改中文态文案**：zh 串一律逐字沿用旧串（含标点），只新增 en 与显示映射。
5. **不改「简体中文」语言芯片**。
6. 不动 `apps\desktop\lib\src\l10n\l10n_keys.dart` 里既有键的**键值/映射语义**；
   新键按既有格式追加（键常量 + 映射表条目 + `apps\desktop\test\l10n_base_test.dart` 的 getter 登记表）。
   `l10n_base_test.dart` 断言 getter 全集登记 + 中英两态非空且（除两条白名单外）必须不同 ⇒
   **新增 getter 必须同时登记**，否则基线测试会红。

---

## 5. 写集（只有这些文件可写）

```
apps\desktop\lib\src\pages\mood_page.dart
apps\desktop\lib\src\widgets\mood_section.dart
apps\desktop\lib\src\widgets\standup_section.dart
apps\desktop\lib\src\widgets\learning\learning_study_body_markdown.dart
apps\desktop\lib\src\mobile\mobile_habits_tab.dart
apps\desktop\lib\src\mobile\mobile_review_sheet.dart
apps\desktop\lib\src\l10n\parts\habit.dart
apps\desktop\lib\src\l10n\parts\today.dart
apps\desktop\lib\src\l10n\parts\learning.dart
apps\desktop\lib\src\l10n\l10n_keys.dart
packages\core_data\lib\src\standup.dart
packages\core_data\test\standup_test.dart
apps\desktop\test\l10n_base_test.dart
apps\desktop\test\b87_l10n_en_test.dart        （新建：本批新增测试）
```

越界写任何其它文件 = 违规（控制器会用 `git status --porcelain=v1 -uall` 前后集合比对复核）。

---

## 6. 验收判据（控制器复核用）

1. `flutter analyze` 在 `apps\desktop` 逐字输出 `No issues found!`。
2. `packages\core_data` 与 `apps\desktop` 全量测试通过（desktop 基线 **1824 通过**，本批只增不减）。
3. 新增测试 `apps\desktop\test\b87_l10n_en_test.dart` 至少覆盖：
   - 英文态下 5 个心态维度的 label/desc **不含汉字**（用 `RegExp(r'[\u4e00-\u9fff]')` 断言）；
   - 英文态下 `moodPageCurveDailyTitle` / `moodPageCurveWeeklyTitle` 不含汉字，且与 zh 不同；
   - 英文态下站会 note（`已顺延 N 天` / `昨天未收口` 两种情形）不含汉字；
   - 英文态下 `learningImageAlt` 不含汉字；
   - 英文态下习惯单位显示为 `times`（不是「次」）。
4. 中文态**逐字不变**：既有断言里所有 zh 串保持原样（`l10n_base_test.dart` 的 930 条登记表 +
   `task61/task63/task69` 系列中文断言全绿）。
5. 写集纪律：`git status --porcelain=v1 -uall` 在 worker 开始前 / 结束后**条目集合逐条一致**（只允许写集内文件新增/修改）。

---

## 7. 命令与环境（照抄，别自己发明）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze        # 期望逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact
```

跑测试前必须把两个测试缓存目录**改名挪走**（不删）：

```powershell
Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_b87w5_moved' -ErrorAction SilentlyContinue
Move-Item 'F:\soft\00selfmade\fluxlog\packages\core_data\build\test_cache\build' 'F:\soft\00selfmade\fluxlog\packages\core_data\build\test_cache\build_b87w5_moved' -ErrorAction SilentlyContinue
```

仓库根 = `F:\soft\00selfmade\fluxlog`；一律绝对路径；不要用 `Set-Location` 之后写文件。

---

## 8. 回报格式（子会话最终回复必须逐条给）

1. 逐条 F1–F6 的状态：done / done-with-deviation（写清偏离）/ **暂不可行（写清理由与已试方案）**；
2. 实际改动的文件清单（**盘上回读的字节数**，不要抄摘要）；
3. `analyze` 输出末行**逐字**；
4. 两个包的测试末行（通过数）；
5. 新增/修改的测试文件与它们各自覆盖的判据；
6. **明确列出没有做、也没验证的部分**（不许含糊）。

---

## 9. 写集补登（控制器追认 · 2026-12-14）

W5/W5b/W5c 执行中出现 §5 写集外改动。根因与追认如下（控制器裁决；不改既有实现，只补记契约，使台账自洽）：

| 文件 | 改动者 | 根因 | 裁决 |
|---|---|---|---|
| `apps\desktop\test\l10n_harness.dart` | W5 | §4.6 / §6.4 把「getter 登记表」写成 `l10n_base_test.dart`，**真实登记表在 `l10n_harness.dart` 的 `l10nAccessors` 表**（853 → 858 条）。新增 5 个 getter 必须登记在该表，否则 `l10n_base_test.dart` 的条数断言会红。 | 追认补登。**派工书点名错误，责任在控制器**，worker 依 §4.6 的意图行动，不判违规。 |
| `apps\desktop\test\b37_learning_display_test.dart` | W5 | F3 让 `LearningMarkdownView` 经 `L10nScope` 取图片 alt 文案 ⇒ 该测试的 `_pump()` 必须挂 `l10nScope(...)`，否则渲染层取不到文案。 | 追认补登。改动是 F3 的必然前提；中文态渲染逐字等价（`l10nScope` 默认中文作用域）。 |
| `apps\desktop\test\b38_learning_alignment_test.dart` | W5 / W5b | 同上。**W5 改 `b38` 时漏加 `import 'l10n_harness.dart';`** ⇒ `flutter analyze` 编译断链（`undefined_function l10nScope`），由 W5b 补 import 修复（23,650 → 23,835 B）。 | 追认补登 + **W5 记一次实打实的违规**：漏 import 造成全量门禁编译断链，由控制器在 13:59 停止该回合。 |
| `apps\desktop\lib\src\pages\todo_pool_page.dart` | W5b | F6 表头英文态折行，根因文件不在 §5 写集。 | W5b 派工时已由控制器扩展写集；本节追认记入契约。 |
| `apps\desktop\lib\src\widgets\learning\learning_plan_section.dart` | W5c | F5 英文态标题竖排，根因文件不在 §5 写集。 | W5c 派工时由控制器扩展写集，并要求「写集外先报『不改 + 最小补丁建议』」；worker 照此执行，未越界。 |
| `apps\desktop\test\b87_w5_f6_f5_test.dart` | W5b / W5c | 本批 F5/F6 判别性测试（新建）。 | 追认补登。 |

其它写集外痕迹：`apps\desktop\windows\flutter\ephemeral\generated_config.cmake` 是 `flutter build` 自动再生成物，非源码改动，不计违规。

**判据修正（AGENTS.md §5 坑 225/226 已落盘）**：

1. 派工书写「登记表 / 登记台账」时必须点名**真实持有该表的那个文件**（本项目是 `apps\desktop\test\l10n_harness.dart` 的 `l10nAccessors`，不是 `l10n_base_test.dart`）；点名错 ⇒ worker 必然越界，且控制器不能据此判违规。
2. 生产 widget 改走 `L10nScope` 取文案后，既有测试的 `pump` 包裹必须同步改（挂 `l10nScope(...)`）⇒ 派工前应 grep 既有测试的 pump 点并写进写集，否则必然越界 + 编译断链。
3. 写集纪律复核必须**按 mtime** 而非只按 `git status` 集合比对：基线已脏的文件（如本批之前的 B81/B82 改动）在集合比对里看不出来。
