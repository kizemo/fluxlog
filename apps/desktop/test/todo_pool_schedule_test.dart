// apps/desktop/test/todo_pool_schedule_test.dart
//
// B2 §7.5 原先钉的是「表单加可选起始时间」。B39 按 `docs/b39-plan.md`
// 把起始时间整个撤掉（表单只留 标题 / 截止日期 / 紧急 / 重要），
// 「排期」改为提交即入计划（C6）。本文件因此改写为新的日期落点契约，
// 旧断言逐条登记在 `reports/b39-w1-report.md`：
//
// 钉子：
//   1. 表单不再有起始时间控件（撤场事实，不是缺陷）；
//   2. 到期日留空 ⇒ 计划落今天；
//   3. 到期日填了 ⇒ 计划仍落**当前显示日**，到期日只记在待办上（B93 需求 1）；
//   4. 到期日非法 ⇒ 行内报错且不写库（等价于旧的「非法格式」例）。
//
// 「已填时间」是派生事实（§0）：徽标文案由未删除的 `plan_item` 反算，
// 不新增任何列。B39 不再写 `planned_start`，所以徽标恒不出现。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

const ValueKey<String> _kTitle = ValueKey<String>('todo-new-title');
const ValueKey<String> _kDue = ValueKey<String>('todo-new-due');
const ValueKey<String> _kSubmit = ValueKey<String>('todo-new-submit');
const ValueKey<String> _kError = ValueKey<String>('todo-pool-error');

/// 内存真库 + 真仓储 + 固定今天/选中日。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'todo-schedule-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  Future<void> mount(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // 池子页文案走 `AppLocalizations.of(context)`，缺 L10nScope 会抛错。
        child: l10nScope(
          const MaterialApp(
            home: LedgerShell(content: TodoPoolPage(), currentNavId: 'inbox'),
          ),
        ),
      ),
    );
  }
}

void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  testWidgets('表单不再有起始时间控件：只有一条日期输入', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    expect(find.text('起始时间'), findsNothing);
    expect(find.byKey(const ValueKey<String>('todo-new-start')), findsNothing);
    expect(find.byKey(_kDue), findsOneWidget);
    expect(find.byKey(_kSubmit), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('到期日留空 ⇒ 计划落在今天', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    await tester.enterText(find.byKey(_kTitle), '不填到期日');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    expect(find.byKey(_kError), findsNothing);
    final open = await tester.runAsync(() => harness.repos.todo.listOpen());
    expect(open, hasLength(1));

    final plans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(plans, hasLength(1), reason: '没填到期日 ⇒ 进今天（C6）');
    final plan = plans!.single;
    expect(plan.title, '不填到期日');
    expect(plan.sourceType, 'todo');
    expect(plan.sourceTodoId, open!.single.id);
    expect(plan.plannedStart, isNull, reason: 'B39 不再写起始时间');
    expect(plan.plannedEnd, isNull, reason: 'B39 不再写结束时间');
    expect(plan.status, 'pending');

    // 没有 planned_start ⇒ 「已排期 hh:mm」徽标不该出现。
    expect(find.textContaining('已排期'), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('到期日填了 ⇒ 计划仍落当前显示日，到期日只记在待办上', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    await tester.enterText(find.byKey(_kTitle), '有到期日');
    await tester.enterText(find.byKey(_kDue), '2026-11-20');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    expect(find.byKey(_kError), findsNothing);

    // B93 需求 1 的前半：到期日原样写进 `todo.due_date`。
    final open = await tester.runAsync(() => harness.repos.todo.listOpen());
    expect(open, hasLength(1));
    expect(
      open!.single.dueDate,
      '2026-11-20',
      reason: '到期日照写 todo.due_date（B93 需求 1）',
    );

    // B93 需求 1 的后半：计划落点 = 主页当前显示日（夹具里即 `_today`）。
    final plans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(plans, hasLength(1), reason: '落点 = 主页当前显示日（B93 需求 1）');
    final plan = plans!.single;
    expect(plan.title, '有到期日');
    expect(plan.sourceTodoId, open.single.id);
    expect(plan.plannedStart, isNull);
    expect(
      await tester.runAsync(
        () => harness.repos.planItem.listByDate('2026-11-20'),
      ),
      isEmpty,
      reason: '到期日不再决定落点（B93 需求 1 覆盖 B39 C6）',
    );

    await _flushTimers(tester);
  });

  testWidgets('到期日非法 ⇒ 行内报错且不写库', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    await tester.enterText(find.byKey(_kTitle), '日期非法');
    await tester.enterText(find.byKey(_kDue), '2026-02-30');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    expect(find.byKey(_kError), findsOneWidget);
    // 逐字复用仓储层的日历日校验消息（repositories.dart:55）：报错必须点名日期。
    expect(find.text('必须是合法的 YYYY-MM-DD 日历日'), findsOneWidget);
    expect(find.byKey(_kDue), findsOneWidget, reason: '报错后输入框仍在，可改写');
    expect(await tester.runAsync(() => harness.repos.todo.listOpen()), isEmpty);
    expect(
      await tester.runAsync(() => harness.repos.planItem.listByDate(_today)),
      isEmpty,
    );

    await _flushTimers(tester);
  });
}