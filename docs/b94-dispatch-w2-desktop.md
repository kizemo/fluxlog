# B94-W2 派工书：桌面 Dart 全部（PC 日历格加高 + 节日行 + 两个设置页 + 移动端两页 + 提醒排期 + l10n）

> 批次：**B94**（用户 2026-12-15 当轮亲列 2 条：授权发版 + 日历节日/通讯录纪念日/节日设置页）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`、根 `README.md`。**`apps/**` 与 `packages/**` 只能由 worker 改（R1）**。
> 本派工书是**唯一实现契约**（R8）。

---

## 0. 一句话目标

把「日历格加高 + 日期下方显示节日（中文态含农历）+ 联系人纪念日」落到 PC 日历，
在设置里加**节日设置**与**联系人纪念日**两个页，在移动端加对应的两个页，
并让**联系人纪念日能在 PC 端与手机端按时弹提醒**（开关 + 提醒时刻）。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | **保护文件**：**`apps\desktop\lib\src\providers.dart` 一个字都不许改**（B93 建立的 R1 护栏）。需要新 provider 就放**新文件** `apps\desktop\lib\src\providers_contacts.dart`。若你判断必须改 `providers.dart` ⇒ **停下回报控制器**，不要自行改。 |
| C3 | 不改 `AGENTS.md`、`docs/**`、`reports/**`；不写 `.ps1`；**不改 `apps\desktop\pubspec.yaml`**（不新增任何依赖）。 |
| C4 | **不删任何文件**；不 commit / push / tag / 发版 / 出包。 |
| C5 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C6 | 跑全量测试前先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Move-Item`，**不删**），否则 OS Error 183 挂死。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7）。 |
| C10 | **不得改 W3 的安卓文件**（`apps\desktop\android\**`）与 **W1 的 packages 文件**（`packages\**`）。 |

---

## 2. 现状（控制器 2026-12-15 已核对，行号以实际代码为准）

### 2.1 日历

- 日历页：`apps\desktop\lib\src\pages\calendar_page.dart`（321 行）。
- 月视图：`apps\desktop\lib\src\widgets\calendar_month_view.dart`（702 行）。
  - 格高来自 `GridView.count(mainAxisExtent: density.calendarCellExtent)`（约 L84）。
  - 格内结构 `_DayCell`（约 L442）：日号 → 赭石批注线（18×2）→ 四段脊线；所有文本 `height: 1`。
  - **目前日号下方没有任何文字型副文本**。
- 当日计划：`apps\desktop\lib\src\widgets\calendar_day_plan.dart`（290 行）。
- 密度令牌：`apps\desktop\lib\src\theme\density_profile.dart`（`calendarCellExtent` 约 L15/32/49 = **48 / 56 / 64**；
  另有 `calendarCellPadH` 2/3/4、`calendarCellPadV` 3/3/4、`calendarDaySize` 14/15/16）。
- 主题令牌：`apps\desktop\lib\src\theme\app_tokens.dart`（`calendarSpine*` 约 L54–63、`calendarStackGap` 约 L69、
  `calendarGapLine*` 约 L72–78、`calendarLegendBoxSize` 约 L84、`calendarLegendGap` 约 L87、`calendarCellMinPitch` 约 L106）。
- 月历取数走 `calendarMonthProvider`（`apps\desktop\lib\src\providers.dart` 约 L254–390），四路区间查询折成 `CalendarDaySummary`。
  ⇒ **「某天有哪些计划」已有；「某天有哪些节日」用纯函数算；「某天有哪些联系人纪念日」走新 provider（按月批量查，禁止按格子 N+1）。**

### 2.2 设置页

- `apps\desktop\lib\src\pages\settings_page.dart`（1272 行）：**单页 + chips 切标签**，不是子页面列表。
  - `kTabIds`（约 L58–66）= appearance / system / plan / other / snapshots / sync / about。
  - chips 渲染（约 L518–519）；内容分支（约 L570 / 676 / 726 / 766 / 859 / 942 / 950）。
  - 内部组件 `_SettingRow`（约 L1048）、`_ChoiceChip`（约 L1094）。
- **新增一个 tab 要改 4 处**：`kTabIds`、chips、内容分支、l10n。

### 2.3 l10n

- 三件套：`apps\desktop\lib\src\l10n\parts\*.dart`（接口 + Zh mixin + En mixin）
  + `apps\desktop\lib\src\l10n\l10n_keys.dart`（常量 + `byGetter` 映射）
  + `apps\desktop\lib\src\l10n\app_localizations.dart`（聚合）。
- 计数断言：`apps\desktop\test\l10n_base_test.dart:35`（**963**）、`:36`（**963**）、`:155`（**1047**）；
  遍历装置 `apps\desktop\test\l10n_harness.dart`。
- **加 N 个键 ⇒ 963→963+N、1047→1047+N**（三处都要改）。
- **不要新建 parts 文件**：新文案放进**既有** parts 文件（如 `parts\settings.dart`、`parts\calendar.dart`）。

### 2.4 提醒

- `apps\desktop\lib\src\reminders\reminder_scheduler.dart`（**你独占**）：
  - `tick()`（约 L104）：查 `repos.reminder.dueAt(now)`，只处理 `notifyPc` 且**当前不是 Android** 的部分，
    走 `pcChannel.invokeMethod<String>(kPcNotifyBubbleMethod, {'title':…, 'body': hhmmOf(remindAt)})`。
  - `syncMobileSchedules()`（约 L160–185）：**仅 Android**，把未来 7 天的 `notify_mobile` 提醒
    先 `cancel {id}` 再 `schedule {id, atMs, title, body}`。
  - `_fired` 内存集合用于当天去重。
- PC 气泡通道：`com.fluxlog.app/pc_notify`（`apps\desktop\lib\src\reminders\plan_item_reminder.dart:30`）。
- 移动通知通道：`com.fluxlog.app/notify`（`apps\desktop\lib\src\notification_init.dart:30`）。
  - **载荷已核实通用**：`schedule {id: String, atMs: int, title: String, body: String}`、`cancel {id: String}`。
  - ⇒ **联系人纪念日提醒不需要改 Kotlin**（W3 只做通讯录读取）。

### 2.5 移动端

- 目录是 `apps\desktop\lib\src\mobile\`（**不是** `widgets\mobile\`），29 个文件。
- 底栏 6 tab = today / habits / learning / todo / sync / more；次级页承载在 `mobile_more_tab.dart`。
- 移动端文案在 `apps\desktop\lib\src\mobile\mobile_strings.dart`（**不新增 l10n 键**）。
- **移动端没有日历**（现状无日历实现）——「导入后在日历显示」落在 **PC 日历**；移动端负责**导入**与**提醒设置**。

### 2.6 W1 已交付的 API（契约照抄，不许改）

> W1 可能此刻还在写。**按本节签名写码**，W1 收工后若签名有变，控制器会告诉你。

```dart
// packages/core_data/lib/src/festivals.dart
enum FestivalKind { solar, lunar, solarTerm }
final class FestivalDefinition {
  final String key; final FestivalKind kind;
  final int month; final int day; final bool lunarLastDay; final int termIndex;
}
const List<FestivalDefinition> kFestivalDefinitions;   // 25 条，顺序见 W1 派工书 §3.5
List<String> festivalsOn(String yyyyMmDd, {required bool includeLunar, Set<String> disabledKeys = const {}});
String? nextOccurrence(String key, String fromYyyyMmDd);

class FestivalPrefRepository {
  Future<Set<String>> disabledKeys();          // 被关掉的节日 key；没有行 = 启用
  Future<void> setEnabled(String key, bool enabled);
  Future<void> setAll(Map<String, bool> values);
}

// packages/core_data/lib/src/contact_event_repository.dart
class ContactEventRepository {
  Future<void> upsertFromContact({required String contactKey, required String contactName,
      required String eventType, required int month, required int day, int? year, String? sourceRef});
  Future<List<ContactEvent>> listAll();
  Future<List<ContactEvent>> listForMonthDay(int month, int day);
  Future<List<ContactEvent>> listForMonth(int month);
  Future<void> setReminder(String id, {required bool notifyPc, required bool notifyMobile, int? remindMinute});
  Future<void> softDelete(String id);
}
```

`FluxLogRepositories` 上有两个入口：**`repos.festivalPref`**（`FestivalPrefRepository`）与
**`repos.contactEvent`**（`ContactEventRepository`）。

### 2.7 W3 已交付的通道契约（照抄，不许改）

```dart
const MethodChannel('com.fluxlog.app/contacts').invokeMethod<List<Map<String, Object?>>>('readEvents');
```

每条 Map 的键：`contactKey`(String) / `contactName`(String) / `eventType`('birthday'|'anniversary') /
`month`(int) / `day`(int) / `year`(int，可缺失)。
错误码：`'permission_denied'`（用户拒绝授权）、`'read_failed'`（查询异常）。
缺权限或桌面端 ⇒ `MissingPluginException` / `PlatformException`。

---

## 3. 行为契约（唯一实现契约）

### B1. 日历格加高 + 两行副文本

1. `apps\desktop\lib\src\theme\density_profile.dart`：`calendarCellExtent` **48/56/64 → 68/76/84**（紧凑/舒适/宽松）。
   其它密度令牌（`calendarCellPadH/V`、`calendarDaySize` 等）**保持不变**，除非你在回报里说明理由并经控制器同意。
2. **新增一个副文本行高令牌**（建议 `calendarSubRowExtent`：紧凑 13 / 舒适 15 / 宽松 17）与一个副文本字号令牌。
   副文本**必须显式给行高**（`Text` 的 `height:` 或外层 `SizedBox`），否则会撑破固定格高。
3. **排版预算必须算得出来**：格高 − 上下 padding − 日号行 − 批注线 − 脊线余量 ≥ 2 × 副文本行高。
   **回报里给出三档的算式与实测剩余像素**（R5 要证据）。
4. `_DayCell` 新增两个可选副文本行：
   - **第一行 = 节日**（中文态含农历节日；英文态只显示公历节日）。
   - **第二行 = 联系人纪念日**（如「生日」「张三年 纪念日」；多条用 `、` 连接）。
   - 两者都 `maxLines: 1` + `TextOverflow.ellipsis`；空则**不渲染该行**（不留空白占位）。
   - 节日名走 l10n；联系人事件类型名走 l10n（中文/英文各一套）。
5. **不得**改成按格子 N+1 查数据库：联系人纪念日**按月一次批量查**。

### B2. 新 provider 文件（不动 `providers.dart`）

新建 `apps\desktop\lib\src\providers_contacts.dart`：

- `festivalPrefsProvider` ⇒ `Future<Set<String>>`，读 `repos.festivalPref.disabledKeys()`。
- `contactEventsProvider` ⇒ `FutureProvider.family<List<ContactEvent>, int>`，按**月**查 `repos.contactEvent.listForMonth(month)`。
- 允许 `import` `providers.dart` 并使用它导出的既有 provider（**只读引用**）；**不得修改 `providers.dart` 本身**。
- 日历页/月视图通过构造参数或 `Consumer` 注入这两个 provider，**不得**改动 `providers.dart` 的既有 provider。

### B3. l10n（键数 N 必须回报）

- **25 个节日名 getter**，键名与 W1 的 `kFestivalDefinitions[].key` **一一对应**
  （`new_year` / `valentines_day` / … / `winter_solstice`，见 W1 派工书 §3.5 全表）。
  - 中文态：中文名；英文态：英文名。
  - **英文态不显示农历/节气节日，但 13 个 getter 仍必须实现**（否则 l10n 计数与 `byGetter` 断言红）。
- **页面文案**：节日设置页、联系人纪念日页（PC）、移动端两页相关的 l10n 文案，
  以及「生日」「纪念日」两种事件类型名、PC/手机两个提醒开关名、提醒时刻相关文案。
- 走三件套：既有 parts 文件的**接口 + Zh mixin + En mixin** + `l10n_keys.dart` 的常量与 `byGetter` + `app_localizations.dart` 的聚合（若需要）。
- **必须**更新 `apps\desktop\test\l10n_base_test.dart` 的三处计数：**963→963+N、963→963+N、1047→1047+N**。
  **N（新增键总数）必须在回报里写明。**
- **移动端文案**放 `mobile_strings.dart`，**不要**为移动端新增 l10n 键。

### B4. 设置页新增两个 tab

`apps\desktop\lib\src\pages\settings_page.dart`：**改 4 处**（`kTabIds`、chips、内容分支、l10n）。

1. **`festival`（节日设置）** —— 建议放新文件 `apps\desktop\lib\src\widgets\festival_settings_panel.dart`：
   - 列出 **25 条**（公历 12 + 农历/节气 13），顺序 = `kFestivalDefinitions` 的顺序。
   - 每行：复选框（**默认全勾选**）+ 节日名 + 下次出现日期（`nextOccurrence(key, today)`，取不到就显示占位符）。
   - 取消勾选 ⇒ `repos.festivalPref.setEnabled(key, false)`；重新勾选 ⇒ `setEnabled(key, true)`。
   - 顶部提供「全选 / 全不选」⇒ `setAll(...)`。
   - 复选框状态必须来自 `festivalPrefsProvider`（= 没被关掉的都算勾上）。
2. **`contacts`（联系人纪念日）** —— 建议放新文件 `apps\desktop\lib\src\widgets\contact_event_settings_panel.dart`：
   - PC 端：**顶部提示「请在手机端导入」**（数据靠同步回 PC）。
   - 列表来自 `repos.contactEvent.listAll()`：每行显示联系人名 + 事件类型 + 月日。
   - 每行两个开关：**PC 端提醒** / **手机端提醒**；开关打开后可以设**提醒时刻**（0..1439 的分钟，显示为 `HH:mm`）。
   - 提醒时刻必须能设回**「不提醒」**（即 `remindMinute = null`）。
   - 改动即时落库：`repos.contactEvent.setReminder(id, notifyPc:…, notifyMobile:…, remindMinute:…)`。

### B5. 移动端两个页

- `apps\desktop\lib\src\mobile\mobile_more_tab.dart`：加两个入口（「联系人纪念日」「节日设置」）。
- 新增 `apps\desktop\lib\src\mobile\contacts_page.dart`：
  - **导入按钮** ⇒ 调 `com.fluxlog.app/contacts` 的 `readEvents` ⇒ 逐条 `repos.contactEvent.upsertFromContact(...)` ⇒ 刷新列表。
    - `MissingPluginException` ⇒ 提示「当前平台不支持导入」。
    - `PlatformException(code == 'permission_denied')` ⇒ 提示「未授予通讯录权限」。
    - `PlatformException(code == 'read_failed')` ⇒ 提示读取失败。
  - 列表 + 每条双端提醒开关 + 提醒时刻（与 PC 页同一套交互语义）。
- 新增 `apps\desktop\lib\src\mobile\festival_settings_page.dart`：25 条复选框，默认全勾选，写同一张表。
- 移动端文案放 `apps\desktop\lib\src\mobile\mobile_strings.dart`（**不新增 l10n 键**）。

### B6. 提醒排期（`reminder_scheduler.dart`，你独占）

1. **PC 气泡**（`tick()` 内，既有 reminder 循环之后）：
   - 取「今天」命中的联系人纪念日（`repos.contactEvent.listForMonthDay(月, 日)`）。
   - 条件：`notifyPc == true` **且** `remind_minute != null` **且** 当前不是 Android（沿用既有 `_isAndroid` 判据）
     **且** 今天 `remind_minute` 对应的时刻 **已到**（`<= now`）。
   - 载荷：`{'title': <联系人名 + 事件类型名>, 'body': hhmmOf(触发毫秒)}`。
   - **当天去重**：键 = `contact-event:{id}:{yyyyMMdd}`，进既有 `_fired` 集合。
   - **不写库**：不改 `reminder` 表、不 `markFired`。
   - 通道返回非 `"OK"` ⇒ **不**进 `_fired`（与既有逻辑一致，下个 tick 会重试）。
2. **移动排期**（`syncMobileSchedules()` 内，既有 reminder 排期之后）：
   - 条件：`notifyMobile == true` **且** `remind_minute != null`。
   - 窗口：未来 7 天（沿用既有 `kMobileScheduleWindowMs`）。
   - `id` = `contact-event:{eventId}:{yyyyMMdd}`；`atMs` = 那天 `remind_minute` 的毫秒；
     `title` = 联系人名 + 事件类型名；`body` = `hhmmOf(atMs)`。
   - 与既有写法一致：先 `cancel {id}` 再 `schedule {id, atMs, title, body}`。
   - **2 月 29 日**：目标年份不是闰年 ⇒ **跳过**（不排期）。
   - 桌面端行为零改动：非 Android 平台 `syncMobileSchedules()` 仍直接 return。
3. **不扩 `reminder` 表的 target 类型**（守 B90 裁决）；联系人事件走独立路径。

### B7. 不得越界的红线

- **760 宽英文态余量 ≥ 1.00 px**（`apps\desktop\test\b14_tab_scale_test.dart`）——**不得放宽阈值**；
  新文案在英文态也要有短版本。加高格行后必须重跑该测试。
- `flutter analyze` 必须**逐字** `No issues found!`。
- desktop 全量测试必须全绿，**回报跑前 / 跑后用例数**（控制器要按真实数字对齐门禁期望值）。

---

## 4. 写集（唯一允许改动的文件）

**改**

| # | 文件 | 动作 |
|---|---|---|
| 1 | `apps\desktop\lib\src\theme\density_profile.dart` | 改（`calendarCellExtent` 48/56/64 → 68/76/84 + 新增副文本令牌） |
| 2 | `apps\desktop\lib\src\widgets\calendar_month_view.dart` | 改（`_DayCell` 两行副文本） |
| 3 | `apps\desktop\lib\src\pages\calendar_page.dart` | 改（注入两个新 provider） |
| 4 | `apps\desktop\lib\src\pages\settings_page.dart` | 改（新增 2 个 tab） |
| 5 | `apps\desktop\lib\src\reminders\reminder_scheduler.dart` | 改（B6 联系人纪念日提醒） |
| 6 | `apps\desktop\lib\src\l10n\parts\settings.dart`、`parts\calendar.dart`（或其它**既有** parts 文件） | 改（接口 + Zh + En） |
| 7 | `apps\desktop\lib\src\l10n\l10n_keys.dart` | 改（常量 + `byGetter`） |
| 8 | `apps\desktop\lib\src\l10n\app_localizations.dart` | 改（聚合，若需要） |
| 9 | `apps\desktop\lib\src\mobile\mobile_more_tab.dart` | 改（两个入口） |
| 10 | `apps\desktop\lib\src\mobile\mobile_strings.dart` | 改（移动端文案） |
| 11 | `apps\desktop\test\l10n_base_test.dart` | 改（三处计数 963/963/1047） |

**新增**

| # | 文件 | 动作 |
|---|---|---|
| 12 | `apps\desktop\lib\src\providers_contacts.dart` | **新增**（两个新 provider） |
| 13 | `apps\desktop\lib\src\widgets\festival_settings_panel.dart` | **新增** |
| 14 | `apps\desktop\lib\src\widgets\contact_event_settings_panel.dart` | **新增** |
| 15 | `apps\desktop\lib\src\mobile\contacts_page.dart` | **新增** |
| 16 | `apps\desktop\lib\src\mobile\festival_settings_page.dart` | **新增** |
| 17 | `apps\desktop\test\b94_calendar_festival_test.dart` | **新增**（测试） |
| 18 | `apps\desktop\test\b94_festival_settings_test.dart` | **新增**（测试） |
| 19 | `apps\desktop\test\b94_contact_event_settings_test.dart` | **新增**（测试） |
| 20 | `apps\desktop\test\b94_contact_reminder_test.dart` | **新增**（测试） |
| 21 | `apps\desktop\test\b94_mobile_contacts_test.dart` | **新增**（测试） |

**写集外一律零改动**：
不得改 `apps\desktop\lib\src\providers.dart`（保护文件）、`apps\desktop\android\**`、`packages/**`、
`apps\desktop\pubspec.yaml`、`docs/**`、`AGENTS.md`、`reports/**`。

**下列文件归 W4（版本抬升批次）**，你**不要动**：
`apps\desktop\test\task46_font_version_test.dart`、`b37_learning_display_test.dart`、
`b38_learning_alignment_test.dart`、`b43_learning_seed_test.dart`、`app_update_service_test.dart`、
`apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart`。

---

## 5. 验收判据（必须逐条给证据）

### 5.1 新增测试（§4 第 17–21 项）

| 文件 | 至少覆盖 |
|---|---|
| `b94_calendar_festival_test.dart` | 三档格高 = **68 / 76 / 84**；节日行渲染；**农历节日中文态显示、英文态不显示**；被关掉的节日不显示；空节日不渲染空行；多节日用 `、` 连接并省略号截断；**紧凑档 68px 下副文本不溢出**（有断言） |
| `b94_festival_settings_test.dart` | 25 条全列出且顺序 = `kFestivalDefinitions`；**默认全勾选**；取消勾选写入 `enabled=0`；重新勾选写回 `enabled=1`；全选/全不选批量生效 |
| `b94_contact_event_settings_test.dart` | 列表正确；两个开关分别落库；提醒时刻可设为 `HH:mm` 并可**设回 null（不提醒）**；非法时刻（>1439）被拒 |
| `b94_contact_reminder_test.dart` | PC 气泡的**触发时刻**与**载荷 title/body**；当天去重（同一事件不弹两次）；`notifyPc=false` 不弹；`remind_minute=null` 不弹；移动排期的 `id/atMs/title/body`；**2/29 在非闰年跳过**；桌面端不碰移动通道 |
| `b94_mobile_contacts_test.dart` | 导入流程（用假的 MethodChannel handler 模拟 `readEvents`）；`upsertFromContact` 被调用且参数正确；**`permission_denied` 分支**；**`MissingPluginException` 分支**；移动端节日页的勾选落库 |

### 5.2 静态与既有基线

- `flutter analyze`（`apps\desktop`）⇒ 逐字 `No issues found!`。
- `flutter test --reporter compact`（`apps\desktop`）⇒ **全绿**；回报**跑前 / 跑后**用例数。
- `apps\desktop\test\b14_tab_scale_test.dart` 必须**原样通过**（不得放宽阈值）。
- `apps\desktop\test\l10n_base_test.dart` 三处计数已同步（回报 N 值）。
- `packages\**`、`apps\desktop\android\**` **零改动**（`git status` 自证）。

### 5.3 鉴别力自证（R5）

每个测试组至少一条**能判红的红样本**，例如
① 把 `calendarCellExtent` 改回 48 ⇒ 判据 1 必红；
② 把 `includeLunar` 在英文态也置 true ⇒ 「英文态不显示农历」必红；
③ 把提醒时刻判断去掉 ⇒ 「未设时刻不弹」必红。
贴**红样本**与**恢复后绿样本**两份日志。

---

## 6. 回报格式（worker → 控制器）

1. 改了什么：逐文件一句 + **新增/变更的公开 API 最终签名**（W4 与控制器要照着核对）。
2. `git status --porcelain=v1 -uall` 全文。
3. 测试：跑前/跑后用例数、失败数、`flutter analyze` 原文（stdout+stderr 落盘路径）。
4. **l10n 新增键总数 N** + 三处计数改动后的字面值。
5. **排版预算**：三档格高的算式与实测剩余像素。
6. 鉴别力：红样本命令 + 关键输出 + 恢复后绿样本输出。
7. 未做 / 未验证 / 风险。
