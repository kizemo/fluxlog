// =============================================================================
// B82-L1a · 局域网发现应答端接线（桌面 + 移动）
// =============================================================================
// 判别性（把判据反向实现，对应用例必红）：
// * 薄封装不幂等 ⇒ 「二次 start 不重复绑定」「二次 stop 不抛」红；
// * `start()` 失败后留下半启动 socket ⇒ 失败样本里 `isRunning` 仍真，红；
// * 应答端把 `httpPort` 换成别的值 ⇒ D1 好样本扫回来的 `httpPort != 0`，红；
// * `_stopServer` / `dispose` 漏掉 `_stopDiscovery()` ⇒ 静态接线用例红；
// * 桌面把 `httpPort == 0` 也画成「配对」按钮 ⇒ 用例红；
// * 移动端对 `httpPort == 0` 不留标注 / 照样发起配对 ⇒ 用例红。
//
// 端口一律用 `0`（系统分配）：这条用例既证明「真能绑、真能应答」，
// 又不占用开发机的 41337，免得和装机态、其它用例互相打架。
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/lan_discovery_responder.dart';
import 'package:fluxlog/src/mobile/mobile_strings.dart';
import 'package:fluxlog/src/mobile/mobile_sync_tab.dart';
import 'package:fluxlog/src/pages/sync_page.dart';
import 'package:fluxlog/src/providers.dart';

// ---------------------------------------------------------------------------
// 夹具
// ---------------------------------------------------------------------------

/// 假应答端：只记账，不开 socket。
class _FakeResponder extends LanDiscoveryResponder {
  _FakeResponder({
    required super.deviceId,
    required super.machineCode,
    required super.displayName,
    required super.httpPort,
  });

  int startCalls = 0;
  int stopCalls = 0;

  /// 设了就让 `start()` 抛这个错，用来验证「起不来只落提示、不炸页面」。
  Object? startError;

  @override
  Future<void> start() async {
    startCalls++;
    final Object? error = startError;
    if (error != null) {
      throw error;
    }
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

/// 记账用工厂：把每次构造收到的参数原样留下来。
class _FactoryLog {
  final List<_FakeResponder> built = <_FakeResponder>[];
  Object? startError;

  LanDiscoveryResponder call({
    required String deviceId,
    required String machineCode,
    required String displayName,
    required int httpPort,
  }) {
    final _FakeResponder responder = _FakeResponder(
      deviceId: deviceId,
      machineCode: machineCode,
      displayName: displayName,
      httpPort: httpPort,
    )..startError = startError;
    built.add(responder);
    return responder;
  }
}

DiscoveredDevice _device({
  String deviceId = 'dev-1',
  String machineCode = 'ABCDEFGHIJKLMNOP',
  String displayName = 'My PC',
  int httpPort = 41338,
  String address = '192.168.1.10',
}) =>
    DiscoveredDevice(
      deviceId: deviceId,
      machineCode: machineCode,
      displayName: displayName,
      httpPort: httpPort,
      address: address,
      protocolVersion: 1,
    );

Widget _wrap(Widget home, {Widget Function(Widget child)? outer}) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: outer == null ? home : outer(home)),
    );

