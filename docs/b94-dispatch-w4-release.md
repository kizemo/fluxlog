# B94 派工书 · W4（版本抬升 1.2.23+21 + 关于页变更日志）

> 派工契约。本文件是 W4 子会话的**唯一实现契约**。
> 写集与 B94 其余批次**不重叠**（W1 = `packages/**`、W2 = `apps/desktop/lib/**` + `apps/desktop/test/**`、W3 = `apps/desktop/android/**`）。
> W4 必须在 **W2 收工并通过控制器盘上验收之后**才可开工（`apps/desktop/test/**` 与 W2 写集交集）。
> 控制器（root session）**不得**直接改 `apps/**` 与 `packages/**`（AGENTS.md §2 R1）——W4 由 worker 子会话落地。

---

## 1. 背景与目标

B94 一棒同时交付两类东西：

- **B93 结账棒的未提交成果**（工作树 85 个改动路径）；
- **B94 新功能**：日历格加高 + 日期下方节日（中文含农历）、安卓通讯录生日/纪念日导入、联系人纪念日双端提醒开关与提醒时刻、设置页「节日设置」页（默认全勾选可取消）。

用户当轮授权：**升级版本号 → 打包发版 PC 版与安卓版 → 优化 GitHub README**。

本棒发布口径（控制器裁决，用户当轮两条要求合并为**一次**发布）：

| 项 | 值 |
|---|---|
| 营销版本号 | `1.2.23` |
| 构建号 | `21` |
| 包内完整版本 | `1.2.23+21` |
| 上一个已发布版本 | `1.2.22+20`（站内 + GitHub 双通道） |

W4 的职责**只有版本抬升 + 关于页变更日志刷新**。构建、打包、发版、README、门禁由控制器在 W4 收工后执行。

---

## 2. 写集表（独占路径，共 7 个文件）

| # | 路径 | 动作 |
|---|---|---|
| 1 | `apps/desktop/pubspec.yaml` | 改 version 行 |
| 2 | `apps/desktop/lib/src/app_version.dart` | 改两个常量 |
| 3 | `apps/desktop/lib/src/l10n/parts/about.dart` | 改 zh/en 两处 `aboutChangelog` 首行 + 追加 B94 两条 |
| 4 | `apps/desktop/test/b37_learning_display_test.dart` | 改断言字面量 |
| 5 | `apps/desktop/test/b38_learning_alignment_test.dart` | 改断言字面量 |
| 6 | `apps/desktop/test/b43_learning_seed_test.dart` | 改断言字面量 |
| 7 | `apps/desktop/test/task46_font_version_test.dart` | 改断言字面量 |

**写集外一律不许动。** 越界即判本棒红。

---

## 3. 精确改动清单

### 3.1 `apps/desktop/pubspec.yaml`（version 唯一真源）

第 11 行逐字改为：

```yaml
version: 1.2.23+21
```

### 3.2 `apps/desktop/lib/src/app_version.dart`

```dart
const String kAppVersion = '1.2.23';
const String kAppBuildNumber = '21';
```

`kAppVersionFull` 是插值常量（`'$kAppVersion+$kAppBuildNumber'`），**不要手改成字面量**。

### 3.3 `apps/desktop/lib/src/l10n/parts/about.dart`

`aboutChangelog` 有两处实现：**zh 在第 215 行附近，en 在第 369 行附近**（`List<String>`）。

现文案首行的事实错误必须修掉：

- zh 现为：`'$kAppVersionFull · 首个可分发版本；仓库尚无对外发布。'`
- en 现为：`'$kAppVersionFull - first distributable build; the repository has no public release yet.'`

仓库自 `v1.2.15` 起已有对外 GitHub Release，站内 `version.json` 已连续发布到 `1.2.22` —— 「首个可分发版本 / 尚无对外发布」是**过期事实**，照抄会误导用户。

改写口径（**必须逐字包含 `$kAppVersionFull` 插值**，不得硬编码 `1.2.23`）：

- zh 首行 → `'$kAppVersionFull · 已发布的 Windows 安装包与安卓 APK，站内与 GitHub Release 双通道可下载。'`
- en 首行 → `'$kAppVersionFull - published Windows installer and Android APK, available from the official site and GitHub Releases.'`

并在两份列表**各追加两条**（追加在列表末尾，顺序：先新后旧更醒目与否由你定，但**两份语言必须一一对应**）：

- zh：`'日历格加高，日期下方显示节日；中文界面同时显示农历节日。'` / `'安卓版可导入手机通讯录联系人的生日与纪念日，导入后在日历显示，并可分别设置是否在 PC 端与手机端弹出提醒及提醒时刻。'`
- en：`'Calendar cells are taller and show festivals under the date; the Chinese UI also shows lunar-calendar festivals.'` / `'The Android app can import birthdays and anniversaries from the phone contacts; imported dates appear on the calendar, with separate PC / mobile pop-up reminder switches and a reminder time.'`

**英文文案一律英文，中文文案一律中文**（AGENTS.md §2 R9：对外可见文本一律英文——本项目例外口径见 R9 对内部 l10n 的既有处理；**Release 标题、Release 说明、commit subject、README 正文**才必须英文，本文件里的 about 页是产品内文案，跟随界面语言）。

### 3.4 四个测试文件

这四处**逐字**把版本字面量换成新值，其它任何内容不得动：

