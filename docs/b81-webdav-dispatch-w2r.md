# B81-W2R · WebDAV 传输返修（派工书 · 唯一实现契约）

> 权威顺序：用户当轮决定 > 本派工书 > 计划正文 > handoff > README。
> 证据顺序：实测 > 运行时产物 > 源码 > 文档转述。
> 本棒属 **R1 写集纪律**：控制器不得改 `packages\**` / `apps\**`，一切实现经 worker 子会话。
> 项目根：`F:\soft\00selfmade\fluxlog`。一律绝对路径 + `git -C`。跨项目交接卡 `maintenance\task-state\LATEST.md` **不读**。

---

## 0. 背景与触发

- **B81-W2**（WebDAV 传输实现）已收工：core_sync 基线 60 → 87（W3 配对棒 +20）。
- **独立复核**（verifier，只读，未跑任何测试、未改任何文件）结论：**VERDICT = PARTIAL**。
  主体（公开面逐字对齐契约、上传 `.part` → `MOVE`、GCM 认证失败冒泡 `SyncCryptoException`、批量上限不截断、夹具只听环回且零 `package:` 依赖、源码卫生全清）**合格**；
  但坐实 **1 个 MAJOR（路径穿越）** + 13 个 MINOR。
- **本棒存在的唯一理由**：MAJOR-1 未修前**不得开工 W4**（W4 一把真实对端机器码接进传输层，潜伏缺陷立即变可达）。

### 0.1 复核实测到的坏样本（原文，可复现）

复核把盘上 `_uri` 函数体原样抽出执行（probe copy 与盘上逐字一致），实测：

| `machineCode` 入参 | 实际请求 URL |
|---|---|
| `AAAA-BBBB-CCCC-DDDD` | `…/dav/fluxlog/v1/peers/AAAA-BBBB-CCCC-DDDD/` ✅ |
| `../../evil` | `…/dav/fluxlog/evil/` ← **逃出 `fluxlog/` 应用根** |
| `../../../evil` | `…/dav/evil/` ← **逃出 `/dav/` 根** |
| `../../../../evil` | `…/evil/` ← **落到服务器根** |
| `..\..\evil` | `…/..%5C..%5Cevil`（安全） |
| `%2e%2e%2f…` | 双重编码（安全） |

根因：`webdav_transport.dart:216` `String get _ownPrefix => '$_peersPrefix/$machineCode';`、
`:256-257` 拼 `peerMachineCode`、`:660-673` `_uri` 只做 `Uri.encodeComponent`（**保留 `..`**、把 `/` 拆成新路径段），
随后 `prefix.resolve()` 按 RFC 3986 **删除点段**。
全文件**零白名单**：`isValidMachineCode` 只在 `listPeers()` 里用于**服务端列举到的目录名**（`:284`），**构造参数完全不校验**。

---

## 1. 写集（严格；白名单外一律不许动）

| 文件 | 允许动作 |
|---|---|
| `packages\core_sync\lib\src\webdav_transport.dart` | 改 |
| `packages\core_sync\test\b81_webdav_transport_test.dart` | 改 |
| `packages\core_sync\test\support\webdav_fixture_server.dart` | 改 |
| `packages\core_sync\lib\src\pairing.dart` | 改（**仅限** §3.9 的路径段校验复用） |

**禁止触碰**：`transport_base.dart`（§4 挂账项要动它）、`engine.dart`、`peer_store.dart`、`core_sync.dart`、
`discovery.dart`、`packages\core_sync\test/` 下其它测试文件、`packages\core_sync\pubspec.yaml`、
`packages\core_db\**`、`packages\core_data\**`、`apps\**`、`docs\**`、`tools\**`。

**禁止 git 写操作**：`git add / commit / push / checkout / stash / reset` 一律不做。

---

## 2. 门禁（硬判据 · 逐字比对）

