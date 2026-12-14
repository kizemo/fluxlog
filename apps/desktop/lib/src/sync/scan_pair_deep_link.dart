// B82-Q：手机扫码配对 —— 与 Android 原生侧 `com.fluxlog.app/deeplink` 通道对接。
//
// 协议：
//   * 冷启动：Dart 主动 `invokeMethod('getInitialLink')`，原生返回
//     `intent?.data?.toString()`（可能是 null）。
//   * 热启动：原生在 `onNewIntent` 里 `invokeMethod('onDeepLink', url)`，
//     Dart 通过 `setMethodCallHandler` 收到。
//
// 桌面/测试环境没有这个通道，`MissingPluginException` / `PlatformException`
// 一律静默降级为「没有深链」，绝不把异常冒到 UI。

import 'package:flutter/services.dart';

/// 深链通道名，与 `MainActivity.kt` 里的 `MethodChannel` 名必须逐字一致。
const String kDeepLinkChannelName = 'com.fluxlog.app/deeplink';

/// 冷启动取初始深链的方法名。
const String kDeepLinkInitialMethod = 'getInitialLink';

/// 热启动推送深链的方法名（原生 -> Dart）。
const String kDeepLinkPushMethod = 'onDeepLink';

/// 原生通道。
const MethodChannel kDeepLinkChannel = MethodChannel(kDeepLinkChannelName);

/// 取冷启动深链。无通道（桌面/单测）返回 null。
typedef DeepLinkInitialReader = Future<String?> Function();

/// 注册热启动监听。抽成 typedef 是为了 widget 测试能注入假实现。
typedef DeepLinkListener = void Function(void Function(String uri) onLink);

/// 默认实现：真读原生。
Future<String?> readInitialDeepLink() async {
  try {
    final String? raw = await kDeepLinkChannel.invokeMethod<String>(
      kDeepLinkInitialMethod,
    );
    if (raw == null) return null;
    final String trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// 默认实现：真挂监听。只认 `onDeepLink` 且参数是非空字符串的调用。
void listenDeepLink(void Function(String uri) onLink) {
  kDeepLinkChannel.setMethodCallHandler((MethodCall call) async {
    if (call.method != kDeepLinkPushMethod) return null;
    final Object? arguments = call.arguments;
    if (arguments is! String) return null;
    final String trimmed = arguments.trim();
    if (trimmed.isEmpty) return null;
    onLink(trimmed);
    return null;
  });
}

/// 摘掉监听。页面 dispose 时调用，避免热重启后重复触发。
void stopListeningDeepLink() {
  kDeepLinkChannel.setMethodCallHandler(null);
}