# B98 · W2 派工书：日历界面三处视觉修复（标题周呼吸 / 今日柔化 / 日卡低对比底色）

> 批次 **B98** · 角色 **W2（界面棒）** · 上游：`docs\b98-plan.md` §4 D1–D9、W1 派工书 `docs\b98-dispatch-w1-theme-tokens.md`
> **你是 worker 子会话。你只拥有本派工书写集里的路径，一个字节都不许越界。**

---

## 0. 你的任务（一句话）

在 `calendar_month_view.dart` 里落三条用户当轮需求：**①星期标题行与日卡网格之间加呼吸间距；②今日标记从「纯黑墨环 + 纯黑 badge」柔化成「柔环 + 今日底」；③每个本月日卡铺一层对比不强烈的中性底色。**

---

## 1. 写集（唯一允许改动的路径）

| 路径 | 允许做什么 |
|---|---|
| `apps\desktop\lib\src\widgets\calendar_month_view.dart` | 三处视觉改动（见 §3） |
| `apps\desktop\test\b98_calendar_visual_test.dart` | 新建：视觉判据 |
| `apps\desktop\test\b94_calendar_festival_test.dart`、`b96_calendar_cell_test.dart`、`b97_calendar_lunar_test.dart`、`calendar_month_view_test.dart`、`task61_calendar_today_badge_test.dart` | **仅当**断言因新视觉过期时改断言值（禁改语义、禁放宽阈值） |
| `reports\b98\b98-red-w2.txt`、`reports\b98\b98-green-w2.txt`、`reports\b98\b98-restore-verify.txt` | 鉴别力自证日志 |

**禁止改动（碰了就是越界）**：`apps\desktop\lib\src\theme\theme_tokens.dart`、`apps\desktop\lib\src\theme\density_profile.dart`（**W1 的写集**）、`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\pages\**`、`apps\desktop\lib\src\providers.dart`、任何 `packages\**`、`docs\**`、`AGENTS.md`、任何 `*.ps1`。

> ⚠️ 若你发现 W1 的令牌缺失或命名与派工书不符 ⇒ **停下来回报控制器**，不要自己加令牌、不要改 theme 文件。

---

## 2. 动手前必须先读

1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 / §5 / §7.1。
2. `apps\desktop\lib\src\widgets\calendar_month_view.dart` 全文（重点：`build()` 的星期标题 `Row` 与 `GridView.count`、`_DayCell._border`、`_DayCell.build()` 的 `BoxDecoration`、`_numberLine()` 的「今」badge）。
3. `apps\desktop\lib\src\theme\theme_tokens.dart`（令牌名与色值）+ `density_profile.dart`（密度令牌）。
4. `apps\desktop\test\b97_calendar_lunar_test.dart`（既有判据写法样板：42 格逐格断言、基线容差 0.01、浅/深两套主题）。
5. `docs\b98-plan.md` §4 决策表（D1–D9）。

---

## 3. 三处改动（以现码为准，行号会变）

### 改动 ① · 星期标题行 ↔ 网格间距（D1 / D2）

- 在星期标题 `Row`（`l10n.calendarWeekdaysShort` 那个）与 `GridView.count` 之间插入
  `SizedBox(height: density.calendarWeekHeaderGap)`。
- **间距必须是唯一手段**；可选再加一条 1px 分隔线（只能用 `theme_tokens.dart` 里**已经存在**的 hair / line 类令牌；找不到合适令牌就**跳过分隔线**，并在回报里说明）。
- 不许把星期行做成带底色的横幅（标尺不是容器）。

### 改动 ② · 今日标记柔化（D3 / D4 / D9）

| 位置 | 现状 | 改成 |
|---|---|---|
| `_DayCell._border(t)` | `Border.all(color: t.ink)` | `Border.all(color: t.calendarTodayRing)` |
| `_DayCell.build()` 的 `BoxDecoration.color` | `_marksVisible ? _washOf(t) : null` | 今日格 `t.calendarTodayFill`（**优先于** wash）；本月非今日 `t.calendarCellFill`；补白格 `null` |
| `_numberLine()` 的「今」/「Today」badge 底色 | `t.ink` | `t.calendarTodayRing`（反白字色不变） |

- 今日日号颜色/字重（`t.ink` + w600）**保持不变** —— 今日仍然是一眼可辨的那一格。
- 今天 + 已闭合的格：底色走 `calendarTodayFill`，闭合信息仍由**脊线 / 赭石批注线**承载（不要把 wash 和 today 底色叠在一起打架）。

### 改动 ③ · 日卡低对比底色（D5 / D6）

- 本月格（不论有无记录）都有底色：**有记录** ⇒ `calendarWash1..4`（闭合档位编码**必须保留**）；**无记录** ⇒ `calendarCellFill`。
- **补白格**（`!cell.inMonth`）保持 `null`（纸色）—— 保留「不属于本月」的弱化语义。
- 未来日 / 无记录日的日号仍是 `t.faint`，**不许**为了好看就把它加深或改语义。