/// 不用 `pumpAndSettle`：同步页里还有活流，会挂到超时。
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// 真库的异步读写要真事件循环：放行 80ms，再推几帧收界面。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  // -------------------------------------------------------------------------
  // 薄封装：启停幂等 + 端口透传
  // -------------------------------------------------------------------------
  group('LanDiscoveryResponder 薄封装', () {
    test('udpPort: 0 真能绑上；二次 start 不重复绑定，boundPort 稳定', () async {
      final LanDiscoveryResponder responder = LanDiscoveryResponder(
        deviceId: 'self-1',
        machineCode: 'ABCDEFGHIJKLMNOP',
        displayName: 'FluxLog',
        httpPort: 0,
        udpPort: 0,
      );
      addTearDown(responder.stop);

      expect(responder.isRunning, isFalse);
      expect(responder.boundPort, 0);

      await responder.start();
      final int bound = responder.boundPort;
      expect(responder.isRunning, isTrue);
      expect(bound, greaterThan(0));

      // 幂等：再 start 一次不能换端口（换了就是漏了一个 socket 在跑）。
      await responder.start();
      expect(responder.boundPort, bound);
    });

    test('stop 幂等：未启动时是空操作，停两次不抛', () async {
      final LanDiscoveryResponder responder = LanDiscoveryResponder(
        deviceId: 'self-1',
        machineCode: 'ABCDEFGHIJKLMNOP',
        displayName: 'FluxLog',
        httpPort: 41338,
        udpPort: 0,
      );

      await responder.stop();
      expect(responder.isRunning, isFalse);

      await responder.start();
      expect(responder.isRunning, isTrue);
      await responder.stop();
      expect(responder.isRunning, isFalse);
      expect(responder.boundPort, 0);

      await responder.stop();
      expect(responder.isRunning, isFalse);
    });

    test('默认工厂把 httpPort 原样带下去（0 不会被替换）', () async {
      final LanDiscoveryResponder zero = buildLanDiscoveryResponder(
        deviceId: 'self-1',
        machineCode: 'ABCDEFGHIJKLMNOP',
        displayName: 'FluxLog',
        httpPort: 0,
      );
      expect(zero.httpPort, 0);
      expect(zero.udpPort, defaultDiscoveryPort);

      final LanDiscoveryResponder real = buildLanDiscoveryResponder(
        deviceId: 'self-1',
        machineCode: 'ABCDEFGHIJKLMNOP',
        displayName: 'FluxLog',
        httpPort: 41338,
      );
      expect(real.httpPort, 41338);
      // 构造本身不绑端口。
      expect(real.isRunning, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // D1：真的能应答 —— 好样本 / 坏样本
  // -------------------------------------------------------------------------
  group('D1 应答端可被扫到', () {
    test('起应答端后同端口能扫回 1 台且 httpPort == 0；停掉后扫回空', () async {
      final LanDiscoveryResponder responder = LanDiscoveryResponder(
        deviceId: 'l1a-responder',
        machineCode: 'ABCDEFGHIJKLMNOP',
        displayName: '仅可被发现',
        httpPort: 0,
        udpPort: 0,
      );
      await responder.start();
      final int port = responder.boundPort;
      expect(port, greaterThan(0));

      // 好样本：`selfDeviceId` 换个值，避免把自己过滤掉。
      final List<DiscoveredDevice> found = await discoverLanDevices(
        timeout: const Duration(milliseconds: 400),
        discoveryPort: port,
        selfDeviceId: 'someone-else',
      );
      expect(found, hasLength(1));
      expect(found.single.deviceId, 'l1a-responder');
      expect(found.single.displayName, '仅可被发现');
      expect(found.single.httpPort, 0);

      // 坏样本：停掉之后同一端口必须扫不到（证明好样本不是缓存/幻觉）。
      await responder.stop();
      final List<DiscoveredDevice> after = await discoverLanDevices(
        timeout: const Duration(milliseconds: 400),
        discoveryPort: port,
        selfDeviceId: 'someone-else',
      );
      expect(after, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // 桌面：扫描结果的 `httpPort == 0` 分支
  // -------------------------------------------------------------------------
  group('桌面扫描结果只可被发现', () {
    testWidgets('httpPort == 0 只标注、不给配对按钮；> 0 才给按钮',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncDeviceScannerProvider.overrideWithValue(
            ({Duration? timeout}) async => <DiscoveredDevice>[
              _device(deviceId: 'only', httpPort: 0),
              _device(deviceId: 'full', httpPort: 41338),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(const SyncPage()),
          ),
        ),
      );
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey<String>('sync-scan')));
      await _settle(tester);

      final AppLocalizations t = AppLocalizations.zh;

      // 只可被发现的那台：有标注、没按钮。
      final Finder only = find.byKey(
        const ValueKey<String>('sync-discovery-only-only'),
      );
      expect(only, findsOneWidget);
      expect(tester.widget<Text>(only).data, t.syncDiscoveryOnly);
      expect(
        find.byKey(const ValueKey<String>('sync-discovery-only-full')),
        findsNothing,
      );

      // 地址行不挂 `:0` —— 那会让人以为「端口是 0，试着连一下」。
      expect(find.textContaining('192.168.1.10:0'), findsNothing);

      // 可直连的那台才有配对按钮（正文里的 FilledButton；卡片头的是 OutlinedButton）。
      expect(find.widgetWithText(FilledButton, t.syncPairAction), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 移动端：httpPort == 0 的标注与配对拒绝
  // -------------------------------------------------------------------------
  group('移动端只可被发现', () {
    testWidgets('httpPort == 0 有标注；点配对落到「只可被发现」文案，不发请求',
        (WidgetTester tester) async {
      var pairCalls = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => <DiscoveredDevice>[
                  _device(deviceId: 'only', httpPort: 0),
                  _device(deviceId: 'full', httpPort: 41338),
                ],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _FactoryLog().call,
                pair: ({
                  required String host,
                  required int port,
                  required String machineCode,
                  required String password,
                  required String displayName,
                }) async {
                  pairCalls++;
                  throw StateError('不该走到这里');
                },
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      await tester.tap(find.byKey(const ValueKey<String>('mobile-sync-scan')));
      await _frames(tester);
      await _frames(tester);

      final AppLocalizations t = AppLocalizations.zh;

      final Finder only = find.byKey(
        const ValueKey<String>('mobile-sync-discovery-only-only'),
      );
      expect(only, findsOneWidget);
      expect(tester.widget<Text>(only).data, t.mobileSyncDiscoveryOnly);
      expect(
        find.byKey(const ValueKey<String>('mobile-sync-discovery-only-full')),
        findsNothing,
      );

      // 选中「只可被发现」那台，机器码已被填好，点配对必须被本地挡下。
      await tester.tap(find.byKey(const ValueKey<String>('mobile-sync-device-only')));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey<String>('mobile-sync-pair')));
      await _frames(tester);

      final Finder error =
          find.byKey(const ValueKey<String>('mobile-sync-pair-error'));
      expect(error, findsOneWidget);
      expect(tester.widget<Text>(error).data, t.mobileSyncDiscoveryOnly);
      expect(pairCalls, 0);
      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 移动端：应答端接线（httpPort 0 / deviceId 同源 / dispose 会 stop）
  // -------------------------------------------------------------------------
  group('移动端发现应答接线', () {
    testWidgets('宣告 httpPort: 0，deviceId 与配对同源，离开页面会 stop',
        (WidgetTester tester) async {
      final _FactoryLog log = _FactoryLog();
      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async =>
                    const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: log.call,
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      expect(log.built, hasLength(1));
      final _FakeResponder built = log.built.single;
      expect(built.deviceId, 'self-dev');
      expect(
        built.machineCode,
        generateMachineCode('self-dev', utf8.encode('self-dev')),
      );
      expect(built.displayName, 'FluxLog');
      // 手机不提供直连：宣告 0，对端只会标注、不会来连。
      expect(built.httpPort, 0);
      expect(built.startCalls, 1);
      expect(built.stopCalls, 0);

      // 离开页面必须收掉 UDP 监听，否则下次进页面端口被自己占住。
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      expect(built.stopCalls, 1); // dispose 那一停
      expect(tester.takeException(), isNull);
    });

    testWidgets('应答端起不来只落一条提示，页面照常可用',
        (WidgetTester tester) async {
      final _FactoryLog log = _FactoryLog()
        ..startError = DiscoveryException('bind failed');
      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async =>
                    const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: log.call,
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      final Finder banner = find.byKey(
        const ValueKey<String>('mobile-sync-discovery-error'),
      );
      expect(banner, findsOneWidget);
      expect(
        tester.widget<Text>(banner).data,
        AppLocalizations.zh.mobileSyncDiscoveryUnavailable,
      );
      // 扫描按钮还在 ⇒ 起不来不影响扫电脑。
      expect(
        find.byKey(const ValueKey<String>('mobile-sync-scan')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 静态接线防回归：读源码确认三处 stop 与真实端口透传
  // -------------------------------------------------------------------------
  group('静态接线防回归', () {
    test('桌面：起服务端后按实际端口起应答端，三条路径都停', () {
      final String source = File('lib/src/pages/sync_page.dart').readAsStringSync();

      // 传 `server.port`（实际绑定端口）而不是 `preferredPort`（可能被 0 顶掉）。
      expect(source.contains('await _startDiscovery(server.port);'), isTrue);

      // 停必须挂三条路径：`_startServer()` 里的先停再起、`_stopServer()`、`dispose()`。
      expect('await _stopDiscovery();'.allMatches(source).length, 2);
      expect('unawaited(_stopDiscovery());'.allMatches(source).length, 1);

      // 默认工厂必须是生产实现，不能是空壳。
      expect(source.contains('?? buildLanDiscoveryResponder'), isTrue);
    });

    test('移动端：宣告 0、dispose 会停、默认工厂是生产实现', () {
      final String source =
          File('lib/src/mobile/mobile_sync_tab.dart').readAsStringSync();

      expect('httpPort: 0,'.allMatches(source).length, 1);
      expect('unawaited(_stopDiscovery());'.allMatches(source).length, 1);
      expect(source.contains('?? buildLanDiscoveryResponder'), isTrue);
      // 移动端文案不进桌面 l10n 对照表，只用移动自己的 strings。
      expect(source.contains('t.mobileSyncDiscoveryOnly'), isTrue);
    });

    test('Android 清单声明了多播两条权限', () {
      final String manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

      expect(
        manifest.contains('android.permission.CHANGE_WIFI_MULTICAST_STATE'),
        isTrue,
      );
      expect(manifest.contains('android.permission.ACCESS_WIFI_STATE'), isTrue);
    });
  });
}