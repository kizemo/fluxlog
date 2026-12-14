# B82-Q 派工书 · 扫码配对（PC 出码 + 手机深链导入）

> 本文件含**两段独立契约**，写集不相交但**必须串行**（B 段依赖 A 段产出的 API，串行才不会写出编译不过的代码）。
> - **A 段 = W3Q**：`packages\core_sync` 侧「免口令落 peer 行」的 API（core_sync 通道）。
> - **B 段 = B82-Q**：`apps\desktop` 侧「桌面出二维码 + 手机深链导入」（apps/desktop 通道）。
> 唯一真源仍是 `AGENTS.md`（§2 R1–R9）。本派工书与 `docs\b82-lan-qr-decisions.md`（D1–D8 / Q1–Q3 裁决）配套，**冲突时以本文件 §2–§4 的逐字规格为准**。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | **B82-L0 已收工**（`DiscoveryFailureKind` / `DiscoveryException(message, [cause, kind])` / `classifyDiscoveryFailure` 已在盘上）。**B82-L1a 收工后**才能派 B 段（apps/desktop 写集重叠）。A 段要求 **B81-W3 收工**（同一 core_sync 写集）。 |
| 写集 | A 段见 §2.4；B 段见 §3.6。**任何越界改动 = 违规**（R1）。 |
| 不做 | 不改协议版本号、不改端口常量、不改发现报文格式、不做应用内相机扫码（不引 `mobile_scanner`/ML Kit）、不抬版本、不出包、不打 tag、不发 Release。 |

## 1. 为什么是这个形态（事实，不是猜测）

只读取证（`apps/desktop/lib/src/mobile/mobile_sync_tab.dart`、`sync_page.dart`、`packages/core_sync/lib/src/{transport,pairing,protocol}.dart`）坐实：

1. **手机端不跑 HTTP 同步服务器**：`mobile_sync_tab.dart` 内无任何 `SyncServer` 字面量；其发现应答固定 `httpPort: 0`（`:182`）。⇒ **桌面端永远无法直连手机**，桌面→手机方向本批**不存在**（与 `docs\b82-lan-qr-decisions.md` D2 口径一致）。
2. **桌面端唯一写 `sync_peer` 行的路径是 `PairingService.pairWithPeer`**，而它**必经一次 HTTP `POST /fluxlog/pair` 往返**（`packages/core_sync/lib/src/pairing.dart:138-145`）。`pairing.dart` 内**没有第二个写 peer 行的方法** ⇒ 「免口令建 peer」的 API **不存在，必须新写**。
3. **免口令建行在手机侧是充分的**：桌面端 `syncWithPeer` 的对端只需 `secretHash`（= 双方共享会话密钥）+ `lastHost`/`lastPort`；手机拿到二维码里的 `key`（= 桌面 `sessionKey`）与 `host/port` 即可**立即** push+pull。
4. **桌面端为手机建 peer 行在本批无功能价值**：桌面→手机方向不存在（见 1.1），桌面侧那行只能让 UI 多一个条目、且 `lastPort=0` 会让桌面自己的「同步」按钮抛 `peer "…" has no known address`。⇒ **本批不做桌面侧登记手机**，列为诚实边界。

## 2. A 段契约（W3Q）· core_sync「免口令落 peer 行」

### 2.1 目标

新增**一个**公开 API：在**不做 HTTP 配对往返、不接触明文口令**的前提下，用「对端身份 + 共享会话密钥」直接落/更新一行 `sync_peer`（`transport='lan'`）。供手机扫码导入时调用。

### 2.2 新增公开面（**逐字规格，签名不得漂移**）

在 `packages\core_sync\lib\src\pairing.dart` 新增：

```dart
/// 扫码配对带来的对端凭据快照。
///
/// [sessionKeyBase64] 是**共享会话密钥**（32 字节的 base64），不是口令哈希：
/// 局域网通道里双方共用同一把对称密钥（`secretHash` 存的就是它）。
/// 口令明文**永不**出现在这个对象里。
class PeerCredential {
  /// Creates a credential snapshot.
  const PeerCredential({
    required this.peerDeviceId,
    required this.peerMachineCode,
    required this.peerDisplayName,
    required this.host,
    required this.port,
    required this.sessionKeyBase64,
    required this.saltBase64,
  });

  final String peerDeviceId;      // 对端 device id（sync_peer.id）
  final String peerMachineCode;   // 对端机器码（唯一键的一半）
  final String peerDisplayName;   // 对端显示名（可空串）
  final String host;              // 对端 HTTP 服务地址
  final int port;                 // 对端 HTTP 服务端口（1..65535）
  final String sessionKeyBase64;  // base64 的 32 字节会话密钥
  final String saltBase64;        // base64 的配对 salt
}
```

