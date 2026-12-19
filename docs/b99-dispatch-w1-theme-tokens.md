# B99 W1 派工书 —— 日历视觉第二轮：间距放宽 + 今日描边/角标拆色

- 批次：B99（承接 B98；B98 三条需求已落地并收口，本轮是用户看完真机后的**再调一轮**）
- 棒次：W1（令牌棒）｜后续 W2（界面棒）由控制器另派
- 写集（**只有**下面三个文件，别的一个字节都不许动）：
  1. `apps/desktop/lib/src/theme/theme_tokens.dart`
  2. `apps/desktop/lib/src/theme/density_profile.dart`
  3. `apps/desktop/test/b98_theme_tokens_test.dart`
- 参考（**只读**）：`AGENTS.md`（§2 铁律、§7.1 色相约束）、`docs/b98-dispatch-w1-theme-tokens.md`、`docs/handoff-b98-20261216.md`、`docs/b81-ledger.md` §53

---

## 1. 本轮要解决什么

用户原话：「间距或配色再调」。控制器看真机帧后的判读（**这是派工依据，不是你的裁量范围**）：

1. **间距不够松**：B98 在星期标题行下加了呼吸间距，但舒适档只有 **10** 逻辑像素，视觉上星期行仍像贴着第一行日卡。本轮把舒适档加到 **14**，并整体上移一档。
2. **今日那圈描边仍是「深色边框」**：B98 让描边与「今」角标共用 `calendarTodayRing`（浅·墨 `#6A5F52`，对纸色 4.65:1）。角标是**字载体**（反白「今」要 ≥4.5:1），描边是**线**；两者共用一个值 ⇒ 要么描边太深（现状，难看），要么角标太浅（字读不清）。**本轮拆成两个语义**：
   - `calendarTodayRing` 语义收窄为 **今日格描边**（细而浅的轮廓，对纸色 ≈3.2–3.5:1）
   - 新增 `calendarTodayBadge` = **「今」角标底色**（较深，保证反白字 ≥4.5:1）

---

## 2. 精确改动清单

### 2.1 `density_profile.dart`

`calendarWeekHeaderGap` 三档 **8 / 10 / 12 → 10 / 14 / 18**（紧凑 / 舒适 / 宽松）。只改这三个数值，**其余密度令牌一个都不许动**（格高 76 / 84 / 92、日号字号、`calendarCellPad*` 等一律不动——新增间距不占格高预算）。

### 2.2 `theme_tokens.dart`

- `ThemeTokens` 构造新增 `required this.calendarTodayBadge,`（紧跟 `calendarTodayRing` 之后），并补 `copyWith` 支持 + 字段声明 + 文档注释（中文，风格照邻接令牌）。
- 六套 palette 各给 3 个新值。**参考起点**（同一色相派生，不新造色相；**必须按 §2.3 校验后微调**，最终值以你算出来并写进测试的为准）：

  | palette | `calendarCellFill`（**保持不变**） | `calendarTodayFill`（**保持不变**） | `calendarTodayRing`（描边，本轮改浅） | `calendarTodayBadge`（角标，新增） |
  |---|---|---|---|---|
  | 浅·墨 | `#F9F5F3` | `#F0EFE8` | `#8F8474` | `#786C5E` |
  | 浅·绿 | `#F6FAF2` | `#F1F2EB` | `#808A76` | `#6B7561` |
  | 浅·蓝 | `#F4F7FD` | `#EDF1F6` | `#7C8899` | `#68768A` |
  | 深·墨 | `#1D1917` | `#211D18` | `#7C7468` | `#A8A093`（沿用旧 ring 值） |
  | 深·绿 | `#181E14` | `#1C2216` | `#757C6E` | `#9EA494`（沿用旧 ring 值） |
  | 深·蓝 | `#17191D` | `#1A1D21` | `#737C87` | `#96A0AC`（沿用旧 ring 值） |

  - `calendarCellFill` / `calendarTodayFill` **一个值都不许动**：B98 已按用户「对比不强烈的对比色」定在锁内（格底对纸色 1.015:1、今日底 1.049:1），本轮不动。
  - 深色档：描边「柔化」= 比纸面**更靠近底色**（降对比），角标沿用原来那个亮值（深色档里亮块才是可读的那个）。
  - 浅色档：描边「柔化」= 比纸面**更靠近中性暖灰**，但仍要能在视觉上圈出今天这一格；角标沿用「接近旧 ring 但保证反白字」的深暖灰。
  - **赭石 / `accent` 绝对不许进日历格**（AGENTS §7.1）。`calendarTodayBadge` 是中性暖灰 / 绿灰 / 蓝灰，**不是赭石**。
  - `calendarTodayRing` 旧值（`#6A5F52` 等）**不许**直接搬给 `calendarTodayBadge` 的浅色档以外的地方；深色档 `calendarTodayBadge` 沿用旧 ring 值是**允许且期望**的（那时旧值恰好是「亮块=角标、灰线=描边」）。

### 2.3 必须成立的不变量（写进测试逐条断言）

浅 / 深两套各验一遍：

