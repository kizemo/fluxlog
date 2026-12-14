// B81-W7 · WebDAV 通道的内存态会话
//
// 为什么要有它：引擎问凭据时（`WebDavCredentialProvider`）必须立刻拿到口令，
// 而口令**不许落库**（`docs\b81-webdav-dispatch-w7.md` §2、§7.5）。所以
// 「服务器地址 / 账号名 / 账号口令 / 配对口令」中真正敏感的两位只活在这个对象
// 的内存字段里：重启即失效，用户重输。非密的前两位另有落点（core_data 的
// `WebDavConfigStore`），这里只是同一份配置的运行时镜像。
//
// 纪律：口令不得出现在日志、异常消息、`toString()` 里；[toString] 只暴露
// `hasPassword` 一个布尔。

import 'package:core_sync/core_sync.dart';

/// 一次运行期内的 WebDAV 凭据与地址。
///
/// 由 [webDavSessionProvider] 持有单例，同步页写入、引擎读取。
final class WebDavSession {
  String _endpoint = '';
  String _remoteUser = '';
  String _password = '';
  String _localMachineCode = '';

  /// 服务器地址（WebDAV 根）。空串表示未配置。
  String get endpoint => _endpoint;

  /// 账号名。空串表示未配置。
  String get remoteUser => _remoteUser;

  /// 本机机器码；WebDAV 载体用它命名自己的子树。
  String get localMachineCode => _localMachineCode;

  /// 是否已持有口令。**只给布尔**，不给口令本身。
  bool get hasPassword => _password.isNotEmpty;

  /// 是否已具备发起 WebDAV 同步的最小条件（地址 + 口令）。
  bool get isUsable => _endpoint.isNotEmpty && _password.isNotEmpty;

  /// 写入配置；传 `null` 表示「保持原值」，便于只改其中一项。
  ///
  /// [password] 是敏感项：本方法只把它存进内存，不做任何持久化。
  void configure({
    String? endpoint,
    String? remoteUser,
    String? password,
    String? localMachineCode,
  }) {
    if (endpoint != null) {
      _endpoint = endpoint;
    }
    if (remoteUser != null) {
      _remoteUser = remoteUser;
    }
    if (password != null) {
      _password = password;
    }
    if (localMachineCode != null) {
      _localMachineCode = localMachineCode;
    }
  }

  /// 丢弃内存里的口令（改口令、断开、退出同步页时用）。
  void clearPassword() {
    _password = '';
  }

  /// 引擎要的凭据；地址或口令缺一就是 `null`。
  ///
  /// 返回 `null` 而不是「空凭据」是故意的：传输层拿到 `null` 会明确失败，
  /// 不会退化成匿名请求，也不会回落 LAN 通道。
  WebDavCredentials? get credentials {
    if (_endpoint.isEmpty || _password.isEmpty) {
      return null;
    }
    return WebDavCredentials(user: _remoteUser, password: _password);
  }

  @override
  String toString() =>
      'WebDavSession(endpoint: $_endpoint, '
      'remoteUser: $_remoteUser, hasPassword: $hasPassword)';
}
