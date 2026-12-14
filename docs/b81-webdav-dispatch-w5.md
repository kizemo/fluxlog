# B81-W5 派工书 · 桌面端 WebDAV UI（通道切换 / 服务器配置 / 测试连接 / 设备列表 / 失败态）

> 真源 `AGENTS.md`（§2 R1–R9）。上位方案 `docs\b81-webdav-plan.md`（§4.8 UI 口径、§4.9 失败态、分棒表 W5 行、门禁 J1–J8、风险 R1–R7）。控制器追加见 §6。

## 0. 合同信息

| 项 | 内容 |
|---|---|
| 前置 | **W1/W2/W3/W4 全部落地**（`sync_peer` v12 四列 + `transport` 放宽；`WebDavTransport` 真实 API；`pairing.dart` 通道感知；引擎侧传输工厂 + `SyncTransport`）。**W4 未落地 ⇒ 停下来报告控制器。** |
| 写集 | §4 |
| 核心目标 | 桌面端同步页在**不破坏 B80 既有 LAN 行为与用例**的前提下，多出 WebDAV 通道的完整可操作面。 |

## 1. UI 契约（方案 §4.8 + W5 行判据）

1. **通道切换（分段控件）**：顶部新增「局域网 / WebDAV」两段切换。切到 LAN ⇒ **B80 既有界面逐字不变**；切到 WebDAV ⇒ 显示 WebDAV 专属面。
2. **服务器配置（可保存）**：WebDAV 根地址（URL）、账号、端口/HTTPS 开关等配置项**可见、可编辑、可保存**（落 `sync_peer.endpoint` / `remote_user` 等既有列，不新增列）。
3. **测试连接**：一键「测试连接」⇒ 走真实 `WebDavTransport.hello()`（或等价的轻量探测），给出**明确的成功 / 失败**结果。
4. **设备列表**：WebDAV 通道下**没有 UDP 扫描**，改为两个入口 ——「扫描服务器」（PROPFIND `peers/` 列目录）与「手动输入机器码」。
5. **通道徽标**：每个对端条目显示 **LAN / WebDAV** 徽标 + 该通道最近同步时刻。
6. **失败态文案穷尽**：每个失败分支都有**专属文案**（认证失败 / 权限不足 / 未找到 / 存储不足 / 超时 / 不可达 / 协议错误 —— 对应 W2 的 `SyncErrorKind` 七类），**不得**用一个「同步失败」糊过去。
7. **离线可用**：沿用 G7 口径（`tools\gates\g7_offline_usable.ps1` 与 `g5g8\g7_offline_usable.dart`）—— WebDAV 面板在**无网络**时不得抛未捕获异常、不得白屏。
8. **既有 B80 行为与用例逐条不回归**（方案 §374 行）。

## 2. 文案规则

- 桌面端新文案 ⇒ `apps\desktop\lib\src\l10n\parts\shell.dart`（abstract + zh + en）+ `apps\desktop\lib\src\l10n\l10n_keys.dart`（常量 + `byGetter`）。
- **中英文案必须不同**（白名单只有 2 条）。
- **`l10n_base_test.dart` 的两个硬数**：以**盘上当前值**为准**再加本棒新增条数**（L1a 已改成 855/929，L1b 还会再加 ⇒ **必须读盘**）。
- **`l10n_harness.dart` 的 `l10nAccessors` 必须同步加行**（控制器已裁决：这两个文件是同一原子单元）。
- 失败态文案必须**穷尽 `SyncErrorKind` 的七类**，用**穷尽 switch**（不留 default 吞掉），新增枚举值时**编译期**能发现漏网。

## 3. 不做清单

不改协议、不改发现、不改 `WebDavTransport`、不改 `pairing.dart` / `peer_store.dart` / `engine.dart`、不改移动端（属 W6）、不做 WebDAV 口令的本地加密落库（属 W7）、不出包、不抬版本。

## 4. 写集

- `apps\desktop\lib\src\pages\sync_page.dart`
- `apps\desktop\lib\src\l10n\parts\shell.dart`
- `apps\desktop\lib\src\l10n\l10n_keys.dart`
- `apps\desktop\test\l10n_base_test.dart`（**只许改那两个硬数**）
- `apps\desktop\test\l10n_harness.dart`
- `apps\desktop\test\b81_webdav_sync_page_test.dart`（**新建**）

不得改 `apps\desktop\lib\src\mobile\**`、`apps\desktop\lib\src\lan_discovery_responder.dart`、`packages\**`、`docs\**`；不得改 `pubspec.yaml`；不得做任何 git 写操作。

## 5. 测试要求（新建 `b81_webdav_sync_page_test.dart`，界面契约可测）

