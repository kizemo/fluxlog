// =============================================================================
// B83 · 桌面端局域网扫描「内外双超时」竞态回归
// =============================================================================
// 真机缺陷：桌面端「扫描局域网」恒报「扫描超时，请重试」，而同一台手机上
// 局域网发现本身是好的（外部直发探针能收到应答）⇒ 问题只在桌面端把
// **已经收集到的设备列表丢了**。
//
// 根因：内层 `discoverLanDevices` 的收尾是 `await Future.delayed(timeout)`
// —— 睡满传入的 timeout 才返回结果；外层 `.timeout(...)` 的定时器在**调用
// 那一刻**就起跑，而内层那只定时器是在 `await RawDatagramSocket.bind(...)`
// 之后才创建的，必然更晚 ⇒ 外层先到 ⇒ 结果被整体丢弃。
//
// 判别性（把判据反向实现，对应用例必红）：
// * 外层护栏与内层相等（旧实现 `.timeout(kSyncScanTimeout)`）⇒ 内层返回的
//   设备列表被丢弃 ⇒ 设备不显示 + 落「扫描超时」⇒ 主用例红；
// * 外层护栏**小于**内层 ⇒ 同样红；
// * 直接删掉外层护栏 ⇒ 挂死的扫描器不再自愈 ⇒ 护栏用例红。
//
// 计时口径：`testWidgets` 的假时钟由 `tester.pump(duration)` 推进，
// `Future.delayed` 走假时钟 ⇒ 本文件里的 4 秒是**假时钟**的 4 秒，
// 跑一次不花真实时间。
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/pages/sync_page.dart';
import 'package:fluxlog/src/providers.dart';

// ---------------------------------------------------------------------------
// 夹具
// ---------------------------------------------------------------------------

/// 一条「被发现的设备」；只填本文件用例关心的字段。
DiscoveredDevice _peer() => DiscoveredDevice(
      deviceId: 'b83-peer-device',
      machineCode: 'AAAA-BBBB-CCCC-DDDD',
      displayName: 'B83-PEER',
      httpPort: 41338,
      address: '192.168.1.161',
      protocolVersion: 1,
    );

/// 假扫描器：**先让出一次事件循环，再睡满传入的 timeout**，然后才返回结果。
///
/// 「让出一次事件循环」是刻意的：真实 `discoverLanDevices` 里那只
/// `Future.delayed` 是在 `await RawDatagramSocket.bind(...)` **之后**才创建
/// 的，必然晚于页面外层 `.timeout(...)` 定时器的创建时刻 —— 这正是真机上
/// 外层必赢的原因。假扫描器若同步起睡，两只定时器会同刻到期，竞态就测
/// 不出来（用例会假绿）。
Future<List<DiscoveredDevice>> _slowScanner({
  required Duration? timeout,
  required List<DiscoveredDevice> payload,
}) async {
  await Future<void>.delayed(const Duration(milliseconds: 1));
  await Future<void>.delayed(timeout ?? kSyncScanTimeout);
  return payload;
}

Widget _wrap(Widget home) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: home),
    );

/// 真库的异步读写要真事件循环：放行 80ms，再推几帧收界面。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// 把同步页 pump 进测试环境（页面高，避开滚动条告警）。
Future<void> _pumpSyncPage(
  WidgetTester tester,
  ProviderContainer container,
) async {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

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
}

/// 从 `start` 截到 `end`（不含），用来只检查扫描那段源码。
String _slice(String source, String start, String end) {
  final int from = source.indexOf(start);
  expect(from, isNonNegative, reason: '找不到锚点：$start');
  final int to = source.indexOf(end, from);
  expect(to, greaterThan(from), reason: '找不到锚点：$end');
  return source.substring(from, to);
}

void main() {
  // -------------------------------------------------------------------------
  // 主用例：内层睡满 timeout 才返回 ⇒ 结果不许丢
  // -------------------------------------------------------------------------
  group('B83 桌面扫描：内层睡满 timeout 时结果不许丢', () {
    testWidgets('扫描器睡满 timeout 才返回 ⇒ 设备照常显示，不落「扫描超时」',
        (WidgetTester tester) async {
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncDeviceScannerProvider.overrideWithValue(
            ({Duration? timeout}) => _slowScanner(
              timeout: timeout,
              payload: <DiscoveredDevice>[_peer()],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await _pumpSyncPage(tester, container);

      await tester.tap(find.byKey(const ValueKey<String>('sync-scan')));

      // 假时钟推过内层「睡满 timeout」的返回点（4s + 1ms 让出点）。
      await tester.pump(kSyncScanTimeout + const Duration(seconds: 2));
      await tester.pump();

      final AppLocalizations t = AppLocalizations.zh;

      // 设备必须出现在列表里（显示名 + 机器码行）。
      expect(find.text('B83-PEER'), findsOneWidget);
      expect(
        find.text('${t.syncMachineCodeLabel}: AAAA-BBBB-CCCC-DDDD'),
        findsOneWidget,
      );

      // 超时提示一条都不许有。
      expect(find.text(t.syncScanTimeout), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('sync-scan-notice')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // 护栏不许被顺手删掉：扫描器真挂死时页面仍要自愈
    // -------------------------------------------------------------------------
    testWidgets('扫描器挂死时护栏仍兜底，落「扫描超时」提示',
        (WidgetTester tester) async {
      final Completer<List<DiscoveredDevice>> pending =
          Completer<List<DiscoveredDevice>>();
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncDeviceScannerProvider.overrideWithValue(
            ({Duration? timeout}) => pending.future,
          ),
        ],
      );
      addTearDown(container.dispose);

      await _pumpSyncPage(tester, container);

      await tester.tap(find.byKey(const ValueKey<String>('sync-scan')));
      await tester.pump();

      // 还没到护栏：不该有提示。
      expect(
        find.byKey(const ValueKey<String>('sync-scan-notice')),
        findsNothing,
      );

      // 推过护栏：必须自愈成一句超时提示，不永久转圈。
      await tester.pump(kSyncScanGuardTimeout + const Duration(seconds: 1));

      final Finder notice =
          find.byKey(const ValueKey<String>('sync-scan-notice'));
      expect(notice, findsOneWidget);
      expect(
        tester.widget<Text>(notice).data,
        AppLocalizations.zh.syncScanTimeout,
      );
      expect(tester.takeException(), isNull);

      pending.complete(const <DiscoveredDevice>[]);
      await tester.pump();
    });

    // -------------------------------------------------------------------------
    // 不变量 + 静态接线：护栏必须严格大于内层发现超时
    // -------------------------------------------------------------------------
    test('护栏严格大于内层发现超时；内层仍是 4 秒；外层用的是护栏', () {
      // 核心不变量：外层与内层**相等**就是本次真机 100% 超时的根因。
      expect(kSyncScanGuardTimeout > kSyncScanTimeout, isTrue);
      // 内层发现语义不变（4 秒）。
      expect(kSyncScanTimeout, const Duration(seconds: 4));

      final String source =
          File('lib/src/pages/sync_page.dart').readAsStringSync();
      final String scan = _slice(
        source,
        'Future<void> _scan() async {',
        'Future<void> _openPairDialog',
      );

      expect(scan.contains('timeout: kSyncScanTimeout'), isTrue);
      expect(scan.contains('.timeout(kSyncScanGuardTimeout)'), isTrue);
      // 不许退回成「护栏 = 内层」。
      expect(scan.contains('.timeout(kSyncScanTimeout)'), isFalse);
    });
  });
}
