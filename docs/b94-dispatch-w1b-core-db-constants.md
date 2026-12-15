# B94 · W1b 派工书：core_db 写死常量追平 + sync_conflict CHECK 白名单扩容

> 契约优先级：本派工书 > 计划正文 > handoff。派工书是唯一实现契约。
> 控制器（root session）不得改 `apps\**` / `packages\**`（铁律 R1）；本任务全部落地由 worker 子会话完成。

---

## 0. 背景（为什么有这一棒）

B94 W1（schema v14 + `festival_pref` / `contact_event` 两表 + 农历/节日引擎）已完成并终态，
但它把 `packages\core_db` 的**生产代码**抬到了 v14，生产代码正确，**测试代码**仍写死 v13 时代的数字：

- `currentSchemaVersion` 由 13 → **14**
- 用户表总数由 25 → **27**
- `syncedTables` 由 14 → **16**
- `allTables`（= syncedTables + localOnlyTables + oplog）由 20 → **22**

⇒ `packages\core_db` 当前 **39 条红**，全部是写死数字对不上，**零条是产品逻辑缺陷**。

**但同批另有一处真缺陷**（不是数字问题）：`packages\core_db\lib\src\tables.dart` 的
`sync_conflict` 表 `customConstraints` 里，`sync_conflict_entity_table_check` 这个 CHECK 约束
的白名单只列了 **14 张**同步表，没有 `festival_pref` / `contact_event`。
⇒ 将来同步冲突落库时，新两表的冲突行会被 SQLite **直接拒绝**（CHECK 违约）。
本任务必须一并修掉。

---

## 1. 写集表（独占，逐条）

**允许修改（且仅允许修改）以下 12 个文件**：

| # | 路径 | 改动性质 |
|---|---|---|
| 1 | `packages\core_db\lib\src\tables.dart` | CHECK 白名单 14→16 + 注释 |
| 2 | `packages\core_db\test\b44_origin_ref_migration_test.dart` | 数字追平 |
| 3 | `packages\core_db\test\b69_sync_schema_test.dart` | 数字追平 |
| 4 | `packages\core_db\test\b79_reminder_notify_migration_test.dart` | 数字追平 |
| 5 | `packages\core_db\test\b81_webdav_schema_test.dart` | 数字追平 |
| 6 | `packages\core_db\test\b90_schema_v13_migration_test.dart` | 数字追平 |
| 7 | `packages\core_db\test\habit_v8_frequency_test.dart` | 数字追平 |
| 8 | `packages\core_db\test\learning_v4_migration_test.dart` | 数字追平 |
| 9 | `packages\core_db\test\learning_v6_migration_test.dart` | 数字追平 |
| 10 | `packages\core_db\test\learning_v7_split_test.dart` | 数字追平 |
| 11 | `packages\core_db\test\migration_test.dart` | 数字追平 |
| 12 | `packages\core_db\test\oplog_writer_test.dart` | 数字追平 + 白名单列表补两项 |

**严禁触碰**（越界即判 `VIOLATIONS > 0`）：

- `packages\core_db\lib\src\migrations.dart`、`connection.dart`、`connection.g.dart`、`oplog_writer.dart`
  —— 这些是 W1 已交付并由控制器验收过的产物，W1b **只读**，不得改。
- `packages\core_db\lib\src\tables.dart` 的**任何其它部分**（除 §2.1 点名的两处注释 + CHECK 字符串）。
- `packages\core_db\test\schema_consistency_test.dart` —— W1 已改过，本任务无需再动。
- `packages\core_data\**`、`packages\core_domain\**`、`packages\core_sync\**`
- `apps\**`（整个 desktop 应用，含 `apps\desktop\lib\**`、`apps\desktop\test\**`、`apps\desktop\android\**`）
- `docs\**`、`reports\**`、`tools\**`、`AGENTS.md`、根 `README*.md`

> W1b 与 W2（桌面 Dart）写集**零交集**，可并行跑。

---

## 2. 精确修改清单（控制器已逐行盘上回读，行号为 2026-12-15 盘上事实）

### 2.1 `packages\core_db\lib\src\tables.dart`（唯一的功能性修复）

- **L1815** 注释：`/// 冲突字段所属的实体表名；只允许 14 张同步表。` → 「16 张同步表」。
- **L1860** 注释：`/// 具名约束（v10 新增）：\`entity_table\` 只允许 14 张同步表。` → 「16 张同步表」。
- **L1866–1870** CHECK 约束字符串末尾追加两个表名。当前：

  ```dart
  'CONSTRAINT sync_conflict_entity_table_check '
      "CHECK (entity_table IN ('settings','day_log','plan_item','todo',"
      "'habit','habit_checkin','project','project_milestone',"
      "'project_increment','reminder','recurring_task',"
      "'recurring_occurrence','goal','goal_link'))",
  ```

  改为在 `'goal_link'` 之后追加 `'festival_pref','contact_event'`（保持**字母序**以外的
  **与 `oplog_writer.dart` 中 `syncedTables` 相同的追加序**即可，即排在末尾）：

  ```dart
      "'recurring_occurrence','goal','goal_link',"
      "'festival_pref','contact_event'))",
  ```

  字符串拼接后的最终 SQL 必须仍是**一个**合法 CHECK 子句（注意括号数：开 1、闭 1）。

