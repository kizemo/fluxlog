// =============================================================================
// B76 · W1 —— 同步页并入设置 + WebDAV 配置帮助弹框
// =============================================================================
// 判别性（对应派工书 §5 四项）：
//  * 设置页新增「同步」标签，点它渲染的是 `SyncPage` 本体（根 key `sync-page`）；
//  * 旧导航 id `'sync'` 改成落「设置页 + 同步标签」（深链语义），不再有独立页；
//  * 左导航只剩九项、不含「同步」，中英两态一致；
//  * WebDAV 配置区多一颗「帮助」按钮，弹框里有三栏说明、坚果云官网链接
//    （走 `systemIntegrationProvider.openUrl`）与附图。
//
// 纪律：只用写集内文件 + 既有 provider，不 mock 仓储；库一律内存库。
// 不真开浏览器：`_FakeSystem` 只把 URL 记进 `opened`。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/settings_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';
import 'package:fluxlog/src/widgets/sync_webdav_help_dialog.dart';

import 'l10n_harness.dart';

/// 固定「今天」：设置页里的既有控件会读它。
const String _today = '2026-11-09';

/// 系统集成的假实现：只记调用，不碰系统（尤其不真开浏览器）。
final class _FakeSystem implements SystemIntegration {
  final List<String> calls = <String>[];
  final List<String> opened = <String>[];

  @override
  String executablePath() => r'C:\fake\fluxlog.exe';

  @override
  Future<bool> setLaunchOnBoot(bool enabled) async {
    calls.add('setLaunchOnBoot($enabled)');
    return true;
  }

  @override
  Future<String?> readLaunchOnBoot() async {
    calls.add('readLaunchOnBoot');
    return null;
  }

  @override
  Future<bool> createDesktopShortcut() async {
    calls.add('createDesktopShortcut');
    return true;
  }

  @override
  Future<bool> openUrl(String url) async {
    opened.add(url);
    return true;
  }
}

/// 内存真库 + 真仓储 + 固定今天 + 假系统集成。
final class _Harness {
  _Harness._(this.container, this.system);

  final ProviderContainer container;
  final _FakeSystem system;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b76-sync-in-settings-test',
    );
    final _FakeSystem system = _FakeSystem();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
        systemIntegrationProvider.overrideWithValue(system),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, system);
  }

  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    AppLanguage language = AppLanguage.zh,
  }) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(child, language: language),
      ),
    );
  }
}

/// 设置页是壳内内容体（无自建 `Scaffold`），测试里给它一个滚动视口。
Widget _settingsHost({String initialTab = 'appearance'}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SettingsPage(initialTab: initialTab),
      ),
    ),
  );
}

