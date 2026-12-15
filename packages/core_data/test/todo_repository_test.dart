// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · TodoRepository 集成测试（内存 SQLite，真实 drift 表结构）
// =============================================================================
// 覆盖 Task 19 / W4「待办捞取入口」的数据层契约：
//   1. listOpen 只取 open 且未删除的待办，按 created_at 升序；
//   2. pullToPlan 只建 plan_item（source_type='todo' + 引用 + 快照），**不改 todo 状态**；
//   3. 不存在 / 已删除 / 非 open 的待办按既有约定抛 StateError，且不留下写入；
//   4. 只有 plan_item 一条 upsert 走 OplogWriter（捞取不动 todo 行）。
//
// 待办行由测试**直接插入**（fixture），不走 oplog —— 这样 oplog 断言里只会
// 出现 pullToPlan 自己写的记录，计数才有判别力。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show Value;
import 'package:test/test.dart';

const String _device = 'dev-test';

final String _today = today();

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
    String detail = '',
    int? estMinutes,
    String? dueDate,
    String? quadrant,
    String? priorityAbc,
    String status = 'open',
    int createdAt = 1000,
    int? deletedAt,
    int rev = 1,
  }) async {
    await db.into(db.todo).insert(
          TodoCompanion.insert(
            id: id,
            title: title,
            detail: Value(detail),
            estMinutes: Value(estMinutes),
            dueDate: Value(dueDate),
            quadrant: Value(quadrant),
            priorityAbc: Value(priorityAbc),
            status: Value(status),
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: Value(deletedAt),
            originDeviceId: _device,
            rev: Value(rev),
          ),
        );
    return id;
  }

  /// 取单条标量（COUNT(*) 之类）。
  Future<Object?> scalar(String sql) async {
    final rows = await db.customSelect(sql).get();
    if (rows.isEmpty) {
      return null;
    }
    return rows.first.data.values.first;
  }

  Future<TodoData> todoRow(String id) {
    return (db.select(db.todo)..where((t) => t.id.equals(id))).getSingle();
  }

  // ===========================================================================
  // listOpen
  // ===========================================================================
  group('TodoRepository.listOpen', () {
    test('只返回 open 且未删除的待办', () async {
      await seedTodo(id: 't-open', title: '写周报', createdAt: 100);
      await seedTodo(
        id: 't-done',
        title: '已完成的',
        status: TodoStatus.done.code,
        createdAt: 200,
      );
      await seedTodo(
        id: 't-cancelled',
        title: '已取消的',
        status: TodoStatus.cancelled.code,
        createdAt: 300,
      );
      await seedTodo(
        id: 't-archived',
        title: '已归档的',
        status: TodoStatus.archived.code,
        createdAt: 400,
      );
      await seedTodo(
        id: 't-deleted',
        title: '已删除的',
        createdAt: 500,
        deletedAt: 900,
      );

      final todos = await repos.todo.listOpen();

      expect(todos.map((t) => t.id), ['t-open']);
      expect(todos.single.title, '写周报');
    });

    test('按 created_at 升序，与插入顺序无关', () async {
      // 故意乱序插入。
      await seedTodo(id: 't-3', title: '第三', createdAt: 3000);
      await seedTodo(id: 't-1', title: '第一', createdAt: 1000);
      await seedTodo(id: 't-2', title: '第二', createdAt: 2000);

      final todos = await repos.todo.listOpen();

      expect(todos.map((t) => t.id), ['t-1', 't-2', 't-3']);
      expect(
        todos.map((t) => t.createdAt),
        orderedEquals(<int>[1000, 2000, 3000]),
      );
    });

    test('空池返回空列表', () async {
      expect(await repos.todo.listOpen(), isEmpty);
    });

    test('返回的是领域实体，字段与库内一致', () async {
      await seedTodo(
        id: 't-full',
        title: '整条快照',
        detail: '细节',
        estMinutes: 45,
        dueDate: '2026-11-10',
        quadrant: Quadrant.q2.code,
        priorityAbc: PriorityAbc.a.code,
        createdAt: 777,
        rev: 3,
      );

      final todo = (await repos.todo.listOpen()).single;

      expect(todo.id, 't-full');
      expect(todo.detail, '细节');
      expect(todo.estMinutes, 45);
      expect(todo.dueDate, '2026-11-10');
      expect(todo.quadrant, Quadrant.q2);
      expect(todo.priorityAbc, PriorityAbc.a);
      expect(todo.status, TodoStatus.open);
      expect(todo.createdAt, 777);
      expect(todo.updatedAt, 777);
      expect(todo.deletedAt, isNull);
      expect(todo.originDeviceId, _device);
      expect(todo.rev, 3);
      // 编译期证明 core_data.dart 导出了 TodoRepository（若未导出这里过不了）。
      final TodoRepository viaPackageRoot = repos.todo;
      expect(viaPackageRoot, same(repos.todo));
    });
  });

  // ===========================================================================
  // pullToPlan · 正常路径
  // ===========================================================================
  group('TodoRepository.pullToPlan 正常路径', () {
    test('建一条 plan_item 并快照 todo 的字段', () async {
      final todoId = await seedTodo(
        id: 't-pull',
        title: '打电话给客户',
        detail: '确认下周排期',
        estMinutes: 30,
        dueDate: '2026-11-12',
        quadrant: Quadrant.q2.code,
        priorityAbc: PriorityAbc.a.code,
      );

      final planItemId = await repos.todo.pullToPlan(todoId, _today);

      final items = await repos.planItem.listByDate(_today);
      expect(items, hasLength(1));
      final item = items.single;

      expect(item.id, planItemId);
      expect(item.date, _today);
      expect(item.sourceType, PlanSourceType.todo.code);
      expect(item.sourceTodoId, todoId);
      expect(item.sourceId, todoId, reason: 'source_id 与 source_todo_id 同指 todo');
      // 快照列。
      expect(item.title, '打电话给客户');
      expect(item.detail, '确认下周排期');
      expect(item.estMinutes, 30);
      expect(item.quadrant, Quadrant.q2.code);
      expect(item.priorityAbc, PriorityAbc.a.code);
      // 其余按 PlanItem 默认。
      expect(item.domain, '');
      expect(item.status, PlanStatus.pending.code);
      expect(item.isHabitRef, 0);
    });

    // Task 39 W2 修正：`pullToPlan` 不再改 todo 的完成状态。
    // 权威口径 `docs/schema_v1.sql:167-168`——「添加到今日计划 = 在 plan_item 建行
    // + 拷 title 快照，**不复制状态**；todo.completed_at 只在待办本体完成时写」。
    // 旧断言（done + completed_at 非空 + rev 5 + 池子清空）钉的正是被修掉的缺陷
    // （「添加待办后待办列表看不到」的根因），故按新口径改写而不是删除。
    test('捞进计划不改 todo 状态：仍 open、completed_at 为空、rev 不动', () async {
      final todoId = await seedTodo(id: 't-close', title: '关掉我', rev: 4);

      await repos.todo.pullToPlan(todoId, _today);

      final row = await todoRow(todoId);
      expect(row.status, TodoStatus.open.code);
      expect(row.completedAt, isNull);
      expect(row.deletedAt, isNull, reason: '捞进计划不是删除，不得写墓碑');
      expect(row.rev, 4, reason: '不写 todo 行 ⇒ rev 不递增');
      expect(
        (await repos.todo.listOpen()).map((t) => t.id),
        contains(todoId),
        reason: '捞进计划后待办仍在池子里（这正是被修的缺陷）',
      );
    });

    test('计划日取调用方传入的日期，不取 due_date', () async {
      final todoId = await seedTodo(
        id: 't-due',
        title: '有截止日',
        dueDate: '2026-11-20',
      );

      await repos.todo.pullToPlan(todoId, _today);

      final item = (await repos.planItem.listByDate(_today)).single;
      expect(item.date, _today);
      expect((await todoRow(todoId)).dueDate, '2026-11-20',
          reason: 'due_date 留在待办上，plan_item 没有这一列');
    });

    /// B93 有效行口径：`deleted_at IS NULL AND status NOT IN ('done','cancelled')`。
    ///
    /// 判定放在 Dart 侧而不是 SQL 里，是为了不改本文件的 drift import（只
    /// `show Value`，`&` 运算符不可见）；判定条件与库内口径逐字一致。
    Future<List<PlanItemData>> validPlanRows(String todoId) async {
      final List<PlanItemData> rows = await (db.select(db.planItem)
            ..where((t) => t.sourceTodoId.equals(todoId)))
          .get();
      return rows
          .where(
            (PlanItemData r) =>
                r.deletedAt == null &&
                r.status != PlanStatus.done.code &&
                r.status != PlanStatus.cancelled.code,
          )
          .toList();
    }

    // B93 起 `pullToPlan` 改为「幂等改期」：重复捞取不再抛错，而是复用同一条
    // 有效计划行并改期（契约：docs/b93-dispatch-w1-core.md §3 A1.2）。
    test('同一条 todo 重复捞取是幂等改期：不抛、复用同一行、改期生效', () async {
      final todoId = await seedTodo(id: 't-twice', title: '只能捞一次');
      final String firstId = await repos.todo.pullToPlan(todoId, _today);

      // 同一天再捞一次：不抛、不建第二行、返回同一 id。
      final String againId = await repos.todo.pullToPlan(todoId, _today);
      expect(againId, firstId, reason: '复用同一条计划行，不是新建');
      expect(await validPlanRows(todoId), hasLength(1),
          reason: '不重复建计划行');

      // 换一天再捞：仍是同一行，日期被改写成新日期（改期确实生效）。
      final String nextDate = DateTime.parse(_today)
          .add(const Duration(days: 1))
          .toIso8601String()
          .substring(0, 10);
      final String movedId = await repos.todo.pullToPlan(todoId, nextDate);
      expect(movedId, firstId, reason: '改期不换行');
      final List<PlanItemData> valid = await validPlanRows(todoId);
      expect(valid, hasLength(1), reason: '一天最多一条有效计划行');
      expect(valid.single.date, nextDate, reason: '改期确实生效');
      expect(await repos.planItem.listByDate(_today), isEmpty,
          reason: '旧日期上不再有这条待办的计划行');
    });
  });

  // ===========================================================================
  // pullToPlan · 错误约定
  // ===========================================================================
  group('TodoRepository.pullToPlan 错误约定', () {
    test('待办不存在抛 StateError，且不写任何行', () async {
      await expectLater(
        () => repos.todo.pullToPlan('t-missing', _today),
        throwsA(isA<StateError>()),
      );
      expect(await repos.planItem.listByDate(_today), isEmpty);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });

    test('待办已软删抛 StateError，且不改动墓碑行', () async {
      final todoId = await seedTodo(
        id: 't-gone',
        title: '已删除的',
        deletedAt: 5555,
        createdAt: 10,
      );

      await expectLater(
        () => repos.todo.pullToPlan(todoId, _today),
        throwsA(isA<StateError>()),
      );

      final row = await todoRow(todoId);
      expect(row.deletedAt, 5555);
      expect(row.status, TodoStatus.open.code, reason: '失败必须整体不落库');
      expect(await repos.planItem.listByDate(_today), isEmpty);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });

    test('非 open 的待办抛 StateError', () async {
      for (final status in <TodoStatus>[
        TodoStatus.done,
        TodoStatus.cancelled,
        TodoStatus.archived,
      ]) {
        final todoId = await seedTodo(
          id: 't-${status.code}',
          title: '状态 ${status.code}',
          status: status.code,
          createdAt: 100,
        );

        await expectLater(
          () => repos.todo.pullToPlan(todoId, _today),
          throwsA(isA<StateError>()),
          reason: 'status=${status.code} 不该被捞进计划',
        );
        expect((await todoRow(todoId)).status, status.code);
      }
      expect(await repos.planItem.listByDate(_today), isEmpty);
    });

    test('非法日期抛 ArgumentError，todo 保持 open', () async {
      final todoId = await seedTodo(id: 't-date', title: '日期不合法');

      await expectLater(
        () => repos.todo.pullToPlan(todoId, '2026-02-30'),
        throwsArgumentError,
      );

      expect((await todoRow(todoId)).status, TodoStatus.open.code);
      expect(await repos.planItem.listByDate(_today), isEmpty);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });

  // ===========================================================================
  // oplog 接线
  // ===========================================================================
  group('TodoRepository · oplog 接线', () {
    // Task 39 W2 修正：捞取只写 plan_item 一条，不再顺带写 todo。
    test('一次捞取只写一条 upsert：plan_item（不再写 todo）', () async {
      final todoId = await seedTodo(id: 't-oplog', title: '有账可查');
      final planItemId = await repos.todo.pullToPlan(todoId, _today);

      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'plan_item' "
          "AND entity_id = '$planItemId' AND op = 'upsert'",
        ),
        1,
      );
      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId'",
        ),
        0,
        reason: '捞进计划不改 todo 行 ⇒ 不产生 todo 的 oplog',
      );
      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE device_id = '$_device'",
        ),
        1,
        reason: 'fixture 直接插库不落 oplog，这里恰好只有 plan_item 那一条',
      );
    });

    test('plan_item 那条 oplog 的 payload 带来源字段', () async {
      final todoId = await seedTodo(id: 't-payload', title: '带来源');
      final planItemId = await repos.todo.pullToPlan(todoId, _today);

      final payload = await scalar(
        "SELECT payload FROM oplog WHERE entity_table = 'plan_item' "
        "AND entity_id = '$planItemId'",
      );
      expect(payload, contains('source_type'));
      expect(payload, contains('todo'));
      expect(payload, contains('source_todo_id'));
      expect(payload, contains(todoId));
    });

    test('失败路径不写 oplog', () async {
      await expectLater(
        () => repos.todo.pullToPlan('t-none', _today),
        throwsA(isA<StateError>()),
      );
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });

  // 契约修订 H：待办池必须有数据来源。`create` 是唯一的新建入口，
  // 它必须「落库 + 落 oplog + 立刻能被 listOpen 读到」三件事同时成立。
  group('create', () {
    test('写入 todo 行并返回 id，字段按入参落库（标题去空白）', () async {
      final id = await repos.todo.create(
        title: '  写周报  ',
        detail: '本周进展',
        estMinutes: 30,
        dueDate: _today,
        // 落库值是领域枚举的 `code`（'Q1' / 'A'），库里 CHECK 约束按大写校验。
        quadrant: Quadrant.q1.code,
        priorityAbc: PriorityAbc.a.code,
      );

      expect(id, isNotEmpty);

      final rows = await repos.todo.listOpen();
      expect(rows, hasLength(1));
      final todo = rows.single;
      expect(todo.id, id);
      expect(todo.title, '写周报');
      expect(todo.detail, '本周进展');
      expect(todo.estMinutes, 30);
      expect(todo.dueDate, _today);
      expect(todo.quadrant, Quadrant.q1);
      expect(todo.priorityAbc, PriorityAbc.a);
      expect(todo.status, TodoStatus.open);
    });

    test('省略字段时落 NULL / 默认值，status 默认 open', () async {
      final id = await repos.todo.create(title: '只填标题');

      final rows = await repos.todo.listOpen();
      expect(rows, hasLength(1));
      final todo = rows.single;
      expect(todo.id, id);
      expect(todo.detail, '');
      expect(todo.estMinutes, isNull);
      expect(todo.dueDate, isNull);
      expect(todo.quadrant, isNull);
      expect(todo.priorityAbc, isNull);
      expect(todo.status, TodoStatus.open);
    });

    test('走 oplog：新建恰好留一条 todo upsert 记录', () async {
      final id = await repos.todo.create(title: '留痕');

      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$id'",
        ),
        1,
      );
    });

    test('空标题抛 ArgumentError，不落行也不落 oplog', () async {
      await expectLater(
        () => repos.todo.create(title: '   '),
        throwsA(isA<ArgumentError>()),
      );

      expect(await scalar('SELECT COUNT(*) FROM todo'), 0);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });

  // ===========================================================================
  // listWithDone（B39）
  // ===========================================================================
  // 列表页要给「完成」列画 ✅，就必须看得见已完成的行；但它不是垃圾桶：
  // cancelled / archived / 已删除都不该出现在池子里。
  group('TodoRepository.listWithDone', () {
    test('带上已完成的、排除 cancelled / archived / 已删除', () async {
      await seedTodo(id: 't-open', title: '还没做', createdAt: 100);
      await seedTodo(
        id: 't-done',
        title: '做完了',
        status: TodoStatus.done.code,
        createdAt: 200,
      );
      await seedTodo(
        id: 't-cancelled',
        title: '取消了',
        status: TodoStatus.cancelled.code,
        createdAt: 300,
      );
      await seedTodo(
        id: 't-archived',
        title: '归档了',
        status: TodoStatus.archived.code,
        createdAt: 400,
      );
      await seedTodo(
        id: 't-deleted',
        title: '删了',
        createdAt: 500,
        deletedAt: 900,
      );

      final todos = await repos.todo.listWithDone();

      expect(todos.map((t) => t.id), <String>['t-open', 't-done']);
      expect(todos.last.status, TodoStatus.done);
    });

    test('与 listOpen 同序：created_at 升序、id 破平局', () async {
      // 故意乱序插入，且两条 created_at 相同。
      await seedTodo(id: 'b', title: '同刻二', createdAt: 1000);
      await seedTodo(id: 'c', title: '第三', createdAt: 2000);
      await seedTodo(
        id: 'a',
        title: '同刻一',
        status: TodoStatus.done.code,
        createdAt: 1000,
      );

      expect(
        (await repos.todo.listWithDone()).map((t) => t.id),
        <String>['a', 'b', 'c'],
      );
      expect(
        (await repos.todo.listOpen()).map((t) => t.id),
        <String>['b', 'c'],
        reason: '同一套排序口径：摘掉 done 之后顺序不变',
      );
    });

    test('空池返回空列表', () async {
      expect(await repos.todo.listWithDone(), isEmpty);
    });
  });

  // ===========================================================================
  // markDone（B39）
  // ===========================================================================
  group('TodoRepository.markDone', () {
    test('open → done：写 status / completed_at，从 listOpen 退出', () async {
      final todoId = await seedTodo(id: 't-done-me', title: '勾掉我', rev: 7);

      await repos.todo.markDone(todoId);

      final row = await todoRow(todoId);
      expect(row.status, TodoStatus.done.code);
      expect(row.completedAt, isNotNull);
      expect(row.updatedAt, row.completedAt, reason: '一次写入只留一个时间戳');
      expect(row.deletedAt, isNull, reason: '完成 ≠ 删除，不写墓碑');
      expect(await repos.todo.listOpen(), isEmpty);
      expect((await repos.todo.listWithDone()).single.id, todoId);
    });

    test('恰好留一条 todo upsert 的 oplog，payload 带 completed_at', () async {
      final todoId = await seedTodo(id: 't-done-oplog', title: '留痕');

      await repos.todo.markDone(todoId);

      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId' AND op = 'upsert'",
        ),
        1,
      );
      final payload = await scalar(
        "SELECT payload FROM oplog WHERE entity_table = 'todo' "
        "AND entity_id = '$todoId'",
      );
      expect(payload, contains('completed_at'));
      expect(payload, contains('done'));
    });

    test('二次 markDone 幂等：completed_at 不变、不写第二笔', () async {
      final todoId = await seedTodo(id: 't-twice-done', title: '勾两次');
      await repos.todo.markDone(todoId);
      final first = await todoRow(todoId);

      await repos.todo.markDone(todoId);

      final after = await todoRow(todoId);
      expect(after.completedAt, first.completedAt,
          reason: 'completed_at 保留首次勾选的时间');
      expect(after.updatedAt, first.updatedAt);
      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId'",
        ),
        1,
        reason: '幂等路径直接返回，不再落 oplog',
      );
    });

    test('不碰 plan_item：已有计划行的完成状态与 done_at 都不变', () async {
      final todoId = await seedTodo(id: 't-done-plan', title: '有计划行');
      final planItemId = await repos.todo.pullToPlan(todoId, _today);

      await repos.todo.markDone(todoId);

      final plan = (await repos.planItem.listByDate(_today)).single;
      expect(plan.id, planItemId);
      expect(plan.status, PlanStatus.pending.code);
      expect(
        await scalar('SELECT COUNT(*) FROM plan_item WHERE done_at IS NOT NULL'),
        0,
        reason: '池子里的勾选不替用户确认某一天的执行（C7）',
      );
    });

    test('不存在 / 已删除 / cancelled / archived 一律 StateError 且不写任何行',
        () async {
      await expectLater(
        () => repos.todo.markDone('t-missing'),
        throwsA(isA<StateError>()),
      );

      for (final status in <TodoStatus>[
        TodoStatus.cancelled,
        TodoStatus.archived,
      ]) {
        final id = await seedTodo(
          id: 't-${status.code}-done',
          title: '状态 ${status.code}',
          status: status.code,
          createdAt: 100,
        );
        await expectLater(
          () => repos.todo.markDone(id),
          throwsA(isA<StateError>()),
          reason: 'status=${status.code} 不该被标记完成',
        );
        expect((await todoRow(id)).status, status.code);
      }

      final gone = await seedTodo(
        id: 't-gone-done',
        title: '已删除',
        deletedAt: 4242,
        createdAt: 10,
      );
      await expectLater(
        () => repos.todo.markDone(gone),
        throwsA(isA<StateError>()),
      );
      expect((await todoRow(gone)).deletedAt, 4242);

      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
      expect(
        await scalar("SELECT COUNT(*) FROM todo WHERE status = 'done'"),
        0,
      );
    });
  });

  // ===========================================================================
  // markUndone（B40 C13：勾错了能点回去）
  // ===========================================================================
  group('TodoRepository.markUndone', () {
    test('done → open：清 status / completed_at，回到 listOpen', () async {
      final todoId = await seedTodo(id: 't-undo-me', title: '勾错了', rev: 3);
      await repos.todo.markDone(todoId);
      expect(await repos.todo.listOpen(), isEmpty);

      await repos.todo.markUndone(todoId);

      final row = await todoRow(todoId);
      expect(row.status, TodoStatus.open.code);
      expect(row.completedAt, isNull, reason: '取消完成要把 completed_at 清回 NULL');
      expect(row.deletedAt, isNull, reason: '取消完成 ≠ 删除');
      expect(row.rev, 3, reason: '状态回滚不算删除，rev 不动');
      expect((await repos.todo.listOpen()).single.id, todoId);
      expect((await repos.todo.listWithDone()).single.id, todoId);
    });

    test('恰好补一条 todo upsert 的 oplog，payload 带 open 与 completed_at',
        () async {
      final todoId = await seedTodo(id: 't-undo-oplog', title: '留痕');
      await repos.todo.markDone(todoId);

      await repos.todo.markUndone(todoId);

      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId' AND op = 'upsert'",
        ),
        2,
        reason: 'markDone 一笔 + markUndone 一笔，各留一条痕迹',
      );
      final payload = await scalar(
        "SELECT payload FROM oplog WHERE entity_table = 'todo' "
        "AND entity_id = '$todoId' ORDER BY created_at DESC, id DESC LIMIT 1",
      );
      expect(payload, contains('completed_at'));
      expect(payload, contains('open'));
    });

    test('本来就是 open ⇒ 幂等返回，不写第二笔', () async {
      final todoId = await seedTodo(id: 't-undo-open', title: '还没做完');
      final before = await todoRow(todoId);

      await repos.todo.markUndone(todoId);

      final after = await todoRow(todoId);
      expect(after.status, TodoStatus.open.code);
      expect(after.updatedAt, before.updatedAt);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });

    test('不存在 / 已删除 / cancelled / archived 一律 StateError 且不写任何行',
        () async {
      await expectLater(
        () => repos.todo.markUndone('t-missing'),
        throwsA(isA<StateError>()),
      );

      for (final status in <TodoStatus>[
        TodoStatus.cancelled,
        TodoStatus.archived,
      ]) {
        final id = await seedTodo(
          id: 't-${status.code}-undo',
          title: '状态 ${status.code}',
          status: status.code,
          createdAt: 100,
        );
        await expectLater(
          () => repos.todo.markUndone(id),
          throwsA(isA<StateError>()),
          reason: 'status=${status.code} 不该被取消完成',
        );
        expect((await todoRow(id)).status, status.code);
      }

      final gone = await seedTodo(
        id: 't-gone-undo',
        title: '已删除',
        status: TodoStatus.done.code,
        deletedAt: 4242,
        createdAt: 10,
      );
      await expectLater(
        () => repos.todo.markUndone(gone),
        throwsA(isA<StateError>()),
      );
      expect((await todoRow(gone)).deletedAt, 4242);

      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });

  // ===========================================================================
  // softDelete（B40 C12：删除只写墓碑，绝不物理删）
  // ===========================================================================
  group('TodoRepository.softDelete', () {
    test('写墓碑 + op=delete + rev+1，行本体仍留在库里', () async {
      final todoId = await seedTodo(id: 't-del', title: '删掉我', rev: 7);

      await repos.todo.softDelete(todoId);

      final row = await todoRow(todoId);
      expect(row.deletedAt, isNotNull);
      expect(row.updatedAt, row.deletedAt, reason: '一次写入只留一个时间戳');
      expect(row.rev, 8, reason: '删除也是一次写入，rev 必须 +1');
      expect(
        await scalar("SELECT COUNT(*) FROM todo WHERE id = '$todoId'"),
        1,
        reason: '软删不物理删行',
      );
      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId' AND op = 'delete'",
        ),
        1,
      );
    });

    test('软删后从 listOpen / listWithDone 双双退出', () async {
      final todoId = await seedTodo(id: 't-del-list', title: '列表里消失');

      await repos.todo.softDelete(todoId);

      expect(await repos.todo.listOpen(), isEmpty);
      expect(await repos.todo.listWithDone(), isEmpty);
    });

    test('不存在 / 已软删一律 StateError，且不写第二笔、不动 rev', () async {
      await expectLater(
        () => repos.todo.softDelete('t-missing'),
        throwsA(isA<StateError>()),
      );

      final gone = await seedTodo(
        id: 't-del-twice',
        title: '删两次',
        deletedAt: 4242,
        createdAt: 10,
        rev: 5,
      );
      await expectLater(
        () => repos.todo.softDelete(gone),
        throwsA(isA<StateError>()),
      );
      final row = await todoRow(gone);
      expect(row.deletedAt, 4242, reason: '墓碑时间戳保持首次删除的值');
      expect(row.rev, 5);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });

    test('不级联 plan_item：已排进计划的行原样保留（C12）', () async {
      final todoId = await seedTodo(id: 't-del-plan', title: '删了但计划还在');
      final planItemId = await repos.todo.pullToPlan(todoId, _today);

      await repos.todo.softDelete(todoId);

      final plan = (await repos.planItem.listByDate(_today)).single;
      expect(plan.id, planItemId);
      expect(plan.sourceTodoId, todoId, reason: '计划行仍指向那条已删待办');
      expect(plan.status, PlanStatus.pending.code);
      expect(
        await scalar("SELECT COUNT(*) FROM plan_item WHERE deleted_at IS NOT NULL"),
        0,
        reason: '删除待办不连带抹掉某一天的安排',
      );
    });
  });

  // ===========================================================================
  // setTitle（B80 W1：待办池就地编辑标题）
  // ===========================================================================
  group('TodoRepository.setTitle', () {
    test('改标题后 listOpen / listWithDone 读到的都是新标题，oplog +1', () async {
      final todoId = await seedTodo(id: 't-set-title', title: '旧标题', rev: 3);

      await repos.todo.setTitle(todoId, '  新标题  ');

      final row = await todoRow(todoId);
      expect(row.title, '新标题', reason: '落库值取 trim() 后的结果，与 create 同口径');
      expect(row.rev, 4, reason: '字段级更新也是一次写入，rev 必须 +1');
      expect((await repos.todo.listOpen()).single.title, '新标题');
      expect((await repos.todo.listWithDone()).single.title, '新标题');
      expect(
        await scalar(
          "SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo' "
          "AND entity_id = '$todoId' AND op = 'upsert'",
        ),
        1,
      );
      final payload = await scalar(
        "SELECT payload FROM oplog WHERE entity_table = 'todo' "
        "AND entity_id = '$todoId'",
      );
      expect(payload, contains('title'), reason: '只有标题这一列进 payload');
    });

    test('空串 / 全空白标题被拒，库中标题保持原值且不落 oplog', () async {
      final todoId = await seedTodo(id: 't-title-empty', title: '原样', rev: 2);

      for (final bad in <String>['', '   ', '\t\n']) {
        await expectLater(
          () => repos.todo.setTitle(todoId, bad),
          throwsA(isA<ArgumentError>()),
          reason: '空标题必须被拒：${bad.codeUnits}',
        );
      }

      final row = await todoRow(todoId);
      expect(row.title, '原样', reason: '被拒的调用不留下任何写入');
      expect(row.rev, 2);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });

    test('重复设为同一标题幂等：不写第二笔，也不动 rev / updated_at', () async {
      final todoId = await seedTodo(id: 't-title-twice', title: '同值');
      await repos.todo.setTitle(todoId, '同值');
      final first = await todoRow(todoId);
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0,
          reason: '值没变 = 没有变更，不写脏日志');

      await repos.todo.setTitle(todoId, '  同值  ');

      final after = await todoRow(todoId);
      expect(after.rev, first.rev);
      expect(after.updatedAt, first.updatedAt);
    });
  });

  // ===========================================================================
  // setQuadrant（B80 W1：重要 / 紧急由象限派生，只落一列）
  // ===========================================================================
  group('TodoRepository.setQuadrant', () {
    test('四个象限逐一切换：quadrant 列与派生 isImportant / isUrgent 一致', () async {
      final todoId = await seedTodo(id: 't-set-quad', title: '切象限');

      for (final q in Quadrant.values) {
        await repos.todo.setQuadrant(todoId, q);

        final row = await todoRow(todoId);
        expect(row.quadrant, q.code, reason: '落库值必须是 ${q.code}');
        final todo = (await repos.todo.listOpen()).single;
        expect(todo.quadrant, q);
        final parsed = todo.quadrant!;
        expect(parsed.isImportant, q.isImportant);
        expect(parsed.isUrgent, q.isUrgent);
      }

      expect(
        await scalar('SELECT COUNT(*) FROM oplog'),
        Quadrant.values.length,
        reason: '每次切换都留一笔 oplog',
      );
    });
  });

  // ===========================================================================
  // setDueDate（B80 W1：到期时间维持纯日期，null = 清除）
  // ===========================================================================
  group('TodoRepository.setDueDate', () {
    test('写入日期后能读回，传 null 后到期时间被清成 NULL（不是空串）', () async {
      final todoId = await seedTodo(id: 't-set-due', title: '设到期');

      await repos.todo.setDueDate(todoId, '2026-03-01');
      expect((await todoRow(todoId)).dueDate, '2026-03-01');
      expect((await repos.todo.listOpen()).single.dueDate, '2026-03-01');

      await repos.todo.setDueDate(todoId, null);
      expect((await todoRow(todoId)).dueDate, isNull);
      expect(
        await scalar("SELECT COUNT(*) FROM todo WHERE due_date = ''"),
        0,
        reason: '清除是置 NULL，不是写空串',
      );
    });

    test('非法日期抛 ArgumentError，到期时间保持原值且不落 oplog', () async {
      final todoId = await seedTodo(
        id: 't-due-bad',
        title: '非法日期',
        dueDate: '2026-01-02',
      );

      await expectLater(
        () => repos.todo.setDueDate(todoId, '2026-13-01'),
        throwsA(isA<ArgumentError>()),
      );

      expect((await todoRow(todoId)).dueDate, '2026-01-02');
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });

  // ===========================================================================
  // 字段级更新的越界与错误约定
  // ===========================================================================
  group('TodoRepository 字段级更新 · 边界', () {
    test('三个 setter 都不动 status / completed_at / deleted_at', () async {
      final todoId = await seedTodo(id: 't-no-touch', title: '别碰其它列');
      await repos.todo.markDone(todoId);
      final done = await todoRow(todoId);

      await repos.todo.setTitle(todoId, '改了标题');
      await repos.todo.setQuadrant(todoId, Quadrant.q1);
      await repos.todo.setDueDate(todoId, '2026-05-06');

      final after = await todoRow(todoId);
      expect(after.title, '改了标题');
      expect(after.quadrant, Quadrant.q1.code);
      expect(after.dueDate, '2026-05-06');
      expect(after.status, TodoStatus.done.code);
      expect(after.completedAt, done.completedAt, reason: '完成时刻不该被编辑改写');
      expect(after.deletedAt, isNull, reason: '编辑 ≠ 删除，不写墓碑');
      expect(
        await scalar("SELECT COUNT(*) FROM oplog WHERE entity_table = 'todo'"),
        4,
        reason: 'markDone 一笔 + 三个 setter 各一笔',
      );
    });

    test('不存在 / 已软删的 todo 一律 StateError，且不写任何行', () async {
      await expectLater(
        () => repos.todo.setTitle('t-missing', 'x'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => repos.todo.setQuadrant('t-missing', Quadrant.q2),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => repos.todo.setDueDate('t-missing', '2026-01-01'),
        throwsA(isA<StateError>()),
      );

      final gone = await seedTodo(
        id: 't-gone-field',
        title: '墓碑',
        deletedAt: 4242,
        createdAt: 10,
        rev: 5,
      );
      await expectLater(
        () => repos.todo.setTitle(gone, 'x'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => repos.todo.setQuadrant(gone, Quadrant.q3),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => repos.todo.setDueDate(gone, null),
        throwsA(isA<StateError>()),
      );

      final row = await todoRow(gone);
      expect(row.title, '墓碑');
      expect(row.quadrant, isNull);
      expect(row.dueDate, isNull);
      expect(row.rev, 5, reason: '被拒的调用不动 rev');
      expect(await scalar('SELECT COUNT(*) FROM oplog'), 0);
    });
  });
}