- **生成文件检查（必做）**：先查 `packages\core_db\lib\src\connection.g.dart` 是否内嵌了
  `sync_conflict_entity_table_check` 或 `entity_table IN`：

  ```powershell
  Select-String -Path 'F:\soft\00selfmade\fluxlog\packages\core_db\lib\src\connection.g.dart' -Pattern 'sync_conflict_entity_table_check|entity_table IN'
  ```

  - 若**有命中**（约束字符串被生成进了 `.g.dart`）⇒ **禁止手改生成文件**，必须重新生成：
    在 `packages\core_db` 目录用 `Start-Process -FilePath '<flutter>\bin\dart.bat' -ArgumentList 'run','build_runner','build' -WorkingDirectory 'F:\soft\00selfmade\fluxlog\packages\core_db' -NoNewWindow -Wait -PassThru`（**不要 `Set-Location`**），退出码须为 0；生成后再确认 `connection.g.dart` 里已含新表名。
    注意坑：`build_runner build --delete-conflicting-outputs` 曾**首次静默失败**，裸 `build_runner build` 才 OK；连续 `Start-Process dart` 循环会整片退出 `0xC0000142`，**必须单包逐个跑**，两次之间 `Start-Sleep`。
  - 若**无命中**（约束只在运行时由 schema 生成）⇒ **不需要**重新生成 `connection.g.dart`，也不许碰它。

### 2.2 `test\b44_origin_ref_migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 27 | `test('版本常量 = 13，v9 只登记 plan_item.origin_ref', …)` | 13 → 14 |
| 28 | `expect(currentSchemaVersion, 13);` | → `expect(currentSchemaVersion, 14);` |
| 32 | `test('空库：user_version = 13，plan_item 末列是 origin_ref（可空 TEXT）', …)` | 13 → 14 |
| 50 | `expect(version, 13);` | → 14 |
| 67 | `expect(version, 13, reason: '升级后 user_version 必须落到 13');` | → 14（reason 文案同步改 14） |

### 2.3 `test\b69_sync_schema_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 29 | `test('currentSchemaVersion = 13，v10 实体集合是 2 表 + 3 索引', …)` | 13 → 14 |
| 30 | `expect(currentSchemaVersion, 13);` | → 14 |
| 53 | `test('升级后 user_version = 13', …)` | → 14 |
| 54 | `expect(await _userVersion(db), 13);` | → 14 |
| 154 | `test('幂等重开：第二次打开不再迁移，user_version 仍为 13', …)` | → 14 |
| 157 | `expect(await _userVersion(again), 13);` | → 14 |

> **不要动**：L158 `expect((await _tableInfo(again, 'sync_peer')).length, 20);` —— 这是 `sync_peer`
> 的**列数**（v11 16 列 + v12 4 列），与 v14 新表无关，**保持 20**。

### 2.4 `test\b79_reminder_notify_migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 27 | `test('版本常量 = 13，v12 只登记 reminder 的两列', …)` | 13 → 14 |
| 28 | `expect(currentSchemaVersion, 13);` | → 14 |
| 32 | `test('空库：user_version = 13，reminder 末两列是 notify_pc / notify_mobile', …)` | → 14 |
| 37 | `expect(await _userVersion(db), 13);` | → 14 |
| 72 | `reason: '升级后 user_version 必须落到 13',` | → 14 |
| 113 | `expect(await _userVersion(db), 13);` | → 14 |

### 2.5 `test\b81_webdav_schema_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 30 | `test('currentSchemaVersion = 13，v12 增量列是 4 个', …)` | 13 → 14 |
| 31 | `expect(currentSchemaVersion, 13);` | → 14 |
| 224 | `test('升级后 user_version = 13，老行保留且 4 个新列取默认值', …)` | → 14 |
| 225 | `expect(await _userVersion(db), 13);` | → 14 |

> **不要动**：L55 / L228 的 `hasLength(20)` —— 那是 `sync_peer` 列数，与 v14 无关。
> L9 注释里提到「currentSchemaVersion 不是 13」——属说明性注释，可一并改为 14（不改也不判错）。

