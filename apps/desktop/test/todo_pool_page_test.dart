// apps/desktop/test/todo_pool_page_test.dart
//
// W3 装配的 #3 闭环：B1 验收记录第 5 节遗留「待办捞取入口缺失」。
//
// B39 之后本文件的钉子换成新表单口径（旧断言逐条登记在
// `reports/b39-w1-report.md`，只改口径、不放宽强度）：
//   1. 新建待办点**一次**就落库并排进计划（「加入主页计划」是唯一动作）；
//   2. 空标题 / 非法到期日都在行内报错，且不写库；
//   3. 表头六列 —— 最左「完成」是 B39 新增，其余五列仍是
//      标题 / 重要性 / 紧急性 / 到期；「领域」列不存在（`todo` 表没有 `domain`）。
import 'package:core_data/core_data.dart';
// `Todo` 在 core_db 里是 drift 表类、在 core_domain 里是实体，本文件只取实体。
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/date_picker_sheet.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

const ValueKey<String> _kTitle = ValueKey<String>('todo-new-title');
const ValueKey<String> _kDue = ValueKey<String>('todo-new-due');
const ValueKey<String> _kSubmit = ValueKey<String>('todo-new-submit');
const ValueKey<String> _kEmpty = ValueKey<String>('todo-pool-empty');
const ValueKey<String> _kError = ValueKey<String>('todo-pool-error');

/// 内存真库 + 真仓储 + 固定今天/选中日。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'todo-pool-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
      ],
    );
    // LIFO ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 待办池是内容体，宿主由 [LedgerShell] 提供。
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

