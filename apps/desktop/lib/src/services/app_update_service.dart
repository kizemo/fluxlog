// =============================================================================
// 安卓在线升级 · 版本检测 + APK 下载（B88 W2）
// =============================================================================
// 只做两件事：**问线上有没有新版本** ＋ **把 APK 下到应用缓存目录并校验**。
// 「拉起系统安装界面」不在这里 —— 那是平台通道的活，见
// `lib\src\mobile\mobile_update_sheet.dart`（`appUpdateLaunchInstaller`）。
//
// 为什么用 `dart:io` 的 `HttpClient` 而不是 `http`：B88 明令零新依赖。
// 为什么 sha256 自己写：`crypto` 只是 `core_sync` 的**传递**依赖，直接 import 会
// 触发 `depend_on_referenced_packages`，而加直接依赖同样被零新依赖挡住。
//
// 健壮性口径（派工书 §4.2）：
//   * `checkForUpdate()` **绝不把异常抛给 UI**：网络失败 / 非 200 / JSON 非法 /
//     安卓版本号（见下）拿不到 / 版本号不是数字段 /
//     `platforms['android-arm64']` 缺失 ⇒ 一律返回 `null`
//     （UI 侧静默，或按「已是最新版本」提示）；
//   * `downloadApk()` 失败**必须**可读地抛 [AppUpdateException]：
//     中途断流、字节数不符、sha256 不符都算，且不留下半截文件。
//
// 唯一真源 = 站内清单 `https://www.aiec.fun/fluxlog/version.json`；
// 本批只认 `android-arm64` 单架构（与线上 APK 一致）。
//
// 版本真源（B89）：**安卓版本以平台块 `version` 为准，缺失时回退顶层 `version`
// （兼容旧清单）**。清单顶层的 `version` 是 **Windows 版**的，拿它跟本机安卓
// 版本比 ⇒ Windows 一发版（顶层版本抬高）安卓端就会误判「有新版本」并白下一个
// 同版本 APK（D2）。回退那条路必须在：线上旧清单还没有平台块 `version` 字段，
// 不回退等于把安卓机器的升级通道关掉。
// =============================================================================

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_version.dart';

/// 站内版本清单地址（控制器保证线上就是这个形状）。
const String kAppUpdateManifestUrl = 'https://www.aiec.fun/fluxlog/version.json';

/// 清单里安卓包的平台键。本批只支持单架构。
const String kAppUpdatePlatformKey = 'android-arm64';

/// 下载落点目录名（**应用缓存目录**下，FileProvider 的 `cache-path` 能覆盖）。
const String kAppUpdateCacheDirName = 'fluxlog_updates';

/// 版本号必须是「数字 + 点」（`1.2.22`）；脏数据直接当无更新，不崩。
final RegExp kAppUpdateVersionPattern = RegExp(r'^\d+(\.\d+)*$');

/// sha256 必须是 64 位小写十六进制。
final RegExp kAppUpdateSha256Pattern = RegExp(r'^[0-9a-f]{64}$');

/// 单次 HTTP 的等待上限（清单与建连）。
const Duration kAppUpdateTimeout = Duration(seconds: 20);

/// 取清单正文的通道（测试可注入）。
///
/// 做成注入点的理由与 `mobile_learning_download_service.dart` 一致：
/// `flutter_test` 把**全局** `HttpClient` 换成一律返回 400 的假货
/// （`setupHttpOverrides`），真用例必须自己给字节。
typedef AppUpdateFetchText = Future<String> Function(Uri uri);

/// 取 APK 字节的通道（测试可注入；`onProgress` 可为 null）。
typedef AppUpdateFetchBytes = Future<List<int>> Function(
  Uri uri,
  void Function(int received, int total)? onProgress,
);

/// 升级链路里的可读失败（下载 / 校验）。
///
/// 只给**排查**用，界面文案由 UI 层自己给（`updateDownloadFailed`）。
class AppUpdateException implements Exception {
  /// 创建一次失败。
  const AppUpdateException(this.reason);

  /// 失败原因。
  final String reason;

  @override
  String toString() => 'AppUpdateException: $reason';
}

/// 一次「有更新」的判定结果。
class AppUpdateInfo {
  /// 创建结果。
  const AppUpdateInfo({
    required this.version,
    required this.url,
    this.bytes,
    this.sha256,
    this.notes,
  });

  /// **安卓侧**的新版本号（如 `1.2.25`，已 `trim`）。
  ///
  /// 来源 = 平台块 `platforms['android-arm64'].version`，该字段缺失 / 非法时
  /// 回退清单顶层 `version`（旧清单兼容）。**不是**顶层那个 Windows 版本号。
  final String version;

  /// APK 直链（已通过 scheme / authority 校验）。
  final String url;

