// =============================================================================
// core_data · WebDAV 非密配置仓储（B81-W7 §8）
// =============================================================================
// 只存**非密**配置：服务器地址（endpoint）与账号名（remoteUser）。
// 账号口令与配对口令**永远不进这里** —— 它们是内存态，重启后由用户重输。
// 落点复用既有 `sync_state` 表（派生表，只能写本机、不产生 oplog），
// 因此不新增表、不抬 `user_version`。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart';

/// 一份非密 WebDAV 配置快照。
final class WebDavConfigData {
  /// 创建快照；两个字段都为空表示「从未配置过」。
  const WebDavConfigData({this.endpoint = '', this.remoteUser = ''});

  /// 服务器地址（WebDAV 根，含协议与路径）。
  final String endpoint;

  /// 账号名。口令不在此处。
  final String remoteUser;

  /// 两个字段都为空 ⇒ 视为未配置。
  bool get isEmpty => endpoint.isEmpty && remoteUser.isEmpty;
}

/// `sync_state` 上的 WebDAV 非密配置读写入口。
///
/// 写接口**不接收口令参数**，所以密码在类型层面就进不来：这不是约定，是签名。
final class WebDavConfigStore {
  /// 绑定数据库。
  WebDavConfigStore(this._db);

  final FluxLogDatabase _db;

  /// `sync_state` 里存服务器地址的 key。
  static const String endpointKey = 'webdav_endpoint';

  /// `sync_state` 里存账号名的 key。
  static const String remoteUserKey = 'webdav_remote_user';

  /// 读回配置；缺行按空串处理，两个都空即 [WebDavConfigData.isEmpty]。
  Future<WebDavConfigData> read() async {
    return WebDavConfigData(
      endpoint: await _readValue(endpointKey),
      remoteUser: await _readValue(remoteUserKey),
    );
  }

  /// 写入（存在则覆盖）两项非密配置。
  ///
  /// [deviceId] 是 `sync_state.origin_device_id` 的必填值，由调用方给出本机
  /// 设备 ID；本方法不自己解析设备 ID，避免在数据层隐式生成身份。
  Future<void> save({
    required String endpoint,
    required String remoteUser,
    required String deviceId,
  }) async {
    final int now = nowMillis();
    await _db.transaction(() async {
      await _put(endpointKey, endpoint, now: now, deviceId: deviceId);
      await _put(remoteUserKey, remoteUser, now: now, deviceId: deviceId);
    });
  }

  /// 丢弃两项非密配置（改地址/换账号时用）。
  Future<void> clear() async {
    await (_db.delete(_db.syncState)
          ..where((SyncState t) => t.key.isIn(<String>[
                endpointKey,
                remoteUserKey,
              ])))
        .go();
  }

  Future<String> _readValue(String key) async {
    final SyncStateData? row = await (_db.select(_db.syncState)
          ..where((SyncState t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value ?? '';
  }

  Future<void> _put(
    String key,
    String value, {
    required int now,
    required String deviceId,
  }) async {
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