`PairingService` 上新增（**不改 `pairWithPeer` 的任何既有命名参数**）：

```dart
  /// 免口令落 peer 行（扫码配对用）。
  ///
  /// 与 [pairWithPeer] 的区别：**不发任何网络请求**，也不接触明文口令。
  /// 同一对端重复调用 = 更新同一行（幂等），不是插第二行。
  Future<SyncPeerRow> upsertPeerFromCredential({
    required PeerCredential credential,
    String transport = 'lan',
  });
```

### 2.3 行为硬判据（逐条可测）

| # | 判据 |
|---|---|
| A1 | `sessionKeyBase64` **base64 解码失败** ⇒ 抛 `PairingException(SyncErrorCodes.badSignature, ...)`，**不落库**（好/坏样本对照：坏样本 = 一段非 base64 字符串）。 |
| A2 | 解码后**长度 ≠ `sessionKeyLength`（32）** ⇒ 同样抛 `PairingException`，**不落库**。 |
| A3 | `peerDeviceId` 与**本机 device id 相同** ⇒ 拒绝（拒绝自配对），**不落库**。 |
| A4 | `port <= 0 \|\| port > 65535` 或 `host` 为空 ⇒ 抛 `PairingException`，**不落库**。 |
| A5 | `peerMachineCode` 为空 ⇒ 抛 `PairingException`，**不落库**。 |
| A6 | 落库字段**逐字**：`id=peerDeviceId`、`machineCode=peerMachineCode`、`displayName=peerDisplayName`、`secretHash=sessionKeyBase64`、`secretSalt=saltBase64`、`transport=transport`（默认 `'lan'`）、`lastHost=host`、`lastPort=port`、`cursorLamport=0`、`cursorDeviceId=''`、`lastSyncAt=0`、`createdAt/updatedAt=nowMillis()`、`deletedAt=null`、`originDeviceId=本机 device id`、`rev=1`。**不得**写入 v12 的 `endpoint`/`remote_user`/`remote_secret`/`remote_secret_salt`（LAN 通道用不上 ⇒ 留 NULL）。 |
| A7 | **幂等**：同一 `peerDeviceId` 调两次 ⇒ **库中仍只有一行**（不是两行），第二次更新 `updatedAt`/`rev`，`createdAt` 不变。 |
| A8 | **口令明文零落盘**：本 API 的入参里**根本没有**口令字段；新增用例断言全库扫描**没有任何单元格**等于口令明文（用 `secretHash` 反向证明）。 |
| A9 | **不越界**：`transport` 只接受 `'lan'`（本 API 的用途）；传别的值 ⇒ 抛 `PairingException`。`'webdav'` 的落库属 W3 的 `pairWithPeer` 路径，不要在这里开口子。 |
| A10 | **既有 API 一字不改**：`pairWithPeer` 的签名、行为、落库字段**逐字不变**；既有用例一条不删不改。 |

### 2.4 A 段写集

- `packages\core_sync\lib\src\pairing.dart`
- `packages\core_sync\test\b81_scan_pairing_test.dart`（**新建**）
- `packages\core_sync\lib\core_sync.dart`（**仅**追加导出 `PeerCredential`，如需要）

**不得**改 `peer_store.dart`（那是 W3 的写集）、`protocol.dart`、`transport.dart`、`engine.dart`、`discovery.dart`、`webdav_transport.dart`、`transport_base.dart`；不得改 `packages\core_db\**`；不得改 `apps\**`。

