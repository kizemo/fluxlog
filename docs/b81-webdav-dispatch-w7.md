# B81-W7 派工书 · 桌面端 WebDAV 闭环（配对口令 + 配对动作 + 引擎凭据接线 + 移动端入口）

> 真源 `AGENTS.md`（§2 铁律 R1–R9）。上位方案 `docs\b81-webdav-plan.md`（§4.4 配对与密钥派生、§4.6 认证与凭据、§4.9 配置与界面、§4.11 失败模式）。前置收工记录见 `docs\b81-ledger.md` §18。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | W1–W6 全部落地。**W6（core_sync 侧密钥落库）未落地 ⇒ 停下来报告控制器**，不要自己改 core_sync 的落库逻辑。 |
| 写集 | §3 |
| 核心目标 | 把 WebDAV 通道的**桌面端闭环**接通：配对口令有地方填、能真的**发起配对**、引擎**拿得到凭据**、手机端也有 WebDAV 入口。 |
| 边界 | 主体只动 `apps\desktop\**`；**条件**动 `packages\core_sync\lib\src\engine.dart`（仅 §2.5 那一条最小改动，见 §3 条件写集）。**不得**碰 `packages\core_db\**`、`packages\core_data\**`、`tools\**`、`reports\task51-gate.ps1`、`docs\**`；不得做任何 git 写操作；不得删文件。 |

## 1. 控制器坐实的事实（**不要重查**，直接按此修）

| # | 事实 | 位置 |
|---|---|---|
| F1 | `pairOverWebDav` 的参数里 **`password` = 配对口令**（派生会话密钥用），**`remotePassword` = WebDAV 账号口令**（HTTP Basic 用）。**两个是不同的东西** | `packages\core_sync\lib\src\pairing.dart:423-432` |
| F2 | `pairOverWebDav` 走完会调 `peerStore.saveWebDavCredentials(...)`；`PeerStore.localSecretProtector == null` ⇒ **账号口令不落库**（Q2 的 B 模式「不落盘、每次连接询问」），`remote_secret` 留 NULL | `pairing.dart:568`；`packages\core_sync\lib\src\peer_store.dart:332` |
| F3 | `SyncEngine` 构造参数**已经**有 `transportFactory` / `webDavCredentials` / `localMachineCode`；`webDavCredentials` 类型 = `WebDavCredentialProvider` = `Future<WebDavCredentials?> Function()`；`WebDavCredentials({required user, required password})` | `engine.dart:289-322`；`webdav_transport.dart:93-110` |
| F4 | 引擎在 `syncWithPeer`（**async**）里先 `await sessionKeyFromPeer(peer)` 拿会话密钥，再造传输层；`createSyncTransport` 的 webdav 分支**要求** `sessionKey` 非空且 `peer.endpoint` 非空 | `engine.dart:537-545`；`transport_base.dart:257-295` |
| F5 | ⇒ **apps/desktop 不得自己注入 `transportFactory`**：注入会绕过引擎的会话密钥解析，webdav 分支必然抛 `no session key resolved for WebDAV peer` ⇒ 只能通过 `SyncEngine` 的构造参数接线 | 推论（F3+F4） |
| F6 | 本机机器码 = `generateMachineCode(deviceId, utf8.encode(deviceId))`，其中 `deviceId = await engine.localDeviceId()`；**页面里已经有这个值**（`_machineCode`） | `apps\desktop\lib\src\pages\sync_page.dart:410`、`:424` |
| F7 | `SyncEngine.localMachineCode` 是**构造期 `final String`**，而 `localDeviceId()` 是**异步**的 ⇒ 构造 `SyncEngine` 时拿不到本机机器码；但传输层在**同步时**才需要它 | `engine.dart:322`；`engine.dart:499-516`（`_transportForTransport` 是**同步**方法，被 async 的 `syncWithPeer` 调用） |
| F8 | 桌面端「手动输入对端机器码」当前是**手写落库**（`secretHash:''`）⇒ 配对成功但**无法同步**；W6 修好 core_sync 落库后，桌面端必须改成**调 `pairOverWebDav`** | `apps\desktop\lib\src\pages\sync_page.dart:1484-1486` |
| F9 | W5 的 WebDAV 服务器卡**只有账号口令**，**没有配对口令字段** ⇒ §4.4 的手输机器码路径无口令可用 | `apps\desktop\lib\src\pages\sync_page.dart`（WebDAV 服务器卡） |
| F10 | `providers.dart` 的 `syncEngineProvider` **未传** `transportFactory` / `webDavCredentials` / `localMachineCode` ⇒ 默认工厂 webdav 分支拿到 `localMachineCode=''`（`webDavSegmentPattern` 会拒）且 `credentials=null` | `apps\desktop\lib\src\providers.dart:59-65` |
| F11 | l10n 硬数（盘上实测）：`byGetter=894`、`l10nAccessors=894`、合计 **968**（= 894 + 6 + 68） | `apps\desktop\test\l10n_base_test.dart` |

