// apps/desktop/test/task39_settings_page_test.dart
//
// Task 39 · W3 —— 设置页（B1/B3/B4/B5/B6/B7/B8）。
//
// 纪律：只用**写集内**的文件与既有 provider，不 mock 仓储。
// 真实写入一律落在内存库里（`openInMemoryFluxLogDatabase`），跑完即随
// `db.close` 消失，不碰本机注册表也不碰用户数据目录。
//
// 为什么不真写注册表 / 真建 `.lnk`：那会污染跑测试的那台机器。这里注入
// `_FakeSystem` 只断言「调用序列 + 落库的偏好」，真实落盘验证走
// `reports\task39-w3-autorun-check.ps1`（手工跑一次并还原）。
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/settings_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/theme_tokens.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';
import 'package:fluxlog/src/widgets/timeline/day_grid.dart';
import 'package:fluxlog/src/widgets/timeline/slot_state.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

/// 固定「今天」，让 `DayGrid` 不依赖真实时钟。
const String _today = '2026-11-09';

/// 系统集成的假实现：只记调用，不碰系统。
final class _FakeSystem implements SystemIntegration {
  final List<String> calls = <String>[];
  final List<String> opened = <String>[];

  /// 注册表里「开机启动」的读回值（`null` = 没写）。
  String? bootValue;

  bool bootOk = true;
  bool shortcutOk = true;

  @override
  String executablePath() => r'C:\fake\fluxlog.exe';

  @override
  Future<bool> setLaunchOnBoot(bool enabled) async {
    calls.add('setLaunchOnBoot($enabled)');
    if (bootOk) {
      bootValue = enabled ? r'"C:\fake\fluxlog.exe"' : null;
    }
    return bootOk;
  }

  @override
  Future<String?> readLaunchOnBoot() async {
    calls.add('readLaunchOnBoot');
    return bootValue;
  }

  @override
  Future<bool> createDesktopShortcut() async {
    calls.add('createDesktopShortcut');
    return shortcutOk;
  }

  @override
  Future<bool> openUrl(String url) async {
    opened.add(url);
    return true;
  }
}

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos, this.system);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final _FakeSystem system;

  static _Harness create({List<Override> extra = const <Override>[]}) {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'task39-settings-test');
    final system = _FakeSystem();
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
        systemIntegrationProvider.overrideWithValue(system),
        ...extra,
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos, system);
  }

  Future<void> mount(WidgetTester tester, Widget child) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(child),
      ),
    );
  }
}

/// 设置页是壳内内容体（没有自己的 `Scaffold`），测试里给它一个滚动视口。
Widget _settingsHost() {
  return const MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: SettingsPage()),
    ),
  );
}

