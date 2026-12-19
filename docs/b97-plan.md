# B97 计划：日历格新增农历日期行 + 四类文本字号/颜色分层 + 跨格垂直对齐

> 批次：**B97**（2026-12-15，接 B96 收口棒）
> 上游权威文档：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 236/254/270/272/275/276/277/278）、`docs\handoff-b96-20261215.md`、`docs\b81-ledger.md` §51、`docs\b96-plan.md`
> 控制器写集：`docs\` `reports\` `tools\`、`AGENTS.md`。**`apps\**` 与 `packages\**` 只能由 worker 子会话改（R1）。**
> 真源优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。

---

## 0. 现状快照（2026-12-15 盘上回读）

| 项 | 值 |
|---|---|
| HEAD | `54805e6`（`docs: record B94 gate round 7 on final clean tree`） |
| 工作树 | **38 条改动**（22 M + 16 ??）= B95 + B96 未提交成果（本棒一律不动其语义） |
| 源码版本 | 1.2.24+22（B95 已抬，工作树内，未 commit） |
| `release\` 顶层 | `fluxlog-Setup-1.2.23.exe` 23,681,175 B / sha16 `4D46EE1C449C8C05`（**唯一可分发包**，R3 未获授权 ⇒ 本棒零对外分发） |
| 候选包 | `release\_candidate-1.2.24-b96\fluxlog-Setup-1.2.24.exe` 23,680,772 B / sha16 `789EB62DE56D1D49`（B96 产物，零改动保留） |
| 门禁基线（B96 收口） | desktop **1932** / core_data **492** / core_db **238** / core_domain **110** / core_sync **177** |
| 台账下一节 | **§52**（`docs\b81-ledger.md` 现有末节 = §51） |
| AGENTS.md 下一坑号 | **279**（现有末坑 = 278） |

---

## 1. 用户当轮需求（逐条定性，盘上回读源码）

用户原话（一条）：

> 中文语言下，日历界面，在日期下面，显示农历日期，请参考其它万年历软件的界面，注意垂直对齐不同元素。使用不同的字体大小、文本颜色，区别日期、农历日期、节日、纪念日等，要求界面美观。

拆成 5 个可验收子项：

| # | 子项 | 源码事实（定性） | 本棒处置 |
|---|---|---|---|
| **U1** | 中文态日历格在日期**下面**显示农历日期 | `widgets\calendar_month_view.dart` 的 `_DayCell.build()` 内容列 = 日号行 + 两行副文本（节日 / 纪念日），**没有农历行**。农历换算能力**早已存在**：`packages\core_data\lib\src\festivals.dart` 有 `_lunarInfo`（1900–2100 全表）、`solarToLunar()`、`LunarDate`、`lunarMonthDays()`，但桌面端**只把它用于「哪些天是农历节日」**（`festivalsOn(includeLunar:)`），**从不显示农历日期本身**。**成立** | W1：core_data 出口径函数（农历日名 / 月名 / 组合标签）；W2：中文态格内新增农历行 |
| **U2** | 参考其它万年历软件的界面 | 常见万年历（如系统日历）的格内结构 = 「大日号 → 小农历日 → 节日」。本项目已有日号 + 两行副文本，缺的就是中间那行农历。**成立** | W2：农历行置于日号行与节日行之间 |
| **U3** | 注意垂直对齐不同元素 | B96 已把「日号行 / 节日行 / 纪念日行」做成**恒占定高槽位**（`_subLines` + `_emptySubRow`），整月对齐成立。**新增农历行必须沿用同一手法**（恒占槽位），否则「有的格有农历、有的没有」会把下面的节日行顶偏。**成立** | W2：农历行**恒占** `calendarSubRowExtent` 槽位；中文态**所有格（含补白格）**占同一组槽位 ⇒ 整张月历（含第一/末周的补白格）逐行对齐 |
| **U4** | 用不同字体大小、文本颜色区分日期 / 农历日期 / 节日 / 纪念日 | 现状：节日行与纪念日行**同字号同颜色**（都是 `calendarSubTextSize` 9/10/11 + `t.ink2`）⇒ 两行**无法区分**；日号 14/15/16 + `t.ink`。**成立** | W2：四类文本改成「字号递减 + 墨色递减」双通道分层（详见 §4 D3–D5） |
| **U5** | 界面美观 | 判据含主观项 ⇒ 按 B14/B15/B16 口径：**像素类判据（格高、槽位、基线、余量）由控制器实测判定**，观感项**等用户肉眼**，控制器不据像素判据记 PASS | W2 出真机帧，控制器如实标注「像素判据 PASS / 观感待用户确认」 |

### 1.1 范围边界（本棒裁决，防止 worker 越界）

- **只做中文态**：英文态**整格不带农历带**（格高也不涨）。理由：用户原话写明「中文语言下」；且英文态 760 窄窗等既有红线不因本棒变动。
- **不改 `l10n`**：农历是中文固有语义、只在中文态显示，放 `packages\core_data`（与农历表同源）。先例 = `dateTitle` 的中文星期名也在 core_data。这样 `test\l10n_base_test.dart` 的三处精确计数（1004 / 1004 / 1088）**一条都不动**（沿用 B96 的 D10 口径）。
- **不改农历表本身**：`_lunarInfo` 是 1900–2100 的权威表，**一个字节都不许改**；本棒只加「把农历日/月翻成中文标签」的出口函数。
- **不动 `apps\desktop\lib\src\pages\calendar_page.dart` 的过滤逻辑**：`festivalLabels` / `contactLabels` 的计算口径（B96 成果）保持原样。

---

## 2. 目标（验收口径）

1. **G1** 中文态日历格：日号行**正下方**新增一行农历文本（农历月首日显示**月名**，其余日显示**日名**）；英文态**没有**这一行。
2. **G2** 中文态整张月历（含首/末周的补白格）**逐行垂直对齐**：日号行、农历行、节日行、纪念日行、赭石批注线、四段脊线在所有格落在同一基线；**零 RenderFlex 溢出**。
3. **G3** 四类文本分层：日号 / 节日 / 农历 / 纪念日**字号互不相同**（16 > 13 > 12 > 11 @ 舒适档）且**墨色互不相同**（`ink` > `ink2` > `meta` > `faint`），节日加粗。浅色与深色两套色板下**顺序一致**。
4. **G4** 农历标签口径正确：初一…初十 / 十一…十九 / 二十 / 廿一…廿九 / 三十；月名 正月…十月 / 冬月 / 腊月，闰月加「闰」前缀；农历月首日显示月名。
5. **G5** 英文态**不受影响**：格高仍 76 / 84 / 92、既有断言全绿；`b94` / `b96` / `calendar_month_view_test` / `task61_*` 等既有日历测试**全部改对**（只改断言值，不改语义、不放宽阈值）。
6. **G6** 门禁全绿：五包 analyze 逐字 `No issues found!`；desktop = **1932 + N**（控制器亲跑实测后回填）；core_data **492 + M** / core_db **238** / core_domain **110** / core_sync **177**；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` / `SITE_VERSION_CHECK=PASS`。
7. **G7** 收口：台账 §52 + `AGENTS.md` §5 新坑 + §7.21 + 本计划复选框 + `docs\handoff-b97-20261215.md`。

