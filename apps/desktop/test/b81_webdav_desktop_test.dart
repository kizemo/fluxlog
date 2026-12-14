// =============================================================================
// B81 · W7 桌面端 WebDAV 通道闭环
// =============================================================================
// 判别性（对应派工书 §4 判据 T1–T5 / T7）：
// * T1 配对口令是独立输入项，和账号口令不是同一个控件；
// * T2 「保存配置」与「真配对」是两条路：保存只建待配对行（`secretHash` 空），
//      配对后行里有 `secretHash` / `secretSalt`，引擎才有会话密钥可用；
// * T3 三道本地校验（根地址 / 对端机器码 / 配对口令）各自拦下，且一次都不
//      调用配对实现（坏样本：去掉守卫后计数会变成 1）；
// * T4 配对成功：专属文案 + 两个口令框清空 + 内存会话可用（口令不落库）；
// * T5 配对失败按 `PairingException.code` 分类，未知错误不吞成「成功」；
// * T7 `WebDavSession` 是内存态：没有任何写盘入口，`toString()` 不漏口令。
//
// 装配逐字照抄 `b81_webdav_sync_page_test.dart`（真 drift 内存库 + 注入桩）。
// =============================================================================

import 'package:core_data/core_data.dart' show WebDavConfigData;
import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/sync_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/sync/webdav_session.dart';

import 'l10n_harness.dart';

const String _kRoot = 'https://dav.example.com/FluxLog/';
const String _kCode = 'AAAA-BBBB-CCCC-DDDD';

/// 配对桩：只记账不碰网络。`writesPairRow` 为真时照 `pairOverWebDav` 的落行
/// 模板写一行带 `secretHash` 的 peer，用来和「保存配置」的待配对行对照。
class _FakePairer {
  int calls = 0;
  Uri? rootUri;
  String? localMachineCode;
  String? peerMachineCode;
  String? pairingPassword;
  String? remoteUser;
  String? remotePassword;
  Object? error;
  PeerStore? store;
  bool writesPairRow = false;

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
    if (writesPairRow) {
      final PeerStore? peerStore = store;
      if (peerStore == null) {
        throw StateError('store 未注入');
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
    }
  }
}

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
  SyncWebDavPairer? pairer,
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
          home: Scaffold(body: SyncPage(webDavPairer: pairer)),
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

/// 切到 WebDAV 面板并填好一份完整配置（不含配对口令）。
Future<void> _fillWebDav(
  WidgetTester tester,
  AppLocalizations t, {
  String endpoint = _kRoot,
  String user = 'alice',
  String password = 'super-secret',
  String peerCode = _kCode,
  String pairPassword = '',
}) async {
  await tester.tap(find.text(t.syncChannelWebDav));
  await tester.pumpAndSettle();
  if (endpoint.isNotEmpty) {
    await tester.enterText(find.byKey(_key('sync-webdav-endpoint')), endpoint);
  }
  if (user.isNotEmpty) {
    await tester.enterText(find.byKey(_key('sync-webdav-user')), user);
  }
  if (password.isNotEmpty) {
    await tester.enterText(find.byKey(_key('sync-webdav-password')), password);
  }
  if (peerCode.isNotEmpty) {
    await tester.enterText(
      find.byKey(_key('sync-webdav-peer-code')),
      peerCode,
    );
  }
  if (pairPassword.isNotEmpty) {
    await tester.enterText(
      find.byKey(_key('sync-webdav-pair-password')),
      pairPassword,
    );
  }
  await tester.pump();
}