### 3.1 明确不许动的东西

- 格高令牌（中文态 89/99/109、英文态 76/84/92）与 `mainAxisExtent` 的切换逻辑。
- `_subLines` / `_lunarRow` / `_emptySubRow` 的**恒占槽位**结构（竖向对齐靠它）。
- 农历 / 节日 / 纪念日 / 日号 四类文本的字号与墨色分层（B97 成果）。
- l10n 文案、`packages\core_data` 的农历标签口径。
- `Semantics` 标签、`calendar-today-marker` / `calendar-cell-today` / `calendar-festival-row` / `calendar-contact-row` 等既有 key 的语义与挂载位置。

---

## 4. 铁律（违反即回滚）

- **不许在 widget 里写死 hex / 像素**：颜色只许用令牌；尺寸只许用密度令牌 / `AppTokens`。
- **不许改既有断言的语义与阈值**，只许改被新视觉作废的**断言值 / 算式**；判红规则、容差、数量一律不动。
- **不许 commit / push / tag**（R3 未授权）。
- **Dart 源规范**：LF、无 BOM、无 `print(`。
- 零 RenderFlex 溢出（浅/深两套主题 × 三档密度）。

---

## 5. 新增判据（`b98_calendar_visual_test.dart`，建议 9–12 例）

| # | 判据 |
|---|---|
| 1 | 星期标题行底边与第一行日卡顶边之间的垂直间距 **≥ 8px**（三档密度各一次） |
| 2 | 今日格描边色 == `tokens.calendarTodayRing`，且 **≠** `tokens.ink`（浅色 + 深色各一次） |
| 3 | 今日格底色 == `tokens.calendarTodayFill` |
| 4 | 本月**无记录**格底色 == `tokens.calendarCellFill`；**补白格**底色 == `null` |
| 5 | 本月**有记录**格底色仍 ∈ {`calendarWash1..4`}（闭合档位编码未被新底色吞掉） |
| 6 | `calendarTodayRing` 对 `calendarTodayFill` 对比度 ≥ **3:1**（浅/深两套） |
| 7 | `calendarCellFill` 对 `paper` 对比度 ∈ **[1.01, 1.12]**；`ink`/`ink2`/`meta`/`faint` 落在 `calendarCellFill` 上 **≥ 4.5:1**（浅/深两套） |
| 8 | 「今」badge 底色 == `tokens.calendarTodayRing` |
| 9 | 零 RenderFlex 溢出 + 中文态格高 89/99/109、英文态 76/84/92（三档密度 × 两语言） |
| 10 | 竖向对齐不回归：42 格农历行同一基线（复用 b97 判据 4 的写法与 0.01 容差） |

> 对比度计算口径照抄既有测试里的写法（既有 `theme_tokens_test.dart` / `b97_calendar_lunar_test.dart` 里已有对比度函数，别自己另造一套口径）。

---

## 6. 自验（交付前必须全绿）

```powershell
$ErrorActionPreference = 'Stop'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
Set-Location 'F:\soft\00selfmade\fluxlog\apps\desktop'
# 跑全量前把测试缓存改名挪走（否则 OS Error 183 永久挂死，AGENTS §2 R2）
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
& 'F:\soft\flutter\flutter\bin\flutter.bat' test test\b98_calendar_visual_test.dart --reporter compact
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact
```

- `analyze` 逐字 `No issues found!`。
- 新判据全绿；**desktop 全量**不得回退（既有失败按既有问题报，不许放宽判据掩盖）。
- 回报里给出 desktop 全量用例数（旧基线 1940 → 新值）。

---

## 7. 鉴别力自证（R5，必须做）

- **红样本**：把 `_border` 的颜色改回 `t.ink`（或去掉 `calendarCellFill` 的铺底）⇒ 新判据**必须红**。
- **绿样本**：还原后重跑 ⇒ 全绿。
- **还原校验**：用 `Copy-Item -Force` 字节级回写还原 + 记录还原前后 sha256（`Get-FileHash` 前 16 位）。
- 日志：`reports\b98\b98-red-w2.txt`、`reports\b98\b98-green-w2.txt`、`reports\b98\b98-restore-verify.txt`。
- **测试文件全程不许改** ⇒ 才是真红。

---

## 8. 回报格式（简短，别贴长输出）

1. 三处改动的落点（函数名 + 改前 / 改后）。
2. 新判据清单与用例数；desktop 全量用例数（旧 → 新）。
3. `analyze` 逐字输出。
4. 红 / 绿 / 还原三份日志的**绝对路径**与 sha16。
5. 改过的既有断言逐条列出（原值 → 新值 + 理由）。
6. 越界自检：声明「除写集外零改动」。
