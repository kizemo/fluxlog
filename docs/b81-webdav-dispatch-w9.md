# B81-W9 派工书 · WebDAV 数据通道双向贯通（返修棒）

> 本派工书是 W9 的**唯一实现契约**（R8）。控制器已拍板 §1 的物理语义，**worker 不得再议**。
> 真源：`F:\soft\00selfmade\fluxlog\AGENTS.md`；上位方案 `docs\b81-webdav-plan.md`（§4.3 目录布局 / §4.5 批次与游标 / §6.2 G9 判据 / §7 风险 R4）；台账 `docs\b81-ledger.md`（§13.2 挂账项「`in/` 收件箱永不清理」）。

---

## §0 本棒为什么必须存在（控制器坐实的根因，附逐字行号）

`packages\core_sync\lib\src\webdav_transport.dart`：

| 行 | 事实 |
|---|---|
| :313 | 推送目录 = `$_ownPrefix/out/$peerMachineCode`（**自己子树**） |
| :314 | 拉取目录 = `$_ownPrefix/in/$peerMachineCode`（**自己子树**） |
| :319 | `sync()` 把上面这个 in 目录交给 `_pullBatches` |
| :598-642 | `_pullBatches` 只 PROPFIND 这个 in 目录、GET 里面的文件 |

全仓检索结论：**没有任何代码路径会往「对端的 `in/` 箱」写文件**。
- `packages\core_sync\lib\src\pairing.dart:491-505` 只写 `peers/<自己>/pair/<对端>.json`、读 `peers/<对端>/pair/<自己>.json`。
- 推送侧写的是 `peers/<自己>/out/<对端>/`，与接收侧读的 `peers/<自己>/in/<对端>/` **是两条互不相交的路径**。

⇒ **两台设备即使配对成功、密钥一致，也永远同步不出一个 op**（B 的 in 箱永远是空的）。

**为什么前面几棒一路绿灯（必须写进报告，这是本批的门禁教训）**：

| 位置 | 做法 | 后果 |
|---|---|---|
| `packages\core_sync\test\b81_webdav_transport_test.dart:212-296`（W2 的 J4） | 用 `fixture.writeRaw` **手工**把批次写进 `peers/<我>/in/<对端>/` | 测试替产品代码做了「搬运」，缺口不可见 |
| `tools\gates\g9webdav\g9_webdav.dart`（W8 的 J4） | 门禁侧 `writeRaw` 把 `peers/<我>/out/<对端>/000001.fluxop` 搬到 `peers/<对端>/in/<我>/` | 同上，门禁自己补上了产品缺口 ⇒ **假绿** |

两处门禁共享同一个盲点 ⇒ W2 的「J4 拉取对端批次」与 W8 的「J4 对端能拉到本机批次并解密封」**都没有鉴别力**。

---

## §1 唯一裁决（控制器已定，worker 照做）

**物理语义**：发送方只写自己的 out 箱；接收方从「对端的 out 箱」读取批次，并把字节**复制**进自己的 in 箱，再从自己的 in 箱解密封并应用。

| 角色 | 路径 | 写/读 |
|---|---|---|
| 发送方 A 推批次 | `peers/<A>/out/<B>/<seq>.fluxop` | A 写（自己子树） |
| 接收方 B 读源 | `peers/<A>/out/<B>/` | B **只读**（跨子树读） |
| 接收方 B 存副本 | `peers/<B>/in/<A>/<seq>.fluxop` | B 写（自己子树） |
| 接收方 B 解密封 | 从 `peers/<B>/in/<A>/` 读 | B 读 |

**为什么这么定（不得推翻）**：
1. 方案 §4.3 目录树逐字成立：`out/<peer>` = 「我发给该对端」、`in/<peer>` = 「对端发给我的」。
2. 「每台设备只写自己的子树（无写竞争）」（§4.3 纪律 1）与风险 R4 的缓解不被破坏。
3. **不新增任何 ACL 需求**：配对阶段本来就要求跨子树读 `peers/<对端>/pair/<自己>.json`（`pairing.dart:503-505`），跨子树读 out 箱是同一性质。
4. 台账 §13.2 挂账的「`in/` 收件箱永不清理」从此有了真实收件箱。

