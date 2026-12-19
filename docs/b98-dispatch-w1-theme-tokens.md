# B98 · W1 派工书：日历视觉令牌（语义底色 + 今日环 + 密度间距）

> 批次 **B98** · 角色 **W1（令牌棒）** · 上游：`docs\b98-plan.md` §4 D1/D6/D7/D8
> **你是 worker 子会话。你只拥有本派工书写集里的路径，一个字节都不许越界。**

---

## 0. 你的任务（一句话）

新增 **3 个语义令牌**（日卡中性底 / 今日底 / 今日环）+ **1 个密度令牌**（星期标题行与网格的间距），让 W2 能用「低对比底色 + 柔化今日环」表达日历视觉，**既有令牌一个值都不许改**。

---

## 1. 写集（唯一允许改动的路径）

| 路径 | 允许做什么 |
|---|---|
| `apps\desktop\lib\src\theme\theme_tokens.dart` | **只新增**令牌字段 + 各 palette 变体赋值 + `copyWith` + `lerp` 同步项 |
| `apps\desktop\lib\src\theme\density_profile.dart` | **只新增** `calendarWeekHeaderGap` 字段（8 / 10 / 12） |
| `apps\desktop\test\b98_theme_tokens_test.dart` | 新建：令牌值与对比度判据 |
| `apps\desktop\test\theme_tokens_test.dart` | **仅当**新增令牌让既有精确计数/断言过期时改断言值（禁改语义、禁放宽阈值） |

**禁止改动（碰了就是越界）**：`apps\desktop\lib\src\widgets\**`、`apps\desktop\lib\src\l10n\**`、`apps\desktop\lib\src\pages\**`、`apps\desktop\lib\src\providers.dart`、任何 `packages\**`、`docs\**`、`AGENTS.md`、任何 `*.ps1`、`reports\**`（W1 的红/绿样本除外，见 §6）。

---

## 2. 动手前必须先读（别凭记忆）

1. `F:\soft\00selfmade\fluxlog\AGENTS.md` —— 尤其 §2（铁律 R1/R2）、§5（本机坑）、§7.1（设计标准真源）。
2. `apps\desktop\lib\src\theme\theme_tokens.dart` —— 看 `ThemeTokens` 的字段声明、`LightPalette` / 各 palette 变体、`copyWith`、`lerp` 的写法，**照着既有令牌的样子写**。
3. `apps\desktop\lib\src\theme\density_profile.dart` —— 看三档密度枚举的写法与注释口径。
4. `apps\desktop\test\theme_tokens_test.dart` 与 `apps\desktop\test\app_theme_test.dart` —— 看既有对比度断言怎么写的。

---

## 3. 新增令牌规格

### 3.1 `ThemeTokens.calendarCellFill` —— 日卡中性底（低对比）

- 每个既有 palette 变体（浅色各变体 + 深色各变体）**各自给一个明确值**。
- 派生规则：**同一色相**，在「中性底」方向比该 palette 自己的 `calendarWash1` **再浅一档**（明度更靠近 `paper`），降低与 `calendarWash1` 的色差。**禁止引入新色相**、禁止用赭石（`accent` / `accentInk` 只承载「缺口 / 警示」语义）。
- 硬判据（必须写成测试断言）：
  - 对 `paper` 的对比度 ∈ **[1.01, 1.12]**（=「对比不强烈」的量化口径；`calendarWash1` 对 paper 是 1.05:1，本令牌要更浅 ⇒ 落在 1.01–1.04 区间最稳）。
  - `ink` / `ink2` / `meta` / `faint` 四类墨色落在它上面 **≥ 4.5:1**（正文级，WCAG AA）。
- 深色档**独立构图**：不要把浅色值机械反转（深色档里「更浅」= 更靠近深色纸底的方向，你按该 palette 自己的 `calendarWash1` 往纸底方向再走一档）。

### 3.2 `ThemeTokens.calendarTodayFill` —— 今日格底