### 2.6 `test\b90_schema_v13_migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 30 | `test('currentSchemaVersion = 13', …)` | → `test('currentSchemaVersion = 14', …)` |
| 31 | `expect(currentSchemaVersion, 13);` | → 14 |
| 148 | `test('升级后 user_version = 13，两表列数 16 / 11 且新列在表尾', …)` | → 14 |
| 149 | `expect(await _userVersion(db), 13);` | → 14 |
| 268 | `expect(await _userVersion(db), 13);` | → 14 |
| 299 | `expect(await _userVersion(again), 13);` | → 14 |

> L11 注释提到「currentSchemaVersion 不是 13」——属说明性注释，可一并改为 14。
> L77 / L96 / L152 / L160 / L270 / L300 / L301 的 `hasLength(16)` / `hasLength(11)` 是
> `recurring_task` / `learning_plan` 的**列数**，与 v14 无关，**一律不动**。

### 2.7 `test\habit_v8_frequency_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 44 | `test('currentSchemaVersion = 13', …)` | → 14 |
| 45 | `expect(currentSchemaVersion, 13);` | → 14 |
| 66 | `test('空库：表数仍是 25（v8 只加列，不加表）', …)` | 25 → 27（文案相应改） |
| 77 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 82 | `test('升级后 user_version = 13，两列存在且可空，…', …)` | → 14 |
| 93 | `expect(after.userVersion, 13, reason: '升级后 user_version 必须落到 13');` | → 14（reason 同步） |
| 176 | `expect(first.userVersion, 13);` | → 14 |
| 177 | `expect(second.userVersion, 13);` | → 14 |

> L86 / L178 / L197 的 `hasLength(19)` / `hasLength(21)` 是 `habit` **列数**，不动。

### 2.8 `test\learning_v4_migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 117 | `test('版本常量 = 13（v4 槽位已被 project_milestone.start_date 占用）', …)` | 13 → 14 |
| 118 | `expect(currentSchemaVersion, 13);` | → 14 |
| 325 | `expect(tables, hasLength(25), reason: 'v5 = 18 张旧表 + 5 张学习表，v10 再加 sync_peer / sync_conflict 2 张');` | → `hasLength(27)`；reason 文案补上 v14 的 2 张 |
| 395 | `(25, 4, 2, 105),` | → `(27, 4, 2, 105)`（**只改第一个数**，后三个 4/2/105 是分类/资料/分片数，不动） |
| 396 | `reason: '首次打开：25 表 + 4 分类 + 2 资料（100小词 + fluxlog必读）+ 105 分片',` | 「25 表」→「27 表」 |

### 2.9 `test\learning_v6_migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 72 | `test('currentSchemaVersion = 13', …)` | → 14 |
| 73 | `expect(currentSchemaVersion, 13);` | → 14 |
| 99 | `test('空库：表数仍是 25（v6 只加列，不加表）', …)` | 25 → 27 |
| 110 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 179 | `expect(after.userVersion, 13, reason: 'user_version 必须落 13');` | → 14（reason 同步） |
| 321 | `expect(second.userVersion, 13);` | → 14 |

> L319 / L339 的 `14`（learning_material 列数）不动。

### 2.10 `test\learning_v7_split_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 117 | `test('currentSchemaVersion = 13', …)` | → 14 |
| 118 | `expect(currentSchemaVersion, 13);` | → 14 |
| 121 | `test('空库开三次：100 小词 100 片 / 必读 5 片、全表 105、user_version = 13', …)` | → 14 |
| 181 | `expect(userVersion.data['user_version'], 13);` | → 14 |
| 235 | `test('表数仍是 25；learning_section 列数不变（v7 不加表不加列）', …)` | 25 → 27 |
| 246 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 442 | `test('升级后：user_version = 13；表数仍是 25', …)` | → 14 / 27 |
| 452 | `expect(userVersion.data['user_version'], 13);` | → 14 |
| 460 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 524 | `expect(second.userVersion, 13);` | → 14 |

### 2.11 `test\migration_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 21 | `expect(currentSchemaVersion, 13);` | → 14 |
| 74 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 110 | `expect(tables, hasLength(25));` | → `hasLength(27)` |
| 208 | `expect(tables, hasLength(25));` | → `hasLength(27)` |

> L119 / L141 / L217 / L225 的 `hasLength(2)` 是 v2/v3 专项老库的表数，**不动**。

### 2.12 `test\oplog_writer_test.dart`

| 行 | 现值 | 改为 |
|---|---|---|
| 27 | `test('syncedTables = 14 张同步表', …)` | → `16 张同步表` |
| 28 | `expect(syncedTables.length, 14);` | → `expect(syncedTables.length, 16);` |
| 31–48 | `containsAll(<String>[ … 'goal_link', ])` | 在 `'goal_link'` 之后追加 `'festival_pref',` 与 `'contact_event',`（`containsAll` 与顺序无关，但须**与 `oplog_writer.dart` 的 `syncedTables` 取值完全一致**，两个名字都要在） |
| 64 | `expect(allTables.length, 20);` | → `expect(allTables.length, 22);`（16 同步 + 5 本机 + oplog 自身） |
| 173 | `expect(await db.select(db.oplog).get(), hasLength(14));` | → `hasLength(16)`（循环遍历 `syncedTables`，现在 16 张 ⇒ 16 条 oplog） |