**接收方行为必须满足的全部可观察事实**：
- B 的 `sync()` 会把 A 推来的批次**取回并落进自己的 in 箱**，然后解密封、应用，返回 `ops`。
- B 连续两次 `sync()`：第二次 `applied=0`、不再重复返回同一批（幂等，依赖 `consumedSeq`）。
- 已在 in 箱里的批次（**例如历史版本或别的实现写进去的**）仍必须能被读到并应用 —— **不得**把「in 箱只由本机自己写」写成前置假设，否则会打破 `packages\core_sync\test\b81_webdav_transport_test.dart` 既有 J4 用例（它就是预置 in 箱）。
- B **绝不**在对端子树里写任何东西（不得 MKCOL / PUT / DELETE / MOVE 到 `peers/<对端>/`）。
- 对端 out 箱不存在（404）⇒ 当作「暂无批次」，**不是错误**。

---

## §2 写集白名单（越界即 `OUT_OF_SET`）

**可改**：
1. `packages\core_sync\lib\src\webdav_transport.dart`
2. `packages\core_sync\test\b81_webdav_twopeer_test.dart`（**新建**）
3. `packages\core_sync\test\b81_webdav_transport_test.dart`（只允许**追加**用例，不得删改既有用例）
4. `tools\gates\g9webdav\g9_webdav.dart`（重写 J4）
5. `tools\gates\g9_webdav.ps1`（仅当需要新增判据输出键）
6. `tools\gates\g5g8\g7_offline_usable.dart`（仅当为了 §4 的负对照需要加钩子；**既有 8 个输出键与既有 `_violate` 逐字不动**）
7. `reports\task51-gate.ps1`（**只改 `$expect` 里 `core_sync.test` 这一个数字**）