- 同色相，**介于 `calendarCellFill` 与 `calendarWash1` 之间**（比日卡中性底明显一档、比闭合 wash 弱一档）。
- 硬判据：与 `calendarCellFill` **可辨**（两者对 `paper` 的对比度差 ≥ 0.03 量级）；`ink` 落在它上面仍 ≥ 4.5:1。

### 3.3 `ThemeTokens.calendarTodayRing` —— 今日环线 / 「今」badge 底色

- 取该 palette 的 `ink2` **同色相柔化一档**（**不得直接用 `ink`**，纯墨实线框正是用户点名「很难看」的那一处）。
- 硬判据：对 `calendarTodayFill` 的对比度 **≥ 3:1**（非文本 UI 组件，WCAG 1.4.11）；对 `calendarCellFill` 同样 ≥ 3:1（环的外侧贴着邻格底色）。
- 深色档同样独立取值。

### 3.4 `DensityProfile.calendarWeekHeaderGap` —— 星期标题行↔网格间距

- 三档：**紧凑 8 / 舒适 10 / 宽松 12**。
- 注释写清用途与来源（B98：用户指出星期标题行与日卡过近）。

---

## 4. 铁律（违反即回滚）

- **只增不改**：既有令牌（`ink` / `ink2` / `meta` / `faint` / `paper` / `calendarWash1..4` / 各 palette 既有色）**一个值都不许动**。对比度判据过期只允许**改断言值**，不许放宽阈值。
- **不许在 widget 里写死 hex / 像素**：新值只能出现在 `theme_tokens.dart` / `density_profile.dart`。
- **不许引入新色相**：只在各 palette 既有色相里派生。
- **不许新增第三方依赖**。
- **不许 commit / push / tag**（R3 未授权）。
- **Dart 源规范**：LF、无 BOM、无 `print(`。
- **零 RenderFlex / 零越界**：本棒不碰界面，但既有测试不许因此变红。

---

## 5. 自验（交付前必须全绿）

```powershell
$ErrorActionPreference = 'Stop'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
Set-Location 'F:\soft\00selfmade\fluxlog\apps\desktop'
# 跑测试前先把测试缓存改名挪走（否则 OS Error 183 永久挂死，AGENTS §2 R2）
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
& 'F:\soft\flutter\flutter\bin\flutter.bat' test test\b98_theme_tokens_test.dart --reporter compact
```

- `analyze` 必须**逐字** `No issues found!`。
- 新测试全绿；既有 `theme_tokens_test.dart` / `app_theme_test.dart` 仍全绿（改了断言值要在回报里逐条列出改了什么、为什么）。
- 回报里给出**实测对比度表**：每个 palette × {`calendarCellFill` vs paper、`calendarTodayFill` vs paper、今天环 vs 今日底、四类墨色 on `calendarCellFill`} 的数值。

---

## 6. 鉴别力自证（R5，必须做）

- **红样本**：把 `calendarCellFill` 临时改成 `calendarWash4`（或把 `calendarTodayRing` 临时改成 `ink`），跑新测试 ⇒ **必须红**。
- **绿样本**：还原后重跑 ⇒ 必须全绿。
- **还原校验**：用 `Copy-Item -Force` 做字节级回写还原（不要整文件重写，避免 BOM / CRLF 风险），并记录还原前后 4 个文件的 sha256（`Get-FileHash` 前 16 位）。
- 日志落盘（ASCII，CRLF，无 BOM）：
  - `reports\b98\b98-red-w1.txt`
  - `reports\b98\b98-green-w1.txt`
  - `reports\b98\b98-restore-verify.txt`
- **测试文件全程不许改**（只改实现）⇒ 才是真红。

---

## 7. 回报格式（简短，别贴长输出）

1. 新令牌清单：名称 + 每个 palette 的 hex + 密度令牌三档值。
2. 实测对比度表（浅色各变体 + 深色各变体）。
3. `analyze` 逐字输出 + 新测试用例数 + 既有用例数。
4. 红/绿/还原三份日志的**绝对路径**与 sha16。
5. 改过的既有断言逐条列出（原值 → 新值 + 理由）。
6. 越界自检：声明「除写集外零改动」。
