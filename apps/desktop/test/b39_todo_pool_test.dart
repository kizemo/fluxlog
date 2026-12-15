// apps/desktop/test/b39_todo_pool_test.dart
//
// B39 批次验收：待办池「表单精简」+「完成勾选」。
//
// 钉子（`docs/b39-plan.md` §4.3 A–E）：
//   1. 表单只剩 标题 / 到期 / 紧急 / 重要 + 唯一动作「加入主页计划」；
//      预估、起始时间、ABC、象限四类控件整体退场；
//   2. 两轴都不点 ⇒ 不紧急 / 不重要 ⇒ 象限 Q4，写库不留 NULL（C3）；
//   3. 点一次 = 建待办 + **立刻**加入主页计划；落点 = **主页当前显示日**，
//      `due_date` 只记在待办上、不参与落点（B93 需求 1 起取代 B39 C6）；
//   4. 勾「完成」⇒ 行内变 ✅、该行「加入计划」动作消失，这条**挪进右栏「已完成」
//      分组**（C10 / C11；B43 需求 ④ 把「从右栏消失」改成「进已完成分组」）。
//
// B40 同步（`docs/b40-plan.md` C3 / C11 / C14，规格变更非弱化）：表单动作改
//  「确认」+「取消」，「捞入」退场改「删除」，列表列改「重要性 / 紧急性」。
//  第 4 条的「两个动作消失」随之改为「只剩删除」，断言在下方按新口径重写。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/shell/tool_rail.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

const ValueKey<String> _kTitle = ValueKey<String>('todo-new-title');
const ValueKey<String> _kDue = ValueKey<String>('todo-new-due');
const ValueKey<String> _kSubmit = ValueKey<String>('todo-new-submit');
const ValueKey<String> _kEmpty = ValueKey<String>('todo-pool-empty');
const ValueKey<String> _kError = ValueKey<String>('todo-pool-error');

// 实现契约 C 钉死的四个芯片 key。
const ValueKey<String> _kUrgent = ValueKey<String>('todo-new-urgent-urgent');
const ValueKey<String> _kNotUrgent =
    ValueKey<String>('todo-new-urgent-noturgent');
const ValueKey<String> _kImportant =
    ValueKey<String>('todo-new-important-important');
const ValueKey<String> _kNotImportant =
    ValueKey<String>('todo-new-important-notimportant');

