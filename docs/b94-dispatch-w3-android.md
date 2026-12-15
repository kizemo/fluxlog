# B94-W3 派工书：安卓通讯录纪念日读取通道（Kotlin + Manifest）

> 批次：**B94**（用户 2026-12-15 当轮亲列 2 条：授权发版 + 日历节日/通讯录纪念日/节日设置页）
> 模型（R8）：`custom_provider:provider-aa5659/deepseek-v4.1-flash-1017`；effort（R8）：`max`
> worker task id：见控制器登记（回报里也要写一遍）
> 控制器写集：`docs/`、`reports/`、`AGENTS.md`、根 `README.md`。**`apps/**` 与 `packages/**` 只能由 worker 改（R1）**。
> 本派工书是**唯一实现契约**（R8）。本棒与 W1（packages）**并行**，写集互不重叠。

---

## 0. 一句话目标

在安卓端新增一个原生通道，把**系统通讯录里的生日 / 纪念日**读出来（运行时申请 `READ_CONTACTS` 权限），
以结构化列表交给上层 Dart（W2 负责落库与 UI），**上层不碰 ContentProvider**。

---

## 1. 硬约束（违反即判红）

| # | 约束 |
|---|---|
| C1 | **写集纪律**：只能改 §4 写集表里的文件；写集外零改动。回报里贴 `git -C 'F:\soft\00selfmade\fluxlog' status --porcelain=v1 -uall` 全文。 |
| C2 | 不改 `AGENTS.md`、`docs/**`、`reports/**`；不写 `.ps1`；**不改任何 `pubspec.yaml`**；不新增依赖（含 Gradle 依赖）。 |
| C3 | **不删任何文件**；不 commit / push / tag / 发版 / 出包 / 上站。 |
| C4 | **不得改动 Dart 代码**（`apps\desktop\lib\**`、`apps\desktop\test\**` 归 W2）。你只碰 `apps\desktop\android\**`。 |
| C5 | **不得破坏既有通道**：`com.fluxlog.app/notify`（init/schedule/cancel）、`com.fluxlog.app/deeplink`、`fluxlog/app_update`、`fluxlog/window` 的行为必须逐字不变。 |
| C6 | **不得改动 `apps\desktop\android\app\build.gradle.kts` 的 `applicationId` / minSdk / targetSdk / 签名配置**；`applicationId` 必须是 `com.fluxlog.app`。 |
| C7 | 镜像**必须在进程内设置**：`$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`。 |
| C8 | 构建 / 测试的 **stdout 与 stderr 都要落盘**（坑 224）。 |
| C9 | 一律**绝对路径、不 `Set-Location`**；目标路径必须落在 `F:\soft\00selfmade\fluxlog` 内（R7）。 |

---

## 2. 现状（控制器 2026-12-15 已核对，行号以实际代码为准）

