# B82 · 局域网发现修复 + 扫码配对 裁决台账（控制器 · 2026-12-12）

> **真源关系**：本文件是 B82（用户当轮补充项 1、2）的**裁决记录**。冲突优先级：**用户当轮决定 > 派工书 > 本文件 > handoff > README**（`AGENTS.md` §6）。
> **本文件由控制器独占写入**（R6：复选框只有控制器能打勾）。实现一律经 worker 子会话（R1 / R8）。
> **分发边界**：B82 全程沿用 B81 口径 —— **不抬版本、不出包、不打 tag、不发 GitHub Release**（R3 未破）。

---

## §1 背景：三条用户补充项的归属

| 用户补充项 | 归属批次 | 状态 |
|---|---|---|
| ① 手机/PC 局域网扫描**互相发现不了** | **B82-L1**（本文件 §3） | 根因已坐实，待派工 |
| ② **手机扫码配对**，PC 端提供二维码 | **B82-Q1/Q2/Q3**（本文件 §4） | 裁决完成，待派工 |
| ③ GitHub README 旧产品名 `actlog` → `FluxLog` + 标题海报换用户附图 | **B82-W1**（`docs\b82-readme-brand-dispatch.md`） | ✅ 已落地并由控制器盘上独立复核（详见 §7） |

---

## §2 根因结论（只读排查已坐实，非推测）

来源：`bg_60ab1db2`（只读 explore，控制器复核源码）。判据均为**源码/系统实查**，不是文档转述。

| 编号 | 结论 | 证据 |
|---|---|---|
| **RC-1** | **`DiscoveryResponder` 全仓只有定义 + 单测，没有任何生产实例化点** ⇒ 桌面端**从不应答**探测包 | `packages\core_sync\lib\src\discovery.dart:77` 是唯一定义处；`apps\desktop\lib\src\pages\sync_page.dart:405-453` 的 `_startServer()` 只起 `SyncServer` |
| **RC-2** | **手机端在协议里根本不是对端**：既无 `DiscoveryResponder` 也无 `SyncServer` ⇒ 手机只有「扫描端」，没有「被扫端」 | `apps\desktop\lib\src\mobile\mobile_sync_tab.dart` 无 responder / server 实例化 |
| **RC-3** | AndroidManifest 缺 `CHANGE_WIFI_MULTICAST_STATE`（现只有 `POST_NOTIFICATIONS` / `INTERNET` / `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`） | `apps\desktop\android\app\src\main\AndroidManifest.xml` |
| **RC-4** | 广播只发 1 次，且 `broadcastEnabled` / send 的 `SocketException` 被**静默 catch** ⇒ 「没发出去」与「对方没应答」不可区分；移动端文案把「端口被占」误报成「Wi-Fi 没开」 | `packages\core_sync\lib\src\discovery.dart` 扫描路径；`mobile_sync_tab.dart` 文案 |
| **RC-5** | Windows 防火墙规则**已存在但 RemoteAddress 限死 `192.168.1.0/24`**（`fluxlog LAN sync (B78)` UDP 41337、`fluxlog LAN sync HTTP (B78)` TCP 41338，Profile=Any）。**控制器盘上复核（2026-12-12，ELEVATED=True）**：本机以太网 IP = `192.168.1.8/24` ⇒ **同网段手机不受该规则影响**；RC-5 仅在**手机不在 `192.168.1.0/24`** 时才成为拦路虎。该最小范围是 B78 有意决策（`docs\b78-release-1.2.20-20261209.md:37`），**本批默认不改**（见 §6） | 机器实查 `Get-NetFirewallRule -DisplayName 'fluxlog LAN sync*'` + `Get-NetIPAddress` |
| — | 已排除：绑定地址、报文格式、`protocolVersion`、端口占用、多网卡路由（本机以太网 metric 25 胜出，广播走 192.168.1.8）均正常 | 同上 |

**结论**：手机/PC 互相发现不了，**手机扫不到 PC 与 PC 扫不到手机是同一个根因 RC-1 的两个方向**，不是两个 bug。

