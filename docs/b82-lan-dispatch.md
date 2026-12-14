# B82-L 派工书 · 局域网发现修复（RC-1 主根因 + RC-3 权限 + RC-4 诊断）

> **合同性质**：本文件是本批**唯一实现契约**。与 `docs\b82-lan-qr-decisions.md` 冲突时以**用户当轮决定 > 派工书 > 裁决台账 > 计划正文**为准。
> **上位真源（必读，按顺序）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 **R1 / R2 / R4 / R5**
> 2. `F:\soft\00selfmade\fluxlog\docs\b82-lan-qr-decisions.md` §2（RC-1/RC-3/RC-4 根因）、§3（D1–D4 裁决）
> 3. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\discovery.dart`（**扫描端 + 应答端**）
> 4. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\protocol.dart`（`DiscoveryResponse` 在 `:103`，`fromJson` 在 `:115-124`）
> 5. `F:\soft\00selfmade\fluxlog\apps\desktop\lib\src\pages\sync_page.dart`（桌面同步页）
> 6. `F:\soft\00selfmade\fluxlog\apps\desktop\lib\src\mobile\mobile_sync_tab.dart` + `mobile_strings.dart`（移动端同步页与其文案体系）
> 7. `F:\soft\00selfmade\fluxlog\apps\desktop\android\app\src\main\AndroidManifest.xml`

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B82 · 局域网发现修复**，分 **L0**（core_sync 诊断编码）与 **L1**（apps/desktop 接线）**两棒，串行**（L1 依赖 L0 的 API） |
| L0 写集 | `packages\core_sync\lib\src\discovery.dart`；`packages\core_sync\test\discovery_test.dart` |
| L1 写集 | `apps\desktop\lib\src\pages\sync_page.dart`；`apps\desktop\lib\src\mobile\mobile_sync_tab.dart`；`apps\desktop\lib\src\mobile\mobile_strings.dart`；`apps\desktop\android\app\src\main\AndroidManifest.xml`；`apps\desktop\test\**`（新增测试 + 必要的既有测试适配） |
| 前置 | **W2（B81 WebDAV 传输）必须已收工** —— 本批 L0 要在 `packages\core_sync` 里跑 `dart test`，与 W2 并发会撞构建缓存（OS Error 183 同源问题）。**若 W2 未落地 ⇒ 停下来报告控制器。** |
| 与 B81 的关系 | 本批**抢在 W5/W6 之前**落地，因为 W5/W6 要写同两个 UI 文件（`sync_page.dart` / `mobile_sync_tab.dart`）⇒ 本批结束后 W5/W6 才能起 |

---

## 1. 背景（为什么「手机/PC 互相发现不了」）

| 编号 | 根因 | 实据 |
|---|---|---|
| **RC-1** | `DiscoveryResponder` 全仓**只有定义 + 单测，没有生产实例化点** ⇒ **桌面端从不应答探测包**；移动端也没有 responder ⇒ **两个方向都扫不到** | `discovery.dart:77` 是唯一定义处；`sync_page.dart:405-453` 的 `_startServer()` 只起 `SyncServer` |
| **RC-3** | `AndroidManifest.xml` 只有 4 条权限，**缺 `CHANGE_WIFI_MULTICAST_STATE`**（另缺 `ACCESS_WIFI_STATE`） | `AndroidManifest.xml:3/5/9/10` |
| **RC-4** | 广播开关失败与发送失败被**静默 catch**（`discovery.dart:206-210`、`:279-283`），监听 `onError` 是空块（`:228-230`）⇒ 「广播没发出去」与「对方没应答」**都表现为空列表**，不可区分；移动端更粗（`mobile_sync_tab.dart:198-208` 直接 `catch (Object)` 吞一切），且 `mobileSyncScanFailed` 文案把端口占用等误报成「Wi-Fi 没开」 | 见上 |

> **已排除**：协议格式、`protocolVersion`、端口占用、绑定地址、多网卡路由（以太网 metric 25 胜出，广播走 `192.168.1.8`）。**Windows 防火墙不是主因**：`fluxlog LAN sync (B78)` 规则的 RemoteAddress 是 `192.168.1.0/24`，本机以太网正是 `192.168.1.8/24` ⇒ 同网段手机不受影响（见裁决台账 §2 RC-5）。

