// apps/desktop/test/b126_global_search_v7_widget_test.dart
//
// B126 全局检索 v7 —— widget 判别性测试（多词 AND 渲染 + 多词高亮）。
//
// 锁住：
//  1. 多词查询**只渲染所有词都命中**的命中行；只命中一个词的行不渲染；
//  2. 多词命中行里**每个词都高亮**（命中段 = 加粗段），且命中段文本取原文；
//  3. 单词查询渲染不回归：命中行仍渲染，只有命中词加粗。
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
        FluxLogRepositories(db, deviceId: 'b126-search-widget-test');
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
const ValueKey<String> _openButtonKey = ValueKey<String>('b126-open-search');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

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

/// 命中行里所有**高亮段**的文本（加粗段 = 命中段）。
///
/// 口径与 b121 的「命中加粗」判据一致：读 [Text.textSpan] 的子 span，
/// 命中段 = `fontWeight == w700` 的那些（段文本取**原文**）。
List<String> _matchTexts(WidgetTester tester, String id) {
  final Finder row = find.byKey(_hitKey('todo', id));
  final List<String> out = <String>[];
  final Iterable<Text> widgets = tester.widgetList<Text>(
    find.descendant(of: row, matching: find.byType(Text)),
  );
  for (final Text widget in widgets) {
    final InlineSpan? span = widget.textSpan;
    if (span == null) {
      continue;
    }
    span.visitChildren((InlineSpan child) {
      if (child is TextSpan && child.style?.fontWeight == FontWeight.w700) {
        out.add(child.text ?? '');
      }
      return true;
    });
  }
  return out;
}

/// 命中行里所有文本拼起来的字符串（富文本取纯文本）。
String _rowText(WidgetTester tester, String id) {
  final Finder row = find.byKey(_hitKey('todo', id));
  final StringBuffer buffer = StringBuffer();
  final Iterable<Text> widgets = tester.widgetList<Text>(
    find.descendant(of: row, matching: find.byType(Text)),
  );
  for (final Text widget in widgets) {
    final InlineSpan? span = widget.textSpan;
    buffer.write(span == null ? (widget.data ?? '') : span.toPlainText());
  }
  return buffer.toString();
}

void main() {
  testWidgets('多词查询只渲染所有词都命中的行；只命中一个词的行不渲染', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    // 两个词分别落在标题与说明里 ⇒ 跨字段 AND 命中。
    final String hitId = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha', detail: '说明里有 beta'),
    ))!;
    // 只命中 'alpha' ⇒ 多词 AND 下不命中。
    final String missId = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha only'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'alpha beta');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', hitId)), findsOneWidget);
    expect(
      find.byKey(_hitKey('todo', missId)),
      findsNothing,
      reason: '只命中一个词的记录在多词 AND 下不得渲染',
    );
    expect(_rowText(tester, hitId), contains('alpha'));

    await _flushTimers(tester);
  });

  testWidgets('多词命中行里每个词都高亮（命中段文本取原文）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha beta'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'alpha beta');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(
      _matchTexts(tester, id),
      <String>['alpha', 'beta'],
      reason: '两个词都必须被标成高亮段',
    );

    await _flushTimers(tester);
  });

  testWidgets('单词查询渲染不回归：命中行仍渲染，只有命中词加粗', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'B126-UI'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B126-UI');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(_matchTexts(tester, id), <String>['B126-UI']);

    await _flushTimers(tester);
  });
}
