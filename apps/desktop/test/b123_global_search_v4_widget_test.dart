// apps/desktop/test/b123_global_search_v4_widget_test.dart
//
// B123 全局检索 v4 —— widget 判别性测试（第 8 组：循环任务）。
//
// 锁住：
//  1. 输入查询后出现循环任务分组标题键 `global-search-group-recurring` 与
//     命中行键 `global-search-hit-recurring-<id>`，默认选中第一条；
//  2. 点击命中行后 `onSelected` 收到 `category == recurringTask` 的正确命中且弹层关闭；
//  3. 命中 >5 条时的折叠 / 展开使用 `recurring` 键前缀；
//  4. ShellHost 中点击循环任务命中后关闭弹层并跳到待办池页（`inbox`）；
//  5. 英文态分组标题文案为 `Recurring tasks`。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show FluxLogDatabase, RecurringTaskData, openInMemoryFluxLogDatabase;
import 'package:core_domain/core_domain.dart' show WeekdayMask;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/global_search_dialog.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b123-search-widget-test');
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

Future<String> _seedRecurring(
  _Harness harness,
  String title, {
  String note = '',
  int startMinute = 540,
}) {
  return harness.repos.recurring.create(
    title: title,
    weekdayMask: WeekdayMask.monday,
    startMinute: startMinute,
    note: note,
  );
}

/// 种 [count] 条循环任务，返回按 `watchAll()` 顺序排列的命中 id。
Future<List<String>> _seedRecurrings(
  _Harness harness,
  String token,
  int count,
) async {
  for (int i = 0; i < count; i++) {
    await _seedRecurring(
      harness,
      '$token 循环 $i',
      startMinute: 540 + i,
    );
  }
  final List<RecurringTaskData> all =
      await harness.repos.recurring.watchAll().first;
  return all
      .where((RecurringTaskData row) => row.title.contains(token))
      .map((RecurringTaskData row) => row.id)
      .toList(growable: false);
}

void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等防抖定时器 + 真库异步检索 + 结果帧（禁用 `pumpAndSettle`）。
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 250));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  for (int i = 0; i < 18; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drill 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

const ValueKey<String> _fieldKey = ValueKey<String>('global-search-field');
const ValueKey<String> _dialogKey = ValueKey<String>('global-search-dialog');
const ValueKey<String> _openButtonKey = ValueKey<String>('b123-open-search');

ValueKey<String> _groupKey(String category) =>
    ValueKey<String>('global-search-group-$category');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _selectedKey(String category, String id) =>
    ValueKey<String>('global-search-selected-$category-$id');

ValueKey<String> _toggleKey(String category) =>
    ValueKey<String>('global-search-toggle-$category');

/// 直接挂一个带按钮的宿主，点按钮调 [showGlobalSearchDialog]；
/// 返回收集 `onSelected` 命中的列表。
Future<List<GlobalSearchHit>> _mountDialogHost(
  WidgetTester tester,
  _Harness harness, {
  AppLanguage language = AppLanguage.zh,
}) async {
  final List<GlobalSearchHit> selected = <GlobalSearchHit>[];
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: l10nScope(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Center(
                child: TextButton(
                  key: _openButtonKey,
                  onPressed: () => showGlobalSearchDialog(
                    context,
                    onSelected: selected.add,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
        language: language,
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byKey(_openButtonKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return selected;
}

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

Future<void> _sendCtrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await _settle(tester);
}

Future<void> _openSearch(WidgetTester tester) async {
  _shellFocusNode(tester).requestFocus();
  await tester.pump();
  await _sendCtrl(tester, LogicalKeyboardKey.keyF);
}

void main() {
  testWidgets('展示循环任务分组标题与命中行，默认选中第一条', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedRecurring(
        harness,
        'B123-UI 晨间拉伸',
        note: 'B123-UI 备注',
      ),
    ))!;

    final List<GlobalSearchHit> selected =
        await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B123-UI');
    await _settle(tester);

    expect(find.byKey(_groupKey('recurring')), findsOneWidget);
    final Text groupTitle =
        tester.widget<Text>(find.byKey(_groupKey('recurring')));
    expect(groupTitle.data, AppLocalizations.zh.shellSearchGroupRecurring);
    expect(groupTitle.data, '循环任务');
    expect(find.byKey(_hitKey('recurring', id)), findsOneWidget);
    expect(find.byKey(_selectedKey('recurring', id)), findsOneWidget);
    expect(find.text('B123-UI 晨间拉伸'), findsOneWidget);
    expect(selected, isEmpty);

    await _flushTimers(tester);
  });

  testWidgets('点击循环任务命中：onSelected 收到 recurringTask 且弹层关闭', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedRecurring(harness, 'B123-tap 晚间复盘'),
    ))!;

    final List<GlobalSearchHit> selected =
        await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B123-tap');
    await _settle(tester);

    final Finder row = find.byKey(_hitKey('recurring', id));
    expect(row, findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(selected, hasLength(1));
    expect(selected.single.category, GlobalSearchCategory.recurringTask);
    expect(selected.single.id, id);
    expect(find.byKey(_dialogKey), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('循环任务命中 >5 条：前 5 可见，切换键用 recurring 前缀展开全部', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids = (await tester.runAsync(
      () => _seedRecurrings(harness, 'B123-fold', 7),
    ))!;
    expect(ids, hasLength(7));

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B123-fold');
    await _settle(tester);

    for (int i = 0; i < 5; i++) {
      expect(
        find.byKey(_hitKey('recurring', ids[i])),
        findsOneWidget,
        reason: '折叠态前 5 条第 ${i + 1} 条应可见',
      );
    }
    expect(find.byKey(_hitKey('recurring', ids[5])), findsNothing);
    expect(find.byKey(_hitKey('recurring', ids[6])), findsNothing);
    expect(find.byKey(_toggleKey('recurring')), findsOneWidget);

    final Finder toggle = find.byKey(_toggleKey('recurring'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    for (int i = 0; i < 7; i++) {
      expect(
        find.byKey(_hitKey('recurring', ids[i])),
        findsOneWidget,
        reason: '展开后第 ${i + 1} 条应可见',
      );
    }

    await _flushTimers(tester);
  });

  testWidgets('ShellHost：点击循环任务命中后关闭弹层并切到待办池页', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedRecurring(harness, 'B123-nav 循环规则'),
    ))!;

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B123-nav');
    await _settle(tester);

    expect(find.byKey(_groupKey('recurring')), findsOneWidget);
    final Finder row = find.byKey(_hitKey('recurring', id));
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(TodoPoolPage), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('英文态循环任务分组标题为 Recurring tasks', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedRecurring(harness, 'B123-en morning stretch'),
    ))!;

    await _mountDialogHost(tester, harness, language: AppLanguage.en);
    await tester.enterText(find.byKey(_fieldKey), 'B123-en');
    await _settle(tester);

    final Text groupTitle =
        tester.widget<Text>(find.byKey(_groupKey('recurring')));
    expect(groupTitle.data, AppLocalizations.en.shellSearchGroupRecurring);
    expect(groupTitle.data, 'Recurring tasks');
    expect(find.byKey(_hitKey('recurring', id)), findsOneWidget);

    await _flushTimers(tester);
  });
}
