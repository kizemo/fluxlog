// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B90 学习计划「提醒时刻 + 通道」物化门禁
// =============================================================================
// 钉住 D-4 的四条：
//   1. 两个通道都关 ⇒ 与 B90 之前**逐字一致**：不生成 plan_item、不写 reminder；
//   2. 没设提醒时刻（`remind_minute` NULL）即使勾了通道 ⇒ 也不生成 plan_item；
//   3. 勾了通道 ⇒ 每条学习会话镜像一条 plan_item（`source_type='manual'` +
//      `origin_ref='learning:<materialId>:<sectionId>'`），`planned_start` 就是
//      `remind_minute`，`planned_end` = 开始 + 会话分钟数；
//   4. 每条 plan_item 上都有一条活动 reminder，`remind_at` = 当天该分钟的本地
//      epoch；重复 `ensureWeek` 行数不变（幂等）。
// =============================================================================

import 'package:core_data/core_data.dart';
// `core_db` 也导出同名 `Reminder`（drift 表类）；这里要的是 `core_domain` 的实体。
import 'package:core_db/core_db.dart' hide Reminder;
import 'package:core_domain/core_domain.dart';
import 'package:test/test.dart';

const String _device = 'dev-b90-learning';
const String _weekStart = '2026-11-09';
const int _remindMinute = 540;

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: _device);
  });

  tearDown(() async {
    await db.close();
  });

  /// 建一份资料 + 三节各 15 分钟（工作日 15 分钟/天 ⇒ 一天正好一节）。
  Future<String> makeMaterial() async {
    final String categoryId = await repos.learning.upsertCategory(name: '语言');
    final String materialId = await repos.learning.upsertMaterial(
      categoryId: categoryId,
      title: '100小词走天下',
    );
    await repos.learning.replaceSections(
      materialId,
      <LearningSectionDraft>[
        const LearningSectionDraft(title: '第1节', minutes: 15),
        const LearningSectionDraft(title: '第2节', minutes: 15),
        const LearningSectionDraft(title: '第3节', minutes: 15),
      ],
    );
    return materialId;
  }

  test('两个通道都关：ensureWeek 不生成 plan_item、不写 reminder', () async {
    final String materialId = await makeMaterial();
    await repos.learning.createPlan(
      materialId: materialId,
      weekdayMask: WeekdayMask.workdays,
      dailyMinutes: 15,
      startDay: _weekStart,
      remindMinute: _remindMinute,
    );

    final int created = await repos.learning.ensureWeek(_weekStart);
    expect(created, greaterThan(0), reason: '日程本身必须照常物化');
    expect(await db.select(db.planItem).get(), isEmpty);
    expect(await db.select(db.reminder).get(), isEmpty);
  });

  test('没设提醒时刻即使勾了通道，也不生成 plan_item / reminder', () async {
    final String materialId = await makeMaterial();
    await repos.learning.createPlan(
      materialId: materialId,
      weekdayMask: WeekdayMask.workdays,
      dailyMinutes: 15,
      startDay: _weekStart,
      notifyPc: true,
      notifyMobile: true,
    );

    expect(await repos.learning.ensureWeek(_weekStart), greaterThan(0));
    expect(await db.select(db.planItem).get(), isEmpty);
    expect(await db.select(db.reminder).get(), isEmpty);
  });

  test('勾了通道：每条学习会话镜像一条 plan_item + 一条 reminder', () async {
    final String materialId = await makeMaterial();
    await repos.learning.createPlan(
      materialId: materialId,
      weekdayMask: WeekdayMask.workdays,
      dailyMinutes: 15,
      startDay: _weekStart,
      notifyMobile: true,
      remindMinute: _remindMinute,
    );

    final int created = await repos.learning.ensureWeek(_weekStart);
    final List<LearningSessionData> sessions =
        await db.select(db.learningSession).get();
    expect(sessions, hasLength(created));

    final List<PlanItemData> items = await db.select(db.planItem).get();
    expect(items, hasLength(sessions.length), reason: '一条会话对应一条计划条目');

    for (final PlanItemData item in items) {
      expect(item.sourceType, 'manual', reason: 'source_type 的 CHECK 只允许五值');
      expect(item.originRef, startsWith('learning:$materialId:'));
      expect(item.plannedStart, _remindMinute);
      expect(
        item.plannedEnd,
        _remindMinute + (item.estMinutes ?? 0),
        reason: 'planned_end = 开始 + 会话分钟数',
      );

      final List<Reminder> reminders = await repos.reminder
          .listForTarget(ReminderTargetType.planItem, item.id);
      expect(reminders, hasLength(1), reason: '每条 plan_item 恰好一条活动提醒');
      expect(
        reminders.single.remindAt,
        remindAtMillis(date: item.date, startMinute: _remindMinute),
      );
      expect(reminders.single.notifyMobile, isTrue);
      expect(reminders.single.notifyPc, isFalse);
    }
  });

  test('重复 ensureWeek 幂等：plan_item / reminder 行数不变', () async {
    final String materialId = await makeMaterial();
    await repos.learning.createPlan(
      materialId: materialId,
      weekdayMask: WeekdayMask.workdays,
      dailyMinutes: 15,
      startDay: _weekStart,
      notifyPc: true,
      remindMinute: _remindMinute,
    );

    await repos.learning.ensureWeek(_weekStart);
    final int items = (await db.select(db.planItem).get()).length;
    final int reminders = (await db.select(db.reminder).get()).length;
    expect(items, greaterThan(0));
    expect(reminders, items);

    await repos.learning.ensureWeek(_weekStart);
    expect((await db.select(db.planItem).get()).length, items);
    expect((await db.select(db.reminder).get()).length, reminders);
  });
}