**禁改（一个字都不许动）**：
- `apps\**`（全部）
- `packages\core_sync\lib\src\{pairing,engine,peer_store,discovery,transport,transport_base,crypto,protocol}.dart`
- `packages\core_sync\lib\core_sync.dart`
- `packages\core_sync\test\support\webdav_fixture_server.dart`（夹具**只准复用**，**不准新建第二份**）
- `packages\core_sync\test\` 下除 §2 第 2、3 条外的任何文件
- `packages\core_db\**`、`packages\core_data\**`、`packages\core_domain\**`
- `docs\**`（台账由控制器写）
- 其它 `reports\*`（除 §2 第 6、7 条与新建的 `reports\gate-w9-*.txt`）
- `AGENTS.md`、`CLAUDE.md`、`.gitattributes`

---

## §3 必须新增的判别性测试（**先红后绿**，写在新文件）

新文件 `packages\core_sync\test\b81_webdav_twopeer_test.dart`，至少覆盖：

| 编号 | 判据 |
|---|---|
| T1 | **双向贯通**：同一夹具根，A/B 两台 transport；A `sync(ops=[3 条])` → B `sync(ops=[])` ⇒ B 收到的 op 条数 = 3，且内容与 A 发的**逐条相等** |
| T2 | **反向**：B `sync(ops=[2 条])` → A `sync` ⇒ A 收到 2 条 |
| T3 | **目录落位**：A 的批次在 `peers/<A>/out/<B>/`；B 的收件箱副本在 `peers/<B>/in/<A>/`；且 **A push 之前 B 的 in 箱为空、A push 之后非空**（证明是接收方自己搬的，不是天生就有） |
| T4 | **幂等**：B 连跑两次 ⇒ 第二次 `applied=0`、不再重复返回该批 |
| T5 | **只读对端子树**：整个流程跑完后，`peers/<A>/` 下不得出现任何由 B 写的文件（可用夹具的请求日志断言：`peers/<A>/` 路径上没有 `PUT`/`MKCOL`/`DELETE`/`MOVE`） |
| T6 | **坏样本（红）**：B 的 `sessionKey` 换成错的 ⇒ B `sync` 必须抛 `SyncCryptoException`，**不得**静默成功、不得吞成 protocol |
| T7 | **负对照（红）**：把实现临时还原成「只读自己 in 箱」的旧行为 ⇒ **T1 必须变红**（证明 T1 有鉴别力，不是恒真断言） |
| T8 | **对端 out 箱不存在**：A 从没推过 ⇒ B `sync` 正常返回空，不得抛异常 |

T6/T7 的坏样本实跑证据落 `reports\gate-w9-badsample.txt`，跑完**逐字还原实现**并复核还原一致（照 W6 做法给出 `RESTORED_IDENTICAL=True`）。

T7 的做法：把 §2 第 1 条文件里「跨子树取源 + 落副本」的那段临时注释/改回旧路径 ⇒ 跑 T1 ⇒ 必须红 ⇒ 还原 ⇒ 跑 T1 ⇒ 必须绿。

**既有测试不许破**：`packages\core_sync\test\b81_webdav_transport_test.dart` 既有 12 例必须**逐条仍绿**（尤其 J4 预置 in 箱那两例）—— 这是「旧语义仍被兼容」的回归护栏。

---

## §4 门禁改动

### §4.1 G9 的 J4 必须重写为「走产品路径」

`tools\gates\g9webdav\g9_webdav.dart`：
- **禁止**再用 `writeRaw` 手工搬运批次（那正是 W8 假绿的成因）。
- J4 改为：A/B 两台 transport 共享同一夹具根 → A 推 → B 拉 → **B 用配对派生密钥解密封成功**、拿到与 A 发的内容逐条相等的 op。
- J4 必须自带坏样本：把 B 的密钥换错 ⇒ 期望 `SyncCryptoException` ⇒ 实测**变红**。
- J1/J2/J3/J5/J6/J7/J8 的既有判据与读数**保持不变**（能不改就不改；若必须改，在报告里逐条说明原因）。
- 改完后 G9 整体必须 `G9_VIOLATION_COUNT=0` / `G9_VERDICT=PASS`，退出码 0。

### §4.2 G7 新子判据的负对照（W8 的取证缺口）

W8 给 `tools\gates\g5g8\g7_offline_usable.dart` 加了 3 条 WebDAV 离线判据（`webdav_offline_sync_silently_succeeded` / `webdav_offline_failure_unreadable` / `webdav_offline_hang_ms`），**只跑了通过方向**。W9 必须补：
- 临时把传输层改成「网络失败即静默成功」⇒ 至少 `webdav_offline_sync_silently_succeeded` **必须被触发** ⇒ G7 变红 ⇒ 证据落 `reports\gate-w9-g7-negctl.txt` ⇒ **逐字还原实现**并复核还原一致。
- 还原后 G7 必须再次 `G7_VIOLATION_COUNT=0` / `G7_VERDICT=PASS`，且**既有 8 个输出键读数与改前完全一致**（`G7_OPLOG_TOTAL=7`、`G7_OPLOG_EXPECTED=7`、`G7_ENTITIES=day_log,plan_item,todo`）。

---

## §5 数字登记

- `packages\core_sync` 测试数会上升。**先实测**再改 `reports\task51-gate.ps1` 的 `$expect` 里 `core_sync.test` **一个数字**，并在改动处加注 `# B81 W9 (2026-12-12, W9 worker)` + 实测来源文件名。
- 其余四包（desktop / core_data / core_db / core_domain）数字**一律不动**。
- `$patterns` / `$pkgAllowed` **一律不动**（本批的新文件是 `packages/core_sync/test/b81_webdav_twopeer_test.dart`，若主门禁把它判为越界，**在报告里写出来交控制器裁决**，不要自己动 `$patterns`）。

---

## §6 禁止事项（逐条都是硬约束）