---

## 3. 不做项（明写，防止 worker 越界）

- **不做对外分发**（R3 当轮未授权）：不 commit / push、不打 tag、不发 GitHub Release、不上站内、**不抬 `release\` 顶层包**。
- **不抬版本号**：沿用 **1.2.24+22**（该版本从未对外发布）。
- **不动 `packages\core_data\lib\src\festivals.dart` 的农历表**（`_lunarInfo` / `_leapMonthOf` / `_monthDaysOf` / `solarToLunar` 一律不改）。
- **不动 `l10n\` 目录**（零新增 / 零删除 getter）。
- 不改 `apps\desktop\lib\src\providers.dart`（B93 护栏）。
- 不新增第三方依赖。
- 不做安卓真机取证（本棒只做 Windows 桌面端）。
- **不修英文态补白格的槽位错位**（B96 遗留：英文态补白格不占副文本槽位 ⇒ 首/末周脊线偏高）。本棒只在中文态做到全网格对齐；该遗留如实登记进 §52。
- **不改 `calendar_page.dart`** 的节日/纪念日过滤与拼接口径。

---

## 4. 设计决策（D1–D10）

| # | 决策 | 理由 |
|---|---|---|
| **D1** | 农历标签口径放 `packages\core_data\lib\src\festivals.dart`，**不进 l10n** | 农历是中文固有语义且只在中文态显示；表与口径同源，改一处即可；先例 = `dateTitle` 的中文星期名也在 core_data；顺带让 `l10n_base_test.dart` 三处精确计数一字不动 |
| **D2** | 农历行**恒占** `calendarSubRowExtent` 槽位（与 B96 的 `_emptySubRow` 同一手法），空标签（超 1900–2100 范围）留同高空槽 | 「恒占槽位」是 B96 已被真机帧证明的垂直对齐手法；空槽**不带 key**（key 的含义是「这一行有文字」） |
| **D3** | 四类文本的**字号**递减：日号 14/15/16 → 节日 11/12/13 → 农历 10/11/12 → 纪念日 9/10/11 | 用户要「不同字体大小」；四条线各占一档，互不重叠。节日排在农历之前 = 节日更重要（万年历惯例：节日比农历醒目） |
| **D4** | 四类文本的**墨色**递减：日号 `ink` → 节日 `ink2`(+w600) → 农历 `meta` → 纪念日 `faint` | 用户要「不同文本颜色」；四个色阶在**浅色档**（`#322B23`/`#4A4036`/`#5F584B`/`#6E6759`）与**深色档**（`_darkInk`/`#DCD4C7`/`_darkMeta`/`#A79E8F`）**顺序一致** ⇒ 两套色板下层级相同，且全部是既有 token（不新造 hex、不引入新色相，§7.1） |
| **D5** | **节日不用赭石**（不用 `accentInk`），改用 `ink2` + w600 | §7.1 规定赭石 `accent` / `accentInk` **承载「缺口 / 警示」语义**；格内赭石已由 18×2 的缺口批注线承载。若节日也用赭石，缺口日会同时出现「赭石文字 + 赭石短线」⇒ 语义叠用、用户无法分辨 |
| **D6** | **英文态格高不变**（76 / 84 / 92），中文态走**新令牌** `calendarCellExtentWithLunar` = 89 / 99 / 109 | 新令牌 = 原格高 + 一个副文本行高（76+13 / 84+15 / 92+17）⇒ **纸面余量两态都是 12 / 15 / 16**（B94 的余量判据不必放宽、语义不变） |
| **D7** | 中文态**补白格也占满同一组槽位**（农历行 + 节日空槽 + 纪念日空槽），补白格的农历文字用 `t.faint` | 补白格只占空槽、不显示节日/纪念日文字 ⇒ 不违反 B96「补白格不参与本月口径」；但**必须占槽**，否则首/末周的脊线会比中间的周高出一截（用户明确要垂直对齐）。补白格的农历是那一天的**真实农历**，显示它不是「越口径」 |
| **D8** | 农历行的显示口径 = 「农历月首日显示**月名**，其余显示**日名**」 | 主流万年历（如系统日历）在农历月首日显示「正月 / 冬月」这类月名，比「初一」信息量大；且正月初一常常**同时**是春节 —— 分两行才能同时显示「正月」与「春节」，合并成一行会把「正月」顶掉 |
| **D9** | 农历标签**只在中文态**渲染；超 1900-01-31..2100-12-31 的年份返回**空标签**（留空槽，不抛异常） | 日历可翻到任意年份；`solarToLunar` 对越界年份**抛 `ArgumentError`** ⇒ 控件层必须兜住，不能让整个网格崩掉 |
| **D10** | 中文态格高整体抬高（每行 +13/15/17，六行 +78/90/102px） | 用户要「参考其它万年历软件的界面」且农历是新增行 ⇒ 高度必然增长；`CalendarMonthView` 已有 `SingleChildScrollView` 兜底，页面由 `LedgerPaper` 提供真滚动 ⇒ 不引入溢出 |

