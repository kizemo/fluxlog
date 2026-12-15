// apps/desktop/test/b93_main_page_plan_test.dart
//
// B93 需求 1 / 5 的页面侧判据（派工书 §6.1 第 1–5 条）：
//   1. 带到期日的待办 ⇒ 计划行落在**主页当前显示的那一天**，`todo.due_date` 原样保留；
//   2. `selectedDateProvider` 不是今天 ⇒ 落点跟着它走（不读 `due_date`、不读 today）；
//   3. 同一待办连续两次加入 ⇒ 有效计划行仍 1 条，日期被改写（走 W1 幂等 `pullToPlan`）；
//   4. 主页「未排时段」区块有可见标题（含条数），且排在方格**之前**；
//   5. 点未排时段条目 ⇒ 打开详情窗，窗内出现 `TimeField`（小时 / 分钟）。
//
// 说明：改期语义本身由 W1 的仓储用例守；这里只验页面接线（传的是哪一天）。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/today_page.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/date_bar.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/time_field.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

/// 主页「当前显示的那一天」——故意不等于 [_today]，否则判据 1/2 分不出真假。
const String _selected = '2026-11-20';

const ValueKey<String> _kTitle = ValueKey<String>('todo-new-title');
const ValueKey<String> _kDue = ValueKey<String>('todo-new-due');
const ValueKey<String> _kSubmit = ValueKey<String>('todo-new-submit');
const ValueKey<String> _kStrip = ValueKey<String>('unscheduled-strip');
const ValueKey<String> _kStripTitle = ValueKey<String>(
  'unscheduled-strip-title',
);
const ValueKey<String> _kDayGrid = ValueKey<String>('day-grid');