/// 撑高测试面：表单 + 表格在 800×600 下会被挤。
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
  testWidgets('新建待办一次点击 ⇒ 池子出现该行 + 当天计划立刻 +1', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    // 空态：池子还没东西。
    expect(find.byKey(_kEmpty), findsOneWidget);

    await tester.enterText(find.byKey(_kTitle), '把周报写完');
    // 两条轴都点成「是」⇒ Q1（重要且紧急）。
    await tester.tap(find.byKey(const ValueKey<String>('todo-new-urgent-urgent')));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('todo-new-important-important')),
    );
    await tester.pump();
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    // 池子出现这一行，空态消失。
    expect(find.byKey(_kEmpty), findsNothing);
    expect(find.text('把周报写完'), findsOneWidget);
    expect(find.byKey(_kError), findsNothing);

    // 字段口径：象限 Q1 落了库；预估 / ABC 已不在表单里，故为 NULL。
    final open = await tester.runAsync(() => harness.repos.todo.listOpen());
    expect(open, hasLength(1));
    final todo = open!.single;
    expect(todo.title, '把周报写完');
    expect(todo.quadrant, Quadrant.q1);
    expect(todo.priorityAbc, isNull);
    expect(todo.estMinutes, isNull);

    // 唯一动作顺带排期：当天计划已经 +1，且快照没有预估 / ABC。
    final plans = await tester.runAsync(
      () => harness.repos.planItem.listByDate(_today),
    );
    expect(plans, hasLength(1));
    expect(plans!.single.title, '把周报写完');
    expect(plans.single.sourceTodoId, todo.id);
    expect(plans.single.priorityAbc, isNull);
    expect(plans.single.estMinutes, isNull);

    // 加入计划**不改完成状态** ⇒ 这一行仍留在池子，空态不许回来。
    expect(find.byKey(_kEmpty), findsNothing);
    final stillOpen =
        (await tester.runAsync(() => harness.repos.todo.listOpen()))!;
    expect(stillOpen, hasLength(1));
    expect(stillOpen.single.id, todo.id);

    // 同一天再点「加入主页计划」⇒ B93 起是**幂等改期**，不再报「幂等守卫」错：
    // `pullToPlan` 见到既有有效行就走 `_rescheduleTodoPlan`，同一天、同一时刻时
    // `changedFields` 为空 ⇒ 既不新建行、也不改时间戳（repositories.dart:1535）。
    // 跨日改期（日期真被改写）由 `b93_main_page_plan_test.dart` 判据 3 覆盖；
    // 这里只钉两件事：第二次点击不复制出新行、行内不出现错误横幅。
    final beforeSecond =
        (await tester.runAsync(
          () => harness.repos.planItem.listByDate(_today),
        ))!;
    final String firstRowId = beforeSecond.single.id;

    await tester.tap(find.byKey(ValueKey<String>('todo-plan-${todo.id}')));
    await _settle(tester);
    expect(find.byKey(const ValueKey<String>('todo-plan-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('todo-plan-confirm')));
    await _settle(tester);

    expect(find.byKey(_kError), findsNothing);
    final afterSecond =
        (await tester.runAsync(
          () => harness.repos.planItem.listByDate(_today),
        ))!;
    expect(afterSecond, hasLength(1));
    expect(afterSecond.single.id, firstRowId);

    await _flushTimers(tester);
  });

  testWidgets('空标题与非法到期日都在行内报错，且不写库', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);
    expect(find.byKey(_kError), findsOneWidget);
    expect(find.text('标题不能为空'), findsOneWidget);

    await tester.enterText(find.byKey(_kTitle), '有标题');
    await tester.enterText(find.byKey(_kDue), '2026-02-30');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);
    expect(find.byKey(_kError), findsOneWidget);
    // 逐字复用仓储层的日历日校验消息（repositories.dart:55），
    // 证明这次报错真的来自日期而不是标题——标题空报错必须在重试时被清掉。
    expect(find.text('必须是合法的 YYYY-MM-DD 日历日'), findsOneWidget);
    expect(find.text('标题不能为空'), findsNothing);

    expect(await tester.runAsync(() => harness.repos.todo.listOpen()), isEmpty);
    expect(
      await tester.runAsync(() => harness.repos.planItem.listByDate(_today)),
      isEmpty,
    );

    await _flushTimers(tester);
  });

  testWidgets('表头六列：完成 / 标题 / 重要性 / 紧急性 / 到期 / 动作，没有「领域」列',
      (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(
        title: '已存在的待办',
        quadrant: 'Q1',
        priorityAbc: 'B',
        dueDate: '2026-11-20',
      ),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    // B40 C9：列换成 完成 / 标题 / 重要性 / 紧急性 / 到期 / 动作。
    for (final head in <String>['标题', '重要性', '紧急性', '到期']) {
      expect(find.text(head), findsOneWidget, reason: '表头缺列：$head');
    }
    // 「完成」是本批新增的最左列：只断言池子页内部出现一次，
    // 不与壳层（导航 / 其它面板）的同名文案混淆。
    expect(
      find.descendant(
        of: find.byType(TodoPoolPage),
        matching: find.text('完成'),
      ),
      findsOneWidget,
    );
    expect(find.text('领域'), findsNothing, reason: '修订 G 已删除「领域」列');

    // 缺值一律 `—`，不编造。
    expect(find.text('已存在的待办'), findsOneWidget);
    // B40 C10：重要性 / 紧急性由 quadrant='Q1' 推导，两格都是肯定态。
    expect(find.text('重要'), findsWidgets);
    expect(find.text('紧急'), findsWidgets);
    expect(find.text('2026-11-20'), findsOneWidget);
    // 「完成」列真的装着一枚可点的勾选框。
    expect(
      find.byKey(ValueKey<String>('todo-done-$todoId')),
      findsOneWidget,
    );

    await _flushTimers(tester);
  });

  // ---------------------------------------------------------------------------
  // B80 ③：列表项就地编辑（标题 / 两条轴 / 到期）。
  // ---------------------------------------------------------------------------

  testWidgets('标题就地改：回车提交落库且只动 title 一列；清空提交被拦下不写库', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(
        title: '旧标题',
        quadrant: 'Q1',
        dueDate: '2026-11-20',
      ),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    final ValueKey<String> field = ValueKey<String>('todo-title-$todoId');
    await tester.enterText(find.byKey(field), '新标题');
    // 就地提交是回车（`onSubmitted`），不是点任何按钮。
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    final List<Todo> open =
        (await tester.runAsync(() => harness.repos.todo.listOpen()))!;
    expect(open, hasLength(1));
    expect(open.single.id, todoId);
    expect(open.single.title, '新标题');
    // 「就地改标题」只准改 title：象限 / 到期 / 状态一列都不许被顺带改掉。
    expect(open.single.quadrant, Quadrant.q1);
    expect(open.single.dueDate, '2026-11-20');
    expect(open.single.status, TodoStatus.open);
    expect(find.byKey(_kError), findsNothing);
    expect(find.text('新标题'), findsOneWidget);

    // 清空再回车 ⇒ 行内报错，且库里一个字都不动（不许把标题写成空串）。
    await tester.enterText(find.byKey(field), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(find.byKey(_kError), findsOneWidget);
    expect(find.text('标题不能为空'), findsOneWidget);
    final List<Todo> after =
        (await tester.runAsync(() => harness.repos.todo.listOpen()))!;
    expect(after.single.title, '新标题');

    await _flushTimers(tester);
  });

  testWidgets('两条轴是真下拉：菜单两项同屏、未选中不改库，选中后落成 Q3 / Q4', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(title: '一条待办', quadrant: 'Q1'),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    final ValueKey<String> important = ValueKey<String>(
      'todo-important-$todoId',
    );
    await tester.tap(find.byKey(important));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // 真下拉：两项**同时**在菜单里，而不是「点一下就地翻转」。
    expect(
      tester
          .widgetList<PopupMenuItem<bool>>(find.byType(PopupMenuItem<bool>))
          .map((PopupMenuItem<bool> item) => (item.child! as Text).data)
          .toList(growable: false),
      <String>['重要', '不重要'],
    );
    expect(
      ((await tester.runAsync(() => harness.repos.todo.listOpen()))!).single
          .quadrant,
      Quadrant.q1,
    );

    // 点遮罩关掉菜单 ⇒ 一个字都不写。
    // PopupMenuRoute 退场约 300ms，pump 一两次不足以把它从树里摘掉。
    await tester.tapAt(const Offset(1300, 2900));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<bool>), findsNothing);
    expect(
      ((await tester.runAsync(() => harness.repos.todo.listOpen()))!).single
          .quadrant,
      Quadrant.q1,
    );

    // 选「不重要」⇒ 重要 false，紧急沿用现值 true ⇒ Q3。
    await tester.tap(find.byKey(important));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.widgetWithText(PopupMenuItem<bool>, '不重要'));
    await _settle(tester);
    expect(
      ((await tester.runAsync(() => harness.repos.todo.listOpen()))!).single
          .quadrant,
      Quadrant.q3,
    );

    // 再把紧急改成「不紧急」⇒ 两轴皆否 ⇒ Q4。
    await tester.tap(find.byKey(ValueKey<String>('todo-urgent-$todoId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.widgetWithText(PopupMenuItem<bool>, '不紧急'));
    await _settle(tester);
    expect(
      ((await tester.runAsync(() => harness.repos.todo.listOpen()))!).single
          .quadrant,
      Quadrant.q4,
    );
    expect(find.byKey(_kError), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('到期走纯日期弹层且只落 YYYY-MM-DD；墓碑上的就地编辑必须把原因显示出来',
      (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(title: '有期限的待办', quadrant: 'Q2'),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    // 无到期时弹层落在「今天」（2026-11-09）那一月。
    await tester.tap(find.byKey(ValueKey<String>('todo-due-$todoId')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey<String>('month-grid')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('day-2026-11-20')));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerSheet),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await _settle(tester);

    final String? dueDate =
        ((await tester.runAsync(() => harness.repos.todo.listOpen()))!).single
            .dueDate;
    // 纯日期：只有 YYYY-MM-DD，本批不引入时分、不做 schema 迁移。
    expect(dueDate, '2026-11-20');
    expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueDate!), isTrue);

    // 墓碑：另一处已把这条软删，本页屏幕上还是旧行。
    final ValueKey<String> field = ValueKey<String>('todo-title-$todoId');
    await tester.tap(find.byKey(field));
    await tester.pump();
    await tester.enterText(find.byKey(field), '墓碑上再改');
    await tester.runAsync(() => harness.repos.todo.softDelete(todoId));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);

    // 失败必须可见：页面级错误条 + 仓储给的原话，不许静默吞。
    expect(find.byKey(_kError), findsOneWidget);
    expect(find.text('todo $todoId 已删除，不能就地修改'), findsOneWidget);

    await _flushTimers(tester);
  });
}