1. **通道切换可见**：两种通道的专属控件**各自可见**（另一通道不可见）。
2. **配置可保存**：改根地址/账号 ⇒ 保存后**从库/状态读回一致**（不落明文口令）。
3. **测试连接**：成功路径与失败路径各一条，失败时**显示对应 `SyncErrorKind` 的专属文案**。
4. **失败态穷尽**：七类 `SyncErrorKind` 各一条 ⇒ 文案**两两不同**；**不得**有类别落进通用兜底。
5. **设备列表**：WebDAV 通道下**不出现** UDP 扫描入口；出现「扫描服务器」与「手动输入机器码」两个入口。
6. **通道徽标**：对端条目**显示** LAN / WebDAV 徽标。
7. **既有 B80 用例零删改**：`sync_page_test.dart` 与 `mobile_sync_tab_test.dart` 一条不动（**L1b 正在改这两个文件 ⇒ 本棒必须在 L1b 收工后再开工**）。

## 6. 门禁

- 跑测试前**必须**先挪走测试缓存（`Move-Item`，单独成一次调用）：
  ```powershell
  Move-Item 'F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build' "F:\soft\00selfmade\fluxlog\apps\desktop\build\test_cache\build_stale_$(Get-Date -Format yyyyMMddHHmmss)"
  ```
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze`（**在 `apps\desktop` 目录内跑**；在仓库根跑会连带扫 `tools\gates` 产生噪声）⇒ 逐字 `No issues found!`。
- `& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact` ⇒ exit 0；报告写清「基线（盘上实测）+ 本棒新增 N」。
- `flutter test` 输出**不要**接会提前关闭管道的写法（会造出 exit 1 伪失败）。
- Dart 源 **LF、无 BOM、无 `print(`**。

## 7. 诚实边界（必须写进报告）

- WebDAV 通道的**真机 / 真服务器**（Nextcloud / ownCloud / NAS）**没有**联调过 ⇒ 本棒界面证据来自**自造夹具**与桩；
- 「测试连接」按钮在**离线**下的表现只验了「不抛未捕获异常」，**没有**验真实网络行为；
- 真实 NAS 的慢响应 / 大目录 / 权限模型均未验。

---

## 8. 控制器追加（2026-12-12 · 控制器亲跑 B82-Q 门禁之后）

> 本节是控制器在 B82-Q 收工后追加的**契约订正**，与上文冲突时**以本节为准**。

| # | 追加项 | 内容 |
|---|---|---|
| 8.1 | **基线以盘上实测为准** | `apps\desktop` 门禁基线 = **1745**（1708 + B82-Q 的 37），**不是**正文里写的 1708；`apps\desktop\test\l10n_base_test.dart` 硬数 = **`byGetter=866` / `l10nAccessors=866` / 合计 940**（866 + 6 + 68）⇒ **先读盘再改** |
| 8.2 | **`sync_page.dart` 已被 B82-Q 占用** | 该文件里**已有** B82-Q 的扫码配对面板：key `sync-pair-qr-dialog` / `sync-pair-qr-image` / `sync-pair-qr-endpoint` / `sync-pair-qr-close`，方法 `_openPairQr()` / `_showPairQrDialog()`，多网卡下拉 `_lanHosts` / `_lanHost`。**W5 不得删改这些**；WebDAV 面板与二维码面板**并存**，不是替换关系 |
| 8.3 | **W5 是唯一在写 `sync_page.dart` 的棒次** | B82-Q 已收工；W5 与 W6（移动端）**串行**⇒ W6 **不得**碰 `sync_page.dart`（W6 写集只含 `lib\src\mobile\**`） |
| 8.4 | **跨包 / 同包门禁不得并发** | `apps\desktop` 的 `flutter test` 会编译 `packages\core_sync` 源码 ⇒ 跑 `apps\desktop` 门禁期间**不得**同时跑 core_sync 门禁，也**不得**同时有第二个 worker 在 `apps\desktop` 内跑门禁 |
| 8.5 | **七类失败的枚举名以盘上为准** | `packages\core_sync\lib\src\transport_base.dart` 的 `enum SyncErrorKind` = **`unauthorized` / `forbidden` / `notFound` / `insufficientStorage` / `timeout` / `unreachable` / `protocol`**（七类，逐字）。W5 **只消费不改**；**不得**在 `packages\**` 增删枚举值（会让穷尽 switch 的编译期断言失效） |
| 8.6 | **不许把 WebDAV 口令写进 DB** | 口令落库默认 `PeerStore.localSecretProtector == null` ⇒ `remote_secret` 留 **NULL**；口令**只**在内存里交给传输层 |
| 8.7 | **诚实边界照抄 §7**，并补一条 | 本棒同样**没有**真实 Nextcloud / ownCloud / NAS 联调；「离线」只验「不抛未捕获异常」；桌面端「测试连接」按钮的**成功**路径同样只能靠**自造夹具 / 桩** |
| 8.8 | **控制器已亲跑的判据（供你对齐）** | core_sync `dart test` = **`00:44 +130: All tests passed!`**（`reports\gate-ctrl-w4-test.txt`）；apps/desktop `flutter test` 读数见 `reports\gate-ctrl-q-test.txt`（控制器亲跑，B82-Q 后基线 **1745**） |
