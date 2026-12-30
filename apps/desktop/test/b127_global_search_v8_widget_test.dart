// apps/desktop/test/b127_global_search_v8_widget_test.dart
//
// B127 global search v8 -- widget tests (multi-term in-row visibility).
//
// Locks down:
//  1. A cross-field multi-term hit row shows every hit term (primary line plus
//     snippet);
//  2. Both terms of a cross-field multi-term hit row are highlighted;
//  3. A single-term query does not regress: the hit row still renders and only
//     the hit term is bold;
//  4. The cross-field multi-term row keeps the primary line unchanged and adds
//     the missing term through the snippet.
//
// The highlight probe is the B126 way: `find.byType(Text)` -> `Text.textSpan` ->
// `span.visitChildren` -> the child span whose `fontWeight == w700`.
// `find.byType(RichText)` is deliberately not used.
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
        FluxLogRepositories(db, deviceId: 'b127-search-widget-test');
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

/// Seed one todo, return the id stored in the database.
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

/// Wait for the debounce timer, the real database query and the result frame
/// (`pumpAndSettle` stays disabled).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 250));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  for (int i = 0; i < 18; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// Tear down: drop the UI so the stream subscription is released.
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
const ValueKey<String> _openButtonKey = ValueKey<String>('b127-open-search');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

/// Mount a host with a button that opens the global search dialog.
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

/// All highlighted (bold) segment texts of one hit row.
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

/// All plain texts of one hit row (rich text contributes its plain text).
List<String> _plainTexts(WidgetTester tester, String id) {
  final Finder row = find.byKey(_hitKey('todo', id));
  final List<String> out = <String>[];
  final Iterable<Text> widgets = tester.widgetList<Text>(
    find.descendant(of: row, matching: find.byType(Text)),
  );
  for (final Text widget in widgets) {
    final InlineSpan? span = widget.textSpan;
    out.add(span == null ? (widget.data ?? '') : span.toPlainText());
  }
  return out;
}

/// The whole hit row text (rich text contributes its plain text).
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
  testWidgets('cross-field multi-term hit row shows every hit term', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    // The two terms live in different fields => cross-field multi-term hit.
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha', detail: 'beta project note'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'alpha beta');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    final String rowText = _rowText(tester, id);
    expect(
      rowText,
      contains('alpha'),
      reason: 'the primary line keeps the term it already shows',
    );
    expect(
      rowText,
      contains('beta'),
      reason: 'the term missing from the primary line must show up in the row',
    );

    await _flushTimers(tester);
  });

  testWidgets('both terms of a cross-field multi-term hit row are highlighted', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha', detail: 'beta project note'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'alpha beta');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(
      _matchTexts(tester, id),
      <String>['alpha', 'beta'],
      reason: 'both terms must be bold, the second one inside the snippet',
    );

    await _flushTimers(tester);
  });

  testWidgets('single-term query does not regress: the row renders and only the hit term is bold', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'B127-UI'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B127-UI');
    await _settle(tester);

    expect(find.byKey(_hitKey('todo', id)), findsOneWidget);
    expect(_matchTexts(tester, id), <String>['B127-UI']);

    await _flushTimers(tester);
  });

  testWidgets('the cross-field multi-term row keeps the primary line and adds the snippet', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedTodo(harness, title: 'alpha', detail: 'beta project note'),
    ))!;

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'alpha beta');
    await _settle(tester);

    final List<String> plain = _plainTexts(tester, id);
    expect(
      plain,
      contains('alpha'),
      reason: 'the primary line text stays byte-identical',
    );
    expect(
      plain.any((String text) => text.contains('beta')),
      isTrue,
      reason: 'the snippet line carries the term missing from the primary line',
    );

    await _flushTimers(tester);
  });
}
