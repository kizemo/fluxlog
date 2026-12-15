// =============================================================================
// B94 · 移动端「联系人纪念日」与「节日设置」两页
// =============================================================================
// 覆盖 §5.1：`parseReminderMinute` 边界；通讯录导入按行校验（坏行跳过、好行落库
// 并带上 year）；权限拒绝 / 原生未实现各有独立文案；节日页勾选写库、重勾清回。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide ContactEvent;
import 'package:core_domain/core_domain.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/mobile/contacts_page.dart';
import 'package:fluxlog/src/mobile/festival_settings_page.dart';
import 'package:fluxlog/src/mobile/mobile_strings.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FluxLogDatabase db;
  late FluxLogRepositories repos;
  late List<MethodCall> contactCalls;

  final AppLocalizations zh = AppLocalizations.zh;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b94-mobile-contacts');
    contactCalls = <MethodCall>[];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kContactsChannel, null);
    await db.close();
  });

  void installContactsMock(Object? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(kContactsChannel, (MethodCall call) async {
      contactCalls.add(call);
      return handler(call);
    });
  }

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    // 移动页在 600 高的默认视口里会溢出，按手机比例给足高度。
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      l10nScope(
        ProviderScope(
          overrides: <Override>[
            repositoriesProvider.overrideWithValue(repos),
            todayProvider.overrideWithValue('2026-11-25'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: page,
          ),
        ),
        language: AppLanguage.zh,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapImport(WidgetTester tester) async {
    final Finder button = find.byKey(
      const ValueKey<String>('mobile-contacts-import'),
    );
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  test('parseReminderMinute 边界', () {
    expect(parseReminderMinute('09:30'), 570);
    expect(parseReminderMinute('00:00'), 0);
    expect(parseReminderMinute('23:59'), 1439);
    expect(parseReminderMinute('24:00'), isNull);
    expect(parseReminderMinute('9:5'), isNull);
    expect(parseReminderMinute('abc'), isNull);
  });

  testWidgets('导入跳过坏行，只落合法行并带上年份', (WidgetTester tester) async {
    installContactsMock((MethodCall call) {
      if (call.method != 'readEvents') {
        return null;
      }
      return <Object?>[
        <Object?, Object?>{
          'contactKey': 'c1',
          'contactName': '张三',
          'eventType': 'birthday',
          'month': 5,
          'day': 1,
          'year': 1990,
        },
        // 名字为空 ⇒ 坏行。
        <Object?, Object?>{
          'contactKey': 'c2',
          'contactName': '',
          'eventType': 'birthday',
          'month': 6,
          'day': 2,
        },
        // 月份越界 ⇒ 坏行。
        <Object?, Object?>{
          'contactKey': 'c3',
          'contactName': '李四',
          'eventType': 'anniversary',
          'month': 13,
          'day': 3,
        },
        <Object?, Object?>{
          'contactKey': 'c4',
          'contactName': '王五',
          'eventType': 'anniversary',
          'month': 12,
          'day': 24,
          'year': 2015,
        },
      ];
    });

    await pumpPage(tester, const MobileContactsPage());
    expect(
      find.byKey(const ValueKey<String>('mobile-contacts-empty')),
      findsOneWidget,
    );

    await tapImport(tester);
    expect(contactCalls.single.method, 'readEvents');

    final List<ContactEvent> rows = await repos.contactEvent.listAll();
    expect(rows.length, 2);
    expect(
      rows.map((ContactEvent e) => e.contactName).toSet(),
      <String>{'张三', '王五'},
    );
    expect(
      rows.firstWhere((ContactEvent e) => e.contactName == '张三').year,
      1990,
    );
    expect(
      rows.firstWhere((ContactEvent e) => e.contactName == '王五').year,
      2015,
    );
    expect(
      find.text(zh.mobileContactsImported(2)),
      findsOneWidget,
      reason: '导入条数写进提示文案',
    );
    expect(
      find.byKey(const ValueKey<String>('mobile-contacts-empty')),
      findsNothing,
    );
  });

  testWidgets('权限被拒绝给专门文案', (WidgetTester tester) async {
    installContactsMock((MethodCall call) {
      throw PlatformException(code: 'permission_denied');
    });

    await pumpPage(tester, const MobileContactsPage());
    await tapImport(tester);

    expect(find.text(zh.mobileContactsPermissionDenied), findsOneWidget);
    expect((await repos.contactEvent.listAll()), isEmpty);
  });

  testWidgets('原生未实现给「不支持」文案', (WidgetTester tester) async {
    // 桩抛 `MissingPluginException`，即桌面端 / 旧安装包的真实表现（通道没注册）。
    // 不能靠「不装 handler」来模拟：测试环境里没有 mock handler 时
    // `invokeMethod` 的 future 会一直悬挂（按钮卡在「正在导入…」），并不抛异常。
    installContactsMock((MethodCall call) {
      throw MissingPluginException('No implementation found for ${call.method}');
    });
    await pumpPage(tester, const MobileContactsPage());
    await tapImport(tester);

    expect(find.text(zh.mobileContactsUnsupported), findsOneWidget);
    expect((await repos.contactEvent.listAll()), isEmpty);
  });

  testWidgets('节日页勾选写库，重勾清回', (WidgetTester tester) async {
    await pumpPage(tester, const MobileFestivalSettingsPage());
    expect(
      find.byKey(const ValueKey<String>('mobile-festival-list')),
      findsOneWidget,
    );
    expect(await repos.festivalPref.disabledKeys(), isEmpty);

    final Finder toggle = find.byKey(
      const ValueKey<String>('mobile-festival-toggle-new_year'),
    );
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await repos.festivalPref.disabledKeys(), contains('new_year'));

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await repos.festivalPref.disabledKeys(), isEmpty);
  });
}
