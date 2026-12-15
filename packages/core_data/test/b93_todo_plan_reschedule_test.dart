// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B93 W1「加入主页计划 = 幂等改期」回归（A1 / A2）
// =============================================================================
// 契约：docs/b93-dispatch-w1-core.md §3 A1、A2 + §5.1 判据 1–6。
//
// 这组断言钉的全是**静默错误**：重复点「加入主页计划」曾经要么抛
// `StateError`（用户看到红色报错），要么在同一/不同日期各建一条计划行
// （今日计划里出现两条一样的待办）。两种都不会崩，只能靠断言拦。
//
// 判别性（对应 §5.1 判据 8 的红样本）：
//   · 把 `pullToPlan` 里 `existing.isNotEmpty` 分支改回「抛 StateError」
//     ⇒ 判据 2 红；
//   · 把 `_rescheduleTodoPlan` 改成「总是建新行」⇒ 判据 1 红；
//   · 把 `effectiveStart = plannedStart ?? target.plannedStart` 改成
//     `plannedStart` ⇒ 判据 4 红。
// =============================================================================

import 'package:core_data/core_data.dart';
// `core_db` 也导出同名 `Todo`（drift 表类）与 `Reminder`（drift 表类）；
// 这里要的是 `core_domain` 的实体。
import 'package:core_db/core_db.dart' hide Todo, Reminder;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show Value;
import 'package:test/test.dart';

const String _device = 'dev-b93-w1';