  /// 期望字节数（清单没给 ⇒ null，跳过字节校验）。
  final int? bytes;

  /// 期望 sha256（小写；清单没给或格式非法 ⇒ null，跳过哈希校验）。
  final String? sha256;

  /// 版本说明（可空）。
  final String? notes;
}

/// 版本检测 + APK 下载。
class AppUpdateService {
  /// 创建服务；所有外部通道与目录都可注入（单测不碰真网络）。
  AppUpdateService({
    this.fetchText,
    this.fetchBytes,
    this.cacheDir,
    Uri? manifestUri,
    this.currentVersion = kAppVersion,
  }) : _manifestUri = manifestUri ?? Uri.parse(kAppUpdateManifestUrl);

  /// 本机当前版本（默认取常量源 [kAppVersion]，测试可改成任意值）。
  final String currentVersion;

  /// 取清单正文的通道（注入用；`null` ⇒ 走内置 `HttpClient`）。
  final AppUpdateFetchText? fetchText;

  /// 取 APK 字节的通道（注入用；`null` ⇒ 走内置 `HttpClient`）。
  final AppUpdateFetchBytes? fetchBytes;

  /// 下载落点目录（注入用；`null` ⇒ 应用缓存目录下的 [kAppUpdateCacheDirName]）。
  final Directory? cacheDir;

  final Uri _manifestUri;

  /// 查有没有新版本。
  ///
  /// 有任何异常都返回 `null` —— 这是**契约**：UI 不许因为检查更新而弹错误框。
  Future<AppUpdateInfo?> checkForUpdate() async {
    final String raw;
    try {
      raw = await _loadManifestText();
    } on Object {
      return null;
    }
    return parseManifest(raw);
  }

  /// 把清单正文解析成 [AppUpdateInfo]；无更新或数据异常都返回 `null`。
  ///
  /// 单独抽出来是为了让单测既能测网络分支，也能直接喂 JSON 字符串。
  ///
  /// 判定顺序（B89 §3.2）：先要求 `platforms['android-arm64']` 这个块存在
  /// （没有安卓包 ⇒ 静默跳过），再解析「安卓版本」，最后才做版本比较与地址校验。
  AppUpdateInfo? parseManifest(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on Object {
      return null;
    }
    if (decoded is! Map<Object?, Object?>) {
      return null;
    }

    final Object? platformsRaw = decoded['platforms'];
    if (platformsRaw is! Map<Object?, Object?>) {
      return null;
    }
    final Object? androidRaw = platformsRaw[kAppUpdatePlatformKey];
    if (androidRaw is! Map<Object?, Object?>) {
      // 本站没有安卓包 ⇒ 静默跳过（不弹窗、不报错）。
      return null;
    }

    // 安卓版本 = 平台块 `version` 优先，缺失 / 脏数据才回退顶层 `version`。
    // 拿顶层（Windows 版）来比就是 B89 的 D2：Windows 一发版安卓端就假提示。
    final String? androidVersion = _resolveAndroidVersion(decoded, androidRaw);
    if (androidVersion == null) {
      return null;
    }
    if (compareVersions(androidVersion, currentVersion) <= 0) {
      return null;
    }

    final Object? urlRaw = androidRaw['url'];
    if (urlRaw is! String) {
      return null;
    }
    final Uri? uri = Uri.tryParse(urlRaw.trim());
    if (uri == null || !uri.hasAuthority) {
      return null;
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      return null;
    }

    final Object? notesRaw = decoded['notes'];
    final String notes = notesRaw is String ? notesRaw.trim() : '';
    return AppUpdateInfo(
      // 弹层显示的是**安卓**版本，不是顶层的 Windows 版本。
      version: androidVersion,
      url: uri.toString(),
      // 只认平台块自己的 bytes / sha256：清单顶层的 bytes/sha256 是 **Windows
      // exe** 的，拿来校验 APK 必然不符。
      bytes: _positiveInt(androidRaw['bytes']),
      sha256: _normalizedSha256(androidRaw['sha256']),
      notes: notes.isEmpty ? null : notes,
    );
  }