| 文件 | 断言处 | 现值 → 新值 |
|---|---|---|
| `b37_learning_display_test.dart` | 638–640 行 | `'1.2.22'`→`'1.2.23'`；`'20'`→`'21'`；`'1.2.22+20'`→`'1.2.23+21'` |
| `b37_learning_display_test.dart` | 645 行正则 | `r'^version:\s*1\.2\.22\+20\s*$'` → `r'^version:\s*1\.2\.23\+21\s*$'` |
| `b37_learning_display_test.dart` | 647 行 reason 文本 | 同步改成 `version: 1.2.23+21` |
| `b37_learning_display_test.dart` | 632 行 group 名 | `版本 1.2.22+20（D-37-g）` → `版本 1.2.23+21（D-37-g）` |
| `b38_learning_alignment_test.dart` | 588–590 行 | 同上三项 |
| `b38_learning_alignment_test.dart` | 594 行附近正则 + reason | 同上正则与 reason |
| `b38_learning_alignment_test.dart` | 583 行 group 名 | `版本抬到 1.2.22+20` → `版本抬到 1.2.23+21` |
| `b43_learning_seed_test.dart` | 128–130 行 | `contains('version: 1.2.22+20')` → `contains('version: 1.2.23+21')`；`kAppVersion` 断言同理；`kAppBuildNumber` `'20'`→`'21'` |
| `b43_learning_seed_test.dart` | 121 行 test 名 | `版本号已升到 1.2.22+20` → `1.2.23+21` |
| `task46_font_version_test.dart` | 35–36 行 | `'version: 1.2.22+20'` → `'version: 1.2.23+21'`；reason 文本同步 |
| `task46_font_version_test.dart` | 39、41–42 行 | `match.group(1)` 期望 `'1.2.22'`→`'1.2.23'`；`kAppVersion` 期望 `'1.2.22'`→`'1.2.23'`；`kAppBuildNumber` `'20'`→`'21'`；`kAppVersionFull` 期望 `'1.2.22+20'`→`'1.2.23+21'` |
| `task46_font_version_test.dart` | 11、31 行注释 | 注释里的版本串同步（注释不得留旧版本号） |

> 各文件里还各有一长串历史抬版注释（`B43 抬版 … B88 抬版 1.2.22+20`）。**保留历史**，但在末尾追加一句 `B94 出包前抬版 1.2.23+21（营销号 1.2.22→1.2.23，构建号 20→21）；`。

---

## 4. 禁止改动清单（踩过的坑）

1. **不许改** `apps/desktop/test/app_update_service_test.dart`。它里面的 `'1.2.22'` 是**版本比较夹具**（模拟任意远端版本），不是「应用当前版本」断言，改它会改变测试语义。该文件已在门禁白名单里，但**本棒不需要动它**。
2. **不许改** `apps/desktop/lib/src/providers.dart`（既有保护项）。
3. **不许改** 任何日历、节日、联系人相关代码 —— 那是 W1/W2 的写集，W4 只做版本与文案。
4. **不许改** `packages/**`。
5. **不许删任何文件**（AGENTS.md §2 R4）。
6. **不许动门禁阈值**（`reports/task51-gate.ps1`）—— 控制器写集。
7. 不许新增依赖。
8. Dart 源规范：**LF 换行、无 BOM**、文件内 `print(` 计数 = 0。不要用会改成 CRLF 的编辑方式（写文件后必须仍是 LF）。

---

## 5. 验收判据（worker 自查，控制器复核）

| 编号 | 判据 | 期望值 |
|---|---|---|
| W4-A1 | `apps/desktop/pubspec.yaml` version 行 | 逐字 `version: 1.2.23+21` |
| W4-A2 | `app_version.dart` 两个常量 | `'1.2.23'` / `'21'`，`kAppVersionFull` 仍是插值 |
| W4-A3 | `flutter analyze`（apps/desktop） | **逐字** `No issues found!` |
| W4-A4 | 四个测试文件单独跑 | 全绿：`flutter test test/b37_learning_display_test.dart test/b38_learning_alignment_test.dart test/b43_learning_seed_test.dart test/task46_font_version_test.dart --reporter compact` |
| W4-A5 | `task46_about_licenses_test.dart` | 也要跑 —— 它断言 changelog 含 `kAppVersionFull`；本棒改过 changelog，必须绿 |
| W4-A6 | `aboutChangelog` zh/en | 两份都含 `1.2.23+21`（由插值产生）且**不再**出现「首个可分发版本 / 尚无对外发布 / first distributable build / no public release」字样 |
| W4-A7 | 全仓残留检查 | `apps/desktop/lib` 下无 `1.2.22` 残留；`apps/desktop/test` 下除 `app_update_service_test.dart` 夹具外无 `1.2.22` 残留 |
| W4-A8 | 写集越界 | `git diff --name-only` 相对 W4 开工前只含上表 7 个路径 |
| W4-A9 | 换行与编码 | 7 个文件全部 LF、无 BOM |

---

## 6. worker 回报格式（必须逐条回，不许复述）

```
W4 回报
- A1 pubspec version 行实际内容：<逐字>
- A2 app_version.dart 两个常量实际内容：<逐字>
- A3 analyze 末行（逐字）：<...>
- A4 四个测试文件 run 末行（逐字）：<...>
- A5 task46_about_licenses_test 末行（逐字）：<...>
- A6 changelog zh 首行 / en 首行（逐字）
- A7 残留检查命令与输出（逐字）
- A8 git diff --name-only 完整列表
- A9 换行/编码自检结果
- 自报未验证项（若有）：<逐条>
```