void main() {
  final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
  final AppLocalizations en = AppLocalizations.forLanguage(AppLanguage.en);

  // ---------------------------------------------------------------------------
  // T7 · 内存态凭据持有者
  // ---------------------------------------------------------------------------
  group('T7 WebDavSession 是内存态', () {
    test('空态：不可用、无凭据、无口令', () {
      final WebDavSession session = WebDavSession();
      expect(session.isUsable, isFalse);
      expect(session.hasPassword, isFalse);
      expect(session.credentials, isNull);
    });

    test('endpoint + 口令齐了才 usable，凭据字段逐项对得上', () {
      final WebDavSession session = WebDavSession()
        ..configure(
          endpoint: _kRoot,
          remoteUser: 'alice',
          password: 'super-secret',
          localMachineCode: _kCode,
        );
      expect(session.isUsable, isTrue);
      expect(session.hasPassword, isTrue);
      final WebDavCredentials? credentials = session.credentials;
      expect(credentials, isNotNull);
      expect(session.endpoint, _kRoot);
      expect(session.remoteUser, 'alice');
      expect(credentials!.user, 'alice');
      expect(credentials.password, 'super-secret');
    });

    test('缺任一半 ⇒ credentials 为 null（引擎拿不到半截凭据）', () {
      final WebDavSession onlyEndpoint = WebDavSession()
        ..configure(endpoint: _kRoot);
      expect(onlyEndpoint.credentials, isNull);
      expect(onlyEndpoint.isUsable, isFalse);

      final WebDavSession onlyPassword = WebDavSession()
        ..configure(password: 'super-secret');
      expect(onlyPassword.credentials, isNull);
      expect(onlyPassword.isUsable, isFalse);
    });

    test('null 参数表示「保持原值」，不是清空', () {
      final WebDavSession session = WebDavSession()
        ..configure(endpoint: _kRoot, remoteUser: 'alice', password: 'pw');
      session.configure(remoteUser: 'bob');
      expect(session.endpoint, _kRoot);
      expect(session.remoteUser, 'bob');
      expect(session.hasPassword, isTrue);
    });

    test('clearPassword 之后回到不可用，toString 不含口令', () {
      final WebDavSession session = WebDavSession()
        ..configure(endpoint: _kRoot, remoteUser: 'alice', password: 'pw-123');
      expect(session.toString(), isNot(contains('pw-123')));
      session.clearPassword();
      expect(session.hasPassword, isFalse);
      expect(session.isUsable, isFalse);
      expect(session.toString(), isNot(contains('pw-123')));
    });
  });

  // ---------------------------------------------------------------------------
  // T1 · 配对口令是独立输入项
  // ---------------------------------------------------------------------------
  group('T1 配对口令独立输入项', () {
    testWidgets('WebDAV 面板上有独立的配对口令框与配对按钮',
        (WidgetTester tester) async {
      await _pump(tester, _container(_newDb()));
      await _settle(tester);
      await _fillWebDav(tester, zh);

      expect(find.byKey(_key('sync-webdav-pair-password')), findsOneWidget);
      expect(find.byKey(_key('sync-webdav-pair')), findsOneWidget);

      // 与账号口令不是同一个控件：两个框都在，且各自独立。
      final TextField accountPassword = tester.widget<TextField>(
        find.byKey(_key('sync-webdav-password')),
      );
      final TextField pairPassword = tester.widget<TextField>(
        find.byKey(_key('sync-webdav-pair-password')),
      );
      expect(
        identical(accountPassword.controller, pairPassword.controller),
        isFalse,
      );
      expect(find.text(zh.syncWebDavPairPasswordLabel), findsWidgets);
    });

    testWidgets('中英文案都有，且不是同一句', (WidgetTester tester) async {
      expect(zh.syncWebDavPairPasswordLabel, isNotEmpty);
      expect(en.syncWebDavPairPasswordLabel, isNotEmpty);
      expect(zh.syncWebDavPairPasswordLabel,
          isNot(en.syncWebDavPairPasswordLabel));
      expect(zh.syncWebDavPair, isNot(en.syncWebDavPair));
      expect(zh.syncWebDavPaired, isNot(en.syncWebDavPaired));
    });
  });

  // ---------------------------------------------------------------------------
  // T3 · 三道本地校验各自拦下，且一次都不调配对实现
  // ---------------------------------------------------------------------------
  group('T3 本地校验先拦', () {
    testWidgets('根地址非法 ⇒ 报「地址不对」，配对实现零调用',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(
        tester,
        zh,
        endpoint: 'ftp://dav.example.com/',
        pairPassword: 'pair-pw',
      );

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavBadEndpoint), findsOneWidget);
      expect(pairer.calls, 0);
    });

    testWidgets('对端机器码空 ⇒ 报「缺机器码」，配对实现零调用',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(
        tester,
        zh,
        peerCode: '',
        pairPassword: 'pair-pw',
      );

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavNeedMachineCode), findsOneWidget);
      expect(pairer.calls, 0);
    });

    testWidgets('配对口令空 ⇒ 专属文案，配对实现零调用',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: '');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavPairPasswordMissing), findsOneWidget);
      expect(pairer.calls, 0);
    });

    testWidgets('三关都过才真调一次配对，参数逐项传对',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(pairer.calls, 1);
      expect(pairer.rootUri.toString(), _kRoot);
      expect(pairer.peerMachineCode, _kCode);
      expect(pairer.pairingPassword, 'pair-pw');
      expect(pairer.remoteUser, 'alice');
      expect(pairer.remotePassword, 'super-secret');
      // 本机机器码必须是 16 位合法码，否则传输层会拒。
      expect(kMachineCodePattern.hasMatch(pairer.localMachineCode!), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // T2 / T4 · 保存 ≠ 配对；配对成功后行可同步、口令只在内存
  // ---------------------------------------------------------------------------
  group('T2 保存与配对是两条路', () {
    testWidgets('保存配置只建待配对行：secretHash 空 + 明确「还不能同步」',
        (WidgetTester tester) async {
      final ProviderContainer c = _container(_newDb());
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, c, pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-save')));
      await _settle(tester);

      // 保存路径不配对：一次都没调配对实现。
      expect(pairer.calls, 0);
      // 提示是「还没配对」，不是成功配对文案。
      expect(find.text(zh.syncWebDavSaved), findsOneWidget);
      expect(find.text(zh.syncWebDavPaired), findsNothing);
      expect(find.byKey(_key('sync-webdav-pair-notice')), findsNothing);

      late List<SyncPeerRow> rows;
      await tester.runAsync(() async {
        rows = await c.read(peerStoreProvider).listPeers();
      });
      expect(rows.length, 1);
      expect(rows.single.transport, 'webdav');
      expect(rows.single.endpoint, _kRoot);
      expect(rows.single.remoteUser, 'alice');
      // 待配对：没有会话密钥材料，引擎不能同步这一行。
      expect(rows.single.secretHash, isEmpty);
      expect(rows.single.secretSalt, isEmpty);
    });

    testWidgets('配对成功后行里有 secretHash，且提示改成配对成功',
        (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      final ProviderContainer c = _container(db);
      final _FakePairer pairer = _FakePairer()
        ..writesPairRow = true
        ..store = c.read(peerStoreProvider);
      await _pump(tester, c, pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(pairer.calls, 1);
      expect(find.text(zh.syncWebDavPaired), findsOneWidget);
      // 保存路径那句「还不能同步」不能同时出现。
      expect(find.text(zh.syncWebDavSaved), findsNothing);

      late List<SyncPeerRow> rows;
      await tester.runAsync(() async {
        rows = await c.read(peerStoreProvider).listPeers();
      });
      final SyncPeerRow row = rows.singleWhere(
        (SyncPeerRow r) => r.transport == 'webdav',
      );
      expect(row.secretHash, isNotEmpty);
      expect(row.secretSalt, isNotEmpty);
      expect(row.endpoint, _kRoot);
    });

    testWidgets('T4 成功后两个口令框都清空，内存会话可用（口令不落库）',
        (WidgetTester tester) async {
      final ProviderContainer c = _container(_newDb());
      final _FakePairer pairer = _FakePairer();
      await _pump(tester, c, pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      final TextField accountPassword = tester.widget<TextField>(
        find.byKey(_key('sync-webdav-password')),
      );
      final TextField pairPassword = tester.widget<TextField>(
        find.byKey(_key('sync-webdav-pair-password')),
      );
      expect(accountPassword.controller!.text, isEmpty);
      expect(pairPassword.controller!.text, isEmpty);

      // 口令活在内存里：同步立刻可用。
      final WebDavSession session = c.read(webDavSessionProvider);
      expect(session.isUsable, isTrue);
      expect(session.credentials, isNotNull);

      // 非密配置确实落了仓，能重启回填。
      late WebDavConfigData stored;
      await tester.runAsync(() async {
        stored = await c.read(webDavConfigStoreProvider).read();
      });
      expect(stored.endpoint, _kRoot);
      expect(stored.remoteUser, 'alice');
      // 口令不在这个仓储里：类型上就没有口令字段。
      expect(stored.toString(), isNot(contains('pair-pw')));
      expect(stored.toString(), isNot(contains('super-secret')));
    });
  });

  // ---------------------------------------------------------------------------
  // T5 · 失败分类
  // ---------------------------------------------------------------------------
  group('T5 配对失败按类型给文案', () {
    testWidgets('口令错 ⇒ 口令专属文案，页面不崩',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer()
        ..error = PairingException(SyncErrorCodes.badPassword, 'bad password');
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(
        find.text(syncPairErrorText(zh, pairer.error!)),
        findsOneWidget,
      );
      expect(find.text(zh.syncWebDavPaired), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('非 PairingException 的意外错误 ⇒ 兜底失败文案，不吞成成功',
        (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer()..error = StateError('boom');
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      expect(find.text(zh.syncWebDavSaveFailed), findsOneWidget);
      expect(find.text(zh.syncWebDavPaired), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('失败后按钮恢复可用（可以改了再试）', (WidgetTester tester) async {
      final _FakePairer pairer = _FakePairer()
        ..error = PairingException(SyncErrorCodes.badMachineCode, 'bad code');
      await _pump(tester, _container(_newDb()), pairer: pairer.call);
      await _settle(tester);
      await _fillWebDav(tester, zh, pairPassword: 'pair-pw');

      await tester.tap(find.byKey(_key('sync-webdav-pair')));
      await _settle(tester);

      final FilledButton button = tester.widget<FilledButton>(
        find.byKey(_key('sync-webdav-pair')),
      );
      expect(button.onPressed, isNotNull);
    });
  });
}
