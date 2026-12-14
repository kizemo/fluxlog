# B81-W2 派工书 · WebDAV 传输实现（transport_base + webdav_transport）

> **合同性质**：本文件是本棒**唯一实现契约**。与 `docs\b81-webdav-plan.md` 冲突时以**用户当轮决定 > 派工书 > 计划正文**为准。
> **上位真源（必读，按顺序）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 **R1 / R2 / R4 / R5**
> 2. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-plan.md` §4.2（传输抽象层）、§4.3（目录布局）、§4.5（批次与游标）、§4.10（安全边界）、§4.11（失败模式与错误码）
> 3. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-decisions.md` §2（Q2 凭据方案）、§3 写集表
> 4. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\transport.dart`（**现有 `SyncClient` / `SyncServer` 的真实签名**）
> 5. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\crypto.dart`（**密封 / 签名 / 派生密钥的真实 API**）
> 6. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\protocol.dart`（`SyncRequest` / `SyncResponse` / `SyncOp` / `SyncCursor` / `HelloResponse` 的 JSON 形状）
> 7. `F:\soft\00selfmade\fluxlog\packages\core_sync\test\support\webdav_fixture_server.dart`（**W2F 产出的夹具**，W2 复用它）

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B81 · WebDAV** 第 3 棒（W2） |
| 写集（唯一拥有者） | `packages\core_sync\lib\src\transport_base.dart`（新建）；`packages\core_sync\lib\src\webdav_transport.dart`（新建）；`packages\core_sync\lib\core_sync.dart`（**仅追加导出两个新文件**）；`packages\core_sync\test\b81_webdav_transport_test.dart`（新建） |
| 前置 | **W2F 夹具必须已落地**（`packages\core_sync\test\support\webdav_fixture_server.dart` 存在）。**若该文件不存在 ⇒ 停下来报告控制器，不得自造第二份夹具。** |
| 下游 | W3（配对）、W4（引擎双通道）依赖本棒 API |
| 与 W1 的关系 | **写集不重叠 ⇒ 可并行**；W2 **不得**触碰 `packages\core_db\**` |

## 1. 目标

新增 WebDAV 通道的**传输实现**（换载体，不换协议语义）：协议体、密封方式、密钥派生**逐字复用**既有实现。

### 1.1 `transport_base.dart`：同步传输抽象

```dart
/// 同步传输抽象：局域网与 WebDAV 两种实现的共同接口。
abstract class SyncTransport {
  /// 通道标识，落库到 sync_peer.transport（'lan' | 'webdav'）。
  String get transportId;

  /// 探测对端可达性并核对协议版本。
  Future<...> hello();

  /// 建立（或复用）配对关系。
  Future<...> pair({required String peerMachineCode, required String password});

