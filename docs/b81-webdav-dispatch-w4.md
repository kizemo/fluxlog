# B81-W4 派工书 · 引擎侧双通道（传输工厂 + 游标 + 幂等）

> 真源 `AGENTS.md`（§2 R1–R9）。上位方案 `docs\b81-webdav-plan.md`（§4.2 传输抽象层、§4.8 双通道并存策略、分棒表 W4 行、风险 R2）。控制器追加的订正见 §6。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | **W1**（schema v12 四列 + 唯一键放宽）✓；**W2**（`transport_base.dart` / `webdav_transport.dart` 真实 API）✓；**W3**（`pairing.dart` 通道感知 + 确定性 salt + keyCheck）**必须已落地**（同一 core_sync 写集 ⇒ 串行）。**若 W3 的 API 与本派工书描述不符 ⇒ 以盘上实物为准，并在报告里指出差异。** |
| 写集 | §4.4 |
| 核心目标 | 引擎**按 `peer.transport` 选传输实现**，分支点收敛到**一处工厂**；双通道游标语义一致、幂等成立。 |

## 1. 目标

1. `SyncEngine.syncWithPeer(peer)` **不再直接构造 `SyncClient`**，改为经**一个可注入的传输工厂**按 `peer.transport` 选实现（`'lan'` → `LanSyncTransport`；`'webdav'` → `WebDavTransport`）。
2. **游标语义两条通道一致**：游标仍是 `(lamport, deviceId)`，WebDAV 通道下的推进值由**批次内 ops 的 lamport** 决定（与 LAN 通道同一套模型）⇒ 冲突裁决（LWW + 冲突箱）**共用同一套规则**（方案 §4.8）。
3. **幂等**：同一批 ops **吃两次** ⇒ 应用结果**逐条相同**（不重复应用、不重复计冲突）。
4. **兼容铁律**：`SyncClient` / `SyncServer` 的**公开 API 与行为一字不改**；既有 `core_sync` 用例**一条不删不改**。

## 2. 传输工厂（**收敛到一处**）

```dart
/// 按 peer 的通道构造传输实现。
///
/// 唯一的通道分支点：引擎其余代码不认识传输。
typedef SyncTransportFactory = SyncTransport Function(SyncPeerRow peer);

/// 默认工厂：'lan' → LanSyncTransport；'webdav' → WebDavTransport。
SyncTransport createSyncTransport(SyncPeerRow peer, {WebDavCredentialProvider? webDavCredentials});
```

- **必须可注入**：`SyncEngine` 构造参数新增一个**可选**工厂（默认 `null` ⇒ 用上面那个默认实现），以便测试替换传输实现。
- `'lan'` 分支 = **现有 `SyncClient` 逻辑逐字搬运**成 `LanSyncTransport`（薄封装；host/port 来自 `peer.lastHost`/`peer.lastPort`），**不得**顺手改任何 LAN 行为。
- `'webdav'` 分支 = `WebDavTransport`，凭据来自**注入点** `WebDavCredentialProvider`：
  - `peer.endpoint`（WebDAV 根地址）、`peer.remoteUser`（账号）来自**库里的 peer 行**；
  - **口令**：按 W3 §6.2 裁决，默认**不落库**（`remote_secret` 为 NULL）⇒ 运行期口令由 `WebDavCredentialProvider` **现问**，**引擎不得**从库里读口令明文，**不得**把口令写进日志/异常消息。
  - 库里 `remote_secret` 非 NULL（有本地密钥保护器时）⇒ 由 provider 负责解密后提供；**引擎不碰加密细节**。
- **未知 `transport` 值** ⇒ 抛带明确 code 的异常（**不得**静默回落到 LAN）。

## 3. 游标与幂等的硬判据

