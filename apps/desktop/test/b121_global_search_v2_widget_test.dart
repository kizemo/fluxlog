// apps/desktop/test/b121_global_search_v2_widget_test.dart
//
// B121 全局检索 v2 —— widget 判别性测试。
//
// 锁住：
//  1. 输入防抖：不足 200ms 不触发检索（加载态），到期后才出结果；
//  2. 新输入取消旧定时器：快速改词只保留最后一次查询结果；
//  3. 清空输入立即清空结果不等待防抖；Esc 关闭取消未到期定时器；
//  4. 七组按固定顺序展示（日志 → 计划条目 → 待办池 → 目标 → 项目 → 学习资料
//     → 习惯），中英分组标签正确；
//  5. 点击待办 / 目标 / 习惯命中分别跳转 TodoPoolPage / GoalsPage /
//     HabitManagerPage；
//  6. 标题与片段中的命中词全部高亮为加粗段（大小写不敏感）。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart' show GoalKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/goal_store.dart';
import 'package:fluxlog/src/data/project_store.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/goals_page.dart';
import 'package:fluxlog/src/pages/habit_manager_page.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _logDate = '2026-11-05';
const String _planDate = '2026-11-03';
const String _query = 'B121';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b121-search-widget-test');
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  Future<void> mountHost(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.zh,
  }) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(home: ShellHost()),
          language: language,
        ),
      ),
    );
  }
}

/// 种七类数据，返回各自 id。
final class _Seeded {
  const _Seeded({
    required this.logId,
    required this.planId,
    required this.todoId,
    required this.goalId,
    required this.projectId,
    required this.materialId,
    required this.habitId,
  });

  final String logId;
  final String planId;
  final String todoId;
  final String goalId;
  final String projectId;
  final String materialId;
  final String habitId;
}

Future<_Seeded> _seedAll(_Harness harness) async {
  final DayLogData log = await harness.repos.dayLog.ensureByDate(_logDate);
  await harness.repos.dayLog.saveReview(
        log.id,
        const ReviewDraft(learning: 'B121 检索命中日志 B121'),
      );
  final String planId = await harness.repos.planItem.create(
        date: _planDate,
        title: 'B121 检索命中计划',
      );
  final String todoId = await harness.repos.todo.create(
        title: 'B121 检索命中待办',
        detail: 'B121 待办详情',
      );
  final String goalId = await GoalStore(harness.repos).createGoal(
        kind: GoalKind.weekly,
        title: 'B121 检索命中目标',
      );
  final String projectId = await ProjectStore(harness.repos).createProject(
        name: 'B121 检索命中项目',
        goal: 'B121 项目目标',
      );
  final String categoryId =
      await harness.repos.learning.upsertCategory(name: 'B121 分类');
  final String materialId = await harness.repos.learning.upsertMaterial(
        categoryId: categoryId,
        title: 'B121 检索命中资料',
        source: 'B121 出处',
        summary: 'B121 简介',
      );
  final String habitId = await harness.repos.habit.createHabit(
        name: 'B121 检索命中习惯',
        description: 'B121 习惯描述',
        startDate: '2026-10-01',
      );
  return _Seeded(
    logId: log.id,
    planId: planId,
    todoId: todoId,
    goalId: goalId,
    projectId: projectId,
    materialId: materialId,
    habitId: habitId,
  );
}

/// 撑高测试面：今日页与项目页都比默认视口高。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流 / 异步检索回来（禁用 `pumpAndSettle`：drift 流会挂到超时）。
///
/// 顺序关键：先 `pump(250ms)` 越过输入防抖（`kGlobalSearchDebounceMs=200`）
/// 让定时器触发检索，**再**进 `runAsync` 给 drift 异步查询真实事件循环窗口，
/// 最后泵帧把 `setState` 结果画出来。反过来（先 `runAsync` 后泵时间）时，
/// 定时器只在后面的 `pump` 里触发，查询还没完成就断言，且挂起查询会让
/// teardown 的 `db.close()` 卡死。
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 250));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  for (int i = 0; i < 18; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

/// 壳自己的焦点节点（`Shortcuts` 靠焦点节点收键）。
FocusNode _shellFocusNode(WidgetTester tester) {
  final List<Focus> ancestors = tester
      .widgetList<Focus>(
        find.ancestor(
          of: find.byType(LedgerShell),
          matching: find.byType(Focus),
        ),
      )
      .toList(growable: false);
  final Focus shell = ancestors.firstWhere(
    (Focus focus) => focus.canRequestFocus,
    orElse: () => throw StateError('壳宿主必须自带一个可请求焦点的节点'),
  );
  return shell.focusNode!;
}

/// 模拟 `Ctrl+<key>`：按下 Ctrl → 敲键 → 松开 Ctrl。
Future<void> _sendCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await _settle(tester);
}