## 2. 本棒要做什么（控制器裁决，照做）

1. **配对口令字段**：桌面端 WebDAV 服务器卡**新增「配对口令」**输入项，与「账号口令」**完全分开**——两个独立输入框、两条独立校验、两条独立文案（账号口令 ⇒ 账号；配对口令 ⇒ 会话密钥派生）。**不要**把两者合成一个字段。
2. **与对端配对动作**：桌面端能用对端机器码（手输或扫码得到）+ 配对口令**真的发起 WebDAV 配对**：调 `pairingServiceProvider` 的 `pairOverWebDav`（`rootUri` = 服务器地址、`localMachineCode` = 本机机器码、`peerMachineCode` = 对端机器码、`password` = **配对口令**、`remoteUser` = 账号、`remotePassword` = **账号口令**）。成功 ⇒ peer 行落库并带会话密钥 ⇒ 可立即同步。**失败要可读**（文案穷尽，不吞异常）。
   - 原「手动输入机器码 ⇒ 直接落库」路径**改为走配对**（F8）；若保留旧路径，必须落到「无法同步」的**明确失败态**，不得静默成功。
3. **凭据接线**：`providers.dart` 的 `syncEngineProvider` 传入 `webDavCredentials`（一个**每次请求时**读取当前内存态的回调）与 `localMachineCode`（见第 5 条）。
4. **内存态凭据持有者**：新增 `apps\desktop\lib\src\sync\webdav_session.dart`（**文件名纯英文 ASCII**）：持有 `endpoint` / `user` / `password` / `localMachineCode`；**不落库**（F2：Q2-B 模式）。引擎侧回调**每次被调用时**读当前值 ⇒ 用户改了凭据立刻生效，**清空后回调返回 null**（⇒ 传输层按「无凭据」明确失败，不回落）。
   - 口令**不得**出现在日志、异常消息、`toString()`、控件 `hint` 之外的持久化处。
5. **本机机器码在同步时可得**（F7 的解法，二选一，**必须选一条并写进报告**）：
   - **方案 A（优先）**：`packages\core_sync\lib\src\engine.dart` 做**最小**改动——让 `localMachineCode` 能在**同步时**解析（例如新增可选的 `Future<String> Function()? localMachineCodeResolver`，在 async 的 `syncWithPeer` 里解析后传给 `_transportForTransport`）。**约束**：既有构造参数与默认行为**逐字兼容**（不传 resolver 时行为与今天完全一致），不改 `createSyncTransport` 的既有签名语义，`packages\core_sync` 基线测试**必须仍全绿**。
   - **方案 B**：`apps\desktop\lib\main.dart` 建库后**异步**算出机器码并 override `syncEngineProvider` ⇒ **前提**：算出的值与 `sync_page._machineCode`（F6）**逐字一致**。
   - **两条路都要有判别性测试**：证明「引擎在同步时用的本机机器码 == 页面显示/配对用的机器码」；坏样本：机器码被改成非法值 ⇒ 必须被传输层拒（明确报错），不得静默成功。
6. **移动端 WebDAV 入口**：`mobile_sync_tab.dart` —— 手机侧也能配 WebDAV 对端并同步：服务器地址 / 账号 / 账号口令 / 配对口令 / 对端机器码 → 配对 → 同步；**不依赖 UDP 扫描**即可走 WebDAV；失败态可读。文案按 `apps\desktop\lib\src\mobile\mobile_strings.dart` 的既有体系走（**若该文件有硬数测试，一并递增；硬数只覆盖 `l10n` 体系**）。

## 3. 写集

