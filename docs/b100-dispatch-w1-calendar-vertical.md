# B100 W1 派工书 · 日历竖向留白（2026-12-17）

> 你是本仓的 **worker 实现棒**。本派工书是唯一任务契约；控制器（root session）**不得**改 `apps\**` / `packages\**`（AGENTS.md §2 R1），实现只能由你完成（R8 派工契约）。
> 动手前先完整读：`F:\soft\00selfmade\fluxlog\AGENTS.md`（§2 铁律 R1–R9、§5 坑区、§7.1 / §7.23）、`F:\soft\00selfmade\fluxlog\docs\b100-plan.md`（本棒的计划正文）。

## 1. 背景与用户当轮原话

B98 / B99 两轮已落地日历视觉（标题周呼吸间距、今日描边与「今」角标拆成两个语义令牌、格底低对比）。B99 收口后用户回复 **「还要再调令牌」**，并在问卷里逐字说：

> **「周和下面的横线举例过近；日期和容器顶部举例过近，行间距过小」**
> 间距：**「再松到 16」**

用户**没有**再提配色 ⇒ **本轮颜色令牌一行不动**。

## 2. 控制器已坐实的真因（不要重新猜）

| # | 用户原话 | 真因（源码） |
|---|---|---|
| U1 | 周 ↔ 下面的横线距离过近 | `calendar_month_view.dart` L148-154：`Container(height: calendarWeekHeaderGap, decoration: BoxDecoration(border: Border(top: hairSoft)))` —— **横线是间距容器的上边框**，紧贴周标题行，实测间距 ≈0-1px |
| U2 | 日期 ↔ 容器顶部距离过近 | 格内 `Container` 的 `vertical: density.calendarCellPadV` 舒适档 = **3** ⇒ 日号距格顶 ≈4px |
| U3 | 行间距过小 | 网格行距 = `mainAxisExtent`（中文 99 / 英文 84），格内余量仅 **12 / 15 / 16**（`b94_calendar_festival_test.dart` 有精确断言） |

## 3. 你的写集（**只有**这几个文件可以改）

```
apps\desktop\lib\src\theme\density_profile.dart
apps\desktop\lib\src\widgets\calendar_month_view.dart
apps\desktop\test\**            （只许改因本轮取值变化而必须对齐的判据文件）
```

**不许**改：`packages\**`、`apps\desktop\lib\src\theme\theme_tokens.dart`、`apps\desktop/lib/**` 的其它文件、`docs\**`、`reports\**`、`AGENTS.md`、`release\**`。
**不许** commit / push / tag / 发布（R3：本批未获分发授权）。

## 4. 要做的四件事（数值是契约，不是建议）

### 4.1 密度令牌（`density_profile.dart`）

| 令牌 | 紧凑 | 舒适 | 宽松 | 说明 |
|---|---|---|---|---|
| `calendarWeekHeaderGap` | 10 → **12** | 14 → **16** | 18 → **20** | 周标题 ↔ 细线 的留白（用户当轮选定舒适 16） |
| `calendarWeekHeaderLineGap`（**新增**） | **6** | **8** | **10** | 细线 ↔ 网格 的留白 |
| `calendarCellPadV` | 2 → **5** | 3 → **6** | 4 → **7** | 日号离格顶 |
| `calendarCellExtent`（英文态格高） | 76 → **84** | 84 → **92** | 92 → **100** | +8 |
| `calendarCellExtentWithLunar`（中文态格高） | 89 → **97** | 99 → **107** | 109 → **117** | +8 |

新增令牌要求：构造参数 + 三档取值 + **中文注释**说明语义；密度档必须**严格递增**；若 `DensityProfile` 另有 `copyWith` / 序列化 / 派生构造函数之类，一并补齐（先读文件确认）。

### 4.2 细线位置（`calendar_month_view.dart`，本轮唯一的结构改动）

把现在的「一个带 `Border(top:)` 的间距容器」拆成三段，顺序固定：

1. `SizedBox(height: density.calendarWeekHeaderGap)` —— 周标题 ↔ 细线
2. 1px 细线 —— **仍是 `t.hairSoft`、仍是 1px、仍不做底色横幅**
3. `SizedBox(height: density.calendarWeekHeaderLineGap)` —— 细线 ↔ 网格

硬约束：
- 细线**不得**再画成「间距容器的上边框」；
- 细线**不得**改成 `Divider` 等新组件风格（保持既有 `Container` + `BoxDecoration` + `Border` 语言）；
- 细线颜色**仍取 `t.hairSoft`**，不得写死 hex；
- 网格 `mainAxisExtent`、`GridView.count` 的 key / crossAxisCount / shrinkWrap / physics **一行不改**；
- 格内结构（`_numberLine` / `_subLines` / 批注线 / 脊线的顺序与槽位）**一行不改**。

### 4.3 判据对齐（`apps\desktop\test\**`）

以下既有断言会因本轮取值变化而失效，**必须同步到新基线（只许对齐实测基线，不许放宽阈值）**：