| # | 约束 | 阈值 |
|---|---|---|
| A | `calendarTodayRing` 对 `calendarTodayFill` | ≥ **3.0:1**（线要看得见） |
| B | `calendarTodayRing` 对 `calendarCellFill` | ≥ **3.0:1** |
| C | `calendarTodayRing` 对 `paper`（浅色档） | **≤ 3.6:1**（本轮新判据：描边不许再回到「深色边框」） |
| D | `calendarTodayBadge` 对 `paper` | ≥ **4.5:1**（角标反白字可读） |
| E | `calendarTodayBadge` ≠ `calendarTodayRing` | 两者必须是不同值 |
| F | `calendarTodayRing` ≠ `ink` 且 ≠ `ink2` | 描边不得再等于任何正文墨色 |
| G | `calendarCellFill` 对 `paper` | 仍在 **[1.01, 1.12]**（沿用 B98 判据，本轮不放松） |
| H | `ink` / `ink2` / `meta` / `faint` 落在 `calendarCellFill` 上 | 各 ≥ **4.5:1**（沿用） |
| I | `ink` 落在 `calendarTodayFill` 上 | ≥ **4.5:1**（沿用） |
| J | `calendarTodayFill` 与 `calendarCellFill` 对 `paper` 的对比度差 | ≥ **0.03**（沿用） |
| K | `calendarWeekHeaderGap` 三档 | **10 / 14 / 18** 且严格递增 |

**A / B / C / D 若用参考起点算不过，就在同一色相内微调 hex**（只允许在该 palette 自身色相内上下浮动），并在报告里给出「起点值 → 最终值 + 改动理由 + 四项对比度实测数」。

### 2.4 `b98_theme_tokens_test.dart`

- 六套 palette 的 hex 期望表更新为你的**最终值**（含新增的 `calendarTodayBadge` 一列）。
- 增补判据：K（间距三档）、C（描边对纸色 ≤3.6:1）、D（角标对纸色 ≥4.5:1）、E（描边 ≠ 角标）、F（描边 ≠ ink/ink2）。
- 沿用判据 A / B / G / H / I / J 的写法与命名风格（测试名以 `b98 ` 开头是既有约定；本轮新增的**沿用该前缀**，不要另起命名体系）。
- `copyWith` 判据里补 `calendarTodayBadge` 的独立 copy 与「不动其余字段」断言。

---

## 3. 纪律

- **R1 写集**：只许动写集表里那三个文件。`calendar_month_view.dart` 属 W2 写集，**你绝对不许碰**（哪怕只是注释）。
- **不删文件**（R4）。
- **R5 鉴别力**：交付前必须**两次独立变异判红**——把实现改坏（例如把某套 palette 的 `calendarTodayRing` 换成 `ink`）看判据真的红，再字节级还原（`Copy-Item -Force`）并复跑判据绿；两次变异要**各自独立**（第二次换另一个变量/另一套 palette）。把红/绿日志落盘到 `reports\b98\b99-red-w1.txt` 与 `reports\b98\b99-green-w1.txt`（**目录复用 `reports\b98\`，文件名加 `b99-` 前缀**，不要新开目录）。日志必须**逐行贴出**红/绿判据原文。
- **R9 对外可见文本一律英文**：本棒不新增任何用户可见文案；测试名、注释里的英文保持英文。
- **Dart 源**：LF 换行、无 BOM、**不许有 `print(`**。
- 令牌值只许落在 `theme_tokens.dart` / `density_profile.dart`；**不许在 widget 里写死 hex 或像素**（本棒不碰 widget，这条是提醒你别越界）。

## 4. 环境与命令形状

Flutter 镜像**必须在进程内设置**：

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact apps\desktop\test\b98_theme_tokens_test.dart
```

- analyze 必须**逐字** `No issues found!`。
- 跑测试前若报 OS Error 183，先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Rename-Item`，不删）。
- `dart test` / `flutter test` 同一 workspace **不得并发**。

## 5. 交付物（回报格式）

1. 三个写集文件的最终 **sha16 + 字节数**（控制器盘上回读复核）。
2. `git diff --numstat`（本棒三文件；**必须是纯新增/等值替换，不得出现删减既有逻辑**）。
3. 最终 6 套 palette 的 `calendarCellFill` / `calendarTodayFill` / `calendarTodayRing` / `calendarTodayBadge` hex **四列表** + 各自对 `paper` / `calendarTodayFill` / `calendarCellFill` 的对比度实测数。
4. `calendarWeekHeaderGap` 三档值。
5. analyze 原文末行（逐字）。
6. 判据文件全绿的原文末行（含用例数）。
7. 两次变异的**红**原文 + 还原后**绿**原文（落盘文件路径 + 关键行）。
8. 踩到的坑（新增的坑写清楚现象与绕法；已知坑别重试：`edit` 会把整文件换行改写成 LF —— 你若用 `edit` 改文件，**落盘前必须把换行恢复成 LF**（本项目 Dart 源是 LF）；若用 `Copy-Item` 还原，核对 sha16 回到原值）。

**不要 commit / push / tag / 发布**（R3：未获分发授权）。