---

## 2. L0：core_sync 侧把「扫描失败原因」编码出来

### 2.1 最小连带设计（控制器裁决，**必须照此实现**）

**保持 `discoverLanDevices(...)` 的签名与返回类型不变**（`Future<List<DiscoveredDevice>>`）：

- **对方没应答** ⇒ 仍返回**空列表**（既有行为逐字不变，既有 38 例与两端测试夹具零连带）。
- **广播根本发不出去**（`broadcastEnabled` 抛 `SocketException` / send 抛 `SocketException` / socket 绑定失败）⇒ **抛 `DiscoveryException`，并带可辨的失败类别**。

> **为什么不用「返回结果对象」**：改返回类型会连带 `apps\desktop\lib\src\providers.dart:68-78` 的 `SyncDeviceScanner` typedef、两端 UI、以及 5 处既有测试 override ⇒ 违反 G1「既有 1680 / 38 例逐条不删不改」。异常通道是**加法**，不破坏任何既有调用方。

### 2.2 具体要求

1. `DiscoveryException` 增加**可选命名参数**（如 `kind`），默认值保持既有构造调用**仍能编译**（既有调用点：`discovery.dart:122-127`、`:199-202`）。
2. 失败类别至少可区分这三种（用**枚举**或**常量字符串**，二选一但要显式）：
   - `broadcastDisabled` —— `socket.broadcastEnabled = true` 抛错（多播被系统/网卡拒绝）；
   - `sendFailed` —— 探测包**发不出去**；
   - `bindFailed` —— 扫描 socket 或应答 socket 绑定失败。
3. **可测性要求**：把「现象 ⇒ 类别」的判定抽成**纯函数**（如 `classifyDiscoveryFailure({required bool broadcastOk, required int sendFailures, required bool bindOk})`），使**好/坏样本都能直接单测**；`discoverLanDevices` 内部调用它。
   - ✅ 好样本：`sendFailures > 0` ⇒ `sendFailed`；
   - ✅ 坏样本：`broadcastOk == false` ⇒ `broadcastDisabled`；
   - ✅ 对照样本：三者都正常但**无人应答** ⇒ **不抛异常、返回空列表**（这一条就是「0 命中不算证据」的反面：必须证明空列表≠抛异常）。
4. `DiscoveryResponder.start()` 绑定端口失败（`discovery.dart:122-127`）也要带 `kind`（如 `bindFailed`），以便 UI 区分「UDP 41337 被占」与「TCP 端口被占」。

### 2.3 L0 测试（`packages\core_sync\test\discovery_test.dart`，**既有 3 例一条不删不改**）

新增至少 4 条：

1. `classifyDiscoveryFailure` 纯函数：三类失败各自命中 + 正常场景返回「无失败」。
2. **无人应答仍返回空列表**（不抛异常）—— 与失败场景**对照**。
3. `DiscoveryException` 带 `kind`，既有构造方式仍可编译（新增一个用例直接构造旧签名的异常）。
4. `DiscoveryResponder.start()` 在端口被占时抛出的异常带 `kind=bindFailed`（可用已占用端口构造坏样本）。

---

## 3. L1：两端把 responder 接上 + 权限 + 文案

### 3.1 D1 桌面端接上 `DiscoveryResponder`（`sync_page.dart`）

- 在 `_startServer()` 里 **`server.start()` 成功之后**创建并启动 responder：
  - `deviceId: _deviceId`、`machineCode: _machineCode`、`displayName: name.isEmpty ? 'FluxLog' : name`；
  - **`httpPort` 必须传 `server.port`（实际绑定端口，`sync_page.dart:442` 取到的值），**不得**传 `preferredPort`（`:416-417`）—— 端口被占时 server 会漂移到临时端口，传错会让手机连不上。
- **responder 启动失败（UDP 41337 被占）不得判死 HTTP 服务器**：HTTP 同步仍可用 ⇒ 另起一条**独立提示**（「局域网发现不可用」），不要复用 `t.syncServerPortInUse`（那是 TCP 端口的语义）。
- **停止必须挂在 3 处**：`_startServer()` 成功路径、`_stopServer()`（`:455-470`）、`dispose()`（`:159-168`，今天只停 server）—— 漏一处 ⇒ UDP 41337 残留、二次进页面抛 `DiscoveryException`。

