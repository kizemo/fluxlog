// apps/desktop/test/b120_global_search_widget_test.dart
//
// B120（D3）桌面端全局检索窄版 —— widget 判别性测试。
//
// 锁住：
//  1. 右轨「快捷键」面板出现 `Ctrl+F` → 全局检索（英文态 Search）；
//  2. 壳级 `Ctrl+F` 打开弹层，输入框 autofocus，输入即搜，四组按序展示；
//  3. 点击日志 / 计划条目命中 ⇒ `selectedDateProvider` 变为该行日期并切到 TodayPage；
//  4. 点击学习命中 ⇒ 切到 LearningPage；点击项目命中 ⇒ 切到 ProjectsPage；
//  5. 空查询提示 / 无结果提示 / Esc 关闭；关闭后焦点还给壳（快捷键仍可用）；
//  6. 输入框按 Enter 打开第一条命中。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/data/project_store.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/learning_page.dart';
import 'package:fluxlog/src/pages/projects_page.dart';
import 'package:fluxlog/src/pages/today_page.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _logDate = '2026-11-05';
const String _planDate = '2026-11-03';
const String _query = 'B120';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b120-search-widget-test');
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

  /// 挂完整壳宿主（导航、快捷键、右轨都在壳里）。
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

/// 种四类数据，返回各自 id。
final class _Seeded {
  const _Seeded({
    required this.logId,
    required this.planId,
    required this.projectId,
    required this.materialId,
  });

  final String logId;
  final String planId;
  final String projectId;
  final String materialId;
}