- `apps\desktop\lib\src\pages\sync_page.dart`
- `apps\desktop\lib\src\providers.dart`
- `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`
- `apps\desktop\lib\src\sync\webdav_session.dart`（**新建**，纯英文 ASCII 文件名）
- `apps\desktop\lib\src\l10n\parts\shell.dart`、`apps\desktop\lib\src\l10n\l10n_keys.dart`
- `apps\desktop\lib\src\mobile\mobile_strings.dart`（**仅当**移动端文案需要新增）
- `apps\desktop\test\l10n_harness.dart`、`apps\desktop\test\l10n_base_test.dart`（硬数随新增 getter 递增）
- `apps\desktop\test\b81_webdav_desktop_test.dart`（**新建**）
- `apps\desktop\test\b81_webdav_mobile_test.dart`（**新建**）
- **条件写集**：`packages\core_sync\lib\src\engine.dart` + `packages\core_sync\test\b81_webdav_engine_test.dart`（**仅当**按 §2.5 采用方案 A；若动 ⇒ 必须跑 core_sync 门禁）
- **条件写集**：`apps\desktop\lib\main.dart`（**仅当**采用方案 B）
- `packages\core_data\lib\src\webdav_config.dart`（**新建**，「WebDAV 配置仓储」，语义见 §8.2）
- `packages\core_data\test\b81_webdav_config_test.dart`（**新建**）

## 4. 判据（**好样本 / 坏样本对照**，缺一不可）

| # | 判据 | 好样本 | 坏样本（必须失败） |
|---|---|---|---|
| T1 | 配对口令与账号口令**分离** | 两个字段都填 ⇒ 配对请求发出 | 只填账号口令、配对口令为空 ⇒ 配对**失败**且文案指向「配对口令缺失」 |
| T2 | 配对动作真的走 `pairOverWebDav` | 配对成功 ⇒ peer 行**非空**且 `secretHash` 非空 | 直接手写落库（`secretHash:''`）的旧路径**不得**再产生「看起来成功」的对端 |
| T3 | 凭据**不落库** | 保存/测试后，库里搜不到口令明文 | 把口令塞进内存持有者后再查库 ⇒ **仍搜不到** |
| T4 | 引擎凭据回调随内存态变化 | 持有者里有值 ⇒ 回调返回该值 | 持有者清空 ⇒ 回调返回 **null**（⇒ 明确失败，不回落 LAN） |
| T5 | 机器码一致性 | 引擎同步时用的机器码 == 页面 `_machineCode` | 机器码改成非法值 ⇒ 传输层**明确拒**（不静默成功） |
| T6 | LAN 零回归 | 既有 LAN 配对/同步用例全绿 | — |
| T7 | 未知通道不回落（回归护栏） | — | `transport='carrier-pigeon'` ⇒ 抛错，**不是** LAN |
| T8 | l10n 硬数算术闭合 | 新硬数 = 894 + 新增 getter 数；合计 = `byGetter` + 6 + 68 | — |

**判据要有鉴别力**：T1/T4/T5 的坏样本必须**真跑**，且必须证明「去掉实现后测试会红」；不许只写静态断言。

## 5. 门禁