### 3.2 D2 移动端也起 responder（`mobile_sync_tab.dart`）

- 移动端起 `DiscoveryResponder`，**`httpPort: 0`** ⇒ 语义 =「本机**只可被发现**、不提供局域网直连传输」（手机在协议里不作服务端，见裁决台账 D2）。
- 桌面端扫描结果里 `device.httpPort == 0` 的设备 ⇒ UI 标注「该设备仅支持被发现，请用 WebDAV 同步」，**不**发起局域网直连。
- 移动端**扫描到 PC**（PC 的 responder 广告真实 `httpPort`）⇒ 现有局域网配对/同步路径**不变**。

### 3.3 D3 Android 权限（`AndroidManifest.xml`）

- 新增 `android.permission.CHANGE_WIFI_MULTICAST_STATE`（多播开关）；
- 新增 `android.permission.ACCESS_WIFI_STATE`（只读 Wi-Fi 状态，供诊断文案用；**不要**加定位权限）。
- **不加** `MulticastLock` 相关原生实现（需 platform channel/插件 ⇒ 突破「零新依赖」口径，见裁决台账 D3）。

### 3.4 D4 失败文案分流

- 桌面端 `_scan()`（`sync_page.dart:285-322`）：把 `catch (_)`（`:313-320`）改成**按 `DiscoveryException.kind` 分流**，每类一句明确文案；未知异常走通用失败文案（**保留兜底，不吞**）。
- 移动端 `_scanLan()`（`mobile_sync_tab.dart:175-209`）：把 `catch (Object)`（`:198-208`）改成**按 kind 分流**。
- **「端口被占」不再报成「Wi-Fi 没开」**（今天 `mobile_strings.dart:1012-1014` 的 `mobileSyncScanFailed` 就是这个毛病）。

### 3.5 文案体系（**两套，别混**）

| 端 | 文案文件 | 登记要求 | 硬数 |
|---|---|---|---|
| 移动端 | `apps\desktop\lib\src\mobile\mobile_strings.dart`（`MobileSyncStrings` extension） | **只改这个文件**，**不进** `l10n_keys.dart` | **不撞** 853/927 |
| 桌面端 | `apps\desktop\lib\src\l10n\parts\shell.dart` + `l10n\l10n_keys.dart` | 新增 getter 必须**三处同改**（abstract 声明 + zh mixin + en mixin）**且**在 `l10n_keys.dart` 登记常量与 `byGetter` 表（`l10n_keys.dart:15-16` 明写此规矩） | **必须**把 `apps\desktop\test\l10n_base_test.dart` 的 `853`（`:29`）与 `927`（`:134`）同步 +1（每个新 getter 一次）；中英文案**必须不同**（`:252-260`，白名单只有 2 条） |

> 桌面端若不想动硬数，可**复用既有 key**（`syncScan` / `syncScanEmpty` / `syncScanTimeout` / `syncScanFailed`）表达；但三类失败要可区分 ⇒ **推荐新增 key 并同步改硬数**（改硬数不是删用例，不违反 G1）。

### 3.6 L1 测试（`apps\desktop\test\**`）

新增至少 5 条：

1. **静态防回归断言**：`apps\desktop\lib\` 下存在 `DiscoveryResponder` 的**生产实例化点**（读源码断言）—— 这是 RC-1 不再复发的守门判据。
2. 桌面端启动服务后 **UDP 41337 被占用**（再用 `DiscoveryResponder` 绑同一端口 ⇒ 抛 `bindFailed`）⇒ 证明「桌面端确实在应答」。
3. 桌面端停止服务后 **UDP 41337 释放**（再绑成功）⇒ 证明停止路径挂全。
4. 移动端 responder：应答探测包且广告的 `httpPort == 0`。
5. 失败文案分流：坏样本对照 —— 模拟「广播发不出去」⇒ 文案**不是**「Wi-Fi 没开」。

> **既有 desktop 用例一条不删不改**；若因 l10n 硬数变化需要改 `l10n_base_test.dart` 的**数字**，那是允许的（数字随新增 getter 递增），但**不得删改任何一条用例的断言逻辑**。

---

## 4. 硬判据（实测并贴逐字输出）

- **L0**（在 `packages\core_sync` 目录内，先设镜像 `$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`）：
  `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` ⇒ **逐字** `No issues found!`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' test` ⇒ 退出码 0，**既有 38 例 + B81 已加用例一条不删不改**（报告写清「既有总数 + 本棒新增条数」）。
