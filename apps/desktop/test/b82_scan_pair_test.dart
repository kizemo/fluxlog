// =============================================================================
// B82-Q · 手机扫码配对（fluxlog://pair 深链 + 免口令落库 + 立即同步）
// =============================================================================
// 判别性（把判据反向实现，对应用例必红）：
// * 二维码参数顺序或百分号编码改了 ⇒「逐字格式」红；
// * `exp` 不校验 ⇒「已过期 / 恰好等于现在」红；
// * key 不校验 32 字节 ⇒「16 / 33 字节」红；
// * `selectLanCandidates` 不排除 vEthernet ⇒「172.28.192.1」红；
// * 非法码也弹确认框 ⇒「只提示不弹框」红；
// * 确认后不立即同步 ⇒「syncCalls == 1」红；
// * 落库失败仍然同步 ⇒「不同步」红。
//
// 安全：二维码里是**明文会话密钥**。这里只做字符串收发与屏上断言，
// 不写文件、不进日志、不把密钥拼进异常信息。
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/lan_discovery_responder.dart';
import 'package:fluxlog/src/mobile/mobile_strings.dart';
import 'package:fluxlog/src/mobile/mobile_sync_tab.dart';
import 'package:fluxlog/src/sync/scan_pair_qr.dart';

// ---------------------------------------------------------------------------
// 夹具
// ---------------------------------------------------------------------------

const String _mc = 'ABCDEFGHIJKLMNOP';
const String _did = '11111111-2222-3333-4444-555555555555';
const String _displayName = '我的电脑';
const String _salt = 'c2FsdA==';
const String _host = '192.168.1.7';
const int _port = 41338;

final DateTime _now = DateTime.fromMillisecondsSinceEpoch(1765000000000);

/// `0xFB` 连续的 32 字节，base64 里同时出现 `+` 与 `/`（验证百分号编码）。
final String _key = base64Encode(List<int>.filled(32, 0xFB));

/// 所有参数走默认值，个别用例只覆盖需要变的那一个。
///
/// 不能用 const 默认值：`DateTime` 与 base64 串都不是编译期常量。
String _build({
  DateTime? now,
  String? host,
  int? port,
  String? machineCode,
  String? deviceId,
  String? displayName,
  String? saltBase64,
  String? sessionKeyBase64,
}) {
  return buildScanPairUri(
    host: host ?? _host,
    port: port ?? _port,
    machineCode: machineCode ?? _mc,
    deviceId: deviceId ?? _did,
    displayName: displayName ?? _displayName,
    saltBase64: saltBase64 ?? _salt,
    sessionKeyBase64: sessionKeyBase64 ?? _key,
    now: now ?? _now,
  );
}

SyncPeerRow _peerRow({
  String id = 'peer-qr',
  String displayName = _displayName,
}) {
  return SyncPeerRow(
    id: id,
    displayName: displayName,
    machineCode: _mc,
    secretHash: base64Encode(<int>[1, 2, 3]),
    secretSalt: _salt,
    transport: 'lan',
    lastHost: _host,
    lastPort: _port,
    cursorLamport: 0,
    cursorDeviceId: '',
    lastSyncAt: 0,
    createdAt: 0,
    updatedAt: 0,
    deletedAt: null,
    originDeviceId: 'self',
    rev: 1,
  );
}

SyncRunResult _result() => const SyncRunResult(
      applied: 1,
      conflicts: 0,
      skipped: 0,
      pulled: 1,
      pushed: 1,
      cursor: SyncCursor(lamport: 0, deviceId: ''),
    );

