// =============================================================================
// B81 · W5 桌面端同步页 WebDAV 通道
// =============================================================================
// 判别性（对应派工书 §5 七条）：
// * 通道切换可见：分段控件在，默认局域网，切过去才出现 WebDAV 面板；
// * 配置可保存：`endpoint` / `remote_user` 落库，明文口令一个字节都不落库；
// * 测试连接：成功走真握手（探测面 `hello()`），失败按 `SyncErrorKind` 分类；
// * 七类失败文案两两不同，穷尽 switch 不留兜底；
// * WebDAV 面板没有 UDP 扫描入口，只有「扫描服务器」+「手动输入机器码」；
// * 对端条目带 LAN / WebDAV 通道徽标；
// * 离线（SocketException）只落一句提示，页面不崩。
//
// 只读既有物：`sync_page_test.dart` / `mobile_sync_tab_test.dart` 一条不动。
// =============================================================================

import 'dart:async';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/sync_page.dart';
import 'package:fluxlog/src/providers.dart';

import 'l10n_harness.dart';

const String _kRoot = 'https://dav.example.com/FluxLog/';
const String _kCode = 'AAAA-BBBB-CCCC-DDDD';

/// 离线桩：不碰真实网络，只按测试意图握手 / 列设备 / 抛错。
class _FakeProbe implements SyncWebDavProbe {
  _FakeProbe({this.helloError});

  final Object? helloError;
  final List<String> codes = const <String>[];

  bool closed = false;

  @override
  Future<void> hello() async {
    final Object? error = helloError;
    if (error != null) {
      throw error;
    }
  }

  @override
  Future<List<String>> listPeers() async => codes;

  @override
  void close() {
    closed = true;
  }
}

SyncPeerRow _peer({
  required String id,
  required String transport,
  String machineCode = _kCode,
}) =>
    SyncPeerRow(
      id: id,
      displayName: '',
      machineCode: machineCode,
      secretHash: '',
      secretSalt: '',
      transport: transport,
      lastHost: '',
      lastPort: 0,
      cursorLamport: 0,
      cursorDeviceId: '',
      lastSyncAt: 0,
      createdAt: 0,
      updatedAt: 0,
      deletedAt: null,
      originDeviceId: 'dev-local',
      rev: 1,
    );

FluxLogDatabase _newDb() {
  final FluxLogDatabase db = openInMemoryFluxLogDatabase();
  addTearDown(db.close);
  return db;
}

ProviderContainer _container(FluxLogDatabase db) {
  final ProviderContainer container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  SyncWebDavProbeFactory? factory,
  AppLanguage language = AppLanguage.zh,
}) async {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: l10nScope(
        MaterialApp(
          home: Scaffold(body: SyncPage(webDavProbeFactory: factory)),
        ),
        language: language,
      ),
    ),
  );
  await tester.pump();
}

/// 真库的异步读写要真事件循环。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

ValueKey<String> _key(String value) => ValueKey<String>(value);