- **L1**（在 `apps\desktop` 目录内）：**跑测试前必须先挪走测试缓存**，否则 OS Error 183 永久挂死：
  ```powershell
  Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' "F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_$(Get-Date -Format yyyyMMddHHmmss)"
  ```
  `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ **逐字** `No issues found!`
  `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ 退出码 0。
- Dart 源 LF、无 BOM、无 `print(`；`.ps1` 纯 ASCII（本批一般不新增 `.ps1`）。
- `git status --porcelain -uall` 改动**全部落在写集内**。

---

## 5. 不做清单（越界即违规）

- ❌ 不碰 `packages\core_db\**`、`packages\core_data\**`、`packages\core_sync\lib\src\{engine,pairing,peer_store,transport,protocol,crypto}.dart`、`packages\core_sync\lib\core_sync.dart`（**B81 各棒写集**）。
- ❌ 不碰 `apps\desktop\lib\src\pages\sync_page.dart` 之外的桌面页面（只许改 `sync_page.dart` / `mobile_sync_tab.dart` / `mobile_strings.dart`）。
- ❌ 不改 `apps\desktop\pubspec.yaml`（**不加任何依赖**，本批零新依赖）、不改版本号、不做 UI 之外的平台通道。
- ❌ 不做 WebDAV 相关改动（属 B81 W5/W6）、不做二维码/深链（属 B82-Q）。
- ❌ 不动 `AndroidManifest.xml` 里除**新增两条权限**以外的内容（不新增 intent-filter、不改包名）。
- ❌ 不做 git 写操作（不 commit / 不 push / 不 tag）。

---

## 6. 报告格式

1. 改动文件清单 + **新增/改动 API 的最终签名逐字**；
2. **D1 实测证据**：桌面端启动服务前后 UDP 41337 的占用/释放对照（好/坏样本）；
3. **D4 实测证据**：三类失败各自的文案（桌面 + 移动两端各列）；
4. `analyze` / `test` 逐字输出与用例计数（既有 + 本棒新增）；
5. **诚实边界**（真机未验、无原生依赖、RC-5 未动防火墙等）+ 需控制器裁决的点。

---

## 7. 控制器追加（2026-12-12 09:30）· L1 拆两棒：L1a 可与 W2 并发

### 7.1 新实据（控制器亲读 `packages\core_sync\lib\src\discovery.dart`）

| 实据 | 逐字事实 | 推论 |
|---|---|---|
| `discovery.dart:79-85` | `DiscoveryResponder({... required this.httpPort, this.port = defaultDiscoveryPort})` —— 构造函数**对 `httpPort` 零校验**（无 assert、无范围检查、无非空要求） | 移动端 `httpPort: 0` **不需要任何 core_sync 改动** |
| `discovery.dart:170-175` | 应答报文直接写 `httpPort: httpPort` | `0` 会原样广播出去 ⇒ 对端收到 `httpPort == 0` |
| `discovery.dart:19-33` | `DiscoveryException` 已存在，签名 `DiscoveryException(this.message, [this.cause])`，**无 `kind`** | L0 要加 `kind`（**可选命名参数**，旧调用点仍可编译） |
| `discovery.dart:206-210` / `:279-283` | 两处 `catch (SocketException) {}` 静默吞错；`:228-230` `onError` 空块 | L0 的诊断编码点（§2.2） |

> **因此修正 §0 的「L1 依赖 L0」**：§3.1（D1 桌面 responder）与 §3.2（D2 移动 responder）**在 API 上零依赖 core_sync 改动**，只有 §3.4（D4 按 `kind` 分流文案）依赖 L0。
> **修正 §0「前置：W2 必须已收工」**：该前置**只约束 L0**（L0 要在 `packages\core_sync` 里跑 `dart test`）。**L1a 的写集全在 `apps\desktop`**，与 W2（`packages\core_sync`）**写集不相交** ⇒ **可以并发**。

### 7.2 拆分后的两棒