void _useTallSurface(WidgetTester tester) {
  // 设置页是竖排长表：默认 800x600 会让下半截落在视口外。
  tester.view.physicalSize = const Size(1400, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库读写 / 重建回来。
///
/// 不用 `pumpAndSettle`：drift 的流订阅让它永远等不到「没有待处理帧」。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

ValueKey<String> _key(String value) => ValueKey<String>(value);

void main() {
  final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
  final AppLocalizations en = AppLocalizations.forLanguage(AppLanguage.en);

  group('B76 同步页并入设置', () {
    testWidgets('设置页有「同步」标签，点它就渲染 SyncPage 本体（根 key sync-page）',
        (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness h = _Harness.create();
      await h.mount(tester, _settingsHost());
      await tester.pump();

      // 默认落在「外观」标签 ⇒ 同步页不该已经被渲染。
      expect(
        find.byKey(_key('settings-tab-sync')),
        findsOneWidget,
        reason: '设置页要有「同步」标签',
      );
      expect(
        find.byKey(_key('sync-page')),
        findsNothing,
        reason: '默认标签不是同步，同步页不该先渲染出来',
      );

      await tester.tap(find.byKey(_key('settings-tab-sync')));
      await _settle(tester);

      expect(
        find.byKey(_key('sync-page')),
        findsOneWidget,
        reason: '点「同步」标签 ⇒ 渲染的是同步页本体',
      );
      // 同步页既有 key 一个不少（并入不是重写）。
      expect(find.byKey(_key('sync-channel-switch')), findsOneWidget);
      expect(find.byKey(_key('sync-display-name')), findsOneWidget);
    });

    testWidgets('标签文案走 l10n：中文「同步」、英文 Sync', (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness h = _Harness.create();
      await h.mount(tester, _settingsHost());
      await _settle(tester);

      expect(find.text(zh.syncTitle), findsOneWidget);

      // 语言档是**落库驱动**的（页面读 `appLocalizationsProvider`，不读
      // `L10nScope`）⇒ 用真实的语言档开关切过去，别指望包一层 scope 就变。
      await tester.tap(find.byKey(_key('settings-lang-en')));
      await _settle(tester);

      expect(
        find.text(en.syncTitle),
        findsOneWidget,
        reason: '英文态标签文案取 l10n，不是硬编码中文',
      );
      expect(
        find.text(zh.syncTitle),
        findsNothing,
        reason: '英文态不该出现中文「同步」',
      );
    });

    testWidgets('旧导航 id「sync」落成「设置页 + 同步标签」（深链语义）',
        (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness h = _Harness.create();
      await h.mount(tester, _settingsHost(initialTab: 'sync'));
      // 同步页在加载态也打了根 key ⇒ 不必等异步读完。
      await tester.pump();

      expect(
        find.byKey(_key('sync-page')),
        findsOneWidget,
        reason: 'initialTab: sync ⇒ 一进来就是同步标签',
      );
      expect(find.byKey(_key('settings-tabs')), findsOneWidget);

      await _settle(tester);
      expect(find.byKey(_key('sync-page')), findsOneWidget);
    });
  });

  group('B76 左导航不再有独立「同步」', () {
    test('常量与运行期清单都是九项、都不含 sync（中英一致）', () {
      final List<String> constIds =
          kShellNavItems.map((ShellNavItem i) => i.id).toList();
      final List<String> zhIds =
          shellNavItemsFor(zh).map((ShellNavItem i) => i.id).toList();
      final List<String> enIds =
          shellNavItemsFor(en).map((ShellNavItem i) => i.id).toList();

      expect(constIds, hasLength(9));
      expect(zhIds, hasLength(9));
      expect(enIds, hasLength(9));
      expect(constIds, isNot(contains('sync')));
      expect(zhIds, isNot(contains('sync')));
      expect(enIds, isNot(contains('sync')));
      // 末项仍是「心态」（B42 起的位置，不许因删项而整体漂移）。
      expect(zhIds.last, 'mood');
      expect(enIds.last, 'mood');
      expect(zhIds, enIds, reason: '中英两态的 id 序列必须一致');
    });
  });

  group('B76 WebDAV 配置帮助', () {
    testWidgets('「帮助」按钮弹框：三栏说明 + 坚果云链接可点 + 附图',
        (WidgetTester tester) async {
      _useTallSurface(tester);
      final _Harness h = _Harness.create();
      await h.mount(tester, _settingsHost(initialTab: 'sync'));
      await _settle(tester);

      // 帮助按钮只在 WebDAV 通道下出现 ⇒ 先切通道。
      await tester.tap(find.text(zh.syncChannelWebDav));
      await _settle(tester);

      final Finder help = find.byKey(_key('sync-webdav-help'));
      expect(
        help,
        findsOneWidget,
        reason: 'WebDAV 配置区要有「帮助」按钮',
      );

      await tester.tap(help);
      await _settle(tester);

      expect(find.byKey(_key('sync-webdav-help-dialog')), findsOneWidget);
      expect(find.text(zh.syncWebDavHelpTitle), findsOneWidget);
      expect(
        find.text(zh.syncWebDavHelpJianguoyun),
        findsOneWidget,
        reason: '弹框里要有「还没有网盘？坚果云…」这句',
      );
      expect(
        find.text(zh.syncWebDavHelpImageCaption),
        findsOneWidget,
        reason: '附图要有说明文字（图拿不到也不至于无从下手）',
      );
      expect(
        find.byKey(_key('sync-webdav-help-image')),
        findsOneWidget,
        reason: '弹框里要内嵌附图',
      );
      expect(
        find.textContaining('https://www.jianguoyun.com/'),
        findsWidgets,
        reason: '坚果云链接要可见（可点按钮文案里就带着 URL）',
      );

      // 点链接 ⇒ 走系统集成打开官网，不新增依赖、不真弹浏览器。
      await tester.tap(find.byKey(_key('sync-webdav-help-link')));
      await tester.pump();
      expect(h.system.opened, contains(kWebDavHelpUrl));

      // 关掉弹框，页面还在（不炸子树）。
      await tester.tap(find.byKey(_key('sync-webdav-help-close')));
      await _settle(tester);
      expect(find.byKey(_key('sync-webdav-help-dialog')), findsNothing);
      expect(find.byKey(_key('sync-page')), findsOneWidget);
    });
  });
}
