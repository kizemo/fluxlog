# B96 · W3 派工书：英文语言下不显示中国传统节日（U4）

> 你是 **worker 子会话**，只实现本派工书写集内的内容。派工书是唯一实现契约（AGENTS.md §2 R8）。
> **模型口径（R8 偏离，已由控制器登记）**：本棒**不覆盖模型 = 继承控制器会话模型**，`effort=max`。
> 不要猜模型键、不要改模型、不要改仓库根任何配置文件。

---

## 0. 背景（最小上下文）

FluxLog（知行日志）是 Flutter 桌面应用，仓库根 `F:\soft\00selfmade\fluxlog`，桌面端在 `apps\desktop`。
节日引擎在 `packages\core_data\lib\src\festivals.dart`：`kFestivalDefinitions` 共 **25 条**，
其中 **12 条 `FestivalKind.solar`（公历）**、**13 条农历 / 节气**（春节、元宵、龙抬头、端午、清明、中秋、重阳、腊八、小年、除夕、冬至等）。

用户当轮诉求：

> 英文语言下，**不要显示中国传统节日**。

---

## 1. 盘面事实（控制器已回读源码，逐条属实）

1. **日历网格已经是对的**：`apps\desktop\lib\src\pages\calendar_page.dart` 的 `_festivalLabels()` 里
   `final bool includeLunar = l10n.language == AppLanguage.zh;` ⇒ 英文态 `festivalsOn(includeLunar: false)`
   ⇒ 农历/节气 13 条**不进月历网格**。**这一条不许改坏。**
2. **漏网之鱼在「节日设置面」**：
   - `apps\desktop\lib\src\mobile\festival_settings_page.dart`（第 60 行显示列表 / 第 97 行 25-key 写入映射）：无条件遍历 `kFestivalDefinitions` 列出全部 25 条；
   - `apps\desktop\lib\src\widgets\festival_settings_panel.dart`（第 76 行显示列表 / 第 107 行 25-key 写入映射）：同样无条件列 25 条。
   ⇒ 英文语言下用户仍会看到 `Spring Festival / Lantern Festival / Dragon Boat Festival / Mid-Autumn Festival /
   Qingming Festival / Laba Festival / Little New Year / Lunar New Year's Eve / Winter Solstice …`
   = **13 条中国传统节日**（英文名照样是中国传统节日）。
3. 节日名的英文文案**早就存在**（`l10n\parts\calendar.dart` 里有 `calendarFestivalSpringFestival => 'Spring Festival'` 等 13 条），
   所以现象是「**英文态照常列出**」，不是「翻译缺失」。
4. `festival_settings_panel.dart` 约 107 行还会用 25 个 key 拼一张 `def.key: enabled` 的偏好映射
   （存的是用户在中文态关掉/打开的开关）。**这张映射必须保持 25 个 key** —— 切语言不得损坏用户已存的偏好。

---

## 2. 写集（**唯一**允许改动的路径；越界即违规）

- `apps\desktop\lib\src\mobile\festival_settings_page.dart`（盘面已核实**存在**；`apps\desktop\lib\src\pages\festival_settings_page.dart` **不存在**，是路径误记）
- `apps\desktop\lib\src\widgets\festival_settings_panel.dart`（盘面已核实**存在**；`apps\desktop\lib\src\widgets\settings\festival_settings_panel.dart` **不存在**，是路径误记）
- `apps\desktop\lib\src\mobile\mobile_more_tab.dart`（**已核实零节日引用 —— 不动**，除非你自查后另有发现）
- `apps\desktop\test\b94_calendar_festival_test.dart`（**已核实它只测日历网格副文本行与 `festivalsOn`，不锁节日设置面列表 ⇒ 本棒不动**；该文件本棒归 W1 所有，你**只许只读**，若发现它另有锁住设置面列表的断言，报告里点名，不要改）
- `apps\desktop\test\b96_festival_locale_test.dart`（**新建**）

