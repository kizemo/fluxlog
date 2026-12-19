# B96 · W1 派工书：日历格去框（U1）+ 格高与垂直对齐（U2）

> 你是 **worker 子会话**，只实现本派工书写集内的内容。派工书是唯一实现契约（AGENTS.md §2 R8）。
> **模型口径（R8 偏离，已由控制器登记）**：本棒**不覆盖模型 = 继承控制器会话模型**，`effort=max`。
> 不要猜模型键、不要改模型、不要改仓库根任何配置文件。

---

## 0. 背景（你需要知道的最小上下文）

FluxLog（知行日志）是 Flutter 桌面应用，仓库根 `F:\soft\00selfmade\fluxlog`，桌面端在 `apps\desktop`。
日历页 `apps\desktop\lib\src\pages\calendar_page.dart` 里铺一个月份网格 `CalendarMonthView`
（`apps\desktop\lib\src\widgets\calendar_month_view.dart`），格子里画「日号 + 节日行 + 联系人纪念日行 + 赭石批注线 + 四段闭环脊线」。

用户当轮提了两条针对这个网格的需求：

- **U1**：翻到**历史月份**时，整月的观感与当前月不同 —— **每个日期都套着一圈黑框**，要求去掉。
- **U2**：要求**加高每个日期格**，并让**内容不同的日子垂直对齐**（有节日 / 没节日、有纪念日 / 没纪念日的日子，日号行、节日行、纪念日行要在整张月历里落在同一条基线上），当前上下错位。

---

## 1. 盘面事实（控制器已回读源码，逐条属实，不要重新怀疑）

1. `calendar_month_view.dart` 的 `_DayCell._border(ThemeTokens t)` 现在是三条分支：
   - 今天 ⇒ `Border.all(color: t.ink)`（整格墨环）；
   - `!cell.inMonth || 未来 || 有记录` ⇒ `null`（无框）；
   - **其余（未记录的过去日）⇒ `Border.all(color: t.hairStrong)`（一圈描边）**。
   历史月份里绝大多数日子「无记录」⇒ **每格一圈描边** ⇒ 用户说的「黑框」。当前月里只有少数日子无记录 ⇒ 两月观感不同。
2. 同一文件的 `_legend()` 画了三项图例：脊线示意、赭石批注线示意、**「未记录」描边示意**（key `calendar-legend-empty`，文案 `l10n.calendarStateUnrecorded`）。
3. `_DayCell.build()` 里的内容列是 `Column(mainAxisAlignment: MainAxisAlignment.center)`，两行副文本**按有无条件渲染**（`festivalLabels` 空 ⇒ 不渲染节日行；`contactLabels` 空 ⇒ 不渲染纪念日行）。
   ⇒ 内容多的日子整列更高 ⇒ 居中后**整列被顶偏** ⇒ 同一周里日号、节日、纪念日**互不对齐**（用户说的「上下错位」「节日、生日、纪念日也要垂直对齐」）。
4. 三档密度在 `apps\desktop\lib\src\theme\density_profile.dart`：
   `comfortable`: `calendarCellExtent: 68`, `calendarCellPadH: 2`, `calendarCellPadV: 3`, `calendarDaySize: 14`, `calendarSubRowExtent: 13`；
   中档: `76 / 3 / 3 / 15 / 15`；`spacious`: `84 / 4 / 4 / 16 / 17`。
   固定槽位要装「日号 + 两行副文本 + 批注线 + 脊线」。

---

## 2. 写集（**唯一**允许改动的路径；越界即违规）

- `apps\desktop\lib\src\widgets\calendar_month_view.dart`
- `apps\desktop\lib\src\theme\density_profile.dart`
- `apps\desktop\test\calendar_month_view_test.dart`
- `apps\desktop\test\b96_calendar_cell_test.dart`（**新建**）

