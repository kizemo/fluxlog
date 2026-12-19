# B95 派工书 W3：抬版本到 1.2.24+22

> 批次：B95 · Worker：W3（**依赖 W2 已收工**；写集与 W2 在 `apps\desktop\test\**` 重叠 ⇒ 必须串行）
> 上游真源：`AGENTS.md`（§2 铁律 R1–R9、§5 坑 244–271）、`docs\b95-plan.md`（§2 G4、§4 D8、§5 写集表、§6 验收）
> 冲突优先级：用户当轮决定 > 派工书 > 计划正文 > handoff > README。证据：实测 > 运行时产物 > 源码 > 文档转述。
> **本文件为控制器 2026-12-15 盘面回读后修订版**（初版把 `about.dart` 列为必改项，实际该文件用插值无字面量）。

---

## 0. 口径声明（先读）

- 你是 **B95 的 W3 worker**。仓库根：`F:\soft\00selfmade\fluxlog`（Windows，shell = pwsh）。
- **模型口径（R8 偏离，已被 B94 W5 接受）**：派工方**不覆盖模型**，你继承父会话模型 + `effort=max`；**不要猜任何 provider/model 键**，不要改运行时配置。
- **证据纪律（R5）**：结论落在运行时产物上（测试输出、analyze 输出）。
- **禁止**：不 commit、不 push、不打 tag、不发包、不改 `release\**`（R3；出包是控制器的事）；不删任何文件（R4）；不出项目目录（R7）。

---

## 1. 盘面实测：`1.2.23` 命中点全集（控制器已 grep 核实）

