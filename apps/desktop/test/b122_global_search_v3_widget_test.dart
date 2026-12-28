// apps/desktop/test/b122_global_search_v3_widget_test.dart
//
// B122 全局检索 v3 —— widget 判别性测试。
//
// 锁住：
//  1. ArrowDown / ArrowUp 在当前可见命中里移动选中键；
//  2. Enter（onSubmitted）打开当前选中项而非固定第一条；默认仍为第一条；
//  3. 选中索引边界夹紧：首项再上仍首项、末项再下仍末项（不循环）；
//  4. 折叠组 >5：前 5 条可见、第 6+ 条不渲染；点「查看全部」显示全部、再点「收起」；
//  5. 新查询结果到达时展开集合清空、选中重置为 0；
//  6. 键盘上下只遍历可见命中，折叠时第 6+ 条不可选；
//  7. 中英文切换按钮文案：查看全部 / 收起 与 Show all / Show less。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart' show Todo;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/today_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _logDate = '2026-11-05';
const String _planDate = '2026-11-03';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b122-search-widget-test');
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

Future<String> _seedLog(
  _Harness harness,
  String date,
  String token,
) async {
  final DayLogData log = await harness.repos.dayLog.ensureByDate(date);
  await harness.repos.dayLog.saveReview(
        log.id,
        ReviewDraft(learning: token),
      );
  return log.id;
}

Future<String> _seedPlan(
  _Harness harness,
  String date,
  String title,
) {
  return harness.repos.planItem.create(date: date, title: title);
}

Future<String> _seedTodo(_Harness harness, String title) {
  return harness.repos.todo.create(title: title);
}

