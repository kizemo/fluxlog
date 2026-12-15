# B94-W1 派工书：schema v14 + 节日/农历引擎 + 联系人纪念日仓储（packages 侧）

> 批次：**B94**（用户 2026-12-15 当轮亲列 2 条：授权发版 + 日历节日/通讯录纪念日/节日设置页）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`、根 `README.md`。**`apps/**` 与 `packages/**` 只能由 worker 改（R1）**。
> 本派工书是**唯一实现契约**（R8）：下面的签名、字段名、行为不得自行改写；要改先回报控制器。

---

## 0. 一句话目标

给 FluxLog 加上两张同步表（**节日开关 `festival_pref`** + **联系人纪念日 `contact_event`**）、一套**纯 Dart 的农历/节日引擎**（1900–2100，25 条节日），
让上层（桌面 UI、移动端 UI）能拿到「某天有哪些节日」「哪些节日被关掉了」「某人的生日/纪念日是哪天、要不要提醒、几点提醒」。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/**`；不写 `.ps1`；不改任何 `pubspec.yaml`；**不新增任何依赖**（`pubspec.yaml` 的 `dependencies` 一行都不能动）。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站（发版由控制器在 W4 之后统一做）。 |
| C4 | Dart 源：**LF、无 BOM、`print(` 计数 = 0**。 |
| C5 | drift 生成物 `packages/core_db/lib/src/connection.g.dart` **只能**由 `dart run build_runner build` 产生，**不得手改**。build_runner 阻塞 ⇒ **立刻回报控制器**，不要手改生成代码。 |
| C6 | 跑全量测试前先把 `apps/desktop/build/test_cache/build` **改名挪走**（`Move-Item`，**不删**），否则 OS Error 183 挂死。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | analyze / test 的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7）。 |

---

## 2. 现状（控制器 2026-12-15 已核对，行号以实际代码为准）

### 2.1 现有表与迁移机制

- 表类都在 `packages/core_db/lib/src/tables.dart`；表名常量在同文件 `TableNames`（约 L30–105）。
- `@DriftDatabase(tables: [...])` 在 `packages/core_db/lib/src/connection.dart`（约 L32–59）——**加表必须在这里登记**。
- `packages/core_db/lib/src/migrations.dart`：`currentSchemaVersion = 13`（约 L71）；迁移写法是
  `if (from < 13 && to >= 13) { await _addV13Columns(m); }`（约 L256–333）；
  幂等列追加写法在约 L505–520；换名重建见 `_rebuildSyncPeerForV12`（约 L546）。
- `packages/core_db/test/schema_consistency_test.dart` 会断言表/列清单（约 L43 附近有 `reminder` 表的 `notify_pc`/`notify_mobile` 断言）——**加表后这个测试要一起改**，它在你的写集内。

### 2.2 同步与仓储惯例

- `packages/core_db/lib/src/oplog_writer.dart`：`syncedTables`（约 L40–55）/ `localOnlyTables`（约 L58–64）/ `allTables`（约 L71–75）；
  写入口 `writeWithOplog`（约 L117–135）；`_assertSyncedTable`（约 L256–263）。
  **同步粒度 = oplog 行；自然键由表上的 UNIQUE 索引自动推导 ⇒ 新增同步表不需要改 `packages/core_sync`，但必须在 `syncedTables` 登记。**
- `packages/core_data/lib/src/repositories.dart`（3229 行）：仓储惯例 `XxxRepository(this._db, this._oplog)`；
  写统一走 `_oplog.writeWithOplog(table: ..., changedFields: ..., write: ...)`；
  软删写 `deleted_at / updated_at / origin_device_id / rev`；聚合入口 `FluxLogRepositories` 在约 L3173–3229。
- `packages/core_domain/lib/src/entities.dart`（1147 行）：`final class` + final 字段、毫秒时间戳、日历日用 `'YYYY-MM-DD'`、
  **字段名与 `docs\schema_v1.sql` 逐字一致**。

### 2.3 已知不存在的东西（控制器已核实）

- 全仓**没有任何农历/节日实现**，也**没有任何农历第三方依赖**。农历算法必须**自实现**。
- `docs\_research_readmes\lunar*` **不存在**（别去找）。
- `packages\core_domain\lib\src\entities.dart` 里没有 `ContactEvent` / `FestivalPref`。

---

## 3. 行为契约（唯一实现契约）

### A1. schema 升到 **v14**：两张新表

在 `packages/core_db/lib/src/tables.dart` 新增两个表类，并在 `connection.dart` 的 `@DriftDatabase(tables: [...])` 里登记。

**A1.1 `festival_pref`（节日开关）**

| 列 | 类型 | 约束 / 默认 |
|---|---|---|
| `id` | TEXT | 主键 |
| `key` | TEXT | NOT NULL，**UNIQUE**（节日 key） |
| `enabled` | INT | NOT NULL DEFAULT 1（1=启用） |
| `created_at` / `updated_at` | INT | NOT NULL（毫秒） |
| `deleted_at` | INT | NULL（软删） |
| `origin_device_id` | TEXT | NOT NULL |
| `rev` | INT | NOT NULL DEFAULT 0 |

**A1.2 `contact_event`（联系人纪念日）**

| 列 | 类型 | 约束 / 默认 |
|---|---|---|
| `id` | TEXT | 主键 |
| `contact_key` | TEXT | NOT NULL（通讯录联系人稳定键） |
| `contact_name` | TEXT | NOT NULL（显示名） |
| `event_type` | TEXT | NOT NULL（`'birthday'` 或 `'anniversary'`） |
| `month` | INT | NOT NULL，1..12 |
| `day` | INT | NOT NULL，1..31 |
| `year` | INT | NULL（可空 = 每年重复） |
| `notify_pc` | INT | NOT NULL DEFAULT 0 |
| `notify_mobile` | INT | NOT NULL DEFAULT 0 |
| `remind_minute` | INT | NULL，0..1439（NULL = 不提醒） |
| `source_ref` | TEXT | NULL（来源标识，如 `contacts:{lookupKey}`） |
| `created_at` / `updated_at` | INT | NOT NULL（毫秒） |
| `deleted_at` | INT | NULL（软删） |
| `origin_device_id` | TEXT | NOT NULL |
| `rev` | INT | NOT NULL DEFAULT 0 |

- **UNIQUE 索引 `(contact_key, event_type)`** ⇒ 重复导入必须走 upsert，不得产生重复行。
- 同步列（`created_at/updated_at/deleted_at/origin_device_id/rev`）**逐字照抄**现有同步表（如 `recurring_task`）的写法，
  以保证 oplog 写入与同步引擎口径一致。
- **两表都要进 `oplog_writer.dart` 的 `syncedTables`**（PC 靠同步拿到手机导入的数据 ⇒ 必须同步）。
- 迁移：`currentSchemaVersion` 13 → **14**；新写 `_addV14Tables(m)`（幂等：已存在就不重复建），
  并在迁移分派里加 `if (from < 14 && to >= 14) { await _addV14Tables(m); }`。
  **旧库升级后必须能开**（`from=13 → to=14` 路径要能跑通，有测试覆盖）。
- `packages/core_db/test/schema_consistency_test.dart` 若断言了表清单/列清单 ⇒ 同步更新（在你的写集内）。

### A2. 实体（`packages/core_domain/lib/src/entities.dart`）

新增两个 `final class`，**字段名与上表的列名逐字一致**（与 `docs\schema_v1.sql` 同款口径）：

```dart
final class FestivalPref {
  final String id;
  final String key;
  final bool enabled;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  final String originDeviceId;
  final int rev;
}

final class ContactEvent {
  final String id;
  final String contactKey;
  final String contactName;
  final String eventType;   // 'birthday' | 'anniversary'
  final int month;          // 1..12
  final int day;            // 1..31
  final int? year;          // null = 每年重复
  final bool notifyPc;
  final bool notifyMobile;
  final int? remindMinute;  // null = 不提醒；否则 0..1439
  final String? sourceRef;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  final String originDeviceId;
  final int rev;
}
```

若 `packages/core_domain` 有 barrel 文件（如 `lib/core_domain.dart`）未导出 `entities.dart`，**可以**改它（列入写集）。

### A3. `FestivalPrefRepository`（新建，放 `packages/core_data/lib/src/festivals.dart` 或独立文件 `packages/core_data/lib/src/festival_pref_repository.dart`）

```dart
class FestivalPrefRepository {
  FestivalPrefRepository(this._db, this._oplog);

  /// 当前**被关掉**的节日 key 集合（enabled=0 且未软删的行）。
  /// 没有行 = 该节日启用 ⇒ 默认全部勾选。
  Future<Set<String>> disabledKeys();

  /// 单个开关。enabled=true ⇒ 该 key 不再出现在 disabledKeys() 里。
  /// 语义：查不到行 ⇒ 插入 enabled=1 的行；查得到 ⇒ 改成目标值并清 deleted_at。
  /// **不用软删**（`key` 有 UNIQUE，软删后无法再插入同 key）。
  Future<void> setEnabled(String key, bool enabled);

  /// 批量设置（设置页「全选 / 全不选」用）。
  Future<void> setAll(Map<String, bool> values);
}
```

- `setEnabled` 的写入必须走 `_oplog.writeWithOplog(table: 'festival_pref', ...)`，`changedFields` 只含变化字段，并更新 `updated_at`。
- `setAll` 语义 = 对 `values` 里每个 key 调 `setEnabled`（逐条写 oplog）。

### A4. `ContactEventRepository`（新建，放 `packages/core_data/lib/src/contact_event_repository.dart`）

```dart
class ContactEventRepository {
  ContactEventRepository(this._db, this._oplog);

  /// 导入/更新一条纪念日。**幂等**：按 (contact_key, event_type) upsert。
  /// 已存在 ⇒ 改 contact_name / month / day / year / source_ref，但**不改用户设过的
  /// notify_pc / notify_mobile / remind_minute**（导入不覆盖用户设置）。
  /// 已软删的行 ⇒ 复活（清 deleted_at）而不是新插。
  Future<void> upsertFromContact({
    required String contactKey,
    required String contactName,
    required String eventType,   // 'birthday' | 'anniversary'
    required int month,           // 1..12
    required int day,             // 1..31
    int? year,
    String? sourceRef,
  });

  /// 全部未删除的纪念日，按 contact_name 升序。
  Future<List<ContactEvent>> listAll();

  /// 指定月日（1..12 / 1..31）命中的纪念日（含每年重复的 year=null 行），
  /// 按 day 升序、同日按 contact_name 升序。**日历按月批量查，禁止按格子 N+1。**
  Future<List<ContactEvent>> listForMonthDay(int month, int day);

  /// 某个月整月命中的纪念日（month 相同），供月历一次性取数。
  Future<List<ContactEvent>> listForMonth(int month);

  /// 设置提醒：notifyPc / notifyMobile 开关 + 提醒时刻（remindMinute 为 null = 不提醒）。
  /// remindMinute 必须在 0..1439，否则抛 ArgumentError。
  Future<void> setReminder(String id, {required bool notifyPc, required bool notifyMobile, int? remindMinute});

  /// 软删（deleted_at + updated_at），不物理删除。
  Future<void> softDelete(String id);
}
```

- `upsertFromContact` 的 `eventType` 只接受 `'birthday'` / `'anniversary'`，其它值抛 `ArgumentError`；
  `month` 必须在 1..12，`day` 必须在 1..31，否则抛 `ArgumentError`。
- 写库统一走 `_oplog.writeWithOplog(table: 'contact_event', ...)`。
- **`FluxLogRepositories`（`packages/core_data/lib/src/repositories.dart` 约 L3173–3229）要加两个入口**：
  `contactEvent` 与 `festivalPref`（属性名与类型如上）。上层（W2）靠这两个入口拿仓储。

### A5. 农历 / 节日引擎（新建 `packages/core_data/lib/src/festivals.dart`，纯 Dart、零依赖）

#### A5.1 数据结构

```dart
enum FestivalKind { solar, lunar, solarTerm }

final class FestivalDefinition {
  final String key;
  final FestivalKind kind;
  final int month;         // solar→公历月; lunar→农历月; solarTerm→0
  final int day;           // solar→公历日; lunar→农历日; solarTerm→0
  final bool lunarLastDay; // 仅 lunar=true：命中该农历月的最后一天（除夕）
  final int termIndex;     // 仅 solarTerm：0=清明, 1=冬至
}
```

#### A5.2 25 条节日清单（**key 逐字固定**，W2 的 l10n getter 必须一一对应）

**公历 12 条（`kind = solar`，双语态都显示）**

| key | 中文 | 公历 |
|---|---|---|
| `new_year` | 元旦 | 1/1 |
| `valentines_day` | 情人节 | 2/14 |
| `womens_day` | 妇女节 | 3/8 |
| `tree_planting_day` | 植树节 | 3/12 |
| `april_fools_day` | 愚人节 | 4/1 |
| `labour_day` | 劳动节 | 5/1 |
| `youth_day` | 青年节 | 5/4 |
| `childrens_day` | 儿童节 | 6/1 |
| `teachers_day` | 教师节 | 9/10 |
| `national_day` | 国庆节 | 10/1 |
| `christmas_eve` | 平安夜 | 12/24 |
| `christmas_day` | 圣诞节 | 12/25 |

**农历 / 节气 13 条（`kind = lunar` 或 `solarTerm`，**仅中文态显示**）**

| key | 中文 | 规则 |
|---|---|---|
| `spring_festival` | 春节 | 农历正月初一 |
| `lantern_festival` | 元宵节 | 农历正月十五 |
| `dragon_head_day` | 龙抬头 | 农历二月初二 |
| `dragon_boat_festival` | 端午节 | 农历五月初五 |
| `qixi_festival` | 七夕节 | 农历七月初七 |
| `ghost_festival` | 中元节 | 农历七月十五 |
| `mid_autumn_festival` | 中秋节 | 农历八月十五 |
| `double_ninth_festival` | 重阳节 | 农历九月初九 |
| `laba_festival` | 腊八节 | 农历腊月初八（十二月） |
| `xiaonian` | 小年 | 农历腊月廿三（十二月二十三，**北方口径**） |
| `chuxi` | 除夕 | 农历腊月的**最后一天**（`lunarLastDay = true`） |
| `qingming_festival` | 清明节 | 节气 清明（`termIndex = 0`） |
| `winter_solstice` | 冬至 | 节气 冬至（`termIndex = 1`） |

#### A5.3 API

```dart
/// 全部 25 条定义，顺序按上表（公历 12 条在前，农历/节气 13 条在后）。
const List<FestivalDefinition> kFestivalDefinitions;

/// 某个公历日期上命中的节日 key。
/// includeLunar=false ⇒ 只返回公历节日（含节气？→ 不含；节气属农历/节气组）。
/// disabledKeys 里的 key 一律剔除（调用方传「被关掉的节日」集合）。
List<String> festivalsOn(String yyyyMmDd, {required bool includeLunar, Set<String> disabledKeys = const {}});

/// 该节日从 fromYyyyMmDd 起（含）下一次出现的公历日期 'YYYY-MM-DD'；
/// 往后 500 天内没有 ⇒ 返回 null。
String? nextOccurrence(String key, String fromYyyyMmDd);

/// 公历 → 农历。year 取 1900..2100，越界抛 ArgumentError。
final class LunarDate {
  final int year;          // 农历年
  final int month;         // 农历月 1..12
  final int day;           // 农历日 1..30
  final bool isLeapMonth;  // 闰月
  final int monthDays;     // 该农历月天数（29 或 30）
}
LunarDate solarToLunar(int year, int month, int day);

/// 农历月天数（闰月用 isLeapMonth 区分）。
int lunarMonthDays(int lunarYear, int lunarMonth, bool isLeapMonth);

/// 节气日期：termIndex 0=清明, 1=冬至；返回 'YYYY-MM-DD'。
String solarTermDate(int year, int termIndex);
```

#### A5.4 算法要求

1. **农历表**：实现经典的 **1900–2100** 农历数据表（每年 1 个压缩整数，含闰月与月长）。
   **不得**用近似公式替代。
2. **节气**：用经典的「年偏移 + 分钟偏移 + 世纪修正」算法求清明与冬至；
   必须处理该算法在 20 世纪与 21 世纪的不同修正项。
3. **除夕**：必须正确处理「农历腊月的最后一天」—— 腊月可能是 29 天或 30 天，
   且除夕常落在公历 1 月或 2 月（例如 2026-02-16、2027-02-05）。
   实现方式：`solarToLunar` 返回的 `monthDays` 即该农历月天数，`month == 12 && day == monthDays` ⇒ 除夕。
4. **范围**：只支持 1900-01-31 .. 2100-12-31。
   - `solarToLunar` 越界 ⇒ 抛 `ArgumentError`。
   - `festivalsOn` 对越界日期 ⇒ 返回**空列表**（不抛，避免 UI 边界崩）。
   - `nextOccurrence` 越界 ⇒ 返回 null。
5. **零依赖、零 IO、纯函数**：不得读文件、不得联网、不得用 `DateTime.now()`（时间由调用方传入）。

### A6. 地面真值（**必须做成测试断言**；真值优先于实现）

**A6.1 农历新年（正月初一）公历日期锚点**（≥13 条）：

```
1900-01-31  1949-01-29  1976-01-31  1984-02-02  2000-02-05  2008-02-07
2020-01-25  2024-02-10  2025-01-29  2026-02-17  2033-01-31  2034-02-19  2050-01-23
```

**A6.2 2026 年 13 条农历/节气节日**（控制器 web 多源交叉核实）：

```
腊八 2026-01-26   小年 2026-02-10   除夕 2026-02-16   春节 2026-02-17
元宵 2026-03-03   龙抬头 2026-03-20   清明 2026-04-05   端午 2026-06-19
七夕 2026-08-19   中元 2026-08-27   中秋 2026-09-25   重阳 2026-10-18
冬至 2026-12-22
```

**A6.3 2027 年（新华社/人民日报转载）**：

```
除夕 2027-02-05   春节 2027-02-06   清明 2027-04-05   端午 2027-06-09   中秋 2027-09-15
```

**A6.4 真值优先规则**：若你的实现与真值不符 ⇒ **先复核农历表与节气算法**；复核后仍不符，
**在回报里逐条列出差异并说明原因**，**不要**为了让测试变绿而改真值断言。

---

## 4. 写集（唯一允许改动的文件）

| # | 文件 | 动作 |
|---|---|---|
| 1 | `packages/core_db/lib/src/tables.dart` | 改（加两张表） |
| 2 | `packages/core_db/lib/src/connection.dart` | 改（`@DriftDatabase` 登记） |
| 3 | `packages/core_db/lib/src/migrations.dart` | 改（v14 + `_addV14Tables`） |
| 4 | `packages/core_db/lib/src/oplog_writer.dart` | 改（`syncedTables` 登记两表） |
| 5 | `packages/core_db/test/schema_consistency_test.dart` | 改（仅当断言需要） |
| 6 | `packages/core_domain/lib/src/entities.dart` | 改（两个实体） |
| 7 | `packages/core_domain/lib/core_domain.dart` | 改（**仅当**需要导出实体） |
| 8 | `packages/core_data/lib/src/festivals.dart` | **新增**（引擎 + `FestivalPrefRepository`） |
| 9 | `packages/core_data/lib/src/contact_event_repository.dart` | **新增**（`ContactEventRepository`） |
| 10 | `packages/core_data/lib/src/repositories.dart` | 改（`FluxLogRepositories` 加两个入口） |
| 11 | `packages/core_data/lib/core_data.dart` | 改（**仅当**需要导出新文件） |
| 12 | `packages/core_data/test/b94_festivals_test.dart` | **新增**（测试） |
| 13 | `packages/core_data/test/b94_contact_event_test.dart` | **新增**（测试） |

**写集外一律零改动**：不得改 `apps/**`、`packages/core_sync/**`、任何 `docs/**`、`AGENTS.md`、`reports/**`、任何 `pubspec.yaml`。

---

## 5. 验收判据（必须逐条给证据）

### 5.1 单测（新增两个测试文件）

`packages/core_data/test/b94_festivals_test.dart` 至少覆盖：

1. **A6.1 的 13 个农历新年锚点**全部命中（逐个断言 `solarToLunar` 的 `month == 1 && day == 1` 且 `monthDays` 正确）。
2. **A6.2 的 13 条 2026 节日**：`festivalsOn(date, includeLunar: true)` 命中对应 key；且**同一天不命中其它农历 key**。
3. **A6.3 的 5 条 2027 节日**同上。
4. 公历 12 条：`festivalsOn('2026-01-01', includeLunar: true)` 命中 `new_year`；`includeLunar: false` 时**不**命中任何农历/节气 key
   （清明 `2026-04-05` 在 `includeLunar: false` 下不返回 `qingming_festival`）。
5. `disabledKeys` 剔除生效：传入 `{'new_year'}` ⇒ `2026-01-01` 不再命中 `new_year`。
6. `nextOccurrence('spring_festival', '2026-03-01')` == `'2027-02-06'`；
   `nextOccurrence('new_year', '2026-01-01')` == `'2026-01-01'`（当天即命中）；
   `nextOccurrence('chuxi', '2026-01-01')` == `'2027-02-05'`。
7. 越界：`solarToLunar(1899, 1, 1)` 抛 `ArgumentError`；`festivalsOn('1900-01-01', ...)` 返回空列表。

`packages/core_data/test/b94_contact_event_test.dart` 至少覆盖：

1. `upsertFromContact` 同一 `(contact_key, event_type)` 调两次 ⇒ **仍只有 1 行**，且 `month/day/year` 被更新。
2. `upsertFromContact` **不覆盖**已设的 `notify_pc` / `notify_mobile` / `remind_minute`。
3. 软删后再导入 ⇒ 复活**同一行**（行数不变、`deleted_at` 清空），不产生新行（UNIQUE 约束不炸）。
4. `listForMonthDay(month, day)` 命中年内重复（`year = null`）与指定年份的行；`listForMonth` 只返回该月。
5. `setReminder` 改开关与时刻；`remindMinute = 1500` 抛 `ArgumentError`。
6. `upsertFromContact` 传非法 `eventType` / `month` / `day` 抛 `ArgumentError`。
7. `FestivalPrefRepository`：无行 ⇒ `disabledKeys()` 为空；`setEnabled(k,false)` ⇒ 出现在 `disabledKeys()`；
   `setEnabled(k,true)` ⇒ 消失；`setAll` 批量生效。
8. **鉴别力自证（R5）**：每个测试组至少一条**能判红的红样本**，例如
   ① 把 `upsertFromContact` 改成「每次 INSERT」⇒ 判据 1 必红；
   ② 把农历表某一年的压缩值改错 ⇒ A6.1 锚点必红；
   ③ 把 `festivalsOn` 的 `includeLunar` 判断去掉 ⇒ 判据 4 必红。
   回报里贴出**红样本**与**恢复后绿样本**两份日志（落盘到 `reports/` 下由控制器指定的目录，或回报正文给指针）。

### 5.2 静态与既有基线

- `dart analyze`（`packages/core_data` / `packages/core_db` / `packages/core_domain` 三个目录，**进程内设镜像**）⇒ 逐字 `No issues found!`。
- `dart test`（三个包各一次）⇒ **全绿**；把**跑前**用例数与**跑后**用例数都写进回报
  （控制器要按真实数字对齐门禁期望值，**不得**沿用旧基线）。
- `packages/core_sync` **零改动**（用 `git status` 自证）。
- `apps/**` **零改动**（用 `git status` 自证）。

### 5.3 迁移验证

- 必须有一条测试证明：**已有 v13 库**升级到 v14 后，两张新表存在、可写入、可回读；
  以及**全新建库**（`from = 0`）路径也正常。

---

## 6. 回报格式（worker → 控制器）

1. 改了什么：逐文件一句 + **所有新增/变更的公开 API 最终签名**（W2 要照着写码，签名必须逐字可用）。
2. `git status --porcelain=v1 -uall` 全文。
3. 测试：三个包各自的跑前/跑后用例数、失败数、`dart analyze` 原文（stdout+stderr 落盘路径）。
4. 鉴别力：红样本命令 + 关键输出 + 恢复后绿样本输出。
5. **农历表实现说明**：用了哪张表、覆盖区间、除夕/闰月怎么处理；与 A6 真值**不一致的条目逐条列出**（无差异就写「与 A6 真值全部一致」）。
6. `FlutterLogRepositories` 里两个新入口的最终属性名与类型。
7. 未做 / 未验证 / 风险。
