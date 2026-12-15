// =============================================================================
// B79 · 提醒调度器 / 提醒时刻折算的单元测试
// =============================================================================
// 判据（派工书 §3.5 / §3.6 / §7）：
//   ① 到点且勾了 PC ⇒ 走 `bubble` 一次，成功后不再重复；
//   ② 原生缺失（`MissingPluginException`）不冒泡，且本进程内只尝试一次；
//   ③ 只勾手机 ⇒ 不碰 PC 通道；
//   ④ 桌面端 `syncMobileSchedules` 零调用；
//   ⑤ Android 端按「cancel → schedule」逐字下发，参数与库内一致；
//   ⑥ `remindAtMillis` / `hhmmOf` 纯函数口径。
//
// B79 缺陷修复（PC 气泡静默失败）的判据 —— 只有字面 "OK" 才算送达：
//   ⑦ reply == "OK"                    ⇒ 写 `last_fired_at`、进 `_fired`；
//   ⑧ reply == "ERR:shell_notify_icon" ⇒ **不**写 `last_fired_at`、下一 tick 重试；
//   ⑨ reply == null                    ⇒ **不**写 `last_fired_at`、下一 tick 重试；
//   ⑩ 抛 `PlatformException`（原生 `result->Error`）⇒ **不**写 `last_fired_at`、重试。
//
// 两个通道都用 mock handler 拦截，不依赖任何原生实现。
// =============================================================================

// `hide remindAtMillis`：B90 起 `core_data` 也导出了同名函数（口径一致，
// 见 `support.dart`），与下面 `reminder_time.dart` 的同名函数冲突。
// 本测试测的是 desktop 侧 B79 契约，故隐藏仓储层那份。
import 'package:core_data/core_data.dart' hide remindAtMillis;
import 'package:core_db/core_db.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fluxlog/src/reminders/reminder_scheduler.dart';
import 'package:fluxlog/src/reminders/reminder_time.dart';