| # | 判据 |
|---|---|
| C1 | **同批吃两次**：同一批 ops 连续提交两次 ⇒ 第二次**逐条不产生新应用、不重复计冲突**（引擎现有的 `_readAppliedVersion` 版本比较必须继续生效）。 |
| C2 | **游标推进**：WebDAV 通道下，`cursorLamport` / `cursorDeviceId` 按批次内 ops 的最大 `(lamport, deviceId)` 推进，与 LAN 通道**同一套算法**（不要另起一套 WebDAV 专用游标）。 |
| C3 | **通道隔离**：同一台机器在 `lan` 与 `webdav` 两行上各推进各的游标，**互不干扰**（不得共用游标字段语义）。 |
| C4 | **空批次**：对端无新数据（空 ops）⇒ 游标**不推进**、不报错、返回零计数。 |
| C5 | **失败不推进**：传输抛异常 ⇒ 游标**保持原值**（不得留下半推进状态）。 |
| C6 | **既有行为不回归**：`syncWithPeer` 的既有返回结构（`applied`/`conflicts`/`skipped`/`pulled`/`pushed`/`cursor`）与既有 LAN 用例**逐字一致**。 |

## 4. 写集

- `packages\core_sync\lib\src\engine.dart`
- `packages\core_sync\lib\src\transport_base.dart`（**仅**新增 `LanSyncTransport` 与工厂函数；**不得**改 `WebDavTransport`、不得改 `SyncTransport` 抽象方法的签名）
- `packages\core_sync\lib\src\pairing.dart`（**仅** §9.1 的「重复导入保留已有拉取游标」修正；**不得**改 `PeerCredential` 的字段、`upsertPeerFromCredential` 的签名，也**不得**改 `pairWithPeer` 的任何一行）
- `packages\core_sync\test\b81_webdav_engine_test.dart`（**新建**）
- `packages\core_sync\test\b81_scan_pairing_test.dart`（**仅**追加 §9.1 的游标保留用例；既有用例一条不删不改）
- `packages\core_sync\lib\core_sync.dart`（**仅**追加导出，如需要）

不得改 `packages\core_sync\lib\src\{peer_store,transport,protocol,crypto,discovery,webdav_transport}.dart`、`packages\core_db\**`、`apps\**`、`docs\**`；不得做任何 git 写操作。

## 5. 测试要求（新建 `b81_webdav_engine_test.dart`）

1. **工厂路由（好/坏样本）**：`'lan'` → 得到 LAN 传输；`'webdav'` → 得到 WebDAV 传输；**未知值** ⇒ 抛异常（**不是**静默回落）。
2. **C1 幂等**：同批 ops 吃两次 ⇒ 第二次 `applied == 0` 且库内行数不变。
3. **C2 游标**：WebDAV 通道推进后的 `cursorLamport`/`cursorDeviceId` 与 LAN 通道**同一算法**的结果一致（用同一批 ops 跑两条通道对比）。
4. **C3 通道隔离**：同机 `lan` + `webdav` 两行 ⇒ 游标各自独立。
5. **C4 空批次**：不推进、不报错。
6. **C5 失败不推进**：传输抛异常 ⇒ 游标不变。
7. **凭据流**：WebDAV 通道**不传口令**时 ⇒ 引擎走 `WebDavCredentialProvider` 现问；断言**日志/异常消息里没有口令明文**（含 provider 返回值）。
8. **既有 LAN 用例零删改**：`engine_test.dart` 一条不动。