/// 打开检索弹层。
Future<void> _openSearch(WidgetTester tester) async {
  _shellFocusNode(tester).requestFocus();
  await tester.pump();
  await _sendCtrl(tester, LogicalKeyboardKey.keyF);
}

const ValueKey<String> _fieldKey = ValueKey<String>('global-search-field');
const ValueKey<String> _dialogKey = ValueKey<String>('global-search-dialog');
const ValueKey<String> _emptyQueryKey =
    ValueKey<String>('global-search-empty-query');
const ValueKey<String> _noResultsKey =
    ValueKey<String>('global-search-no-results');
const ValueKey<String> _loadingKey =
    ValueKey<String>('global-search-loading');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _groupKey(String category) =>
    ValueKey<String>('global-search-group-$category');

/// 把目标滚动进视口再点击（七组内容可能超出弹层 420 高）。
Future<void> _tapHit(WidgetTester tester, ValueKey<String> key) async {
  final Finder target = find.byKey(key);
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

/// 在 [scope] 子树内统计「加粗且文本等于 token（忽略大小写）」的 span 个数。
int _boldTokenCount(WidgetTester tester, Finder scope, String token) {
  int count = 0;
  final Iterable<Text> widgets = tester.widgetList<Text>(
    find.descendant(of: scope, matching: find.byType(Text)),
  );
  for (final Text widget in widgets) {
    final InlineSpan? span = widget.textSpan;
    if (span == null) {
      continue;
    }
    span.visitChildren((InlineSpan child) {
      if (child is TextSpan &&
          child.text != null &&
          child.text!.toLowerCase() == token.toLowerCase() &&
          child.style?.fontWeight == FontWeight.w700) {
        count++;
      }
      return true;
    });
  }
  return count;
}

void main() {
  testWidgets('输入防抖：不足 200ms 只显示加载态，到期后才出结果', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await tester.pump();
    expect(find.byKey(_loadingKey), findsOneWidget);
    expect(find.byKey(_hitKey('log', seeded.logId)), findsNothing);

    // 只等 100ms（< kGlobalSearchDebounceMs=200）：仍未触发检索。
    await tester.pump(const Duration(milliseconds: 100));
    expect(kGlobalSearchDebounceMs, 200);
    expect(find.byKey(_loadingKey), findsOneWidget);
    expect(find.byKey(_hitKey('log', seeded.logId)), findsNothing);
    expect(find.byKey(_groupKey('log')), findsNothing);

    // 再推 150ms（累计 250ms > 200ms）：定时器触发，等异步结果回来。
    await tester.pump(const Duration(milliseconds: 150));
    await _settle(tester);
    expect(find.byKey(_loadingKey), findsNothing);
    expect(find.byKey(_hitKey('log', seeded.logId)), findsOneWidget);
    expect(find.byKey(_hitKey('habit', seeded.habitId)), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('新输入取消旧定时器：快速改词只保留最后一次查询结果', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    // 先输入一个绝不命中的词，但在防抖到期前改成命中的词。
    await tester.enterText(find.byKey(_fieldKey), 'zzz-绝不存在的词-zzz');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(_noResultsKey), findsNothing);

    await tester.enterText(find.byKey(_fieldKey), _query);
    // 旧定时器若未取消，会在 200ms 后把旧查询结果写回来。
    await tester.pump(const Duration(milliseconds: 250));
    await _settle(tester);

    expect(find.byKey(_noResultsKey), findsNothing);
    expect(find.byKey(_hitKey('log', seeded.logId)), findsOneWidget);
    expect(find.byKey(_hitKey('todo', seeded.todoId)), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('清空输入立即清空结果不等待防抖；Esc 关闭取消未到期定时器', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);
    expect(find.byKey(_hitKey('log', seeded.logId)), findsOneWidget);

    // 清空（纯空白）→ 不推时间也必须立刻回到空查询提示。
    await tester.enterText(find.byKey(_fieldKey), '   ');
    await tester.pump();
    expect(find.byKey(_emptyQueryKey), findsOneWidget);
    expect(find.byKey(_groupKey('log')), findsNothing);
    expect(find.byKey(_loadingKey), findsNothing);

    // 重新输入但不等防抖到期就 Esc：dispose 取消定时器，随后推时间无异常。
    // 注意：DialogRoute 退场动画 150ms；在两个 pump 内把退场走完的同时保持
    // 总假时间 < 200ms（防抖未到期），这样探到的是 dispose 取消未到期定时器。
    await tester.enterText(find.byKey(_fieldKey), _query);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump();
    expect(find.byKey(_dialogKey), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(_dialogKey), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('七组按固定顺序展示；中文分组标签正确', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    const List<String> order = <String>[
      'log',
      'plan',
      'todo',
      'goal',
      'project',
      'learning',
      'habit',
    ];
    final AppLocalizations zh = AppLocalizations.zh;
    final Map<String, String> labels = <String, String>{
      'log': zh.shellSearchGroupLog,
      'plan': zh.shellSearchGroupPlan,
      'todo': zh.shellSearchGroupTodo,
      'goal': zh.shellSearchGroupGoal,
      'project': zh.shellSearchGroupProject,
      'learning': zh.shellSearchGroupLearning,
      'habit': zh.shellSearchGroupHabit,
    };
    double previousY = double.negativeInfinity;
    for (final String category in order) {
      final Finder groupFinder = find.byKey(_groupKey(category));
      expect(groupFinder, findsOneWidget, reason: '缺少分组 $category');
      expect(
        tester.widget<Text>(groupFinder).data,
        labels[category],
        reason: '分组 $category 标签应由 l10n 提供',
      );
      final double y = tester.getTopLeft(groupFinder).dy;
      expect(y, greaterThan(previousY), reason: '分组 $category 顺序靠后');
      previousY = y;
    }
    expect(labels['todo'], '待办池');
    expect(labels['goal'], '目标');
    expect(labels['habit'], '习惯');

    expect(find.byKey(_hitKey('log', seeded.logId)), findsOneWidget);
    expect(find.byKey(_hitKey('plan', seeded.planId)), findsOneWidget);
    expect(find.byKey(_hitKey('todo', seeded.todoId)), findsOneWidget);
    expect(find.byKey(_hitKey('goal', seeded.goalId)), findsOneWidget);
    expect(find.byKey(_hitKey('project', seeded.projectId)), findsOneWidget);
    expect(find.byKey(_hitKey('learning', seeded.materialId)), findsOneWidget);
    expect(find.byKey(_hitKey('habit', seeded.habitId)), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('英文态新分组标签：Todo pool / Goals / Habits', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.runAsync(() => _seedAll(harness));
    await harness.mountHost(tester, language: AppLanguage.en);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    final AppLocalizations en = AppLocalizations.en;
    expect(tester.widget<Text>(find.byKey(_groupKey('todo'))).data,
        en.shellSearchGroupTodo);
    expect(tester.widget<Text>(find.byKey(_groupKey('goal'))).data,
        en.shellSearchGroupGoal);
    expect(tester.widget<Text>(find.byKey(_groupKey('habit'))).data,
        en.shellSearchGroupHabit);
    expect(en.shellSearchGroupTodo, 'Todo pool');
    expect(en.shellSearchGroupGoal, 'Goals');
    expect(en.shellSearchGroupHabit, 'Habits');

    await _flushTimers(tester);
  });

  testWidgets('点击待办 / 目标 / 习惯命中：分别跳转 TodoPoolPage / GoalsPage / HabitManagerPage', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    // 待办命中 → 待办池页。
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);
    await _tapHit(tester, _hitKey('todo', seeded.todoId));
    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodoPoolPage), findsOneWidget);

    // 目标命中 → 目标页。
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);
    await _tapHit(tester, _hitKey('goal', seeded.goalId));
    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(GoalsPage), findsOneWidget);
    expect(find.byType(TodoPoolPage), findsNothing);

    // 习惯命中 → 习惯管理页（左导航 id `habit_manager`）。
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);
    await _tapHit(tester, _hitKey('habit', seeded.habitId));
    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(HabitManagerPage), findsOneWidget);
    expect(find.byType(GoalsPage), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('命中高亮：标题与片段中的命中词全部加粗着色', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    // 日志无标题行：片段里有两次命中（全部出现处）→ 两个加粗 span。
    expect(
      _boldTokenCount(tester, find.byKey(_hitKey('log', seeded.logId)), _query),
      2,
      reason: '片段里两处命中都应高亮',
    );
    // 计划命中标题 → 标题里 1 个加粗 span。
    expect(
      _boldTokenCount(tester, find.byKey(_hitKey('plan', seeded.planId)), _query),
      1,
      reason: '标题里的命中词应高亮',
    );
    // 待办 / 目标命中标题 → 各 1 个加粗 span。
    expect(
      _boldTokenCount(tester, find.byKey(_hitKey('todo', seeded.todoId)), _query),
      1,
    );
    expect(
      _boldTokenCount(tester, find.byKey(_hitKey('goal', seeded.goalId)), _query),
      1,
    );

    await _flushTimers(tester);
  });
}