- `b96_calendar_cell_test.dart`：`calendarCellExtent` 76/84/92、`calendarCellExtentWithLunar` 89/99/109 的精确等值断言；
- `b94_calendar_festival_test.dart`：**格内余量 12 / 15 / 16** 的精确断言 → 新基线 **14 / 17 / 18**（只增不减；**不许**改成 `greaterThanOrEqualTo` 之类的放宽写法）；
- `b97_calendar_lunar_test.dart`：格高与格内偏移算式（偏移算式随 `padV` 变，几何关系不变）；
- `b98_theme_tokens_test.dart` / `b98_calendar_visual_test.dart`：密度档与星期行间距的断言；
- `calendar_month_view_test.dart`：若含格高 / 间距 / 细线相关断言，同样对齐。

**必须新增**的判据（写在 `b98_calendar_visual_test.dart` 或新文件 `b100_calendar_vertical_test.dart`）：

1. 三档密度下 `calendarWeekHeaderGap` = 12/16/20、`calendarWeekHeaderLineGap` = 6/8/10、`calendarCellPadV` = 5/6/7、`calendarCellExtent` = 84/92/100、`calendarCellExtentWithLunar` = 97/107/117，且**严格递增**；
2. **细线位置**：周标题文字带底边 ↔ 细线上边 **≥ 10px**；细线下边 ↔ 第一行格顶 **≥ 10px**；细线**只有一条**、颜色 = `t.hairSoft`、宽 1px；
3. **日号 ↔ 格顶** ≥ 5px；
4. **行间距**：相邻两周同一列的日号行起点之差 = 对应档格高（99→107 / 84→92 的新基线）；
5. 三档 × 中英文两态 **零 RenderFlex 溢出**；
6. **颜色不变式**：`calendarTodayRing` / `calendarTodayBadge` / `calendarCellFill` / `calendarTodayFill` 六套 palette 的值与 B99 **逐字相同**（防误改）。

### 4.4 自证（R5 证据纪律）

- **两次独立变异判红**：只改实现、不碰判据文件 ⇒ 判据必须红；然后**字节级还原**（还原后 sha16 回到原值）并复跑全绿。两次变异各挑一个不同的判据（例如：把细线改回「间距容器的上边框」；把 `calendarCellPadV` 改回 2/3/4）。
- 变异还原用 `Copy-Item -Force` 单独成一条命令，**不要**和 `Set-Location` 混在同一条（本地硬安全策略会拦）。
- 日志落盘到 `F:\soft\00selfmade\fluxlog\reports\b100\`（新建目录），文件名自取但要能区分 red / green。

## 5. 必跑验证（形状照 B99）

```powershell
# 包根是 apps\desktop ⇒ 切目录后用包根相对路径
Set-Location 'F:\soft\00selfmade\fluxlog\apps\desktop'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze            # 期望逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact test\b96_calendar_cell_test.dart test\b94_calendar_festival_test.dart test\b97_calendar_lunar_test.dart test\b98_theme_tokens_test.dart test\b98_calendar_visual_test.dart test\calendar_month_view_test.dart
```

- 跑全量前先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Rename-Item`，**不许删**），否则 OS Error 183 挂死。
- `flutter test` / `dart test` **同一 workspace 不得并发**。
- compact reporter 的失败块行尾有长空格 ⇒ 用 `Contains('[E]')` 统计；输出带 ANSI 转义 ⇒ 落 ASCII 日志前剥离。
- 全量 desktop（`flutter test` 不带路径）跑一次，把**末行用例数**报给控制器 —— 控制器要用它作门禁的精确等值。
- `.dart` 源：**LF、无 BOM、无 `print(`**。

## 6. 交回什么（报告格式）

1. **改动清单**：每个文件的最终字节数 + sha16（前 16 位十六进制，大写）、改了什么、为什么；
2. **新增令牌**的完整定义（构造 / 三档取值 / 注释）；
3. **判据清单**：新增与对齐的判据编号 + 各自判红证明（变异哪一处 ⇒ 哪几条红）；
4. **实测数字**：`flutter analyze` 末行（逐字）、日历 6 文件用例数与末行、全量 desktop 末行用例数；
5. **证据路径**：`reports\b100\` 下所有落盘物的绝对路径与字节数；
6. **未做 / 未验证**：如实写（例如「深色三套 palette 未取真机帧」「本轮未装机」）；
7. **本棒新踩的坑**（症状 → 真因 → 正确做法，一行一条）。

## 7. 边界

- **观感项（界面美观）不归你判**：你的判据只管几何（间距数值、线位置、零溢出），**不得**在报告里写「美观 / 不好看已达标」。
- 不要顺手改配色、不要顺手改格内结构、不要顺手改 l10n / 农历口径 / 角标描边语义。
- 不要删文件（R4）；要挪走用 `Move-Item` / `Rename-Item`。
- 不要对外分发（R3）。
