# B81-W6 派工书 · WebDAV 配对闭环（会话密钥落库 + 可同步的 peer 行）

> 真源 `AGENTS.md`（§2 铁律 R1–R9）。上位方案 `docs\b81-webdav-plan.md`（§4.4 配对与密钥派生、§4.6 认证与凭据、§4.9 配置与界面、§4.11 失败模式）。前置收工记录见 `docs\b81-ledger.md` §18。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | W1–W5 全部落地（schema v12 / `WebDavTransport` / `pairOverWebDav` / 引擎双通道 / 桌面端 UI）。**W5 未落地 ⇒ 停下来报告控制器。** |
| 写集 | §3 |
| 核心目标 | 让 WebDAV 通道**真正可同步**：配对得到的会话密钥**落进 peer 行**，引擎能取到它；坏样本（无密钥的 webdav 行）**必须抛错而不是回落 LAN**。 |
| 边界 | **只动 `packages\core_sync`**（含其测试）。**不得**碰 `apps\desktop\**`（引擎 provider 接线与桌面/移动 UI 属 W7）、`packages\core_db\**`、`packages\core_data\**`、`tools\**`、`reports\task51-gate.ps1`、`docs\**`；不得做任何 git 写操作；不得删文件。 |

## 1. 控制器坐实的事实（**不要重查**，直接按此修）

| # | 事实 | 位置 |
|---|---|---|
| F1 | `pairOverWebDav` 落库的 peer 行写的是 `secretHash: ''` / `secretSalt: ''` ⇒ **会话密钥被丢弃** | `packages\core_sync\lib\src\pairing.dart:551-552` |
| F2 | 引擎解析会话密钥**无条件**走 `sessionKeyFromPeer(peer)`，而它读的是 `peer.secretHash`；为空即抛 `PairingException(badSignature, 'no stored session key for peer ...; pair again')` | `packages\core_sync\lib\src\pairing.dart:161-168`；`packages\core_sync\lib\src\engine.dart:537` |
| F3 | ⇒ **F1 + F2 合起来 = WebDAV 对端永远无法真正同步**（配对成功 ≠ 能同步） | 推论 |
| F4 | W5 的桌面端 `_saveWebDavConfig` 落库行同样写 `secretHash: ''` / `secretSalt: ''` ⇒ 手动输入机器码路径也建不出可用对端 | `apps\desktop\lib\src\pages\sync_page.dart:1485-1486` |
| F5 | W4 的引擎测试**一律预置** `secretHash: base64Encode(_sessionKey())` ⇒ **「密钥为空」这个坏样本从未被覆盖**，判据无鉴别力 | `packages\core_sync\test\b81_webdav_engine_test.dart:182` |
| F6 | 方案 §4.4 已规定 WebDAV 配对 = **配对口令 + 确定性 salt**（`sha256("fluxlog-pair-v1|" + min(mA,mB) + "|" + max(mA,mB))[0..16]`）⇒ PBKDF2-HMAC-SHA256 100000 轮 / 32 字节；`keyCheck = HMAC(key, "fluxlog-pair-check")`。**口令**与「WebDAV 账号口令」是**两个不同的东西** | `docs\b81-webdav-plan.md:166-172` |

## 2. 本棒要做什么（控制器裁决，照做）

1. **会话密钥落库**：`pairOverWebDav` 把**已经算出来的那把** `sessionKey` 与 `salt` 写进 peer 行的 `secret_hash` / `secret_salt`，与 LAN 路径**逐字同形**（`secretHash: base64Encode(sessionKey)`、`secretSalt: base64Encode(salt)`）。**不新增列、不改 schema**（这两列 v12 已有）。
2. **配对后密钥可还原**：配对返回的 `PeerCredential` / `PairOutcome` 与落库行**逐字一致**——同一台对端，两边算出的 key 必须相等。
3. **坏样本必须响**：对端行 `secretHash` 为空 ⇒ `syncWithPeer` 抛 `SyncRunException`/`PairingException`（`badSignature`），**不得**静默成功、**不得**回落 LAN 通道。
4. **公开面**：如果 `pairOverWebDav` 的现有签名**已经够用**（能传 配对口令 + 对端机器码 + 服务器根地址 + 账号口令），**直接复用**，不要另造重复 API；只有在它确实缺参数时才在**同一个文件**里加一个薄封装，并**保持既有签名逐字不变**（兼容性）。
5. **不得**把口令 / 会话密钥写进日志、异常消息、`toString()`。