在 `F:\soft\00selfmade\fluxlog\packages\core_sync` 目录内执行（镜像**进程内**设置）：

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\dart.bat' analyze
& 'F:\soft\flutter\flutter\bin\dart.bat' test --reporter compact
```

| 判据 | 期望 |
|---|---|
| G1 | `dart analyze` 输出**逐字** `No issues found!`，exit 0 |
| G2 | `dart test` exit 0，末行 `+<N>: All tests passed!`；**基线 87**（67 既有 + W3 的 20），本棒新增 **≥ 8** ⇒ N ≥ 95 |
| G3 | 本棒改动的 Dart 文件：`CRLF=0`、`BOM=False`、`print(` 计数 = 0 |

**注意**：`dart analyze` 的 stdout **不要走管道**（会触发控制台句柄错误 0xE9）；要留证就重定向到文件再回读。

---

## 3. 必修清单（控制器已裁决，逐条实现）

### 3.1 MAJOR-1 · 路径穿越（**本棒第一优先**）

**改法（裁决，不接受其它口径）**：

1. **构造器入口 + `pair()` 入口 + `listPeers()` 相关入口**，对 `machineCode` / `peerMachineCode` 走**同一份**严格白名单校验：
   正则 `^[A-Za-z0-9_-]{1,64}$`。
   **不得**用 `isValidMachineCode`（它只查 16 位长度，`../../evil` 长度合规、必然放行）。
   校验不通过 ⇒ 抛 `SyncChannelException(SyncErrorKind.protocol, ...)`，
   **且不得发出任何 HTTP 请求**（异常必须在建 socket 之前抛）。
2. **第二道兜底**：路径构造器（`_uri` 或其替代）里，任一路径段等于 `.` / `..` / 空串，或含 `/` `\` ⇒ 拒绝。
3. **坏样本测试（判别性）**：`../../evil`、`../evil`、`a/b`、`..`、`.`、空串、65 字符超长 ⇒
   全部被拒，**且断言请求日志为空**（一条请求都不许发出去）。
4. **好样本**：正常机器码（`AAAA-BBBB-CCCC-DDDD` 等）全流程仍全绿。

### 3.2 MINOR-1 · MOVE `412` 语义（台账与代码矛盾 → 控制器裁决）

**裁决**：412 = 「目标已存在」。此时**回读一次**最终名：

- GET 成功且 `sha256(内容) == sha256(本批密文)` ⇒ **视为成功**（幂等重放，吞掉 412）；
- GET 成功但内容不同 ⇒ 抛 `SyncChannelException(SyncErrorKind.protocol, '批次序号冲突…')`，消息含目标名、**不含口令**；
- GET 404 ⇒ 抛 `SyncChannelException(SyncErrorKind.protocol, …)`。

（控制器另行修订台账措辞，你不用管台账。）

### 3.3 MINOR-2 / MINOR-3 / MINOR-13 · 夹具必须补三项能力

**否则 §3.1 / §3.2 的断言会假绿，测试等于没写**：

| 能力 | 现状 | 要求 |
|---|---|---|
| 请求头记录 | `requestLog()` 只记 `'METHOD path'`，**完全不记头** ⇒ 任何 `Overwrite` 断言都拿不到 | 日志要能取到 `Overwrite`、`Destination` 等头 |
| 点段解析 | `_canonical` 只去空段与首段 `dav`，**不解析 `..`**，照单全收 | 含 `..` 或解析后越出 DAV 根 ⇒ 返回 **400**（与真实服务器一致） |
| `Overwrite: F` | `_handleMove` **完全忽略**该头 | 尊重它：目标存在 ⇒ **412** |

**断言要求**：

- 有一条测试断言日志里**出现过** `PUT …/<seq>.fluxop.part`（「先写 `.part`」这半边目前**零断言**，退化成直接 PUT 也会全绿）；
- 有一条测试断言 MOVE 请求**带** `Overwrite: F`（删掉这个头的回归必须红）。

### 3.4 MINOR-5 · 根 URL 的 userinfo 泄漏口令（必修）

复核实测：`Uri.parse('https://davuser:s3cr3t@cloud.example.com/dav/').resolve(...)` **原样保留** `davuser:s3cr3t@`；
而 `SyncChannelException.toString()`（`transport_base.dart:129-134`）会打印 `uri`
⇒ **口令进异常文本（= 日志行）+ 进 HTTP 请求行（= 服务端访问日志）**，违反台账「口令明文绝不进日志」。

**裁决**：构造器**拒绝**含 `userInfo` 的根 URI（抛 protocol 错，**错误消息里不得出现 userInfo 原文**）。
口令只允许走 `WebDavCredentials` 通道。
补测试：含 userinfo 的根 URI 被拒，且异常文本 + 请求日志**零命中**口令明文。

### 3.5 MINOR-4 · TLS 握手失败裸奔（必修）

`TlsException` / `HandshakeException` **既不是** `SocketException` **也不是** `HttpException`
⇒ 当前 `webdav_transport.dart:724-745` 的 catch 抓不到，裸异常逃逸（自签/过期证书的 NAS 极常见）。

**裁决**：捕获 TLS 类异常 ⇒ `SyncErrorKind.unreachable`；连接超时归 `SyncErrorKind.timeout`。

### 3.6 MINOR-6 · `listPeers()` 在全新服务器上抛 `notFound`（修）

未配对时 `peers/` 不存在 ⇒ 现在的实现对用户报「服务器上没有这个目录」。
**裁决**：先确保自己的目录树存在，或把该 404 视作**空列表**返回。

### 3.7 MINOR-9 · 凭据提供者每请求回调一次（修）

复核实测：一轮同步要问 ~10 次（7 次 MKCOL + PROPFIND + PUT + MOVE + GET）⇒ 与「隐私模式每次询问」的语义不符。

**裁决**：**一次 `sync()` 调用内只取一次**凭据并在本批次复用；**跨调用不复用**（下一轮 `sync()` 重新问）。

### 3.8 MINOR-10 / MINOR-11（修，低成本）

- `HttpClient` 显式 `followRedirects = false`；3xx 映射为 protocol 错误
  （**不得**把 `Authorization` 头带到别的主机）。
- 单条 op 密文超 4 MiB 时的错误要能看出是**本地上限**：
  可以继续用 `SyncErrorKind.protocol`，但**消息必须写明「单条记录超过 4 MiB 上限」**；
  若新增枚举值，必须同步 `syncChannelErrorText` 并补对应测试。

### 3.9 `pairing.dart` 同一类缺陷（仅路径段校验）

`pairing.dart` 内私有 `_WebDavPairClient` 也把 machineCode 拼进路径 ⇒ **同类穿越缺陷**。

**裁决**：**复用** §3.1 第 1 条的**同一份**白名单校验函数
（把校验函数放进 `webdav_transport.dart` 并 export，`pairing.dart` import 之），
**严禁**复制第二份规则不同的实现。

---

## 4. 本棒**不做**（挂账 → W4，控制器已记账）

| 项 | 内容 | 归属 |
|---|---|---|
| MINOR-7 | 推侧无幂等：`_nextSequence` 恒 `highest + 1`，同批重跑会写新 seq 新文件 | W4（引擎知道哪些 op 已推） |
| MINOR-8 | `consumedSeq` / `lastConsumedSeq` 不在 `SyncTransport` 抽象层 ⇒ 走抽象层每轮重拉全部批次 | W4（定稿抽象层时纳入） |
| MINOR-12 | `in/` 收件箱永不清理，服务端 spool 无限增长 | W4 / 后续维护项 |

---

## 5. 判据总表（好/坏样本对照，全部必须跑过）

| # | 判据 |
|---|---|
| G1 | `dart analyze` 逐字 `No issues found!`（exit 0） |
| G2 | `dart test` exit 0，计数 ≥ 95（基线 87 + 新增 ≥ 8） |
| G3 | 穿越坏样本：6+ 个恶意机器码全部被拒，**且请求日志为空** |
| G4 | 正常机器码全流程仍绿：列目录 / PUT+MOVE / GET / 404 / 401 / 403 |
| G5 | 412 幂等：同批重放 ⇒ 成功；同 seq 不同内容 ⇒ 冲突异常 |
| G6 | 夹具越界请求返回 400（好样本 200/207 不受影响） |
| G7 | `Overwrite: F` 断言存在；`.part` 先写断言存在 |
| G8 | 含 userinfo 的根 URI 被拒；异常文本 + 请求日志零命中口令明文 |
| G9 | TLS/连接失败 ⇒ `unreachable` / `timeout`（坏样本）；正常 200 ⇒ 好样本 |
| G10 | 空服务器 `listPeers()` ⇒ 空列表 |
| G11 | 源码卫生：本棒改动的 Dart 文件 CRLF=0、BOM=False、`print(`=0 |

---

## 6. 禁止事项（汇总）

- 写集外文件一个都不许碰（含 `docs\`、`apps\`、`packages\core_db\`）。
- 不做 git 写操作；不改 `pubspec.yaml`（**不新增依赖**）。
- 不删文件（要改就改写）。
- 不把口令明文写进日志 / 异常消息 / 测试断言文本 / 文件名。
- 不重写整个传输层：在既有 `_uri` / `_send` / `_put` / `_expect` 结构上就地修。

---

## 7. 交付报告格式（必须逐项给证据）

1. **改动文件清单**：文件路径 + 行号 + 改动后的 API 签名（逐字）。
2. **门禁逐字输出**：`dart analyze` 与 `dart test` 的原始输出 + exit code。
3. **判据对照表**：G1–G11 逐条 = 坏样本描述 + 实际观测输出片段（不是「已通过」三个字）。
4. **越界比对**：`git status --porcelain -uall -- packages/core_sync` 全文，标注哪几项是本棒写的、哪几项是 W1/W2/W3 遗留（用 mtime 佐证）。
5. **诚实边界**：哪些没跑、哪些没验（**真实 WebDAV 服务器一律未验**：Nextcloud / ownCloud / 群晖 / 威联通）、
   哪条判据只靠纯函数覆盖而本机构造不出坏样本。
