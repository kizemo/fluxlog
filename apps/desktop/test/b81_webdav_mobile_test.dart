// =============================================================================
// B81 · W7 手机端 WebDAV 入口
// =============================================================================
// 判别性（对应派工书 §4 判据 T6）：
// * 手机端也有 WebDAV 卡片：地址 / 账号 / 账号口令 / 配对口令 / 配对按钮；
// * 三道本地校验（地址 / 对端机器码 / 配对口令）先挡，且一次都不调配对实现；
// * 真配对只调一次注入实现，本机机器码是 16 位合法码；
// * 成功后是「配对成功」文案 + 两个口令框清空（口令不留在界面上）；
// * `PairingException` 按 code 分类，其它异常落「连不上」，不吞成成功。
//
// 全部依赖构造函数注入 ⇒ 不真发 UDP、不碰 drift（派工书 §7.6）。
// =============================================================================

import 'package:core_data/core_data.dart' show WebDavConfigData;
import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/mobile/mobile_strings.dart';
import 'package:fluxlog/src/mobile/mobile_sync_tab.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/sync/webdav_session.dart';

// ---------------------------------------------------------------------------
// 夹具
// ---------------------------------------------------------------------------

const String _kRoot = 'https://dav.example.com/FluxLog/';
const String _kCode = 'ABCD-EFGH-IJKL-MNOP';

/// 配对桩：只记账，不碰网络。`error` 非空时直接抛。
class _FakePairer {
  int calls = 0;
  Uri? rootUri;
  String? localMachineCode;
  String? peerMachineCode;
  String? pairingPassword;
  String? remoteUser;
  String? remotePassword;
  Object? error;

  /// 真库仓储（`writesPeerRow` 为真时用）。
  PeerStore? store;

  /// 照生产路径（`PairingService.pairOverWebDav`）落行 + 存口令。
  bool writesPeerRow = false;

  Future<void> call({
    required Uri rootUri,
    required String localMachineCode,
    required String peerMachineCode,
    required String pairingPassword,
    required String remoteUser,
    required String remotePassword,
  }) async {
    calls++;
    this.rootUri = rootUri;
    this.localMachineCode = localMachineCode;
    this.peerMachineCode = peerMachineCode;
    this.pairingPassword = pairingPassword;
    this.remoteUser = remoteUser;
    this.remotePassword = remotePassword;
    final Object? failure = error;
    if (failure != null) {
      throw failure;
    }
    if (writesPeerRow) {
      final PeerStore? peerStore = store;
      if (peerStore == null) {
        throw StateError('store not injected');
      }
      final int now = DateTime.now().millisecondsSinceEpoch;
      await peerStore.upsertPeer(
        SyncPeerRow(
          id: 'webdav:$peerMachineCode',
          displayName: '',
          machineCode: peerMachineCode,
          secretHash: 'paired-hash',
          secretSalt: 'paired-salt',
          transport: 'webdav',
          lastHost: '',
          lastPort: 0,
          cursorLamport: 0,
          cursorDeviceId: '',
          lastSyncAt: 0,
          createdAt: now,
          updatedAt: now,
          deletedAt: null,
          originDeviceId: 'dev-local',
          rev: 1,
          endpoint: rootUri.toString(),
          remoteUser: remoteUser,
        ),
      );
      await peerStore.saveWebDavCredentials(
        peerId: 'webdav:$peerMachineCode',
        endpoint: rootUri.toString(),
        remoteUser: remoteUser,
        remotePassword: remotePassword,
      );
    }
  }
}

Widget _app(
  Widget home, {
  AppLanguage language = AppLanguage.zh,
  ProviderContainer? container,
}) {
  final Widget app = L10nScope(
    localizations: AppLocalizations.forLanguage(language),
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: home),
    ),
  );
  if (container == null) {
    return ProviderScope(child: app);
  }
  return UncontrolledProviderScope(container: container, child: app);
}

/// 不用 `pumpAndSettle`：页面里有活流时会挂到超时。
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