1. **不得任何 git 写操作**（不许 add / commit / push / tag / branch）。
2. **不得删文件**（R4）；要归档只许改名。
3. **不得改 `apps\**`**（R1）。
4. **不得改写集外文件**（§2）。
5. **不得新建第二份 WebDAV 夹具**；必须复用 `packages\core_sync\test\support\webdav_fixture_server.dart`。
6. **不得改协议常量**（端口 41337/41338、`protocolVersion=1`、PBKDF2 100000 轮 / 32 字节、AES-GCM 12 字节 nonce、单批 500 ops / 4 MiB、WebDAV 超时 15 s、`webDavSegmentPattern`）。
7. **不得引入新依赖**（`pubspec.yaml` 不动）。
8. **不得**把「自造夹具通过」说成「真实 WebDAV 服务器已验证」。真实服务器（Nextcloud / NAS）联调仍是人工验收项（方案 Q3）。
9. 新建/修改的 `.ps1` 必须**纯 ASCII**（`PS1_ASCII_VIOLATIONS=0` 硬判据），中文注释一律不进 `.ps1`。
10. Dart 文件行尾保持 LF；**不得**用会写成 CRLF 的批量写法（改完必须逐字复核 `CRLF=0`）。

---

## §7 交付与报告格式（§7.3 口径）

**交付物**：
- 改/建的文件清单（路径、字节、行尾、编码、`NONASCII` 数）。
- `reports\gate-w9-badsample.txt`（T6/T7 坏样本实跑输出 + 还原一致复核）。
- `reports\gate-w9-g7-negctl.txt`（G7 负对照）。
- `reports\gate-w9-g9.txt`（G9 正式跑读数）。
- `reports\gate-w9-core-analyze.txt`、`reports\gate-w9-core-test.txt`（core_sync 的 `dart analyze` / `dart test --reporter compact`）。

**报告必须逐条给出**：
1. **实现改了哪几处**（文件:行号 + 改前/改后逐字）。
2. **T1–T8 每条的好样本读数**（不是「通过」，是**具体数字**：批次名、字节数、sha256、op 条数、错误类型名）。
3. **坏样本实跑读数**（变红的具体失败行）。
4. **负对照的还原一致证明**（`RESTORED_IDENTICAL=True` 与其依据）。
5. **`packages\core_sync\test\b81_webdav_transport_test.dart` 既有 12 例逐条仍绿的证据**（整包 `dart test` 末行读数）。
6. **G9 J4 重写前后的对比**（重写前是假绿、重写后是真判据）。
7. **诚实边界**：未做/未验证项逐条列出（真实服务器、真机、UI 层、in 箱清理策略等）。
8. 声明：本棒**未做 git 写操作、未删文件、未改写集外文件**。

---

## §8 执行顺序（建议）

1. 先写 `b81_webdav_twopeer_test.dart` 的 T1（此时**必然红**，因为数据通道未通）—— 留下红输出当基线。
2. 实现 §1 的物理语义。
3. T1 转绿 ⇒ 补 T2–T8 ⇒ 全绿。
4. T7 负对照：临时还原 ⇒ T1 红 ⇒ 还原 ⇒ T1 绿。
5. 跑既有 `b81_webdav_transport_test.dart`（12 例必须仍绿）。
6. 重写 G9 J4 ⇒ 跑 G9 ⇒ 全绿。
7. G7 负对照 ⇒ 还原 ⇒ G7 绿。
8. 跑 core_sync 全包 `dart analyze` + `dart test` ⇒ 实测新测试数 ⇒ 改 `task51-gate.ps1` 的 `$expect.core_sync.test` 一个数字。
9. 收口报告。

---

## §9 控制器已知遗留（W9 不必解决，但报告里要照抄）

1. `in/` 收件箱**永不清理**（台账 §13.2 挂账项）——本棒沿用，不做清理策略。
2. 真实 WebDAV 服务器（Nextcloud / ownCloud / NAS）**未联调**。
3. Kotlin 侧未编译验证（`flutter analyze` 不编译 Kotlin）。
4. `apps\desktop` 是否依赖 `machine_code` 全局唯一性**未核**。
