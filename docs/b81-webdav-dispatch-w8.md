# B81-W8 派工书 · 门禁棒（G9 WebDAV 门禁 + 数字登记）

> 真源 `AGENTS.md`（§2 铁律 R1–R9）。上位方案 `docs\b81-webdav-plan.md`（§6 门禁与判据、§6.2 新增 G9、§6.3 破坏性验收用自造夹具、§10.2 命名规范）。前置收工记录见 `docs\b81-ledger.md` §18。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | W1–W7 全部落地。**W7 未落地 ⇒ 停下来报告控制器**（数字登记必须等全部棒次落地才有意义）。 |
| 写集 | §3 |
| 核心目标 | 把 WebDAV 的**门禁**建起来（G9 全绿），并把 `reports\task51-gate.ps1` 的 `$expect` 数字与 `$patterns` 登记**按盘上实测**更新。 |
| 边界 | **只动 `tools\**` 与 `reports\task51-gate.ps1`**。**不得**碰 `apps\**`、`packages\**`（只读）、`docs\**`（台账由控制器写）、其它 `reports\*`（除 `task51-gate.ps1`）；不得做任何 git 写操作；不得删文件。 |

## 1. 控制器坐实的事实（**不要重查**，直接按此修）

| # | 事实 | 位置 |
|---|---|---|
| F1 | 既有门禁脚本的**逐字格式**：`$GateName + '_VIOLATIONS='`（整数）、`$GateName + '_VERDICT=FAIL|PASS'`、`$GateName + '_FATAL=<原因>'`；并有 `Test-Ps1Format` 逐字检查 **ASCII / CRLF / BOM**（`PS1_ASCII_VIOLATIONS=0` 是硬判据） | `tools\gates\g5_sync_idempotent.ps1`、`:46-96`；`tools\gates\g7_offline_usable.ps1:22-45` |
| F2 | 门禁助手 Dart 文件放在 `tools\gates\g5g8\**`，由 PS1 用 `dart` 拉起并按 `^GATE_VIOLATION_COUNT=\d+$` 汇总违规 | `tools\gates\g5_sync_idempotent.ps1:77-96` |
| F3 | 方案 §6.1 是 **W0 时的预估**，不保证现在仍然成立 ⇒ **先读 g5/g6/g7 的盘上现状，判断是否真需要改**；**能不改就不改**（避免无谓改动 = 避免伪失败） | `docs\b81-webdav-plan.md:309-317` |
| F4 | **WebDAV 夹具只有一份**：`packages\core_sync\test\support\webdav_fixture_server.dart` ⇒ G9 **必须复用它**，**不得**自造第二份 | `docs\b81-webdav-plan.md` §7.3 |
| F5 | 数字登记的现值：`core_data.test = 380`；`core_db` / `core_sync` / `core_domain` / `desktop` 各有 `$expect` 键（值以盘上为准） | `reports\task51-gate.ps1:1432-1448` |
| F6 | `task51-gate.ps1` 有 `-ExpectDesktopTests` 参数（默认 -1 ⇒ 从基线取），并有 `$patterns` 数组登记「本批新增文件」的边界检查 | `reports\task51-gate.ps1:9`、`:74`、`:223+` |

## 2. 本棒要做什么（控制器裁决，照做）

1. **新建 `tools\gates\g9_webdav.ps1`**（**纯 ASCII、无 CRLF、无 BOM**）：门禁名 `G9`。
2. **新建 `tools\gates\g9webdav\*.dart`** 助手：承载 G9 的判据逻辑。
3. **实现 J1–J8**（照方案 §6.2 逐条，判据不许加码也不许减项）：

   | # | 判据 | 内容 |
   |---|---|---|
   | J1 | 夹具 WebDAV 服务起停，端口就绪 | 起 ⇒ 就绪 ⇒ 停 ⇒ 端口不再接受连接 |
   | J2 | `device.json` 写入 → 读回**逐字节一致** | |
   | J3 | 批次上传（`.part` → `MOVE`）→ 读回密文长度与 sha256 一致 | |
   | J4 | 对端能拉到本机批次并**解密封**（用配对派生密钥） | |
   | J5 | **幂等**：同一批次重复投递，第二次应用结果逐条相同 | |
   | J6 | **密文自证**：服务器侧文件字节与明文 JSON 无公共子串（≥ 32 字节采样） | |
   | J7 | 401 / 403 / 404 / 507 四类失败**各自**产出对应错误码（可鉴别） | |
   | J8 | 断网（夹具下线）⇒ 本地仍可读写，失败态可读 | |

