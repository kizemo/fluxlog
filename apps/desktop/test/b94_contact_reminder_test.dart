// =============================================================================
// B94 · 联系人纪念日提醒（PC 气泡 + 手机排期）
// =============================================================================
// 覆盖 §5.1：到点弹 PC 气泡且同日只弹一次；`notifyPc=false` / `remindMinute=null`
// / 时刻未到都不弹；原生 reply 非 `OK` 时不进 `_fired`（下次仍尝试）；
// 全程不写 `reminder` 表；Android 未来 7 天排期 id / atMs 正确，非 Android 零调用；
// 2/29 只在闰年窗口内排上。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide ContactEvent;
import 'package:core_domain/core_domain.dart';
import 'package:fluxlog/src/reminders/plan_item_reminder.dart';
import 'package:fluxlog/src/reminders/reminder_scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel pcChannel = MethodChannel('b94.test/pc');
  const MethodChannel mobileChannel = MethodChannel('b94.test/mobile');

  late FluxLogDatabase db;
  late FluxLogRepositories repos;
  late List<MethodCall> pcCalls;
  late List<MethodCall> mobileCalls;

  void installPcMock(String reply) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      return reply;
    });
  }

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b94-contact-reminder');
    pcCalls = <MethodCall>[];
    mobileCalls = <MethodCall>[];
    installPcMock('OK');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mobileChannel, (MethodCall call) async {
      mobileCalls.add(call);
      return 'OK';
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pcChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mobileChannel, null);
    await db.close();
  });

  ReminderScheduler makeScheduler({required DateTime now, bool isAndroid = false}) {
    return ReminderScheduler(
      repos: repos,
      pcChannel: pcChannel,
      mobileChannel: mobileChannel,
      clock: () => now,
      isAndroid: isAndroid,
      // 纯 Dart 层拿不到 BuildContext，事件类型文案由外部注入。
      contactEventLabel: (String eventType) => '生日',
    );
  }

  Future<ContactEvent> seed({
    required String contactKey,
    required int month,
    required int day,
    required bool notifyPc,
    required bool notifyMobile,
    required int? remindMinute,
    String contactName = '张三',
    String eventType = 'birthday',
  }) async {
    await repos.contactEvent.upsertFromContact(
      contactKey: contactKey,
      contactName: contactName,
      eventType: eventType,
      month: month,
      day: day,
    );
    final List<ContactEvent> rows = await repos.contactEvent.listAll();
    final ContactEvent event = rows.firstWhere(
      (ContactEvent e) => e.contactKey == contactKey,
    );
    await repos.contactEvent.setReminder(
      event.id,
      notifyPc: notifyPc,
      notifyMobile: notifyMobile,
      remindMinute: remindMinute,
    );
    final List<ContactEvent> after = await repos.contactEvent.listAll();
    return after.firstWhere((ContactEvent e) => e.id == event.id);
  }

  Map<Object?, Object?> argsOf(MethodCall call) =>
      call.arguments as Map<Object?, Object?>;

  testWidgets('到点弹 PC 气泡，同日只弹一次且不写 reminder 表',
      (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-hit',
      month: 11,
      day: 25,
      notifyPc: true,
      notifyMobile: true,
      remindMinute: 570,
    );
    final ReminderScheduler scheduler =
        makeScheduler(now: DateTime(2026, 11, 25, 10, 0));

    await scheduler.tick();
    expect(pcCalls.length, 1);
    expect(pcCalls.single.method, kPcNotifyBubbleMethod);
    expect(argsOf(pcCalls.single)['title'], '张三·生日');
    expect(argsOf(pcCalls.single)['body'], '09:30');

    // 同一分钟再查一次：去重键 `contact-event:{id}:20261125` 挡住第二次。
    await scheduler.tick();
    expect(pcCalls.length, 1, reason: '同日只弹一次');

    // 纪念日提醒不落 `reminder` 表、也不 markFired。
    final int rowCount = (await db
            .customSelect('SELECT COUNT(*) AS c FROM reminder')
            .getSingle())
        .read<int>('c');
    expect(rowCount, 0);
    expect(event.notifyPc, isTrue);
  });

  testWidgets('未勾 PC / 未设时刻 / 时刻未到都不弹', (WidgetTester tester) async {
    await seed(
      contactKey: 'k-pc-off',
      month: 11,
      day: 25,
      notifyPc: false,
      notifyMobile: true,
      remindMinute: 570,
    );
    await seed(
      contactKey: 'k-no-minute',
      month: 11,
      day: 25,
      notifyPc: true,
      notifyMobile: true,
      remindMinute: null,
      contactName: '李四',
    );
    await seed(
      contactKey: 'k-future',
      month: 11,
      day: 25,
      notifyPc: true,
      notifyMobile: true,
      remindMinute: 23 * 60,
      contactName: '王五',
    );

    final ReminderScheduler scheduler =
        makeScheduler(now: DateTime(2026, 11, 25, 10, 0));
    await scheduler.tick();
    expect(pcCalls, isEmpty);

    // 别的日期不是候选（只查当天月/日）。
    final ReminderScheduler otherDay =
        makeScheduler(now: DateTime(2026, 12, 1, 23, 59));
    await otherDay.tick();
    expect(pcCalls, isEmpty);
  });

  testWidgets('原生 reply 非 OK 时不进 _fired，下次仍重试', (WidgetTester tester) async {
    await seed(
      contactKey: 'k-fail',
      month: 11,
      day: 25,
      notifyPc: true,
      notifyMobile: false,
      remindMinute: 570,
    );
    installPcMock('FAILED');
    final ReminderScheduler scheduler =
        makeScheduler(now: DateTime(2026, 11, 25, 10, 0));

    await scheduler.tick();
    expect(pcCalls.length, 1);
    await scheduler.tick();
    expect(pcCalls.length, 2, reason: '失败不进 _fired，下一次还要试');
  });

  testWidgets('Android 排未来 7 天，id 与 atMs 正确', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-mobile',
      month: 11,
      day: 26,
      notifyPc: false,
      notifyMobile: true,
      remindMinute: 570,
    );
    final ReminderScheduler scheduler = makeScheduler(
      now: DateTime(2026, 11, 25, 10, 0),
      isAndroid: true,
    );

    await scheduler.syncMobileSchedules();
    expect(mobileCalls.length, 2, reason: '先 cancel 再 schedule');
    expect(mobileCalls[0].method, 'cancel');
    expect(mobileCalls[1].method, 'schedule');

    final String expectedId = 'contact-event:${event.id}:20261126';
    expect(argsOf(mobileCalls[0])['id'], expectedId);
    final Map<Object?, Object?> schedule = argsOf(mobileCalls[1]);
    expect(schedule['id'], expectedId);
    expect(
      schedule['atMs'],
      DateTime(2026, 11, 26).millisecondsSinceEpoch + 570 * 60 * 1000,
    );
    expect(schedule['title'], '张三·生日');
    expect(schedule['body'], '09:30');

    // Android 上 PC 分支整体不跑。
    expect(pcCalls, isEmpty);
  });

  testWidgets('非 Android 不碰手机通知通道', (WidgetTester tester) async {
    await seed(
      contactKey: 'k-desktop-only',
      month: 11,
      day: 26,
      notifyPc: true,
      notifyMobile: true,
      remindMinute: 570,
    );
    final ReminderScheduler scheduler =
        makeScheduler(now: DateTime(2026, 11, 25, 10, 0));
    await scheduler.syncMobileSchedules();
    expect(mobileCalls, isEmpty, reason: '桌面端排期零改动');
  });

  testWidgets('2/29 只在闰年窗口内排得上', (WidgetTester tester) async {
    final ContactEvent event = await seed(
      contactKey: 'k-leap',
      month: 2,
      day: 29,
      notifyPc: false,
      notifyMobile: true,
      remindMinute: 570,
      contactName: '闰年',
    );

    // 2027 非闰年：窗口 02-27 .. 03-06 里没有 02-29。
    final ReminderScheduler notLeap = makeScheduler(
      now: DateTime(2027, 2, 27, 10, 0),
      isAndroid: true,
    );
    await notLeap.syncMobileSchedules();
    expect(mobileCalls, isEmpty, reason: '2027 年没有 2 月 29 日');

    // 2028 是闰年：窗口 02-27 .. 03-05 命中 02-29。
    mobileCalls.clear();
    final ReminderScheduler leap = makeScheduler(
      now: DateTime(2028, 2, 27, 10, 0),
      isAndroid: true,
    );
    await leap.syncMobileSchedules();
    expect(mobileCalls.length, 2);
    final Map<Object?, Object?> schedule = argsOf(mobileCalls[1]);
    expect(schedule['id'], 'contact-event:${event.id}:20280229');
    expect(
      schedule['atMs'],
      DateTime(2028, 2, 29).millisecondsSinceEpoch + 570 * 60 * 1000,
    );
  });
}
