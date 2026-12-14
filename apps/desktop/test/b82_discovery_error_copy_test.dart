// =============================================================================
// B82-L1b · D4 扫描失败文案分流（桌面 + 移动）
// =============================================================================
// 判别性（把分流反向实现，对应用例必红）：
// * 把三类 `DiscoveryFailureKind` 都写成通用「扫描失败」 ⇒ 专属文案用例红；
// * 反过来把 `null` 也写成某条专属文案 ⇒ 「四类两两不同」用例红；
// * 任何一条在「空列表」时报失败 ⇒ 红线用例红（对方没应答 ≠ 失败）；
// * 两端的扫描路径用宽泛 `catch (Object)` 吞掉 `DiscoveryException` ⇒
//   静态接线用例红（RC-4：kind 在吞掉之后就再也看不见了）。
//
// 文案本身断言的是 `AppLocalizations` 上的 getter，不是硬编码字符串 ——
// 文案改字不会误红，但「四类共用一句」一定会红。
// =============================================================================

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

/// 不起 socket 的应答端：移动端进入页面会自动宣告，测试里换成它。
class _NoopResponder extends LanDiscoveryResponder {
  _NoopResponder({
    required super.deviceId,
    required super.machineCode,
    required super.displayName,
    required super.httpPort,
  });

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}

LanDiscoveryResponder _noopResponder({
  required String deviceId,
  required String machineCode,
  required String displayName,
  required int httpPort,
}) =>
    _NoopResponder(
      deviceId: deviceId,
      machineCode: machineCode,
      displayName: displayName,
      httpPort: httpPort,
    );

/// 一条「被发现」的结果；只填本组用例关心的字段。
DiscoveredDevice _device(String id, String name) => DiscoveredDevice(
      deviceId: id,
      machineCode: 'AAAA-BBBB-CCCC-DDDD',
      displayName: name,
      httpPort: 8765,
      address: '127.0.0.1',
      protocolVersion: 1,
    );

Widget _wrap(Widget home) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: home),
    );

/// 不用 `pumpAndSettle`：同步页里有活流，会挂到超时。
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

/// 一类失败 = 一个 `kind` + 该走的那条文案。
class _Case {
  const _Case(this.label, this.kind, this.desktop, this.mobile);

  final String label;
  final DiscoveryFailureKind? kind;
  final String Function(AppLocalizations t) desktop;
  final String Function(AppLocalizations t) mobile;
}

const List<_Case> _cases = <_Case>[
  _Case(
    'bindFailed',
    DiscoveryFailureKind.bindFailed,
    _desktopPortInUse,
    _mobilePortInUse,
  ),
  _Case(
    'broadcastDisabled',
    DiscoveryFailureKind.broadcastDisabled,
    _desktopBroadcastBlocked,
    _mobileBroadcastBlocked,
  ),
  _Case(
    'sendFailed',
    DiscoveryFailureKind.sendFailed,
    _desktopSendFailed,
    _mobileSendFailed,
  ),
  _Case('null kind', null, _desktopGeneric, _mobileGeneric),
];

String _desktopPortInUse(AppLocalizations t) => t.syncScanPortInUse;
String _desktopBroadcastBlocked(AppLocalizations t) => t.syncScanBroadcastBlocked;
String _desktopSendFailed(AppLocalizations t) => t.syncScanSendFailed;
String _desktopGeneric(AppLocalizations t) => t.syncScanFailed;

String _mobilePortInUse(AppLocalizations t) => t.mobileSyncScanPortInUse;
String _mobileBroadcastBlocked(AppLocalizations t) =>
    t.mobileSyncScanBroadcastBlocked;
String _mobileSendFailed(AppLocalizations t) => t.mobileSyncScanSendFailed;
String _mobileGeneric(AppLocalizations t) => t.mobileSyncScanFailed;

/// 从 `start` 截到 `end`（不含），用来只检查某条扫描路径。
String _slice(String source, String start, String end) {
  final int from = source.indexOf(start);
  expect(from, isNonNegative, reason: '找不到锚点：$start');
  final int to = source.indexOf(end, from);
  expect(to, greaterThan(from), reason: '找不到锚点：$end');
  return source.substring(from, to);
}