**禁改**：`packages\**`、`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\providers.dart`、
`apps\desktop\lib\src\widgets\timeline\**`、`apps\desktop\pubspec.yaml`、
`apps\desktop\test\` 下**除上面两份**之外的任何文件（若发现别的测试文件因本改动必红，
**不要改它**，在报告里点名列出，交控制器裁决）。

---

## 3. 任务

### T1（U1）去掉「每格一圈框」

- `_DayCell._border()`：**删掉**「未记录的过去日 ⇒ `Border.all(color: t.hairStrong)`」这一分支。
- **今天墨环保留**（`Border.all(color: t.ink)`）—— 用户说的是「每个日期都有黑框」，今天那圈是日期语义，不是每格都框。
- 图例同步：`_legend()` 里**去掉「未记录描边」那一项**（图形示意 `calendar-legend-empty` + 文案 `l10n.calendarStateUnrecorded` 一起去掉）——
  格子不再画那圈描边，图例还留着就是撒谎。
  **l10n getter `calendarStateUnrecorded` 不许删**（`test\l10n_base_test.dart` 锁了三处计数 1004 / 1004 / 1088，删 getter 会打红）；
  停止使用即可。
- 既有测试 `apps\desktop\test\calendar_month_view_test.dart` 里断言了 `calendar-legend-empty`（约 907 行附近）与未记录描边的用例，
  **一并更新**（断言改成「未记录日不再有描边」）。

### T2（U2）加高 + 垂直对齐

在 `_DayCell` 里把内容列改成**固定槽位 + 顶对齐**：

1. `Column` 的 `mainAxisAlignment` 由 `center` 改为 **`start`**（顶对齐）⇒ 日号行在每格里落在同一个 y。
2. **两行副文本恒占定高槽位**：
   - 节日行：有节日 ⇒ 渲染 `_subLine(...)`；没节日 ⇒ 渲染一个**同高**的空槽（`SizedBox(height: density.calendarSubRowExtent)`），不占位就会把下面的东西顶上来。
   - 纪念日行：同上。
   - 两种情况都必须落在**同一行基线**（节日行恒在第 1 行、纪念日行恒在第 2 行）。
3. **格高加高**：在 `density_profile.dart` 的三档里各调高 `calendarCellExtent`，使固定槽位**装得下**：
   ```
   格高 ≥ calendarCellPadV*2 + 日号行高(≈calendarDaySize) + 2*calendarSubRowExtent
           + calendarStackGap + calendarGapLineHeight + calendarGapLineGap + 脊线高
   ```
   自己把 `AppTokens` 里那几个常量（`calendarStackGap` / `calendarGapLineHeight` / `calendarGapLineGap` / `calendarSpineHeight`）
   的实际值读出来算，**留 1–2 px 余量**，并在报告里写清算式与最终三档数值。
   **不许**通过缩小 `calendarSubRowExtent` / 日号字号 / 批注线高度来省高度；**不许**改别的 token。
4. `calendarCellExtent` 若在别处被引用，grep 确认影响面并在报告里说明（预期只有月历格用）。

### T3（U3 的副作用检查，不许改）

U3（详情窗时刻下拉）由 W2 做，**与本棒无交集**。但 `calendar_month_view.dart` 里的
`calendar-festival-row` / `calendar-contact-row` 两个 key 被 `apps\desktop\test\b94_calendar_festival_test.dart` 使用 ——
**那个文件不在你写集内，不许改**；如果它因你的改动变红，报告里点名。

### T4（零 l10n 变更）

**不许**新增 l10n getter、**不许**改 `apps\desktop\lib\src\l10n\` 下任何文件。
（需要新文案 ⇒ 不要加，报告里说明。）

---

## 4. 验收（你必须自证，控制器会复核）

1. **analyze**：在 `apps\desktop` 目录内跑
   `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ 必须**逐字** `No issues found!`。
   （若需镜像：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`）
2. **跑测试前**先把缓存挪走（否则 OS Error 183 挂死，AGENTS.md §2 R2）：
   `Move-Item apps\desktop\build\test_cache\build apps\desktop\build\test_cache\build_stale_<时间戳>`（**改名，不删**）。
   然后在 `apps\desktop` 内跑 `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact`。
   ⇒ 必须全绿，并**如实报出最终用例总数**（控制器要用它对齐门禁期望值）。
3. **鉴别力自证（R5）**：至少做一条**红样本** —— 例如把 `_border()` 的描边分支改回去 / 把顶对齐改回居中，
   然后跑你新写的 `b96_calendar_cell_test.dart`，确认它**判红**；然后恢复，**再跑一次确认全绿**。
   两次日志都落盘（`reports\b96-w1-red.txt` / `reports\b96-w1-green.txt`）。
4. **源码卫生**：`.dart` 文件 **LF 换行、无 BOM、无 `print(`、无 `[\x00-\x08]` 控制字符**。
5. **写报告**：`reports\b96-w1-report.md`（中文即可），内容 = 改了什么（逐条对 T1/T2）、三档格高的算式与数值、
   红样本 / 绿样本日志路径、最终用例总数、analyze 原话、以及**你发现但无权修改的越界项清单**。

---

## 5. 纪律（越界即回滚）

- 只改 §2 列出的文件；**不许** commit / push / 打 tag；**不许**改版本号。
- 不许改 `packages\**`、不许改 `l10n\`、不许改 `providers.dart`、不许改 `pubspec.yaml`。
- 不许用「搜索 X 得到 0 命中」当证据；结论要打在**运行时产物**上（真机帧由控制器做）。
- 拿不到证据就如实写「未做 + 遗留」，不许拿替代手段充数。
- 完成后**不要**碰 `AGENTS.md` / `docs\b81-ledger.md` / 计划文件的复选框（控制器独占，R6）。
