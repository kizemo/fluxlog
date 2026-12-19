# B97-W3 派工书 · 红 / 绿样本自证（鉴别力）

> 批次 **B97**（接 B96 收口棒）· 计划 `docs\b97-plan.md` §6「鉴别力自证（R5）」
> 派工对象：**worker 子会话**（控制器零改动 `apps\**` / `packages\**`，守 R1）
> 版本：**1.2.24+22**（本棒不抬版本号）

---

## 0. 背景与为什么需要这一棒

B97-W1（core_data 农历标签口径）、B97-W2（桌面端日历格农历行 + 四类文本分层）两棒
均已收工，全量门禁第 1 轮 **PASS**（desktop **1940** / core_data **507** /
core_db 238 / core_domain 110 / core_sync 177，五包 `ANALYZE=VERBATIM`，
`VIOLATIONS=0` / `OUT_OF_SET=0` / `PS1_ASCII_VIOLATIONS=0`）。

**但**：计划 §6 的最后一行「鉴别力自证（R5）」要求 **每棒至少一条红样本**
（改坏实现 → 判据必红）＋ 恢复后绿样本日志。W2 的用例文件头注释里写了
「红样本：去掉农历行（或把农历字号改成与节日相同）⇒ 判据转红；恢复后转绿
（过程见本棒回报）」，**可是过程日志没有落盘**：
`reports\b97\` 下当前只有 8 个装置文件，**无任何 `red` / `green` 日志**，
`docs\` 下也**无 worker 回报文件**。

⇒ 判据目前只能证明「实现是对的」，**证明不了「判据有鉴别力」**。本棒专门补这一段证据。

---

## 1. 写集（严格限定，越界即判红）

### 1.1 允许**临时**改坏、且必须逐字还原的文件（2 个）

| 文件 | 改坏方式 |
|---|---|
| `packages\core_data\lib\src\festivals.dart` | 改 `lunarDayName` 的**一处**返回值（见 §3.1） |
| `apps\desktop\lib\src\widgets\calendar_month_view.dart` | 改 `showLunar` 的**一处**取值（见 §3.2） |

### 1.2 允许产出的文件（5 个，全部在 `reports\b97\`）

- `reports\b97\b97-red-w1.txt` —— W1 红样本日志
- `reports\b97\b97-green-w1.txt` —— W1 还原后绿样本日志
- `reports\b97\b97-red-w2.txt` —— W2 红样本日志
- `reports\b97\b97-green-w2.txt` —— W2 还原后绿样本日志
- `reports\b97\b97-restore-verify.txt` —— 四文件 sha256 基线 vs 还原后逐字比对

### 1.3 禁止（任何一条越界都算本棒失败）

- ❌ **不得改任何测试文件的断言**（`packages\core_data\test\b97_lunar_label_test.dart`、
  `apps\desktop\test\b97_calendar_lunar_test.dart` **一个字都不许动**）——
  红样本必须由**实现**改动触发，改断言造出来的红是假红。
- ❌ 不得新增 / 删除 / 重命名 `apps\**`、`packages\**` 下的任何文件。
- ❌ 不得动 `apps\desktop\lib\src\l10n\**`（删 getter 会打红 `l10n_base_test.dart`
  三处精确计数 1004 / 1004 / 1088）。
- ❌ 不得动 `_lunarInfo` 农历表（`packages\core_data\lib\src\festivals.dart` 内，
  1900–2100 的数据表一个字节都不许改）。
- ❌ 不得做任何 git 写操作（commit / push / tag / stash / checkout / restore）——
  还原一律用**文件级备份 + 写回**，并用 sha256 自证（R3 / R4）。
- ❌ 不得删文件（永久删除禁止）；备份文件留在 `reports\b97\` 下即可。

---

## 2. 环境与命令

```powershell
# 镜像必须**进程内**设置
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'

# desktop（单文件，不是全量）
& 'F:\soft\flutter\flutter\bin\flutter.bat' test test/b97_calendar_lunar_test.dart --reporter compact

