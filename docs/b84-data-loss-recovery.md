# B84 · 历史数据「遗失」根因与恢复（2026-12-14 · 控制器）

> 本节自带完整背景、证据、动作与遗留，新会话无需回翻其它文档。
> 所有数字均为本机盘上回读，不采信任何装置自述。

## 1. 用户诉求

2026-12-13 调试期间发现历史数据不见了，要求：查原因 → 恢复 → 后续调试预防。

## 2. 结论（一句话）

**数据一行没丢，是 2026-12-08 那次「数据目录迁移」把活库换成了陈旧副本。**
真实历史一直在同目录的 `actlog.db` 里；活库 `fluxlog.db` 是「停在 lamport 5 的旧副本 + 12-08 之后的新记录」。

## 3. 证据链

### 3.1 三个库的实测读数（恢复前，含 WAL）

| 库 | day_log | goal | learning_session | oplog | max lamport | 最后写入 |
|---|---|---|---|---|---|---|
| `D:\Program Files\fluxlog\userdata\fluxlog.db`（活库） | 8 | 0 | 1 | 134 | 134 | 2026-12-14 08:26 |
| `D:\Program Files\fluxlog\userdata\actlog.db`（被晾在一边） | 23 | 15 | 28 | 714 | 714 | 2026-12-03 16:06 |
| `apps\desktop\build\windows\x64\runner\Release\userdata\fluxlog.db`（构建树） | 3 | 0 | 0 | 19 | — | 2026-12-13 23:27 |

### 3.2 同血缘证明

- 两库 oplog 前 5 条逐字相同：id / lamport 1–5 / 起于 `2026-11-07 00:26:24`。
- 第 6 条分叉：`actlog.db` → `11-11 22:05`（lamport 6）；活库 → `12-08 15:21`（lamport 6）。
  ⇒ 活库是「停在 lamport 5 的旧副本，从 6 重新计数」。
- `actlog.db` 的 23 条 day_log **`deleted_at` 全为空**，不是软删除。

### 3.3 直接原因（启动日志原文）

`D:\Program Files\fluxlog\userdata\fluxlog_startup.log`：

```text
2026-12-08T15:21:00.367160 data.layout=install dir=D:\Program Files\fluxlog\userdata
notes=selected install: D:\Program Files\fluxlog\userdata; migrated fluxlog.db from
C:\Users\Duanyi\AppData\Roaming\com.practiclog\practilog; migrated fluxlog.db-wal from
C:\Users\Duanyi\AppData\Roaming\com.practiclog\practilog; migrated fluxlog.db-shm from
C:\Users\Duanyi\AppData\Roaming\com.practiclog\practilog; legacy migration done:
C:\Users\Duanyi\AppData\Roaming\com.practiclog\practilog -> D:\Program Files\fluxlog\userdata
```

- B65 改名批（12-08）首次以 `fluxlog.db` 这个文件名启动，`data.layout` 迁移逻辑挑的源是
  **AppData 下 practilog 的陈旧副本**（只到 11-07），**不是**当时真正在用的 `userdata\actlog.db`。
- 迁移是「文件名换新」而不是「旧库改名」，于是旧库被就地留下、新库装的是旧副本。

### 3.4 排除「调试删库」

- 活库 oplog 里 **`delete` 操作计数 = 0**；12-10 之后只有零星 upsert。
- 12-13 那轮真机调试跑的是**构建树里另一份 userdata**（19 条 op、3 条日志），从未碰安装目录活库。

## 4. 恢复动作与结果（已执行）

装置：`reports\b84-recover-20261214-000820\restore-merge.ps1`（纯 ASCII），
日志：`reports\b84-recover-20261214-000820\restore-20261214-082655.log`。

顺序：停进程 → 三件套（db+wal+shm）副本 → `ATTACH` 老库逐表 `INSERT OR IGNORE`（只取两边同名列）→
逐表核对 → `wal_checkpoint(TRUNCATE)` → 活库原件 `Move-Item` 到 `userdata\_pre-recover-20261214-082655\` → 落新版。

> **注意：不能只拷 `.db`。** 恢复前活库有 4.1 MB 内容只在 `fluxlog.db-wal` 里，漏掉 WAL 的备份必丢数据（AGENTS §5 坑 19 的镜像）。

范围：恢复 20 张实体表；**排除** `settings`（含设备 id / 配对密钥，不能覆盖）、`oplog`、`sync_state`、`sync_conflict`、`sync_peer`、`sqlite_sequence`。

结果（`RESTORE_VERDICT=PASS`，`VERIFY_BAD=0`）：

| 表 | 恢复前 | 老库 | 恢复后 |
|---|---|---|---|
| day_log | 8 | 23 | **30**（2026-11-07 ~ 2026-12-14） |
| goal | 0 | 15 | **15** |
| learning_session | 1 | 28 | **29** |
| plan_item | 24 | 46 | **69** |
| todo | 6 | 10 | **16** |
| project / project_milestone | 2 / 6 | 2 / 4 | **4 / 10** |
| habit / habit_checkin | 1 / 2 | 2 / 4 | **3 / 6** |

启动复核：应用 PID 353896 起于 `2026-12-14 08:27:11`，行数保持 30 / 15 / 16 不变，
无 `migrated` 行（目标库已存在 ⇒ 不再迁移），oplog 134 → 138（本次启动自身写入，正常）。

## 5. 预防（必须落地）

### 5.1 代码侧（需派 worker，控制器不改 `apps\` / `packages\`）

1. **迁移源加闸**：仅当目标库不存在**且**源副本 `lamport`/mtime 不早于现役库时才迁移；否则跳过并记日志。
2. **迁移前自动整目录备份**：`db + wal + shm` → `userdata\backup-<ts>\`，写启动日志。
3. **启动自检**：`oplog` 最大 lamport 与 `sync_state.lamport` 一致；且不得比上次启动变小；突变即拒绝启动并报警。
4. **调试隔离**：构建树 exe 必须走独立 `--data-dir` / 独立 userdata，禁止默认解析到安装目录。
5. **门禁加一条**：跑真机/端到端前记录活库 sha256，跑后比对，变了判红。

### 5.2 纪律侧（本会话及后续会话直接执行）

- 任何触碰 `D:\Program Files\fluxlog\userdata` 的动作前，先拷 `db + wal + shm` 三件套。
- 探针 / 播种脚本一律只进沙箱目录，不得指向安装目录。
- 「界面数据没了」先查**库指向**（活库 path、oplog max lamport、启动日志 `data.layout`），再怀疑删除。

## 6. 诚实边界

- **恢复的是实体行，不是 oplog**：老库 6–714 号 op 未回填，这些历史**不会**通过 WebDAV 推到手机；
  手机端仍只有自己的数据。若要端到端同步历史，需另做「oplog 回填」（在派工书里单列，未做）。
- **UI 未做像素/OCR 取证**：只到数据层 + 进程存活 + 行数未回退，界面是否如预期呈现需用户肉眼确认。
- 老库 `actlog.db` **保留不删**（R4），作为二次回滚路径；`userdata\_pre-recover-20261214-082655\` 亦保留。
