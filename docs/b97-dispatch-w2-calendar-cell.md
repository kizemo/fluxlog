# B97 · W2 派工书：日历格农历行 + 四类文本字号/颜色分层 + 跨格垂直对齐

> 批次：**B97-W2**（2026-12-15）　上游计划：`docs\b97-plan.md`（§1 U1–U5、§4 D2–D10）
> 依赖：**W1 已收工**（`packages\core_data` 的 `lunarDayLabel` 已可用）。开工前先在盘上回读它的签名。
> **模型口径（R8）**：不覆盖模型（继承本会话模型）+ 显式 `effort=max`（B95 / B96 先例，控制器已登记）。

---

## 0. 你的写集（**只有这些路径可以改**，R1）

| 路径 | 动作 |
|---|---|
| `apps\desktop\lib\src\theme\density_profile.dart` | 改（**只许新增令牌**） |
| `apps\desktop\lib\src\widgets\calendar_month_view.dart` | 改 |
| `apps\desktop\test\b97_calendar_lunar_test.dart` | 新建 |
| `apps\desktop\test\b94_calendar_festival_test.dart` | 改（只许改断言值 / 算式） |
| `apps\desktop\test\b96_calendar_cell_test.dart` | 改（只许改断言值 / 算式） |
| `apps\desktop\test\calendar_month_view_test.dart` | 改（只许改断言值 / 算式） |
| `apps\desktop\test\task61_calendar_today_badge_test.dart` | 改（**仅当**它锁了格高 / 槽位几何） |

**写集之外出现任何改动 = 违规。** 不许改 `packages\**`（W1 的写集）、`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\pages\calendar_page.dart`、`apps\desktop\lib\src\providers.dart`、`apps\desktop\pubspec.yaml`、`docs\`、`reports\`、`AGENTS.md`。

> 其它日历相关测试文件（`calendar_page_test.dart` / `task61_l10n_calendar_test.dart` / `date_picker_sheet_test.dart` / `todo_pool_page_test.dart` / `b40_todo_pool_test.dart`）**只在它们因本棒改动而变红时**才可改（改断言，不改语义）——此时先在回报里说明是哪条断言、为什么红。

---

## 1. 用户当轮需求（逐字）

> 中文语言下，日历界面，在日期下面，显示农历日期，请参考其它万年历软件的界面，注意垂直对齐不同元素。使用不同的字体大小、文本颜色，区别日期、农历日期、节日、纪念日等，要求界面美观。

---

## 2. 视觉规格（**逐字执行**，控制器会按帧复核）

格内自上而下（中文态）：

```
┌─────────────┐
│      15     │  ① 日号行：calendarDaySize 14/15/16，t.ink（今天 w600）
│    初三     │  ② 农历行：calendarLunarTextSize 10/11/12，t.meta（补白格 t.faint）
│   端午节   │  ③ 节日行：calendarFestivalTextSize 11/12/13，t.ink2 + w600
│  张三·生日  │  ④ 纪念日行：calendarSubTextSize 9/10/11，t.faint
│  ─────      │  ⑤ 赭石批注线（缺口日才有；位置恒定）
│ ▮▮▯▯       │  ⑥ 四段脊线
└─────────────┘
```

- **四类文本的字号互不相同**：日号 > 节日 > 农历 > 纪念日（舒适档 16 > 13 > 12 > 11）。
- **四类文本的墨色互不相同**：日号 `ink` > 节日 `ink2` > 农历 `meta` > 纪念日 `faint`。
- **浅色档与深色档顺序一致**（四个 token 都是既有的，不许新造 hex、不许引入新色相）。
- **节日不用赭石**：`accent` / `accentInk` 按 §7.1 只承载「缺口 / 警示」语义，格内赭石已由缺口批注线承载 ⇒ 节日用 `t.ink2` + w600。
- 节日行与纪念日行**同一天可同时存在**，各自独立成行。

---

## 3. 实现口径（逐条）

### 3.1 密度令牌（`density_profile.dart`）

**只许新增**这三个字段（既有字段一个都不许改值）：

| 新令牌 | 紧凑 | 舒适 | 宽松 | 含义 |
|---|---|---|---|---|
| `calendarCellExtentWithLunar` | 89 | 99 | 109 | **中文态**格高（= 原格高 + 一个副文本行高 13/15/17） |
| `calendarLunarTextSize` | 10 | 11 | 12 | 农历行字号 |
| `calendarFestivalTextSize` | 11 | 12 | 13 | 节日行字号 |

- 既有 `calendarCellExtent`（76/84/92）**保持不变** = **英文态**格高。
- 既有 `calendarSubTextSize`（9/10/11）改为**只给纪念日行**用。
- 既有 `calendarSubRowExtent`（13/15/17）**同时**给农历行 / 节日行 / 纪念日行用（农历行复用同一行高，**不新增行高令牌**）。
- 新令牌必须在枚举构造里 `required` 传值 + 写中文 doc comment（照抄同文件既有注释口径，**尤其要把排版预算算式写进 `calendarCellExtent` 的注释**）。
- **不许**在 widget 里写死像素（§7.1）。

**排版预算（必须写进注释并与实现一致）**：

```text
英文态（无农历带）：2×padV + daySize + 2×subRow + 18
  紧凑 = 6 + 14 + 26 + 18 = 64 → 格高 76 ⇒ 余量 12
  舒适 = 6 + 15 + 30 + 18 = 69 → 格高 84 ⇒ 余量 15
  宽松 = 8 + 16 + 34 + 18 = 76 → 格高 92 ⇒ 余量 16