/// 内存真库 + 真仓储 + 固定今天、可指定「主页当前显示日」。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create({String selected = _today}) {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b93-main-page-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => selected),
      ],
    );
    // LIFO ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 挂待办池页（内容体，宿主由 [LedgerShell] 提供）。
  Future<void> mountPool(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(
            home: LedgerShell(content: TodoPoolPage(), currentNavId: 'inbox'),
          ),
        ),
      ),
    );
  }

  /// 挂主页（内容体 + 壳的吸顶日期条，与真机一致）。
  Future<void> mountToday(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(
            home: LedgerShell(
              pinnedHeader: DateBar(),
              content: TodayPage(),
              currentNavId: 'today',
            ),
          ),
        ),
      ),
    );
  }

  /// 模拟「在主页切到另一天」——只动选中日，不动 today。
  void selectDate(String date) {
    container.read(selectedDateProvider.notifier).state = date;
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
  testWidgets('判据 1：带到期日的待办 ⇒ 计划落在主页当前日，到期日原样保留', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create(selected: _selected);
    await harness.mountPool(tester);
    await _settle(tester);

    await tester.enterText(find.byKey(_kTitle), 'B93-带到期日');
    await tester.enterText(find.byKey(_kDue), '2026-11-25');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    final todos = (await tester.runAsync(
      () => harness.repos.todo.listOpen(),
    ))!;
    expect(todos, hasLength(1));
    // 到期日是待办自己的字段，加入计划不许改写它。
    expect(todos.single.dueDate, '2026-11-25');

    final plan = await tester.runAsync(
      () => harness.repos.todo.findTodoPlan(todos.single.id),
    );
    expect(plan, isNotNull);
    expect(plan!.date, _selected);
    expect(plan.date, isNot(_today));

    final rows = (await tester.runAsync(
      () => harness.repos.planItem.listByDate(_selected),
    ))!;
    expect(rows, hasLength(1));
    expect(rows.single.sourceTodoId, todos.single.id);

    await _flushTimers(tester);
  });

  testWidgets('判据 2：selectedDateProvider 不是今天 ⇒ 落点跟着它走', (tester) async {
    _useTallSurface(tester);
    const String other = '2026-11-18';
    final harness = _Harness.create(selected: other);
    await harness.mountPool(tester);
    await _settle(tester);

    // 不填到期日：落点若从 `due_date` 或 `todayProvider` 推导，会落到今天或空。
    await tester.enterText(find.byKey(_kTitle), 'B93-只看选中日');
    await tester.tap(find.byKey(_kSubmit));
    await _settle(tester);

    final todos = (await tester.runAsync(
      () => harness.repos.todo.listOpen(),
    ))!;
    expect(todos, hasLength(1));
    expect(todos.single.dueDate, isNull);

    final plan = await tester.runAsync(
      () => harness.repos.todo.findTodoPlan(todos.single.id),
    );
    expect(plan, isNotNull);
    expect(plan!.date, other);
    expect(plan.date, isNot(_today));

    await _flushTimers(tester);
  });

  testWidgets('判据 3：同一待办两次加入 ⇒ 有效行仍 1 条，日期被改写', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create(selected: _selected);
    final String todoId = (await tester.runAsync(
      () => harness.repos.todo.create(title: 'B93-幂等'),
    ))!;
    await harness.mountPool(tester);
    await _settle(tester);

    // 第一次：加入 2026-11-20。
    await tester.tap(find.byKey(ValueKey<String>('todo-plan-$todoId')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey<String>('todo-plan-confirm')));
    await _settle(tester);

    final firstRows = (await tester.runAsync(
      () => harness.repos.planItem.listByDate(_selected),
    ))!;
    expect(firstRows, hasLength(1));

    // 主页切到另一天，再点一次「加入主页计划」。
    harness.selectDate('2026-11-22');
    await _settle(tester);
    await tester.tap(find.byKey(ValueKey<String>('todo-plan-$todoId')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey<String>('todo-plan-confirm')));
    await _settle(tester);

    // 幂等改期：旧日不留残影，新日只有 1 行。
    final oldRows = (await tester.runAsync(
      () => harness.repos.planItem.listByDate(_selected),
    ))!;
    expect(oldRows, isEmpty);
    final newRows = (await tester.runAsync(
      () => harness.repos.planItem.listByDate('2026-11-22'),
    ))!;
    expect(newRows, hasLength(1));
    expect(newRows.single.sourceTodoId, todoId);

    final plan = await tester.runAsync(
      () => harness.repos.todo.findTodoPlan(todoId),
    );
    expect(plan, isNotNull);
    expect(plan!.date, '2026-11-22');

    await _flushTimers(tester);
  });

  testWidgets('判据 4：未排时段标题含条数，且排在方格之前', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await tester.runAsync(
      () => harness.repos.planItem.create(
        date: _today,
        title: 'B93-未排期条目',
      ),
    );
    await harness.mountToday(tester);
    await _settle(tester);

    expect(find.byKey(_kStrip), findsOneWidget);
    final title = tester.widget<Text>(find.byKey(_kStripTitle));
    expect(
      title.data,
      '${AppLocalizations.zh.unscheduledStripTitle} (1)',
    );

    // 「先于方格」用渲染坐标判，不用树深 —— 用户看到的是上下顺序。
    expect(find.byKey(_kDayGrid), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(_kStrip)).dy,
      lessThan(tester.getTopLeft(find.byKey(_kDayGrid)).dy),
    );

    await _flushTimers(tester);
  });

  testWidgets('判据 5：点未排时段条目 ⇒ 详情窗出现时刻选择器', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await tester.runAsync(
      () => harness.repos.planItem.create(
        date: _today,
        title: 'B93-点开条目',
      ),
    );
    await harness.mountToday(tester);
    await _settle(tester);

    await tester.tap(find.text('B93-点开条目').first);
    await _settle(tester);

    expect(find.byKey(TimeField.hourKey), findsOneWidget);
    expect(find.byKey(TimeField.minuteKey), findsOneWidget);

    await _flushTimers(tester);
  });
}