4. **复用唯一夹具**（F4）：G9 的 Dart 助手**不得**另写一份 WebDAV 服务端。先读 `tools\gates\g5_sync_idempotent.ps1` 里助手**怎么拿到 `packages\core_sync` 的依赖解析**（`--packages=` / 工作目录 / 入口位置），**照抄那个形态**；若该形态确实无法 import `test\support\webdav_fixture_server.dart`，则改为**由 PS1 在 `packages\core_sync` 内跑 `dart test`** 并把判据收敛到该包内已落地的用例，**并在报告里写明取舍**（不许造第二份夹具）。
5. **g5 / g6 / g7 的现状判断**（F3）：逐个读盘上实现，**只在确有必要时**改：
   - `g5_sync_idempotent.ps1`：若要扩成**双通道**（LAN + WebDAV 各跑一遍）⇒ 改；**判据不加码**（既有 LAN 判据逐字不动）。
   - `g6_schema_parity.ps1`：若它写死了 schema 版本（10/11）⇒ **抬到 12**；若是动态比较 ⇒ **不改**。
   - `g7_offline_usable.ps1`：追加 **WebDAV 失败态子判据**，但**既有 8 键逐字不动**（动了 ⇒ G7 既有判据被破坏）。
   - 每一次改动都要在报告里给出「改前逐字 → 改后逐字」的对照；**没改的也要说明为什么不用改**。
6. **数字登记**（F5/F6）：把 `reports\task51-gate.ps1` 的 `$expect` 四包 + desktop 数字更新为**盘上实测值**，并在同处写**注记**（沿用既有格式：`# B81 (日期, controller): <包> <旧> -> <新> (+<增量>, 来源文件, 实测日期)`）。同时把 **B81 新增的文件**登记进 `$patterns`（含 `packages/core_sync/test/b81_*.dart`、`packages/core_db/test/b81_*.dart`、`apps/desktop/test/b81_*.dart`、`apps/desktop/test/b82_*.dart`、`packages/core_data/test/b81_*.dart`、`tools/gates/g9*`、`docs/b81-*.md`、`docs/b82-*.md` 等，逐条对齐**盘上真实存在**的文件）。
   - **数字必须实跑回读**，不许从文档或摘要抄；抄错的数字一律当**未知**处理。
7. **跑主门禁**：`pwsh -File reports\task51-gate.ps1 -ExpectDesktopTests <实测数字>` ⇒ 全绿，且 `DESKTOP_EXPECTED=<数字>` 与实跑逐字相等。
8. **台账收口由控制器做**（不属本棒写集）：你只需在报告里给出**可复算的数字与证据路径**。

## 3. 写集

- `tools\gates\g9_webdav.ps1`（**新建**）
- `tools\gates\g9webdav\**`（**新建**，纯英文 ASCII 文件名）
- `tools\gates\g5_sync_idempotent.ps1`（**仅当** §2.5 判定需要改）
- `tools\gates\g6_schema_parity.ps1`（**仅当**需要抬版本）
- `tools\gates\g7_offline_usable.ps1`（**仅当**需要加子判据）
- `tools\gates\g5g8\**`（**仅当**确需共用助手）
- `reports\task51-gate.ps1`（`$expect` 数字 + `$patterns` 登记）

## 4. 判据（好 / 坏样本对照，缺一不可）

| # | 判据 | 好样本 | 坏样本（必须失败且错误码可鉴别） |
|---|---|---|---|
| J1 | 夹具起停 | 起⇒就绪；停⇒端口不可连 | 起停之间反复 ⇒ 端口不得残留 |
| J2 | `device.json` 逐字节往返 | 写入再读回**逐字节相等** | 改一个字节 ⇒ 必须不相等 |
| J3 | `.part` → `MOVE` 批次 | 读回长度 + sha256 一致 | 破坏 `.part` 内容 ⇒ sha256 必须不同 |
| J4 | 对端解密 | 对端用配对派生密钥解出明文 | 用错密钥 ⇒ 必须失败 |
| J5 | 幂等 | 重复投递 ⇒ 应用结果逐条相同 | 只投递一次 ⇒ 结果**不同**（证明 J5 有鉴别力） |
| J6 | 密文自证 | 明文 JSON 的 ≥32 字节采样在密文里**零命中** | 明文原文 ⇒ 必须命中（证明采样方法有效） |
| J7 | 四类错误可鉴别 | 401/403/404/507 ⇒ 四个**不同**错误码 | 不注入 ⇒ 拿不到 507（证明注入通路有效） |
| J8 | 断网 | 夹具下线 ⇒ 本地读写仍可用、失败态可读 | 夹具在线 ⇒ 不得报断网错 |

**判据要有鉴别力**：J6 必须跑一次「明文原文 ⇒ 命中」的反向样本；J5 必须证明「只投递一次」的结果与之不同。

## 5. 门禁

- **纯 ASCII 硬判据**：所有 `.ps1` 文件**逐字节**无 BOM、无 CRLF、无非 ASCII 字节 ⇒ `PS1_ASCII_VIOLATIONS=0`。**中文注释一律不放**（方案 §10.2）。
- 跑门前**必须在进程内**设镜像：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。
- 证据落盘：`reports\gate-w8-g9.txt`（G9 输出）、`reports\gate-w8-task51.txt`（主门禁输出）。
- **并发纪律**：本棒**不得**与其它会话并发跑包门禁（core_sync / core_data / apps/desktop 的测试**串行**）。
- 已知坑：`bash` 里不要用含 `\\(build|\.dart_tool` 之类正则（会被本地安全策略误判）；**不要**用 `Remove-Item -Recurse -Force`（永久删除被禁）；可恢复删除只有 `rm -- "<字面量绝对路径>"`；改 Dart/PowerShell 文件后逐字复核 `CRLF=0`。

