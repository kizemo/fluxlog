// =============================================================================
// B84 · 局域网配对期的 WebDAV 配置交接（桌面端接线）
// =============================================================================
// 判别性（缺一条就说明接线断了）：
// * 收：对端带配置、本地为空 ⇒ `sync_state` 里出现 `webdav_endpoint` /
//   `webdav_remote_user`，会话内存拿到口令，页面给出「已收到对方的地址」提示；
// * 收：口令**一个字节都不落库**（`sync_state` 所有 value 都不含口令）；
// * 收：本地已有配置 ⇒ 对端的配置不覆盖，提示退回单纯的「配对成功」；
// * 送：会话有地址没口令 ⇒ 投递 `endpointOnly` 种子（口令位为空串）；
// * 送：走「保存配置」输入过口令 ⇒ 即使口令框已被清空，投递的仍是三项俱全的
//   种子，且 `toString()` 不含口令。
// =============================================================================

import 'dart:typed_data';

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

const String _kCode = 'AAAA-BBBB-CCCC-DDDD';
const String _kPeerRoot = 'https://dav.example.com/FluxLog/';
const String _kLocalRoot = 'https://local.example.com/FluxLog/';
const String _kUser = 'alice';
const String _kAppPass = 'app-pass-9x7';
const String _kPeerAddress = '192.168.1.9:41337';

/// 假的 `PairingService`：不碰网络，只做两件事 —— 记下页面投递的种子，
/// 再把「对端的那份配置」按真实顺序交给注入的 sink。
final class _FakePairingService extends PairingService {
  _FakePairingService({
    required super.db,
    required super.oplogWriter,
    required super.peerStore,
    this.peerSeed,
  });

  /// 对端在配对响应里带回来的配置（`null` = 对端也没有配置）。
  final WebDavSeed? peerSeed;

  /// 页面投递给对端的种子。
  WebDavSeed? sentSeed;

  /// 实际被调用了几次；用来证明「提示变化」不是凭空来的。
  int calls = 0;

  @override
  Future<PairOutcome> pairWithPeer({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String displayName,
    String transport = 'lan',
    WebDavSeed? webDavSeed,
    WebDavSeedSink? webDavSeedSink,
  }) async {
    calls += 1;
    sentSeed = webDavSeed;
    await applyWebDavSeed(webDavSeedSink, peerSeed);
    return PairOutcome(
      peer: SyncPeerRow(
        id: 'peer-remote',
        displayName: displayName,
        machineCode: machineCode,
        secretHash: '',
        secretSalt: '',
        transport: transport,
        lastHost: host,
        lastPort: port,
        cursorLamport: 0,
        cursorDeviceId: '',
        lastSyncAt: 0,
        createdAt: 0,
        updatedAt: 0,
        deletedAt: null,
        originDeviceId: 'dev-local',
        rev: 1,
      ),
      sessionKey: Uint8List(32),
    );
  }
}

FluxLogDatabase _newDb() {
  final FluxLogDatabase db = openInMemoryFluxLogDatabase();
  addTearDown(db.close);
  return db;
}

