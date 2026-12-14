// =============================================================================
// B82-L1a：局域网发现应答端（UDP 41337）的薄封装
// =============================================================================
// 为什么需要这一层，而不是页面直接 new `DiscoveryResponder`：
//
// * **页面状态只需要一个可空字段。** 启停是成对的，`stop()` 必须幂等 ——
//   页面在 `_startServer` 失败、`_stopServer`、`dispose()` 三条路径上都会调它，
//   其中一条可能在 `start()` 从未成功的情况下执行。
// * **测试不能抢真实 41337。** 端口走构造函数暴露，测试传 `0` 由系统分配；
//   这样一条用例既验证了「真的能绑上、真能应答」，又不会把开发机的
//   41337 占住（那会让同机的其它用例和装机态互相打架）。
// * **工厂可注入。** widget 测试据此换成假实现，不必真开 UDP socket
//   就能断言「页面在什么时机启停、传了什么 httpPort」。
//
// 与 `DiscoveryResponder` 的关系是**转发，不是重写**：协议编解码、版本过滤、
// 去重全部留在 `core_sync`，本层只加启停时序与幂等。
// =============================================================================

import 'package:core_sync/core_sync.dart';

/// 局域网发现应答端。
///
/// [httpPort] 是本机同步服务器对外暴露的 TCP 端口；传 `0` 表示
/// 「只可被发现、不提供直连」—— 发现报文里的 `httpPort` 会原样是 `0`，
/// 拿到它的对端应当只标注、不发起直连。
class LanDiscoveryResponder {
  /// 创建应答端；构造本身不绑端口，绑在 [start] 里发生。
  LanDiscoveryResponder({
    required this.deviceId,
    required this.machineCode,
    required this.displayName,
    required this.httpPort,
    this.udpPort = defaultDiscoveryPort,
  });

  /// 本机设备标识。
  final String deviceId;

  /// 本机机器码。
  final String machineCode;

  /// 本机显示名。
  final String displayName;

  /// 本机同步服务器的 TCP 端口；`0` = 只可被发现。
  final int httpPort;

  /// 要绑的 UDP 端口；传 `0` 让系统分配（测试用）。
  final int udpPort;

  DiscoveryResponder? _inner;

  /// 是否正在监听。
  bool get isRunning => _inner?.isRunning ?? false;

  /// 实际绑上的 UDP 端口；未运行时是 `0`。
  int get boundPort => _inner?.boundPort ?? 0;

  /// 绑定 [udpPort] 并开始应答探测。
  ///
  /// 幂等：已启动时直接返回。绑定失败时**不留半启动 socket** —— 先
  /// `stop()` 再原样抛出 `DiscoveryException`。
  Future<void> start() async {
    if (_inner != null) {
      return;
    }
    final DiscoveryResponder responder = DiscoveryResponder(
      deviceId: deviceId,
      machineCode: machineCode,
      displayName: displayName,
      httpPort: httpPort,
      port: udpPort,
    );
    try {
      await responder.start();
    } on Object {
      // `start()` 抛错时下层 `_socket` 尚未赋值，这里再 stop 一次是防御性的：
      // 万一将来下层改成「先赋值后订阅」，半启动的句柄也不会漏掉。
      await responder.stop();
      rethrow;
    }
    _inner = responder;
  }

  /// 停止监听并释放端口；未启动时是无操作。
  Future<void> stop() async {
    final DiscoveryResponder? inner = _inner;
    // 先置空再关：`stop()` 期间若有重入（例如 dispose 与按钮同时触发），
    // 第二个调用会看到 null 直接返回，不会对同一个 socket 关两次。
    _inner = null;
    if (inner == null) {
      return;
    }
    await inner.stop();
  }
}

/// 应答端工厂：页面用一个函数式注入点换取可测性。
typedef LanDiscoveryResponderFactory = LanDiscoveryResponder Function({
  required String deviceId,
  required String machineCode,
  required String displayName,
  required int httpPort,
});

/// 生产默认工厂（真实 UDP 41337）。
LanDiscoveryResponder buildLanDiscoveryResponder({
  required String deviceId,
  required String machineCode,
  required String displayName,
  required int httpPort,
}) {
  return LanDiscoveryResponder(
    deviceId: deviceId,
    machineCode: machineCode,
    displayName: displayName,
    httpPort: httpPort,
  );
}