# B120 · test_cache 旧缓存副本清理登记（2026-12-27）

> 依据 `AGENTS.md` §2 R4「可清理（仅限可恢复删除）：`apps\desktop\build\` 与 `test_cache\` 内 `moved|stale|bak` 缓存副本……清理的数量与字节必须先登记台账」与 `docs\b77-cache-trim-policy-20261209.md`。

## 1. 清理前登记（盘上回读，2026-12-27 17:00）

- 目标目录：`F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache`
- 待清理对象：除活缓存 `build` 外的全部旧缓存副本目录
- 数量：**52 个目录**
- 字节：**4,162,212,432 B**（3.876 GiB）
- 清单（逐目录名 + 字节）：`reports\b120\cache-inventory-pre.txt`
- 性质判定：全部位于 `test_cache\`，为门禁/测试/构建过程产生的可再生产物（`build_*` / `build.*` / `build-*` 旧副本命名），不含源码、交付物、安装包、用户数据，可由源码与构建流程按需重建。
- 清理通道：受信任回收站 launcher（`mavis-trash-*.cmd`，`Start-Process -WorkingDirectory %TEMP%`）→ Windows 回收站（可恢复，非永久删除）。不触碰回收站本身，不清空回收站。

## 2. 清理结果

- 清理总数：**52**；成功（退出码 0 且目标消失）：**52**；失败：**0**
- 清理后残留：`test_cache\` 仅剩活缓存 `build`（B120 门禁新生成）
- 日志：`reports\b120\cache-cleanup-log.txt`（`CLEANUP_TOTAL=52` / `CLEANUP_TRASHED=52` / `CLEANUP_FAILED=0` / `REMAINING_DIRS=build`）
- 说明：全部为回收站可恢复删除（mavis-trash launcher），未执行清空回收站；F: 盘可用空间不会立即上升（回收站同卷）。