| 棒 | 写集 | 内容 | 依赖 |
|---|---|---|---|
| **L1a** | `apps\desktop\**` | **D1** 桌面 responder、**D2** 移动 responder（`httpPort: 0`）+ 桌面扫描结果 `httpPort == 0` 的「仅可被发现」标注、**D3** Android 两条权限、**可测性薄封装**、**D4 的 l10n 文案前半段**（新增 key，不做 kind 分流） | **无**（可与 W2 并发） |
| **L1b** | `apps\desktop\**` | **D4** 失败文案按 `DiscoveryException.kind` 分流（§3.4 / §3.5） | **依赖 L0**（L0 必须已收工） |

> **L1a / L1b 的 l10n 硬数**：每新增一个桌面端 getter，`apps\desktop\test\l10n_base_test.dart` 的 `853`（`:29`）与 `927`（`:134`）**各 +1**（数字随 getter 数递增，**不是删用例**，不违反 G1）。中英文案**必须不同**（`:252-260` 白名单只有 2 条）。移动端文案只改 `mobile_strings.dart`，**不进** `l10n_keys.dart`、**不撞** 853/927。

### 7.3 L1a 追加写集（相对 §0 L1 写集的增量）

- **新增** `apps\desktop\lib\src\lan_discovery_responder.dart` —— 薄封装（见 §7.4）；
- **新增** `apps\desktop\lib\src\l10n\parts\shell.dart` 与 `apps\desktop\lib\src\l10n\l10n_keys.dart`（仅新增 getter / 常量 / `byGetter` 登记，**不改既有条目**）；
- **改** `apps\desktop\test\l10n_base_test.dart`（**仅改两个数字**：`853`→`853+N`、`927`→`927+N`，N = L1a 新增桌面 getter 数）；
- **新增** `apps\desktop\test\**` 下的 L1a 测试文件。
- **仍禁止**：`apps\desktop\pubspec.yaml`（不加依赖）、版本号、`packages\**`、git 写操作、WebDAV 改动、二维码/深链。

### 7.4 L1a 薄封装（控制器指定 API 形状，**照此实现**）

新建 `apps\desktop\lib\src\lan_discovery_responder.dart`：

```dart
/// 包住 core_sync 的 DiscoveryResponder，负责生命周期与可测性。
class LanDiscoveryResponder {
  LanDiscoveryResponder({
    required String deviceId,
    required String machineCode,
    required String displayName,
    required int httpPort,      // 0 = 只可被发现、不提供直连
    int udpPort = defaultDiscoveryPort,
  });

  bool get isRunning;
  int get boundPort;
  Future<void> start();  // 幂等；失败抛 DiscoveryException
  Future<void> stop();   // 幂等
}
```

- `start()` 必须**幂等**（重复调用不抛、不重复 bind）；
- `stop()` 必须**幂等**（未启动时调用不抛）；
- `udpPort` 供测试用 `0`（系统分配端口）避免与真实 41337 抢端口。

### 7.5 L1a 接线点（控制器亲读，**逐字行号以当前工作树为准，worker 须自己复核**）

| 端 | 落点 | 要求 |
|---|---|---|
| 桌面 | `apps\desktop\lib\src\pages\sync_page.dart:405-453` `_startServer()` | 在 `await server.start()` **成功之后**创建并 `start()` responder；`httpPort` 传 **`server.port`**（实际绑定端口，`:442` 取到的值），**不得**传 `preferredPort`（`:416-417`） |
| 桌面 | `sync_page.dart:455-470` `_stopServer()` | 必须停 responder |
| 桌面 | `sync_page.dart:158-168` `dispose()` | 今天只停 server ⇒ **必须补停 responder**（漏一处 ⇒ UDP 41337 残留、二次进页面抛 `DiscoveryException`） |
| 桌面 | 本机身份 | `sync_page.dart:173` `deviceId = await ref.read(syncEngineProvider).localDeviceId()`；`:187` `machineCode = generateMachineCode(deviceId, utf8.encode(deviceId))` —— 移动端**必须用同一个来源**，否则手机与 PC 机器码不一致、互相认不出 |
| 移动 | `apps\desktop\lib\src\mobile\mobile_sync_tab.dart` | `initState` 起 responder（`httpPort: 0`）、`dispose()`（`:125-130`）停 responder；本机身份同上 |
| 移动 | `apps\desktop\android\app\src\main\AndroidManifest.xml` | **只新增** `android.permission.CHANGE_WIFI_MULTICAST_STATE` 与 `android.permission.ACCESS_WIFI_STATE` 两条权限，**其余一行不动** |