---

## 5. 任务分解与写集表（写集互斥 ⇒ 串行派工，R8 + 坑 270/256）

| Worker | 范围 | 写集（唯一允许改动的路径） | 依赖 |
|---|---|---|---|
| **W1** | 农历标签口径（数据层） | `packages\core_data\lib\src\festivals.dart`、`packages\core_data\test\b97_lunar_label_test.dart`（新） | 无 |
| **W2** | 日历格农历行 + 四类文本分层 + 跨格垂直对齐（界面层） | `apps\desktop\lib\src\theme\density_profile.dart`、`apps\desktop\lib\src\widgets\calendar_month_view.dart`、`apps\desktop\test\b97_calendar_lunar_test.dart`（新）、`apps\desktop\test\b94_calendar_festival_test.dart`、`apps\desktop\test\b96_calendar_cell_test.dart`、`apps\desktop\test\calendar_month_view_test.dart`、`apps\desktop\test\task61_calendar_today_badge_test.dart`（若断言格高） | W1 |
| **W3** | 门禁 / 打包 / 装机 / 取证 / 收口（**控制器亲跑，不派工**） | `reports\task51-gate.ps1`（只改期望数与精确登记新文件）、`reports\b97\*.ps1`（新）、`docs\b81-ledger.md`、`AGENTS.md`、本计划复选框 | W2 |