/// 整页是 ListView，视口不够高时页尾卡片会懒构建不出来。
void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 建一个只注入外部依赖的 tab；不碰 drift、不真扫网。
MobileSyncTab _tab(
  _FakePairer pairer, {
  MobileWebDavPairer? webDavPair,
}) =>
    MobileSyncTab(
      listPeers: () async => const <SyncPeerRow>[],
      scan: ({Duration? timeout}) async => const <DiscoveredDevice>[],
      localDeviceId: () async => 'dev-1',
      webDavPair: webDavPair ?? pairer.call,
    );

/// 填 WebDAV 卡片；空串表示该框留空。
Future<void> _fillWebDav(
  WidgetTester tester, {
  String endpoint = _kRoot,
  String user = 'alice',
  String password = 'super-secret',
  String peerCode = _kCode,
  String pairPassword = '',
}) async {
  Future<void> type(String key, String value) async {
    if (value.isEmpty) {
      return;
    }
    await tester.ensureVisible(_key(key));
    await tester.enterText(_key(key), value);
  }

  // 对端机器码复用既有的「机器码」输入框（语义相同）。
  await type('mobile-sync-machine-code', peerCode);
  await type('mobile-sync-webdav-endpoint', endpoint);
  await type('mobile-sync-webdav-user', user);
  await type('mobile-sync-webdav-password', password);
  await type('mobile-sync-webdav-pair-password', pairPassword);
  await tester.pump();
}

Future<void> _tapPair(WidgetTester tester) async {
  await tester.ensureVisible(_key('mobile-sync-webdav-pair'));
  await tester.pump();
  await tester.tap(_key('mobile-sync-webdav-pair'));
  await _settle(tester);
}

