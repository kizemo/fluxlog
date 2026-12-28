// apps/desktop/test/b125_global_search_v6_widget_test.dart
//
// B125 全局检索 v6 —— widget 判别性测试（相关度排序 + 全角查询命中）。
//
// 锁住：
//  1. 同组命中行**按相关度顺序渲染**：源序在前的低分项被排到后面；
//  2. 全角查询（`ＴＯＤＯ`）能命中半角内容，半角查询能命中全角内容，且渲染出
//     该行（命中段仍是原文全角）；
//  3. 展开「查看全部」后，命中行顺序仍按相关度（高质量命中在第一条）。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show FluxLogDatabase, openInMemoryFluxLogDatabase;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/global_search_dialog.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b125-search-widget-test');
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
}

/// 种一条待办，返回库里的 id。
Future<String> _seedTodo(
  _Harness harness, {
  required String title,
  String detail = '',
}) async {
  final String id = await harness.repos.todo.create(title: title, detail: detail);
  return id;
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

/// 收尾：卸掉界面放掉流订阅。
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
const ValueKey<String> _openButtonKey = ValueKey<String>('b125-open-search');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _selectedKey(String category, String id) =>
    ValueKey<String>('global-search-selected-$category-$id');

ValueKey<String> _toggleKey(String category) =>
    ValueKey<String>('global-search-toggle-$category');

/// 直接挂一个带按钮的宿主，点按钮调 [showGlobalSearchDialog]。
Future<void> _mountDialogHost(WidgetTester tester, _Harness harness) async {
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
                    onSelected: (GlobalSearchHit hit) {},
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byKey(_openButtonKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// 命中行在界面上的纵向位置（用于判定渲染顺序）。
double _rowTop(WidgetTester tester, String id) =>
    tester.getTopLeft(find.byKey(_hitKey('todo', id))).dy;

void main() {
  testWidgets('同组命中行按相关度顺序渲染：源序在前的高分项被提到最前', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    // 源序第一条：标题不含查询词 ⇒ 命中在 detail 字段（词边界，50 分）。
    final String lowId = (await tester.runAsync(
      () => _seedTodo(
        harness,
        title: '普通待办甲',
        detail: '说明里有 B125-UI',
      ),
    ))!;
    // 源序第二条：标题精确命中（120 分）。
    final String highId = (await tester.runAsync(
      () => _seedTodo(harness, title: 'B125-UI'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B125-UI');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', lowId)), findsOneWidget);
    expect(find.byKey(_hitKey('todo', highId)), findsOneWidget);
    expect(
      _rowTop(tester, highId),
      lessThan(_rowTop(tester, lowId)),
      reason: '标题精确命中（120 分）必须渲染在说明字段命中（50 分）之前',
    );
    expect(
      find.byKey(_selectedKey('todo', highId)),
      findsOneWidget,
      reason: '默认选中第一条命中（相关度最高的那条）',
    );
    expect(find.byKey(_selectedKey('todo', lowId)), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('全角查询能命中半角内容、半角查询能命中全角内容，且渲染出该行', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'ＴＯＤＯ 计划'),
    ))!;

    await _mountDialogHost(tester, harness);

    // 全角查询命中半角内容。
    await tester.enterText(find.byKey(_fieldKey), 'todo');
    await _settle(tester);
    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(find.text('ＴＯＤＯ 计划'), findsOneWidget);

    // 半角查询命中全角内容。
    await tester.enterText(find.byKey(_fieldKey), 'ＴＯＤＯ');
    await _settle(tester);
    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(find.text('ＴＯＤＯ 计划'), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('展开「查看全部」后命中行顺序仍按相关度', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    // 源序前 6 条：标题前缀命中（90 分）；最后一条：标题精确命中（120 分）。
    final List<String> ids = <String>[];
    for (int i = 0; i < 6; i++) {
      ids.add(
        (await tester.runAsync(
          () => _seedTodo(harness, title: 'B125-fold 条目 $i'),
        ))!,
      );
    }
    final String bestId = (await tester.runAsync(
      () => _seedTodo(harness, title: 'B125-fold'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B125-fold');
    await _settle(tester);

    // 折叠态：前 5 条 = 相关度最高的那条 + 源序前 4 条同分命中。
    expect(find.byKey(_hitKey('todo', bestId)), findsOneWidget);
    for (int i = 0; i < 4; i++) {
      expect(find.byKey(_hitKey('todo', ids[i])), findsOneWidget);
    }
    expect(find.byKey(_hitKey('todo', ids[4])), findsNothing);
    expect(find.byKey(_hitKey('todo', ids[5])), findsNothing);

    // 展开：7 条全可见，顺序仍是相关度优先。
    final Finder toggle = find.byKey(_toggleKey('todo'));
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    for (final String id in ids) {
      expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    }
    expect(
      _rowTop(tester, bestId),
      lessThan(_rowTop(tester, ids[0])),
      reason: '展开后高质量命中仍排在最前',
    );
    expect(
      _rowTop(tester, ids[0]),
      lessThan(_rowTop(tester, ids[1])),
      reason: '同分命中保持源序',
    );

    await _flushTimers(tester);
  });
}