---

## §3 裁决 D1–D4（局域网发现修复）

### D1 桌面端在 `_startServer()` 内同起 `DiscoveryResponder`（修 RC-1 的「PC 应答」方向）

- 构造签名已核实：`DiscoveryResponder({required deviceId, required machineCode, required displayName, required httpPort, this.port = defaultDiscoveryPort})`。
- **`httpPort` 必须传 `server.port`（实际绑定端口），不能传 `preferredPort`**：端口被占用时 `SyncServer` 会自动改端口，对外广播错端口会让手机连不上。
- `stopServer()` 必须一并停 responder（否则 UDP 端口残留、手机仍能扫到一台「已下线」的 PC）。
- 判据：`apps\desktop\lib\` 存在 `DiscoveryResponder` 的**生产实例化点**（门禁断言，防回归）。

### D2 移动端起 responder，`httpPort = 0` 表示「本机不提供 LAN 直连传输」（修 RC-1 的「手机应答」方向）

- **协议零变更**：不新增 `DiscoveryResponse` 字段（`fromJson` 对未知键的容忍度未经核实，擅自加字段有破坏解析的风险）。用**既有语义**表达：`httpPort == 0` ⇒ 该设备只可被发现、不可直连。
- PC 端 UI 遇到 `httpPort == 0` 的发现结果 ⇒ 标注「需经 WebDAV 同步」，**不**发起 LAN 直连。
- 后果：手机→PC 的 LAN 直连（手机作客户端推给 PC 的 SyncServer）**本来就通**（PC 是服务端）；PC→手机的 LAN 直连**在协议层不存在**（手机不作服务端），本批**不**为此让手机起 HTTP 服务（范围膨胀，且与 B81 WebDAV 正交）。
- 诚实边界：**「双向可发现」达成；「双向可直连」不在本批范围**，PC 侧对手机的直连需求由 B81 WebDAV 覆盖。

### D3 Android 侧只加 `CHANGE_WIFI_MULTICAST_STATE` 权限，**不**引 `WifiManager.MulticastLock`

- 手机**只接收单播应答**（PC 回应的是单播），不靠多播接收 ⇒ 缺权限不是「扫不到」的根因（根因仍是 RC-1）。
- 加权限属零风险 manifest 变更；`MulticastLock` 需 platform channel / 插件 ⇒ **突破 B69-2「零原生依赖」**，本批不做。
- 若真机复测仍收不到，再单列批次裁决（诚实边界，见 §6）。

### D4 诊断可观测性：把「没发出去」与「对方没应答」分开报（修 RC-4）

- 扫描失败文案必须能区分：广播发送失败（网络/多播被禁/无权限） vs 已发出但无应答（对方未运行 / 被防火墙丢 / 不在同一网段）。
- **端口占用不再误报成「Wi-Fi 没开」**。
- 判据：坏样本对照（服务器未启动 ⇒ 「无应答」；无网络权限 ⇒ 「广播失败」）。

---

## §4 裁决 D5–D8（扫码配对）

### D5 手机侧扫码方式 = **系统相机扫码 + 深链唤起**（不再等问卷）

- 问卷未回收，按用户既有偏好「明显的选择按推荐方案直接做、不发问卷打断」**直接裁决为系统相机方案**。
- 理由：手机侧因此**零新依赖、零摄像头运行时权限、零 ML Kit / 零 Google Maven 拉包风险**（本机 Gradle 走腾讯镜像，拉 ML Kit 可能失败），**不破 B69-2「零原生依赖」**。
- 落法：二维码内容是深链 `fluxlog://pair?...` ⇒ 用户用系统相机扫码 ⇒ 系统唤起本 App ⇒ App 解析深链完成配对。手机 App 内**不做**相机预览。
- 备选（应用内相机扫码 + `mobile_scanner`）如日后要做，另开批次（需重新评估 B69-2 与 Gradle 镜像）。

### D6 二维码承载 = **PC 端出码**（用户明确要求 PC 端提供二维码）

