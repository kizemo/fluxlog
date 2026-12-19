# B97 · W1 派工书：农历标签口径（core_data 数据层）

> 批次：**B97-W1**（2026-12-15）　上游计划：`docs\b97-plan.md`（§4 D1/D8/D9、§5 写集表）
> 权威文档：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 272）、`docs\b81-ledger.md` §51、`docs\handoff-b96-20261215.md`
> **模型口径（R8）**：不覆盖模型（继承本会话模型）+ 显式 `effort=max`。**这是对 R8 的已知偏离（B95 / B96 先例），控制器已在台账登记。**

---

## 0. 你的写集（**只有这两个路径可以改**，R1）

| 路径 | 动作 |
|---|---|
| `packages\core_data\lib\src\festivals.dart` | 改（**只许新增**，见 §2 的「不许改」清单） |
| `packages\core_data\test\b97_lunar_label_test.dart` | 新建 |

**写集之外出现任何改动 = 违规**。不要动 `apps\**`、`packages\core_data` 的其它文件、`docs\`、`reports\`、`AGENTS.md`、任何 `pubspec.yaml`。

---

## 1. 背景（一句话）

用户要求日历格在日号下方显示**农历日期**。农历换算表早已在 `packages\core_data\lib\src\festivals.dart`（`_lunarInfo`，1900–2100 全表 + `solarToLunar()`），但桌面端只把它用于「判断哪天是农历节日」，**从不显示农历日期本身**。本棒（W1）只做**数据层**：把农历日 / 月翻成中文短标签，界面（W2）自己去画。

---

## 2. 目标：三个出口函数

在 `packages\core_data\lib\src\festivals.dart` **新增**（公开 API，带中文 doc comment，风格照抄同文件既有注释口径）：

```dart
/// 农历日名：初一 … 三十。
/// day 必须在 1..30，否则抛 [ArgumentError]。
String lunarDayName(int day)

/// 农历月名：正月 二月 三月 四月 五月 六月 七月 八月 九月 十月 冬月 腊月。
/// 闰月在月名前加「闰」（如「闰四月」）。
/// month 必须在 1..12，否则抛 [ArgumentError]。
String lunarMonthName(int month, {bool isLeapMonth = false})

