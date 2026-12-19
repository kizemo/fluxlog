// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B104「启用日期」仓储门禁
// =============================================================================
// 契约：docs/b104-plan.md §4.2 + §6 判据 C1–C3。
//
// 口径（三级回落）：
//   1. `MIN(plan_item.date)`，**排除** `origin_ref LIKE 'recurring:%'`；
//   2. 再退 `MIN(habit_checkin.date)`；
//   3. 再无 ⇒ 视为「尚未填写」，由上层落今天。
//
// **不得**用 `day_log` 做来源：`ensureByDate` 访问某天就会自动建一行空日志，
// `day_log` 没有「第一次填写」的语义（C3）。
//
// 判别性（红样本）：
//   · 把 `origin_ref` 的循环前缀过滤删掉 ⇒ C2 红；
//   · 把来源换成 `MIN(day_log.date)` ⇒ C3 红；
//   · 不排除软删行 ⇒ 「已删内容」会把起点算早 ⇒ C1 红。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:test/test.dart';

const String _device = 'dev-b104-enable-date';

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

  /// 插一条计划项。
  Future<void> insertPlanItem(
    String id,
    String date, {
    String title = '计划项',
    String? originRef,
  }) async {
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: id,
        date: date,
        title: title,
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
        originRef: Value<String?>(originRef),
      ),
    );
  }

  /// 插一条日志（`learning` 非空即算「填过」）。
  Future<void> insertDayLog(String id, String date, {String learning = ''}) async {
    await db.into(db.dayLog).insert(
      DayLogCompanion.insert(
        id: id,
        date: date,
        learning: Value<String>(learning),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 插一个习惯 + 一条打卡。
  Future<void> insertHabitWithCheckin(
    String habitId,
    String name,
    String date,
  ) async {
    await db.into(db.habit).insert(
      HabitCompanion.insert(
        id: habitId,
        name: name,
        startDate: '2026-01-01',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.habitCheckin).insert(
      HabitCheckinCompanion.insert(
        id: 'hc-$habitId',
        habitId: habitId,
        date: date,
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  test('C1 · 最早的真实内容行日期 = 启用日期默认值', () async {
    await insertPlanItem('p-late', '2026-03-09');
    await insertPlanItem('p-early', '2026-01-05');

    expect(await repos.planItem.earliestContentDate(), '2026-01-05');
  });

  test('C2 · recurring 物化行不成为最早内容日', () async {
    await insertPlanItem(
      'p-recur',
      '2025-12-01',
      title: '循环物化',
      originRef: '$kRecurringOriginPrefix-rule-1',
    );
    await insertPlanItem('p-manual', '2026-01-05');

    expect(await repos.planItem.earliestContentDate(), '2026-01-05');
  });

  test('C3 · 空 day_log 行不成为最早内容日', () async {
    await insertDayLog('dl-empty', '2025-01-01');

    expect(await repos.planItem.earliestContentDate(), isNull);
    expect(await repos.habit.earliestCheckinDate(), isNull);
  });

  test('C3 · 填过内容的 day_log 同样不作为来源', () async {
    await insertDayLog('dl-full', '2025-01-01', learning: '学到了什么');

    expect(await repos.planItem.earliestContentDate(), isNull);
    expect(await repos.habit.earliestCheckinDate(), isNull);
  });

  test('plan_item 为空时退到 habit_checkin 的最早日期', () async {
    await insertHabitWithCheckin('h-1', '阅读', '2026-02-02');

    expect(await repos.planItem.earliestContentDate(), isNull);
    expect(await repos.habit.earliestCheckinDate(), '2026-02-02');
  });

  test('软删的计划项不算内容', () async {
    await insertPlanItem('p-deleted', '2025-01-01');
    await (db.update(db.planItem)..where((t) => t.id.equals('p-deleted'))).write(
      const PlanItemCompanion(deletedAt: Value<int>(123456)),
    );

    expect(await repos.planItem.earliestContentDate(), isNull);
  });

  test('库里没有任何内容 ⇒ 两级派生值都为空（上层落今天）', () async {
    expect(await repos.planItem.earliestContentDate(), isNull);
    expect(await repos.habit.earliestCheckinDate(), isNull);
  });
}