/// 测试专用通道名：与生产通道隔离，避免误命中真实 handler。
const MethodChannel _pcChannel = MethodChannel('test/b79-pc-notify');
const MethodChannel _mobileChannel = MethodChannel('test/b79-mobile-notify');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> pcCalls;
  late List<MethodCall> mobileCalls;

  setUp(() {
    pcCalls = <MethodCall>[];
    mobileCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      // 原生投递成功的唯一凭据是字面 "OK"（见 B79 C1/C2）。
      return 'OK';
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mobileChannel, (MethodCall call) async {
      mobileCalls.add(call);
      return 'ok';
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_mobileChannel, null);
  });

  FluxLogRepositories newRepos() {
    final db = openInMemoryFluxLogDatabase();
    // LIFO：先关库；本用例没有别的 tearDown，顺序无碍。
    addTearDown(db.close);
    return FluxLogRepositories(db, deviceId: 'b79-reminder-test');
  }

  ReminderScheduler newScheduler(
    FluxLogRepositories repos, {
    required int now,
    required bool isAndroid,
  }) {
    final scheduler = ReminderScheduler(
      repos: repos,
      pcChannel: _pcChannel,
      mobileChannel: _mobileChannel,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now),
      isAndroid: isAndroid,
    );
    addTearDown(scheduler.stop);
    return scheduler;
  }

  /// 读库里那条提醒的 `last_fired_at`。
  ///
  /// 这是「有没有把提醒记成已触发」的**唯一**真相：失败路径必须保持 null，
  /// 否则提醒会被静默吞掉且不再重试。行必须存在，缺行直接判红。
  Future<int?> lastFiredAt(FluxLogRepositories repos, String planItemId) async {
    final List<dynamic> rows = await repos.db
        .customSelect(
          "SELECT last_fired_at FROM reminder WHERE target_id = '$planItemId'",
        )
        .get();
    expect(rows, hasLength(1), reason: '提醒行必须存在');
    return rows.first.read<int?>('last_fired_at');
  }

  test('到点弹一次 PC 气泡，成功后同一条不再重复', () async {
    final FluxLogRepositories repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 60000,
      notifyPc: true,
      notifyMobile: false,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();

    expect(pcCalls, hasLength(1));
    expect(pcCalls.single.method, 'bubble');
    final Map<Object?, Object?> args =
        pcCalls.single.arguments as Map<Object?, Object?>;
    expect(args['title'], '写周报');
    expect(args['body'], hhmmOf(now - 60000));
    expect(
      await lastFiredAt(repos, planItemId),
      now,
      reason: 'reply == "OK" ⇒ 必须写 last_fired_at（正常送达路径）',
    );

    // 同一进程内第二次 tick：`_fired` 拦住，不再下发。
    await scheduler.tick();
    expect(pcCalls, hasLength(1));
  });

  test('原生回 "ERR:shell_notify_icon" 判失败：不写 last_fired_at，下一 tick 重试',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      // 未修复的原生边界会把失败字符串当成功值回传（这就是被坐实的缺陷）。
      return 'ERR:shell_notify_icon';
    });

    final FluxLogRepositories repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 1000,
      notifyPc: true,
      notifyMobile: false,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();

    expect(
      await lastFiredAt(repos, planItemId),
      isNull,
      reason: '投递失败绝不能写 last_fired_at（否则提醒被静默吞掉且不再重试）',
    );

    // 失败不进 `_fired` ⇒ 下一次 tick 仍然下发。
    await scheduler.tick();
    expect(pcCalls, hasLength(2), reason: '失败不入 _fired，下一 tick 必须自然重试');
    expect(await lastFiredAt(repos, planItemId), isNull);
  });

  test('原生回 null 判失败：不写 last_fired_at，下一 tick 重试', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      // 原生没有明确回 "OK"（信封里是 null）⇒ 视为未送达。
      return null;
    });

    final FluxLogRepositories repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 1000,
      notifyPc: true,
      notifyMobile: false,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();

    expect(pcCalls, hasLength(1), reason: 'null 不是 MissingPluginException，不应短路通道');
    expect(
      await lastFiredAt(repos, planItemId),
      isNull,
      reason: 'reply == null 绝不能写 last_fired_at',
    );

    await scheduler.tick();
    expect(pcCalls, hasLength(2), reason: '失败不入 _fired，下一 tick 必须自然重试');
    expect(await lastFiredAt(repos, planItemId), isNull);
  });

  test('原生抛 PlatformException（result->Error）判失败：不写 last_fired_at',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      // 修复后的原生边界：失败走 `result->Error("shell_notify_icon", ...)`，
      // 在 Dart 侧就是这条异常。
      throw PlatformException(
        code: 'shell_notify_icon',
        message: 'PC reminder bubble could not be delivered',
      );
    });

    final FluxLogRepositories repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 1000,
      notifyPc: true,
      notifyMobile: false,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();

    expect(
      await lastFiredAt(repos, planItemId),
      isNull,
      reason: 'PlatformException 绝不能写 last_fired_at',
    );

    // PlatformException ≠ MissingPluginException：通道仍可用，下一 tick 继续尝试。
    await scheduler.tick();
    expect(pcCalls, hasLength(2));
    expect(await lastFiredAt(repos, planItemId), isNull);
  });

  test('原生缺失 MissingPluginException 不冒泡，且只尝试一次', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pcChannel, (MethodCall call) async {
      pcCalls.add(call);
      throw MissingPluginException('no pc_notify on this platform');
    });

    final repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 1000,
      notifyPc: true,
      notifyMobile: false,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();
    await scheduler.tick();

    // 第一次真的调了原生（并抛 MissingPluginException），第二次被
    // `_pcUnavailable` 短路 —— 不会每分钟刷一遍同样的错误。
    expect(pcCalls, hasLength(1));
  });

  test('只勾手机的提醒不碰 PC 通道', () async {
    final repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '喝水',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now - 1000,
      notifyPc: false,
      notifyMobile: true,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.tick();

    expect(pcCalls, isEmpty);
  });

  test('桌面端 syncMobileSchedules 零调用', () async {
    final repos = newRepos();
    const int now = 1765000000000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: now + 3600000,
      notifyPc: false,
      notifyMobile: true,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: false);
    await scheduler.syncMobileSchedules();

    expect(mobileCalls, isEmpty);
  });

  test('Android 端先 cancel 再 schedule，参数与库内逐字一致', () async {
    final repos = newRepos();
    const int now = 1765000000000;
    const int at = now + 3600000;
    final String planItemId = await repos.planItem.create(
      date: '2026-12-09',
      title: '写周报',
    );
    await repos.reminder.upsertForPlanItem(
      planItemId: planItemId,
      remindAt: at,
      notifyPc: false,
      notifyMobile: true,
    );

    final scheduler = newScheduler(repos, now: now, isAndroid: true);
    await scheduler.syncMobileSchedules();

    expect(
      mobileCalls.map((MethodCall call) => call.method).toList(),
      <String>['cancel', 'schedule'],
    );
    final Map<Object?, Object?> cancelArgs =
        mobileCalls[0].arguments as Map<Object?, Object?>;
    final Map<Object?, Object?> scheduleArgs =
        mobileCalls[1].arguments as Map<Object?, Object?>;
    expect(cancelArgs['id'], isA<String>());
    expect(scheduleArgs['id'], cancelArgs['id']);
    expect(scheduleArgs['atMs'], at);
    expect(scheduleArgs['title'], '写周报');
    expect(scheduleArgs['body'], hhmmOf(at));
  });

  test('remindAtMillis 按本地时间折算，无时刻 / 坏日期返回 null', () {
    expect(
      remindAtMillis(date: '2026-12-09', startMinute: 9 * 60 + 30),
      DateTime(2026, 12, 9, 9, 30).millisecondsSinceEpoch,
    );
    expect(remindAtMillis(date: '2026-12-09'), isNull);
    expect(remindAtMillis(date: 'not-a-date', startMinute: 0), isNull);
  });

  test('hhmmOf 补零到 HH:mm', () {
    expect(
      hhmmOf(DateTime(2026, 12, 9, 7, 5).millisecondsSinceEpoch),
      '07:05',
    );
    expect(
      hhmmOf(DateTime(2026, 12, 9, 23, 59).millisecondsSinceEpoch),
      '23:59',
    );
  });
}