/// 与 `support.remindAtMillis` 同口径：日历日 + 当天第几分钟 ⇒ 本地 epoch 毫秒。
/// 刻意**不复用**该 helper，避免「实现改了、断言跟着改」的假绿。
int _remindAt(String date, int startMinute) {
  final List<String> parts = date.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
    0,
    startMinute,
  ).millisecondsSinceEpoch;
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

  /// 直接插一条待办（fixture，不落 oplog）。
  Future<void> seedTodo({
    required String id,
    required String title,
    String detail = '',
    int? estMinutes,
  }) async {
    await db.into(db.todo).insert(
          TodoCompanion.insert(
            id: id,
            title: title,
            detail: Value(detail),
            estMinutes: Value(estMinutes),
            status: const Value('open'),
            createdAt: 1000,
            updatedAt: 1000,
            originDeviceId: _device,
            rev: const Value(3),
          ),
        );
  }

  /// 某天的计划条目（`listByDate` 只过滤软删，终态行也会返回 —— 正是这里要的）。
  Future<List<PlanItemData>> rowsOn(String date) =>
      repos.planItem.listByDate(date);

  /// 某天的计划条目中属于该待办的那条。
  Future<PlanItemData> rowOn(String date, String todoId) async {
    final List<PlanItemData> rows = await rowsOn(date);
    return rows.singleWhere((PlanItemData r) => r.sourceTodoId == todoId);
  }

  /// 该计划条目的活动提醒行。
  Future<List<Reminder>> remindersOf(String planItemId) =>
      repos.reminder.listForTarget(ReminderTargetType.planItem, planItemId);

  group('A1 · 幂等改期', () {
    test('判据 1 · 捞到不同日期：仍 1 条有效行、id 不变、旧日期清空', () async {
      await seedTodo(id: 'todo-a', title: '写周报', estMinutes: 25);

      final String first = await repos.todo.pullToPlan(
        'todo-a',
        '2026-11-09',
        plannedStart: 540,
      );
      final String second = await repos.todo.pullToPlan(
        'todo-a',
        '2026-11-10',
        plannedStart: 600,
      );

      expect(second, first, reason: '改期必须复用同一行，不是新建');
      expect(await rowsOn('2026-11-09'), isEmpty, reason: '改期后旧日期不该留行');
      final List<PlanItemData> after = await rowsOn('2026-11-10');
      expect(after, hasLength(1));
      expect(after.single.id, first);
      expect(after.single.date, '2026-11-10');
      expect(after.single.plannedStart, 600);
      expect(
        after.single.plannedEnd,
        625,
        reason: '改时刻要重算结束时刻 = 新开始 + 预估时长',
      );

      final TodoPlanState? state = await repos.todo.findTodoPlan('todo-a');
      expect(state, isNotNull);
      expect(state!.planItemId, first);
      expect(state.date, '2026-11-10');
      expect(state.plannedStart, 600);
      expect(state.plannedEnd, 625);
    });

    test('判据 2 · 同一天重复捞取：不抛、不建第二行、返回同一 id', () async {
      await seedTodo(id: 'todo-b', title: '回邮件', estMinutes: 30);

      final String first = await repos.todo.pullToPlan(
        'todo-b',
        '2026-11-09',
        plannedStart: 600,
      );
      final String second = await repos.todo.pullToPlan(
        'todo-b',
        '2026-11-09',
        plannedStart: 600,
      );

      expect(second, first);
      final List<PlanItemData> rows = await rowsOn('2026-11-09');
      expect(rows, hasLength(1));
      // 日期与时刻都没变 ⇒ 不落空变更：`rev` / `updated_at` 都不该动。
      expect(rows.single.rev, 1, reason: '无变化不该 bump rev');
      expect(
        rows.single.updatedAt,
        rows.single.createdAt,
        reason: '无变化不该刷新 updated_at',
      );
    });

    test('判据 3 · 改期带时刻：reminder.remind_at 跟着新日期重算', () async {
      await seedTodo(id: 'todo-c', title: '晨跑', estMinutes: 30);

      final String id = await repos.todo.pullToPlan(
        'todo-c',
        '2026-11-09',
        plannedStart: 420,
        notifyPc: true,
      );
      var reminders = await remindersOf(id);
      expect(reminders, hasLength(1));
      expect(reminders.single.remindAt, _remindAt('2026-11-09', 420));

      await repos.todo.pullToPlan(
        'todo-c',
        '2026-11-12',
        plannedStart: 480,
      );
      reminders = await remindersOf(id);
      expect(reminders, hasLength(1), reason: '改期不该多出一条提醒');
      expect(reminders.single.remindAt, _remindAt('2026-11-12', 480));
      expect(reminders.single.notifyPc, isTrue, reason: '未显式给通道 ⇒ 沿用旧的');
    });

    test('判据 4 · 改期不带时刻：planned_start / planned_end 原样保留', () async {
      await seedTodo(id: 'todo-d', title: '复盘', estMinutes: 45);

      final String id = await repos.todo.pullToPlan(
        'todo-d',
        '2026-11-09',
        plannedStart: 420,
        notifyPc: true,
      );
      expect((await rowOn('2026-11-09', 'todo-d')).plannedEnd, 465);

      // 只改日期，不给时刻 —— 用户只是挪到另一天，不是要清空时刻。
      await repos.todo.pullToPlan('todo-d', '2026-11-12');

      final PlanItemData row = await rowOn('2026-11-12', 'todo-d');
      expect(row.plannedStart, 420, reason: '不传时刻必须沿用既有 planned_start');
      expect(row.plannedEnd, 465, reason: '不传时刻必须沿用既有 planned_end');

      final reminders = await remindersOf(id);
      expect(reminders, hasLength(1));
      expect(
        reminders.single.remindAt,
        _remindAt('2026-11-12', 420),
        reason: '时刻保留 ⇒ 提醒日期跟着换、分钟不变',
      );
    });

    test('判据 5 · 提醒通道三态：null 沿用、false 显式关、true 打开', () async {
      await seedTodo(id: 'todo-e', title: '喝水', estMinutes: 10);

      final String id = await repos.todo.pullToPlan(
        'todo-e',
        '2026-11-09',
        plannedStart: 540,
        notifyPc: true,
      );
      var reminders = await remindersOf(id);
      expect(reminders, hasLength(1));
      expect(reminders.single.notifyPc, isTrue);
      expect(reminders.single.notifyMobile, isFalse);

      // ① 两通道都不传 ⇒ 沿用既有值（pc 仍开、mobile 仍关）。
      await repos.todo.pullToPlan('todo-e', '2026-11-10', plannedStart: 540);
      reminders = await remindersOf(id);
      expect(reminders.single.notifyPc, isTrue);
      expect(reminders.single.notifyMobile, isFalse);

      // ② 只显式打开 mobile，pc 不传 ⇒ pc 保持开（不能被 null 当成 false）。
      await repos.todo.pullToPlan(
        'todo-e',
        '2026-11-10',
        plannedStart: 540,
        notifyMobile: true,
      );
      reminders = await remindersOf(id);
      expect(reminders.single.notifyPc, isTrue);
      expect(reminders.single.notifyMobile, isTrue);

      // ③ 两通道都显式关 ⇒ 活动提醒落墓碑，读不到。
      await repos.todo.pullToPlan(
        'todo-e',
        '2026-11-10',
        plannedStart: 540,
        notifyPc: false,
        notifyMobile: false,
      );
      expect(await remindersOf(id), isEmpty, reason: '两通道都关 ⇒ 不留活动提醒');

      final TodoPlanState? state = await repos.todo.findTodoPlan('todo-e');
      expect(state!.notifyPc, isFalse);
      expect(state.notifyMobile, isFalse);
    });

    test('判据 6 · 有效行判定：pending/deferred 算、done/cancelled/软删不算', () async {
      await seedTodo(id: 'todo-f', title: '打草稿', estMinutes: 20);

      // ① 从没捞过 ⇒ null。
      expect(await repos.todo.findTodoPlan('todo-f'), isNull);

      final String planId = await repos.todo.pullToPlan(
        'todo-f',
        '2026-11-09',
        plannedStart: 600,
        notifyPc: true,
        notifyMobile: true,
      );
      final TodoPlanState state = (await repos.todo.findTodoPlan('todo-f'))!;
      expect(state.planItemId, planId);
      expect(state.date, '2026-11-09');
      expect(state.plannedStart, 600);
      expect(state.notifyPc, isTrue);
      expect(state.notifyMobile, isTrue);

      // ② deferred（顺延）不是终态 ⇒ 仍算有效行，重复捞取仍是改期。
      await repos.planItem.setStatus(planId, PlanStatus.deferred);
      expect(
        (await repos.todo.findTodoPlan('todo-f'))!.planItemId,
        planId,
        reason: 'deferred 只是顺延，不能当完成态排除',
      );
      final String afterDefer = await repos.todo.pullToPlan(
        'todo-f',
        '2026-11-10',
        plannedStart: 600,
      );
      expect(afterDefer, planId);
      expect(await rowsOn('2026-11-09'), isEmpty);
      expect(await rowsOn('2026-11-10'), hasLength(1));

      // ③ done 是终态 ⇒ 不再算有效行，下次捞取必须新建一行。
      await repos.planItem.setStatus(planId, PlanStatus.done);
      expect(await repos.todo.findTodoPlan('todo-f'), isNull);
      final String fresh = await repos.todo.pullToPlan(
        'todo-f',
        '2026-11-11',
        plannedStart: 600,
      );
      expect(fresh, isNot(planId));

      // ④ 软删同样不算有效行。
      await repos.planItem.softDelete(fresh);
      expect(await repos.todo.findTodoPlan('todo-f'), isNull);
    });
  });
}