> L52–61 `localOnlyTables` 的 5 项（habit_score / sync_state / snapshot_meta / sync_peer / sync_conflict）**不动**。

---

## 3. 硬性规则

1. **只改数字与白名单**。不得弱化、删除、`skip`、`@Skip` 任何断言或用例；不得把 `expect(x, y)` 改成 `isNotNull`、
   `greaterThan` 之类；不得引入 `try/catch` 吞异常。
2. **不得改阈值语义**。上表里「不动」的条目必须原样保留。
3. **注释与 test 标题**里出现的版本号/表数，若属于本任务点名的行，一并改成新值（保持全文自洽）；
   不属于点名行的说明性注释可以不动。
4. **禁止手改生成文件**（`connection.g.dart`）。只允许用 `build_runner` 重新生成，且须先确认它真的内嵌了约束字符串。
5. **禁止碰 `migrations.dart` / `connection.dart` / `oplog_writer.dart`**。如果实测发现 **v14 迁移本身有 bug**
   （例如老库升到 v14 失败、`PRAGMA user_version` 没落到 14、`_addV14Tables` 没建出新表），
   **不要自己修**——那超出本任务写集，且意味着 W1 的交付需要返工。
   此时应：① 保留所有改动；② 在回报里**逐条列出失败用例名、期望、实际值、完整堆栈**；
   ③ 明确标注「超出本任务写集，需控制器裁决返工」。
6. **Dart 源规范**：LF 换行、无 BOM、`print(` 计数 = 0（`core_db` 下）。
7. **不得执行 `git commit` / `git push` / 打包 / 发布**；这些是控制器的事。

---

## 4. 验收判据（控制器亲跑，worker 须自证）

| # | 判据 | 期望 |
|---|---|---|
| A1 | `packages\core_db` 全量测试 | **238 条全绿，0 红**（B93 基线 238，本任务不增不减用例） |
| A2 | `dart analyze`（core_db 包） | 逐字 `No issues found!` |
| A3 | `git diff --stat -- packages/core_db` | 只落在 §1 的 12 个文件里 |
| A4 | `git diff -- packages/core_db/lib/src/tables.dart` | `^-` 行为 0（**只增不改**：CHECK 白名单与注释是追加，不是删改既有 14 个表名） |
| A5 | CHECK 约束实际生效 | 往 `sync_conflict` 插一行 `entity_table='festival_pref'` 与 `'contact_event'` **不得**被 SQLite 拒绝（可用现有 `sync_conflict` 相关用例或临时脚本自证，**临时脚本必须放 `reports\` 下且不要留在仓库**） |
| A6 | 迁移真值 | 空库打开后 `PRAGMA user_version` = **14**；从 v12/v13 老库升级后也是 **14** |
| A7 | 越界 | worker 不得改动 §1 之外的任何文件 |

**A1 的跑法**（不要 `Set-Location`，用 `Start-Process -WorkingDirectory`）：

```powershell
Start-Process -FilePath 'F:\soft\flutter\flutter\bin\flutter.bat' `
  -ArgumentList 'test','--reporter','compact' `
  -WorkingDirectory 'F:\soft\00selfmade\fluxlog\packages\core_db' `
  -NoNewWindow -Wait -PassThru `
  -RedirectStandardOutput 'F:\soft\00selfmade\fluxlog\reports\b94\w1b-core-db-test.txt' `
  -RedirectStandardError  'F:\soft\00selfmade\fluxlog\reports\b94\w1b-core-db-test.stderr.txt'
```

（`reports\b94\` 目录已由控制器预建并已登记门禁路径。）

---

## 5. 回报格式（worker 最终回答必须逐条给出）

1. **改动清单**：文件 → 行 → 旧值 → 新值，逐条列全（不要用「等等」「若干处」）。
2. **A1 全量测试结果**：条数、通过数、失败数、退出码。
3. **A2 analyze 输出**：逐字贴出最后一行。
4. **A4 tables.dart 的 `^-` 行计数**（贴出计算命令与结果）。
5. **A5 CHECK 约束自证**：贴出实际执行命令与结果。
6. **A6 user_version 实测值**。
7. **是否触发第 3 节第 5 条**（发现 v14 迁移缺陷）：是/否 + 完整失败清单。
8. **未做 / 未验证项**：逐条列出（含「未跑 desktop 全量」「未真机」等）。
9. **越界自查**：`git status --short` 里你新增/修改的文件是否全部落在 §1 的 12 个文件内。