- **responder 启动失败（UDP 41337 被占）不得判死 HTTP 服务器**：HTTP 同步仍可用 ⇒ 另起一条**独立提示**（「局域网发现不可用」），**不要**复用 `t.syncServerPortInUse`（那是 TCP 端口的语义）。
- **扫描结果 `httpPort == 0` 的设备**：桌面端 UI 标注「该设备仅支持被发现，请用 WebDAV 同步」，**不**发起局域网直连。

### 7.6 L1a 可测性要求（**必须做到，否则本棒不算完成**）

两个 UI 组件（`sync_page.dart` 的 `SyncPage`、`mobile_sync_tab.dart` 的 `MobileSyncTab`）各加一个**可选构造参数**：responder 工厂（返回 `LanDiscoveryResponder` 的替身），默认 `null` ⇒ 走真实实现。测试注入记录器 ⇒ 断言：

1. 桌面「启动服务」后 responder **确实被启动**（好样本），「停止服务」后**确实被停止**，`dispose()` 也停（**三处都停**，缺一处测试必须红）；
2. 移动端 tab 的 responder **广告 `httpPort == 0`**（`DiscoveryResponder` 的应答报文里 `httpPort` 字段为 0），且 `dispose()` 停它；
3. 薄封装单测：`start()` 幂等、`stop()` 幂等、`udpPort: 0` 时 `boundPort > 0`；
4. **静态防回归断言**（读源码断言，RC-1 不再复发的守门判据）：`apps\desktop\lib\` 下存在 `DiscoveryResponder` 的**生产实例化点**，且 `sync_page.dart` 里同时出现**启动**与**停止**两处调用。

> **既有 desktop 用例一条不删不改**；`l10n_base_test.dart` 只许改那两个数字。

### 7.7 L1a 硬判据

- 跑测试前**必须**先挪走测试缓存（否则 OS Error 183 永久挂死）：
  ```powershell
  Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' "F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_$(Get-Date -Format yyyyMMddHHmmss)"
  ```
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ **逐字** `No issues found!`
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ 退出码 0（报告写清「既有总数 + 本棒新增条数」）
- Dart 源 LF、无 BOM、无 `print(`；`git status --porcelain -uall` 改动**全部落在 §7.3 写集内**。
- **不得**并发跑 `packages\core_sync` 的 `dart test`（W2 在跑）⇒ L1a 只跑 `apps\desktop` 的门禁。

## 8. L1b 契约（控制器追加 · 2026-12-12 09:50）· D4 文案分流

### 8.1 目标

两端扫描失败时，把 `DiscoveryException` 的 **`kind`** 分流成**不同文案**，让用户一眼看出是「端口被占」「广播被系统拦」「探测包发不出去」还是「没人应答」。**不改任何行为语义**，只改「怎么告诉用户」。

### 8.2 已落地的真实 API（盘上实测，**逐字**）

`packages\core_sync\lib\src\discovery.dart`（B82-L0 产物）：
- `enum DiscoveryFailureKind { broadcastDisabled, sendFailed, bindFailed }`
- `DiscoveryException(this.message, [this.cause, this.kind]);` —— **`kind` 是第 3 个可选位置参数**（Dart 不许混用可选位置与命名参数；既有 `DiscoveryException(msg, cause)` 调用点逐字保留）
- `final DiscoveryFailureKind? kind;` —— **null = 未知/无分类**
- `discoverLanDevices(...)` 签名与返回类型**逐字未变**，**返回空列表 = 对方没应答**（这是红线，**不得**改成抛异常）

### 8.3 分流矩阵（**必须逐条落地，每类一条独立文案**）

| `kind` | 语义 | 文案要点（中/英各一条） |
|---|---|---|
| `bindFailed` | 发现端口绑不上（41337 被占） | 「发现端口被占用，无法开始局域网发现」/「the discovery port is in use」 |
| `broadcastDisabled` | 广播被系统/驱动/网卡拒绝 | 「系统阻止了广播发送，请检查网络与防火墙设置」/「the system blocked broadcast sending」 |
| `sendFailed` | 探测包根本发不出去 | 「探测包发送失败，请检查网络连接」/「the discovery probe could not be sent」 |
| `null` | 未知/无分类的失败 | 走**既有通用失败文案**，**不得**与上面三条重复 |
| （无异常） | **对方没应答** | **空列表**，走既有「未发现设备」文案，**不得**报成失败 |

### 8.4 写集

- `apps\desktop\lib\src\pages\sync_page.dart`（桌面 `_scan()` 的 catch 分支）
- `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`（移动 `_scanLan()` 的 catch 分支）
- `apps\desktop\lib\src\l10n\parts\shell.dart`（abstract + zh + en 各加 getter）
- `apps\desktop\lib\src\l10n\l10n_keys.dart`（常量 + `byGetter`）
- `apps\desktop\lib\src\mobile\mobile_strings.dart`（移动端文案）
- `apps\desktop\test\l10n_base_test.dart`（**只许改那两个硬数**）
- `apps\desktop\test\l10n_harness.dart`（`l10nAccessors` 同步加行；**L1a 已确立此惯例，见 §8.5 裁决**）
- `apps\desktop\test\b82_discovery_error_copy_test.dart`（**新建**）

不得改 `packages\**`、`apps\desktop\lib\src\lan_discovery_responder.dart`（L1a 产物）、`docs\**`、`pubspec.yaml`。

### 8.5 控制器裁决（L1a 提请的两条，**已裁决，不再回问**）

1. **写集必要偏离：准许**。`l10n_harness.dart` 必须在写集内 —— `l10n_base_test.dart` 同时断言 `L10nKeys.byGetter.length` 与 `l10nAccessors.length` 相等，新增加 getter 不补它必然红；该文件 `:10` 自己写明「新增 getter 时两侧都要加一行」。**后续所有 apps/desktop 棒次都把这两个文件当同一个原子单元对待。**
2. **基线数字过时：记在台账，本棒不追改**。AGENTS.md §2 R2 记 desktop `+1423`，**当前树实测既有基线 = 1680**（B82-L1a 全量 `+1691` 含本棒新增 11）。**L1b 的报告基线按 1680 写**；AGENTS.md §7 的基线数字由控制器在收口棒统一更新。

### 8.6 文案硬约束

- 桌面端文案走 `l10n\parts\shell.dart`（abstract + zh + en）+ `l10n\l10n_keys.dart`（常量 + `byGetter`）；**中英文案必须不同**（白名单只有 2 条）。
- 移动端文案走 `mobile_strings.dart`；**不进** `l10n_keys.dart`、**不撞**桌面硬数。
- **`l10n_base_test.dart` 的两个硬数**：以**盘上当前值**为准（L1a 已把它们改成 855 / 929）**再加本棒新增条数**，**不得**用 AGENTS.md 的旧值 853 / 927。

### 8.7 测试要求（新建 `b82_discovery_error_copy_test.dart`，好/坏样本对照）

1. **好样本**：桌面端在 `DiscoveryException(msg, cause, DiscoveryFailureKind.bindFailed)` 下**显示**「端口被占用」那条文案，**不是**通用文案；
2. 桌面端 `broadcastDisabled` / `sendFailed` / `null kind` **各一条**，断言**四类文案两两不同**；
3. 移动端同理四类各一条；
4. **红线用例**：`discoverLanDevices` 返回**空列表**（无异常）⇒ **不得**显示任何失败文案，**不得**抛异常；
5. **静态防回归**：读源码断言两端扫描路径都**没有**宽泛的 `catch (Object)` 吞掉 `DiscoveryException`（RC-4 缺口）。

### 8.8 门禁

- 跑测试前**必须**先挪走测试缓存：
  ```powershell
  Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' "F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_$(Get-Date -Format yyyyMMddHHmmss)"
  ```
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze`（**在 `apps\desktop` 目录内跑**）⇒ 逐字 `No issues found!`；**在仓库根跑会连带扫 `tools\gates` 产生 20 条噪声 issue，不算判据**。
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ exit 0，报告写清「基线 1680 + 本棒新增 N」。
- **不要**跑 `packages\core_sync` 的 `dart test`（core_sync 通道有 W3 在跑）。
- Dart 源 **LF、无 BOM、无 `print(`**。
