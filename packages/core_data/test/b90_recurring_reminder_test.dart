// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B90 循环任务「起止日期 + 提醒通道」仓储门禁
// =============================================================================
// 钉住四件事（都对，界面才敢把勾选框接上）：
//   1. 起止日期落库口径：留空起始日 ⇒ 创建当天；截止日留空 ⇒ NULL；
//   2. 非法起止日期抛中文 ArgumentError，合法的对照组必须成功（否则「抛错」
//      可能只是语法错误）；
//   3. `materializeDate` 的区间过滤发生在掩码判断之前：起始日之前 / 截止日
//      之后一天都不排；
//   4. 规则勾了任一通道 ⇒ 物化出的 `plan_item` 上有一条 reminder，锚点
//      (`target_type='plan_item'`, `target_id=<plan_item id>`) 正确；
//      两个通道都关 ⇒ **零 reminder**。
// =============================================================================

import 'package:core_data/core_data.dart';
// `core_db` 也导出同名 `Reminder`（drift 表类）；这里要的是 `core_domain` 的实体。
import 'package:core_db/core_db.dart' hide Reminder;
import 'package:core_domain/core_domain.dart';
import 'package:test/test.dart';

const String _device = 'dev-b90-recurring';

/// 生效区间：**相对真实今天**（今天起算）。
///
/// B104 起新建规则的生效下界 = 规则创建当日 ⇒ 夹具的起止日期不得早于真实
/// 今天，否则 `create` 会把起始日夹到创建当日（`row.startDate` 就不再是
/// `_start`），`end_date` 也会被判「早于起始日」。这里统一用「今天 + N 天」
/// 表达，不再硬编码过去的日历日。
final String _start = _todayPlus(1);
final String _end = _todayPlus(3);
/// 起始日**之前**的一天（区间过滤的下界外侧）。
final String _beforeStart = _todayPlus(0);
/// 截止日**之后**的一天（区间过滤的上界外侧）。
final String _afterEnd = _todayPlus(4);
const int _minute = 555;

/// 相对真实今天的第 [offset] 天（本地日历日 `YYYY-MM-DD`）。
String _todayPlus(int offset) {
  return isoDate(DateTime.now().add(Duration(days: offset)));
}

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

  Future<List<PlanItemData>> planItemsOf(String taskId) async {
    final rows = await db.select(db.planItem).get();
    final mine = rows
        .where(
          (t) => t.originRef == 'recurring:$taskId' && t.deletedAt == null,
        )
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return mine;
  }

  test('起始日留空 ⇒ 落创建当天；截止日留空 ⇒ NULL；两通道默认关', () async {
    final String id = await repos.recurring.create(
      title: '晨读',
      weekdayMask: WeekdayMask.workdays,
      startMinute: _minute,
    );

    final RecurringTaskData row = await (db.select(db.recurringTask)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    expect(row.startDate, today());
    expect(row.endDate, isNull);
    expect(row.notifyPc, 0);
    expect(row.notifyMobile, 0);
  });

  test('非法起止日期抛 ArgumentError；合法区间对照组成立', () async {
    // 2026-02-30 不是日历日；截止日早于起始日也必须被拒。
    expect(
      () => repos.recurring.create(
        title: '坏起始日',
        weekdayMask: WeekdayMask.workdays,
        startMinute: _minute,
        startDate: '2026-02-30',
      ),
      throwsArgumentError,
    );
    // 显式的非法组合：截止日取起始日**之前**的一天 ⇒ 必被拒
    //（不靠「整体日期落在过去」碰巧触发）。
    expect(
      () => repos.recurring.create(
        title: '截止日早于起始日',
        weekdayMask: WeekdayMask.workdays,
        startMinute: _minute,
        startDate: _start,
        endDate: _beforeStart,
      ),
      throwsArgumentError,
    );

    final String ok = await repos.recurring.create(
      title: '合法区间',
      weekdayMask: WeekdayMask.workdays,
      startMinute: _minute,
      startDate: _start,
      endDate: _end,
    );
    final RecurringTaskData row = await (db.select(db.recurringTask)
          ..where((t) => t.id.equals(ok)))
        .getSingle();
    expect(row.startDate, _start);
    expect(row.endDate, _end);
  });

  test('物化按日期区间过滤：起始日之前、截止日之后都不排', () async {
    final String id = await repos.recurring.create(
      title: '区间',
      weekdayMask: WeekdayMask.all,
      startMinute: _minute,
      startDate: _start,
      endDate: _end,
    );

    expect(await repos.recurring.materializeDate(_beforeStart), 0);
    expect(await repos.recurring.materializeDate(_start), 1);
    expect(await repos.recurring.materializeDate(_end), 1);
    expect(await repos.recurring.materializeDate(_afterEnd), 0);

    final List<PlanItemData> items = await planItemsOf(id);
    expect(items, hasLength(2));
    expect(
      items.map((PlanItemData item) => item.date).toList(),
      <String>[_start, _end],
    );
  });

  test('勾了通道 ⇒ 物化出的 plan_item 上有一条锚在它身上的 reminder', () async {
    final String id = await repos.recurring.create(
      title: '提醒',
      weekdayMask: WeekdayMask.all,
      startMinute: _minute,
      startDate: _start,
      endDate: _start,
      notifyPc: true,
    );

    expect(await repos.recurring.materializeDate(_start), 1);
    final PlanItemData item = (await planItemsOf(id)).single;
    expect(item.plannedStart, _minute);

    final List<Reminder> reminders = await repos.reminder
        .listForTarget(ReminderTargetType.planItem, item.id);
    expect(reminders, hasLength(1));
    expect(
      reminders.single.remindAt,
      remindAtMillis(date: _start, startMinute: _minute),
    );
    expect(reminders.single.notifyPc, isTrue);
    expect(reminders.single.notifyMobile, isFalse);
  });

  test('两个通道都关 ⇒ 物化照常、reminder 一行都没有', () async {
    final String id = await repos.recurring.create(
      title: '静默',
      weekdayMask: WeekdayMask.all,
      startMinute: _minute,
      startDate: _start,
      endDate: _start,
    );

    expect(await repos.recurring.materializeDate(_start), 1);
    final PlanItemData item = (await planItemsOf(id)).single;
    expect(
      await repos.reminder.listForTarget(ReminderTargetType.planItem, item.id),
      isEmpty,
    );
  });
}