- 依赖：`qr_flutter` **4.1.0**（腾讯镜像 `pub.flutter-io.cn` 已实查可取；其唯一依赖 `qr` 3.0.1；**纯 Dart、无原生代码** ⇒ 不破 B69-2）。
- 仅加在 `apps\desktop\pubspec.yaml`（桌面端出码）；**移动端不加任何依赖**。

### D7 二维码载荷 = 深链 + 配对凭据（免口令、免 HTTP 配对往返）

格式（URL query，参数名短名）：

```
fluxlog://pair?v=1&host=<PC_IP>&port=<PC_HTTP_PORT>&mc=<machineCode>&did=<deviceId>&name=<displayName>&salt=<saltBase64>&key=<sessionKeyBase64>&exp=<unixMillis>
```

- `key` = 本机派生会话密钥（base64）⇒ 手机**直接落 peer 行**（`secretHash = key`），不需要用户输入口令，也不需要打 `/pair` HTTP 往返。
- `salt` = 本机配对 salt（base64）⇒ WebDAV 通道的确定性 salt 派生可复用。
- `exp` = 有效期（建议 5 分钟）⇒ 过期二维码拒收。
- **安全口径（须写进 UI 文案）**：二维码**等同凭据本身**，屏上可见期间持有者即可配对；不截图外传、不在日志/异常里出现 `key`。
- 落库纪律：手机侧收到深链 ⇒ 落 `sync_peer` 行（`transport='lan'`）；`transport='webdav'` 由 B81 W3 的通道感知逻辑承载。

### D8 PC 端出码前置条件

- PC 必须已存在本地配对凭据（`PairingService.loadLocalCredential()` 非空）⇒ 无凭据时出码入口置灰并提示「先设置同步口令」。
- 出码内容里的 `host` 取本机当前 LAN IP（多网卡取与手机同网段的那个；取不到则不显示二维码并说明原因）。**本机实况（控制器 2026-12-12 实查）**：以太网 = `192.168.1.8/24`（唯一物理网卡，metric 25 胜出）；`vEthernet (Default Switch)` = `172.28.192.1/20` 是**虚拟网卡，必须排除**（误取会把不可达地址写进二维码）。
- 二维码窗口：**不截屏传播、不写日志**；关闭即失效（可选「刷新」按钮重新生成新 exp）。

---

## §5 分棒与写集表（R1：写集互不重叠，同一文件只允许一个写者）

> **前置约束**：B82 全部棒位**排在 B81 之后**，原因：`sync_page.dart` / `mobile_sync_tab.dart` / `pairing.dart` 三个文件分别是 B81 的 W5 / W6 / W3 写集（R1 写集重叠必须串行）。
> **额外并发约束**：同一 Flutter 包内不得有两个 worker 同时跑 `flutter test`（`build\test_cache` 冲突 ⇒ OS Error 183），故同包棒位一律串行。

