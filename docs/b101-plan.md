# B101 计划 · 日历「格律」稿落地（用户选定 A 稿）

## 背景

B100 竖向留白批次已收口（`docs\handoff-b100-20261217.md`）：G1=18px / G2=17px / G3=8px / G4=107px，
DESKTOP_TESTS=1976，门禁 PASS，零分发。观感项仍待用户在 Default 桌面肉眼裁决。

B100 之后做了一轮 `/impeccable` 设计（未改任何 token、未改 apps/packages），
在 `design-demos\calendar-b101\` 产出三个方向，用户于本轮明确**选定 A「格律」**：

| 稿 | 文件 | 定位 | 代价 |
|---|---|---|---|
| **A 格律** | `01-ruled-ledger.html` | 结构型：竖栏线 + 周横线，月历成账页 | 改动最小，扫读最好 |
| B 月带 | `02-density-band.html` | 数据型：顶部 31 天带 + 四段闭环比例条 | 需新增闭环统计源 |
| C 挂历 | `03-printed-sheet.html` | 排版海报型：大月份号主视觉 | 横向对位最弱 |

## 本批目标（单一批次）

把 A 稿落进 Flutter：**月历成一张账页**。

1. 网格加 6 条竖栏线（列边界，贯穿整列）；
2. **未记录日也画浅灰四段脊线** —— 修掉「未记录日与空格视觉完全相同」这个真问题；
3. 抬头重排为「大月份号 + 四格统计」（已过 / 完全闭合 / 缺口 / 未记录）；
4. 底部图例补第三项「未记录 = 四段全灰」。

## 关键裁决

- **不新增数据源**：四个统计值取自既有 `CalendarMonthTally`
  （`elapsed` / `sealed` / `gaps` / `unrecorded`），`packages/core_data` 一行都不改。
- **零新增色相**：竖栏线 = `hairSoft`（已有）；未记录脊线 = `hair`（已有）；
  缺口数字 = `accent`（赭石，本就只承载缺口语义，见 TOKENS.md §1.5）。
- 今天标记沿用现行「柔环 + 今角标」，**不动**。
- 改 apps/packages 必须经 worker 子会话（R1）；本批零对外分发（R3）。

## 产出

- 实现：`apps/desktop/lib/src/widgets/calendar_month_view.dart` 等（详见派工书写集）
- 测试：`apps/desktop/test/b101_calendar_ruled_test.dart`
- 证据：`flutter analyze` 逐字输出 + `flutter test` 末行 + 真机帧 `reports\b101\`
- 收口：`docs\b81-ledger.md` 追加节 + `AGENTS.md` §7 状态快照 + `docs\handoff-b101-*.md`

## 未完成 / 风险

- 真机取帧取决于本机装置是否可用；不可用则如实记「未验证」，**不许拿 widget test 截图冒充真机证据**。
- 「界面好不好看」属观感项，须用户在 Default 桌面肉眼裁决，本批不自行记 PASS。
