# B94-W5 派工书：core_sync discovery 用例确定性修复

> 本派工书是 W5 的**唯一实现契约**。控制器（root session）不改 `packages/**`，一切改动由本 worker 子会话落地。
> 落盘时间：2026-12-15。写集与其它 worker 互斥，串行执行。

---

## 1. 触发事件

B94 收口后最终树（`85a080c`）的门禁第 4 轮判 **FAIL**，唯一红项在 `packages/core_sync`：

```
FAIL_ITEM=core_sync.test:EXIT=1
FAIL_ITEM=core_sync.test:RESULT=FAIL
FAIL_ITEM=core_sync.test:COUNT=176 EXPECT=177
```

证据：`reports\b94\gate-round4.txt`、`reports\task51-gate\core_sync.test.txt`、`reports\b94\core-sync-gate4-detail.txt`。

盘上失败明细（`reports\task51-gate\core_sync.test.txt`，374 行）：

```
L300: 00:08 +143 -1: test\discovery_test.dart: repeated replies from one device collapse by deviceId [E]
L301: Expected: <2>
L302: Actual: <1>
L371: 00:25 +176 -1: Some tests failed.
```

整包 176 通过 / 1 失败，**失败面只有一条**：`repeated replies from one device collapse by deviceId`
（`packages\core_sync\test\discovery_test.dart:84`）。断言语义是「三条应答（dev-dup ×2 + dev-other ×1）必须按 deviceId 收敛成 2 条」，
实测只收敛出 **1** 条 ⇒ 有一整组应答（很可能是一整次探测周期）没有进入 `found`。

---

## 2. 已排除的假设（控制器已实测，别再走一遍）

### 2.1 「单跑该文件必失败」是**坏命令造出来的假象**

控制器上一轮用下面的命令做定性，**引号在 shell 层被吞掉**，`--plain-name` 的值被拆成 7 个独立词，
`dart test` 把每个词当成一个测试文件路径，于是产生 7 条 `Failed to load "<word>": Does not exist.`：

```
dart test test/discovery_test.dart --plain-name "repeated replies from one device collapse by deviceId"
```

证据 `reports\b94\core-sync-flake-run1.txt`（RUN1..RUN5 同形）：

```
00:00 +0 -1: loading replies [E]
  Failed to load "replies": Does not exist.
... 共 7 条 ...
00:04 +1 -7: Some tests failed.
```

末行 `+1` 说明**目标用例本身每次都通过**，那 7 个 `-` 全是「文件不存在」的加载错误。
⇒ 结论：**单跑从不失败**；失败只发生在**整包并发**时。上一轮台账里「单跑稳定失败」的说法作废。

### 2.2 B94 与本失败无因果关系

B94 的产品 commit `c13a41a` 对 `packages/` 的改动只有 `core_db` / `core_data` / `core_domain`，
**没有碰 `core_sync` 一个字节**；门禁第 2、3 轮跑的是同一份 `core_sync` 代码，177 全绿。
本失败是既有的、间歇性的 UDP 用例时序/隔离问题。

### 2.3 整包重跑不是稳定失败

`reports\b94\core-sync-suite-rerun.txt`：`00:25 +177: All tests passed!`（整包复跑通过）。
即：**间歇性**，不是必挂。

---

## 3. 现场事实（worker 必须自己读一遍再动手）

### 3.1 `packages\core_sync\lib\src\discovery.dart`

- `discoverLanDevices({timeout, discoveryPort, selfDeviceId, probeLoopback})`
  - `RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)` 绑扫描套接字（`anyIPv4`，非 loopback）；
  - `socket.broadcastEnabled = true`，随后发 **2 个**探测：广播 `255.255.255.255:discoveryPort` +
    回环 `127.0.0.1:discoveryPort`（`probeLoopback` 默认 true）；
  - `socket.listen` 收包，`found.putIfAbsent(device.deviceId, ...)` 按 deviceId 折叠；
  - `await Future.delayed(timeout)` 后 `cancel()` + `close()`，返回 `found.values`。
- `_drain(socket, onDatagram)`：一次 read 事件里把队列排空；**`receive()` 抛 `SocketException` 时直接 `return`，队列里剩下的数据整批丢弃**。

### 3.2 `packages\core_sync\test\discovery_test.dart:84`

- 假对端 `RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)`（绑 `0.0.0.0`），listen 里对**收到的每一个**数据报
  回 3 条应答：`dev-dup`（httpPort 41338）、`dev-dup`（httpPort 41339）、`dev-other`（httpPort 41340），
  回送地址是 `datagram.address` / `datagram.port`。
- 因为假对端绑在 `0.0.0.0`，它会同时收到 **广播副本**（可能按出网网卡数收到多份）和 **回环副本**
  ⇒ 同一轮扫描可能触发 **多轮** 3 条应答。
- 广播副本的 `datagram.address` 是发送方被操作系统选出的源地址（LAN / VPN 网卡地址），
  假对端把应答发回该地址 ⇒ **应答有可能走不到扫描套接字**；回环副本发回 `127.0.0.1` 必定可达。
- 扫描套接字绑在 `0.0.0.0`，收到的每条应答按 deviceId 折叠；只要「两轮探测中有一轮成功收到 3 条」，
  结果就应当是 2 条。实测偶发只收到 1 个 deviceId。

---

## 4. 你的任务

让 `packages/core_sync` 整包测试**确定性全绿**：整包跑必须每次都是 `+177: All tests passed!`。

**根因判断与方案由你定**，但必须落在下面这些硬约束里。

---

## 5. 硬约束（违反任一条 = 本棒不合格）