  /// 下载 APK 到应用缓存目录；`info.bytes` / `info.sha256` 有值就校验。
  ///
  /// 失败一律抛 [AppUpdateException]，且**不留半截文件**：
  /// 先写 `<target>.part`，校验通过才 `rename` 成正式名。
  Future<File> downloadApk(
    AppUpdateInfo info, {
    void Function(int received, int total)? onProgress,
  }) async {
    final Directory dir = cacheDir ?? await _resolveCacheDir();
    await dir.create(recursive: true);
    final String version = kAppUpdateVersionPattern.hasMatch(info.version)
        ? info.version
        : 'unknown';
    final File target = File(
      p.join(dir.path, 'fluxlog-update-$version.apk'),
    );
    final File part = File('${target.path}.part');

    try {
      // 下载前先清同版本旧文件（上一次装完没删 / 半截残留）。
      await _deleteQuietly(target);
      await _deleteQuietly(part);

      final List<int> bytes = await _loadBytes(
        Uri.parse(info.url),
        onProgress,
      );
      await part.writeAsBytes(bytes, flush: true);

      final int expectedBytes = info.bytes ?? 0;
      if (expectedBytes > 0) {
        final int actual = await part.length();
        if (actual != expectedBytes) {
          throw AppUpdateException(
            'bytes mismatch: expected $expectedBytes, got $actual',
          );
        }
      }

      final String? expectedSha = info.sha256;
      if (expectedSha != null && expectedSha.isNotEmpty) {
        final String actualSha = await appUpdateSha256OfFile(part);
        if (actualSha != expectedSha) {
          throw AppUpdateException('sha256 mismatch: got $actualSha');
        }
      }

      await part.rename(target.path);
      return target;
    } on AppUpdateException {
      await _deleteQuietly(part);
      rethrow;
    } on Object catch (e) {
      await _deleteQuietly(part);
      throw AppUpdateException('$e');
    }
  }

  Future<String> _loadManifestText() {
    final AppUpdateFetchText? override = fetchText;
    if (override != null) {
      return override(_manifestUri);
    }
    return _httpGetText(_manifestUri);
  }

  Future<List<int>> _loadBytes(
    Uri uri,
    void Function(int received, int total)? onProgress,
  ) {
    final AppUpdateFetchBytes? override = fetchBytes;
    if (override != null) {
      return override(uri, onProgress);
    }
    return _httpGetBytes(uri, onProgress);
  }

  Future<Directory> _resolveCacheDir() async {
    try {
      final Directory base = await getTemporaryDirectory();
      return Directory(p.join(base.path, kAppUpdateCacheDirName));
    } on Object {
      // 桌面 / 单元测试环境没有 path_provider 的平台实现 ⇒ 退回临时目录。
      return Directory(p.join(Directory.systemTemp.path, kAppUpdateCacheDirName));
    }
  }

  /// 清单：GET 全文（超时、非 200 都抛，由 [checkForUpdate] 吞掉）。
  static Future<String> _httpGetText(Uri uri) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest request =
          await client.getUrl(uri).timeout(kAppUpdateTimeout);
      final HttpClientResponse response =
          await request.close().timeout(kAppUpdateTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AppUpdateException('http ${response.statusCode}');
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(kAppUpdateTimeout);
    } finally {
      client.close(force: true);
    }
  }

  /// APK：流式收字节并回报进度（`total <= 0` ⇒ 长度未知）。
  static Future<List<int>> _httpGetBytes(
    Uri uri,
    void Function(int received, int total)? onProgress,
  ) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest request = await client.getUrl(uri);
      final HttpClientResponse response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw AppUpdateException('http ${response.statusCode}');
      }
      final int total = response.contentLength;
      final BytesBuilder builder = BytesBuilder(copy: false);
      int received = 0;
      await for (final List<int> chunk in response) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}

/// 文件的 sha256（小写十六进制），分块读、不整包进内存。
Future<String> appUpdateSha256OfFile(File file) async {
  final _Sha256 hash = _Sha256();
  await for (final List<int> chunk in file.openRead()) {
    hash.add(chunk);
  }
  return hash.digest();
}

/// 字节的 sha256（小写十六进制）。
///
/// 单测用已知向量自证实现正确（`sha256("abc")` 等），否则「哈希校验」本身
/// 就是个不可信的黑盒。
String appUpdateSha256OfBytes(List<int> bytes) {
  final _Sha256 hash = _Sha256();
  hash.add(bytes);
  return hash.digest();
}

// 版本比较**不在这里另写一套**：直接用 `../app_version.dart` 的
// `compareVersions(a, b)`（派工书 §4.2）。那份口径是「去 `v`/`V` 前缀、
// 去 `+` 构建号、按点分段数值比较、缺段补 0、非数字段当 0 不抛异常」，
// 与关于页/设置页显示同源；本地再写一份就会漂移。
// 脏数据的第一道闸不靠它，靠上面 `kAppUpdateVersionPattern` 的纯数字段校验。

/// 解析「安卓侧的版本号」：平台块 `version` **优先**，缺失 / 脏数据才回退顶层
/// `version`（B89 §3.1）。
///
/// 两条都必须先过 [kAppUpdateVersionPattern]：平台块里 `version` 是脏数据时
/// **按缺失处理**（回退顶层），不能整个判 `null` —— 那会让「平台块写错一个字段」
/// 把升级通道一并关掉。两者都不合法才返回 `null`。
String? _resolveAndroidVersion(
  Map<Object?, Object?> decoded,
  Map<Object?, Object?> androidRaw,
) {
  final String? platformVersion = _cleanVersion(androidRaw['version']);
  if (platformVersion != null) {
    return platformVersion;
  }
  return _cleanVersion(decoded['version']);
}

