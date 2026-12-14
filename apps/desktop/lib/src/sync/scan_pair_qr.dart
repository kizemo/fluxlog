// B82-Q：手机扫码配对 —— fluxlog://pair 深链的构造、解析与局域网地址筛选。
//
// 安全边界（务必读）：
//   * 深链里带的是**明文会话密钥**（key=base64(32 字节)）。本文件只做字符串
//     组装与解析，绝不写日志、绝不落盘、绝不进异常信息。
//   * 二维码只在桌面屏幕渲染；被拍照/截图即等同于把配对权限交给对方，
//     所以有效期压到 10 分钟（kScanPairTtl）。
//
// 字段顺序是协议的一部分，不得调整：
//   fluxlog://pair?v=1&host=..&port=..&mc=..&did=..&name=..&salt=..&key=..&exp=..

import 'dart:convert';
import 'dart:io';

/// 深链 scheme，与 AndroidManifest 的 `<data android:scheme="fluxlog">` 一一对应。
const String kScanPairScheme = 'fluxlog';

/// 深链 host，与 `<data android:host="pair">` 一一对应。
const String kScanPairHost = 'pair';

/// 协议版本。解析时只接受这一版，其余一律判为非法。
const int kScanPairVersion = 1;

/// 二维码有效期。过期的码不再能被导入，逼迫用户重新出码。
const Duration kScanPairTtl = Duration(minutes: 10);

/// 会话密钥长度（字节）。A 段 `sessionKeyFromPeer` 同样要求 32 字节。
const int kScanPairKeyLength = 32;

/// 虚拟网卡名里出现这些片段即视为「不是局域网可达地址」。
///
/// 全部小写，比对前统一转小写。本机 `vEthernet (Default Switch)` 对应的
/// `172.28.192.1/20` 必须被排除，否则出码会指向一个手机根本连不上的地址。
const List<String> kVirtualInterfaceMarkers = <String>[
  'vethernet',
  'hyper-v',
  'virtual',
  'vmware',
  'loopback',
];

/// 解析成功的深链内容。字段与二维码 query 参数一一对应。
class ScanPairPayload {
  const ScanPairPayload({
    required this.version,
    required this.host,
    required this.port,
    required this.machineCode,
    required this.deviceId,
    required this.displayName,
    required this.saltBase64,
    required this.sessionKeyBase64,
    required this.expiresAt,
  });

  final int version;

  /// 桌面端局域网地址（IPv4 字面量）。
  final String host;

  /// 桌面端实际绑定的端口。
  final int port;

  /// 桌面端机器码（归一化后的 12 位字符串）。
  final String machineCode;

  /// 桌面端 deviceId（UUID）。
  final String deviceId;

  /// 桌面端显示名。
  final String displayName;

  /// 会话密钥的盐（base64）。
  final String saltBase64;

  /// 会话密钥（base64，解码后 32 字节）。**敏感**。
  final String sessionKeyBase64;

  /// 二维码过期时刻。
  final DateTime expiresAt;

  /// 刻意不包含 `${sessionKeyBase64}`：任何日志/异常捕获到 toString 都不应泄密。
  @override
  String toString() {
    return 'ScanPairPayload(v=$version, host=$host, port=$port, '
        'mc=$machineCode, did=$deviceId, name=$displayName, '
        'exp=${expiresAt.toIso8601String()})';
  }
}

/// 构造二维码内容。`now` 仅供测试注入，生产调用不要传。
String buildScanPairUri({
  required String host,
  required int port,
  required String machineCode,
  required String deviceId,
  required String displayName,
  required String saltBase64,
  required String sessionKeyBase64,
  DateTime? now,
}) {
  final DateTime issuedAt = now ?? DateTime.now();
  final DateTime expiresAt = issuedAt.add(kScanPairTtl);
  // 手工拼接而不是用 Uri(queryParameters:)：需要锁定参数顺序（协议的一部分），
  // 且 base64 的 `+ / =` 必须逐字符百分号编码，否则 `+` 会被读成空格。
  final StringBuffer buffer = StringBuffer()
    ..write(kScanPairScheme)
    ..write('://')
    ..write(kScanPairHost)
    ..write('?v=')
    ..write(kScanPairVersion)
    ..write('&host=')
    ..write(Uri.encodeComponent(host))
    ..write('&port=')
    ..write(port)
    ..write('&mc=')
    ..write(Uri.encodeComponent(machineCode))
    ..write('&did=')
    ..write(Uri.encodeComponent(deviceId))
    ..write('&name=')
    ..write(Uri.encodeComponent(displayName))
    ..write('&salt=')
    ..write(Uri.encodeComponent(saltBase64))
    ..write('&key=')
    ..write(Uri.encodeComponent(sessionKeyBase64))
    ..write('&exp=')
    ..write(expiresAt.millisecondsSinceEpoch);
  return buffer.toString();
}

