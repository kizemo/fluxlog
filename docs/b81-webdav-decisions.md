# B81 · WebDAV 实施裁决台账（控制器 · 2026-12-12）

> **真源关系**：本文件是 `docs\b81-webdav-plan.md` §8 未决项（Q1–Q5）的**裁决记录**，与方案正文冲突时以**用户当轮决定 > 本文件（已落盘的裁决） > 方案正文**为准。
> **权威级别**：用户当轮决定 > 派工书 > 计划正文 > handoff（`AGENTS.md` §6）。
> **本文件由控制器独占写入**（`AGENTS.md` R6：复选框只有控制器能打勾）。

---

## §1 背景与边界

- 方案：`docs\b81-webdav-plan.md`（29,159 B / 304 行，唯一权威方案）。
- 现状：**B81 只有方案、零实现**（`AGENTS.md` §7 快照与 `docs\b80-ledger.md` §11.6 均如此登记）。
- 实施方式：**实现一律经 worker 子会话**（R1 写集纪律：控制器不得改 `apps\**` / `packages\**`；R8 派工契约：新起子会话必须显式模型 + effort，派工书是唯一实现契约）。
- 分发边界（B81 全程沿用）：**不抬版本号、不出包、不打 tag、不发 GitHub Release、不替换站内包**（R3）。B81 全部实现并通过门禁后，另行评估是否出 1.2.22。

---

## §2 未决项逐条裁决（Q1–Q5）

| # | 问题 | **裁决** | 依据 | 影响面 |
|---|---|---|---|---|
| **Q1** | WebDAV 与 LAN 是否允许同一对端同时启用（双写同一 oplog） | **允许** | §4.8：游标（`cursorLamport`/`cursorDeviceId`）与冲突裁决按 `sync_peer` 行天然独立；同一 op 无论从哪条通道到达，LWW 裁决结果相同 | 低。W1 放宽 `UNIQUE(machine_code, transport)` 即可承载 |
| **Q2** | WebDAV 账号口令的落盘方案（§4.6） | **A = 本地密钥加密后落库**为 v1 默认；**B = 不落盘、每次连接询问**作为「隐私模式」开关一并实现；**C（DPAPI/凭据管理器）不做**，留后续批次 | §4.6 已给出 A/B/C 与取舍；C 需新增平台依赖（突破 C8），v1 不引入。A 的密钥文件须限制 ACL（仅当前用户） | **高** → W0 前已拍板（见 §3 W0 行） |
| **Q3** | 真实服务器（Nextcloud / ownCloud / NAS）人工联调清单 | **自动化门禁只打自造夹具**；真实服务器联调列为**人工验收清单**，不进 G9（不可复现） | §6.3 + 用户既有偏好「破坏性验收的靶子必须是自己造的夹具」 | 中（W7 之后，需用户手上真有 Nextcloud/NAS 时执行） |
| **Q4** | 是否允许匿名 WebDAV（无账号） | **不允许** | 匿名无法区分多用户，且配对口令无从派生 | 低。W2 传输层拒绝无凭据请求并产出明确错误码 |
| **Q5** | WebDAV 通道是否支持自动定时同步 | **v1 仅手动触发**（与 LAN 一致） | 定时调度属独立机制（后台任务 + 生命周期），与本批 WebDAV 通道正交，范围膨胀风险（§7-R7） | 中。留后续批次 |

> **裁决性质说明**：以上五条均按方案正文**自带的建议项**落地（方案已把建议、影响面、推荐理由写清），属于「根因/方案明确 + 代价可逆 + 有判别性测试兜底」的情形，故**直接按推荐执行、不发问卷打断**（沿用用户既有偏好）。Q2 若日后要升级为 C，属于新增平台依赖，另行裁决。

---

## §3 分棒与写集表（R1：写集互不重叠，同一文件只允许一个写者）