/// 取一个「合法数字段版本号」；类型不对或格式不对一律 `null`。
String? _cleanVersion(Object? raw) {
  if (raw is! String) {
    return null;
  }
  final String value = raw.trim();
  return kAppUpdateVersionPattern.hasMatch(value) ? value : null;
}

int? _positiveInt(Object? raw) {
  if (raw is int) {
    return raw > 0 ? raw : null;
  }
  if (raw is String) {
    final int? parsed = int.tryParse(raw.trim());
    return parsed != null && parsed > 0 ? parsed : null;
  }
  return null;
}

String? _normalizedSha256(Object? raw) {
  if (raw is! String) {
    return null;
  }
  final String value = raw.trim().toLowerCase();
  return kAppUpdateSha256Pattern.hasMatch(value) ? value : null;
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) {
      await file.delete();
    }
  } on Object {
    // 清理失败不掩盖真正的失败原因。
  }
}

// =============================================================================
// SHA-256（FIPS 180-4）纯 Dart 实现
// =============================================================================
// 只实现「增量喂字节 + 取摘要」两个口子；不追求速度，追求可被单测逐字节核对。
// 注意：`~x` 在 Dart 里是任意精度取反，必须再 `& 0xFFFFFFFF` 才等于 32 位取反。
// =============================================================================

class _Sha256 {
  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  final List<int> _h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];

  final List<int> _buffer = <int>[];
  int _length = 0;

  void add(List<int> bytes) {
    _length += bytes.length;
    _buffer.addAll(bytes);
    int offset = 0;
    while (_buffer.length - offset >= 64) {
      _compress(_buffer, offset);
      offset += 64;
    }
    if (offset > 0) {
      _buffer.removeRange(0, offset);
    }
  }

  String digest() {
    final List<int> tail = <int>[..._buffer];
    final int bitLength = _length * 8;
    tail.add(0x80);
    while (tail.length % 64 != 56) {
      tail.add(0);
    }
    for (int i = 7; i >= 0; i--) {
      tail.add((bitLength >> (i * 8)) & 0xFF);
    }
    for (int offset = 0; offset < tail.length; offset += 64) {
      _compress(tail, offset);
    }
    final StringBuffer out = StringBuffer();
    for (final int word in _h) {
      out.write(word.toRadixString(16).padLeft(8, '0'));
    }
    return out.toString();
  }

  void _compress(List<int> data, int offset) {
    final List<int> w = List<int>.filled(64, 0);
    for (int i = 0; i < 16; i++) {
      final int base = offset + i * 4;
      w[i] = (data[base] << 24) |
          (data[base + 1] << 16) |
          (data[base + 2] << 8) |
          data[base + 3];
    }
    for (int i = 16; i < 64; i++) {
      final int x = w[i - 15];
      final int y = w[i - 2];
      final int s0 = _rotr(x, 7) ^ _rotr(x, 18) ^ (x >> 3);
      final int s1 = _rotr(y, 17) ^ _rotr(y, 19) ^ (y >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    // s = [a, b, c, d, e, f, g, h]
    final List<int> s = <int>[
      _h[0], _h[1], _h[2], _h[3],
      _h[4], _h[5], _h[6], _h[7],
    ];
    for (int i = 0; i < 64; i++) {
      final int s1 = _rotr(s[4], 6) ^ _rotr(s[4], 11) ^ _rotr(s[4], 25);
      final int ch = (s[4] & s[5]) ^ ((s[4] ^ 0xFFFFFFFF) & s[6]);
      final int t1 = (s[7] + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
      final int s0 = _rotr(s[0], 2) ^ _rotr(s[0], 13) ^ _rotr(s[0], 22);
      final int maj = (s[0] & s[1]) ^ (s[0] & s[2]) ^ (s[1] & s[2]);
      final int t2 = (s0 + maj) & 0xFFFFFFFF;
      s[7] = s[6];
      s[6] = s[5];
      s[5] = s[4];
      s[4] = (s[3] + t1) & 0xFFFFFFFF;
      s[3] = s[2];
      s[2] = s[1];
      s[1] = s[0];
      s[0] = (t1 + t2) & 0xFFFFFFFF;
    }
    for (int i = 0; i < 8; i++) {
      _h[i] = (_h[i] + s[i]) & 0xFFFFFFFF;
    }
  }

  static int _rotr(int x, int n) =>
      ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF;
}