void main() {
  final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
  final AppLocalizations en = AppLocalizations.forLanguage(AppLanguage.en);

  group('T6 手机端 WebDAV 入口', () {
    testWidgets('卡片齐全：说明 / 地址 / 账号 / 账号口令 / 配对口令 / 按钮',
        (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);

      expect(find.text(zh.mobileSyncWebDavTitle), findsOneWidget);
      expect(_key('mobile-sync-webdav-hint'), findsOneWidget);
      expect(_key('mobile-sync-webdav-endpoint'), findsOneWidget);
      expect(_key('mobile-sync-webdav-user'), findsOneWidget);
      expect(_key('mobile-sync-webdav-password'), findsOneWidget);
      expect(_key('mobile-sync-webdav-pair-password'), findsOneWidget);
      expect(_key('mobile-sync-webdav-pair'), findsOneWidget);

      // 还没点过：没有结果提示。
      expect(_key('mobile-sync-webdav-notice'), findsNothing);

      // 账号口令与配对口令不是同一个框。
      final TextField account = tester.widget<TextField>(
        _key('mobile-sync-webdav-password'),
      );
      final TextField pair = tester.widget<TextField>(
        _key('mobile-sync-webdav-pair-password'),
      );
      expect(identical(account.controller, pair.controller), isFalse);
    });

    testWidgets('英文界面用英文文案，与中文不同句', (WidgetTester tester) async {
      _tallView(tester);
      await tester.pumpWidget(
        _app(_tab(_FakePairer()), language: AppLanguage.en),
      );
      await _settle(tester);

      expect(find.text(en.mobileSyncWebDavTitle), findsOneWidget);
      expect(en.mobileSyncWebDavTitle, isNot(zh.mobileSyncWebDavTitle));
      expect(en.mobileSyncWebDavPair, isNot(zh.mobileSyncWebDavPair));
      expect(en.mobileSyncWebDavPaired, isNot(zh.mobileSyncWebDavPaired));
    });
  });

  group('本地校验先挡', () {
    testWidgets('地址非法 ⇒ 专属文案，配对实现零调用', (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(
        tester,
        endpoint: 'ftp://dav.example.com/',
        pairPassword: 'pair-pw',
      );

      await _tapPair(tester);

      expect(find.text(zh.mobileSyncWebDavBadEndpoint), findsOneWidget);
      expect(pairer.calls, 0);
    });

    testWidgets('对端机器码非法 ⇒ 既有格式文案，配对实现零调用',
        (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, peerCode: 'xy', pairPassword: 'pair-pw');

      await _tapPair(tester);

      expect(find.text(zh.mobileSyncBadMachineCode), findsOneWidget);
      expect(pairer.calls, 0);
    });

    testWidgets('配对口令空 ⇒ 专属文案，配对实现零调用', (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: '');

      await _tapPair(tester);

      expect(
        find.text(zh.mobileSyncWebDavPairPasswordMissing),
        findsOneWidget,
      );
      expect(pairer.calls, 0);
    });
  });

  group('配对成功', () {
    testWidgets('调一次，参数对；成功文案 + 口令框清空', (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);

      expect(pairer.calls, 1);
      expect(pairer.rootUri.toString(), _kRoot);
      // 16 位合法码：手机上也要能被传输层接受（不能是空串 / 带分组符的脏值）。
      expect(pairer.peerMachineCode, _kCode);
      expect(
        normalizeMobileMachineCode(pairer.peerMachineCode!).length,
        16,
      );
      expect(pairer.pairingPassword, 'pair-pw');
      expect(pairer.remoteUser, 'alice');
      expect(pairer.remotePassword, 'super-secret');
      expect(pairer.localMachineCode, isNotEmpty);
      expect(pairer.localMachineCode, isNot('dev-1'));

      expect(find.text(zh.mobileSyncWebDavPaired), findsOneWidget);

      final TextField account = tester.widget<TextField>(
        _key('mobile-sync-webdav-password'),
      );
      final TextField pair = tester.widget<TextField>(
        _key('mobile-sync-webdav-pair-password'),
      );
      expect(account.controller!.text, isEmpty);
      expect(pair.controller!.text, isEmpty);
    });
  });

  group('配对失败分类', () {
    testWidgets('口令错 ⇒ 口令专属文案', (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer()
        ..error = PairingException(SyncErrorCodes.badPassword, 'bad password');
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);

      expect(find.text(zh.mobileSyncPairBadPassword), findsOneWidget);
      expect(find.text(zh.mobileSyncWebDavPaired), findsNothing);
    });

    testWidgets('未知 code ⇒ 兜底配对失败文案', (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer()
        ..error = PairingException('something-else', 'x');
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);

      expect(find.text(zh.mobileSyncWebDavPairFailed), findsOneWidget);
    });

    testWidgets('非 PairingException（连不上）⇒ 离线文案，不吞成成功',
        (WidgetTester tester) async {
      _tallView(tester);
      final _FakePairer pairer = _FakePairer()..error = StateError('offline');
      await tester.pumpWidget(_app(_tab(pairer)));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);

      expect(find.text(zh.mobileSyncPairOffline), findsOneWidget);
      expect(find.text(zh.mobileSyncWebDavPaired), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // B83 第十棒 · 配对成功后凭据必须进内存会话
  //
  // 真机坐实：手机端 WebDAV 配对成功、点「立即同步」时服务器只收到未认证请求
  // （401 UNAUTHORIZED MKCOL / PROPFIND）⇒ 引擎问到的凭据是空的。
  // 修法：配对成功那一刻把地址 / 账号 / 口令交给 `WebDavSession` 单例
  // （引擎的 `webDavCredentials` 回调问的就是它），口令只进内存、不落库。
  // ---------------------------------------------------------------------------
  group('B83 配对成功后凭据进内存会话', () {
    testWidgets('配对成功 ⇒ 会话拿到地址 / 账号 / 口令，引擎立刻能用',
        (WidgetTester tester) async {
      _tallView(tester);
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer), container: c));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);

      final WebDavSession session = c.read(webDavSessionProvider);
      expect(session.endpoint, _kRoot);
      expect(session.remoteUser, 'alice');
      expect(session.hasPassword, isTrue);
      expect(session.localMachineCode, isNotEmpty);
      final WebDavCredentials? credentials = session.credentials;
      expect(credentials, isNotNull);
      expect(credentials!.user, 'alice');
      expect(credentials.password, 'super-secret');
    });

    testWidgets('口令缺一 ⇒ 凭据仍是 null（不给引擎半截凭据）',
        (WidgetTester tester) async {
      _tallView(tester);
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      final _FakePairer pairer = _FakePairer();
      await tester.pumpWidget(_app(_tab(pairer), container: c));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);
      expect(c.read(webDavSessionProvider).credentials, isNotNull);

      // 账号口令留空再配一次（配对口令重新填）：旧口令不许留在会话里，
      // 否则会拿旧口令配新地址。
      await tester.ensureVisible(_key('mobile-sync-webdav-pair-password'));
      await tester.enterText(
        _key('mobile-sync-webdav-pair-password'),
        'pair-pw',
      );
      await tester.pump();
      await _tapPair(tester);

      final WebDavSession session = c.read(webDavSessionProvider);
      expect(session.hasPassword, isFalse);
      expect(session.credentials, isNull);
      expect(session.endpoint, _kRoot);
    });

    testWidgets('口令没有写进任何持久化存储（内存会话之外零字节）',
        (WidgetTester tester) async {
      _tallView(tester);
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final ProviderContainer c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      // 桩照生产路径落行 + 把**明文**口令交给 `saveWebDavCredentials`。
      final _FakePairer pairer = _FakePairer()
        ..store = c.read(peerStoreProvider)
        ..writesPeerRow = true;
      await tester.pumpWidget(_app(_tab(pairer), container: c));
      await _settle(tester);
      await _fillWebDav(tester, pairPassword: 'pair-pw');

      await _tapPair(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      late List<SyncPeerRow> rows;
      late String? reopened;
      late WebDavConfigData stored;
      late String dump;
      await tester.runAsync(() async {
        final PeerStore store = c.read(peerStoreProvider);
        rows = await store.listPeers();
        reopened = await store.readWebDavPassword(rows.single.id);
        stored = await c.read(webDavConfigStoreProvider).read();
        // 两张表逐行扫一遍：明文口令不许出现在任何一格。
        final List<String> lines = <String>[];
        for (final SyncPeerData peer in await db.select(db.syncPeer).get()) {
          lines.add(peer.toString());
        }
        for (final SyncStateData state in await db.select(db.syncState).get()) {
          lines.add(state.toString());
        }
        dump = lines.join('\n');
      });

      // 没有 protector 时 `saveWebDavCredentials` 把 `remote_secret` 显式写成
      // NULL ⇒ 明文字节不落库（这正是「口令绝不落库」的那条路）。
      expect(rows.length, 1);
      final SyncPeerRow row = rows.single;
      expect(row.remoteSecret, isNull);
      expect(row.remoteSecretSalt, isNull);
      expect(reopened, isNull);
      expect(dump, isNot(contains('super-secret')));
      expect(stored.endpoint, isNot(contains('super-secret')));
      expect(stored.remoteUser, isNot(contains('super-secret')));
      // 内存会话的 `toString()` 只给布尔，不漏口令。
      expect(
        c.read(webDavSessionProvider).toString(),
        isNot(contains('super-secret')),
      );
      // 界面上也不留副本：口令框已清空。
      final TextField account = tester.widget<TextField>(
        _key('mobile-sync-webdav-password'),
      );
      expect(account.controller!.text, isEmpty);
      // 引擎此刻拿到的就是这份内存凭据（`syncEngineProvider` 的回调）。
      final SyncEngine engine = c.read(syncEngineProvider);
      final WebDavCredentials? fromEngine = await engine.webDavCredentials!();
      expect(fromEngine, isNotNull);
      expect(fromEngine!.password, 'super-secret');
    });
  });
}