| 棒 | 范围 | 写集（唯一拥有者） | 验收判据（摘） | 状态 |
|---|---|---|---|---|
| **L1** | 桌面端接上 `DiscoveryResponder`（RC-1 修 PC 方向） | `apps\desktop\lib\src\pages\sync_page.dart`、`apps\desktop\test\**` | `httpPort = server.port`（非 preferredPort）；停止服务后 UDP 41337 释放；**门禁断言：`apps\desktop\lib\` 存在 `DiscoveryResponder` 生产实例化点** | ⏳ 待派 |
| **L2** | 移动端 responder（RC-1 修手机方向）+ Android 权限 + 诊断文案（RC-3 / RC-4） | `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`、`apps\desktop\android\app\src\main\AndroidManifest.xml`、`apps\desktop\test\**` | 手机应答探测且 `httpPort=0`；manifest 含 `CHANGE_WIFI_MULTICAST_STATE`；坏样本对照：未开服务器→「无应答」而非「Wi-Fi 没开」 | ⏳ 待派 |
| **Q1** | 桌面端出码（依赖 `qr_flutter`） | `apps\desktop\pubspec.yaml`、`apps\desktop\lib\src\pages\sync_qr_dialog.dart`（新增）、`apps\desktop\lib\src\pages\sync_page.dart`、`apps\desktop\test\**` | 二维码内容 = D7 深链格式逐字段正确；无本地凭据时入口置灰；`key` 不入日志 | ⏳ 待派 |
| **Q2** | 手机侧深链接收（零新依赖） | `apps\desktop\lib\src\mobile\mobile_sync_tab.dart`、`apps\desktop\android\app\src\main\AndroidManifest.xml`、`apps\desktop\test\**` | manifest 声明 `fluxlog://` scheme；解析深链后落 peer 行；`exp` 过期拒收；坏样本：缺字段 / 过期 / 非法 base64 均有明确失败态 | ⏳ 待派 |
| **Q3** | 配对落库 API（免口令建 peer） | `packages\core_sync\lib\src\pairing.dart`、`packages\core_sync\test\**` | 新增方法只写 `sync_peer` 行、不落口令明文；同机同通道幂等；与 B81 W3 的通道感知逻辑一致 | ⏳ 待派 |
| **G1** | 门禁与台账 | `tools\gates\**`、`reports\task51-gate.ps1`、`docs\**` | 门禁数字按**当轮实测**登记；`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0` | ⏳ 待派 |

---

## §6 诚实边界（B82 明确未做 / 未验证）

- **真机未验证**：手机端 responder、manifest 深链、系统相机扫码唤起，**全部未在真机上跑过**（本会话无手机可驱）。D3 明确写「若真机复测仍收不到，再单列批次」。
- **PC→手机 LAN 直连不在本批范围**（协议层不存在，见 D2）。
- **Windows 防火墙 RC-5 是机器级问题**，不在仓库写集内：规则 `fluxlog LAN sync (B78)` / `fluxlog LAN sync HTTP (B78)` 的 RemoteAddress 为 `192.168.1.0/24`（B78 有意最小范围，`docs\b78-release-1.2.20-20261209.md:37`）。本机以太网 = `192.168.1.8/24` ⇒ **同网段手机无需动防火墙**；只有真机复测发现手机不在该网段时，才需用管理员 PowerShell 改宽（届时由控制器给命令，不擅自改用户防火墙）。
- **B82 不出包、不装机、不发布、不抬版本**（R3 未破）。

---

## §7 B82-W1（README 品牌批）已落地复核结论

- `README.md`：海报 → `docs/assets/fluxlog-hero.png`；`# Actlog` → `# FluxLog`；CI 徽章 URL → `github.com/kizemo/fluxlog/...`；L30/42/60 自称 → FluxLog；L93 锚点 `#what-actlog-is-for` → `#what-fluxlog-is-for`；L292 `actlog/` → `fluxlog/`。
- `README.zh-CN.md`：海报 → `docs/assets/fluxlog-hero-zh.jpg`；标题 → `# 知行日志 · FluxLog`；徽章 URL、自称、L93 锚点、L290 目录树同改。
- 资产：`fluxlog-hero.png` 301,469 B = 用户附图逐字节副本（SHA256 `48D8BCA6B2032F1D90A267EEF75C84328BDD1438FF0CB91355555AF5C064DA2B`，PNG 魔数 `89 50 4E 47 0D 0A 1A 0A`，1318×736）；`fluxlog-hero-zh.jpg` 106,170 B（`git mv` 自 `actlog-hero-zh.jpg`）；`fluxlog-hero-legacy-20261212.png` 281,186 B（`git mv` 自 `actlog-hero.png`，字节不变）。**旧图未删**（R4）。
- 残留仅 4 行「类别 D」并已逐条判定保留：`README.md:454/456`、`README.zh-CN.md:449/451` —— `ACTLOG_MIGRATE=RENAME_OK`（安装器真实输出字面量）与「practilog → actlog 历史就地改名」叙述。
- **未做**：git 零写操作（未 commit / 未 push / 未 tag）；GitHub 上 README 锚点与图片的实际渲染**未起浏览器验证**。
