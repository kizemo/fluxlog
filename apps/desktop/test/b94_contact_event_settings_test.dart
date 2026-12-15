// =============================================================================
// B94 · 桌面设置页「联系人纪念日」面板
// =============================================================================
// 覆盖 §5.1：列表按「月 → 日 → 名」排序；空库给导入提示而非新增按钮；
// PC / 手机开关分别落库；`HH:mm` 合法落库成分钟数；非法值只标红不写库；
// 「不提醒」按钮把时刻清回 null。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide ContactEvent;
import 'package:core_domain/core_domain.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/contact_event_settings_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b94-contact-settings');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpPanel(WidgetTester tester) async {
    // 面板总高会超过默认 600 视口，把视口放大避免 tap 命中失败与 RenderFlex 溢出。
    tester.view.physicalSize = const Size(1000, 2000);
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
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ContactEventSettingsPanel(),
              ),
            ),
          ),
        ),
        language: AppLanguage.zh,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<ContactEvent> seed({
    required String contactKey,
    required String contactName,
    required String eventType,
    required int month,
    required int day,
    int? year,
  }) async {
    await repos.contactEvent.upsertFromContact(
      contactKey: contactKey,
      contactName: contactName,
      eventType: eventType,
      month: month,
      day: day,
      year: year,
    );
    final List<ContactEvent> rows = await repos.contactEvent.listAll();
    return rows.firstWhere((ContactEvent e) => e.contactKey == contactKey);
  }

  testWidgets('空库给导入提示，不给新增入口', (WidgetTester tester) async {
    await pumpPanel(tester);

    expect(
      find.byKey(const ValueKey<String>('contact-event-settings-panel')),
      findsOneWidget,
    );
    expect(
      find.text(AppLocalizations.zh.settingsContactsImportHint),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('contact-event-empty')),
      findsOneWidget,
    );
    // 只读不建：没有任何「新增」按钮。
    expect(find.byType(TextButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('列表按 月 → 日 → 名 排序', (WidgetTester tester) async {
    await seed(
      contactKey: 'k-z',
      contactName: '张三',
      eventType: 'birthday',
      month: 12,
      day: 25,
    );
    await seed(
      contactKey: 'k-l',
      contactName: '李四',
      eventType: 'anniversary',
      month: 3,
      day: 5,
    );
    await seed(
      contactKey: 'k-w',
      contactName: '王五',
      eventType: 'birthday',
      month: 3,
      day: 5,
    );
    await pumpPanel(tester);

    final List<ContactEvent> rows = await repos.contactEvent.listAll();
    expect(rows.length, 3);
    final List<ContactEvent> expected = <ContactEvent>[...rows]
      ..sort((ContactEvent a, ContactEvent b) {
        if (a.month != b.month) {
          return a.month.compareTo(b.month);
        }
        if (a.day != b.day) {
          return a.day.compareTo(b.day);
        }
        return a.contactName.compareTo(b.contactName);
      });

    // 「李」U+674E < 「王」U+738B ⇒ 同月同日时按名字升序。
    expect(expected.first.contactName, '李四');
    expect(expected.last.contactName, '张三');

    double previousTop = double.negativeInfinity;
    for (final ContactEvent event in expected) {
      final Finder row = find.byKey(
        ValueKey<String>('contact-event-row-${event.id}'),
      );
      expect(row, findsOneWidget, reason: event.contactKey);
      final double top = tester.getTopLeft(row).dy;
      expect(top, greaterThan(previousTop), reason: event.contactKey);
      previousTop = top;
    }

    // 行内文案：`名称·类型` + `MM-DD`。
    expect(find.text('李四·${AppLocalizations.zh.contactEventTypeLabel('anniversary')}'), findsOneWidget);
    expect(find.text('03-05'), findsNWidgets(2));
    expect(find.text('12-25'), findsOneWidget);
  });

  testWidgets('PC / 手机开关分别落库', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-one',
      contactName: '张三',
      eventType: 'birthday',
      month: 11,
      day: 25,
    );
    await pumpPanel(tester);

    final Finder pc = find.byKey(
      ValueKey<String>('contact-remind-pc-${event.id}'),
    );
    final Finder mobile = find.byKey(
      ValueKey<String>('contact-remind-mobile-${event.id}'),
    );
    expect(pc, findsOneWidget);
    expect(mobile, findsOneWidget);

    final ContactEvent before = (await repos.contactEvent.listAll()).single;
    await tester.ensureVisible(pc);
    await tester.tap(pc);
    await tester.pumpAndSettle();
    final ContactEvent afterPc = (await repos.contactEvent.listAll()).single;
    expect(afterPc.notifyPc, !before.notifyPc, reason: 'PC 开关必须翻转');
    expect(afterPc.notifyMobile, before.notifyMobile, reason: '手机开关不跟着动');

    await tester.ensureVisible(mobile);
    await tester.tap(mobile);
    await tester.pumpAndSettle();
    final ContactEvent afterMobile = (await repos.contactEvent.listAll()).single;
    expect(afterMobile.notifyMobile, !before.notifyMobile);
    expect(afterMobile.notifyPc, afterPc.notifyPc, reason: 'PC 开关不跟着动');
  });

  testWidgets('HH:mm 回车落库成分钟数', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-time',
      contactName: '张三',
      eventType: 'birthday',
      month: 11,
      day: 25,
    );
    await pumpPanel(tester);

    final Finder field = find.byKey(
      ValueKey<String>('contact-remind-time-${event.id}'),
    );
    expect(field, findsOneWidget);
    await tester.enterText(field, '09:30');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect((await repos.contactEvent.listAll()).single.remindMinute, 570);
    expect(
      find.byKey(ValueKey<String>('contact-remind-error-${event.id}')),
      findsNothing,
    );

    // 00:00 是合法的「零点整」，不能被当成空值。
    await tester.enterText(field, '00:00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await repos.contactEvent.listAll()).single.remindMinute, 0);
  });

  testWidgets('非法时刻只标红、不写库', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-bad',
      contactName: '张三',
      eventType: 'birthday',
      month: 11,
      day: 25,
    );
    await repos.contactEvent.setReminder(
      event.id,
      notifyPc: event.notifyPc,
      notifyMobile: event.notifyMobile,
      remindMinute: 570,
    );
    await pumpPanel(tester);

    final Finder field = find.byKey(
      ValueKey<String>('contact-remind-time-${event.id}'),
    );
    final Finder error = find.byKey(
      ValueKey<String>('contact-remind-error-${event.id}'),
    );

    for (final String bad in <String>['24:00', '9:5']) {
      await tester.enterText(field, bad);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(error, findsOneWidget, reason: bad);
      expect(
        (await repos.contactEvent.listAll()).single.remindMinute,
        570,
        reason: '非法值 $bad 不许落库',
      );
    }

    // 合法值要能把红字清掉。
    await tester.enterText(field, '23:59');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect((await repos.contactEvent.listAll()).single.remindMinute, 1439);
  });

  testWidgets('「不提醒」按钮把时刻清回 null', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-off',
      contactName: '张三',
      eventType: 'birthday',
      month: 11,
      day: 25,
    );
    await repos.contactEvent.setReminder(
      event.id,
      notifyPc: event.notifyPc,
      notifyMobile: event.notifyMobile,
      remindMinute: 570,
    );
    await pumpPanel(tester);

    final Finder off = find.byKey(
      ValueKey<String>('contact-remind-off-${event.id}'),
    );
    expect(off, findsOneWidget);
    expect(find.text('09:30'), findsOneWidget);

    await tester.ensureVisible(off);
    await tester.tap(off);
    await tester.pumpAndSettle();

    expect((await repos.contactEvent.listAll()).single.remindMinute, isNull);
    final TextField field = tester.widget<TextField>(
      find.byKey(ValueKey<String>('contact-remind-time-${event.id}')),
    );
    expect(field.controller?.text, isEmpty);
  });
}