void _useTallSurface(WidgetTester tester) {
  // 视口给足：本页是竖排长表，默认 800x600 会让下半截落在视口外，
  // `tap` 就变成「点不到」而不是「点错了」。
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库写入 / 重建回来。
///
/// 不用 `pumpAndSettle`：drift 的流订阅会让它永远等不到「没有待处理帧」。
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

  testWidgets('B1/B3/B75 设置页六个标签与全部控件都在', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    expect(find.byKey(_key('settings-page')), findsOneWidget);

    // B75：内容区拆成六个标签，标签栏必须常驻。
    for (final String key in <String>[
      'settings-tabs',
      'settings-tab-appearance',
      'settings-tab-system',
      'settings-tab-plan',
      'settings-tab-other',
      'settings-tab-snapshots',
      // B76：同步标签（同步页并入设置后新增）。
      'settings-tab-sync',
      'settings-tab-about',
    ]) {
      expect(find.byKey(_key(key)), findsOneWidget, reason: '缺少标签 $key');
    }

    // 默认落在「外观」；未激活标签的内容不建出来（条件渲染，不是
    // IndexedStack），否则隐藏标签的 initState 会照样跑。
    expect(find.byKey(_key('settings-theme-system')), findsOneWidget);
    expect(find.byKey(_key('settings-launch-on-boot')), findsNothing);

    for (final String key in <String>[
      'settings-theme-system',
      'settings-theme-light',
      'settings-theme-dark',
      'settings-lang-zh',
      'settings-lang-en',
    ]) {
      expect(find.byKey(_key(key)), findsOneWidget, reason: '外观标签缺少控件 $key');
    }

    // 系统集成
    await tester.tap(find.byKey(_key('settings-tab-system')));
    await _settle(tester);
    for (final String key in <String>[
      'settings-launch-on-boot',
      'settings-shortcut-button',
      'settings-executable-path',
    ]) {
      expect(find.byKey(_key(key)), findsOneWidget, reason: '系统标签缺少控件 $key');
    }
    // 可执行文件路径来自注入的系统集成，不是猜的。
    expect(
      tester.widget<Text>(find.byKey(_key('settings-executable-path'))).data,
      '${zh.executablePath}  ${r'C:\fake\fluxlog.exe'}',
    );

    // 计划窗口
    await tester.tap(find.byKey(_key('settings-tab-plan')));
    await _settle(tester);
    for (final String key in <String>[
      'settings-plan-start',
      'settings-plan-end',
      'settings-plan-window-hint',
    ]) {
      expect(find.byKey(_key(key)), findsOneWidget, reason: '计划标签缺少控件 $key');
    }

    // 其它
    await tester.tap(find.byKey(_key('settings-tab-other')));
    await _settle(tester);
    for (final String key in <String>[
      'settings-density-compact',
      'settings-density-comfortable',
      'settings-density-roomy',
      'settings-priority-quadrant',
      'settings-priority-abc',
      'settings-reset-button',
      'settings-open-about',
    ]) {
      expect(find.byKey(_key(key)), findsOneWidget, reason: '其它标签缺少控件 $key');
    }
  });

  testWidgets('B4 主题档落库，并真的把 MaterialApp.themeMode 切过去',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    // 这里必须走 `FluxLogApp`：`themeMode` 只在那一层生效，
    // 单独 pump 设置页只能证明「写库」而不能证明「界面真的换了」。
    await h.mount(
      tester,
      const FluxLogApp(
        home: Scaffold(body: SingleChildScrollView(child: SettingsPage())),
      ),
    );
    await _settle(tester);

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
      reason: '默认档应为浅色（AppPreferences.defaults）',
    );

    await tester.tap(find.byKey(_key('settings-theme-dark')));
    await _settle(tester);

    expect(await h.repos.settings.get(settingsKeyThemeMode), 'dark');
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });

  testWidgets('B14-D6 配色档落库：重建 provider 容器后仍是 AppAccent.green', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    // 正例控制：默认档是墨档（= 出厂观感）。
    expect(
      h.container.read(currentPreferencesProvider).accent,
      AppAccent.ink,
      reason: '默认配色应为墨档（AppPreferences.defaults）',
    );

    await tester.tap(find.byKey(_key('settings-accent-green')));
    await _settle(tester);
    expect(await h.repos.settings.get(settingsKeyAccent), 'green');

    // D6：跨容器重建 —— 新容器不共享任何内存态，只共享同一个库；
    // 能读回 green 才说明是**落库**，而不是留在某个 provider 的内存里。
    final ProviderContainer fresh = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(h.container.read(databaseProvider)),
        todayProvider.overrideWithValue(_today),
      ],
    );
    addTearDown(fresh.dispose);
    final AppPreferences? persisted = await tester.runAsync<AppPreferences>(
      () => fresh.read(appPreferencesProvider.future),
    );
    expect(
      persisted?.accent,
      AppAccent.green,
      reason: '配色必须真落库：重建容器后读回的仍是 green（D6）',
    );
  });

  testWidgets('B5 语言档落库，界面文案整体换成英文', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    expect(find.text(zh.settingsTitle), findsOneWidget);

    await tester.tap(find.byKey(_key('settings-lang-en')));
    await _settle(tester);

    expect(await h.repos.settings.get(settingsKeyLocale), 'en');
    expect(find.text(en.settingsTitle), findsOneWidget);
    expect(find.text(zh.settingsTitle), findsNothing);
  });

  testWidgets('B6 开机启动：先动系统、成功才写偏好', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);
    // B75：系统集成在自己的标签下。
    await tester.tap(find.byKey(_key('settings-tab-system')));
    await _settle(tester);

    // 首帧后读过注册表，开关才可操作。
    expect(h.system.calls, contains('readLaunchOnBoot'));

    await tester.tap(find.byKey(_key('settings-launch-on-boot')));
    await _settle(tester);

    expect(h.system.calls, contains('setLaunchOnBoot(true)'));
    expect(await h.repos.settings.get(settingsKeyLaunchOnBoot), '1');
  });

  testWidgets('B6 开机启动失败：不写偏好，给失败文案', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    h.system.bootOk = false;
    await h.mount(tester, _settingsHost());
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-tab-system')));
    await _settle(tester);

    await tester.tap(find.byKey(_key('settings-launch-on-boot')));
    await _settle(tester);

    expect(h.system.calls, contains('setLaunchOnBoot(true)'));
    expect(await h.repos.settings.get(settingsKeyLaunchOnBoot), isNull);
    expect(
      tester.widget<Text>(find.byKey(_key('settings-status'))).data,
      zh.operationFailed,
    );
  });

  testWidgets('B7 桌面快捷方式：点一下就调系统集成并给成功文案',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    await tester.tap(find.byKey(_key('settings-tab-system')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-shortcut-button')));
    await _settle(tester);

    expect(h.system.calls, contains('createDesktopShortcut'));
    expect(
      tester.widget<Text>(find.byKey(_key('settings-status'))).data,
      zh.shortcutCreated,
    );
  });

  testWidgets('B8 计划起止下拉真的落库', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    await tester.tap(find.byKey(_key('settings-tab-plan')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-plan-end')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-hour-option-18')));
    await _settle(tester);

    expect(await h.repos.settings.get(settingsKeyDailyEndHour), '18');
    // 起止同属一个窗口，写终点时起点按当前值一并落库（默认 6），不是「不写」。
    expect(await h.repos.settings.get(settingsKeyDailyStartHour), '6');
  });

  testWidgets('B8 计划窗口驱动网格高度与刻度行数', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness win = _Harness.create(
      extra: <Override>[
        dayWindowProvider.overrideWith(
          (ref) => const DayWindow(startHour: 9, endHour: 18),
        ),
      ],
    );
    await win.mount(
      tester,
      const MaterialApp(home: Scaffold(body: DayGrid(date: _today))),
    );
    await _settle(tester);

    // 9..18 ⇒ 9 行；高度必须逐像素等于 rows × kHourRowHeight。
    expect(
      tester.getSize(find.byKey(_key('day-grid-ruler'))).height,
      9 * kHourRowHeight,
    );
    expect(find.byKey(_key('day-grid-hour-9')), findsOneWidget);
    expect(find.byKey(_key('day-grid-hour-17')), findsOneWidget);
    expect(find.byKey(_key('day-grid-hour-18')), findsNothing);
    expect(find.byKey(_key('day-grid-hour-8')), findsNothing);
  });

  testWidgets('B8 默认窗口保持参数化之前的逐像素高度（792 = 18 × 44）',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(
      tester,
      const MaterialApp(home: Scaffold(body: DayGrid(date: _today))),
    );
    await _settle(tester);

    expect(
      tester.getSize(find.byKey(_key('day-grid-ruler'))).height,
      kGridHeight,
    );
    expect(kGridHeight, kGridRows * kHourRowHeight);
    expect(find.byKey(_key('day-grid-hour-6')), findsOneWidget);
    expect(find.byKey(_key('day-grid-hour-23')), findsOneWidget);
  });

  testWidgets('恢复默认：确认后偏好回到出厂值', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    await tester.tap(find.byKey(_key('settings-theme-dark')));
    await _settle(tester);
    expect(await h.repos.settings.get(settingsKeyThemeMode), 'dark');

    // B75：「恢复默认」在「其它」标签下；反馈行在条件块之外，切了标签也看得到。
    await tester.tap(find.byKey(_key('settings-tab-other')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-reset-button')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-reset-confirm')));
    await _settle(tester);

    expect(await h.repos.settings.get(settingsKeyThemeMode), 'light');
    expect(
      tester.widget<Text>(find.byKey(_key('settings-status'))).data,
      zh.resetDone,
    );
  });

  // ---------------- B75：设置页标签化（判别性回归） ----------------

  testWidgets('B75 默认标签是外观，其它标签内容不预先构建',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    await h.mount(tester, _settingsHost());
    await _settle(tester);

    // 标签栏常驻，默认选中「外观」。
    expect(find.byKey(_key('settings-tabs')), findsOneWidget);
    expect(find.byKey(_key('settings-theme-system')), findsOneWidget);
    expect(find.byKey(_key('settings-lang-zh')), findsOneWidget);
    // 条件渲染而非 IndexedStack：未激活标签的控件根本不存在（连 initState 都不跑）。
    expect(find.byKey(_key('settings-launch-on-boot')), findsNothing);
    expect(find.byKey(_key('settings-density-compact')), findsNothing);
    expect(find.byKey(_key('about-page')), findsNothing);
  });

  testWidgets('B75 壳内切到关于后左导航仍在，且能切回外观',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    // 挂真壳：左导航（`NavRail`）只有壳里才有，这是「不再是死路」的判据。
    await h.mount(
      tester,
      const MaterialApp(home: ShellHost(initialNavId: 'settings')),
    );
    await _settle(tester);

    expect(find.byType(NavRail), findsOneWidget);
    expect(find.byKey(_key('settings-tabs')), findsOneWidget);
    expect(find.byKey(_key('about-page')), findsNothing);

    await tester.tap(find.byKey(_key('settings-tab-other')));
    await _settle(tester);
    await tester.tap(find.byKey(_key('settings-open-about')));
    await _settle(tester);

    // 关于页在壳内渲出来，左导航没被顶掉 —— 旧实现就死在这里。
    expect(find.byKey(_key('about-page')), findsOneWidget);
    expect(find.byType(NavRail), findsOneWidget);

    // 进来还能出去：切回外观标签，关于页消失。
    await tester.tap(find.byKey(_key('settings-tab-appearance')));
    await _settle(tester);
    expect(find.byKey(_key('about-page')), findsNothing);
    expect(find.byKey(_key('settings-theme-system')), findsOneWidget);
  });

  testWidgets('B75 /about 深链落点是壳内设置页的关于标签',
      (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness h = _Harness.create();
    // 走真 `FluxLogApp`：`/about` 只注册在它的 `routes` 里。
    await h.mount(tester, const FluxLogApp());
    await _settle(tester);

    expect(find.byKey(_key('about-page')), findsNothing);

    final BuildContext ctx = tester.element(find.byType(ShellHost).first);
    Navigator.of(ctx).pushNamed('/about');
    await _settle(tester);

    // 落点是「壳内设置页 + 关于标签」，不是壳外裸 Scaffold。
    expect(find.byKey(_key('settings-page')), findsOneWidget);
    expect(find.byKey(_key('settings-tabs')), findsOneWidget);
    expect(find.byKey(_key('about-page')), findsOneWidget);
    expect(find.byType(NavRail), findsWidgets);
  });
}