**禁改**：`packages\core_data\**`（节日引擎与 `kFestivalDefinitions` 是**只读消费方**，一个字都不许改）、
`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\providers.dart`、`apps\desktop\pubspec.yaml`、
`apps\desktop\test\` 下**除上面两份**之外的任何文件（若别的测试文件因本改动必红，**不要改它**，报告里点名）。

---

## 3. 任务

### T1 英文态只列公历节日

- 在**两个设置面**（页面 + 面板）的**显示列表**上按语言过滤：
  - 中文态（`l10n.language == AppLanguage.zh`）⇒ 维持现状，25 条全列；
  - 英文态 ⇒ 只列 **`FestivalKind.solar`** 的 12 条。
- **不许手抄 12 条名单**：过滤条件必须写成「`def.kind == FestivalKind.solar`」这类**按定义表过滤**的形式
  （名单权威只在 `packages\core_data` 的 `kFestivalDefinitions` 一处，手抄必漂）。
- 若 `mobile_more_tab.dart` 也列节日 ⇒ 同样口径处理。

### T2 偏好映射不许被裁

- 偏好映射 / 开关状态的 key 集合**保持 25 个**（含农历/节气），
  即使英文态不显示它们。用户在中文态关掉的农历节日，切到英文再切回来，**必须仍是关着的**。
- 实现上：过滤**显示列表**，不要过滤**数据源**。

### T3 零 l10n 变更

**不许**新增 l10n getter、**不许**改 `apps\desktop\lib\src\l10n\` 下任何文件
（尤其**不许**为了「本语言不显示传统节日」再加一句提示文案 —— 用户没要求，改了还会踩 l10n 三处计数）。

### T4 别动日历网格

`pages\calendar_page.dart` **不在写集内** ⇒ 它的 `includeLunar` 逻辑**保持原样**，不许改（它已经是对的）。

---

## 4. 验收（你必须自证，控制器会复核）

1. **analyze**：在 `apps\desktop` 内 `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ 必须**逐字** `No issues found!`。
2. **跑测试前**挪缓存（R2）：`Move-Item apps\desktop\build\test_cache\build apps\desktop\build\test_cache\build_stale_<时间戳>`（改名，不删）；
   然后 `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ 全绿，并**如实报出最终用例总数**。
3. **新用例** `b96_festival_locale_test.dart` 至少覆盖：
   - **英文态**：设置面列出的节日里**不含任何农历/节气节日名**（`Spring Festival` / `Mid-Autumn Festival` /
     `Qingming Festival` / `Laba Festival` / `Lunar New Year's Eve` / `Little New Year` / `Winter Solstice` … 一个都不许出现），
     且**含**公历节日（如 `New Year's Day` / `Christmas Day` / `National Day`）；
   - **中文态**：25 条全列（含「春节」「中秋节」「清明」…）；
   - 偏好映射在英文态**仍是 25 个 key**。
4. **鉴别力自证（R5）**：至少一条**红样本**（例如把语言过滤去掉 / 把偏好映射裁成 12 key）⇒ 新用例**判红**；
   恢复后**再跑一次确认全绿**。两次日志落盘（`reports\b96-w3-red.txt` / `reports\b96-w3-green.txt`）。
5. **源码卫生**：`.dart` 文件 **LF 换行、无 BOM、无 `print(`、无 `[\x00-\x08]` 控制字符**。
6. **写报告** `reports\b96-w3-report.md`（中文即可）：逐条对 T1/T2、两个设置面各自改了什么、
   移动端设置面的处理与否（及理由）、红/绿日志路径、最终用例总数、analyze 原话、
   **你发现但无权修改的越界项清单**。

---

## 5. 纪律（越界即回滚）

- 只改 §2 列出的文件；**不许** commit / push / 打 tag；**不许**改版本号。
- 不许改 `packages\**`、不许改 `l10n\`、不许改 `providers.dart`、不许改 `pubspec.yaml`。
- 结论要打在**运行时产物**上；真机像素取证由控制器做。
- 拿不到证据就如实写「未做 + 遗留」。
- 完成后**不要**碰 `AGENTS.md` / `docs\b81-ledger.md` / 计划文件的复选框（控制器独占，R6）。
