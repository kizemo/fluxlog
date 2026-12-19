# B99 W2 派工书 —— 日历界面第二轮：角标与描边拆色

- 批次：B99（承接 B98；用户看完真机后要求「间距或配色再调」）
- 棒次：W2（界面棒）｜W1（令牌棒）**已先行完成**，新令牌已落盘
- 写集（**只有**下面两个文件，别的一个字节都不许动）：
  1. `apps/desktop/lib/src/widgets/calendar_month_view.dart`
  2. `apps/desktop/test/b98_calendar_visual_test.dart`
- 参考（**只读**）：`AGENTS.md`（§2 铁律、§7.1 色相约束）、`docs/b98-dispatch-w2-calendar-visual.md`、`docs/handoff-b98-20261216.md`

---

## 1. 前提

W1 已把新令牌落盘（**以盘上实际值为准**，自己先读一遍 `apps/desktop/lib/src/theme/theme_tokens.dart` 确认）：

- `calendarTodayRing` 语义收窄为 **今日格描边**（本轮更浅更细的轮廓）
- `calendarTodayBadge`（**新增**）= **「今」角标底色**（较深，保证反白字可读）
- `calendarCellFill` / `calendarTodayFill` **值未变**

## 2. 精确改动清单

### 2.1 `calendar_month_view.dart`

1. **「今」角标底色**：`t.calendarTodayRing` → **`t.calendarTodayBadge`**（唯一一处语义切换）。
   - 角标内文字色**保持反白 `paper` 不变**。
   - 角标的圆角、内边距、尺寸、`ValueKey('calendar-today-badge')` **一律不动**。
2. **今日格描边**：仍用 `t.calendarTodayRing`，环宽仍 1px，**位置与语义不动**。
3. **格底色逻辑**（`_fillOf`）：`calendarTodayFill` / `calendarWash1..4` / `calendarCellFill` / 补白格 `null` —— **一行都不许改**（B98 已定，D5/D9 口径不变）。
4. **星期标题行下方那道 1px `hairSoft` 细线**与呼吸间距容器：**结构不动**（间距值由 W1 的 `calendarWeekHeaderGap` 提供，本棒只是跟着新值变高）。
5. 同步更新该文件顶部与相关方法上的**中文注释**（说明描边与角标是两个语义、为何拆开），风格照既有注释。

### 2.2 `b98_calendar_visual_test.dart`

- **判据 8** 改为：角标底色 == `t.calendarTodayBadge`，且 **≠** `t.calendarTodayRing`。
- **判据 2** 保持：今日格描边 == `t.calendarTodayRing`（且 ≠ `ink`）。
- **判据 3 / 4 / 6 / 7** 保持原语义（今日底、普通卡底、补白格 `null`、对比度区间）。
- **判据 1**（间距）保持：断言值等于 `density.calendarWeekHeaderGap`（读令牌，不写死 10）。
- 若有判据引用了旧 ring 值做徽标比对，**一并改成新语义**。

## 3. 纪律