**串行理由**：W1 / W2 都要跑测试进程，同 workspace 内并发会撞 `apps\desktop\build\test_cache\build`（OS Error 183）与 native asset 独占锁（坑 270 / 256）。**严格串行**。

**护栏**：任何 worker 都不许改 `apps\desktop\lib\src\providers.dart`、`apps\desktop\lib\src\l10n\**`、`apps\desktop\pubspec.yaml`、`packages\core_data\lib\src\festivals.dart` 以外的 `packages\**` 文件、`docs\`、`reports\`、`AGENTS.md`。

**派工书**：`docs\b97-dispatch-w1-lunar-label.md`、`docs\b97-dispatch-w2-calendar-cell.md`。

**模型（R8）**：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 已从运行时目录移除 ⇒ **不猜键**：worker **不覆盖模型 = 继承本会话模型** + 显式 `effort=max`（B95 / B96 已接受的 R8 偏离，本棒沿用并在台账 §52 登记）。

---

## 6. 验收判据（控制器亲跑）

| 门禁 | 期望 |
|---|---|
| `flutter analyze`（apps\desktop）+ 四包 `dart analyze` | 逐字 `No issues found!` ×5 |
| desktop 全量测试 | **1932 + N**（N = W1/W2 真实新增用例数；控制器亲跑后回填，**按实测对齐期望值，不许放宽阈值**，坑 254 / 236） |
| `packages\core_data` / `core_db` / `core_domain` / `core_sync` | **492 + M** / **238** / **110** / **177** |
| 越界比对 | `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`（新文件须在门禁 `$patterns` **精确登记**：`apps/desktop/test/b97_*.dart`、`packages/core_data/test/b97_*.dart`、`reports/b97-*`） |
| 中文态格高 | 89 / 99 / 109（`calendarCellExtentWithLunar`），纸面余量 12 / 15 / 16 |
| 英文态格高 | 76 / 84 / 92 **不变** |
| 越界比对补充 | `AGENTS.md` / `docs\` / `reports\` 的改动必须在控制器写集白名单内 |
| 候选包 | `release\_candidate-1.2.24-b97\fluxlog-Setup-1.2.24.exe`（**新目录**，`make_installer.ps1` 同名会 throw）；**`release\` 顶层 exe 仍 = 1（1.2.23）**；站内仍 1.2.23 ⇒ `SITE_VERSION_CHECK=PASS` |
| 装机真机 | 静默安装 → 抓帧证明：①中文态格内有农历行；②农历行在整月逐行对齐；③四类文本字号/颜色分层可见；④英文态无农历行且格高不变 |
| 鉴别力自证（R5） | 每棒至少一条**红样本**（改坏实现 → 判据必红）＋恢复后绿样本日志 |

**红线**：门禁判据过期只**对齐实测基线**，**不得**放宽任何数量、阈值或判红规则。白名单只**精确登记**新文件路径。

---

## 7. 风险与已知坑

| # | 风险 | 对策 |
|---|---|---|
| 1 | 中文态格高 +78/90/102px ⇒ 月历更高，窄视口溢出 | `CalendarMonthView` 内已有 `SingleChildScrollView` 兜底，页面真滚动在 `LedgerPaper`；W2 必须实测三档密度**零 RenderFlex 溢出**，并确认 760 宽窄窗下页面可滚动到月末 |
| 2 | **测试默认语言是中文**（`l10n_harness.dart` 的 `l10nScope` / `l10nWrap` / `pumpL10n` 默认 `AppLanguage.zh`）⇒ 既有日历测试默认就会长出农历带 | W2 必须逐个更新受影响的既有断言（`b94` / `b96` / `calendar_month_view_test` / `task61_*`）；**只改断言值与算式，不改语义、不放宽阈值** |
| 3 | 节日行字号从 9/10/11 抬到 11/12/13 ⇒ 长节日串更容易被省略号截断 | `maxLines: 1` + `ellipsis` 已有 ⇒ 不溢出；B94 的「紧凑档塞满长文案也不 overflow」断言必须继续绿 |
| 4 | 农历表只有 1900–2100 ⇒ 翻到更早/更晚年份会抛 `ArgumentError` | D9：core_data 的标签函数对越界返回**空串**（不抛），控件留空槽；W1 必须有越界用例 |
| 5 | 门禁 `OUT_OF_SET` 因新测试文件判红（坑 254） | 控制器在两棒收工后**精确登记** `$patterns`，再复跑整轮 |
| 6 | `solarToLunar` 越界抛异常 ⇒ 若直接调会崩掉整个网格 | 标签函数内部先判范围再换算（不靠 catch 兜底），W1 用例锁住「越界返回空串」 |
| 7 | 同 workspace 两个 worker 抢测试缓存（坑 270 / 256） | **严格串行**派工（W1 → W2），控制器亲跑门禁与构建同样串行 |
| 8 | 颜色分层写进 widget 里写死像素 / hex | 只许新增**密度令牌**（`density_profile.dart`）+ `theme_tokens.dart` 既有色；§7.1：不新造 hex、不引入新色相 |

---

## 8. 进度台账（**只有控制器能打勾**，R6）

- [x] W1 派工书落盘并派工
- [x] W1 收工：农历标签口径（core_data）+ 单测（**控制器盘上复核**）
- [x] W2 派工书落盘并派工
- [x] W2 收工：日历格农历行 + 四类文本分层 + 跨格垂直对齐（**控制器盘上复核**）
- [x] 门禁白名单精确登记 → 全量门禁 PASS
- [x] 候选包重出（1.2.24，新候选目录）+ 静默装机 + 真机抓帧取证（中文态农历行 / 垂直对齐 / 分层 / 英文态不变）——**候选包与静默装机已完成**（`release\_candidate-1.2.24-b97\fluxlog-Setup-1.2.24.exe`，`PAYLOAD_MATCH=1`）；**真机像素抓帧按用户当轮决定跳过**（本机活动桌面非 Default ⇒ 抓屏不可用，坑 280），该项如实登记为未做
- [x] 收口：台账 §52 + `AGENTS.md` §5 新坑 + §7.21 + `docs\handoff-b97-20261215.md` + 本计划复选框