| 棒 | 范围 | 写集（唯一拥有者） | 验收判据（摘） | 测试增量预估 | 状态 |
|---|---|---|---|---|---|
| **W0** | 凭据方案裁决 + 脚手架（本文件 + 派工书） | `docs\b81-webdav-*.md` | §2 Q2 有结论 | 0 | ✅ 已完成（本文件） |
| **W1** | schema v12：重建 `sync_peer` + 4 新列 | `packages\core_db\lib\src\tables.dart`、`packages\core_db\lib\src\migrations.dart`、`packages\core_db\test\b81_webdav_schema_test.dart` | 新 CHECK 生效（写 `'webdav'` 成功 / 写 `'ftp'` 失败）；`UNIQUE(machine_code, transport)` 允许同机双行、拒绝同机同行；**新建库与 v11 升级库逐项一致**（一致性测试绿） | core_db +2~4 | ⏳ 派工中 |
| **W2F** | **WebDAV 自造夹具服务端**（W2 与 G9 的共同前置件） | `packages\core_sync\test\support\webdav_fixture_server.dart`、`packages\core_sync\test\b81_webdav_fixture_test.dart` | PROPFIND/MKCOL/PUT/GET/DELETE/MOVE/OPTIONS 状态码逐条对；Basic 认证开关；401/403/404/507 故障注入且服务端字节不变 | core_sync +8~12 | ✅ 已完成（夹具 22,049 B / 694 行 + 10 例，本包 38 → 48 全绿；2026-12-12） |
| **W2** | WebDAV 传输实现（目录布局 / 批次读写 / 列目录 / 测试连接） | `packages\core_sync\lib\src\webdav_transport.dart`、`packages\core_sync\lib\src\transport_base.dart`、`packages\core_sync\lib\core_sync.dart`（**追加导出两个新文件**）、`packages\core_sync\test\b81_webdav_transport_test.dart` | 对**自造 WebDAV 夹具**（W2F 产出，**不得自造第二份**）：列目录 / PUT+MOVE / GET / 404 / 401 / 403 全部按预期；`device.json` 往返逐字一致 | core_sync +8~12 | ⏳ 待派（**须待 W2F 落地后**） |
| **W3** | 配对（确定性 salt + keyCheck）+ `PeerStore`/`PairingService` 通道感知 | `packages\core_sync\lib\src\pairing.dart`、`packages\core_sync\lib\src\peer_store.dart`、对应测试 | 同口令双向 keyCheck 互过；异口令**立即失败**；`findByMachineCode` 改签名后**所有调用点**已改（编译期即证据） | core_sync +4~6 | ⏳ 待派 |
| **W4** | 引擎侧双通道（工厂函数 + 游标 + 幂等） | `packages\core_sync\lib\src\engine.dart`、对应测试 | 同一批 `seq` 重复吃两次 ⇒ 应用结果逐条相同；WebDAV 通道下 `cursorLamport` 正确推进 | core_sync +4~6 | ⏳ 待派 |
| **W5** | 桌面端 UI（通道切换 / 服务器配置 / 测试连接 / 设备列表 / 失败态） | `apps\desktop\lib\src\pages\sync_page.dart`、`apps\desktop\test\b81_webdav_sync_page_test.dart` | 配置项可见、可保存、失败态文案穷尽、离线可用 | desktop +6~10 | ⏳ 待派 |
| **W6** | 移动端 WebDAV 入口 | `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`、对应测试 | 不依赖 UDP 扫描即可走 WebDAV；失败态可读 | desktop +3~5 | ⏳ 待派 |
| **W7** | 仓储 + 门禁 + 台账 | `packages\core_data\**`、`tools\gates\g9_webdav.ps1`、`tools\gates\g9webdav\**`、`reports\task51-gate.ps1`（`$expect` + `$patterns` 登记） | G9 全绿；`$expect` 四包 + desktop 数字与实测逐字相等；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` | core_data +2~4 | ⏳ 待派 |

**顺序**：`W0 → W1 → W2 → W3 → W4 → W5 → W6 → W7`（方案 §5.1：W1 最先；W3 依赖 W2 的对端机器码读取能力；W7 最后，门禁数字按实测登记）。

---

## §4 派工契约口径（R8）

- 新起 worker 子会话**必须**显式指定模型 `custom_provider:provider-aa5659/deepseek-v4.1-flash-1017` 且**必须**给 `effort`（`high` / `max`）。
- 派工书 = 唯一实现契约；worker 不得自行扩大范围（每份派工书自带「不做清单」）。
- 派工书正文落 `docs\b81-webdav-dispatch-w<N>.md`（**避开既有 `docs\b81-dispatch-w1.md` 等旧批次-8/9 派工文件**，不覆盖、不删除既有文件）。

## §5 门禁口径（R2）

- 跑门禁前先 `Move-Item` 改名挪走 `apps\desktop\build\test_cache\build`（OS Error 183 永久挂死）。
- 五 analyze 逐字 `No issues found!`；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`。
- `reports\task51-gate.ps1` 的 `-ExpectDesktopTests` 与 `$expect` **必须带当轮实测新用例数**（精确等值比较，沿用旧数直接判红）。
- 新增 `.ps1`（`tools\gates\g9_webdav.ps1`）**纯 ASCII**、CRLF、无 BOM。

## §6 诚实边界（本批未做 / 未验证）

- **B81 尚未实现任何代码**（本文件写完时）。W1 起逐棒落地。
- **真实 WebDAV 服务器（Nextcloud / ownCloud / NAS）联调未做**（Q3 裁决：人工验收清单；本机无此类服务器）。
- **B81 不出包、不装机、不发布、不抬版本**（R3 未破；用户当轮未点名任何分发项）。
