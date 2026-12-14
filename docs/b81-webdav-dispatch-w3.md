# B81-W3 派工书 · WebDAV 配对（确定性 salt + keyCheck）+ 通道感知

> **合同性质**：本文件是本棒**唯一实现契约**。与 `docs\b81-webdav-plan.md` 冲突时以**用户当轮决定 > 派工书 > 计划正文**为准。
> **上位真源（必读，按顺序）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 **R1 / R2 / R4 / R5**
> 2. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-plan.md` §4.4（配对与密钥派生）、§4.5（批次与游标）、§4.6（凭据两层）、§4.8（双通道并存）、§4.10（安全边界）、§4.11（失败模式）、§7-R2
> 3. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-decisions.md` §2（Q1–Q5 裁决）、§3 写集表
> 4. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\pairing.dart`、`peer_store.dart`（**本棒要改的两个文件**）
> 5. `F:\soft\00selfmade\fluxlog\packages\core_sync\lib\src\crypto.dart`（PBKDF2 / HMAC / salt 的**真实 API**）
> 6. **W2 落地的** `packages\core_sync\lib\src\webdav_transport.dart` 与 `transport_base.dart`（**按其真实签名写**，不要臆造）
> 7. **W2F 的夹具** `packages\core_sync\test\support\webdav_fixture_server.dart`（复用，**不得自造第二份、不得修改**）

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B81 · WebDAV** 第 4 棒（W3） |
| 写集（唯一拥有者） | `packages\core_sync\lib\src\pairing.dart`；`packages\core_sync\lib\src\peer_store.dart`；`packages\core_sync\test\b81_webdav_pairing_test.dart`（新建）；`packages\core_sync\test\pairing_test.dart`（**仅在既有调用点需适配时改**）；`packages\core_sync\test\engine_test.dart`（**仅同上**） |
| 前置 | **W1 必须已落地**（`sync_peer` v12 新增 `endpoint` / `remote_user` / `remote_secret` / `remote_secret_salt` 四列，且 `transport` CHECK 已含 `'webdav'`）；**W2 必须已落地**（WebDAV 传输 API 可用）。**若 W1 的 v12 列不存在 ⇒ 停下来报告控制器。** |
| 下游 | W4（引擎双通道）依赖本棒的通道感知与 `findByMachineCode` 新签名 |
| 并发 | `packages\core_db\**`（W1）已落定、本棒只读；`apps\**` 与 `tools\**` **不碰**（见 §4 不做清单） |

---

## 1. 目标

### 1.1 确定性 salt + keyCheck（方案 §4.4，逐字）

WebDAV 是共享目录、没有天然发起方 ⇒ salt 由两端机器码**确定性**派生：

```
salt    = sha256("fluxlog-pair-v1|" + min(mA, mB) + "|" + max(mA, mB))[0..16]   ← 16 字节
key     = PBKDF2-HMAC-SHA256(password, salt, 100000 轮, 32 字节)                 ← 与 B69 逐字一致
keyCheck= HMAC-SHA256(key, "fluxlog-pair-check")
```

- `min/max` 按**机器码字符串**比较（机器码由 `crypto.dart` 的 `normalizeMachineCode` 归一：**去连字符、忽略大小写**）⇒ 归一后再比大小，两端算出同一个 salt。
- **密钥派生复用 `crypto.dart` 既有 API**（PBKDF2 100000 轮 / 32 字节、HMAC-SHA256），**不另造加密**。
- `keyCheck` 写进服务器上的 `peers/<自己机器码>/pair/<对端机器码>.json`（公开元数据，**不含密钥本体**）。

### 1.2 WebDAV 配对流程（**新增方法，不改 LAN 路径的签名**）

新流程（两端各做一遍，谁先发起都行）：

1. 双方各自知道**自己**与**对端**的机器码（对端机器码来自服务器 `peers/` 目录列举或用户手输）。
2. 本端算 `salt` / `key` / `keyCheck`（§1.1）。
3. 本端写 `peers/<自己机器码>/pair/<对端机器码>.json`：`{salt, keyCheck, 对端显示名, updatedAt}`。
4. 本端读 `peers/<对端机器码>/pair/<自己机器码>.json`：
   - 不存在 ⇒ **明确失败**「服务器上找不到这台设备」；
   - 存在且 `keyCheck` **逐字相等** ⇒ 口令一致，配对成功；
   - 存在且 `keyCheck` **不等** ⇒ **立即失败**「配对口令不一致」（**可鉴别**：不写入本地库、不静默成功）。
5. 成功 ⇒ 落一行 `sync_peer`：`transport='webdav'`、`endpoint=<服务器根 URL>`、`remote_user=<账号>`、`secret_hash=base64(key)`、`secret_salt=base64(salt)`、`last_host=''`/`last_port=0`（WebDAV 用 URL，**不能**塞进 host/port 两列）。

### 1.3 通道感知改造（方案 C4 / C5 / R2）

| 现状 | 改造 |
|---|---|
| `peer_store.dart:164` `findByMachineCode(String machineCode)` | 改成 **必填通道参数**：`findByMachineCode(String machineCode, {required String transport})`。**控制器已盘上核查：全仓当前调用点为 0**（只有定义本身）⇒ 改签名**不会**连累任何调用方。**开工前再自查一遍调用点**（含 `packages\core_data\**`、`tools\**`），有调用点就**先报告控制器**，不要擅自改别人的文件 |
| `pairing.dart:191` 写死 `transport: 'lan'` | 改为**由调用方传入通道** |
| `pairing.dart:130` `pairWithPeer({host, port, machineCode, password, displayName})` | **保持既有命名参数一字不删不改名**；**新增可选命名参数** `String transport = 'lan'`（默认 `'lan'` ⇒ 既有调用点行为逐字不变） |

> **为什么必须保持 `pairWithPeer` 向后兼容**：它有三类既有调用点，其中两类**不在本棒写集内**，改签名会让本棒之后仓库**编译不过**：
> - `apps\desktop\lib\src\pages\sync_page.dart:348`（属 W5 写集）
> - `apps\desktop\lib\src\mobile\mobile_sync_tab.dart:220`（属 W6 写集）
> - `tools\gates\g5g8\g7_offline_usable.dart:187`（**G7 门禁脚本**，属 W7 写集，坏了 G7 门禁直接红）
>
> ⇒ **WebDAV 配对走独立新方法**（如 `pairOverWebDav`），**不去改 LAN 方法的既有参数**。这是控制器裁决，写进报告第 5 节备案。

### 1.4 错误码（可辨、每类一个 case、**不留 default 吞掉**）

| 场景 | 判定 | 对用户口径 |
|---|---|---|
| 口令不一致 | `keyCheck` 不等 | 「配对口令不一致」 |
| 服务器上找不到对端 | 对端 `pair/<我>.json` 缺失 | 「服务器上找不到这台设备」 |
| 传输层认证失败 | HTTP 401 | 「账号或口令不对」 |
| 目录/文件不存在 | HTTP 404 | 「服务器上没有这个目录」 |
| 权限不足 | HTTP 403 | 「这个账号没有写权限」 |
| 空间不足 | HTTP 507 | 「服务器空间不够」 |
| 超时 | 超 **15 s** 独立预算 | 「服务器响应太慢」 |
| 连不上 | 连接异常 | 「连不上服务器」 |

> 传输层错误类型的**具体形状**由 W2 落地决定 ⇒ **按 W2 的真实 API 写**，不要自造平行错误类型。

### 1.5 安全边界（方案 §4.10）

- 服务器上可见的只有：`device.json`（机器码 / 显示名）、`pair/*.json`（salt / keyCheck）、`.fluxop`（密文）。
- **不落口令明文**：`secret_hash` 存 `base64(key)`、`secret_salt` 存 `base64(salt)`（与 B69 语义一致，`sessionKeyFromPeer` 仍可解出 32 字节密钥）。
- **口令明文只作为函数入参**，不写库、不写日志、不进异常消息。
- **不碰 `remote_secret` / `remote_secret_salt` 两列**（那属 W7/core_data 的落库加密，Q2 裁决 A）。

---

## 2. 测试要求（`packages\core_sync\test\b81_webdav_pairing_test.dart`，新建）

**必须用 W2F 夹具**（`../support/webdav_fixture_server.dart`，相对路径导入），**不得**自造第二份夹具、**不得**连公网。

至少覆盖（每条**可鉴别**：好样本 / 坏样本各跑一次）：

1. **确定性 salt 对称性**：两端（用不同顺序的机器码参数）算出的 salt / key / keyCheck **逐字节相等**。
2. **异口令立即失败**：口令不同 ⇒ `keyCheck` 不等 ⇒ 抛可辨错误；**且本地库没有任何 peer 行被写入**（断言行数为 0）。
3. **同口令双向互过**：两端各写自己的 `pair/<对端>.json` 后互相读，**两边 keyCheck 互相匹配** ⇒ 配对成功，`sync_peer` 落一行 `transport='webdav'` 且 `endpoint`/`remote_user`/`secret_hash`/`secret_salt` 字段正确。
4. **`findByMachineCode` 通道必填**：传 `transport` 才命中；**同机双行（`lan` + `webdav`）时按通道分别命中**（这正是 Q1 允许双通道的落点）。
5. **双通道并存**：同一 `machineCode` 写两行（`lan` / `webdav`）⇒ **成功**（W1 的 `UNIQUE(machine_code, transport)` 生效）；再写第二行同机同通道 ⇒ **失败**。
6. **`pairWithPeer` 向后兼容**：既有命名参数一字不改；不带 `transport` 时行为与改动前**逐字一致**（`transport` 落 `'lan'`）。
7. **错误码可辨**：401 / 403 / 404 / 507 **各自**产出对应错误（互不混淆），且失败时**不落库**。
8. **对端 `pair/<我>.json` 缺失** ⇒ 明确失败（不是静默成功）。

---

## 3. 硬判据（实测并贴逐字输出）

- 在 `packages\core_sync` 目录内先设镜像（**进程内**）：
  `$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` ⇒ **逐字** `No issues found!`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' test` ⇒ 退出码 0，**既有 core_sync 用例逐条不删不改**（报告写清「既有总数 + 本棒新增条数」；基线 = 既有 38 + W2F 10 + W2 新增 N）。
- Dart 源 LF、无 BOM、无 `print(`；`.json` / `.fluxop` 字节写入显式 UTF-8。
- `git status --porcelain -uall` 改动**全部落在写集内**。

---

## 4. 不做清单（越界即违规）

- ❌ 不碰 `packages\core_db\**`（W1 的）、`packages\core_data\**`、`apps\**`、`tools\**`、`reports\**`、`docs\**`（文档控制器独占）。
- ❌ **不改** `pairWithPeer` 的既有命名参数（见 §1.3 的兼容性裁决）。
- ❌ 不改 `transport.dart` / `webdav_transport.dart` / `transport_base.dart` / `core_sync.dart`（**W2 写集**）—— 只**调用**它们，不改。
- ❌ 不改 `engine.dart`（属 W4）、不改 `discovery.dart`。
- ❌ 不做确定性 salt 之外的加密改造、不做 UI（属 W5/W6）、不做门禁脚本（属 W7）、**不落库加密 WebDAV 账号口令**（属 W7/core_data，Q2-A）。
- ❌ 不新增依赖、不改 `pubspec.yaml`、不改版本号、**不做任何 git 写操作**。

---

## 5. 报告格式

1. 新建/改动文件清单 + **新增/改动 API 的最终签名逐字**；
2. 确定性 salt / keyCheck 的**实测样例**（两端算出的 hex 逐字对照）；
3. WebDAV 配对在夹具侧留下的**目录树实测**（`peers/<m>/pair/<peer>.json` 内容逐字）；
4. 错误码映射表（场景 → 错误类型 → 文案口径）；
5. `dart analyze` / `dart test` 逐字输出与用例计数（既有 + 本棒新增）；
6. **诚实边界** + 需控制器裁决的点（含 §1.3 兼容性裁决的备案）。

---

## 6. 控制器追加（2026-12-12 09:40）· 三处订正 + 一条必改缺陷

> 本节与上文冲突时**以本节为准**。上文 §1.2 / §1.5 / §2 的相关表述已在本节逐条订正。

### 6.1 【必改 · MAJOR】`peer_store` 的通道感知缺口（独立复核实测 + 控制器源码复核坐实）

**实据**（`packages\core_sync\lib\src\peer_store.dart`，行号以当前盘上为准）：
- `:269-273` `_selectByMachineCode(String machineCode)` —— **只按 `machine_code` 过滤**，然后 `.getSingleOrNull()`。
- `:186-188` `upsertPeer()` 在 `byId == null`（新 peer id）时调用它。
- `:180` 注释仍写旧约束名 `sync_peer_machine_code_unique`。

**缺陷**：W1 已把唯一键放宽为 `UNIQUE (machine_code, transport)` ⇒ **同一机器码可以合法地存在两行**（`lan` + `webdav`，Q1 明确允许）。此时 `_selectByMachineCode` 命中 2 行，drift 的 `getSingleOrNull()` 内部走 `list.single` ⇒ **抛错**。触发路径就是 WebDAV 配对落库（新增 id + 同机已有 LAN 行）⇒ **W3 要写的功能一上线就崩**。

**必做（缺一不可）**：
1. `_selectByMachineCode` **必须按 `(machine_code, transport)` 过滤**（`transport` 来自待写行），**不得**再出现只按 `machine_code` 的 `getSingleOrNull()`。
2. `upsertPeer` 的「rebind」（`:190-199` 把旧行的 `id` 改成新 id 以保留游标/历史）**必须按通道分别判断**：**LAN 行与 WebDAV 行是两条独立记录，不得互相 rebind**。同机同通道才 rebind。
3. `:180` 的**旧约束名注释必须改成现行约束名** `sync_peer_machine_code_transport_unique`。
4. **测试必须包含能复现旧缺陷的坏样本**：同一 `machineCode` 先写 `lan` 行、再写 `webdav` 行（**不同 id**）⇒ **不得抛错**、两行都要存在；再写第二行**同机同通道** ⇒ **必须失败**（`UNIQUE` 生效）。

> 公开方法 `findByMachineCode`（`:160-174`）当前是**手工遍历**（安全），但 §1.3 已要求它改签名为必填 `transport` —— 改后**按通道精确命中**，同机双行时必须**分别命中**（§2 第 4 条）。

### 6.2 列名订正 + 落库内容裁决（`secret_hash` / `secret_salt` **这两列不存在**）

**订正**：§1.2 第 5 步与 §1.5 写的 `secret_hash` / `secret_salt` **在 v12 里不存在**。W1 实际建的列是：

| 真实列名 | 类型 | 用途 |
|---|---|---|
| `endpoint` | TEXT | WebDAV 服务器根 URL |
| `remote_user` | TEXT | WebDAV 账号 |
| `remote_secret` | BLOB, nullable | **设备本地密钥加密后的 WebDAV 账号口令** |
| `remote_secret_salt` | BLOB, nullable | 上述本地加密所用的 salt |

⇒ **一律用真实列名，不得新增列**（要加列得开 v13，另行裁决）。

**落库内容裁决**：
- **配对 salt 不落库** —— 它是**确定性派生**的（`sha256("fluxlog-pair-v1|" + min + "|" + max)`），每次现算即可。
- **派生 key 不落库** —— 同理由（口令 + 确定性 salt 现算 PBKDF2）。
- **落库的只有**：`endpoint` + `remote_user` + （可选）`remote_secret` + `remote_secret_salt`。

**Q2-A / Q2-B 的落地方式（控制器裁决，照此实现）**：
- `PeerStore` 增加一个**可选注入点**（如 `localSecretProtector`，类型由你定，但**必须是可注入的**）：提供 `protect(plain) → (cipher, salt)` 与 `unprotect(cipher, salt) → plain`。
- **默认 `null`（无保护器）⇒ 口令不落库**（`remote_secret` 留 NULL），运行期需要口令时由调用方提供 ⇒ **等价于 Q2-B「不落盘、每次连接询问」**，这是 W7 之前的**天然安全缺省**，不是漏洞。
- **有保护器 ⇒ 落 `remote_secret` / `remote_secret_salt`**（Q2-A）。
- **本地密钥文件（ACL 限当前用户）的具体实现属 W7 / core_data** —— 本棒**只定义注入点与调用位**，并在报告里明确写：「当前默认无保护器 ⇒ 口令不落库；W7 补上保护器后自动走加密路径」。
- **口令明文绝不进库、不进日志、不进异常消息**（Q2 硬要求，不因「默认不落库」而放松：一旦有保护器，明文也不得出现在任何持久化或日志路径上）。

### 6.3 按 W2 的**真实 API**写（不要照抄上文臆造）

| 项 | 上文写法 | **真实情况（以落盘源码为准）** |
|---|---|---|
| 抽象层 `pair()` 参数名 | §1.2 / §1.4 语境下的 `machineCode` | **`SyncTransport.pair({required String peerMachineCode, required String password})`**（`transport_base.dart`）—— 用 `peerMachineCode`。既有 `SyncClient.pair` 的 `machineCode` 是**另一个类**，**一字不动** |
| 夹具类名 | `WebDavFixtureServer` | **`WebDavFixture`** |
| 夹具方法 | 同步 | `read` / `writeRaw` / `exists` / `list` **全部是 `Future`**，一律 `await` |
| WebDAV 传输构造 | — | `WebDavTransport({required rootUri, deviceId, machineCode, peerMachineCode, sessionKey, displayName, timeout, credentials, supportsMoveRename})`；`credentials` 是 `WebDavCredentialProvider`（**函数**，返回 `WebDavCredentials?`）⇒ **Basic 认证口令从函数拿，不从库里读明文** |
| 错误类型 | §1.4 的场景表 | **统一用 `SyncChannelException` + `SyncErrorKind`**（`unauthorized` / `forbidden` / `notFound` / `insufficientStorage` / `timeout` / `unreachable` / `protocol`），文案用 `syncChannelErrorText(kind)`；**不要另造平行错误类型** |

### 6.4 基线数字订正

§3 写的基线「既有 38 + W2F 10 + W2 新增 N」**已过期**。**控制器亲跑实测（2026-12-12 09:3x）**：`packages\core_sync` = `+60: All tests passed!`（W2F +10、W2 +12）。⇒ **W3 的基线 = 60**，报告写「既有 60 + 本棒新增 N」。

### 6.5 追加测试要求（好/坏样本对照，缺一不可）

在 §2 的 8 条之外**追加**：

1. **§6.1 的复现坏样本**：同机 `lan` + `webdav` 两行（不同 id）写入**不得抛错**；同机同通道第二行**必须失败**。**这条是本棒最重要的一条** —— 它就是 MAJOR 的判别性测试。
2. **rebind 不跨通道**：同机 `lan` 行的 id 被改写时，`webdav` 行**必须原样不动**（游标/历史不串）。
3. **口令明文零落盘**：配对成功后，**全库扫描**确认**没有任何单元格**等于口令明文；有保护器时 `remote_secret` 存的是密文（**密文 ≠ 明文**，断言不等）。
4. **无保护器时 `remote_secret` 为 NULL**（不是空串、不是明文）。
5. **确定性 salt 复算一致**：落库后再用两端机器码复算 salt/keyCheck，与配对时**逐字节相等**（证明不落库也能复现密钥）。
