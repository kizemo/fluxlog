# B101 派工 W1 · 日历「格律」稿落地（A 稿）

> 你是 **worker** 子会话。本派工书是本批实现规格的唯一真源。
> 控制器（root）不碰 `apps/**` 与 `packages/**`（AGENTS.md §2 R1），**实现由你做**。

## 0. 必读（先读，再写代码）

| 用途 | 路径 |
|---|---|
| **A 稿视觉规格（唯一依据，必看）** | `F:\soft\00selfmade\fluxlog\design-demos\calendar-b101\01-ruled-ledger.html` |
| **A 稿渲染图（必看，对照着实现）** | `F:\soft\00selfmade\fluxlog\design-demos\calendar-b101\shots\01-ruled-ledger.png` |
| 视觉口径真源（**§1–§7 只读，不许改**） | `F:\soft\00selfmade\fluxlog\design-demos\TOKENS.md` |
| 现行月历实现 | `apps\desktop\lib\src\widgets\calendar_month_view.dart` |
| 密度令牌 | `apps\desktop\lib\src\theme\density_profile.dart` |
| 主题令牌 | `apps\desktop\lib\src\theme\theme_tokens.dart` |
| 文案 | `apps\desktop\lib\src\l10n\app_localizations.dart` + `l10n_keys.dart` |
| 批次计划 | `docs\b101-plan.md` |
| 铁律 | `AGENTS.md` §2（R1 写集 / R3 分发 / R6 复选框 / 证据纪律）、§3 验证装置、§5 坑 |

