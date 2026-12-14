// =============================================================================
// B69 · W3-C1 桌面端同步页（F1–F9 / T3、T6–T12）
// =============================================================================
// 判别性：
// * T3  导航第 10 项是「同步 / Sync」，zh/en 同 id 同序；
// * T6  机器码取自 `generateMachineCode(deviceId, utf8(deviceId))`，格式固定；
// * T7  扫描挂住时页面按 `kSyncScanTimeout` 自愈成一句超时提示，不无限转圈；
// * T8  配对错误码映射成不同人话，未知异常落到通用失败（不吐原始英文）；
// * T9  `sync_state` 里只有盐与派生密钥，明文口令一个字节都不落库；
// * T10 服务端 `stop()` 后端口立刻可被重新绑定（不泄漏监听）；
// * T11 对端已关闭时点「立即同步」只落提示，页面不崩；
// * T12 冲突箱空态与「表 / 行 / 字段」两条渲染路径。
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/sync_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_paper.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

import 'l10n_harness.dart';

FluxLogDatabase _newDb() {
  final FluxLogDatabase db = openInMemoryFluxLogDatabase();
  addTearDown(db.close);
  return db;
}

ProviderContainer _container(
  FluxLogDatabase db, {
  SyncDeviceScanner? scanner,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      if (scanner != null) syncDeviceScannerProvider.overrideWithValue(scanner),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 把同步页 pump 进测试环境。
///
/// [wrap] 给的是**正文外层的容器**：不传 = 直接放进 `Scaffold`（页面自己管高度）；
/// 传 `LedgerPaper` = 装进壳的账页卷（正文拿到**无界高度**，与装机态一致）。
Future<void> _pumpPage(
  WidgetTester tester,
  ProviderContainer container, {
  AppLanguage language = AppLanguage.zh,
  Widget Function(Widget page)? wrap,
}) async {
  _useTallSurface(tester);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: l10nScope(
        MaterialApp(
          home: Scaffold(
            body: wrap == null ? const SyncPage() : wrap(const SyncPage()),
          ),
        ),
        language: language,
      ),
    ),
  );
  await tester.pump();
}