Future<_Seeded> _seedAll(_Harness harness) async {
  final DayLogData log = await harness.repos.dayLog.ensureByDate(_logDate);
  await harness.repos.dayLog.saveReview(
        log.id,
        const ReviewDraft(learning: 'B120 检索命中日志'),
      );
  final String planId = await harness.repos.planItem.create(
        date: _planDate,
        title: 'B120 检索命中计划',
      );
  final String projectId = await ProjectStore(harness.repos).createProject(
        name: 'B120 检索命中项目',
        goal: 'B120 项目目标',
      );
  final String categoryId =
      await harness.repos.learning.upsertCategory(name: 'B120 分类');
  final String materialId = await harness.repos.learning.upsertMaterial(
        categoryId: categoryId,
        title: 'B120 检索命中资料',
        source: 'B120 出处',
        summary: 'B120 简介',
      );
  return _Seeded(
    logId: log.id,
    planId: planId,
    projectId: projectId,
    materialId: materialId,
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
/// 输入防抖（`kGlobalSearchDebounceMs=200`）的 Timer 只在 `pump` 推时间时
/// 触发，触发后的 drift 异步查询又需要 `runAsync` 的真实事件循环窗口才收尾；
/// 因此先 `pump(250ms)` 越过防抖，再 `runAsync`，最后泵帧。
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

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _groupKey(String category) =>
    ValueKey<String>('global-search-group-$category');

void main() {
  testWidgets('右轨「快捷键」面板出现 Ctrl+F → 全局检索（英文态 Search）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await harness.mountHost(tester);
    await _settle(tester);

    expect(find.text('Ctrl+F'), findsOneWidget);
    expect(find.text('全局检索'), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('英文态快捷键面板显示 Ctrl+F → Search', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await harness.mountHost(tester, language: AppLanguage.en);
    await _settle(tester);

    expect(find.text('Ctrl+F'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('全局检索'), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('Ctrl+F 打开弹层：autofocus、输入即搜、四组按序展示；点日志命中跳日期与今日页、焦点归还', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);

    expect(find.byKey(_dialogKey), findsOneWidget);
    expect(find.byKey(_fieldKey), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_fieldKey)).autofocus,
      isTrue,
      reason: '输入框必须 autofocus',
    );
    expect(find.byKey(_emptyQueryKey), findsOneWidget);

    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    expect(find.byKey(_emptyQueryKey), findsNothing);
    expect(find.byKey(_noResultsKey), findsNothing);
    expect(find.byKey(_groupKey('log')), findsOneWidget);
    expect(find.byKey(_groupKey('plan')), findsOneWidget);
    expect(find.byKey(_groupKey('project')), findsOneWidget);
    expect(find.byKey(_groupKey('learning')), findsOneWidget);

    // 分组顺序：日志 → 待办 → 项目 → 学习资料。
    final double logY = tester.getTopLeft(find.byKey(_groupKey('log'))).dy;
    final double planY = tester.getTopLeft(find.byKey(_groupKey('plan'))).dy;
    final double projectY =
        tester.getTopLeft(find.byKey(_groupKey('project'))).dy;
    final double learningY =
        tester.getTopLeft(find.byKey(_groupKey('learning'))).dy;
    expect(logY, lessThan(planY));
    expect(planY, lessThan(projectY));
    expect(projectY, lessThan(learningY));

    expect(find.byKey(_hitKey('log', seeded.logId)), findsOneWidget);
    expect(find.byKey(_hitKey('plan', seeded.planId)), findsOneWidget);
    expect(find.byKey(_hitKey('project', seeded.projectId)), findsOneWidget);
    expect(find.byKey(_hitKey('learning', seeded.materialId)), findsOneWidget);

    expect(find.text('B120 检索命中计划'), findsOneWidget);
    expect(find.text('B120 检索命中项目'), findsOneWidget);
    expect(find.text('B120 检索命中资料'), findsOneWidget);
    expect(find.textContaining('B120 检索命中日志'), findsOneWidget);

    // 点日志命中 ⇒ 关闭弹层 + selectedDateProvider 变为该行日期 + 切到今日页。
    await tester.tap(find.byKey(_hitKey('log', seeded.logId)));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(harness.container.read(selectedDateProvider), _logDate);
    expect(
      _shellFocusNode(tester).hasFocus,
      isTrue,
      reason: '弹层关闭后焦点必须还给壳节点',
    );

    // 焦点归还后快捷键仍可用（Ctrl+2 → 待办池）。
    await _sendCtrl(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(TodoPoolPage), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('点击计划条目命中：selectedDateProvider = 计划日期，并切到今日页', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final _Seeded seeded = (await tester.runAsync(() => _seedAll(harness)))!;
    await harness.mountHost(tester);
    await _settle(tester);

    // 先切到待办池，证明是命中点击把页面拉回今日页。
    _shellFocusNode(tester).requestFocus();
    await tester.pump();
    await _sendCtrl(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(TodoPoolPage), findsOneWidget);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    await tester.tap(find.byKey(_hitKey('plan', seeded.planId)));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(find.byType(TodoPoolPage), findsNothing);
    expect(harness.container.read(selectedDateProvider), _planDate);

    await _flushTimers(tester);
  });

  testWidgets('点击学习资料命中：切到 LearningPage；点击项目命中：切到 ProjectsPage', (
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

    await tester.tap(find.byKey(_hitKey('learning', seeded.materialId)));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(LearningPage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('learning-page-root')),
      findsOneWidget,
    );
    expect(find.byType(TodayPage), findsNothing);

    // 再开一次检索（Ctrl+F 在切页后仍可用），点项目命中 → 项目页。
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    expect(find.byKey(_hitKey('project', seeded.projectId)), findsOneWidget);
    await tester.tap(find.byKey(_hitKey('project', seeded.projectId)));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(ProjectsPage), findsOneWidget);
    expect(find.byType(LearningPage), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('无结果提示与空查询提示；清空输入回到空查询提示', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.runAsync(() => _seedAll(harness));
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    expect(find.byKey(_emptyQueryKey), findsOneWidget);
    expect(find.byKey(_noResultsKey), findsNothing);

    await tester.enterText(find.byKey(_fieldKey), 'zzz-绝不存在的词-zzz');
    await _settle(tester);
    expect(find.byKey(_noResultsKey), findsOneWidget);
    expect(find.byKey(_emptyQueryKey), findsNothing);

    await tester.enterText(find.byKey(_fieldKey), '   ');
    await _settle(tester);
    expect(find.byKey(_emptyQueryKey), findsOneWidget);
    expect(find.byKey(_noResultsKey), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('Esc 关闭弹层并把焦点还给壳（随后 Ctrl+2 仍可用）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    expect(find.byKey(_dialogKey), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(
      _shellFocusNode(tester).hasFocus,
      isTrue,
      reason: 'Esc 关闭后焦点必须还给壳节点',
    );

    await _sendCtrl(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(TodoPoolPage), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('输入框按 Enter 打开第一条命中', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await tester.runAsync(() => _seedAll(harness));
    await harness.mountHost(tester);
    await _settle(tester);

    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), _query);
    await _settle(tester);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(
      harness.container.read(selectedDateProvider),
      _logDate,
      reason: '第一条命中是日志组（分组顺序第一）那条',
    );

    await _flushTimers(tester);
  });
}