## 3. 写集

- `packages\core_sync\lib\src\pairing.dart`（`pairOverWebDav` 落库行 + 必要的薄封装）
- `packages\core_sync\lib\src\peer_store.dart`（**仅当**落库确实缺方法时才改；不改则**不许碰**）
- `packages\core_sync\test\b81_webdav_pairing_test.dart`（追加判别性用例）
- `packages\core_sync\test\b81_webdav_engine_test.dart`（追加**坏样本**：webdav 行密钥为空 ⇒ 抛错不回落）

## 4. 测试要求（**好样本 / 坏样本对照**，缺一不可）

| # | 判据 | 样本 | 期望 |
|---|---|---|---|
| T1 | 配对后密钥落库 | **好**：`pairOverWebDav` 走完 | peer 行 `secret_hash` / `secret_salt` **非空**，且 `sessionKeyFromPeer(row)` 还原出的 key 与配对时用的 key **逐字节相等** |
| T2 | 密钥为空 ⇒ 响 | **坏**：手工造一行 `transport='webdav'`、`secretHash=''` 的 peer | `syncWithPeer` 抛错（`badSignature` 一类），**不**静默成功、**不**回落 LAN |
| T3 | 未知通道 ⇒ 响（**回归护栏**） | **坏**：`transport='carrier-pigeon'` | 抛错，不是 LAN |
| T4 | LAN 路径零回归 | **好** | 既有 LAN 配对行仍按原样落库（`secret_hash` 非空、语义不变） |

判据要有鉴别力：**T1 的坏样本** = 把落库行的 `secret_hash` 人为清空后重跑 T1 ⇒ 必须**失败**（证明 T1 真的在检验落库，而不是恒真）。

## 5. 门禁

- 跑 Dart 门前**必须在进程内**设镜像：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。
- `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze`（在 `packages\core_sync` 内）⇒ 逐字 `No issues found!`。
- `& 'F:\soft\flutter\flutter\bin\dart.bat' test --reporter compact` ⇒ exit 0；期望 **130 + 本棒新增 N**（盘上实测基线 = **130**，控制器亲跑：`reports\gate-ctrl-w4-test.txt` 末行 `00:44 +130: All tests passed!`）。
- **stdout 一律重定向到文件**（`*>`），**不要走管道**（`dart analyze` 走管道会触发控制台句柄错误 0xE9）；**analyze 与走管道的 test 不要放同一次调用**。
- 证据写 `F:\soft\00selfmade\fluxlog\reports\gate-w6-{analyze,test}.txt`。
- **并发纪律**：本棒跑 core_sync 门禁期间**不得**同时跑 `apps\desktop` 的 flutter 门禁（`flutter test` 会编译 core_sync 源码，跨包并发会造出伪失败）。
- Dart 源：**LF、无 BOM、无 `print(`**（改完逐字复核）。

## 6. 诚实边界（必须写进报告）

- 本棒**不碰**真实 WebDAV 服务器；所有证据来自**自造夹具**（`packages\core_sync\test\support\webdav_fixture_server.dart`）。
- 本棒只保证**会话密钥能落库、能取回**；**引擎 provider 的凭据接线与桌面/移动 UI 在 W7**，本棒**不得**声称「WebDAV 已能端到端同步」。
- 本棒**未做**真机 / 打包产物验收。

## 7. 控制器追加（2026-12-12）

| # | 追加项 | 内容 |
|---|---|---|
| 7.1 | 写集**加** `packages\core_sync\lib\src\peer_store.dart` | 仅当落库确实缺方法；若不需要就**不许碰**，并在报告里说明「未改」 |
| 7.2 | 基线 | core_sync = **130**（控制器亲跑实测，`reports\gate-ctrl-w4-test.txt`） |
| 7.3 | 交付格式 | 报告须含：改动文件清单（逐个）+ 关键行号、判据 T1–T4 的**好/坏样本**各跑一次的读数、门禁盘上回读读数、`VIOLATIONS` / `OUT_OF_SET`（应为 0）、诚实边界、**未做任何 git 写操作**的声明 |