/// 种 [count] 条待办，并返回按 `listOpen()` 顺序排列的命中 id。
Future<List<String>> _seedTodos(
  _Harness harness,
  String token,
  int count,
) async {
  for (int i = 0; i < count; i++) {
    await _seedTodo(harness, '$token 待办 $i');
  }
  final List<Todo> open = await harness.repos.todo.listOpen();
  return open
      .where((Todo todo) => todo.title.contains(token))
      .map((Todo todo) => todo.id)
      .toList(growable: false);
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
/// 最后泵帧把 `setState` 结果画出来。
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

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _selectedKey(String category, String id) =>
    ValueKey<String>('global-search-selected-$category-$id');

ValueKey<String> _toggleKey(String category) =>
    ValueKey<String>('global-search-toggle-$category');

/// 按一次方向键并泵帧（选中项变化后 `ensureVisible` 在下一帧执行）。
Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

/// 切换按钮当前文案。
String _toggleText(WidgetTester tester, String category) {
  final Text text = tester.widget<Text>(
    find.descendant(
      of: find.byKey(_toggleKey(category)),
      matching: find.byType(Text),
    ),
  );
  return text.data ?? '';
}

/// 把切换按钮滚进视口再点击。
Future<void> _tapToggle(WidgetTester tester, String category) async {
  final Finder toggle = find.byKey(_toggleKey(category));
  await tester.ensureVisible(toggle);
  await tester.pump();
  await tester.tap(toggle);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
}

void main() {
  testWidgets('ArrowDown / ArrowUp 移动选中：选中键随之上移下移', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids = (await tester.runAsync(() async {
      final String logId = await _seedLog(harness, _logDate, 'B122-sel 日志');
      final String planId =
          await _seedPlan(harness, _planDate, 'B122-sel 计划');
      final String todoId = await _seedTodo(harness, 'B122-sel 待办');
      return <String>[logId, planId, todoId];
    }))!;
    final String logId = ids[0];
    final String planId = ids[1];
    final String todoId = ids[2];

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-sel');
    await _settle(tester);

    expect(find.byKey(_hitKey('log', logId)), findsOneWidget);
    expect(find.byKey(_hitKey('plan', planId)), findsOneWidget);
    expect(find.byKey(_hitKey('todo', todoId)), findsOneWidget);
    expect(find.byKey(_selectedKey('log', logId)), findsOneWidget);
    expect(find.byKey(_selectedKey('plan', planId)), findsNothing);
    expect(find.byKey(_selectedKey('todo', todoId)), findsNothing);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('plan', planId)), findsOneWidget);
    expect(find.byKey(_selectedKey('log', logId)), findsNothing);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('todo', todoId)), findsOneWidget);
    expect(find.byKey(_selectedKey('plan', planId)), findsNothing);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byKey(_selectedKey('plan', planId)), findsOneWidget);
    expect(find.byKey(_selectedKey('todo', todoId)), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('Enter 打开当前选中项而非第一条；默认仍打开第一条', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids = (await tester.runAsync(() async {
      final String logId =
          await _seedLog(harness, _logDate, 'B122-enter 日志');
      final String planId =
          await _seedPlan(harness, _planDate, 'B122-enter 计划');
      return <String>[logId, planId];
    }))!;
    final String logId = ids[0];

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-enter');
    await _settle(tester);

    // 下移一条选中计划条目，再按 Enter：应打开计划条目（日期 2026-11-03），
    // 而不是第一条日志（日期 2026-11-05）。
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('plan', ids[1])), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(harness.container.read(selectedDateProvider), _planDate);

    // 重新打开且不按方向键：Enter 仍打开默认第一条（日志）。
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-enter');
    await _settle(tester);
    expect(find.byKey(_selectedKey('log', logId)), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(harness.container.read(selectedDateProvider), _logDate);

    await _flushTimers(tester);
  });

  testWidgets('边界夹紧：首项再上仍首项，末项再下仍末项（不循环）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids = (await tester.runAsync(() async {
      final String logId =
          await _seedLog(harness, _logDate, 'B122-clamp 日志');
      final String todoId = await _seedTodo(harness, 'B122-clamp 待办');
      return <String>[logId, todoId];
    }))!;
    final String logId = ids[0];
    final String todoId = ids[1];

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-clamp');
    await _settle(tester);

    // 首项再上：仍是首项（不回绕到末项）。
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byKey(_selectedKey('log', logId)), findsOneWidget);
    expect(find.byKey(_selectedKey('todo', todoId)), findsNothing);

    // 下移到末项后再连按两次下：仍是末项（不回绕到首项）。
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('todo', todoId)), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('todo', todoId)), findsOneWidget);
    expect(find.byKey(_selectedKey('log', logId)), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('折叠组 >5：前 5 可见、第 6 不可见；点切换显示全部、再点收起', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids =
        (await tester.runAsync(() => _seedTodos(harness, 'B122-fold', 7)))!;
    expect(ids, hasLength(7));

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-fold');
    await _settle(tester);

    for (int i = 0; i < 5; i++) {
      expect(
        find.byKey(_hitKey('todo', ids[i])),
        findsOneWidget,
        reason: '折叠态前 5 条第 ${i + 1} 条应可见',
      );
    }
    expect(find.byKey(_hitKey('todo', ids[5])), findsNothing);
    expect(find.byKey(_hitKey('todo', ids[6])), findsNothing);
    expect(find.byKey(_toggleKey('todo')), findsOneWidget);
    expect(_toggleText(tester, 'todo'), '查看全部');

    await _tapToggle(tester, 'todo');
    for (int i = 0; i < 7; i++) {
      expect(
        find.byKey(_hitKey('todo', ids[i])),
        findsOneWidget,
        reason: '展开后第 ${i + 1} 条应可见',
      );
    }
    expect(_toggleText(tester, 'todo'), '收起');

    await _tapToggle(tester, 'todo');
    for (int i = 0; i < 5; i++) {
      expect(find.byKey(_hitKey('todo', ids[i])), findsOneWidget);
    }
    expect(find.byKey(_hitKey('todo', ids[5])), findsNothing);
    expect(find.byKey(_hitKey('todo', ids[6])), findsNothing);
    expect(_toggleText(tester, 'todo'), '查看全部');

    await _flushTimers(tester);
  });

  testWidgets('新查询重置展开与选中：重新折叠且选中回到第一条', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<List<String>> groups = (await tester.runAsync(() async {
      final List<String> first = await _seedTodos(harness, 'B122Q1', 7);
      final List<String> second = await _seedTodos(harness, 'B122Q2', 7);
      return <List<String>>[first, second];
    }))!;
    final List<String> first = groups[0];
    final List<String> second = groups[1];

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122Q1');
    await _settle(tester);
    expect(find.byKey(_hitKey('todo', first[5])), findsNothing);

    // 展开第一组并下移两格：选中第一条查询的第 3 条。
    await _tapToggle(tester, 'todo');
    expect(find.byKey(_hitKey('todo', first[5])), findsOneWidget);
    expect(find.byKey(_hitKey('todo', first[6])), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(_selectedKey('todo', first[2])), findsOneWidget);

    // 换查询词：新结果到达后展开清空（重新折叠）、选中重置为 0。
    await tester.enterText(find.byKey(_fieldKey), 'B122Q2');
    await _settle(tester);

    for (int i = 0; i < 5; i++) {
      expect(
        find.byKey(_hitKey('todo', second[i])),
        findsOneWidget,
        reason: '新查询折叠态前 5 条第 ${i + 1} 条应可见',
      );
    }
    expect(find.byKey(_hitKey('todo', second[5])), findsNothing);
    expect(find.byKey(_hitKey('todo', second[6])), findsNothing);
    expect(_toggleText(tester, 'todo'), '查看全部');
    expect(find.byKey(_selectedKey('todo', second[0])), findsOneWidget);
    expect(find.byKey(_selectedKey('todo', second[2])), findsNothing);
    expect(find.byKey(_hitKey('todo', first[0])), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('键盘不选中隐藏项：折叠时第 6+ 条不可选，末项为第 5 条', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids =
        (await tester.runAsync(() => _seedTodos(harness, 'B122-hide', 7)))!;

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-hide');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', ids[5])), findsNothing);
    expect(find.byKey(_hitKey('todo', ids[6])), findsNothing);

    // 连按 8 次下：最多只能选中第 5 条（可见列表末项），隐藏项永不被选中。
    for (int i = 0; i < 8; i++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(find.byKey(_selectedKey('todo', ids[4])), findsOneWidget);
    expect(find.byKey(_selectedKey('todo', ids[5])), findsNothing);
    expect(find.byKey(_selectedKey('todo', ids[6])), findsNothing);
    expect(find.byKey(_selectedKey('todo', ids[0])), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('中文态切换按钮文案：查看全部 / 收起', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.runAsync(() => _seedTodos(harness, 'B122-text', 7));

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-text');
    await _settle(tester);

    final AppLocalizations zh = AppLocalizations.zh;
    expect(zh.shellSearchShowAll, '查看全部');
    expect(zh.shellSearchCollapse, '收起');
    expect(_toggleText(tester, 'todo'), zh.shellSearchShowAll);

    await _tapToggle(tester, 'todo');
    expect(_toggleText(tester, 'todo'), zh.shellSearchCollapse);

    await _flushTimers(tester);
  });

  testWidgets('英文态切换按钮文案：Show all / Show less', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.runAsync(() => _seedTodos(harness, 'B122-text-en', 7));

    await harness.mountHost(tester, language: AppLanguage.en);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B122-text-en');
    await _settle(tester);

    final AppLocalizations en = AppLocalizations.en;
    expect(en.shellSearchShowAll, 'Show all');
    expect(en.shellSearchCollapse, 'Show less');
    expect(_toggleText(tester, 'todo'), en.shellSearchShowAll);

    await _tapToggle(tester, 'todo');
    expect(_toggleText(tester, 'todo'), en.shellSearchCollapse);

    await _flushTimers(tester);
  });
}