- **R1 写集**：只许动写集表里那两个文件。`theme_tokens.dart` / `density_profile.dart` / `b98_theme_tokens_test.dart` 属 W1 写集，**你绝对不许碰**。
- **不删文件**（R4）。
- **R5 鉴别力**：交付前必须**两次独立变异判红**——把实现改坏（例如把角标底色改回 `calendarTodayRing`）看判据真的红，再字节级还原并复跑绿；两次变异各自独立。日志落盘 `reports\b99\b99-red-w2.txt` 与 `reports\b99\b99-green-w2.txt`（**本批专用目录 `reports\b99\`**，不要写进 `reports\b98\`），逐行贴出红/绿原文。
- **R9 对外可见文本一律英文**：本棒不新增用户可见文案。
- **Dart 源**：LF 换行、无 BOM、**不许有 `print(`**。
- **不许在 widget 里写死 hex 或像素**——一切走令牌/密度枚举。

## 4. 环境与命令形状

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact apps\desktop\test\b98_calendar_visual_test.dart apps\desktop\test\calendar_month_view_test.dart apps\desktop\test\b96_calendar_cell_test.dart apps\desktop\test\b97_calendar_lunar_test.dart apps\desktop\test\b94_calendar_festival_test.dart
```

- analyze 必须**逐字** `No issues found!`。
- 跑测试前若报 OS Error 183，先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Rename-Item`，不删）。
- `dart test` / `flutter test` 同一 workspace **不得并发**。

## 5. 交付物（回报格式）

1. 两个写集文件的最终 **sha16 + 字节数**（控制器盘上回读复核）。
2. `git diff --numstat`（本棒两文件）。
3. analyze 原文末行（逐字）。
4. 日历相关测试全绿原文末行（含用例数）。
5. **全量 desktop 测试的总用例数**（控制器要拿它当门禁的 `-ExpectDesktopTests` 精确等值，所以必须跑一次**全量**并报准数）：
   ```powershell
   & 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact   # 在 apps\desktop 下
   ```
6. 两次变异的**红**原文 + 还原后**绿**原文（落盘文件路径 + 关键行）。
7. 踩到的坑。

**不要 commit / push / tag / 发布**（R3：未获分发授权）。

---

## 6. 补充（W1 完工后控制器追加，2026-12-16）

W1 已完工交付。**六套 palette 最终取值**如下（仍请自己读一遍 `apps/desktop/lib/src/theme/theme_tokens.dart` 确认盘上实际值）：

| palette | cellFill | todayFill | ring（描边） | badge（角标） |
|---|---|---|---|---|
| 浅·墨 | `#F9F5F3` | `#F0EFE8` | `#8F8474` | `#75695B` |
| 浅·绿 | `#F6FAF2` | `#F1F2EB` | `#808A76` | `#656F5B` |
| 浅·蓝 | `#F4F7FD` | `#EDF1F6` | `#7C8899` | `#616D81` |
| 深·墨 | `#1D1917` | `#211D18` | `#7C7468` | `#A8A093` |
| 深·绿 | `#181E14` | `#1C2216` | `#757C6E` | `#9EA494` |
| 深·蓝 | `#17191D` | `#1A1D21` | `#737C87` | `#96A0AC` |

注意 **浅·蓝 badge = `#616D81`**（派工书起点 `#68768A` 对纸面只有 4.253:1，判不过 D，W1 已下调一档）。

### 6.1 本棒必须改的断言（`b98_calendar_visual_test.dart`）

- **判据 8**：角标底色 `== t.calendarTodayBadge`，且 `!= t.calendarTodayRing`。
- **判据 2**：今日格描边 `== t.calendarTodayRing`（且 ≠ ink），语义不变。
- **判据 6**：若其中还断言「角标底色 == ring」，必须改判 `calendarTodayBadge`；「ring 对今日底/中性底 ≥ 3:1」保持不变。
- **判据 1**：仍读 `density.calendarWeekHeaderGap`（不写死数字）。
- 其余判据（3 / 4 / 7）语义不变。

### 6.2 W1 实测踩到的坑（照做，别再踩）

1. **命令形状**：本仓包根是 `apps\desktop`，`flutter test apps\desktop\test\xxx.dart` 跑不通。可用形状：
   ```powershell
   Set-Location 'F:\soft\00selfmade\fluxlog\apps\desktop'
   & 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact test\b98_calendar_visual_test.dart
   ```
2. **测试前清缓存**：报 OS Error 183 时把 `apps\desktop\build\test_cache\build` 用 `Rename-Item` 改名挪走（**不删**）。
3. **变异还原单独一条命令**：`Set-Location` 之后再做 `Copy-Item` 会被本地硬安全策略拦（任务挂后台不返回）。还原必须放在改工作目录**之前**或独立一条命令里。
4. **`edit` 工具可能瞬时报 `unknown error, open ...`**（文件锁），原样重试一次即成功。
5. **compact reporter 失败块行尾有一长串空格**：用 `Contains('[E]')` 抓，别用 `-match '\[E\]$'`。
6. **镜像要在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
7. **`dart test` / `flutter test` 同一 workspace 不得并发**（坑 256/270）。

### 6.3 交付物追加

除 §5 的七项外，**必须**给出：

- **全量 desktop 测试的总用例数**——控制器要拿它当门禁 `-ExpectDesktopTests` 的精确等值。跑 `flutter test --reporter compact`（**全量**，不带文件参数），报末行用例数。
- 两次变异各自的**红**原文（落 `reports\b99\b99-red-w2.txt`）与还原后的**绿**原文（落 `reports\b99\b99-green-w2.txt`），逐行贴出。
- 还原后**字节级**回读的 sha16（证明还原无损）。