/// 内存真库 + 真仓储 + 固定今天 / 选中日。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b39-todo-pool-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 只挂池子页（内容体，宿主由 [LedgerShell] 提供）。
  Future<void> mount(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // 池子页文案走 `AppLocalizations.of(context)`，缺 L10nScope 会抛错。
        child: l10nScope(
          MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: const LedgerShell(
              content: TodoPoolPage(),
              currentNavId: 'inbox',
            ),
          ),
        ),
      ),
    );
  }

  /// 池子页 + 生产右轨并排挂：验证「完成后挪进右栏『已完成』分组」时用的是真右轨，
  /// 不是测试里另拼一份清单。
  Future<void> mountWithRail(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ToolRail(panels: todayRailPanels(context)),
                    const Expanded(
                      child: LedgerShell(
                        content: TodoPoolPage(),
                        currentNavId: 'inbox',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 撑高测试面：表单 + 表格在 800×600 下会被挤。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 3000);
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
  testWidgets('表单只剩标题/到期/两条轴 + 唯一动作，两轴都不点落 Q4', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    expect(find.byKey(_kEmpty), findsOneWidget);

    // 两条轴的四个选项都在（C3 / C4），互斥由「点谁就选谁」保证。
    expect(find.byKey(_kUrgent), findsOneWidget);
    expect(find.byKey(_kNotUrgent), findsOneWidget);
    expect(find.byKey(_kImportant), findsOneWidget);
    expect(find.byKey(_kNotImportant), findsOneWidget);

    // 退场控件：起始时间 / ABC / 象限选择器一律不再渲染。
    expect(find.text('起始时间'), findsNothing);
    for (final gone in <String>['A', 'B', 'C', 'Q1', 'Q2', 'Q3', 'Q4']) {
      expect(find.text(gone), findsNothing, reason: '旧控件残留：$gone');
    }
    // 池子空 ⇒ 表单只剩「确认」+「取消」两枚动作（B40 C3 / C4）。
    expect(find.text('确认'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);

    await tester.enterText(find.byKey(_kTitle), '只填标题');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    expect(find.byKey(_kError), findsNothing);
    expect(find.byKey(_kEmpty), findsNothing);
    expect(find.text('只填标题'), findsOneWidget);

    final todo =
        (await tester.runAsync(() => harness.repos.todo.listOpen()))!.single;
    expect(todo.quadrant, Quadrant.q4, reason: '两轴都没点 ⇒ 不紧急/不重要 ⇒ Q4');
    expect(todo.priorityAbc, isNull);
    expect(todo.estMinutes, isNull);
    expect(todo.dueDate, isNull);

    final plans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(plans, hasLength(1), reason: '点一次就排进今天（C6）');
    expect(plans!.single.title, '只填标题');
    expect(plans.single.sourceTodoId, todo.id);
    expect(plans.single.quadrant, Quadrant.q4.code);
    expect(plans.single.plannedStart, isNull);

    // 「完成」列在标题之前，且未完成行给的是勾选框。
    expect(
      find.descendant(
        of: find.byType(TodoPoolPage),
        matching: find.text('完成'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey<String>('todo-done-${todo.id}')),
      findsOneWidget,
    );

    await _flushTimers(tester);
  });

  testWidgets('到期日与落点解耦：填了仍进当前显示日，到期日照写待办', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    await tester.enterText(find.byKey(_kTitle), '有截止日');
    await tester.enterText(find.byKey(_kDue), '2026-11-20');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    expect(find.byKey(_kError), findsNothing);
    // 到期日照旧显示在池子行上（写库事实的界面侧证据）。
    expect(find.text('2026-11-20'), findsOneWidget);

    // B93 需求 1 的前半：到期日原样写进 `todo.due_date`。
    final openAfterDue = (await tester.runAsync(
      () => harness.repos.todo.listOpen(),
    ))!;
    final withDue = openAfterDue.firstWhere((todo) => todo.title == '有截止日');
    expect(
      withDue.dueDate,
      '2026-11-20',
      reason: '到期日照写 todo.due_date，与计划落点解耦（B93 需求 1）',
    );

    // B93 需求 1 的后半：计划落点 = 主页当前显示日（夹具里即 `_today`）。
    final landingPlans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(
      landingPlans,
      hasLength(1),
      reason: '落点 = 主页当前显示日（B93 需求 1）',
    );
    final landingPlan = landingPlans!.single;
    expect(landingPlan.title, '有截止日');
    expect(landingPlan.sourceTodoId, withDue.id);
    expect(
      await tester.runAsync(
        () => harness.repos.planItem.listByDate('2026-11-20'),
      ),
      isEmpty,
      reason: '到期日不再决定落点（B93 需求 1 覆盖 B39 C6）',
    );

    // 第二次：到期日留空 ⇒ 同样进当前显示日；提交后表单已清空，不必手动清。
    await tester.enterText(find.byKey(_kTitle), '没截止日');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    final todayPlans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(todayPlans, hasLength(2), reason: '两条都落在当前显示日');
    final todayRows = todayPlans!;
    expect(
      todayRows.map((plan) => plan.title),
      containsAll(<String>['有截止日', '没截止日']),
    );
    final openTodos = (await tester.runAsync(
      () => harness.repos.todo.listOpen(),
    ))!;
    expect(openTodos, hasLength(2));
    expect(
      openTodos.firstWhere((todo) => todo.title == '没截止日').dueDate,
      isNull,
      reason: '到期日留空 ⇒ 不写 todo.due_date',
    );

    await _flushTimers(tester);
  });

  testWidgets('勾选完成 ⇒ 行内 ✅、动作消失、该条挪进右栏「已完成」分组', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(title: '勾掉我'),
    ))!;
    await harness.mountWithRail(tester);
    await _settle(tester);

    final railText = find.descendant(
      of: find.byType(ToolRail),
      matching: find.text('勾掉我'),
    );
    expect(railText, findsOneWidget, reason: '未完成时右栏看得见');

    await tester.tap(find.byKey(ValueKey<String>('todo-done-$todoId')));
    await _settle(tester);

    // 行还在（看得见结果），勾选框换成 ✅。
    expect(
      find.byKey(ValueKey<String>('todo-row-$todoId')),
      findsOneWidget,
      reason: '完成的行不消失',
    );
    expect(
      find.byKey(ValueKey<String>('todo-done-mark-$todoId')),
      findsOneWidget,
    );
    expect(find.byKey(ValueKey<String>('todo-done-$todoId')), findsNothing);
    // 已完成行不再给「加入计划」；删除仍在（B40 C10 / C14）。
    expect(find.byKey(ValueKey<String>('todo-plan-$todoId')), findsNothing);
    expect(find.byKey(ValueKey<String>('todo-delete-$todoId')), findsOneWidget);
    // B76 需求 ①：已完成的待办**整条从右栏消失**。B43 的「已完成」分组
    // （标题 `rail-todo-group-done` + 只读行 `rail-todo-done-<id>`）已整体移除。
    expect(
      find.byKey(ValueKey<String>('rail-todo-$todoId')),
      findsNothing,
      reason: '未完成列表里不该再有它',
    );
    expect(
      find.byKey(const ValueKey<String>('rail-todo-group-done')),
      findsNothing,
      reason: '右栏不再有「已完成」分组标题',
    );
    expect(
      find.byKey(ValueKey<String>('rail-todo-done-$todoId')),
      findsNothing,
      reason: '右栏不再有已完成行',
    );
    expect(railText, findsNothing, reason: '已完成行不再出现在右栏');

    final row = (await tester.runAsync(
      () => harness.repos.todo.listWithDone(),
    ))!
        .single;
    expect(row.id, todoId);
    expect(row.status, TodoStatus.done);
    expect(row.completedAt, isNotNull);
    expect(await tester.runAsync(() => harness.repos.todo.listOpen()), isEmpty);

    await _flushTimers(tester);
  });
}