## 6. 门禁

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\dart.bat' analyze      # 期望逐字 "No issues found!"，exit 0
& 'F:\soft\flutter\flutter\bin\dart.bat' test --reporter compact   # exit 0
```
- 在 `packages\core_sync` 目录内跑，镜像**进程内**设置；`dart analyze` 的 stdout **不要走管道**（控制台句柄错误 0xE9），重定向到文件再回读。
- **基线以盘上实测为准**（W3 收工时的 core_sync 总数），报告写清「基线 + 本棒新增 N」并自洽。
- **不要**跑 `flutter test`；**不要**并发跑 `packages\core_sync` 的 `dart test`（同一包会撞构建缓存）。
- Dart 源 **LF、无 BOM、无 `print(`**。

## 7. 不做清单

不改协议报文、不改发现、不改 WebDAV 目录布局与批量上限常量、不做桌面/移动端 UI（属 W5/W6）、不实现 `WebDavTransport.pair()` 的完整 WebDAV 配对握手（属 W3 的配对路径）、不出包、不抬版本。

## 8. 诚实边界（必须写进报告）

- 本棒**没有真实 WebDAV 服务器**（Nextcloud/ownCloud/NAS）⇒ WebDAV 通道的端到端只能靠 W2 的自造夹具；
- `MOVE` 遇 `405/501` 的**真实翻转**只有注入式退化路径覆盖，未做真服务器翻转端到端测；
- 真机、真实网络、真实 NAS 均未验。

## 9. 控制器追加（2026-12-12 · 派工前最后一处订正）

### 9.1 C7 重复导入必须**保留已有拉取游标**（W3Q 遗留缺陷，本棒修掉）

**事实（控制器亲读盘上源码）**：`packages\core_sync\lib\src\pairing.dart:386-388` 把
`cursorLamport: 0` / `cursorDeviceId: ''` / `lastSyncAt: 0` **硬编码**在
`upsertPeerFromCredential` 的落库行上。A6 的字段口径面向的是「**新建行**」，
于是**重复导入**（同一 `peerDeviceId` 第二次扫码导入）会把游标**复位为 0**
⇒ 手机会**重拉全部历史批次**，可能重复应用 op。

**修正口径（本棒落地，逐字）**：

- **新建行**（库中无此 `peerDeviceId`）⇒ `cursorLamport=0`、`cursorDeviceId=''`、
  `lastSyncAt=0`（与 A6 逐字一致）。
- **已存在的行**（重复导入）⇒ `cursorLamport` / `cursorDeviceId` / `lastSyncAt`
  **保留原值，一个字节都不许改**；其余字段（`lastHost` / `lastPort` /
  `displayName` / `secretHash` / `secretSalt` / `updatedAt` / `rev`）照常更新
  （`createdAt` 仍保留、`rev` 仍 +1，与现有幂等语义一致）。
- **判别性测试必须好/坏样本对照**：
  - **好样本**：先导入一次 ⇒ 把该行的游标推进到非零（`cursorLamport>0`、
    `cursorDeviceId` 非空、`lastSyncAt>0`）⇒ 再导入一次 ⇒ 三个字段**逐字不变**，
    且库里**仍只有一行**、`createdAt` 不变、`rev` 抬了 1。
  - **坏样本（防「保留逻辑写反」）**：推进过游标之后再导入**另一个** peer ⇒
    新行的游标必须是 `0` / `''` / `0`（**不许**被旧行的游标污染）。
- **不得**改 `PeerCredential` 的字段与 `upsertPeerFromCredential` 的**签名**；
  **不得**改 `pairWithPeer` 的任何一行；`b81_scan_pairing_test.dart` 的既有用例
  一条不删不改。

### 9.2 门禁与并发（本棒与 apps/desktop 棒并行，故写死）

- **本棒门禁不得与 `apps\desktop` 的 `flutter test` 并发**：后者会编译
  `core_sync` 源码，可能读到改到一半的文件。若本棒门禁报出 `core_sync` 侧
  编译错误 ⇒ **等 2 分钟重跑**再判定，**不要**当成真错误改代码。
- **本棒不要跑 `flutter test`**；`packages\core_sync` 的 `dart test` **不要**与
  另一个 core_sync 棒次并发（同一包撞构建缓存）。
- 基线以盘上实测为准：**W3Q 收工时 core_sync 总数 = 115**（控制器亲跑证据：
  `reports\gate-w3q-test.txt`，末行 `+115: All tests passed!`）。报告写清
  「基线 115 + 本棒新增 N」并自洽。