/// 真库的异步读写要真事件循环：`runAsync` 放行 80ms，再推几帧收界面。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  /// 概览条五个键：设备 / 口令 / 服务端 / 对端 / 冲突。
  const List<String> kOverviewKeys = <String>[
    'sync-overview-device',
    'sync-overview-credential',
    'sync-overview-server',
    'sync-overview-peers',
    'sync-overview-conflicts',
  ];

  group('T3 左导航不再有独立「同步」项（B76 并入设置页）', () {
    test('zh/en 都是 9 项、都不含 sync，sync 的图标退化为退化值', () {
      final List<ShellNavItem> zh = shellNavItemsFor(AppLocalizations.zh);
      final List<ShellNavItem> en = shellNavItemsFor(AppLocalizations.en);

      expect(zh.length, 9);
      expect(en.length, 9);
      expect(zh.map((ShellNavItem i) => i.id), isNot(contains('sync')));
      expect(en.map((ShellNavItem i) => i.id), isNot(contains('sync')));
      expect(zh.last.id, 'mood');
      expect(en.last.id, 'mood');
      expect(zh.last.label, isNot(en.last.label));
      // 同步页自己的标题仍在 l10n 里 —— 设置页的 `sync` 标签就用它当标签名。
      expect(AppLocalizations.zh.syncTitle.trim(), isNotEmpty);
      expect(AppLocalizations.en.syncTitle.trim(), isNotEmpty);
      expect(shellNavIconFor('sync'), Icons.circle_outlined);
    });

    test('同步页标题与副标题双态都非空', () {
      for (final AppLocalizations t in <AppLocalizations>[
        AppLocalizations.zh,
        AppLocalizations.en,
      ]) {
        expect(t.syncTitle.trim(), isNotEmpty);
        expect(t.syncSubtitle.trim(), isNotEmpty);
        expect(t.syncTitle, isNot(t.syncSubtitle));
      }
    });
  });

  group('T6 机器码', () {
    testWidgets('页面显示 4-4-4-4 机器码，且与 generateMachineCode 逐字一致', (
      WidgetTester tester,
    ) async {
      final FluxLogDatabase db = _newDb();
      final ProviderContainer container = _container(db);

      final String? deviceId = await tester.runAsync(
        () => container.read(syncEngineProvider).localDeviceId(),
      );
      expect(deviceId, isNotNull);
      final String expected =
          generateMachineCode(deviceId!, utf8.encode(deviceId));
      expect(kMachineCodePattern.hasMatch(expected), isTrue,
          reason: '机器码必须是 4-4-4-4 十六进制样式：$expected');

      await _pumpPage(tester, container);
      await _settle(tester);

      final Finder code = find.byKey(const ValueKey<String>('sync-machine-code'));
      expect(code, findsOneWidget);
      final String text = tester.widget<Text>(code).data!;
      expect(text, contains(expected));
      // B80 ① 之后设备 ID 出现两处：顶部概览条 + 身份卡，说的同一个值。
      expect(find.textContaining(deviceId), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('T7 扫描超时自愈', () {
    testWidgets('扫描挂住时 4 秒后落超时提示，不永久转圈', (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      final Completer<List<DiscoveredDevice>> pending =
          Completer<List<DiscoveredDevice>>();
      final ProviderContainer container = _container(
        db,
        scanner: ({Duration? timeout}) => pending.future,
      );

      await _pumpPage(tester, container);
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey<String>('sync-scan')));
      await tester.pump();

      // 未到超时点：不应有提示。
      expect(
        find.byKey(const ValueKey<String>('sync-scan-notice')),
        findsNothing,
      );

      await tester.pump(kSyncScanTimeout + const Duration(seconds: 1));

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
  });

  group('T8 配对错误文案', () {
    test('错误码 → 三套不同人话；未知异常落到通用失败', () {
      final AppLocalizations t = AppLocalizations.zh;

      final String badCode = syncPairErrorText(
        t,
        PairingException('bad_machine_code', 'machine code mismatch'),
      );
      final String badPassword = syncPairErrorText(
        t,
        PairingException('bad_password', 'password rejected'),
      );
      final String badSignature = syncPairErrorText(
        t,
        PairingException('bad_signature', 'signature rejected'),
      );
      final String unknown = syncPairErrorText(t, StateError('boom'));

      expect(badCode, t.syncPairBadMachineCode);
      expect(badPassword, t.syncPairBadPassword);
      expect(unknown, t.syncPairFailed);
      expect(badSignature, t.syncPairFailed);
      expect(<String>{badCode, badPassword, unknown}.length, 3);
      for (final String message in <String>[
        badCode,
        badPassword,
        unknown,
      ]) {
        expect(message, isNot(contains('rejected')));
        expect(message, isNot(contains('boom')));
      }
    });

    // B69 · W4-E1 追加：协议错误码穷尽显式映射（6 个对外协议码逐个锁死）。
    // 判别性：这 4 个码此前全落进 `default:`，界面一律「配对失败」；
    // 现在每个码都有显式 `case`。行为断言只能证明「文案正确」，
    // 「显式 case」由 G7 静态腿（G7_UI_CODES_DESKTOP>=3）另行卡住。
    test('bad_version / bad_signature / replay_nonce / bad_request 各走显式 case', () {
      final AppLocalizations t = AppLocalizations.zh;

      final String badVersion = syncPairErrorText(
        t,
        PairingException('bad_version', 'protocol version mismatch'),
      );
      final String badSignature = syncPairErrorText(
        t,
        PairingException('bad_signature', 'hmac rejected'),
      );
      final String replayNonce = syncPairErrorText(
        t,
        PairingException('replay_nonce', 'nonce already used'),
      );
      final String badRequest = syncPairErrorText(
        t,
        PairingException('bad_request', 'body not valid json'),
      );

      expect(badVersion, t.syncPairFailed);
      expect(badSignature, t.syncPairFailed);
      expect(replayNonce, t.syncPairFailed);
      expect(badRequest, t.syncPairFailed);

      // 这 4 个码不得被误导成「口令不正确」或「机器码格式不对」。
      for (final String message in <String>[
        badVersion,
        badSignature,
        replayNonce,
        badRequest,
      ]) {
        expect(message, isNot(t.syncPairBadPassword));
        expect(message, isNot(t.syncPairBadMachineCode));
        expect(message, isNot(contains('rejected')));
        expect(message, isNot(contains('nonce')));
      }
    });

    test('未知码（some_future_code）走 default 兜底', () {
      final AppLocalizations t = AppLocalizations.zh;

      final String unknownCode = syncPairErrorText(
        t,
        PairingException('some_future_code', 'not in todays protocol'),
      );

      expect(unknownCode, t.syncPairFailed);
      expect(unknownCode, isNot(t.syncPairBadPassword));
      expect(unknownCode, isNot(t.syncPairBadMachineCode));
      expect(unknownCode, isNot(contains('some_future_code')));
    });

    test('机器码 / 口令 / 通用失败三条文案仍严格互异', () {
      final AppLocalizations t = AppLocalizations.zh;

      final String badMachineCode = syncPairErrorText(
        t,
        PairingException(SyncErrorCodes.badMachineCode, 'machine mismatch'),
      );
      final String badPassword = syncPairErrorText(
        t,
        PairingException(SyncErrorCodes.badPassword, 'password rejected'),
      );
      final String genericFailure = syncPairErrorText(
        t,
        PairingException(SyncErrorCodes.internalError, 'server blew up'),
      );

      expect(badMachineCode, t.syncPairBadMachineCode);
      expect(badPassword, t.syncPairBadPassword);
      expect(genericFailure, t.syncPairFailed);
      expect(
        <String>{badMachineCode, badPassword, genericFailure}.length,
        3,
      );
    });
  });

  group('T9 明文口令不落库', () {
    test('sync_state 只有盐与派生密钥，口令串不出现', () async {
      final FluxLogDatabase db = _newDb();
      final OplogWriter writer = OplogWriter(db);
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
      );

      const String password = 'plain-secret-42';
      final SyncLocalCredential credential =
          await pairing.ensureLocalCredential(password: password);

      expect(credential.saltBase64, isNot(contains(password)));
      expect(credential.sessionKey, isNotEmpty);

      final List<SyncStateData> rows = await db.select(db.syncState).get();
      expect(rows, isNotEmpty);
      for (final SyncStateData row in rows) {
        expect(row.id, isNot(contains(password)));
        expect(row.key, isNot(contains(password)));
        expect(row.value, isNot(contains(password)));
      }

      // 再取一次是同一份凭据（不改口令），而不是重新派生。
      final SyncLocalCredential again =
          await pairing.ensureLocalCredential(password: password);
      expect(again.saltBase64, credential.saltBase64);
    });
  });

  group('T10 服务端端口释放', () {
    test('stop() 之后同一端口立刻可重新绑定', () async {
      final SyncServer server = SyncServer(
        password: 'pw-t10',
        deviceId: 'dev-t10',
        displayName: 'T10 Host',
        preferredPort: 0,
      );
      await server.start();
      expect(server.isRunning, isTrue);
      final int port = server.port;
      expect(port, greaterThan(0));
      expect(port, lessThanOrEqualTo(65535));

      await server.stop();
      expect(server.isRunning, isFalse);

      final HttpServer rebind =
          await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      expect(rebind.port, port);
      await rebind.close(force: true);
    });
  });

  group('T11 对端不可达', () {
    testWidgets('对端已关闭时立即同步只落提示，页面不崩', (
      WidgetTester tester,
    ) async {
      final FluxLogDatabase db = _newDb();
      final ProviderContainer container = _container(db);

      const String peerId = 'peer-b69-t11';
      const String peerName = 'Peer T11';
      const int now = 1765000000000;

      // widget 测试里 binding 会把 HttpClient 换成固定回 400 的假实现，
      // 真配对必然失败，所以这里直接落一条「对端已下线」的对端快照：
      // 先占一个端口再放掉，保证 lastPort 此刻确实没人监听。
      final HttpServer? probe = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      final int deadPort = probe!.port;
      await tester.runAsync(() => probe.close(force: true));

      await tester.runAsync(
        () => container.read(peerStoreProvider).upsertPeer(
              SyncPeerRow(
                id: peerId,
                displayName: peerName,
                machineCode: generateMachineCode(peerId, utf8.encode(peerId)),
                secretHash: 'ZGVhZGJlZWY=',
                secretSalt: 'c2FsdA==',
                transport: 'lan',
                lastHost: '127.0.0.1',
                lastPort: deadPort,
                cursorLamport: 0,
                cursorDeviceId: '',
                lastSyncAt: 0,
                createdAt: now,
                updatedAt: now,
                deletedAt: null,
                originDeviceId: '',
                rev: 1,
              ),
            ),
      );

      final List<SyncPeerRow>? peers = await tester.runAsync(
        () => container.read(peerStoreProvider).listPeers(),
      );
      expect(peers, isNotNull);
      expect(peers, hasLength(1));
      expect(peers!.single.id, peerId);
      expect(peers.single.lastPort, deadPort);

      await _pumpPage(tester, container);
      await _settle(tester);

      final Finder button =
          find.byKey(ValueKey<String>('sync-now-$peerId'));
      expect(button, findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(button);
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await _settle(tester);

      final Finder notice =
          find.byKey(ValueKey<String>('sync-peer-notice-$peerId'));
      expect(notice, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('T12 冲突箱', () {
    testWidgets('空态给出空提示', (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
          ],
          child: l10nScope(
            const MaterialApp(
              home: Scaffold(
                body: SyncConflictList(rows: <SyncConflictRow>[]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text(AppLocalizations.zh.syncConflictEmpty), findsOneWidget);
    });

    testWidgets('有冲突时逐行渲染 表 / 行 / 字段', (WidgetTester tester) async {
      final FluxLogDatabase db = _newDb();
      const int now = 1765000000000;
      const SyncConflictRow row = SyncConflictRow(
        id: 'conflict-1',
        peerId: 'peer-1',
        entityTable: 'day_log',
        entityId: 'entry-1',
        fieldName: 'note',
        localValue: 'local-note',
        remoteValue: 'remote-note',
        localUpdatedAt: now,
        remoteUpdatedAt: now,
        localDeviceId: 'dev-a',
        remoteDeviceId: 'dev-b',
        resolved: false,
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
          ],
          child: l10nScope(
            const MaterialApp(
              home: Scaffold(
                body: SyncConflictList(rows: <SyncConflictRow>[row]),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final AppLocalizations t = AppLocalizations.zh;
      expect(find.textContaining('day_log'), findsOneWidget);
      expect(find.textContaining('entry-1'), findsOneWidget);
      expect(find.textContaining(t.syncConflictField), findsOneWidget);
      expect(find.text('${t.syncConflictField}: note'), findsOneWidget);
      expect(find.textContaining('local-note'), findsOneWidget);
      expect(find.textContaining('remote-note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // B80 ①：页内可见性加固 —— 加载态也有内容 + 顶部概览条。
  // ---------------------------------------------------------------------------

  testWidgets('加载态也有内容：标题 / 副标题 / 进度条 / 概览占位，不是一个孤零零的转圈',
      (WidgetTester tester) async {
    final FluxLogDatabase db = _newDb();
    final ProviderContainer container = _container(db);
    // 不能走 _pumpPage：它多 pump 一帧就让 _load() 跑完，加载态断言必然落空。
    // 这里只渲染首帧（pumpWidget 自身那一帧），_loading 仍是初值 true。
    _useTallSurface(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(home: Scaffold(body: SyncPage())),
        ),
      ),
    );

    final AppLocalizations t = AppLocalizations.zh;
    // 还在加载 —— 进度条在。
    expect(find.byKey(const ValueKey<String>('sync-loading')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    // 但加载态也说得清「这是哪一页、在等什么」。
    expect(find.text(t.syncTitle), findsOneWidget);
    expect(find.text(t.syncSubtitle), findsOneWidget);
    expect(find.text(t.syncOverviewLoading), findsOneWidget);
    // 五项全在；取值一律占位符 —— 不许把「还没读到」说成「未设置」。
    for (final String key in <String>[
      'sync-overview-device',
      'sync-overview-credential',
      'sync-overview-server',
      'sync-overview-peers',
      'sync-overview-conflicts',
    ]) {
      expect(
        tester.widget<Text>(find.byKey(ValueKey<String>(key))).data,
        '—',
        reason: '加载态概览项 $key 必须是占位符',
      );
    }
  });

  testWidgets('加载完成后概览条排在身份卡之上，五项都取本页 state 的值',
      (WidgetTester tester) async {
    final FluxLogDatabase db = _newDb();
    final ProviderContainer container = _container(db);
    await _pumpPage(tester, container);
    await _settle(tester);

    final AppLocalizations t = AppLocalizations.zh;
    expect(find.byKey(const ValueKey<String>('sync-loading')), findsNothing);

    String valueOf(String key) =>
        tester.widget<Text>(find.byKey(ValueKey<String>(key))).data!;

    expect(valueOf('sync-overview-device'), isNot('—'));
    expect(valueOf('sync-overview-credential'), t.syncOverviewNotSet);
    expect(valueOf('sync-overview-server'), t.syncServerStopped);
    expect(valueOf('sync-overview-peers'), '0');
    expect(valueOf('sync-overview-conflicts'), '0');

    // 「顶部」：概览条的 y 必须早于身份卡里的机器码。
    expect(
      tester
          .getTopLeft(find.byKey(const ValueKey<String>('sync-overview-device')))
          .dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey<String>('sync-machine-code')))
            .dy,
      ),
    );
    // 与下面卡片说同一个数 —— 同源 state，不是另开一路查询。
    expect(
      find.text('${t.syncDeviceIdLabel}: ${valueOf('sync-overview-device')}'),
      findsOneWidget,
    );
  });

  // ---------------------------------------------------------------------------
  // 壳内无界高度回归：页面根节点不能是垂直 `ListView`。
  //
  // 判别性：壳的 `LedgerPaper` 把正文塞进 `SingleChildScrollView`，正文拿到的是
  // **无界高度**；垂直 `ListView` 拿到无界高度后 viewport 布局异常，整棵子树
  // 一个像素都不画（装机包实测：同步页整页空白，内容区全是纸面底色）。
  // 下面两条用例把 `SyncPage` 塞进真实壳容器复现这条约束。
  // ---------------------------------------------------------------------------

  testWidgets('装进壳的账页卷（无界高度）后概览五项仍全部渲染出来，且不抛异常',
      (WidgetTester tester) async {
    final FluxLogDatabase db = _newDb();
    final ProviderContainer container = _container(db);

    await _pumpPage(
      tester,
      container,
      wrap: (Widget page) => LedgerPaper(child: page),
    );
    await _settle(tester);

    for (final String key in kOverviewKeys) {
      final Finder item = find.byKey(ValueKey<String>(key));
      expect(
        item,
        findsOneWidget,
        reason: '无界高度下概览项 $key 必须仍然渲染出来（空白页的根因就在这）',
      );
      // 「在树里」不等于「画出来了」：宽度非零才算真的被布局。
      expect(
        tester.getSize(item).width,
        greaterThan(0),
        reason: '概览项 $key 必须真的被布局（宽度非零），不能是「在树里但没画」',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('装进壳的账页卷（无界高度）时加载态的进度条与概览占位也在',
      (WidgetTester tester) async {
    final FluxLogDatabase db = _newDb();
    final ProviderContainer container = _container(db);

    // 不能走 _pumpPage：它多 pump 一帧就让 _load() 跑完，加载态断言必然落空。
    // 这里只渲染首帧（pumpWidget 自身那一帧），_loading 仍是初值 true。
    _useTallSurface(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          MaterialApp(
            home: Scaffold(
              body: const LedgerPaper(child: SyncPage()),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('sync-loading')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    for (final String key in kOverviewKeys) {
      expect(
        find.byKey(ValueKey<String>(key)),
        findsOneWidget,
        reason: '无界高度下加载态概览占位 $key 必须仍然渲染出来',
      );
    }
    expect(tester.takeException(), isNull);
  });
}