/// 容器 + 假配对服务；`fake` 由 override 闭包回填，用来读页面投递的种子。
ProviderContainer _container(
  FluxLogDatabase db, {
  WebDavSeed? peerSeed,
  required void Function(_FakePairingService fake) onFake,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      pairingServiceProvider.overrideWith((Ref ref) {
        final _FakePairingService fake = _FakePairingService(
          db: ref.watch(databaseProvider),
          oplogWriter: ref.watch(oplogWriterProvider),
          peerStore: ref.watch(peerStoreProvider),
          peerSeed: peerSeed,
        );
        onFake(fake);
        return fake;
      }),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: l10nScope(
        MaterialApp(
          home: const Scaffold(body: SyncPage()),
        ),
        language: AppLanguage.zh,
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

/// 读回整张 `sync_state`，用来同时断言「写进去了什么」和「没写进去什么」。
Future<Map<String, String>> _syncState(
  WidgetTester tester,
  FluxLogDatabase db,
) async {
  final List<SyncStateData> rows =
      (await tester.runAsync(() => db.select(db.syncState).get()))!;
  return <String, String>{
    for (final SyncStateData row in rows) row.key: row.value,
  };
}

/// 走一遍真实的配对弹窗（机器码 / 口令 / 地址 → 提交）。
///
/// 配对入口只在局域网通道渲染，所以先切回局域网（已在局域网时这次点击是幂等的）。
Future<void> _pairThroughDialog(WidgetTester tester, AppLocalizations t) async {
  await tester.tap(find.text(t.syncChannelLan));
  await tester.pump();
  await tester.tap(find.text(t.syncPairTitle));
  await tester.pump();
  await tester.enterText(find.byKey(_key('sync-pair-code-field')), _kCode);
  await tester.enterText(find.byKey(_key('sync-pair-password-field')), 'pw');
  await tester.enterText(
    find.byKey(_key('sync-pair-address-field')),
    _kPeerAddress,
  );
  await tester.tap(find.byKey(_key('sync-pair-submit')));
  await _settle(tester);
}

String _noticeText(WidgetTester tester, AppLocalizations t) {
  final Text widget = tester.widget<Text>(find.byKey(_key('sync-pair-notice')));
  // 提示里不该出现原始英文异常，只该是我们拼的文案。
  expect(widget.data, isNotNull);
  expect(t.syncPairSuccess.trim(), isNotEmpty);
  return widget.data!;
}

void main() {
  final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);

  group('收：对端的 WebDAV 配置', () {
    testWidgets('本地为空 ⇒ 非密两项落库、口令只进内存、提示带上对方地址',
        (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      late _FakePairingService fake;
      final ProviderContainer c = _container(
        db,
        peerSeed: const WebDavSeed(
          endpoint: _kPeerRoot,
          remoteUser: _kUser,
          password: _kAppPass,
        ),
        onFake: (_FakePairingService f) => fake = f,
      );
      await _pump(tester, c);
      await _settle(tester);

      // 前提：本地确实为空（否则这条用例证明不了「收下来」）。
      expect(c.read(webDavSessionProvider).endpoint, isEmpty);

      await _pairThroughDialog(tester, zh);

      expect(fake.calls, 1);
      final Map<String, String> state = await _syncState(tester, db);
      expect(state[SyncStateWebDavSeedSink.endpointKey], _kPeerRoot);
      expect(state[SyncStateWebDavSeedSink.remoteUserKey], _kUser);
      // 口令一个字节都不许落库。
      for (final String value in state.values) {
        expect(value, isNot(contains(_kAppPass)));
      }

      final WebDavSession session = c.read(webDavSessionProvider);
      expect(session.endpoint, _kPeerRoot);
      expect(session.remoteUser, _kUser);
      expect(session.hasPassword, isTrue);
      expect(session.credentials?.password, _kAppPass);

      // 提示在局域网卡片里，先读它，再切到 WebDAV 通道看表单回填。
      final String notice = _noticeText(tester, zh);
      expect(notice, contains(zh.syncPairSuccess));
      expect(notice, contains(_kPeerRoot));

      // 表单也要回填，否则用户看不见「已经收到」。
      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pump();
      final TextField endpointField =
          tester.widget<TextField>(find.byKey(_key('sync-webdav-endpoint')));
      expect(endpointField.controller?.text, _kPeerRoot);
      final TextField userField =
          tester.widget<TextField>(find.byKey(_key('sync-webdav-user')));
      expect(userField.controller?.text, _kUser);
    });

    testWidgets('本地已有配置 ⇒ 对端的配置不覆盖，提示退回单纯的配对成功',
        (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      await tester.runAsync(
        () => SyncStateWebDavSeedSink(db, deviceId: 'dev-local').write(
          const WebDavSeed.endpointOnly(
            endpoint: _kLocalRoot,
            remoteUser: 'local-user',
          ),
        ),
      );
      late _FakePairingService fake;
      final ProviderContainer c = _container(
        db,
        peerSeed: const WebDavSeed(
          endpoint: _kPeerRoot,
          remoteUser: _kUser,
          password: _kAppPass,
        ),
        onFake: (_FakePairingService f) => fake = f,
      );
      await _pump(tester, c);
      await _settle(tester);
      expect(c.read(webDavSessionProvider).endpoint, _kLocalRoot);

      await _pairThroughDialog(tester, zh);

      expect(fake.calls, 1);
      final Map<String, String> state = await _syncState(tester, db);
      expect(state[SyncStateWebDavSeedSink.endpointKey], _kLocalRoot);
      expect(state[SyncStateWebDavSeedSink.remoteUserKey], 'local-user');
      expect(c.read(webDavSessionProvider).endpoint, _kLocalRoot);
      expect(c.read(webDavSessionProvider).hasPassword, isFalse);
      // 没收到东西就不该宣称收到。
      expect(_noticeText(tester, zh), zh.syncPairSuccess);
    });
  });

  group('送：本机的 WebDAV 配置', () {
    testWidgets('内存里只有地址与账号名 ⇒ 投递 endpointOnly（口令位为空）',
        (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      late _FakePairingService fake;
      final ProviderContainer c = _container(
        db,
        onFake: (_FakePairingService f) => fake = f,
      );
      await _pump(tester, c);
      await _settle(tester);
      // 只配了非密两项（等于「进程重启后、没重输口令」的那种状态）。
      c.read(webDavSessionProvider).configure(
            endpoint: _kLocalRoot,
            remoteUser: _kUser,
          );

      await _pairThroughDialog(tester, zh);

      final WebDavSeed? sent = fake.sentSeed;
      expect(sent, isNotNull);
      expect(sent!.endpoint, _kLocalRoot);
      expect(sent.remoteUser, _kUser);
      expect(sent.password, isEmpty);
      expect(sent.toJson()['password'], isEmpty);
      // 有地址 ⇒ 对端仍可先落地，只差补输口令。
      expect(sent.isUsable, isTrue);
    });

    testWidgets('保存配置时输入过口令 ⇒ 口令框清空后仍投递完整三项，且不进 toString',
        (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      late _FakePairingService fake;
      final ProviderContainer c = _container(
        db,
        onFake: (_FakePairingService f) => fake = f,
      );
      await _pump(tester, c);
      await _settle(tester);

      await tester.tap(find.text(zh.syncChannelWebDav));
      await tester.pump();
      await tester.enterText(find.byKey(_key('sync-webdav-endpoint')), _kLocalRoot);
      await tester.enterText(find.byKey(_key('sync-webdav-user')), _kUser);
      await tester.enterText(
        find.byKey(_key('sync-webdav-password')),
        _kAppPass,
      );
      await tester.enterText(
        find.byKey(_key('sync-webdav-peer-code')),
        _kCode,
      );
      await tester.tap(find.byKey(_key('sync-webdav-save')));
      await _settle(tester);
      // 前提：口令框确实被清空了（所以能送出去的口令只可能来自内存副本）。
      final TextField passwordField =
          tester.widget<TextField>(find.byKey(_key('sync-webdav-password')));
      expect(passwordField.controller?.text, isEmpty);

      await _pairThroughDialog(tester, zh);

      final WebDavSeed? sent = fake.sentSeed;
      expect(sent, isNotNull);
      expect(sent!.endpoint, _kLocalRoot);
      expect(sent.remoteUser, _kUser);
      expect(sent.password, _kAppPass);
      // 口令不许出现在任何字符串化出口。
      expect(sent.toString(), isNot(contains(_kAppPass)));
    });
  });
}