- 跑门前**必须在进程内**设镜像：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。
- **core_sync（仅当动了 core_sync）**：`& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` ⇒ 逐字 `No issues found!`；`& 'F:\soft\flutter\flutter\bin\dart.bat' test --reporter compact` ⇒ exit 0。基线 **130**，W6 落地后会变 ⇒ **以盘上实测为准**（先自己跑一次基线并在报告里写明）。
- **apps/desktop**：`& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze` ⇒ 逐字 `No issues found!`；`& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ exit 0，期望 **1756 + 本棒新增 N**。
- **stdout 一律重定向到文件**（`*>`），**不要走管道**（走管道会触发 0xE9 句柄错误）；**analyze 与 test 分两次调用**。
- 证据落盘：`reports\gate-w7-core-{analyze,test}.txt`（core_sync，若动）、`reports\gate-w7-{analyze,test}.txt`（apps/desktop）。
- **并发纪律**：本棒跑 core_sync 门禁期间**不得**同时跑 `apps\desktop` 的 flutter 门禁；两包门禁**串行**。
- 跑 apps/desktop 全量前先把 `apps\desktop\build\test_cache\build` **改名挪走**（`Move-Item`/`[System.IO.Directory]::Move`，**不删**），否则会撞 OS Error 183。
- 源码：**LF、无 BOM、无 `print(`**（改完逐字复核）。
- 已知坑：`bash` 里不要用含 `\\(build|\.dart_tool` 之类正则（会被本地安全策略误判）；写 Dart 片段用**单引号** here-string（双引号 here-string 会把 `` ` `` 转义写坏源码）；改完逐字复核 `CRLF=0`。

## 6. 诚实边界（必须写进报告）

- 本棒**不碰真实 WebDAV 服务器**（Nextcloud / ownCloud / NAS）⇒ 所有证据来自**自造夹具**与**内存态**；**不得**声称「WebDAV 端到端同步已在真机验证通过」。
- 配对链路的关键判据在 **core_sync（W6）**；本棒只保证**桌面/移动端把口令与机器码正确送进去**，并保证「配对成功 ⇒ peer 行有密钥」可观察。
- 账号口令**不落库**（Q2-B）⇒ **重启应用后需要用户重新输入账号口令**才能同步 WebDAV；这是**设计内**的隐私取舍，不是缺陷，但**必须在报告里写明**，不得当 bug 藏起来。
- 本棒**未做**真机 / 打包产物验收；**Kotlin 编译仍未验**（`flutter analyze` 不编译 Kotlin）。

## 7. 控制器追加（2026-12-12）

| # | 追加项 | 内容 |
|---|---|---|
| 7.1 | 基线 | apps/desktop = **1756**（控制器亲跑实测，`reports\gate-ctrl-w5-test.txt` 末行 `04:01 +1756: All tests passed!`）；core_sync = **130**（W6 落地前） |
| 7.2 | W6 依赖 | `pairOverWebDav` 落库与「密钥可还原」的**实现在 core_sync（W6）**；本棒**不得**改 `pairing.dart` / `peer_store.dart` 的落库逻辑。若发现 W6 没落地，**停下来报告控制器**。 |
| 7.3 | 写集纪律 | 本棒与 W6 **不得**并发修改同一文件；且本棒跑 apps/desktop 门禁时，**不得**同时有别的会话跑 core_sync 门禁。 |
| 7.4 | 交付格式 | 报告须含：改动文件清单（逐个 + 关键行号）、T1–T8 的**好/坏样本**各跑一次的读数、**§2.5 选 A 还是 B 的理由**、门禁盘上回读读数、`VIOLATIONS` / `OUT_OF_SET`（应为 0）、诚实边界、**未做任何 git 写操作**的声明 |
| 7.5 | 不得删改 | **不得**删改 `docs\**`、`tools\**`、`packages\core_db\**`、`packages\core_data\**`；既有文件只可改不可删（遵 R4）。 |

## 8. 控制器追加（2026-12-12 · 第二次追加：core_data 仓储并入本棒）

| # | 追加项 | 内容 |
|---|---|---|
| 8.1 | 为什么 core_data 进本棒 | 方案 §10.1 把「`packages/core_data/lib/src/**`（WebDAV 配置仓储）」列在 B81 的**改**清单里。放在末棒（门禁棒）会变成**无人调用的死代码** ⇒ 控制器裁决：**配置仓储并入本棒**（app 侧同批落地、同时被调用），末棒专注门禁 + 数字登记 + 台账收口。 |
| 8.2 | 仓储语义（**硬约束**） | 新建 `packages\core_data\lib\src\webdav_config.dart`：只存**非密配置**——服务器地址（endpoint）、账号名（remote user）。**账号口令与配对口令一律不落库**（Q2 的 B 模式「不落盘、每次连接询问」）⇒ 仓储的写入接口**不得**接受口令参数；口令只走 `apps\desktop\lib\src\sync\webdav_session.dart` 的**内存态**。落点复用既有 `sync_state` 表（**不新增表、不抬 schema 版本**，B81 的 schema 止于 v12）。 |
| 8.3 | 接线要求 | `apps\desktop` 侧：打开同步页 / 保存 WebDAV 配置时，**非密配置走仓储**（持久），**口令走内存持有者**（不持久）。重启后：地址与账号自动回填，口令为空（需用户重输）——这是设计内取舍，必须在报告与 l10n 文案里说清。 |
| 8.4 | core_data 门禁 | 动了 core_data ⇒ 必须跑 `packages\core_data` 的 `dart analyze`（逐字 `No issues found!`）与 `dart test --reporter compact`（exit 0，基线 **380**，证据 `reports\gate-w7-coredata-{analyze,test}.txt`）。**跨包门禁不得并发**。 |
| 8.5 | 门禁顺序 | core_sync（若动）→ core_data → apps/desktop，**严格串行**；apps/desktop 全量前先挪 `apps\desktop\build\test_cache\build`（改名，不删）。 |
| 8.6 | 不得越界 | **不得**碰 `packages\core_db\**`、`tools\**`、`reports\task51-gate.ps1`、`docs\**`；**不得**新增数据库表或抬 `user_version`。 |
