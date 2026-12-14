# B81-W2F 派工书 · WebDAV 自造夹具服务端（fixture）

> **合同性质**：本文件是本棒**唯一实现契约**。与 `docs\b81-webdav-plan.md` §6.3、§7 冲突时以本文件为准。
> **上位真源（必读）**：
> 1. `F:\soft\00selfmade\fluxlog\AGENTS.md` §2 **R1 / R2 / R4 / R5**（写集纪律 / 门禁硬判据 / 不删文件 / 证据纪律）
> 2. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-plan.md` §4.3（目录布局）、§4.11（失败模式与错误码）、§6.2（门禁 J1–J8）、§6.3（破坏性验收用自造夹具）
> 3. `F:\soft\00selfmade\fluxlog\docs\b81-webdav-decisions.md` §2（Q3：自动化门禁只打自造夹具）、§3 写集表
> 4. 用户既有偏好：**破坏性验收的靶子必须是自己造的夹具**（不依赖公网服务器）

---

## 0. 合同信息

| 项 | 值 |
|---|---|
| 批次 | **B81 · WebDAV**，W2 的**前置件**（W2F） |
| 写集（唯一拥有者） | `packages\core_sync\test\support\webdav_fixture_server.dart`（新建）；`packages\core_sync\test\b81_webdav_fixture_test.dart`（新建） |
| 下游 | **B81-W2**（传输实现，**必须复用本夹具**）、**B81-W7**（G9 门禁 J1/J7） |
| 依赖 | **无**（不依赖 W1 的 schema，不依赖任何 `package:` 依赖） |

## 1. 目标

在项目内造一个**最小 WebDAV 服务端夹具**：能真实处理 `PROPFIND / MKCOL / PUT / GET / DELETE / MOVE / HEAD / OPTIONS`，能开关 **Basic 认证**，能按需**注入故障状态码**（401 / 403 / 404 / 507），并能把**服务端真实落盘字节**暴露给测试断言（用于「密文自证」判据）。

> **为什么现在做**：B81-W2（传输实现）与 B81-W7（G9 门禁）都要求「对自造夹具跑」，夹具必须**先于**它们存在。本棒与 W1（schema）写集不重叠 ⇒ 可并行。

## 2. 硬性技术约束

1. **只用 `dart:io` + `dart:convert`（外加 `dart:typed_data`）** —— **禁止** `import 'package:core_sync/...'` 或任何其它 `package:` 导入。
   > 原因：`tools\gates\g9webdav\*.dart` 是**独立 dart 脚本**，要用相对路径 import 本夹具；一旦夹具引入 `package:` 导入，独立脚本就加载不了。参照既有先例：`packages\core_db\test\support\schema_source.dart` 同为无 `package:` 依赖的 support 库。
2. **不新增任何依赖**（`packages\core_sync\pubspec.yaml` 不动）。
3. 监听 `InternetAddress.loopbackIPv4`，**端口 0 = 自动分配**（测试不得硬编码端口）。
4. 文件内容存**内存**（`Map<String, List<int>>`），不落盘 ⇒ 不产生仓库外文件、不污染工作树。
5. Dart 源：**LF 换行、无 BOM、无 `print(`**（R2）。
6. 目录语义：`/dav/` 为根；子目录以 `/` 结尾；不存在 ⇒ 404。
7. **原子改名**：`MOVE` 必须实现为「源路径消失、目标路径出现、字节不变」（对应方案 §4.3 第 3 条：`.part` → `MOVE` 改名）。

## 3. API 契约（W2 与 W7 **按此调用**，不得自行改签名）

```dart
// packages/core_sync/test/support/webdav_fixture_server.dart

/// 认证模式。
enum WebDavAuthMode { none, requireBasic, rejectAll }

/// 故障注入。
enum WebDavFault { none, notFound, forbidden, insufficientStorage, unauthorized }

class WebDavFixture {
  /// 启动夹具；[port] 传 0 表示由系统分配空闲端口。
  Future<void> start({int port = 0});

  /// 已绑定的端口（start 之后有效）。
  int get port;

  /// 根地址，例如 http://127.0.0.1:53124/dav/
  Uri get rootUri;

  /// 把相对路径拼到根下并做 URL 编码（path 以 '/' 开头则视为相对根）。
  Uri uriFor(String path);

  /// 停止夹具（幂等）。
  Future<void> stop();

  /// 设置认证模式；requireBasic 时必须携带正确的 Basic 凭据。
  void setAuthMode(WebDavAuthMode mode);

  /// 设置注入的故障状态码；非 none 时对**写操作**返回该状态码。
  void setFault(WebDavFault fault);

  /// 设置正确口令（requireBasic 模式下用）。
  void setCredentials({required String user, required String password});

  /// 服务端当前持有的全部文件（路径 → 字节），用于「密文自证」断言。
  Map<String, List<int>> files();

  /// 服务端收到的请求日志（方法 + 路径），用于鉴别性断言。
  List<String> requestLog();

  /// 请求计数。
  int get requestCount;

  /// 读取服务端文件字节；不存在抛 StateError。
  Future<List<int>> read(String path);

  /// 直接写入服务端文件（绕过协议，用于构造坏样本）。
  Future<void> writeRaw(String path, List<int> bytes);

  /// 文件是否存在于服务端。
  Future<bool> exists(String path);

  /// 列目录下的子项名（不含目录自身）。
  Future<List<String>> list(String dirPath);
}
```

### 3.1 各方法的期望语义（测试与下游据此断言）

| 方法 | 期望状态码 | 说明 |
|---|---|---|
| `OPTIONS` | 200 | `DAV` 头写 `1, 2`（声明支持 `PROPFIND` 与 `MOVE`） |
| `PROPFIND` | 207 | Multi-Status XML；`Depth: 0` 只报自身，`Depth: 1` 报子项；目录项必须带 `resourcetype` 集合 |
| `MKCOL` | 201 | 建目录；父目录不存在 ⇒ 409；已存在 ⇒ 405 |
| `PUT` | 201（新建）/ 204（覆盖） | 父目录不存在 ⇒ 409；`Content-Length` 与实际体不符 ⇒ 400 |
| `GET` | 200 | 带 `Content-Length`；不存在 ⇒ 404 |
| `HEAD` | 200 | 同 GET 的头部，不带体 |
| `DELETE` | 204 | 不存在 ⇒ 404 |
| `MOVE` | 201 | 源不存在 ⇒ 404；目标已存在 ⇒ 412；跨目录改名成功 |
| 认证失败 | 401 | 响应头 `WWW-Authenticate: Basic realm="fluxlog-fixture"` |
| 无写权限 | 403 | 故障注入 |
| 空间不足 | 507 | 故障注入 |
| 目录不存在 | 404 | 故障注入或真实不存在 |

### 3.2 故障注入的作用范围（**必须写进实现并在测试里坐实**）

- `setFault(...)` 生效于**写类方法**（`PUT` / `MKCOL` / `MOVE` / `DELETE`）：命中时**先返回注入状态码，且不落任何字节**（这样「坏样本」不会污染服务端内容）。
- `notFound` ⇒ 404；`forbidden` ⇒ 403；`insufficientStorage` ⇒ 507；`unauthorized` ⇒ 401。
- `setAuthMode(requireBasic)` ⇒ **所有**方法（除 `OPTIONS`）都要求 `Authorization: Basic base64(user:password)`；缺失或错误 ⇒ 401。
- `setAuthMode(rejectAll)` ⇒ 一律 401（模拟「服务器只认口令不认账号」等场景）。
- `setAuthMode(none)` ⇒ 不校验。

## 4. 交付要求

### 4.1 `packages\core_sync\test\support\webdav_fixture_server.dart`

- 按 §3 的 API **逐字**实现（类名、方法名、参数名、返回类型一致），可增不可减。
- 文件顶部写职责注释（与 `core_sync` 既有风格一致）。
- 不写 `print(`；诊断信息走 `requestLog()`。

### 4.2 `packages\core_sync\test\b81_webdav_fixture_test.dart`（新建，至少 8 条用例）

每条都要**可鉴别**（好样本 / 坏样本各跑一次），禁止只断言「0 命中」：

1. `PROPFIND Depth:1` 能列出已写入的文件与子目录（好样本）。
2. `PROPFIND` 到不存在目录 ⇒ 404（坏样本）。
3. `PUT` 后 `GET` 字节**逐字节一致**（好样本）；`GET` 不存在路径 ⇒ 404（坏样本）。
4. `MOVE` 后：源路径 404、目标路径字节与移动前**逐字节一致**（对应 `.part` → 改名语义）。
5. `MKCOL` 后目录出现在 `list()` 里；`MKCOL` 已存在目录 ⇒ 405。
6. 认证：`requireBasic` + 缺 `Authorization` ⇒ 401 且带 `WWW-Authenticate`；带**正确**凭据 ⇒ 成功（好样本）vs **错误口令** ⇒ 401（坏样本）。
7. 故障注入：`forbidden` ⇒ 403、`insufficientStorage` ⇒ 507、`notFound` ⇒ 404，且**服务端 `files()` 不变**。
8. `DELETE` 后文件消失；再 `GET` ⇒ 404。
9. `files()` / `requestLog()` 能如实反映服务端状态与请求序列（供下游「密文自证」与「幂等」判据使用）。

## 5. 硬判据（实测并贴逐字输出）

- 在 `packages\core_sync` 目录下：
  `$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' analyze` ⇒ **逐字** `No issues found!`
  `& 'F:\soft\flutter\flutter\bin\dart.bat' test` ⇒ 退出码 0，**既有 core_sync 用例逐条不删不改**（只增不改），报告写清「既有总数 + 本棒新增条数」。
- `git status --porcelain -uall` 的改动**必须全部落在写集内**（只有两个新文件）。

## 6. 不做清单（越界即违规）

- ❌ 不碰 `packages\core_sync\lib\**`（**尤其 `webdav_transport.dart` / `transport_base.dart` 属 W2**）、`packages\core_db\**`、`apps\**`、`tools\**`、`reports\**`。
- ❌ 不新增依赖、不改 `pubspec.yaml`。
- ❌ 不实现真实 WebDAV 客户端（那是 W2）、不写 G9 门禁脚本（那是 W7）。
- ❌ 不做 git 写操作。
- ❌ 不引入 `package:` 导入（见 §2 第 1 条）。

## 7. 报告格式

1. 两个文件的清单与关键实现点（协议方法 → 状态码映射逐条）。
2. `dart analyze` / `dart test` 逐字输出 + 用例计数。
3. §4.2 每条用例的**鉴别性**说明（好样本 / 坏样本各是什么）。
4. 诚实边界：哪些未做、未验证（如有）。