- 安卓源码目录：`apps\desktop\android\app\src\main\kotlin\com\fluxlog\app\`
  - `MainActivity.kt`（**Kotlin**，约 268 行）—— 现有 `MethodChannel` 的注册处。
  - `ReminderReceiver.kt`、`FluxLogNotifications.kt` —— 既有通知实现，**你不用动**。
- 既有通道名：`com.fluxlog.app/notify`、`com.fluxlog.app/deeplink`、`fluxlog/app_update`（+ Windows 侧 `fluxlog/window`）。
  **当前没有 EventChannel**。
- `apps\desktop\android\app\src\main\AndroidManifest.xml` 现有权限：
  `POST_NOTIFICATIONS` / `INTERNET` / `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM` / `CHANGE_WIFI_MULTICAST_STATE` / `ACCESS_WIFI_STATE` / `REQUEST_INSTALL_PACKAGES`。
  **没有 `READ_CONTACTS`**。
- `applicationId=com.fluxlog.app`；minSdk 24 / targetSdk 36；Java 17 + core library desugaring；release 用 debug 签名；**无 productFlavors**。
- Dart 侧已有的移动通知通道契约（**你不用改**）：`com.fluxlog.app/notify` 的 `schedule` 载荷是
  `{id: String, atMs: int, title: String, body: String}`、`cancel` 是 `{id: String}`；PC 气泡 `com.fluxlog.app/pc_notify` 是 `{title, body}`。
  ⇒ **联系人纪念日提醒两侧载荷都够用，你的通道不需要和通知通道打交道。**

---

## 3. 行为契约（唯一实现契约）

### A1. 通道与方法

- 通道名：**`com.fluxlog.app/contacts`**（常量，与 `MainActivity.kt` 里的常量逐字一致）。
- 方法名：**`readEvents`**。
- 入参：**无**。
- 返回：`List<Map<String, Object?>>`（每条一个 Map）。

每条 Map 的键**逐字固定**：

| 键 | 类型 | 说明 |
|---|---|---|
| `contactKey` | String | 稳定键：`"<LOOKUP_KEY>/<CONTACT_ID>"`；`LOOKUP_KEY` 为 null 时用 `"id/<CONTACT_ID>"` |
| `contactName` | String | 联系人显示名；取不到时用空串 |
| `eventType` | String | `"birthday"` 或 `"anniversary"` |
| `month` | Int | 1..12 |
| `day` | Int | 1..31 |
| `year` | Int 或缺失 | 有年份时给 Int；**没有年份时该键不出现或给 null**（每年重复） |

### A2. 数据来源

- `ContactsContract.CommonDataKinds.Event`：
  - `TYPE` 取 `TYPE_BIRTHDAY`（=3）→ `eventType = "birthday"`；
  - `TYPE` 取 `TYPE_ANNIVERSARY`（=4）→ `eventType = "anniversary"`。
- 其它 `TYPE`（自定义 1/2 等）**一律忽略**。
- 列：`CONTACT_ID`、`START_DATE`、`TYPE`。
- 联系人显示名：按 `CONTACT_ID` 到 `ContactsContract.Contacts` 取 `DISPLAY_NAME_PRIMARY`（取不到就给空串，**不要因此丢掉这条纪念日**）。

### A3. `START_DATE` 解析规则

按顺序尝试，**解析不出「月 + 日」的一律跳过该条**（不报错、不返回半截数据）：

| 形态 | 例子 | 结果 |
|---|---|---|
| `yyyy-MM-dd` | `1990-05-01` | month=5, day=1, year=1990 |
| `--MM-dd` | `--05-01` | month=5, day=1，**无年份** |
| `MM-dd` | `05-01` | month=5, day=1，**无年份** |
| `yyyy-MM` | `1990-05` | **跳过**（没有日，放不进日历） |
| 其它 / 非法 | `--5-1`、`abc`、空 | **跳过** |

- 月、日要**校验范围**：月 1..12、日 1..31；越界跳过。
- 2 月 29 日允许出现（year 为 null 时按「每年 2/29」处理，W2 会在非闰年跳过）。

### A4. 权限

- `AndroidManifest.xml` 的 `<manifest>` 里新增：
  `<uses-permission android:name="android.permission.READ_CONTACTS" />`
- **运行时权限**：调用 `readEvents` 时检查 `READ_CONTACTS` 是否已授权：
  - 已授权 ⇒ 直接查，返回列表。
  - 未授权 ⇒ 发起运行时权限请求；用户同意后**自动继续这次读取**并返回结果；
    用户拒绝 ⇒ `result.error("permission_denied", "<说明>", null)`。
- `FlutterActivity` **不是** `ComponentActivity`，**不能**用 Activity Result API；
  必须用经典 `requestPermissions(code, ...)` + 覆写 `onRequestPermissionsResult`。
  **若 `MainActivity.kt` 已经覆写过 `onRequestPermissionsResult` ⇒ 在原实现里合并，不要覆盖。**
- 权限请求码用一个**专用常量**（如 `4041`），不要和既有请求码冲突。

### A5. 线程与健壮性

- ContentResolver 查询**必须**在后台线程做（不许在主线程查库）；结果回主线程后再 `result.success(...)` / `result.error(...)`。
- 查询异常（SecurityException / 其它 Throwable）⇒ `result.error("read_failed", "<说明>", null)`，**不许崩 app**。
- 返回列表可以为空（通讯录里没有生日）⇒ `result.success(emptyList())`，**不是错误**。
- 同一联系人有多条同类型事件（如多个生日）⇒ **按 `CONTACT_ID + TYPE` 去重，保留第一条**（避免导入出重复行）。

### A6. 其它

- 通道注册放在 `configureFlutterEngine` 里，与既有通道一致。
- Kotlin 代码风格照抄既有 `MainActivity.kt`（命名、缩进、注释风格）。
- 不新增任何 Gradle 依赖；只用 Android SDK 自带的 `ContactsContract`。

---

## 4. 写集（唯一允许改动的文件）

| # | 文件 | 动作 |
|---|---|---|
| 1 | `apps\desktop\android\app\src\main\kotlin\com\fluxlog\app\MainActivity.kt` | 改（新增通道 + 权限 + 查询 + 解析） |
| 2 | `apps\desktop\android\app\src\main\AndroidManifest.xml` | 改（`READ_CONTACTS` 权限） |

**写集外一律零改动**：不得改 `apps\desktop\lib\**`、`apps\desktop\test\**`、`packages/**`、`apps\desktop\pubspec.yaml`、
`apps\desktop\android\app\build.gradle.kts`、`docs/**`、`AGENTS.md`、`reports/**`。

> 若你判断 `build.gradle.kts` 必须改（例如加权限相关配置），**停下回报控制器**，不要自行改。

---

## 5. 验收判据（必须逐条给证据）

### 5.1 编译验证

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' build apk --debug --target-platform android-arm64
```

- 必须**编译成功**（退出码 0），stdout+stderr 落盘到 `reports\b94\w3-apk-build.txt`（该目录不存在就建）。
- **构建必须串行**：跑之前确认没有别的 flutter / dart 构建进程在跑（坑 256：`flutter build` 与 `flutter test` 并发会被原生 dll 文件锁打死）。
  若发现有其它构建在跑，**等它结束**再跑，不要并发。
- 不要跑 release 构建（控制器在发版阶段统一跑）。

### 5.2 代码自检（逐条在回报里回答）

1. 通道名、方法名、返回 Map 的 6 个键名**逐字**与 §3 一致？
2. 权限码申请路径：已授权 / 未授权-同意 / 未授权-拒绝 三条分支分别走哪段代码？
3. `START_DATE` 四种形态各自的处理分支？非法形态是跳过还是抛错？
4. 查询在后台线程？异常路径是否都收敛成 `result.error` 而不是崩 app？
5. 既有 3 个安卓通道的注册代码**逐字未变**？（贴 `git diff` 的对应片段）

### 5.3 鉴别力自证（R5）

至少给一条**红样本**：例如把 `START_DATE` 的 `--MM-dd` 分支去掉（或把 `TYPE_ANNIVERSARY` 过滤去掉），
说明「该分支被删后，哪条判据会红、怎么观察」；然后恢复并贴绿样本。
（红样本不必真跑真机，**必须说明判别性依据**；真机取证由控制器在发版阶段统一做。）

---

## 6. 回报格式（worker → 控制器）

1. 改了什么：`MainActivity.kt` 与 `AndroidManifest.xml` 各一段，说明新增代码块的位置与作用。
2. **通道契约最终形态**（逐字）：通道名、方法名、返回 Map 的键名与类型、错误码。
3. `git status --porcelain=v1 -uall` 全文。
4. 编译证据：命令、退出码、stdout/stderr 落盘路径。
5. §5.2 的 5 条自检逐条回答。
6. 鉴别力：红样本说明 + 恢复后绿样本。
7. 未做 / 未验证 / 风险（例如：某厂商 ROM 的通讯录权限行为差异、厂商 ROM 的 `START_DATE` 格式差异）。