# core_data（单文件）
& 'F:\soft\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe' test test/b97_lunar_label_test.dart --reporter compact
```

- 跑 desktop 测试前先把 `apps\desktop\build\test_cache\build` **改名挪走**
  （`Rename-Item`，**不删**），否则 OS Error 183 挂死（坑 183）。
- 本棒**不跑全量**（全量已由控制器亲跑并 PASS），只跑两个单文件用例。
- 本机 shell = **PowerShell**。写操作与 `Set-Location` **拆成两条命令**
  （同一条里写文件会被本地硬安全策略拦下）。
- 目录改名用 `Rename-Item -NewName ...`（`Move-Item` 目录会被拦）。
- 整文件写回用 `[IO.File]::WriteAllText($p, $t, (New-Object System.Text.UTF8Encoding($false)))`
  保 **UTF-8 无 BOM**（源文件是无 BOM 的）。

---

## 3. 步骤（**严格按顺序**，中途不得跳过还原）

### 3.0 基线取证（先做）

把下列 4 个文件的 **sha256**（前 16 位 + 完整值）写进 `reports\b97\b97-restore-verify.txt`：

1. `packages\core_data\lib\src\festivals.dart`
2. `packages\core_data\test\b97_lunar_label_test.dart`
3. `apps\desktop\lib\src\widgets\calendar_month_view.dart`
4. `apps\desktop\test\b97_calendar_lunar_test.dart`

同时把 2 个**待改坏**的源文件复制一份备份到
`reports\b97\backup\`（`Copy-Item`），文件名加 `.orig` 后缀。

### 3.1 W1 红样本（core_data）

改坏点：`packages\core_data\lib\src\festivals.dart` 里 `lunarDayName` 的
**21..29 那一档**（现为「廿一」…「廿九」）——改成「二十一」…「二十九」即可
（**只改这一处**，不要动表结构）。

预期：`packages\core_data\test\b97_lunar_label_test.dart` 判红
（判据 1 的「21..29 用『廿』字（两段不混）」必红；
判据 1 的「派工书点名的八档逐字命中」里 `lunarDayName(21) == '廿一'` 也必红）。

1. 跑 core_data 单文件测试 ⇒ **必须 FAIL**（退出码非 0）。
2. 把完整输出（含失败的用例名、期望值、实际值、失败计数）写入 `reports\b97\b97-red-w1.txt`，
   文件头写明：命令、退出码、红/绿用例计数、关键失败行。
3. **还原** `festivals.dart`（用备份写回）。
4. 重跑同一命令 ⇒ **必须 PASS**（退出码 0，失败数 0）⇒ 输出写入
   `reports\b97\b97-green-w1.txt`。

### 3.2 W2 红样本（desktop）

改坏点：`apps\desktop\lib\src\widgets\calendar_month_view.dart` 里
`showLunar` 的取值（现形如 `l10n.language == AppLanguage.zh`）——改成
`false` 即可（**只改这一处**）。

预期：`apps\desktop\test\b97_calendar_lunar_test.dart` 判红
（判据 1「中文态格内有农历行」必红；判据 4 的农历行基线也必红）。

1. 跑 desktop 单文件测试 ⇒ **必须 FAIL**（退出码非 0）。
2. 完整输出写入 `reports\b97\b97-red-w2.txt`（命令、退出码、失败计数、关键失败行）。
3. **还原** `calendar_month_view.dart`（用备份写回）。
4. 重跑同一命令 ⇒ **必须 PASS**（退出码 0，失败数 0）⇒ 输出写入
   `reports\b97\b97-green-w2.txt`。

### 3.3 还原自证（收尾，**必做**）

把 4 个文件的**还原后 sha256** 与 §3.0 的基线逐个比对，写入
`reports\b97\b97-restore-verify.txt`：

```
FILE=<相对路径> BASE_SHA16=<16位> RESTORE_SHA16=<16位> MATCH=1
```

**4 个必须全是 `MATCH=1`**；任何一个 `MATCH=0` ⇒ 本棒失败（在报告里如实写明，
不要掩盖）。

---

## 4. 交付与验收

| # | 交付物 | 判据 |
|---|---|---|
| 1 | `reports\b97\b97-red-w1.txt` | 含**至少 1 条**失败用例名与期望/实际；退出码非 0 |
| 2 | `reports\b97\b97-green-w1.txt` | 退出码 0；失败数 0；用例总数与红样本一致 |
| 3 | `reports\b97\b97-red-w2.txt` | 同 1 |
| 4 | `reports\b97\b97-green-w2.txt` | 同 2 |
| 5 | `reports\b97\b97-restore-verify.txt` | 4 行全部 `MATCH=1` |
| 6 | 工作树 | 与派工前**逐字一致**（控制器会用 `git status --short -uall` + 文件 sha256 复核） |

**红线**：① 红样本必须是**真实判红**（不是改断言、不是跳过用例）；
② 绿样本必须在**还原之后**跑；③ 还原不彻底 = 本棒失败。

---

## 5. 回报格式（worker → 控制器）

1. 一句话结论：红/绿样本是否全部拿到、还原是否彻底。
2. 4 份日志 + 1 份还原验证的**绝对路径** + 每份的关键行摘要
   （红：哪条用例红了；绿：失败数）。
3. §1.3 的禁止项自检（逐条说明「未触碰」）。
4. 过程里遇到的工具坑（原样记录，不许省略）。
