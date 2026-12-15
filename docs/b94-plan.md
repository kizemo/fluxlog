# B94 计划：节日/农历 + 通讯录纪念日 + 发版 1.2.23

> 批次：**B94**（2026-12-15 用户当轮亲列 2 条）
> ① 授权：commit push、升级版本号、打包发版 PC 版与安卓版、优化 GitHub README。
> ② 产品需求：日历格加高 + 日期下方加节日（中文版同时加农历节日）；安卓版导入手机通讯录联系人生日/纪念日、导入后在日历显示、可设置是否在 PC 端和手机端弹提醒、可设提醒时刻；设置中新增节日设置页（中文版含农历节日），默认全部勾选、可取消勾选。
>
> 上游权威文档：`AGENTS.md`、docs\handoff-b93-20261215.md、docs\b81-ledger.md §48
> 控制器写集：`docs\` `reports\` `tools\` `AGENTS.md`、仓库根 `README.md`。**`apps\**` 与 `packages\**` 只能由 worker 子会话改（R1）**。

---

## 0. 现状快照（2026-12-15 盘上回读，非凭记忆）

| 项 | 值 |
|---|---|
| HEAD | `7bb3ee0b87c0f6f045f1691f156e18557be5e7bf` |
| 工作树 | 85 个改动路径（B93 未提交成果，本棒在其上叠加） |
| 已发布版本 | **1.2.22**（GitHub Release + 站内 `aiec.fun` 双通道） |
| 版本真源 | `apps\desktop\pubspec.yaml:11` = `version: 1.2.22+20`；`apps\desktop\lib\src\app_version.dart` = `kAppVersion='1.2.22'` / `kAppBuildNumber='20'` |
| `release\` 顶层 | `fluxlog-Setup-1.2.22.exe`（23,619,914 B / sha16 `A6A8EC9840D56D95`）、`fluxlog-android-1.2.22-arm64.apk`（42,180,033 B / sha16 `68B1DEC50C3DC800`） |
| 站内 | `version.json` = 1.2.22 |
| 本棒目标版本 | **1.2.23 +21**（营销号 +1、构建号 +1） |

本棒开工时 `apps\**` / `packages\**` **零改动**（R1 合规），全部成果待本棒 worker 落地。

---

## 1. 目标

1. 日历月视图**格高从 48/56/64 提高到 68/76/84**，日期下方新增两行副文本：**节日行** + **联系人纪念日行**。
2. 节日引擎：公历 12 条 + 农历/节气 13 条 = **25 条**；**农历仅中文态显示**，英文态只显示公历节日。
3. 通讯录纪念日：安卓端读取系统通讯录的生日/纪念日 → 落库 → **PC 日历可见**；每条可独立设置 **PC 端提醒** / **手机端提醒** 开关与**提醒时刻（分钟，0..1439）**。
4. 设置页新增两个 tab：**节日设置**（25 条，默认全勾选，可取消）与 **联系人纪念日**（导入入口 + 列表 + 双端提醒开关 + 提醒时刻）。
5. 本棒成果随 **1.2.23** 一次发版（PC 安装包 + 安卓 arm64 APK + GitHub Release + 站内 `aiec.fun`），并优化 GitHub README。

---

## 2. 范围与不做项

**做**：上列 5 条。

**不做（明写，避免 worker 越界）**：
- 不做农历的「宜忌/排班/八字」等延伸功能；农历只用于节日日期换算。
- 不扩 `reminder` 表的 `target_type` 取值（守 B90 裁决），不改 `plan_item.source_type` 的冻结五值 CHECK。
- 不新增任何第三方依赖（农历算法自实现；联系人读取用 Android 原生 API + 自建 MethodChannel）。
- 不做移动端日历（现状移动端无日历实现）：「导入后在日历显示」落在 **PC 日历**；移动端承担**导入**与**提醒设置**职责。
- 不动 `apps\desktop\lib\src\providers.dart`（B93 建立的 R1 护栏）：新 provider 放新文件。
- 不顺手修 `sortPlanItemsForDisplay` 生产零调用（疑似注释与实现不一致）——**本棒只登记，不处理**。
- 不做公历节日的提醒（用户只要求节日在日历显示 + 可勾选）。

---

## 3. 设计决策（D1–D11）

| # | 决策 | 理由 |
|---|---|---|
| **D1** | 农历 + 节日定义放 **新文件 `packages\core_data\lib\src\festivals.dart`**（纯 Dart、零新依赖）：1900–2100 经典农历表 + 节气分钟偏移算法。 | packages 不碰 UI 与文案；农历表是纯算法，可单测 |
| **D2** | 节日 **25 条**：公历 12 条（元旦/情人节/妇女节/植树节/愚人节/劳动节/青年节/儿童节/教师节/国庆节/平安夜/圣诞节，**双语态都显示**）+ 农历/节气 13 条（春节/元宵/龙抬头/端午/七夕/中元/中秋/重阳/腊八/小年/除夕/清明/冬至，**仅中文态显示**）。 | 用户原话「中文版本同时添加农历节日」⇒ 农历节日在英文态不显示；但 l10n 的 En mixin **仍必须实现** getter（否则 l10n 计数断言红） |
| **D3** | 节日开关落 **新表 `festival_pref`**（`key` 唯一 + `enabled` + 同步列），登记进 `oplog_writer.dart` 的 `syncedTables`。**无行 = 该节日启用（默认全勾选）**；取消勾选写 `enabled=0` 行，重新勾选改回 `enabled=1`（不用软删，避免 UNIQUE 冲突）。 | 「默认全部勾选」用「无行即启用」实现，不种 25 行种子数据；PC/手机共享同一开关 |
| **D4** | 联系人纪念日落 **新表 `contact_event`**（`id`/`contact_key`/`contact_name`/`event_type`/`month`/`day`/`year`可空/`notify_pc`/`notify_mobile`/`remind_minute`可空/`source_ref` + 同步列），**UNIQUE(`contact_key`,`event_type`)** ⇒ 重复导入走 upsert 而非重复行。同样进 `syncedTables`（PC 靠同步拿到手机导入的数据）。 | 导入幂等；PC 无需手机在场 |
| **D5** | 提醒走**独立路径**，不扩 `reminder` 表 target 类型：`ContactEventRepository` 取当日到期事件 + `reminder_scheduler.dart` 增补。PC 气泡复用 `com.fluxlog.app/pc_notify`（载荷 `{title, body}`），移动排期复用 `com.fluxlog.app/notify`（载荷 `{id, atMs, title, body}`）——**两者载荷已足够承载联系人事件，无需改 Kotlin**。 | 守 B90 裁决；已核实两侧通道载荷通用 |
| **D6** | 格高 `calendarCellExtent` **48/56/64 → 68/76/84**（+20）；格内新增两行副文本，`maxLines:1` + 省略号，**必须显式给行高**（`height: 1` 之类）否则撑破固定格高。节日为**纯函数**计算（不碰受保护的 `providers.dart`）；联系人事件走**新文件 `apps\desktop\lib\src\providers_contacts.dart`**。 | 紧凑档 48px 已接近饱和（14 日号 + 2 批注线 + 11 脊线 + padding），两行副文本须重算排版预算 |
| **D7** | 安卓新通道 `com.fluxlog.app/contacts`（方法 `readEvents`），运行时申请 `READ_CONTACTS`；读 `ContactsContract.CommonDataKinds.Event`（`TYPE_BIRTHDAY=3` / `TYPE_ANNIVERSARY=4`），`START_DATE` 兼容 `1990-05-01` / `--05-01` / 缺年份；Manifest 增 `READ_CONTACTS` 权限。 | 用原生 API + 自建 MethodChannel，不引插件 |
| **D8** | 移动端在 `mobile_more_tab.dart` 加「联系人纪念日」入口（导入 + 每条双端提醒开关 + 提醒时刻）与「节日设置」入口；移动端文案走 `mobile_strings.dart`（W2 独占 `lib\src\mobile\**`）。 | 移动端无日历，职责分工为「导入 + 提醒设置」 |
| **D9** | 设置页新增两个 tab：`festival`、`contacts`（PC 与移动都有；PC 设置页为单页 + chips 切标签，新 tab 要改 4 处：`kTabIds`、chips、内容分支、l10n）。 | 现有设置页结构决定的最小改动路径 |
| **D10** | **先落地 B94 功能、再一次性发版 1.2.23+21**（包内含 B93 + B94 全部成果）。 | 新功能必须随包可用；一次发版同时满足「授权发版」与「新功能可用」两个意图 |
| **D11** | **不新增第三方依赖**；不扩 `reminder` target 类型；不删文件（归档一律改名）。 | 守 R3/R4 与既有依赖面 |

---

## 4. 任务分解与写集表（写集互斥）

| Worker | 范围 | 写集（唯一允许改动的路径） | 依赖 |
|---|---|---|---|
| **W1** | packages：schema v14 + 两张新表 + 实体 + 仓储 + 农历/节日引擎 | `packages\core_db\**`、`packages\core_data\**`、`packages\core_domain\**` | 无 |
| **W3** | 安卓通讯录通道（Kotlin + Manifest + 权限） | `apps\desktop\android\**` | 无（与 W1 并行） |
| **W2** | 桌面 Dart 全部：PC 日历格 + 两个设置 tab + l10n + 移动端两页 + 提醒排期 + 新 provider | `apps\desktop\lib\**`、`apps\desktop\test\**` | W1 的 API（契约已写死在派工书里，可并行写码）；W3 的通道契约（同样写死） |
| **W1b** | core_db 追写死常量：`currentSchemaVersion` 13→14、用户表 25→27、`syncedTables` 14→16、`allTables` 20→22，并把 `sync_conflict_entity_table_check` 的 CHECK 白名单 14→16 | `packages\core_db\lib\src\tables.dart` + 11 个 `packages\core_db\test\*.dart` | W1 收工后（W1 留的 39 条 core_db 红是 W1b 的靶子） |
| **W4** | 抬版本到 1.2.23+21 | `apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\app_version.dart`、`apps\desktop\lib\src\l10n\parts\about.dart`、`apps\desktop\test\task46_font_version_test.dart`、`b37_learning_display_test.dart`、`b38_learning_alignment_test.dart`、`b43_learning_seed_test.dart`（**不含** `app_update_service_test.dart`：其中 `'1.2.22'` 是版本比较夹具，不是应用版本断言） | **严格在 W2 收工后**开工（`apps\desktop\test\**` 与 W2 有交集 ⇒ 串行，不并发） |

**护栏**：`apps\desktop\lib\src\providers.dart` **任何 worker 都不许改**。若最终必须改，由控制器在写集表显式追加一行并留档（R1 补充护栏）。

**派工书**：`docs\b94-dispatch-w1-core.md`、`docs\b94-dispatch-w1b-core-db-constants.md`、`docs\b94-dispatch-w2-desktop.md`、`docs\b94-dispatch-w3-android.md`、`docs\b94-dispatch-w4-release.md`。

**模型（R8）**：所有 worker 显式指定 `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`，effort 显式给 `max`。

---

## 5. 验收判据（控制器亲跑）

| 门禁 | 期望 |
|---|---|
| `flutter analyze`（apps\desktop） | 逐字 `No issues found!` |
| desktop 全量测试 | **1906**（B93 的 1879 + W2 新增 27；控制器亲跑 `-ExpectDesktopTests 1906` 通过） |
| `packages\core_data` / `core_db` / `core_domain` / `core_sync` | **487 / 238 / 110 / 177**（core_data 由 443 升到 487 = W1 新增 44；core_db 由 199 升到 238 = W1b 修掉 39 条红） |
| l10n 计数断言 | `test\l10n_base_test.dart:36`（**1004**）、`:37`（**1004**）、`:156`（**1088**）三处同步 +41（N = W2 新增 getter 数，盘上已核实） |
| 越界比对 | `VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` |
| 站内版本一致性 | 站内 `version.json` 与 `release\` 包版本一致（门禁自动项） |
| 分发 | `release\` 顶层 exe 计数 = 1（R3） |

**红线**：760 宽英文态余量 ≥ 1.00 px（`test\b14_tab_scale_test.dart`）——加高格行/加长文案后必须重跑，**不得放宽阈值**。

**鉴别力自证（R5）**：每个 worker 至少提供一条**红样本**（改坏实现 → 判据必红）＋恢复后绿样本日志。

---

## 6. 风险与已知坑

| # | 风险 | 对策 |
|---|---|---|
| 1 | 紧凑档 48px 已近饱和，加两行副文本会撑破固定格高 | 显式行高；新增单测断言「紧凑档 68px 下文本不溢出」；真机看帧 |
| 2 | 760 宽英文态余量 ≥ 1.00px 红线 | 不放宽阈值；新文案在英文态也要有短版本 |
| 3 | l10n 计数三处漏改即红 | 派工书写死「N 必须回报」；W2 回报前自查三处 |
| 4 | 门禁第 1 轮大概率红（`OUT_OF_SET` / `PACKAGES_TOUCHED` 未登记 + 期望值过期） | 先跑一轮拿 `OUT_OF_SET_PATH` 列表，**精确**登记进 `reports\task51-gate.ps1` 的 `$patterns` 与 `$pkgAllowed` **两处**，再复跑（坑 254） |
| 5 | 构建与测试必须串行（坑 256：`flutter build` 与门禁并发会被原生 dll 文件锁打死） | W3 的 APK 编译在 W3 收尾时单独跑；控制器门禁在全部 worker 收工后跑 |
| 6 | 跑全量前门禁脚本自己 `Move-Item` 挪走 `apps\desktop\build\test_cache\build` | 不手工挪目录（坑 246） |
| 7 | 华为真机 `adb install` 被「风险提示」弹窗阻塞（坑 257）；点完成会跳华为浏览器（坑 258）；抓帧可能抓到安装页（坑 259）；`SendKeys` 对该 app 无效（坑 260） | 放行弹窗用 `input tap`；文本输入用 `SendInput` + `KEYEVENTF_UNICODE`；截图走 `ProcessStartInfo` + `CopyTo(MemoryStream)`（坑 263） |
| 8 | 安卓 release 包 `run-as` 不可用 | `J6_DB_FILE_PRESENT=SKIPPED`（B62 既有口径），按既有判据记 |
| 9 | 农历经典表单点错误会毁掉整年 | 强制 ≥20 个农历新年锚点 + 2026 全部 13 条 + 2027 5 条地面真值自测；真值优先于实现，不符先复核后回报 |
| 10 | 站内发布脚本写项目外 staging（`E:\办公文件\L1网站\fluxlog`） | 既有发布装置既定行为（B88 同款），不是新越界 |

---

## 7. 进度台账（**只有控制器能打勾**，R6）

- [x] W1 派工书落盘并派工
- [x] W3 派工书落盘并派工
- [x] W1 收工：schema v14 + 两表 + 农历引擎 + 包级单测绿
- [x] W3 收工：安卓通道实现 + APK 编译通过
- [x] W2 派工书落盘并派工
- [x] W2 收工：PC 日历格 + 两个设置 tab + 移动端两页 + l10n + 提醒排期
- [x] W4 派工并收工：版本抬到 1.2.23+21（7 个文件）
- [x] 控制器亲跑权威门禁：全绿 + 越界比对 0
- [x] 真机取证：PC 装机帧 + 安卓真机帧（含日历节日行 / 通讯录导入）
- [x] 构建：Windows release + 安装器 + arm64 APK
- [x] commit + push（英文 subject）+ annotated tag `v1.2.23`
- [x] GitHub Release `v1.2.23`（英文标题与说明）
- [x] 站内 `aiec.fun` 发布 + `version.json` 双份字节一致 + 公网回读
- [x] README 优化（英文）
- [x] 收口：`docs\b81-ledger.md` §49 + `docs\handoff-b94-*.md` + `AGENTS.md` §7.18 + 新坑登记 + `docs\schema_v1.sql` 补两张新表

> **schema_v1.sql 裁决（2026-12-15 控制器）**：`docs\schema_v1.sql` 是 **v1 FROZEN 参考件**（只列 14 张表），`packages\core_db\test\schema_consistency_test.dart` 对它有两条硬断言 —— ① 参考库表数 `expect(referenceTables.length, 14)`；② drift 减参考库的差集必须**恰好**等于 13 个表名（其中含 `festival_pref` / `contact_event`）。⇒ 往该文件补这两张表会把这两条断言直接打红（core_db 基线 238 破），且 AGENTS.md 第 6 节已把该文件登记为数据模型真源（FROZEN，14 表）。**裁决 = 不改 FROZEN 件**：v14 两张表的权威结构以 `packages\core_db\lib\src\tables.dart`（drift 定义）与迁移代码为准，本项按「**登记遗留**」结案（详见台账 49.11 节）。
