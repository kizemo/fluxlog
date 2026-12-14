// =============================================================================
// core_sync · 配对期 WebDAV 配置种子（B84）
// =============================================================================
// 做什么：局域网配对成功后，让**手里已有 WebDAV 配置的一侧**把
// `endpoint` / 账号名 / 应用口令 用配对已建立的会话密钥 AES-256-GCM 封装后
// 送给刚配对成功的那台对端，对端在本机为空时写入本地仓储。
//
// 判据（红）：
//   * 配置出现在明文请求体 / 明文响应体里；
//   * 用别的密钥能解开（认证标签不生效）；
//   * 对端已有非空配置却被覆盖；
//   * 旧端响应没有 `webdav` 字段时配对失败；
//   * 口令出现在 `toString()` / 异常消息 / 落库的 `sync_state` 行里。
//
// 纪律：
//   * 只复用既有 `POST /fluxlog/pair` 通道，不新增明文路径；
//   * 落库只写非密两项，key 与 core_data 的 `WebDavConfigStore` **完全相同**
//     （`webdav_endpoint` / `webdav_remote_user`），桌面端下次打开同步页即自动
//     回填；口令按仓库既有纪律不进 `sync_state`，只交给注入的 sink 进内存。
// =============================================================================

import 'dart:convert';
import 'dart:typed_data';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;

import 'crypto.dart';

/// 一份 WebDAV 配置种子：地址、账号名、应用口令。
///
/// 口令是内存态：本类型不提供任何把它拼进日志或字符串的入口，
/// [toString] 固定打 `<redacted>`。
final class WebDavSeed {
  /// 创建种子。
  const WebDavSeed({
    required this.endpoint,
    required this.remoteUser,
    required this.password,
  });

  /// 只有非密两项的种子，读回本地仓储时用（口令位固定为空）。
  const WebDavSeed.endpointOnly({
    required this.endpoint,
    required this.remoteUser,
  }) : password = '';

  /// 从解封后的明文 JSON 还原。
  factory WebDavSeed.fromJson(Map<String, Object?> json) {
    return WebDavSeed(
      endpoint: _asText(json['endpoint']),
      remoteUser: _asText(json['user']),
      password: _asText(json['password']),
    );
  }

  /// WebDAV 根地址（含协议与路径）。
  final String endpoint;

  /// 账号名。
  final String remoteUser;

  /// 应用口令。只以密文过线，不落库、不进日志。
  final String password;

  /// 三项全空 ⇒ 视为「没有配置」，不参与投递也不参与覆盖。
  bool get isEmpty =>
      endpoint.isEmpty && remoteUser.isEmpty && password.isEmpty;

  /// 有地址才算可用：只有账号名没有地址时对端拿去也没法用。
  bool get isUsable => endpoint.isNotEmpty;

  /// 明文 JSON（只在加密前/解密后存在于内存里）。
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'endpoint': endpoint,
      'user': remoteUser,
      'password': password,
    };
  }

  @override
  String toString() {
    final String secret = password.isEmpty ? '<empty>' : '<redacted>';
    return 'WebDavSeed(endpoint: $endpoint, remoteUser: $remoteUser, '
        'password: $secret)';
  }
}

/// 本地 WebDAV 配置的读写口。
///
/// 用抽象而不是直接绑数据库，是为了：
///   1. 对端策略（不覆盖）能脱离 drift 单测；
///   2. 桌面端可以把口令直接塞进内存态会话，不必落库。
abstract interface class WebDavSeedSink {
  /// 读回本地配置；从未配置过返回 `null`。
  Future<WebDavSeed?> read();

  /// 写入本地配置（口令是否持久化由实现自己决定）。
  Future<void> write(WebDavSeed seed);
}

/// 「对端已有非空配置就不覆盖」的唯一实现点。
///
/// 返回 `true` 表示这次真的写进去了；`false` 表示被跳过（没有 sink、
/// 种子为空、或本地已有配置）。所有调用方都必须走这里，不许自己判空。
Future<bool> applyWebDavSeed(
  WebDavSeedSink? sink,
  WebDavSeed? seed,
) async {
  if (sink == null || seed == null || seed.isEmpty) {
    return false;
  }
  final WebDavSeed? existing = await sink.read();
  if (existing != null && !existing.isEmpty) {
    return false;
  }
  await sink.write(seed);
  return true;
}