void main() {
  // -------------------------------------------------------------------------
  // 桌面：四类失败各一条专属文案
  // -------------------------------------------------------------------------
  group('桌面扫描失败分流', () {
    for (final _Case c in _cases) {
      testWidgets('${c.label} 显示对应文案，不是通用文案',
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
              ({Duration? timeout}) async => throw DiscoveryException(
                'scan boom',
                null,
                c.kind,
              ),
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
        final Finder notice =
            find.byKey(const ValueKey<String>('sync-scan-notice'));
        expect(notice, findsOneWidget);
        expect(tester.widget<Text>(notice).data, c.desktop(t));
        if (c.kind != null) {
          // 有分类的三类不得退回通用文案。
          expect(tester.widget<Text>(notice).data, isNot(t.syncScanFailed));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('返回空列表（对方没应答）不报失败，只落「未发现设备」',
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
            ({Duration? timeout}) async => const <DiscoveredDevice>[],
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
      final Finder notice =
          find.byKey(const ValueKey<String>('sync-scan-notice'));
      expect(notice, findsOneWidget);
      expect(tester.widget<Text>(notice).data, t.syncScanEmpty);

      // 四条失败文案一条都不许出现。
      final Set<String> failures = <String>{
        t.syncScanFailed,
        t.syncScanPortInUse,
        t.syncScanBroadcastBlocked,
        t.syncScanSendFailed,
      };
      expect(failures.contains(tester.widget<Text>(notice).data), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 移动端：四类失败各一条专属文案
  // -------------------------------------------------------------------------
  group('移动端扫描失败分流', () {
    for (final _Case c in _cases) {
      testWidgets('${c.label} 显示对应文案，不是通用文案',
          (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: L10nScope(
              localizations: AppLocalizations.forLanguage(AppLanguage.zh),
              child: _wrap(
                MobileSyncTab(
                  listPeers: () async => const <SyncPeerRow>[],
                  scan: ({Duration? timeout}) async => throw DiscoveryException(
                    'scan boom',
                    null,
                    c.kind,
                  ),
                  localDeviceId: () async => 'self-dev',
                  discoveryResponderFactory: _noopResponder,
                ),
              ),
            ),
          ),
        );
        await _frames(tester);

        await tester.tap(
          find.byKey(const ValueKey<String>('mobile-sync-scan')),
        );
        await _frames(tester);
        await _frames(tester);

        final AppLocalizations t = AppLocalizations.zh;
        final Finder error = find.byKey(
          const ValueKey<String>('mobile-sync-scan-error'),
        );
        expect(error, findsOneWidget);
        expect(tester.widget<Text>(error).data, c.mobile(t));
        if (c.kind != null) {
          expect(
            tester.widget<Text>(error).data,
            isNot(t.mobileSyncScanFailed),
          );
        }
        expect(
          find.byKey(const ValueKey<String>('mobile-sync-empty')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('返回空列表（对方没应答）不报失败，只落「没有发现电脑」',
        (WidgetTester tester) async {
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
                discoveryResponderFactory: _noopResponder,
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
      final Finder empty = find.byKey(const ValueKey<String>('mobile-sync-empty'));
      expect(empty, findsOneWidget);
      expect(tester.widget<Text>(empty).data, t.mobileSyncScanEmpty);
      expect(
        find.byKey(const ValueKey<String>('mobile-sync-scan-error')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 文案唯一性：四类两两不同（桌面 + 移动，中 + 英）
  // -------------------------------------------------------------------------
  group('四类文案两两不同', () {
    test('桌面 / 移动，中 / 英各四条互不相同', () {
      for (final AppLanguage lang in AppLanguage.values) {
        final AppLocalizations t = AppLocalizations.forLanguage(lang);
        final Set<String> desktop = <String>{
          _desktopGeneric(t),
          _desktopPortInUse(t),
          _desktopBroadcastBlocked(t),
          _desktopSendFailed(t),
        };
        final Set<String> mobile = <String>{
          _mobileGeneric(t),
          _mobilePortInUse(t),
          _mobileBroadcastBlocked(t),
          _mobileSendFailed(t),
        };
        expect(desktop.length, 4, reason: '${lang.name} 桌面文案有重复');
        expect(mobile.length, 4, reason: '${lang.name} 移动端文案有重复');
      }
    });
  });

  // -------------------------------------------------------------------------
  // 静态防回归：扫描路径不得用宽泛 catch 吞掉 `DiscoveryException`
  // -------------------------------------------------------------------------
  group('静态接线', () {
    test('两端都先认 DiscoveryException（看得见 kind），兜底排在它之后', () {
      final String desktop = File('lib/src/pages/sync_page.dart').readAsStringSync();
      final String mobile =
          File('lib/src/mobile/mobile_sync_tab.dart').readAsStringSync();

      final String desktopScan = _slice(
        desktop,
        'Future<void> _scan() async {',
        'Future<void> _openPairDialog',
      );
      final String mobileScan = _slice(
        mobile,
        'Future<void> _scanLan() async {',
        '// --- 配对',
      );

      for (final String slice in <String>[desktopScan, mobileScan]) {
        final int specific = slice.indexOf('on DiscoveryException catch');
        expect(specific, isNonNegative, reason: '扫描路径必须先认 DiscoveryException');
        expect(
          RegExp(r'catch \(Object\b').hasMatch(slice),
          isFalse,
          reason: '宽泛 catch (Object) 会把 DiscoveryException 连 kind 一起吞掉',
        );
      }

      // 桌面：具体分流必须排在宽泛兜底之前。
      expect(
        desktopScan.indexOf('on DiscoveryException catch'),
        lessThan(desktopScan.indexOf('catch (')),
      );
      // 移动端：**最后的** `on Object` 兜底排在具体分流之后
      // （读取本机标识那段也有一个 `on Object`，它不吞 `DiscoveryException`）。
      expect(
        mobileScan.indexOf('on DiscoveryException catch'),
        lessThan(mobileScan.lastIndexOf('on Object')),
      );

      // 分流必须真的用了 `kind`，而不是只 catch 下来。
      expect(desktopScan.contains('syncScanFailureNotice(t, error.kind)'), isTrue);
      expect(mobileScan.contains('_finishScanFailure(kind: error.kind)'), isTrue);
      expect(mobile.contains('switch (_scanFailureKind)'), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 扫描结果自过滤：应答端绑 0.0.0.0 会收到自己的环回包并回包，
  // 不过滤的话本机会出现在列表里（桌面还能点「配对」跟自己配）。
  // 判别性：把过滤删掉 ⇒ 本机条目重新出现，下面四条用例全红。
  // -------------------------------------------------------------------------
  group('扫描结果自过滤', () {
    test('withoutSelfDiscovered：好/坏样本对照', () {
      final List<DiscoveredDevice> found = <DiscoveredDevice>[
        _device('self-dev', 'self-me'),
        _device('peer-1', 'peer-pc'),
      ];

      // 好样本：self 参数 = 列表里的本机 ⇒ 只掉本机，别人一条不少。
      expect(
        withoutSelfDiscovered(found, 'self-dev')
            .map((DiscoveredDevice d) => d.deviceId)
            .toList(),
        <String>['peer-1'],
      );
      // 坏样本对照：self 参数是「别人」⇒ 一台都不许被滤掉
      // （防止实现退化成「整台机器谁都看不见」）。
      expect(
        withoutSelfDiscovered(found, 'other-dev')
            .map((DiscoveredDevice d) => d.deviceId)
            .toList(),
        <String>['self-dev', 'peer-1'],
      );
      // 还没读到本机标识时不过滤（宁可多列，不能误杀）。
      expect(withoutSelfDiscovered(found, '').length, 2);
    });

    testWidgets('桌面：本机那条被剔除，别人还在', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      List<DiscoveredDevice> payload = const <DiscoveredDevice>[];
      final ProviderContainer container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncDeviceScannerProvider.overrideWithValue(
            ({Duration? timeout}) async => payload,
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

      // 本机标识必须真的取到，否则这条用例没有判别力。
      final String selfId =
          await container.read(syncEngineProvider).localDeviceId();
      expect(selfId, isNotEmpty);

      payload = <DiscoveredDevice>[
        _device(selfId, 'self-me'),
        _device('peer-device-1', 'peer-pc'),
      ];
      await tester.tap(find.byKey(const ValueKey<String>('sync-scan')));
      await _settle(tester);

      expect(find.text('self-me'), findsNothing);
      expect(find.text('peer-pc'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('移动端：本机那条被剔除，别人还在', (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => <DiscoveredDevice>[
                  _device('self-dev', 'self-me'),
                  _device('peer-1', 'peer-pc'),
                ],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _noopResponder,
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-sync-scan')),
      );
      await _frames(tester);
      await _frames(tester);

      expect(
        find.byKey(const ValueKey<String>('mobile-sync-device-self-dev')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('mobile-sync-device-peer-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('移动端对照：self 参数是「别人」时，两台都照常列出',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => <DiscoveredDevice>[
                  _device('self-dev', 'self-me'),
                  _device('peer-1', 'peer-pc'),
                ],
                localDeviceId: () async => 'not-me',
                discoveryResponderFactory: _noopResponder,
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-sync-scan')),
      );
      await _frames(tester);
      await _frames(tester);

      expect(
        find.byKey(const ValueKey<String>('mobile-sync-device-self-dev')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mobile-sync-device-peer-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    test('静态接线：两端扫描路径都真的调了过滤', () {
      final String desktop =
          File('lib/src/pages/sync_page.dart').readAsStringSync();
      final String mobile =
          File('lib/src/mobile/mobile_sync_tab.dart').readAsStringSync();

      final String desktopScan = _slice(
        desktop,
        'Future<void> _scan() async {',
        'Future<void> _openPairDialog',
      );
      final String mobileScan = _slice(
        mobile,
        'Future<void> _scanLan() async {',
        '// --- 配对',
      );

      expect(desktopScan.contains('withoutSelfDiscovered('), isTrue);
      expect(desktopScan.contains('_deviceId,'), isTrue);
      expect(mobileScan.contains('_withoutSelf(found, selfDeviceId)'), isTrue);
      // 移动端取本机标识必须与应答端同源。
      expect(
        mobile.contains('final MobileDeviceIdReader reader = widget.localDeviceId ??'),
        isTrue,
      );
    });
  });
}