/// 解析深链。任何不合规输入都返回 null，**不抛异常**——扫码入口拿到的可能是
/// 任意字符串（用户手输、别的 App 传来的 URL），抛异常会让 UI 崩。
///
/// `now` 仅供测试注入。
ScanPairPayload? parseScanPairUri(String raw, {DateTime? now}) {
  final DateTime current = now ?? DateTime.now();
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final Uri uri;
  try {
    uri = Uri.parse(trimmed);
  } on FormatException {
    return null;
  }

  if (uri.scheme != kScanPairScheme) return null;
  if (uri.host != kScanPairHost) return null;

  final Map<String, String> params = uri.queryParameters;

  if (params['v'] != '$kScanPairVersion') return null;

  final String host = (params['host'] ?? '').trim();
  if (host.isEmpty) return null;

  final int? port = int.tryParse((params['port'] ?? '').trim());
  if (port == null || port < 1 || port > 65535) return null;

  final String machineCode = (params['mc'] ?? '').trim();
  if (machineCode.isEmpty) return null;

  final String deviceId = (params['did'] ?? '').trim();
  if (deviceId.isEmpty) return null;

  final String saltBase64 = (params['salt'] ?? '').trim();
  if (saltBase64.isEmpty) return null;

  final String sessionKeyBase64 = (params['key'] ?? '').trim();
  if (sessionKeyBase64.isEmpty) return null;
  final List<int>? keyBytes = _decodeBase64(sessionKeyBase64);
  if (keyBytes == null || keyBytes.length != kScanPairKeyLength) return null;

  final int? expiresAtMs = int.tryParse((params['exp'] ?? '').trim());
  if (expiresAtMs == null) return null;
  final DateTime expiresAt = DateTime.fromMillisecondsSinceEpoch(expiresAtMs);
  if (!expiresAt.isAfter(current)) return null;

  // 显示名允许为空（老版本/手输可能缺），空则回落到机器码，避免对端列表出现空行。
  final String rawName = (params['name'] ?? '').trim();
  final String displayName = rawName.isEmpty ? machineCode : rawName;

  return ScanPairPayload(
    version: kScanPairVersion,
    host: host,
    port: port,
    machineCode: machineCode,
    deviceId: deviceId,
    displayName: displayName,
    saltBase64: saltBase64,
    sessionKeyBase64: sessionKeyBase64,
    expiresAt: expiresAt,
  );
}

List<int>? _decodeBase64(String value) {
  try {
    return base64Decode(value);
  } on FormatException {
    return null;
  }
}

/// 一块网卡上的一个 IPv4 地址。
class LanCandidate {
  const LanCandidate({required this.interfaceName, required this.address});

  /// 网卡名，如 `WLAN`、`以太网`、`vEthernet (Default Switch)`。
  final String interfaceName;

  /// IPv4 字面量，如 `192.168.1.7`。
  final String address;

  @override
  String toString() => 'LanCandidate($interfaceName -> $address)';
}

/// 判定一个候选地址是否值得写进二维码。
///
/// 规则以**网卡名**为主：虚拟机/容器网桥（Hyper-V、VMware、VirtualBox）
/// 和小回环虽然能枚举出来，但手机连不上，出码等于骗用户。
bool isUsableLanAddress(LanCandidate candidate) {
  final String address = candidate.address.trim();
  if (address.isEmpty) return false;
  if (address.startsWith('127.')) return false;
  // IPv4 link-local（APIPA）：网线没插/没拿到 DHCP 时会出现，不可路由。
  if (address.startsWith('169.254.')) return false;
  // 通配地址不会出现在 NetworkInterface.list 里，但防御性排除。
  if (address == '0.0.0.0') return false;

  final String name = candidate.interfaceName.toLowerCase();
  for (final String marker in kVirtualInterfaceMarkers) {
    if (name.contains(marker)) return false;
  }
  return true;
}

/// 过滤 + 去重，保持网卡枚举顺序（调用方取第一个作为默认值）。
List<String> selectLanCandidates(Iterable<LanCandidate> candidates) {
  final List<String> result = <String>[];
  for (final LanCandidate candidate in candidates) {
    if (!isUsableLanAddress(candidate)) continue;
    final String address = candidate.address.trim();
    if (result.contains(address)) continue;
    result.add(address);
  }
  return result;
}

/// 真实枚举本机网卡。**只在用户按下「生成二维码」时调用**——
/// 这是真实 I/O，放进 build/initState 会让 widget 测试的假异步区挂死。
///
/// 调用方需自行捕获 `SocketException` 等，给用户「未找到局域网 IP」的提示。
Future<List<LanCandidate>> listLanCandidates() async {
  final List<NetworkInterface> interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
    includeLinkLocal: false,
  );
  final List<LanCandidate> candidates = <LanCandidate>[];
  for (final NetworkInterface interface in interfaces) {
    for (final InternetAddress address in interface.addresses) {
      candidates.add(
        LanCandidate(interfaceName: interface.name, address: address.address),
      );
    }
  }
  return candidates;
}