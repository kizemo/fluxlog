# B99 计划 —— 日历视觉第二轮（间距放宽 + 今日描边/角标拆色）

- 批次：B99｜日期：2026-12-16
- 上一批：B98（三条日历视觉需求已落地并收口，门禁 PASS，见 `docs/handoff-b98-20261216.md`、`docs/b81-ledger.md` §53）
- 计划文件：`docs/b99-plan.md`（本文件）｜派工：`docs/b99-dispatch-w1-theme-tokens.md`、`docs/b99-dispatch-w2-calendar-visual.md`

---

## 1. 背景与触发

用户看完 B98 的真机帧后回复：「间距或配色再调」。**本轮是观感再调，不是新需求。**

控制器看真机帧（B98 改后帧 `reports/b98/b98-01-calendar-zh.png`）后的判读：

| # | 现象 | 判读 |
|---|---|---|
| U1 | 星期标题行与第一行日卡之间虽然已有空档，但整行墨迹剖面只有 16 行（改前 6 行），视觉上星期行仍像贴着日卡 | 间距**不够松**，加到舒适档 14 |
| U2 | 今日格那圈描边与「今」角标共用 `calendarTodayRing`（浅·墨 `#6A5F52`，对纸色 4.65:1），整格仍读作「一个深色方框」 | 角标是**字载体**（反白「今」要 ≥4.5:1），描边是**线**；同色 ⇒ 描边必然偏深。**拆成两个语义** |
| U3 | 每日格底色（`calendarCellFill` 对纸色 1.015:1）已经是「对比不强烈」 | **不动**（用户当轮原话正是要这个，B98 已达标） |

## 2. 目标与验收口径（量化）

| # | 目标 | 口径 |
|---|---|---|
| G1 | 星期标题行 ↔ 日卡间距再松 | `calendarWeekHeaderGap` 三档 **8/10/12 → 10/14/18**（紧凑/舒适/宽松）；真机整行墨迹剖面 `PROFILE_GAP` 比 B98 再多约 4 行 |
| G2 | 今日描边与角标拆色 | `calendarTodayRing` 语义收窄为**描边**（对纸色 ≤ 3.6:1、≥ 3.0:1）；新增 `calendarTodayBadge` = **角标底色**（对纸色 ≥ 4.5:1）；两者必须不同值 |
| G3 | 既有不变量不破 | 格底对纸色 ∈ [1.01, 1.12]；四类墨色落格底 ≥ 4.5:1；`ink` 落今日底 ≥ 4.5:1；两底色对纸色对比度差 ≥ 0.03 |
| G4 | 结构不变量不破 | 格高（中文 89/99/109、英文 76/84/92）、四类文本字号墨色分层、l10n 文案、`packages/core_data` 农历口径一律不动；新增间距**不占格高预算** |

## 3. 写集表（R1 越界比对判据）

| 角色 | 文件 |
|---|---|
| 控制器（root） | `docs/b99-*`、`docs/handoff-b99-*.md`、`docs/b81-ledger.md`、`AGENTS.md`、`reports/b99/*`、`reports/task51-gate.ps1` |
| W1 worker | `apps/desktop/lib/src/theme/theme_tokens.dart`、`apps/desktop/lib/src/theme/density_profile.dart`、`apps/desktop/test/b98_theme_tokens_test.dart` |
| W2 worker | `apps/desktop/lib/src/widgets/calendar_month_view.dart`、`apps/desktop/test/b98_calendar_visual_test.dart` |

**控制器不得直接改 `apps/**` 与 `packages/**` 任何文件**（AGENTS.md §2 R1）。收口前越界比对判据 `VIOLATIONS=0` / `OUT_OF_SET=0`。

## 4. 批次编排（严格串行）

1. **W1 令牌棒**（worker）→ 2. **W2 界面棒**（worker）→ 3. **控制器亲跑权威门禁**（`-ExpectDesktopTests` 传 W2 实测全量用例数，精确等值）→ 4. 构建 + 静默装机（候选包进 `release\_candidate-1.2.24-b99\`，**不动** `release\` 顶层唯一包）→ 5. 真机抓帧（同一装置同一参数，对照 B98 帧）→ 6. 像素量测 → 7. 收口文档。

## 5. 取证路线

改前基线 = **B98 已装机的真机帧**（`reports/b98/b98-01-calendar-zh.png` / `b98-02-calendar-en.png`），改后 = B99 装机后的新帧，**同一装置 `reports\b99\b99-sample.ps1`、同一参数**量测。间距判据用整行墨迹剖面（`PROFILE`），不用逐列墨迹。

## 6. 边界（沿用 B98）

- **不抬版本**（1.2.24+22），**零对外分发**（R3：无 commit / push / tag / GitHub Release / 站内发布），`release\` 顶层唯一可分发包保持 `fluxlog-Setup-1.2.23.exe`（23,681,175 B，sha16 `4D46EE1C449C8C05`）。
- **观感项不得据契约或像素读数记 PASS**（AGENTS.md 硬口径）⇒ 本轮收口仍留「用户肉眼裁决」一项。
- 深浅两套 palette 若本轮仍只做令牌层改动，深色档仍无真机取帧（仅令牌层单测覆盖）——如实登记。

---

## 7. 计划复选框（**只有控制器能打**，R6）

### 8.1 W1 令牌棒
- [x] `calendarWeekHeaderGap` 三档 10/14/18，且严格递增
- [x] 新增 `calendarTodayBadge` 令牌（构造 / copyWith / 六套 palette / 中文注释）
- [x] 六套 palette 的 `calendarTodayRing` 调浅、`calendarTodayBadge` 定值
- [x] `calendarCellFill` / `calendarTodayFill` **值未动**
- [x] A–K 不变量全部成立（含新增 C/D/E/F/K）
- [x] `b98_theme_tokens_test.dart` 更新并全绿
- [x] 两次独立变异判红 + 字节级还原，sha16 回到原值
- [x] analyze 逐字 `No issues found!`

### 8.2 W2 界面棒
- [x] 「今」角标底色改用 `calendarTodayBadge`（文字色/圆角/内边距/Key 不动）
- [x] 今日格描边仍用 `calendarTodayRing`（1px，位置语义不动）
- [x] `_fillOf` 逻辑一行未改
- [x] `b98_calendar_visual_test.dart` 判据 2/3/4/6/7 语义保持，判据 8 改为 badge
- [x] 两次独立变异判红 + 字节级还原
- [x] analyze 逐字 `No issues found!`
- [x] 全量 desktop 测试用例数（控制器门禁的精确等值来源）—— **1969**

### 8.3 控制器门禁与取证
- [x] 权威门禁亲跑 PASS（`-ExpectDesktopTests` = W2 实测数）
- [x] 门禁白名单登记 `docs/b99-*` / `docs/handoff-b99-*.md` / `reports/b99/*`
- [x] B99 构建 `BUILD_EXIT=0`，`data\app.so` sha16 与 B98 不同
- [x] 静默装机 `INSTALL_EXIT=0` / `USERDATA_HASH_SAME=1` / `PAYLOAD_MATCH=1`
- [x] `release\` 顶层仍是唯一 1.2.23 包
- [x] 真机抓帧（zh / en 两态）
- [x] 像素量测：间距行数、描边色、角标色、格底对比度，与 B98 同参数对照
- [x] 对照裁图落盘并肉眼复核
- [x] 台账 §54 + `AGENTS.md` §7.23 + `docs/handoff-b99-*.md` 落盘（盘上回读复核）
- [x] 本文件 §8 复选框全部打勾