> `design-demos\` 已被 gitignore，设计稿不进版本库；**不许**为了交差把它拷到 `apps\` 或 `packages\` 下。

## 1. 写集（你能碰的文件）

**可改：**
- `apps\desktop\lib\src\widgets\calendar_month_view.dart`（主战场）
- `apps\desktop\lib\src\theme\density_profile.dart`（仅在确实需要时增补密度令牌）
- `apps\desktop\lib\src\theme\theme_tokens.dart`（仅在确实需要时增补 token；**既有色值一律不动**）
- `apps\desktop\lib\src\l10n\app_localizations.dart`、`l10n_keys.dart`（新增文案 getter）
- `apps\desktop\test\b101_calendar_ruled_test.dart`（新建）

**不可改（碰到就停下来写进报告，不要自己扩写集）：**
- `packages\**` —— **一行都不许改**（`core_data` 的口径不变）
- `design-demos\TOKENS.md` §1–§7（只许改 §8）
- `apps\desktop\lib\src\widgets\calendar_page.dart` 及其它 apps 文件
- 既有测试文件（**不许删既有断言、不许弱化既有测试**）

**绝对禁止：** git commit / push / tag / 改版本号 / 打包发布 / 任何对外分发（R3）。

## 2. 要实现的六件事

### 2.1 竖栏线（新增，最高优先）

- 月历网格加 **6 条竖栏线**分隔 7 列，**贯穿整列**（从上到下），1px。
- 颜色：`t.hairSoft`（**已有 token，零新增**）。不要用 `hair`（太重）、不要用 `hairStrong`（是黑框味）。
- **实现建议（照做，别自作主张）**：不要往 `_DayCell` 里塞 `Border(right:)` —— 那样竖线会内缩 `calendarCellPadH`，
  不是列边界，和设计稿不符。把 `GridView.count` 包进 `Stack`，用 `Positioned.fill` + `CustomPaint`
  在**列边界**画 6 条竖线（x = i/7 × width，i = 1..6，y 从 0 到网格底）。
- **补白格区域（!inMonth）区域也要有竖线** —— 竖线贯穿整列，不因补白断开。
- 竖线**不得改变网格的尺寸计算**：`mainAxisExtent` 不变，格高仍走 `calendarCellExtentWithLunar`（107/92/100）。
- 竖线容器要挂一个稳定 key（例如 `ValueKey('calendar-column-rules')`），测试要能定位。

### 2.2 状态基线：未记录日也画浅灰四段脊线

**这是本批要修的真问题**：现版 `_DayCell.showSpine = _marksVisible`
（本月 + 非未来 + 有记录）⇒ **未记录日与空格在视觉上完全相同**，用户看不出「哪天真的没记」。

改法：

| 格类型 | 脊线 | 赭石缺口线 |
|---|---|---|
| 本月 + 有记录 + 全闭 | 四段**全 `ink`** | 不画 |
| 本月 + 有记录 + 没闭满 | 已闭段 `ink`，未闭段 `hair` | **画**（`accent`） |
| 本月 + **无记录**（已过但没记） | 四段**全 `hair`**（全空 = 什么都没记） | 不画 |
| 未来日 | **不画** | 不画 |
| 补白格（!inMonth） | **不画** | 不画 |

- 补白格与未来日的「不画」是现行语义，**不许改**。
- 每格槽位高度固定 ⇒ 脊线在整月落在同一水平线，「状态基线」自然对齐。
- **key 口径**：未记录日的脊线要能被测试定位。建议沿用 `calendar-spine` + `calendar-spine-$i`，
  未记录日额外挂 `calendar-spine-unrecorded`（名字自定，但测试与报告里要一致）。
- 图例里的「脊线四位」示意与格子里同一套尺寸（`AppTokens.calendarSpine*`）。

### 2.3 抬头重排：大月份号 + 四格统计

**现状**：抬头两行 —— `Text(l10n.calendarMonthLabel(month))`（titleLarge）
+ `_summaryLine`（一行小字「已过 N 天 · 完全闭合 N · 缺口 N · 未记录 N 天」）。

**改成两栏抬头**（对照设计稿 A 的左上 / 右上）：

- **左栏（月份主视觉）**：`2026` 小字 + **大月份号 `12`**（大号，`ink`）+ 一行副标题（月份名 / 干支 / `calendarMonthLabel` 的内容）。
  - 月份号从 `month` 字符串解析（文件里已有 `parseIsoDate` 可用）。
- **右栏（四格统计）**：每格 = 上方大数字 + 下方小标签，依次：**已过 / 完全闭合 / 缺口 / 未记录**。

**数字口径一律取既有 `CalendarMonthTally`**（同一个文件里已有，**勿另算、勿新增数据源**）：
`tally.elapsed` / `tally.sealed` / `tally.gaps` / `tally.unrecorded`。

**颜色裁决（本批新裁决，覆盖旧注释里「小结行数字不做强调色，颜色通道留给赭石批注线」的说法）：**

| 统计项 | 颜色 |
|---|---|
| 已过 | `t.ink` |
| 完全闭合 | `t.ink` |
| **缺口** | **`t.accent`（赭石）** |
| 未记录 | `t.faint` |

依据：`design-demos\TOKENS.md` §1.5 —— 赭石只承载「缺口 / 警示」语义，
这里承载的正是缺口，**不是新增色相**。
⇒ **必须同步改掉旧注释**里「颜色通道留给赭石批注线」的说法，
改成「缺口数字本身就是缺口语义，与格内赭石批注线同源」。

**key 兼容**：保留 `ValueKey('calendar-month-summary')`，把它挂到新抬头的统计区上
（不许让既有测试的 key 凭空消失）。

### 2.4 图例加第三项

- 底部图例（`_legend`）现在两项：脊线四位示意（`_spineDemo`，前两段填墨）+ 赭石批注线示意（`_accentLine`）。
- 改：加**第三项「未记录」示意** = 四段**全 `hair`** 的脊线（与格子里同一套尺寸）。
- 需要新 l10n getter（中英各一份），文案语义 = 「未记录」。

### 2.5 今天标记：不动

A 稿沿用现行「整格柔环 + 「今」角标」。这一处**一个字都不许改**：
`calendarTodayRing` / `calendarTodayBadge` / `ValueKey('calendar-today-marker')` / `ValueKey('calendar-today-badge')` 全保持。

### 2.6 零新增色相 / 既有 token 值不动

竖栏线 `hairSoft`；未记录脊线 `hair`；缺口数字 `accent`。
⇒ **本批很可能零新增 theme token**。
确需新增时：在 `theme_tokens.dart` 增补，报告里写明 hex 与对比度依据，且**必须过 `tools\gates\g4_contrast.ps1`**。

## 3. 文案（l10n）

- 在 `app_localizations.dart` + `l10n_keys.dart` 新增 getter，**中文 + 英文各一份**：
  1. 四个统计标签（已过 / 完全闭合 / 缺口 / 未记录）—— 现版是拼在 `calendarMonthSummary` 里的一句，拆成四个独立 getter；
  2. 图例「未记录」标签；
  3. 月份主视觉的月份名 / 副标题（若 `calendarMonthLabel` 不够用则新增）。
- **不许删既有 getter**（本项目惯例：旧 getter 保留不用，只是不再渲染）。
- 既有 `calendarMonthSummary` 若不再渲染，保留 getter 与 key 语义。

## 4. 测试（新建 `apps\desktop\test\b101_calendar_ruled_test.dart`）

判据要具体，**不许只断言「不抛异常」**。至少覆盖：

1. 竖栏线存在：`calendar-column-rules` 之类的 key 能定位，且是 **6 条**（断言数量或 painter 参数）。
2. 未记录日（本月、非未来、无记录）**有**四段脊线，且四段颜色**全是 `hair`**（直接比对 `ThemeTokens`）。
3. 已记录且全闭日：四段**全是 `ink`**，且**无** `calendar-gap-line`。
4. 已记录但没闭满：有 `calendar-gap-line`，未闭合段是 `hair`。
5. 未来日：**无**脊线。
6. 补白格（!inMonth）：**无**脊线。
7. 抬头四个数字 == `CalendarMonthTally` 的四个值（构造已知 `days` 列表，断言文本）。
8. 图例含「未记录」示意，且该示意四段**全灰**。
9. 英文态（有 `L10nScope` 英文）不崩、不溢出 —— 参照 `calendar_month_view_test.dart` 既有英文态用例写法。
10. 既有测试全绿不回归：
    `calendar_month_view_test.dart`、`b96_calendar_cell_test.dart`、`b97_calendar_lunar_test.dart`、
    `b98_calendar_visual_test.dart`、`b98_theme_tokens_test.dart`、`b100_calendar_vertical_test.dart`。

## 5. 门禁（必须亲跑，贴真实输出）

```powershell
# 前置：先挪走测试缓存，否则 OS Error 183 挂死
Move-Item 'apps\desktop\build\test_cache\build' 'apps\desktop\build\test_cache\build_stale_b101' -ErrorAction SilentlyContinue
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze                  # 期望逐字：No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact # 基线 1976 + 本批新增，全绿
```

- 基线 `DESKTOP_TESTS = 1976`（B100 收口值）。跑完全量必须 **≥ 1976 且 0 失败**。
- 装置 `tools\gates\g1-analyze.ps1` / `g2_unittest.ps1` 可用，但**以 `flutter` 直跑输出为准**，装置输出单独存档。

## 6. 真机取帧

- 参照 B100 的取帧做法（`docs\b100-plan.md`、`reports\b100\`）：日历页中文化后的真机整页帧。
- 本机装置可用时产出 `reports\b101\b101-01-calendar-ruled.png`（中文态日历页）。
- **装置不可用时明确写「未验证 —— 真机取帧未做」**，
  **不许拿 widget test 截图冒充真机证据**（AGENTS §2 证据纪律）。

## 7. 交回什么（报告按此结构，别省）

1. **改了哪些文件**：逐个列 + 改动要点。
2. `flutter analyze` **逐字**输出（期望 `No issues found!`）。
3. `flutter test --reporter compact` 的**末行**（含 `All tests passed!` 与用例总数），以及本批新增用例数。
4. 真机帧路径 + **是否真机（是/否）**。
5. **未做 / 未验证 / 已知风险**。
6. 需要控制器裁决的遗留项。

## 8. 禁止事项（再强调）

- 不许 commit / push / tag / 改版本号 / 打包发布（R3）。
- 不许改 `packages\**`。
- 不许改 `design-demos\TOKENS.md` §1–§7。
- 不许为了让测试通过而删既有断言或弱化既有测试。
- 不许把「界面好不好看」记成 PASS —— 观感项留给用户在 Default 桌面肉眼裁决。
