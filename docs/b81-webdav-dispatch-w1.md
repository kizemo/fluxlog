# B81-W1 派工书 · schema v12（重建 `sync_peer` + 4 新列）

> **合同性质**：本文件是本棒**唯一实现契约**。与 `docs\b81-webdav-plan.md` 冲突时以**用户当轮决定 > 派工书 > 计划正文**为准（`AGENTS.md` §6）；worker **不得自行扩大范围**。
> 上游真源：`docs\b81-webdav-plan.md` §3.3 / §4.7 / §5（W1 行）＋ `docs\b81-webdav-decisions.md`。
> **上游真源（必读，按顺序）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 铁律 **R1 / R2 / R4 / R5 / R6**（尤其 R1 写集纪律、R2 门禁硬判据、R5 证据纪律）
> 2. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-plan.md` §3.3（硬约束 C1/C2/C3/C4）、§4.7、§5 的 W1 行
> 3. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-decisions.md` §2（Q1–Q5 裁决）、§3 写集表
> 4. `F:\soft\00selfmade\fluxlog\packages\core_db\test\schema_consistency_test.dart`（**全文**，含 v4/v8/v9/v11 列白名单与 v11 具名约束白名单机制）

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B81 · WebDAV** 第 1 棒（W1） |
| 写集（唯一拥有者，**只许写这三处 + 一处白名单追加**） | `packages\core_db\lib\src\tables.dart`；`packages\core_db\lib\src\migrations.dart`；`packages\core_db\test\b81_webdav_schema_test.dart`（新建）；`packages\core_db\test\schema_consistency_test.dart`（**仅追加 v12 白名单**，见 §3.4） |
| 上游 | 无（W1 是链首） |
| 下游 | W3（配对通道感知）、W4（引擎双通道）依赖本棒产物 |
| 模型 / effort | 由派工会话按 R8 显式指定 |

## 1. 目标

把 `core_db` 的 schema 从 **v11 抬到 v12**，让 `sync_peer` 能承载 WebDAV 通道：

| # | 改动 | 具体要求 |
|---|---|---|
| 1 | **CHECK 放宽** | `sync_peer_transport_check` 的取值集合从 `('lan')` 放宽为 `('lan','webdav')` |
| 2 | **UNIQUE 放宽** | `UNIQUE (machine_code)` → `UNIQUE (machine_code, transport)`（同一台机器在 LAN 与 WebDAV 各有一条对端记录） |
| 3 | **新增 4 列**（纯加列） | `endpoint` TEXT NOT NULL DEFAULT `''`（WebDAV 根 URL）；`remote_user` TEXT NOT NULL DEFAULT `''`（账号）；`remote_secret` BLOB **可空**（账号口令密文）；`remote_secret_salt` BLOB **可空**（口令密文派生盐） |
| 4 | **版本号 +1 + 迁移分支** | `currentSchemaVersion` 11 → **12**；新增 v12 升级分支 |

> **默认值口径**：4 列默认值一律取「未配置」语义（空串 / NULL），**不影响任何现有 LAN 用户**（`transport` 默认仍为 `'lan'`）。

## 2. 硬约束（实现时必须正面处理，不得绕开）

- **C1 / C2（不可绕开）**：`transport` 的 CHECK 与 `machine_code` 的 UNIQUE 都是**表级约束**，SQLite **不支持** ALTER 追加/修改约束（`migrations.dart` 头部注释已写明）⇒ **必须重建表**。drift 侧走 `Migrator.alterTable(TableMigration(..., newConstraints: [...]))`（建临时表 → 拷数据 → 换名）路线。
- **不得**原地改既有迁移分支（v2–v11 的既有断言与白名单**一字不动**）。
- **升级失败必须中止**，不允许半途升级（drift 迁移失败即抛）。
- **回退路径**：SQLite 无 down migration ⇒ 回退 = 恢复快照（沿用 `migrations.dart` 头部既定策略），**本棒不做 down migration**。
- **`docs\schema_v1.sql` 是 FROZEN 的 v1 权威 DDL —— 本棒不得修改它一个字。**
- 新旧库必须**逐项一致**：`schema_consistency_test.dart` 会比对「全新库（onCreate 生成）」与「从 v11 升级的库」；重建分支产出的表定义必须与 `tables.dart` 生成的**逐字等价**，**具名约束的名字也要一致**（含 §3.4 的约束改名）。

## 3. 逐条交付要求

### 3.1 `packages\core_db\lib\src\tables.dart`

- `SyncPeer` 表：4 个新列按 §1 第 3 行落地（`remote_secret` / `remote_secret_salt` **可空**；`endpoint` / `remote_user` NOT NULL + 空串默认值）。
- `customConstraints` 改为：
  - CHECK：`CHECK (transport IN ('lan','webdav'))`
  - UNIQUE：改为 `UNIQUE (machine_code, transport)`，**约束名必须换新名**（建议 `sync_peer_machine_code_transport_unique`），**旧名 `sync_peer_machine_code_unique` 不再出现**（旧名若留在库里 = v11→v12 升级后与新建库结构不一致 ⇒ 一致性测试会红）。
- 每个新列写注释（与既有列同款中文注释体例）。

### 3.2 `packages\core_db\lib\src\migrations.dart`