`apps\desktop` 全树（排除 `build\` / `.dart_tool\`）共 **30 处** `1.2.23`，分布如下：

| 文件 | 处数 | 性质 | 处置 |
|---|---|---|---|
| `apps\desktop\pubspec.yaml` | 1 | 功能（`version: 1.2.23+21`） | **必改** |
| `apps\desktop\lib\src\app_version.dart` | 1 | 功能（`kAppVersion`） | **必改**（另加 `kAppBuildNumber`） |
| `apps\desktop\test\task46_font_version_test.dart` | 7 | 断言 + 文档注释 | **必改** |
| `apps\desktop\test\b37_learning_display_test.dart` | 6 | 断言 + group 标题 + 历史注释 | **必改** |
| `apps\desktop\test\b38_learning_alignment_test.dart` | 5 | 断言 + group 标题 + 历史注释 | **必改** |
| `apps\desktop\test\b43_learning_seed_test.dart` | 3 | 断言 + test 标题 | **必改** |
| `apps\desktop\lib\src\services\app_update_service.dart` | 1 | **纯注释示例**（L95） | **必改**（仅注释行） |
| `apps\desktop\test\app_update_service_test.dart` | 6 | **夹具**（已发布 APK URL + 模拟升级场景） | **禁改**（见 §1.3） |

### 1.1 写集（**唯一**允许改动的路径，**恰好 7 个文件**）

| # | 路径 | 改什么 |
|---|---|---|
| 1 | `apps\desktop\pubspec.yaml` | `version: 1.2.23+21` → `version: 1.2.24+22` |
| 2 | `apps\desktop\lib\src\app_version.dart` | `kAppVersion` → `'1.2.24'`；`kAppBuildNumber` → `'22'` |
| 3 | `apps\desktop\lib\src\services\app_update_service.dart` | **仅 L95 注释示例** `1.2.23` → `1.2.24`（行为零变化） |
| 4 | `apps\desktop\test\task46_font_version_test.dart` | 版本字面量同步（含 L11 文档注释、L31 历史注释） |
| 5 | `apps\desktop\test\b37_learning_display_test.dart` | 版本字面量同步（含 L14 文档注释、L632 group 标题、L635 历史注释） |
| 6 | `apps\desktop\test\b38_learning_alignment_test.dart` | 版本字面量同步（含 L583 group 标题、L586 历史注释） |
| 7 | `apps\desktop\test\b43_learning_seed_test.dart` | 版本字面量同步（含 L121 test 标题） |

**禁止**：不得改其它任何文件（尤其 `packages\**`、`apps\desktop\lib\src\widgets\**`、其它 l10n parts）；不得新增文件；不得动 `release\`。

> 若判断必须改写集外的文件 ⇒ **停下来**回报控制器。

### 1.2 显式**不改**：`apps\desktop\lib\src\l10n\parts\about.dart`

初版派工书把它列为必改项，**盘面回读证伪**：关于页版本串由 `'$kAppVersionFull ...'` **插值**生成（zh L218 / en L373），文件内**无任何版本字面量** ⇒ **零改动**。
（附带效果：l10n 目录零改动 ⇒ `test\l10n_base_test.dart` 三处计数 1004/1004/1088 保持不变。）

### 1.3 显式**禁改**：`apps\desktop\test\app_update_service_test.dart`（6 处）

这 6 处是**夹具**，不是应用自报版本：

- L22 `_apkUrl` = 已发布 APK 的真实下载地址 `fluxlog-1.2.23-arm64.apk`（站内现有产物，改了就指错文件）；
- L25 / L128 / L257 / L269 = 模拟升级场景的 manifest 版本（与 `currentVersion: '1.2.22'` 成对比较，改了会改断言语义）；
- L96 `expect(info!.version, '1.2.23')` = 对上面 manifest 夹具的断言，`currentVersion` 由测试显式传入，**与 `kAppVersion` 无关**。

⇒ 改了这些会**静默改断言语义**（B39/B94 踩过的坑）。**一处都不许动。**

---

## 2. 行为要求

1. **只做版本字面量的机械同步**：`1.2.23` → `1.2.24`；构建号 `21` → `22`（`pubspec.yaml` 与 `app_version.dart` 一致 ⇒ `kAppVersionFull` = `1.2.24+22`）。
2. **测试文件只改字面量**：**不得增删任何 `test(` / `expect(` 计数，不得改断言语义与结构（同步字面量时顺手改了断言结构会静默改变用例数）。
3. **历史注释只追加、不删改**：b37 L635 / b38 L586 / task46 L31 的版本沿革注释，**保留 B94 条目**，在末尾追加：
   `；B95 出包前抬版 1.2.24+22（营销号 1.2.23→1.2.24，构建号 21→22）`
   （分号用全角 `；`，与既有链条写法一致。）
4. **group / test 标题**（b37 L632 `版本 1.2.23+21`、b38 L583 `版本抬到 1.2.23+21`、b43 L121 `版本号已升到 1.2.23+21`、task46 L11 文档注释）同步到 1.2.24/22/1.2.24+22。
5. 改完 `apps\desktop` 必须 `flutter analyze` **逐字** `No issues found!`，并跑 desktop 全量测试，记录**最终通过用例数**（应与 W2 收工时**相同**——本棒不新增用例；若不同，说明你动了断言结构，**立即自查并回报**）。

---

## 3. 怎么跑（坑 270 / 256）

- 只在 `apps\desktop` 内跑。
- **绝对不要**与别的 `dart test` 并存（坑 270：`sqlite3.dll` 独占 ⇒ 启动期 `PathAccessException OS Error 5`）；**绝对不要**与 `flutter build` 并发（坑 256：原生 dll 文件锁）。
- 顺序：改字面量 → `flutter analyze` → desktop 全量测试。

---

## 4. 交付物

1. 写集 7 个文件改完，源码版本 = **1.2.24+22**。
2. `flutter analyze` 逐字 `No issues found!`；desktop 全量测试通过数记录在案。
3. 报告写盘：**`reports\b95-w3-report.md`**，内容依次为：
   背景一句话 / 改动清单（7 个文件 + 具体行号 + 改前改后字面量）/ **`1.2.23` 命中点改前改后对照（改前 30 处 ⇒ 改后仅剩 `app_update_service_test.dart` 6 处夹具 + 历史注释中作为沿革记录的 `1.2.23` 字样）** / analyze 原始输出末行 / 测试通过数（与 W2 是否一致）/ 未做与遗留 / 你踩到的坑。
4. 回给控制器的**正文只写四行**：状态（DONE / DONE_WITH_CONCERNS / NEEDS_CONTEXT / BLOCKED）+ 改动文件清单 + 一行验证结论（例：`analyze No issues found! / desktop 1912 passed`）+ 疑虑点。**不要在回复里贴长输出或整段代码**。

---

## 5. 控制器验收口径（盘上复核）

- 写集 7 个文件逐字改到位，源码版本 = 1.2.24+22（`pubspec.yaml` + `app_version.dart` 双源一致）；
- `apps\desktop` 全树残留 `1.2.23` 只允许出现在：**① `app_update_service_test.dart` 的 6 处夹具；② 测试文件里作为版本沿革记录的注释字样**。其余一律为 0；
- `about.dart` 与 `app_update_service_test.dart` **零改动**；
- analyze 逐字 `No issues found!`；
- desktop 用例数与 W2 收工时一致；
- 写集之外零改动（`git status --short -uall` 复核）。