  /// 双向增量同步：拉对端 ops + 推本机 ops。
  Future<...> sync({...});
}
```

> **签名纪律**：方法名与**语义**照方案 §4.2；**参数与返回类型逐字对齐既有 `SyncClient`**（读 `transport.dart` 后按其真实签名定稿，host/port 由具体实现内部持有 ⇒ 抽象层不带 host/port）。`core_sync` 既有 **38 例是回归护栏**：`SyncClient` / `SyncServer` 的**公开 API 与行为一字不改**。

### 1.2 `webdav_transport.dart`：`WebDavTransport`

| 项 | 要求 |
|---|---|
| 构造 | 持有：WebDAV **根 URL**、凭据提供方式、本机身份（`deviceId` / `machineCode` / `displayName`）、**独立超时预算 15 s**（不复用局域网 5 s；见方案 §4.11 与 C9） |
| 凭据 | **两层分清**：① 传输层账号/口令（用于连服务器）② 应用层配对口令（只在 `pair()` 用）。Q2 裁决：**A = 口令用设备本地密钥加密后落库**，且提供 **B 隐私模式（每次连接询问口令）** 的接入口。**本棒只做传输层的「口令提供者」抽象**（可注入回调），**落库加密属 W7/core_data 侧**，不得越界 |
| 目录布局 | **逐字**按方案 §4.3：`fluxlog/v1/peers/<machineCode>/{device.json, pair/<peer>.json, out/<peer>/<seq>.fluxop, in/<peer>/<seq>.fluxop}` |
| 写批次 | 先写 `<seq>.fluxop.part` → **`MOVE`** 改名为 `<seq>.fluxop`（读方只认最终名）；**零填充序号**保证字典序 = 写入序 |
| 读批次 | 按文件名排序逐个吃；**幂等**：已吃过的 `seq` 直接跳过 |
| 密封 | **复用** `crypto.dart` 既有 API（nonce + HMAC 签名 + AES-256-GCM）；**不另造加密**（方案 §4.1 铁律） |
| 错误码 | HTTP **401 / 403 / 404 / 507 / 超时 / 连不上** 各自映射到**可辨别的错误类型**（每类一个 case，**不留 default 吞掉**；沿用 B69 `syncPairErrorText()` 体例） |
| 能力探测 | `MOVE` 不可用 ⇒ 退回「临时名 + 列表过滤」；`PROPFIND` 不可用 ⇒ **明确报错**，不静默（方案 §7-R3） |
| 安全边界 | 服务器可见的只有 `device.json`（机器码/显示名）、`pair/*.json`（salt/keyCheck）、`.fluxop`（**密文**）；**不得**把明文 JSON 写进 `.fluxop`（G3/G9-J6 密文自证） |
| 依赖 | **只用 `dart:io` 的 `HttpClient`**（支持自定义方法 `PROPFIND` / `MKCOL` / `MOVE`）⇒ **不新增依赖**，`pubspec.yaml` 不动 |

## 2. 测试要求（`packages\core_sync\test\b81_webdav_transport_test.dart`，新建）

**必须用 W2F 夹具**（`../support/webdav_fixture_server.dart`，相对路径导入），**不得**自造第二份夹具、**不得**连公网。

至少覆盖（每条都要**可鉴别**：好样本 / 坏样本各跑一次）：

1. `hello()`：本机 `device.json` **写入后读回逐字节一致**（J2）。
2. `sync()` 上传批次：夹具侧文件字节与本地生成的密文**长度 + sha256 一致**（J3）。
3. `sync()` 拉取对端批次：能用配对派生密钥**解密封**（J4）。
4. 列目录（`PROPFIND`）：列出 `peers/` 下的设备（用于「手动输入机器码」之外的发现入口）。
5. 错误码可辨：401 / 403 / 404 / 507 **各自**产出对应错误（**互不混淆**，J7）。
6. 超时：夹具挂起 ⇒ 命中 **15 s 独立预算**（可用可注入的短超时做单测，但**默认值必须是 15 s**）。
7. `MOVE` 不可用时的退化路径（临时名 + 列表过滤）。
8. **密文自证**：服务器侧 `.fluxop` 字节与明文 JSON **无公共子串**（≥ 32 字节采样，与 G9-J6 同口径）。

## 3. 硬判据（实测并贴逐字输出）

- 在 `packages\core_sync` 目录下先设镜像：
  `$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` ⇒ **逐字** `No issues found!`
  `& 'F:\soft\00selfmade\fluxlog` 的 dart test ⇒ 退出码 0，**既有 core_sync 用例逐条不删不改**（报告写清「既有总数 + 本棒新增条数」）
- Dart 源 LF、无 BOM、无 `print(`；`.fluxop` 与 `device.json` 的字节写入须用 UTF-8 显式编码。
- `git status --porcelain -uall` 改动**全部落在写集内**。

## 4. 不做清单（越界即违规）

- ❌ 不碰 `packages\core_db\**`（W1 的）、`packages\core_data\**`、`apps\**`、`tools\**`、`reports\**`。
- ❌ 不改 `SyncClient` / `SyncServer` 的**公开 API 与行为**（只读它们、必要时新增薄封装 `LanSyncTransport` —— 若新增，**另建文件**并在本棒写集外先报告控制器）。
- ❌ 不做确定性 salt / keyCheck 配对逻辑（属 W3）、不改 `engine.dart`（属 W4）、不改 `pairing.dart` / `peer_store.dart`（属 W3）。
- ❌ 不做 UI（属 W5/W6）、不做门禁脚本（属 W7）、不落库加密凭据（属 W7/core_data）。
- ❌ 不新增依赖、不做 git 写操作、不改版本号。

## 5. 报告格式

1. 新建/改动文件清单 + **抽象接口的最终签名**（逐字）。
2. 目录布局与批次命名的实测样例（夹具侧目录树）。
3. 错误码映射表（HTTP 状态 → 错误类型 → 文案口径）。
4. `dart analyze` / `dart test` 逐字输出与用例计数。
5. 诚实边界 + 需控制器裁决的点。

---

## 附录（控制器追加 · 2026-12-12 · W2F 已落地，夹具实况）

**前置已就绪**，可直接开工：`packages\core_sync\test\support\webdav_fixture_server.dart`（22,049 B / 694 行）+ `packages\core_sync\test\b81_webdav_fixture_test.dart`（17,191 B / 510 行 / 10 条用例）。本包基线：**既有 38 + W2F 新增 10 = 48 例全绿**。

### A. 夹具 API（逐字，按此调用，**不要另造夹具**）

```dart
class WebDavFixtureServer {
  Future<void> start({int port = 0});   // 只听 loopbackIPv4，端口 0 = 系统分配
  int get port;
  Uri get rootUri;                      // http://127.0.0.1:<port>/dav/
  Uri uriFor(String path);              // 'a b.txt' → .../dav/a%20b.txt（空格转义）
  Future<void> stop();                  // 幂等
  void setAuthMode(WebDavAuthMode mode);// none | requireBasic | rejectAll
  void setFault(WebDavFault fault);     // none | notFound | forbidden | insufficientStorage | unauthorized
  void setCredentials({required String user, required String password});
  Map<String, List<int>> files();       // 防御性副本
  List<String> requestLog();            // 形如 'PUT /dav/c.txt'
  int get requestCount;
  List<int>? read(String path);
  void writeRaw(String path, List<int> bytes);
  bool exists(String path);
  List<String> list(String dir);        // 子项名，目录带尾随斜杠
}
```

### B. 状态码矩阵（夹具行为即断言基线）

| 方法 | 成功 | 失败 |
|---|---|---|
| OPTIONS | 200（`DAV: 1, 2`，**免认证**） | `rejectAll` 下 401 |
| PROPFIND | 207（Depth 0 只报自身；1/缺省报直属子项；目录带 `<d:collection/>`） | 404（目标不存在） |
| MKCOL | 201 | 405 已存在 / 409 父目录缺 |
| PUT | 201 新建 / 204 覆盖 | 409 父缺或目标是目录 / 400 `Content-Length` 与实字节不符 |
| GET / HEAD | 200（带 Content-Length；HEAD 无体；目标为目录也 404） | 404 |
| DELETE | 204（目录递归删，根不可删） | 404 |
| MOVE | 201（文件搬迁保留字节；目录整树前缀重写） | 404 源缺 / 412 目标已存在 / 409 目标父缺 / 400 缺 `Destination` |
| 未知方法 | — | 405（带 `Allow` 头） |
| 认证 | — | 401 + `WWW-Authenticate: Basic realm="fluxlog-fixture"`（认证先于写入） |
| 故障注入 | 只打 `PUT/MKCOL/MOVE/DELETE` | 403 / 507 / 404 / 401，**命中即不落任何字节** |

### C. 夹具能力边界（W2 需知，**缺什么先报告控制器，不要自行扩夹具**）

- **不支持** `LOCK/UNLOCK/PROPPATCH/COPY`（一律 405）。
- `PROPFIND` **忽略请求体里的 `<d:prop>` 选择**，固定返回 `resourcetype` / `getcontentlength` / `getlastmodified` 三元组。
- `Depth: infinity` 按 1 处理（不递归）。
- `MOVE` **不实现 `Overwrite: T`**：目标已存在一律 412（源与目标字节都不变）。
- `uriFor` 归一化会把首段字面叫 `dav` 的路径剥掉（有意取舍，避坑）。
- 夹具**只听 loopback** ⇒ W2 的测试**不得**依赖真实局域网可达性。
- 若 W2 的设计确实需要 `PROPPATCH` 或 `Overwrite: T`，**先停下来报告控制器**再决定是否扩夹具（夹具属 W2F 写集，W2 不得直接改）。

### D. 本棒并发纪律

`packages\core_db\**` 正由另一 worker（W1）并行修改 ⇒ 本棒**只**在 `packages\core_sync\` 目录内跑 `dart analyze` / `dart test`，**不得**跑全仓命令，**不得**触碰 `packages\core_db\**`。