- `currentSchemaVersion` → `12`；头部注释补 v12 一行（与 v2–v11 同款体例：`schema v12 = v11 + sync_peer 的 CHECK/UNIQUE 放宽 + 4 列`）。
- 新增 v12 升级分支：**重建 `sync_peer`**（`alterTable` + `newConstraints`），拷贝既有行（`transport` 默认 `'lan'` 的老行原样保留），并保证 4 个新列在既有行上取默认值。
- 若 `alterTable`/`newConstraints` 在本仓 drift 版本（`drift: ^2.35.0`）下不可用 ⇒ 允许**等价实现**（建 `sync_peer_v12` 临时表 → `INSERT INTO ... SELECT` → 换名 + 重建索引），但**结果必须与 `tables.dart` 生成的 DDL 逐字等价**（约束名、列顺序、默认值都要对得上）。**先实测再选路线，不要臆断 API。**

### 3.3 `packages\core_db\test\b81_webdav_schema_test.dart`（新建）

至少 5 条用例，且**每条都要有可辨别的触发路径**（不许只断言「0 命中」）：

1. 写入 `transport='webdav'` 的对端行 ⇒ **成功**（新版 CHECK 生效）。
2. 写入 `transport='ftp'` ⇒ **失败**（CHECK 拒绝，异常可辨）。
3. 同 `machine_code` + 不同 `transport`（`'lan'` 与 `'webdav'`）⇒ **两条共存**（新 UNIQUE 生效）。
4. 同 `machine_code` + 同 `transport` ⇒ **被拒**（UNIQUE 生效）。
5. 从 **v11 库升级到 v12** 的既有行：原行 `transport='lan'` 保留；4 个新列取默认值（`''`/NULL）。

> 第 5 条的建库方式：沿用 `packages\core_db\test\migration_test.dart` / `b69_sync_schema_test.dart` 里**已有的**「造旧版库再升级」写法（先读这两个文件，复用其夹具，**不要另起炉灶**）。

### 3.4 `packages\core_db\test\schema_consistency_test.dart`（**仅追加 v12 白名单**）

该测试的既有机制：**精确白名单 ≠ 放宽比较**（先断言「drift 列数 == v1 列数 + 白名单长度」，再按名摘掉白名单后逐项比对；未登记的多余列/缺失列/改类型一律报红）。因此：

- 把 `sync_peer` 的 4 个新列**登记进既有的列白名单机制**（沿用该文件里 v4/v8/v9/v11 的登记体例，**新增一条 v12 登记**）。
- 把 v12 的**具名约束变化**登记进既有的具名约束白名单机制（若该机制只登记「v1 没有、drift 有」的约束名，则按其体例登记 v12 的新约束名，并同步处理「旧名不再存在」的比对口径）。
- **只允许追加登记**，**不得**放宽比较逻辑、不得改既有断言的期望值。

> 若你发现该机制无法表达「约束名被替换（旧的没了、新的有了）」⇒ **不要自行放宽比较**，把该缺口**原样报告给控制器**，由控制器裁决后再改。

## 4. 硬判据（必须实测并把输出贴进报告）

1. `dart analyze`（`packages\core_db`）⇒ **逐字** `No issues found!`（error / warning / **info** 全 0，不许用「数关键词」代替）。
2. `dart test`（`packages\core_db` 全量）⇒ **退出码 0**，且**既有用例逐条不删不改**（只增不改）。报告里写清：既有总数 + 本棒真实新增条数。
3. `schema_consistency_test.dart` **绿**（新建库 ≡ v11 升级库 ≡ schema_v1.sql + 白名单口径）。
4. Dart 源：**LF 换行、无 BOM**、无 `print(`（R2 的 Dart 源判据）。
5. **越界比对**：本棒只动了写集表里的文件 ⇒ `git status --porcelain -uall` 的改动**必须全部落在写集内**（不得出现 `apps\` / `packages\core_sync\` / 门禁脚本 / 版本号 的任何改动）。

> **注意**：跑 Dart 门前先设镜像（AGENTS.md §2 R2）：
> `$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
> `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` / `& 'F:\soft\flutter\flutter\bin\dart.bat' test`（工作目录 = `packages\core_db`）

## 5. 不做清单（**越界即违规**）

- ❌ 不碰 `packages\core_sync\**`、`packages\core_data\**`、`apps\**`。
- ❌ 不改 `docs\schema_v1.sql`（FROZEN）。
- ❌ 不改 v2–v11 的既有迁移分支与既有测试断言。
- ❌ 不做 down migration。
- ❌ 不改版本号（`pubspec.yaml` / `app_version.dart`）、不写 git（commit / push / tag 一律不做）。
- ❌ 不新增依赖（`packages\core_db\pubspec.yaml` 不动）。
- ❌ 不改门禁脚本（`reports\task51-gate.ps1` 的 `$expect` 由 W7 统一登记）。
- ❌ 不自造「顺手优化」（不改既有命名、不重构无关代码、不加无关注释）。

## 6. 报告格式（回给控制器，**必须落盘**到 `packages\core_db\test\` 同目录或 `docs\` 由控制器指定）

1. 改了哪些文件、每个文件改了什么（逐条，含约束名与列名的**逐字**取值）。
2. `dart analyze` / `dart test` 的**实测输出**（逐字）与用例计数。
3. 一致性测试如何满足（白名单登记了哪几项、逐字）。
4. **诚实边界**：哪些没做、哪些未验证（如有）。
5. 遗留问题 / 需要控制器裁决的点（如 §3.4 的缺口）。