## 6. 诚实边界（必须写进报告）

- G9 全部证据来自**自造夹具**；**不得**声称「WebDAV 已对真实 Nextcloud / NAS 验证通过」。
- G9 只证明**传输与门禁口径**成立；**桌面/移动 UI 的真实交互**、**真机**、**Kotlin 编译**、**GitHub README 渲染**均**未验**。
- 既有 g5/g6/g7 的**既有判据不得因本棒放宽**；若某条既有判据因新功能**客观上不再适用**，**不要删**——在报告里指出，由控制器裁决。

## 7. 控制器追加（2026-12-12）

| # | 追加项 | 内容 |
|---|---|---|
| 7.1 | 数字基线（**参考值，非真值**） | 控制器亲跑实测：core_sync **130**（W6 前）、apps/desktop **1756**（W5 后）、core_data **380**、core_db **224**、core_domain **94**。W6/W7 落地后 core_sync 与 desktop 会变 ⇒ **以你自己实跑回读的数字为准**。 |
| 7.2 | 写集纪律 | 本棒**不得**修改 `apps\**` / `packages\**`（只读）；若发现实现缺口，**写进报告**报告给控制器，不要自己改。 |
| 7.3 | 交付格式 | 报告须含：新增/修改文件清单（逐个）、J1–J8 的**好/坏样本**实际读数、G5/G6/G7 的「改与不改」逐条理由（改了给逐字对照）、`$expect` 数字**改前 → 改后**逐条、主门禁末行读数、`VIOLATIONS` / `OUT_OF_SET` / `PS1_ASCII_VIOLATIONS` 判定、诚实边界、**未做任何 git 写操作**的声明。 |
| 7.4 | 不得删改 | **不得**删改 `docs\**`；既有文件只可改不可删（遵 R4）；`reports\task51-gate.ps1` 只改 `$expect` 与 `$patterns` 两处，**其余逐字不动**。 |

## 8. 控制器追加（2026-12-12 · W7 收工后更新）

| # | 追加项 | 内容 |
|---|---|---|
| 8.1 | **数字基线（控制器亲跑实测，可信）** | core_sync **139**（`reports\gate-ctrl-w7-core-test.txt` 末行 `00:25 +139`）、core_data **385**（`gate-ctrl-w7-coredata-test.txt` 末行 `00:03 +385`）、apps/desktop **1782**（`gate-ctrl-w7-test.txt` 末行 `03:14 +1782`）、core_db **224**、core_domain **94**。**但仍须自己实跑回读再登记**——盘上实测优先于本表。 |
| 8.2 | `$patterns` 登记清单（对齐盘上真实文件） | 本批新增/改动涉及：`packages/core_sync/test/b81_*.dart`、`packages/core_db/test/b81_*.dart`、`packages/core_data/test/b81_*.dart`、`apps/desktop/test/b81_*.dart`、`apps/desktop/test/b82_*.dart`、`apps/desktop/lib/src/sync/**`、`apps/desktop/lib/src/lan_discovery_responder.dart`、`apps/desktop/lib/src/mobile/mobile_sync_tab.dart`、`apps/desktop/lib/src/mobile/mobile_strings.dart`、`apps/desktop/lib/src/pages/sync_page.dart`、`apps/desktop/lib/src/providers.dart`、`packages/core_sync/lib/src/{webdav_transport,transport_base}.dart`、`packages/core_sync/lib/src/{pairing,peer_store,engine}.dart`、`packages/core_data/lib/src/webdav_config.dart`、`packages/core_data/lib/core_data.dart`、`tools/gates/g9*`、`docs/b81-*.md`、`docs/b82-*.md`。**逐条对照盘上是否存在**，不存在的不要登记，漏掉的要登记。 |
| 8.3 | 已接受的两处偏离（**不要重复报为缺陷**） | ① `packages/core_data\lib\core_data.dart:25` 的一行 export（`OUT_OF_SET=1`）—— 控制器已接受；② 旧「手动输入机器码」路径保留但降级为**明确未配对态**（`secretHash` 为空 + 文案「还没和对方配对」）—— 按契约 §2.2 第二分支合规。 |
| 8.4 | 已知遗留（**写进 G9 判据或报告，别装作不存在**） | 旧手动路径留下的 peer 行（`transport='webdav'`、密钥为空）在设备列表里点同步会抛 `PairingException(badSignature)` ⇒ G9 若覆盖「webdav 行无密钥」这条路径，**期望就是它明确失败**，不是静默成功。 |
| 8.5 | 门禁并发 | 本棒跑任何包门禁前，先确认**没有别的会话**在跑包门禁（core_sync / core_data / apps/desktop 的 flutter 门禁会编译 core_sync 源码）。本棒内部也**串行**。 |
| 8.6 | 控制器亲跑 | 你交工后，控制器会**自己重跑** core_sync / core_data / apps/desktop 三包门禁核对你的读数；数字对不上即视为不合格。 |