/// 假发现应答端：只实现启停，不开任何 socket。
class _FakeDiscovery extends LanDiscoveryResponder {
  _FakeDiscovery({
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

LanDiscoveryResponder _fakeDiscoveryFactory({
  required String deviceId,
  required String machineCode,
  required String displayName,
  required int httpPort,
}) {
  return _FakeDiscovery(
    deviceId: deviceId,
    machineCode: machineCode,
    displayName: displayName,
    httpPort: httpPort,
  );
}

Widget _wrap(Widget home) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: home),
    );

/// 不用 `pumpAndSettle`：页面里还有活流（发现应答 / 已配对列表）会挂到超时。
Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// 读源码做静态防回归。路径相对 `apps/desktop`（测试的工作目录）。
String _readSource(String relative) {
  final File file = File(relative);
  expect(file.existsSync(), isTrue, reason: '缺文件：$relative');
  return file.readAsStringSync();
}

void main() {
  // -------------------------------------------------------------------------
  // 二维码内容：逐字格式 / 往返 / 敏感字段
  // -------------------------------------------------------------------------
  group('二维码深链格式', () {
    test('逐字格式：scheme、host、参数顺序与 exp 全部锁死', () {
      final String raw = _build();

      expect(
        raw.startsWith(
          'fluxlog://pair?v=1&host=192.168.1.7&port=41338'
          '&mc=ABCDEFGHIJKLMNOP&did=11111111-2222-3333-4444-555555555555&name=',
        ),
        isTrue,
      );

      // 顺序是协议的一部分：任何重排都让老版本手机解析失败。
      final List<String> keys = raw
          .substring(raw.indexOf('?') + 1)
          .split('&')
          .map((String part) => part.split('=').first)
          .toList();
      expect(
        keys,
        <String>['v', 'host', 'port', 'mc', 'did', 'name', 'salt', 'key', 'exp'],
      );

      expect(
        raw.contains('&exp=${_now.add(kScanPairTtl).millisecondsSinceEpoch}'),
        isTrue,
      );
    });

    test('base64 的 + / = 必须百分号编码（否则 + 会被读成空格）', () {
      final String raw = _build();

      expect(_key.contains('+'), isTrue, reason: '夹具必须带 + 才有判别力');
      expect(_key.contains('/'), isTrue, reason: '夹具必须带 / 才有判别力');

      expect(raw.contains('+'), isFalse);
      expect(raw.contains('%2B'), isTrue);
      expect(raw.contains('%2F'), isTrue);
      // salt 的 `==` 也不能裸着出现。
      expect(raw.contains('c2FsdA%3D%3D'), isTrue);
    });

    test('往返：build → parse 字段逐个还原', () {
      final ScanPairPayload? payload = parseScanPairUri(_build(), now: _now);

      expect(payload, isNotNull);
      expect(payload!.version, kScanPairVersion);
      expect(payload.host, _host);
      expect(payload.port, _port);
      expect(payload.machineCode, _mc);
      expect(payload.deviceId, _did);
      expect(payload.displayName, _displayName);
      expect(payload.saltBase64, _salt);
      expect(payload.sessionKeyBase64, _key);
      expect(base64Decode(payload.sessionKeyBase64), hasLength(kScanPairKeyLength));
      expect(payload.expiresAt, _now.add(kScanPairTtl));
    });

    test('前后空白被容忍（用户可能从别处粘贴）', () {
      expect(parseScanPairUri('  ${_build()}  ', now: _now), isNotNull);
      expect(parseScanPairUri('\n${_build()}\n', now: _now), isNotNull);
    });

    test('toString 不含会话密钥（日志/异常捕获到也不泄密）', () {
      final ScanPairPayload payload = parseScanPairUri(_build(), now: _now)!;

      expect(payload.toString().contains(_key), isFalse);
      expect(payload.toString().contains('key='), isFalse);
      // 该有的诊断信息不能一起丢。
      expect(payload.toString().contains(_host), isTrue);
      expect(payload.toString().contains(_mc), isTrue);
    });

    test('显示名为空 ⇒ 回落机器码，对端列表不留空行', () {
      final ScanPairPayload payload =
          parseScanPairUri(_build(displayName: ''), now: _now)!;

      expect(payload.displayName, _mc);
    });
  });

  // -------------------------------------------------------------------------
  // 解析拒绝样本：一律返回 null，不抛异常
  // -------------------------------------------------------------------------
  group('解析拒绝样本', () {
    final Map<String, String> samples = <String, String>{
      '空串': '',
      '只有空白': '   ',
      '不是 URL': 'hello world',
      '错 scheme（https）': _build().replaceFirst('fluxlog://', 'https://'),
      '错 host（pairs）': _build().replaceFirst('pair?', 'pairs?'),
      '版本 v=2': _build().replaceFirst('?v=1', '?v=2'),
      '端口 0': _build(port: 0),
      '端口越界 65536': _build(port: 65536),
      '缺 host': _build(host: ''),
      '缺 mc': _build(machineCode: ''),
      '缺 did': _build(deviceId: ''),
      '缺 salt': _build(saltBase64: ''),
      '缺 key': _build(sessionKeyBase64: ''),
      'key 不是 base64': _build(sessionKeyBase64: '!!!not-base64!!!'),
      'key 只有 16 字节': _build(
        sessionKeyBase64: base64Encode(List<int>.filled(16, 1)),
      ),
      'key 有 33 字节': _build(
        sessionKeyBase64: base64Encode(List<int>.filled(33, 1)),
      ),
      '已过期（11 分钟前签发）':
          _build(now: _now.subtract(const Duration(minutes: 11))),
      'exp 恰好等于现在': _build(now: _now.subtract(kScanPairTtl)),
      '缺 exp': _build().replaceFirst(RegExp(r'&exp=\d+'), ''),
    };

    samples.forEach((String label, String raw) {
      test('拒绝：$label', () {
        expect(parseScanPairUri(raw, now: _now), isNull);
      });
    });

    test('未过期边界：exp = now + 1ms 仍可解析', () {
      final String raw = _build(
        now: _now.subtract(kScanPairTtl).add(const Duration(milliseconds: 1)),
      );

      expect(parseScanPairUri(raw, now: _now), isNotNull);
    });

    test('完全不抛异常：任意垃圾串都只是 null', () {
      for (final String junk in <String>[
        'fluxlog://',
        'fluxlog://pair',
        'fluxlog://pair?',
        '://pair?v=1',
        'fluxlog://pair?v=1&port=',
      ]) {
        expect(parseScanPairUri(junk, now: _now), isNull, reason: junk);
      }
    });
  });

  // -------------------------------------------------------------------------
  // 局域网候选地址：虚拟机网卡必须被排除
  // -------------------------------------------------------------------------
  group('局域网候选地址', () {
    List<LanCandidate> mixed() => const <LanCandidate>[
          // 本机真实存在的 Hyper-V 默认交换机网段：手机连不上，必须排掉。
          LanCandidate(
            interfaceName: 'vEthernet (Default Switch)',
            address: '172.28.192.1',
          ),
          LanCandidate(
            interfaceName: 'VMware Network Adapter VMnet8',
            address: '192.168.220.1',
          ),
          LanCandidate(
            interfaceName: 'Loopback Pseudo-Interface 1',
            address: '127.0.0.1',
          ),
          LanCandidate(interfaceName: '以太网', address: '169.254.3.4'),
          LanCandidate(interfaceName: '以太网', address: '0.0.0.0'),
          LanCandidate(interfaceName: 'WLAN', address: '192.168.1.7'),
          LanCandidate(interfaceName: '以太网 2', address: '10.0.0.5'),
          // 重复地址（同名网卡的多条记录）只保留一条。
          LanCandidate(interfaceName: 'WLAN', address: '192.168.1.7'),
          LanCandidate(interfaceName: 'WLAN', address: '   '),
        ];

    test('过滤虚拟网卡 / 回环 / link-local，保序去重', () {
      expect(
        selectLanCandidates(mixed()),
        <String>['192.168.1.7', '10.0.0.5'],
      );
    });

    test('网卡名比对不分大小写（VETHERNET 也要排掉）', () {
      expect(
        isUsableLanAddress(
          const LanCandidate(
            interfaceName: 'VETHERNET (Default Switch)',
            address: '172.28.192.1',
          ),
        ),
        isFalse,
      );
    });

    test('单条判定：私网地址可用，127 / 169.254 / 0.0.0.0 不可用', () {
      expect(
        isUsableLanAddress(
          const LanCandidate(interfaceName: 'WLAN', address: '192.168.1.7'),
        ),
        isTrue,
      );
      for (final String bad in <String>[
        '127.0.0.1',
        '169.254.1.1',
        '0.0.0.0',
        '',
      ]) {
        expect(
          isUsableLanAddress(LanCandidate(interfaceName: 'WLAN', address: bad)),
          isFalse,
          reason: bad,
        );
      }
    });
  });

  // -------------------------------------------------------------------------
  // 静态防回归：真实 I/O（HttpServer / 网卡枚举 / 原生通道）不进假异步区
  // -------------------------------------------------------------------------
  group('静态防回归', () {
    test('桌面出码：qr_flutter 渲染 + 会话密钥（不是口令）', () {
      final String source = _readSource('lib/src/pages/sync_page.dart');

      expect(source.contains("import 'package:qr_flutter/qr_flutter.dart';"), isTrue);
      expect(source.contains('QrImageView'), isTrue);
      expect(source.contains("ValueKey<String>('sync-pair-qr')"), isTrue);
      expect(source.contains("ValueKey<String>('sync-pair-qr-image')"), isTrue);
      expect(source.contains('base64Encode(credential.sessionKey)'), isTrue);
      // 网卡枚举必须走注入点，否则 widget 用例会真枚举网卡。
      expect(source.contains('lanAddressLister'), isTrue);
      // 二维码只在屏幕渲染：不得落盘、不得打日志。
      expect(source.contains('writeAsString'), isFalse);
      expect(source.contains('print('), isFalse);
    });

    test('二维码协议与原生深链名逐字对齐', () {
      final String qr = _readSource('lib/src/sync/scan_pair_qr.dart');
      expect(qr.contains("'fluxlog'"), isTrue);
      expect(qr.contains("'pair'"), isTrue);
      expect(qr.contains('vethernet'), isTrue);
      expect(qr.contains('print('), isFalse);

      final String channel = _readSource('lib/src/sync/scan_pair_deep_link.dart');
      expect(channel.contains("'com.fluxlog.app/deeplink'"), isTrue);
      expect(channel.contains('print('), isFalse);

      final String kotlin = _readSource(
        'android/app/src/main/kotlin/com/fluxlog/app/MainActivity.kt',
      );
      expect(kotlin.contains('com.fluxlog.app/deeplink'), isTrue);
      expect(kotlin.contains('getInitialLink'), isTrue);
      expect(kotlin.contains('onDeepLink'), isTrue);
      expect(kotlin.contains('onNewIntent'), isTrue);

      final String manifest =
          _readSource('android/app/src/main/AndroidManifest.xml');
      expect(manifest.contains('android:scheme="fluxlog"'), isTrue);
      expect(manifest.contains('android:host="pair"'), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 移动端：深链 → 确认 → 免口令落库 → 立即同步
  // -------------------------------------------------------------------------
  group('移动端扫码配对', () {
    testWidgets('冷启动深链：确认后免口令导入并立即同步一次',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<SyncPeerRow> peers = <SyncPeerRow>[];
      PeerCredential? received;
      int importCalls = 0;
      int syncCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => List<SyncPeerRow>.of(peers),
                scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _fakeDiscoveryFactory,
                // 注意：widget 路径用真实 `DateTime.now()` 判过期，
                // 所以出码必须用真实时间，不能用固定夹具 `_now`。
                readInitialLink: () async => _build(now: DateTime.now()),
                // 注入假监听：不要让页面去动全局 MethodChannel。
                listenDeepLink: (void Function(String onLink) onLink) {},
                runSync: (SyncPeerRow peer) async {
                  syncCalls++;
                  return _result();
                },
                importCredential: (PeerCredential credential) async {
                  importCalls++;
                  received = credential;
                  final SyncPeerRow row = _peerRow(
                    id: 'peer-qr',
                    displayName: credential.peerDisplayName,
                  );
                  peers.add(row);
                  return row;
                },
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      const ValueKey<String> dialogKey =
          ValueKey<String>('mobile-sync-qr-confirm');
      final AppLocalizations t = AppLocalizations.zh;

      expect(find.byKey(dialogKey), findsOneWidget);
      expect(find.text(t.mobileSyncQrConfirmBody), findsOneWidget);
      // 没确认之前不能有任何副作用。
      expect(importCalls, 0);
      expect(syncCalls, 0);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-sync-qr-confirm-ok')),
      );
      await _frames(tester);
      await _frames(tester);

      expect(importCalls, 1);
      expect(received, isNotNull);
      expect(received!.peerDeviceId, _did);
      expect(received!.peerMachineCode, _mc);
      expect(received!.peerDisplayName, _displayName);
      expect(received!.host, _host);
      expect(received!.port, _port);
      expect(received!.sessionKeyBase64, _key);
      expect(received!.saltBase64, _salt);
      expect(syncCalls, 1);

      expect(find.byKey(dialogKey), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('热启动深链（原生 onNewIntent）走同一条确认链路；取消则无副作用',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      void Function(String uri)? push;
      int importCalls = 0;
      int syncCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _fakeDiscoveryFactory,
                // 冷启动没有深链：只有原生推过来时才弹框。
                readInitialLink: () async => null,
                listenDeepLink: (void Function(String onLink) onLink) {
                  push = onLink;
                },
                runSync: (SyncPeerRow peer) async {
                  syncCalls++;
                  return _result();
                },
                importCredential: (PeerCredential credential) async {
                  importCalls++;
                  return _peerRow();
                },
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      const ValueKey<String> dialogKey =
          ValueKey<String>('mobile-sync-qr-confirm');
      expect(find.byKey(dialogKey), findsNothing);
      expect(push, isNotNull);

      push!(_build(now: DateTime.now()));
      await _frames(tester);
      expect(find.byKey(dialogKey), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-sync-qr-cancel')),
      );
      await _frames(tester);

      expect(find.byKey(dialogKey), findsNothing);
      expect(importCalls, 0);
      expect(syncCalls, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('非法码只给一句提示，不弹确认框', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int importCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _fakeDiscoveryFactory,
                readInitialLink: () async => 'fluxlog://pair?v=1&host=1.2.3.4',
                listenDeepLink: (void Function(String onLink) onLink) {},
                importCredential: (PeerCredential credential) async {
                  importCalls++;
                  return _peerRow();
                },
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      expect(
        find.byKey(const ValueKey<String>('mobile-sync-qr-confirm')),
        findsNothing,
      );
      final Finder notice =
          find.byKey(const ValueKey<String>('mobile-sync-qr-notice'));
      expect(notice, findsOneWidget);
      expect(
        tester.widget<Text>(notice).data,
        AppLocalizations.zh.mobileSyncQrInvalid,
      );
      expect(importCalls, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('过期码按非法码处理：不弹框、不落库', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int importCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _fakeDiscoveryFactory,
                // 30 分钟前出的码：TTL 只有 10 分钟。
                readInitialLink: () async =>
                    _build(now: DateTime.now().subtract(const Duration(minutes: 30))),
                listenDeepLink: (void Function(String onLink) onLink) {},
                importCredential: (PeerCredential credential) async {
                  importCalls++;
                  return _peerRow();
                },
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      expect(
        find.byKey(const ValueKey<String>('mobile-sync-qr-confirm')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mobile-sync-qr-notice')),
            )
            .data,
        AppLocalizations.zh.mobileSyncQrInvalid,
      );
      expect(importCalls, 0);
    });

    testWidgets('落库失败只给一句提示，且不发起同步', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int syncCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: _wrap(
              MobileSyncTab(
                listPeers: () async => const <SyncPeerRow>[],
                scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
                localDeviceId: () async => 'self-dev',
                discoveryResponderFactory: _fakeDiscoveryFactory,
                // 注意：widget 路径用真实 `DateTime.now()` 判过期，
                // 所以出码必须用真实时间，不能用固定夹具 `_now`。
                readInitialLink: () async => _build(now: DateTime.now()),
                listenDeepLink: (void Function(String onLink) onLink) {},
                runSync: (SyncPeerRow peer) async {
                  syncCalls++;
                  return _result();
                },
                importCredential: (PeerCredential credential) async =>
                    throw StateError('db down'),
              ),
            ),
          ),
        ),
      );
      await _frames(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('mobile-sync-qr-confirm-ok')),
      );
      await _frames(tester);
      await _frames(tester);

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mobile-sync-qr-notice')),
            )
            .data,
        AppLocalizations.zh.mobileSyncQrFailed,
      );
      expect(syncCalls, 0);
      expect(tester.takeException(), isNull);
    });
  });
}