// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B90 待办「捞进计划时带时刻 + 提醒通道」门禁
// =============================================================================
// 钉住 D-2 的三条，且**既有调用形态一字不改**仍然成立：
//   1. 不传新形参 ⇒ 行为与 B90 之前完全一致（无 planned_start / 无 reminder）；
//   2. 传了时刻 + 通道 ⇒ plan_item 的 `planned_start` = 该分钟、`planned_end`
//      = 开始 + 预估时长，并在该 plan_item 上写一条 reminder；
//   3. 时刻越界（0..1439 之外）抛 ArgumentError，且不留下任何写入。
//
// 待办本体语义不变：捞进计划不复制状态、不写 `completed_at`（见
// docs/schema_v1.sql 的 todo 表注释，task39 的门禁也钉着这一点）。
// =============================================================================

import 'package:core_data/core_data.dart';
// `core_db` 也导出同名 `Reminder`（drift 表类）；这里要的是 `core_domain` 的实体。
import 'package:core_db/core_db.dart' hide Reminder;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show Value;
import 'package:test/test.dart';

const String _device = 'dev-b90-todo';
const String _today = '2026-11-09';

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
  Future<String> seedTodo({
    required String id,
    required String title,
    int? estMinutes,
  }) async {
    await db.into(db.todo).insert(
          TodoCompanion.insert(
            id: id,
            title: title,
            estMinutes: Value(estMinutes),
            status: const Value('open'),
            createdAt: 1000,
            updatedAt: 1000,
            originDeviceId: _device,
          ),
        );
    return id;
  }

  Future<PlanItemData> planItemOf(String id) {
    return (db.select(db.planItem)..where((t) => t.id.equals(id))).getSingle();
  }

  test('既有调用形态（不带时刻）：不写 reminder、planned_start 仍为空', () async {
    await seedTodo(id: 'todo-plain', title: '倒垃圾');

    final String planItemId = await repos.todo.pullToPlan('todo-plain', _today);

    final PlanItemData item = await planItemOf(planItemId);
    expect(item.plannedStart, isNull);
    expect(item.plannedEnd, isNull);
    expect(
      await repos.reminder.listForTarget(ReminderTargetType.planItem, planItemId),
      isEmpty,
    );
  });

  test('带时刻 + 通道：落 planned_start/planned_end 并写一条 reminder', () async {
    await seedTodo(id: 'todo-plan', title: '写周报', estMinutes: 30);

    final String planItemId = await repos.todo.pullToPlan(
      'todo-plan',
      _today,
      plannedStart: 600,
      notifyPc: true,
    );

    final PlanItemData item = await planItemOf(planItemId);
    expect(item.plannedStart, 600);
    expect(item.plannedEnd, 630, reason: '结束 = 开始 + 预估时长');

    final List<Reminder> reminders = await repos.reminder
        .listForTarget(ReminderTargetType.planItem, planItemId);
    expect(reminders, hasLength(1));
    expect(
      reminders.single.remindAt,
      remindAtMillis(date: _today, startMinute: 600),
    );
    expect(reminders.single.notifyPc, isTrue);
    expect(reminders.single.notifyMobile, isFalse);
  });

  test('时刻越界抛 ArgumentError，且不留下任何写入', () async {
    await seedTodo(id: 'todo-bad', title: '越界');

    expect(
      () => repos.todo.pullToPlan('todo-bad', _today, plannedStart: 1440),
      throwsArgumentError,
    );
    expect(
      () => repos.todo.pullToPlan('todo-bad', _today, plannedStart: -1),
      throwsArgumentError,
    );
    expect(await db.select(db.planItem).get(), isEmpty);
    expect(await db.select(db.reminder).get(), isEmpty);
  });
}