/// 用配对会话密钥封装种子，得到可直接放进 `webdav` 字段的对象。
Future<Map<String, Object?>> sealWebDavSeed(
  Uint8List sessionKey,
  WebDavSeed seed,
) async {
  final EncryptedPayload payload = await seal(
    sessionKey,
    Uint8List.fromList(utf8.encode(jsonEncode(seed.toJson()))),
  );
  return payload.toJson();
}

/// 解开 `webdav` 字段。
///
/// [wire] 为 `null` 时返回 `null`（旧端没有该字段 ⇒ 「对方无配置」）。
/// 字段存在但解不开时抛 [SyncCryptoException]：调用方决定是静默降级还是拒绝。
Future<WebDavSeed?> openWebDavSeed(
  Uint8List sessionKey,
  Object? wire,
) async {
  if (wire == null) {
    return null;
  }
  if (wire is! Map) {
    throw SyncCryptoException('webdav seed must be a JSON object');
  }
  final Uint8List clear;
  try {
    clear = await open(
      sessionKey,
      EncryptedPayload.fromJson(stringKeyedMap(wire)),
    );
  } on SyncCryptoException {
    rethrow;
  } on Object catch (error) {
    throw SyncCryptoException('webdav seed is not a sealed payload', error);
  }
  final Object? decoded = jsonDecode(utf8.decode(clear));
  if (decoded is! Map) {
    throw SyncCryptoException('webdav seed payload must be a JSON object');
  }
  return WebDavSeed.fromJson(stringKeyedMap(decoded));
}

/// 落 `sync_state` 的默认 sink：只写非密两项，与 `WebDavConfigStore` 同 key。
final class SyncStateWebDavSeedSink implements WebDavSeedSink {
  /// 绑定数据库与本机设备 ID（`sync_state.origin_device_id` 的必填值）。
  SyncStateWebDavSeedSink(this._db, {required this.deviceId});

  final FluxLogDatabase _db;

  /// 写入时填进 `origin_device_id` 的本机设备 ID。
  final String deviceId;

  /// `sync_state` 里存服务器地址的 key（与 `WebDavConfigStore` 一致）。
  static const String endpointKey = 'webdav_endpoint';

  /// `sync_state` 里存账号名的 key（与 `WebDavConfigStore` 一致）。
  static const String remoteUserKey = 'webdav_remote_user';

  @override
  Future<WebDavSeed?> read() async {
    final String endpoint = await _readValue(endpointKey);
    final String remoteUser = await _readValue(remoteUserKey);
    if (endpoint.isEmpty && remoteUser.isEmpty) {
      return null;
    }
    return WebDavSeed.endpointOnly(
      endpoint: endpoint,
      remoteUser: remoteUser,
    );
  }

  @override
  Future<void> write(WebDavSeed seed) async {
    final int now = nowMillis();
    await _db.transaction(() async {
      await _put(endpointKey, seed.endpoint, now: now);
      await _put(remoteUserKey, seed.remoteUser, now: now);
    });
  }

  Future<String> _readValue(String key) async {
    final SyncStateData? row = await (_db.select(_db.syncState)
          ..where((SyncState t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value ?? '';
  }

  Future<void> _put(String key, String value, {required int now}) async {
    await _db.into(_db.syncState).insertOnConflictUpdate(
          SyncStateCompanion.insert(
            id: key,
            key: key,
            value: Value<String>(value),
            createdAt: now,
            updatedAt: now,
            originDeviceId: deviceId,
          ),
        );
  }
}

/// 把任意 `Map<Object?, Object?>` 收成 `Map<String, Object?>`。
Map<String, Object?> stringKeyedMap(Map<Object?, Object?> json) {
  return json.map(
    (Object? key, Object? value) =>
        MapEntry<String, Object?>(key.toString(), value),
  );
}

String _asText(Object? value) => value is String ? value : '';