中文态（带农历带）：2×padV + daySize + 3×subRow + 18
  紧凑 = 6 + 14 + 39 + 18 = 77 → 格高 89 ⇒ 余量 12
  舒适 = 6 + 15 + 45 + 18 = 84 → 格高 99 ⇒ 余量 15
  宽松 = 8 + 16 + 51 + 18 = 93 → 格高 109 ⇒ 余量 16
```

（`18` = `calendarStackGap + calendarGapLineHeight + calendarGapLineGap + calendarSpineHeight`，与既有注释同一口径。）

### 3.2 农历带只在中文态

- 判定口径 = `l10n.language == AppLanguage.zh`（与 `pages\calendar_page.dart` 里 `includeLunar` 同一口径）。
- `CalendarMonthView.build()` 里：`mainAxisExtent: showLunar ? density.calendarCellExtentWithLunar : density.calendarCellExtent`。
- **英文态整格不带农历带**（格高也不涨）。

### 3.3 农历行的画法（沿用 B96 的「恒占定高槽位」手法）

- 位置：日号行**之下**、节日行**之上**。
- 高度：`SizedBox(height: density.calendarSubRowExtent, width: double.infinity)`，内容 `Center` + `Text`（`maxLines: 1` / `softWrap: false` / `overflow: ellipsis` / `height: 1`）。
- 字号：`density.calendarLunarTextSize`；颜色：本月格 `t.meta`，**补白格**（`!cell.inMonth`）`t.faint`。
- 文本来源：`lunarDayLabel(cell.date)`（W1 提供，`package:core_data/core_data.dart` 已导出；`calendar_month_view.dart` 第 1 行**已经** import 了 core_data）。
- **空标签（越界年份）留同高空槽**，不渲染文字。
- key：有文字的行挂 `ValueKey('calendar-lunar-row')`；**空槽不挂 key**（沿用 B96 的口径：key 的含义是「这一行有文字」）。

### 3.4 中文态的槽位结构（跨格垂直对齐的关键）

- 中文态**所有格（含补白格）**占同一组槽位：`农历行 → 节日槽 → 纪念日槽`（三行，顺序固定）。
  - 补白格：农历行**照常显示**（那是那一天的**真实农历**，用 `t.faint`）；节日槽 / 纪念日槽**留空**（不显示文字）。
  - **理由**：B96 规定补白格不显示节日 / 纪念日**文字**；本棒只要求它**占位**，否则首/末周的脊线会比中间的周高出一截 —— 用户明确要「垂直对齐不同元素」。
- 英文态**保持 B96 现状**：补白格不占副文本槽位（`!cell.inMonth` ⇒ 直接返回空列表），既有行为与既有断言一个都不许变。

### 3.5 不许做的事

- 不许改 `pages\calendar_page.dart`（节日 / 纪念日的过滤与拼接口径不动）。
- 不许动 `l10n\`（零新增 getter）。
- 不许改 `packages\**`（W1 的写集）。
- 不许把农历文本塞进节日行 / 纪念日行（必须是**独立的一行**）。
- 不许用赭石画节日文字。
- 不许放宽任何既有阈值（余量 ≥ 0、红线、精确计数都按原值）。

---

## 4. 验收判据（`apps\desktop\test\b97_calendar_lunar_test.dart`，**必须自证鉴别力**，R5）

| # | 判据 |
|---|---|
| 1 | **中文态有农历行**：格内出现 key `calendar-lunar-row`，文本 = `lunarDayLabel(该格日期)`（例如 2026-12 视图里 2026-12-15 ⇒ 「初一」类标签，须与 W1 的口径逐字一致 —— **测试里直接从 `core_data` 取期望值，不要手抄**） |
| 2 | **英文态没有农历行**：`l10nScope(..., language: AppLanguage.en)` 下 `find.byKey(ValueKey('calendar-lunar-row'))` **零命中**，且格子高度 = `density.calendarCellExtent`（76/84/92） |
| 3 | **中文态格高** = `density.calendarCellExtentWithLunar`（89/99/109），三档密度各验一次，且 `tester.takeException()` 为 null（**零 RenderFlex 溢出**） |
| 4 | **跨格垂直对齐**：在同一视图里，**有节日/无节日/有纪念日/无纪念日/补白格**这五类格的农历行顶边 y **逐字相等**（同一基线，容差 0.01）；节日行、纪念日行、脊线同理 |
| 5 | **四类文本分层**：日号 / 节日 / 农历 / 纪念日四行 Text 的 `style.fontSize` **两两不等**，且顺序 = 日号 > 节日 > 农历 > 纪念日；四行的 `style.color` **两两不等**，且顺序 = `ink` > `ink2` > `meta` > `faint`（**浅色与深色两套主题各验一次**） |
| 6 | **农历月首日显示月名**：挑一个农历月首日（含闰月最好），断言该格农历文本 = `lunarMonthName(...)` 的结果（从 core_data 取期望值） |
| 7 | **越界年份不崩**：把视图月份设到 1899 或 2101，断言网格正常渲染、无异常、农历槽位为空 |
| 8 | **红样本**：把农历行去掉（或把某个字号改成与节日相同），断言必须转红；恢复后必须转绿（过程写进回报） |

### 4.1 既有测试的更新口径

- **测试默认语言是中文**（`l10n_harness.dart` 的 `l10nScope` / `l10nWrap` / `pumpL10n` 默认 `AppLanguage.zh`）⇒ 既有日历测试默认就会长出农历带，下列断言必须按**中文态新口径**更新：
  - `b94_calendar_festival_test.dart`：三档格高 76/84/92 ⇒ 89/99/109（中文态）；`_staticSlack` 算式改成 `3×subRowExtent` + 中文态格高，**期望余量仍是 12 / 15 / 16**（余量判据不放宽）。
  - `b96_calendar_cell_test.dart`：格高断言、脊线偏移算式（`daySize + 2×subRowExtent + …` ⇒ `daySize + 3×subRowExtent + …`）。
  - `calendar_month_view_test.dart:734` 一带的格高断言。
  - `task61_calendar_today_badge_test.dart`：只在它锁格高 / 槽位时才改。
- **只许改断言值与算式**，不许改断言语义、不许删用例、不许放宽阈值。

---

## 5. 自跑命令（镜像必须进程内设置）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
Set-Location 'F:\soft\00selfmade\fluxlog\apps\desktop'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze                     # 期望逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact    # 基线 1932 + 本棒新增
```

- 跑全量前先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Move-Item`，**不许删**，R4），否则会 OS Error 183 挂死。
- **不要**跑 `packages\**` 的 `dart test`（W1 已收工，控制器统一复核）。
- 报告里必须给出**实测用例数**（控制器要把它填进门禁期望值）。
- 桌面端测试有已知 flake（`Failed to load` / `did not complete`，B58/B59 口径）⇒ 如实报告重试次数，不要隐瞒。

---

## 6. 回报格式（照此写，控制器会盘上复核）

1. 改了什么（文件 + 新令牌逐字 + 渲染结构逐字）。
2. `flutter analyze` 输出末行（逐字）。
3. `flutter test --reporter compact` 的**实测用例数**与结果（含重试次数）。
4. **红样本**证据：改坏 → 判据转红的输出片段；恢复 → 转绿。
5. 既有测试更新清单：文件 → 改了哪条断言 → 改前值 / 改后值。
6. 写集边界自查：`git status --short -uall` 里 `apps\desktop` 下的改动是否**只有**写集表里的路径。
7. 越界或不确定的地方（**如实说**，不许粉饰）；特别是「中文态补白格显示农历」这条是否与你的实现一致。