void main() {
  final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
  final AppLocalizations en = AppLocalizations.forLanguage(AppLanguage.en);

  group('通道切换', () {
    testWidgets('分段控件可见，默认仍是局域网布局', (WidgetTester tester) async {
      final ProviderContainer c = _container(_newDb());
      await _pump(tester, c);
      await _settle(tester);

      expect(find.byKey(_key('sync-channel-switch')), findsOneWidget);
      expect(find.text(zh.syncChannelLan), findsOneWidget);
      expect(find.text(zh.syncChannelWebDav), findsOneWidget);
      // 默认 LAN：B80 的既有入口一个不少。
      expect(find.byKey(_key('sync-scan')), findsOneWidget);
      expect(find.byKey(_key('sync-pair-qr')), findsOneWidget);
      expect(find.byKey(_key('sync-password')), findsOneWidget);
      // WebDAV 面板此时还没渲染。
      expect(find.byKey(_key('sync-webdav-endpoint')), findsNothing);
    });

    testWidgets('切到 WebDAV：隐藏 UDP 扫描，给出两条设备入口',
        (WidgetTester tester) async {
      final ProviderContainer c = _container(_newDb());
      await _pump(tester, c);
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('sync-webdav-endpoint')), findsOneWidget);
      expect(find.byKey(_key('sync-webdav-test')), findsOneWidget);
      expect(find.byKey(_key('sync-webdav-save')), findsOneWidget);

      // 两条设备入口。
      expect(find.byKey(_key('sync-webdav-scan')), findsOneWidget);
      expect(find.byKey(_key('sync-webdav-manual')), findsOneWidget);

      // 没有 UDP 扫描入口，也没有局域网那一套卡片。
      expect(find.byKey(_key('sync-scan')), findsNothing);
      expect(find.byKey(_key('sync-pair-qr')), findsNothing);
      expect(find.byKey(_key('sync-password')), findsNothing);
    });
  });

  group('配置保存', () {
    testWidgets('endpoint / 用户落库，明文口令不落库', (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      final ProviderContainer c = _container(db);
      await _pump(tester, c);
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(_key('sync-webdav-endpoint')),
        _kRoot,
      );
      await tester.enterText(find.byKey(_key('sync-webdav-user')), 'alice');
      await tester.enterText(
        find.byKey(_key('sync-webdav-password')),
        'super-secret',
      );
      await tester.enterText(find.byKey(_key('sync-webdav-peer-code')), _kCode);
      await tester.pump();

      await tester.tap(find.byKey(_key('sync-webdav-save')));
      await _settle(tester);

      expect(
        find.byKey(_key('sync-webdav-config-notice')),
        findsOneWidget,
      );
      expect(find.text(zh.syncWebDavSaved), findsOneWidget);

      // 口令框立刻清空：内存里也不留。
      final TextField field = tester.widget<TextField>(
        find.byKey(_key('sync-webdav-password')),
      );
      expect(field.controller!.text, isEmpty);

      late List<SyncPeerRow> rows;
      late String? reopened;
      await tester.runAsync(() async {
        final PeerStore store = c.read(peerStoreProvider);
        rows = await store.listPeers();
        reopened = await store.readWebDavPassword(rows.single.id);
      });

      expect(rows.length, 1);
      final SyncPeerRow row = rows.single;
      expect(row.transport, 'webdav');
      expect(row.endpoint, _kRoot);
      expect(row.remoteUser, 'alice');
      // 没有 protector 时 `remote_secret` / salt 显式 NULL，明文字节不落库。
      expect(row.remoteSecret, isNull);
      expect(row.remoteSecretSalt, isNull);
      expect(reopened, isNull);
    });

    testWidgets('手动输入机器码：弹窗里非法码当场拦下，合法码直接落库',
        (WidgetTester tester) async {
      final ProviderContainer c = _container(_newDb());
      await _pump(tester, c);
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(_key('sync-webdav-endpoint')),
        _kRoot,
      );
      await tester.pump();

      await tester.tap(find.byKey(_key('sync-webdav-manual')));
      await tester.pumpAndSettle();

      expect(find.byKey(_key('sync-webdav-code-field')), findsOneWidget);

      await tester.enterText(find.byKey(_key('sync-webdav-code-field')), 'xy');
      await tester.tap(find.byKey(_key('sync-webdav-code-submit')));
      await tester.pumpAndSettle();
      // 非法码留在弹窗里，并给出「缺机器码」的提示。
      expect(find.byKey(_key('sync-webdav-code-error')), findsOneWidget);
      expect(find.byKey(_key('sync-webdav-code-field')), findsOneWidget);

      await tester.enterText(
        find.byKey(_key('sync-webdav-code-field')),
        _kCode,
      );
      await tester.tap(find.byKey(_key('sync-webdav-code-submit')));
      await _settle(tester);

      late List<SyncPeerRow> rows;
      await tester.runAsync(() async {
        rows = await c.read(peerStoreProvider).listPeers();
      });
      expect(rows.length, 1);
      expect(rows.single.transport, 'webdav');
      expect(rows.single.id, 'webdav:AAAABBBBCCCCDDDD');
    });
  });

  group('测试连接', () {
    testWidgets('成功路径走真握手并给出成功文案', (WidgetTester tester) async {
      final _FakeProbe probe = _FakeProbe();
      final ProviderContainer c = _container(_newDb());
      await _pump(
        tester,
        c,
        factory: ({
          required Uri rootUri,
          required String deviceId,
          required String machineCode,
          required String? user,
          required String? password,
        }) =>
            probe,
      );
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_key('sync-webdav-endpoint')), _kRoot);
      await tester.pump();

      await tester.tap(find.byKey(_key('sync-webdav-test')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavTestOk), findsOneWidget);
      expect(probe.closed, isTrue);
    });

    testWidgets('401 分类落到「拒绝用户名或口令」', (WidgetTester tester) async {
      final _FakeProbe probe = _FakeProbe(
        helloError: SyncChannelException(SyncErrorKind.unauthorized, 'unauthorized'),
      );
      final ProviderContainer c = _container(_newDb());
      await _pump(
        tester,
        c,
        factory: ({
          required Uri rootUri,
          required String deviceId,
          required String machineCode,
          required String? user,
          required String? password,
        }) =>
            probe,
      );
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_key('sync-webdav-endpoint')), _kRoot);
      await tester.pump();

      await tester.tap(find.byKey(_key('sync-webdav-test')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavUnauthorized), findsOneWidget);
      expect(probe.closed, isTrue);
    });

    testWidgets('离线（SocketException）只落一句提示，页面不崩',
        (WidgetTester tester) async {
      final _FakeProbe probe = _FakeProbe(
        helloError: const SocketException('offline'),
      );
      final ProviderContainer c = _container(_newDb());
      await _pump(
        tester,
        c,
        factory: ({
          required Uri rootUri,
          required String deviceId,
          required String machineCode,
          required String? user,
          required String? password,
        }) =>
            probe,
      );
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_key('sync-webdav-endpoint')), _kRoot);
      await tester.pump();

      await tester.tap(find.byKey(_key('sync-webdav-test')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavUnreachable), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('失败分类', () {
    test('七类各自映射到专属文案，两两不同，无一落兜底', () {
      expect(SyncErrorKind.values.length, 7);
      final Map<SyncErrorKind, String> zhText = <SyncErrorKind, String>{
        for (final SyncErrorKind kind in SyncErrorKind.values)
          kind: syncChannelFailureText(zh, kind),
      };
      final Map<SyncErrorKind, String> enText = <SyncErrorKind, String>{
        for (final SyncErrorKind kind in SyncErrorKind.values)
          kind: syncChannelFailureText(en, kind),
      };

      // 两两不同：任何两类都不能共用一句文案。
      expect(zhText.values.toSet().length, 7);
      expect(enText.values.toSet().length, 7);

      // 七类 -> 专属 getter 的逐条对照（不是「同步失败」一锅端）。
      expect(zhText[SyncErrorKind.unauthorized], zh.syncWebDavUnauthorized);
      expect(zhText[SyncErrorKind.forbidden], zh.syncWebDavForbidden);
      expect(zhText[SyncErrorKind.notFound], zh.syncWebDavNotFound);
      expect(
        zhText[SyncErrorKind.insufficientStorage],
        zh.syncWebDavInsufficientStorage,
      );
      expect(zhText[SyncErrorKind.timeout], zh.syncWebDavTimeout);
      expect(zhText[SyncErrorKind.unreachable], zh.syncWebDavUnreachable);
      expect(zhText[SyncErrorKind.protocol], zh.syncWebDavProtocol);

      // 中英两态必须不同（否则就是「翻译没做」）。
      for (final SyncErrorKind kind in SyncErrorKind.values) {
        expect(zhText[kind], isNot(enText[kind]));
      }
    });

    test('异常收敛：传输层分类照抄，超时 / 断网 / 其它各归其位', () {
      expect(
        syncChannelErrorKindOf(
          SyncChannelException(SyncErrorKind.forbidden, 'forbidden'),
        ),
        SyncErrorKind.forbidden,
      );
      expect(
        syncChannelErrorKindOf(TimeoutException('slow')),
        SyncErrorKind.timeout,
      );
      expect(
        syncChannelErrorKindOf(const SocketException('offline')),
        SyncErrorKind.unreachable,
      );
      expect(syncChannelErrorKindOf(StateError('boom')), SyncErrorKind.protocol);
    });

    test('根地址校验：只收 http(s)，拒账号密码与空主机', () {
      expect(parseWebDavRoot(_kRoot), isNotNull);
      expect(parseWebDavRoot('http://dav.example.com/x/'), isNotNull);
      expect(parseWebDavRoot('ftp://dav.example.com/'), isNull);
      expect(parseWebDavRoot('https://user:pw@dav.example.com/'), isNull);
      expect(parseWebDavRoot(''), isNull);
      expect(parseWebDavRoot('not a url'), isNull);
    });
  });

  group('通道徽标', () {
    testWidgets('对端条目区分 LAN 与 WebDAV', (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      final ProviderContainer c = _container(db);
      await tester.runAsync(() async {
        final PeerStore store = c.read(peerStoreProvider);
        await store.upsertPeer(
          _peer(id: 'lan-1', transport: 'lan', machineCode: '1111-2222-3333-4444'),
        );
        await store.upsertPeer(
          _peer(id: 'webdav:AAAA-BBBB-CCCC-DDDD', transport: 'webdav'),
        );
      });

      await _pump(tester, c);
      await _settle(tester);

      expect(find.byKey(_key('sync-peer-badge-lan-1')), findsOneWidget);
      expect(
        find.byKey(_key('sync-peer-badge-webdav:AAAA-BBBB-CCCC-DDDD')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(_key('sync-peer-badge-lan-1')))
            .data,
        'LAN',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(_key('sync-peer-badge-webdav:AAAA-BBBB-CCCC-DDDD')),
            )
            .data,
        'WebDAV',
      );
    });
  });
}