1. **测试数量必须是 177，用例数一个都不许变。**
   门禁 `reports\task51-gate.ps1` 的 `core_sync` 期望值是 **177**（硬数字判据）。
   - 不许新增测试用例（+1 就 FAIL）；
   - 不许删除 / 合并 / 跳过任何用例；
   - 不许用 `@Skip` 掩盖；
   - 若你���得需要一条新断言，**折叠进已有用例**里，不要新开用例。
   - `test\discovery_test.dart` 现有 10 条用例，修改后仍是 10 条。
2. **不许放宽门禁**：不得改 `reports\task51-gate.ps1` 的任何期望值、阈值、判据、跳过逻辑。
3. **不许削弱断言语义**。收尾那条用例必须仍然证明：
   - `found.length == 2`（`isNotEmpty` / `greaterThan(1)` / `>= 1` 一律不算数）；
   - `dev-dup` 在结果里**恰好出现 1 次**（重复应答确实被折叠掉了）。
   允许的做法是「让应答必定可达」或「在超时窗口内重试直到收齐」，不允许的做法是「把 2 改成 1」。
4. **不许把产品行为改坏**。`discoverLanDevices` 的签名与语义（返回空列表表示「没人应答」、
   抛 `DiscoveryException` 表示「探针没出去」、按 deviceId 去重）必须保持。
   若必须动 `lib\src\discovery.dart`，只能在**不改变对外语义**的前提下修真实缺陷，并在验收报告里逐条说明。
5. **不许引入新依赖**，不许改 `packages\core_sync\pubspec.yaml`。
6. **写集（可写文件，全集，超出即越界）**：
   - `packages\core_sync\test\discovery_test.dart`（主目标）
   - `packages\core_sync\lib\src\discovery.dart`（**仅在能证明是产品真实缺陷时**才可动，需在报告里论证）
   - `reports\b94\w5-core-sync-acceptance.md`（你的验收报告）
   其它任何文件（`apps\**`、其它 `packages\**`、`docs\**`、`AGENTS.md`、根 `README*`、门禁脚本）**一律不许碰**。
7. **不许 commit / push / tag**：版本控制由控制器做。
8. Dart 源规范：**LF 换行、无 BOM、`print(` 出现次数 = 0**。

---

## 6. 验收判据（全部要落盘证据）

在 `F:\soft\00selfmade\fluxlog\packages\core_sync` 目录下：

| # | 判据 | 要求 |
|---|------|------|
| A1 | `dart test --reporter compact` 整包 | **连续 5 次**，每次末行都是 `+177: All tests passed!` |
| A2 | `dart test test\discovery_test.dart --reporter compact` 单文件 | **连续 5 次**，每次 10 条全过（末行 `+10`） |
| A3 | 并发压力下整包 | 同时起 3 个整包 `dart test` 进程，**重复 3 轮**，9 次全绿（复现整包并发场景） |
| A4 | `dart analyze` | 逐字 `No issues found!` |
| A5 | 用例总数 | 整包末行必须是 `+177`，一个用例都不许增减 |
| A6 | 验收报告 | `reports\b94\w5-core-sync-acceptance.md`：根因结论、改动清单（文件 + 改动摘要）、A1–A5 每条的确切命令与末行原文、**改前失败证据**与**改后通过证据**对照 |

> A3 若因机器资源跑不动（起 3 进程 CPU 打满），允许降级为「起 2 进程 × 5 轮」，但必须在报告里写明实际做法与实际轮次。

---

## 7. 本机执行环境（照抄，别自己发明）

```powershell
$root = 'F:\soft\00selfmade\fluxlog'
$dart = 'F:\soft\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe'
$pkg  = "$root\packages\core_sync"

# 整包（不要 Set-Location，会被权限闸门拦）
$o = "$root\reports\b94\w5-suite.out.txt"; $e = "$root\reports\b94\w5-suite.err.txt"
$p = Start-Process -FilePath $dart -ArgumentList 'test','--reporter','compact' `
     -WorkingDirectory $pkg -NoNewWindow -Wait -PassThru `
     -RedirectStandardOutput $o -RedirectStandardError $e
"EXIT=$($p.ExitCode)"
Get-Content -LiteralPath $o | Select-Object -Last 3
```

坑（已在本棒踩过，别重蹈）：

- **`Set-Location` 进包目录再跑 dart/flutter 会被权限闸门拦** ⇒ 一律用 `Start-Process -WorkingDirectory`。
- **stderr 文件可能为空**，`Get-Content -Raw` 空文件返回 `$null` ⇒ 拼字符串前先判空。
- **连续 `Start-Process dart` 不加间隔会整片退出 `0xC0000142`** ⇒ 每轮之间 `Start-Sleep -Seconds 2`。
- **短命令用 `-Wait` 可以，长命令 `-Wait` + 重定向会永久阻塞**（本项目坑 265）⇒ `dart test` 是短命令，可以用 `-Wait`。
- **按名字筛选用 `-ArgumentList` 数组传参**，元素含空格时 PowerShell 会自动加引号；
  但**必须核对输出头部的用例名**确认筛对了（看到 `Failed to load "<word>"` 就是又被拆词了）。
- 门禁脚本自己会挪走 `apps\desktop\build\test_cache\build`，**不要手工挪目录**。

---

## 8. 交付

1. 改动落在第 6 节写集内，工作树里**只**有你被授权的这 2–3 个文件的改动。
2. `reports\b94\w5-core-sync-acceptance.md` 写完并落盘。
3. 最终回复给控制器：**根因一句话 + 改了什么 + A1–A5 的实测末行原文 + 整包用例总数**。
   不要复述本派工书。