/// 日历格用的农历短标签：
///   农历**月首日** → 月名（如「正月」「闰四月」）；
///   其余日        → 日名（如「初十」「廿三」）。
/// 公历日期超出农历引擎支持范围（1900-01-31..2100-12-31）时返回**空串**（不抛）。
String lunarDayLabel(DateTime date)
```

### 2.1 日名表（逐字，不得自创）

| 日 | 1–10 | 11–19 | 20 | 21–29 | 30 |
|---|---|---|---|---|---|
| 写法 | 初一 初二 初三 初四 初五 初六 初七 初八 初九 初十 | 十一 十二 十三 十四 十五 十六 十七 十八 十九 | 二十 | 廿一 廿二 廿三 廿四 廿五 廿六 廿七 廿八 廿九 | 三十 |

- 「十一」到「十九」是**十一…十九**（不是「十一…廿九」）。
- 「二十」单独一档；「廿一…廿九」用「廿」字前缀。
- **三十**是 30。

### 2.2 月名表（逐字）

`正月 二月 三月 四月 五月 六月 七月 八月 九月 十月 冬月 腊月`

- **十一月 = 冬月，十二月 = 腊月**（万年历惯例，不写「十一月」）。
- 闰月：`闰` + 该月号，如「闰四月」。

### 2.3 `lunarDayLabel` 的边界

- 月首日判定 = `lunar.day == 1`（**不是**「初一」以外的情况；农历月首日就是 day 1）。
- 越界（`date` 落在 1900-01-31..2100-12-31 之外）⇒ **返回空串**，**不抛异常**。
  - 实现口径：**先判范围再换算**（不要靠 `try/catch` 兜底 —— 兜底会把真 bug 一起吞掉）。
  - 同文件既有 `_inSupportedRange(DateTime)`（private，L309 附近）可用；`_minDate` / `_lunarFirstYear` / `_lunarLastYear` 也都在同文件。
  - `solarToLunar` 本身对越界年份抛 `ArgumentError`（L495–501），所以 `lunarDayLabel` **必须自己先判**。
- 闰月的月首日：闰月初一显示「闰X月」（如「闰四月」）。

### 2.4 「不许改」清单（逐条）

- `_lunarInfo` 表本身 —— **一个字节都不许改**。
- `_leapMonthOf` / `_leapMonthDaysOf` / `_monthDaysOf` / `_lunarYearDays` / `_checkLunarYear` / `_inSupportedRange` / `_formatDate` 的**既有行为**不许改（可以**新增**私有辅助函数）。
- `solarToLunar` / `lunarMonthDays` / `LunarDate` / `festivalsOn` / `kFestivalDefinitions` / `FestivalPrefRepository` / `solarTermDate` 的**签名与语义一律不许改**。
- 不许改 `packages\core_data\lib\src\repositories.dart` 的导出表（`festivals.dart` 已在 `export` 列表里，桌面端 `import 'package:core_data/core_data.dart'` 即可取到新函数）。
- 不许改 `packages\core_data\pubspec.yaml`。

---

## 3. 验收判据（**必须自证鉴别力**，R5）

新建 `packages\core_data\test\b97_lunar_label_test.dart`，至少覆盖：

| # | 判据 |
|---|---|
| 1 | `lunarDayName` 逐字：1→初一、10→初十、11→十一、19→十九、20→二十、21→廿一、29→廿九、30→三十 |
| 2 | `lunarDayName` 非法日（0 / 31 / -1）抛 `ArgumentError` |
| 3 | `lunarMonthName` 逐字：1→正月、10→十月、11→冬月、12→腊月；闰月加「闰」前缀（如 `lunarMonthName(4, isLeapMonth: true) == '闰四月'`） |
| 4 | `lunarMonthName` 非法月号（0 / 13）抛 `ArgumentError` |
| 5 | `lunarDayLabel` 与 `solarToLunar` **交叉校验**：对一批已知日期（建议覆盖 2024-02-10 春节=正月初一、2025-01-29 春节、2026-02-17 春节、2023-03-22 闰二月初一、2026-06-19 端午=五月初五、2026-09-25 中秋=八月十五、2026-12-31 = 腊月廿二 之类），断言「月首日 ⇒ 月名，其余 ⇒ 日名」，并断言标签与 `solarToLunar(day/month)` 自洽 |
| 6 | **越界**：`lunarDayLabel(DateTime(1899, 12, 31))` 与 `lunarDayLabel(DateTime(2101, 1, 1))` 返回**空串**且**不抛异常** |
| 7 | 闰月月首日标签带「闰」前缀 |
| 8 | **红样本**：临时把 `lunarDayName` 的「廿」写成「二十」或把月名「冬月」写成「十一月」，断言必须转红；恢复后必须转绿（把过程写进回报） |

> 判据只锁**值**，不锁实现写法；实现可以自己拆表。

---

## 4. 自跑命令（镜像必须进程内设置）

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
Set-Location 'F:\soft\00selfmade\fluxlog\packages\core_data'
& 'F:\soft\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe' analyze          # 期望逐字 No issues found!
& 'F:\soft\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe' test --reporter compact   # 基线 492 + 本棒新增
```

- **不要**跑 `apps\desktop` 下的任何测试（那是 W2 的写集，且同 workspace 并发会撞缓存，坑 270 / 256）。
- 跑测试前若 `packages\core_data` 下有 `build\test_cache\build`，先 `Move-Item` 改名挪走（**不许删**，R4）。
- 报告里必须给出**实测用例数**（控制器要把它填进门禁期望值）。

---

## 5. 回报格式（照此写，控制器会盘上复核）

1. 改了什么（文件 + 函数签名逐字）。
2. `dart analyze` 输出末行（逐字）。
3. `dart test --reporter compact` 的**实测用例数**与结果。
4. **红样本**证据：改坏 → 判据转红的输出片段；恢复 → 转绿。
5. 写集边界自查：`git status --short -uall` 里 `packages\core_data` 下的改动是否**只有**那两个路径。
6. 越界或不确定的地方（**如实说**，不许粉饰）。