### 2.5 A 段门禁

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\dart.bat' analyze      # 期望逐字 "No issues found!"，exit 0
& 'F:\soft\flutter\flutter\bin\dart.bat' test --reporter compact   # exit 0
```
基线：`packages\core_sync` 当前 **67 + W3 本棒新增 N**（以派工时盘上实测为准，报告里写清基线与新增数）。`dart analyze` 的 stdout **不要走管道**（控制台句柄错误 0xE9），重定向到文件再回读。Dart 源 **LF / 无 BOM / 无 `print(`**。**不得跑 `flutter test`**（apps/desktop 侧另有 worker 在跑）。

## 3. B 段契约（B82-Q）· 桌面出码 + 手机深链导入

### 3.1 二维码内容（**逐字格式，URL 编码由实现决定，字段名不得改**）

```
fluxlog://pair?v=1&host=<本机局域网IPv4>&port=<实际绑定端口>&mc=<本机机器码>&did=<本机deviceId>&name=<本机显示名>&salt=<base64 salt>&key=<base64会话密钥>&exp=<过期时刻epoch毫秒>
```

| 字段 | 来源（桌面端） | 约束 |
|---|---|---|
| `v` | 常量 `1` | 协议版本 |
| `host` | **本机局域网 IPv4**（新写代码取，见 §3.3） | 不得是 `127.x`、不得是 `169.254.x`、**必须排除虚拟网卡**（本机 `vEthernet (Default Switch)` = `172.28.192.1/20`） |
| `port` | `SyncServer.port`（**实际绑定端口**，可能是临时端口，**不是** `preferredPort`） | 1..65535 |
| `mc` | 桌面端 `machineCode`（`generateMachineCode(deviceId, utf8.encode(deviceId))`） | 非空 |
| `did` | 桌面端 `deviceId`（`syncEngineProvider.localDeviceId()`） | 非空 |
| `name` | 桌面端显示名 | 可空串 |
| `salt` | `SyncLocalCredential.saltBase64`（base64） | 非空 |
| `key` | `base64Encode(SyncLocalCredential.sessionKey)` | 解码后 32 字节 |
| `exp` | `now + 10 分钟`（epoch 毫秒） | 过期即废 |

- **`exp` 过期后手机必须拒绝导入**（坏样本：过期时间戳）。
- **二维码内容含明文会话密钥** ⇒ 等价长期凭据：**禁止进日志**（不 `print`、不写进异常消息、不进 `toString`）、禁止落盘（除手机侧落 `sync_peer.secretHash` 这一处必要落库）、只在屏幕上渲染。**有效期 10 分钟**。UI 文案要写明「二维码等同于把配对权限交给对方，请勿截图外传」。
- 桌面端**必须先有本机凭据**（`loadLocalCredential()` 返回 null ⇒ 不出码，提示「请先完成一次口令配对」）；**必须先起服务**（端口取实际绑定值 ⇒ 未起服务时按钮不可用）。
- **控制器已核对（2026-12-12）**：`sync_page.dart:480` 的 `SyncServer` 是用 `sessionKey: credential.sessionKey` + `saltBase64: credential.saltBase64` 构造的，而 `transport.dart` 的 `_expectedSessionKey` 对**持久化的 sessionKey 原样返回、绝不重新派生** ⇒ 二维码里的 `key`（= `base64Encode(credential.sessionKey)`）**正是**桌面服务端用来解密的那把 key，`salt`（= `credential.saltBase64`）**正是**服务端配对用的 salt。**不许**另造一把 key、**不许**用口令重新派生、**不许**把 `salt` 换成别的值。
- 出码读的是**本机** `ref.read(pairingServiceProvider).loadLocalCredential()`（`apps\desktop\lib\src\providers.dart:50` 提供该 service；`sync_page.dart:223` 已有同样用法）⇒ 拿不到凭据就**不出码**。

### 3.2 手机侧深链链路（Android）

- `AndroidManifest.xml`：`MainActivity` 上**新增**一个 `<intent-filter>`：
  ```xml
  <intent-filter>
      <action android:name="android.intent.action.VIEW" />
      <category android:name="android.intent.category.DEFAULT" />
      <category android:name="android.intent.category.BROWSABLE" />
      <data android:scheme="fluxlog" android:host="pair" />
  </intent-filter>
  ```
  **其余一行不动**（`launchMode="singleTop"` 保持）。
- `MainActivity.kt`（真实路径 `apps\desktop\android\app\src\main\kotlin\com\fluxlog\app\MainActivity.kt`，`package com.fluxlog.app`）：
  - **必须实现 `override fun onNewIntent(intent: Intent)`**（`singleTop` 下 App 在前台时深链只走这里，不实现就**静默丢弃** ⇒ 判别性要求）。
  - 新增通道 `com.fluxlog.app/deeplink`，方法名：`getInitialLink`（冷启动取首个深链，返回 `String?`）、Dart 侧注册后 Kotlin 用 `invokeMethod("onDeepLink", uri)` 推送。
- Dart 侧：新增 `apps\desktop\lib\src\sync\scan_pair_deep_link.dart`（文件名用英文 ASCII）：
  - `Future<String?> readInitialDeepLink()`（调 `getInitialLink`）、`void onDeepLink(void Function(String uri) cb)`（注册 `onDeepLink`）。
  - **Windows 桌面端也跑同一份 Dart 代码** ⇒ 所有通道调用必须 **try/catch `MissingPluginException`**（Windows 没有 Kotlin 侧），不得抛到 UI。
  - 解析器**必须是纯函数**：`ScanPairPayload? parseScanPairUri(String uri)` —— 校验 scheme/host/`v`/必填字段/`exp` 未过期/`key` base64 且 32 字节，**任何一项不合格返回 null**（不抛异常）。

### 3.3 桌面端出码（`sync_page.dart`）

- 「显示配对二维码」按钮：**仅在服务已启动**时可用（端口 = `server.port`）。
- 取本机 IPv4：**新写**（全仓当前无 `NetworkInterface` 代码，`sync_page.dart` 已 `import 'dart:io'` ⇒ **无需新依赖**）：
  - 候选 = `NetworkInterface.list()` 中所有 IPv4，排除：loopback（`127.x`）、link-local（`169.254.x`）、**虚拟网卡**（接口名含 `vEthernet` / `Hyper-V` / `Virtual` / `VMware` / `Loopback`，以及地址落在 `172.16.0.0/12`、`192.168.x` 之外的本机虚拟段 —— 以**接口名**判定为准）。
  - 候选 **0 个** ⇒ 不出码，提示「未找到局域网 IP，请检查网络连接」。
  - 候选 **多个** ⇒ 用一个**下拉选择器**让用户选（默认选第一个），**不得**静默挑一个。
- 二维码渲染：新增依赖 `qr_flutter: ^4.1.0`（**只加在 `apps\desktop\pubspec.yaml`**）。**首次 `flutter pub get` 需要联网**（本机 pub 缓存里**没有** `qr_flutter`/`qr`）：必须用腾讯镜像 `PUB_HOSTED_URL=https://pub.flutter-io.cn` 跑一次并**贴出取包结果**；**取不到就停下来报告控制器**，不许静默降级、不许改用文字码顶替。
- 二维码下方展示**可读**信息：设备名、IP:端口、有效期截止时刻。**不展示** `key`/`salt` 明文。

### 3.4 手机侧导入（`mobile_sync_tab.dart`）

- 深链到达 ⇒ 移动端同步页弹出确认（「检测到配对请求：来自 <name>（<host>:<port>），是否导入？」），**用户确认后**才落库。
- 确认 ⇒ 调 **A 段 §2.2 的 `upsertPeerFromCredential`**（`transport='lan'`）⇒ peer 列表出现该设备 ⇒ 用户点「立即同步」即可 push+pull。
- `exp` 过期 ⇒ 提示「该二维码已过期，请让电脑重新生成」，**不落库**。
- 导入后**必须**能立刻同步：A 段 API 落行的 `lastHost`/`lastPort`/`secretHash` 三项齐 ⇒ `syncWithPeer` 不再抛「no known address」。

### 3.5 文案与测试

- **桌面端新文案** ⇒ 走 `l10n\parts\shell.dart`（abstract + zh + en）+ `l10n\l10n_keys.dart`（常量 + `byGetter`）+ `apps\desktop\test\l10n_harness.dart`（**必须**：新 getter 还要登记进这里的 `l10nAccessors` 表，不登记 `l10n_base_test.dart` 的 `l10nAccessors.length` 断言必红），并把 `apps\desktop\test\l10n_base_test.dart` 的两个硬数 **858 → 858+N、932 → 932+N**（N = 本棒新增 getter 条数）；**中英文案必须不同**（白名单只有 2 条）。
- **硬数订正（控制器 2026-12-12 盘上实测）**：现状是 `byGetter.length == 858`、`l10nAccessors.length == 858`、`byListGetter.length == 6`、`byMethod.length == 68`、合计 **932**。契约早前写的「853 / 927」**作废**，按 858 / 932 起步。
- **插值方法**：本棒**默认不新增**插值方法（`byMethod` 硬数 68 保持不动）；若确实新增了插值方法，`byMethod.length` 与合计数**同步 +N**，并在报告里写清 N 是几。
- **移动端文案** ⇒ 走 `mobile_strings.dart`；**不进** `l10n_keys.dart`、**不撞**桌面硬数。
- 新增测试 `apps\desktop\test\b82_scan_pair_test.dart`（新建），至少覆盖：
  1. `parseScanPairUri` **好样本**：合法 URI ⇒ 字段逐字正确；
  2. **坏样本**：过期 `exp` / 缺 `key` / `key` 非 base64 / `key` 解码后 32 字节以外的长度 / scheme 不是 `fluxlog` / `v != 1` ⇒ **全部返回 null**；
  3. **静态防回归断言**：读源码断言 `AndroidManifest.xml` 里存在 `android:scheme="fluxlog"` 且 `MainActivity.kt` 里存在 `onNewIntent`；读源码断言 `sync_page.dart` 里有 `NetworkInterface` 用法**且**排除了虚拟网卡（关键字存在性断言）；
  4. **二维码内容不入日志**：断言产出 URI 的代码路径里没有 `print(`/`debugPrint(`（读源码断言）。
- **既有 desktop 用例一条不删不改**；`l10n_base_test.dart` 只许改上面那几个硬数（别的断言一个字不动）。

### 3.6 B 段写集

- `apps\desktop\pubspec.yaml`（**只加** `qr_flutter` 一条）
- `apps\desktop\lib\src\pages\sync_page.dart`
- `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`
- `apps\desktop\lib\src\l10n\parts\shell.dart`、`apps\desktop\lib\src\l10n\l10n_keys.dart`、`apps\desktop\lib\src\mobile\mobile_strings.dart`
- `apps\desktop\lib\src\sync\scan_pair_deep_link.dart`（**新建**）、`apps\desktop\lib\src\sync\scan_pair_qr.dart`（**新建**，出码 + 纯函数解析）
- `apps\desktop\android\app\src\main\AndroidManifest.xml`、`apps\desktop\android\app\src\main\kotlin\com\fluxlog\app\MainActivity.kt`
- `apps\desktop\test\b82_scan_pair_test.dart`（**新建**）、`apps\desktop\test\l10n_base_test.dart`（**只许改那几个硬数**）、`apps\desktop\test\l10n_harness.dart`（**必须**：登记新 getter 到 `l10nAccessors`）

不得改 `packages\**`（A 段的 API 由控制器另行派工）、`apps\desktop\lib\src\lan_discovery_responder.dart`（L1a 产物）、`docs\**`。

### 3.6.1 控制器补充的落点事实（2026-12-12 已核对盘上源码）

1. **Manifest**：新的 `<intent-filter>` 必须**加在现有那个 `<activity>` 标签内部**、与 `MAIN/LAUNCHER` 那个**并列**；**不得**新建第二个 `<activity>`、**不得**动 `android:launchMode="singleTop"` 与其它任何一行属性。
2. **`MainActivity.kt`**（现 184 行，`package com.fluxlog.app`）：`configureFlutterEngine` 里**追加**一个 `MethodChannel(binaryMessenger, "com.fluxlog.app/deeplink")`，**一个字都不许动**现有的 `"com.fluxlog.app/notify"` 通道与它的三个方法分支。**必须**新增 `override fun onNewIntent(intent: Intent)`：先 `super.onNewIntent(intent)` + `setIntent(intent)`，再 `invokeMethod("onDeepLink", intent.data?.toString())`（`intent.data` 为 null 时**不要**调）。冷启动的 `getInitialLink` 从 `intent?.data?.toString()` 取。
3. **桌面凭据与端口的真实来源**（`sync_page.dart`）：`_machineCode`（`:235` 由 `generateMachineCode(deviceId, utf8.encode(deviceId))` 得出）、`_deviceId`、`_serverPort`（`:503` = `server.port`，**实际绑定端口**）、`_nameController` 里的显示名。出码按钮的可用条件 = `_serverRunning == true` 且 `loadLocalCredential()` 返回非 null。
4. **A 段 API 已在盘上**：`packages\core_sync\lib\src\pairing.dart:312` 的 `upsertPeerFromCredential({required PeerCredential credential, String transport = 'lan'})` 已落地（`core_sync.dart` 已 `export 'src/pairing.dart'` ⇒ `PeerCredential` 直接可用）。手机侧导入时 `transport` 传 `'lan'`。
5. **基线**：`apps\desktop` 当前 **1708**（控制器亲跑证据 `reports\gate-l1b-test.txt`，末行 `+1708: All tests passed!`）。报告写清「基线 1708 + 本棒新增 N」并自洽。

### 3.7 B 段门禁

- **跑测试前必须先改名挪走测试缓存**（否则 OS Error 183 永久挂死）：
  ```powershell
  Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' "F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_$(Get-Date -Format yyyyMMddHHmmss)"
  ```
  （若 `Move-Item` 被拦，改用 `[System.IO.Directory]::Move` + 绝对路径；**改名挪走，不许删**。）
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ **逐字** `No issues found!`（**只在 `apps\desktop` 目录内跑**；仓库根跑会连带扫 `tools\gates` 产生 20 条噪声 issue，不算数）
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ exit 0（报告写清「既有总数 + 本棒新增条数」）
- `flutter pub get`（仅因新增 `qr_flutter`）须在**镜像进程内**（`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'`）于 `apps\desktop` 目录内成功，**贴出取包结果**。**取不到就停下来报告控制器**，不许静默降级、不许改用文字码顶替。
- **与 `packages\core_sync` 的门禁不得并发**：`flutter test` 会编译 `core_sync` 源码 ⇒ 若报出 `core_sync` 侧编译错误，**等 2 分钟重跑**再判定，不要当成真错误改代码。本棒**不得**跑 `packages\core_sync` 的 `dart test`。
- Dart/Kotlin 源 **LF、无 BOM、无 `print(`**；`.ps1` 若新建则纯 ASCII + CRLF + 无 BOM。
- **stdout 不要走管道**（控制台句柄错误 0xE9）：`analyze` / `test` 的输出**重定向到文件**再回读；`flutter test ... | Select-Object -Last N` 会提前关管道造成 exit 1 伪失败。

## 4. 诚实边界（本批**不做 / 无法验证**）

1. **桌面→手机方向不存在**：手机不跑 HTTP 服务器（§1.1）⇒ 桌面推不出数据给手机；**数据流是「手机拉 + 手机推」一次往返完成**（`syncWithPeer` 一次往返同时 push+pull）。
2. **桌面端 peer 列表不会出现手机**：桌面侧为手机建行无功能价值（§1.4）⇒ 本批不做；手机导入后，桌面 UI 里看不到这台手机。
3. **二维码含明文会话密钥**：10 分钟有效期 + 不入日志 + 只在屏幕渲染；**被拍屏/拍照即等同泄露**。真正的强保护需要独立的「一次性配对码 + 公钥协商」，本批不做。
4. **真机未验**：系统相机扫码唤起、Android `singleTop` 下 `onNewIntent` 送达、Android 深链实际拉起 App —— **全部未在真机跑过**，只能由用户在真机上确认。
5. **`qr_flutter` 首次取包需要联网**：本机 pub 缓存无该包；取不到则本棒**卡住**（不降级）。
6. 桌面端的「多网卡选 IP」是**交互式选择**，不是自动判定同网段。

## 5. 报告格式

① 改了哪些文件、各自行数；② 门禁逐字输出（analyze + test 尾部 + 总数 = 基线 + 新增）；③ A 段 §2.3 的 A1–A10 **逐条**对应到哪个用例；④ B 段二维码内容**实际长什么样**（贴一个真实样例，深链里的 IP/端口用脱敏值）；⑤ `flutter pub get` 取包结果；⑥ 越界比对 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain -uall`；⑦ 诚实边界（尤其 §4 的 1/3/4）；⑧ 假设与阻塞。
