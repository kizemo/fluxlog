// apps/desktop/test/b124_global_search_v5_widget_test.dart
//
// B124 全局检索 v5 —— widget 判别性测试（第 9 组：联系人纪念日）。
//
// 锁住：
//  1. 输入查询后出现联系人纪念日分组标题键 `global-search-group-contact` 与
//     命中行键 `global-search-hit-contact-<id>`，默认选中第一条；
//  2. 命中行显示姓名 + 纪念日月日（`MM-DD`）+ **本地化**的类型标签
//     （`global-search-hit-label-contact-<id>`）；
//  3. 点击命中行后 `onSelected` 收到 `category == contactEvent` 的正确命中且弹层关闭；
//  4. 命中 >5 条时的折叠 / 展开使用 `contact` 键前缀；
//  5. ShellHost 中点击联系人纪念日命中后关闭弹层并跳到日历页（`calendar`）；
//  6. 英文态分组标题为 `Contact events`，类型标签为 `Birthday`。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show FluxLogDatabase, openInMemoryFluxLogDatabase;
import 'package:core_domain/core_domain.dart' show ContactEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/app.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/calendar_page.dart';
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
        FluxLogRepositories(db, deviceId: 'b124-search-widget-test');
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

/// 种一条联系人纪念日（返回库里的 id：先按姓名查回来）。
Future<String> _seedContact(
  _Harness harness,
  String contactName, {
  String eventType = 'birthday',
  int month = 3,
  int day = 14,
  String? contactKey,
}) async {
  await harness.repos.contactEvent.upsertFromContact(
    contactKey: contactKey ?? 'ck-${contactName.hashCode}',
    contactName: contactName,
    eventType: eventType,
    month: month,
    day: day,
  );
  final List<ContactEvent> all = await harness.repos.contactEvent.listAll();
  final ContactEvent row = all.firstWhere(
    (ContactEvent row) => row.contactName == contactName,
  );
  return row.id;
}

/// 种 [count] 条联系人纪念日，返回按 `listAll()` 顺序排列的命中 id。
Future<List<String>> _seedContacts(
  _Harness harness,
  String token,
  int count,
) async {
  for (int i = 0; i < count; i++) {
    await harness.repos.contactEvent.upsertFromContact(
      contactKey: 'ck-$token-$i',
      contactName: '$token 联系人 $i',
      eventType: 'birthday',
      month: 3,
      day: 14,
    );
  }
  final List<ContactEvent> all = await harness.repos.contactEvent.listAll();
  return all
      .where((ContactEvent row) => row.contactName.contains(token))
      .map((ContactEvent row) => row.id)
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
const ValueKey<String> _dialogKey = ValueKey<String>('global-search-dialog');
const ValueKey<String> _openButtonKey = ValueKey<String>('b124-open-search');

ValueKey<String> _groupKey(String category) =>
    ValueKey<String>('global-search-group-$category');

ValueKey<String> _hitKey(String category, String id) =>
    ValueKey<String>('global-search-hit-$category-$id');

ValueKey<String> _hitLabelKey(String category, String id) =>
    ValueKey<String>('global-search-hit-label-$category-$id');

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
  testWidgets('展示联系人纪念日分组标题与命中行（姓名 / 月日 / 类型标签）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedContact(
        harness,
        'B124-UI 张三',
        eventType: 'birthday',
        month: 3,
        day: 14,
      ),
    ))!;

    final List<GlobalSearchHit> selected =
        await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B124-UI');
    await _settle(tester);

    expect(find.byKey(_groupKey('contact')), findsOneWidget);
    final Text groupTitle =
        tester.widget<Text>(find.byKey(_groupKey('contact')));
    expect(groupTitle.data, AppLocalizations.zh.shellSearchGroupContact);
    expect(groupTitle.data, '联系人纪念日');
    expect(find.byKey(_hitKey('contact', id)), findsOneWidget);
    expect(find.byKey(_selectedKey('contact', id)), findsOneWidget);
    expect(find.text('B124-UI 张三'), findsOneWidget);
    // 纪念日月日以 `MM-DD` 展示在命中行里。
    expect(find.text('03-14'), findsOneWidget);
    // 类型标签走本地化（数据层只给类型码）。
    final Text label =
        tester.widget<Text>(find.byKey(_hitLabelKey('contact', id)));
    expect(label.data, AppLocalizations.zh.calendarContactEventBirthday);
    expect(label.data, '生日');
    expect(selected, isEmpty);

    await _flushTimers(tester);
  });

  testWidgets('点击联系人纪念日命中：onSelected 收到 contactEvent 且弹层关闭', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedContact(
        harness,
        'B124-tap 李四',
        eventType: 'anniversary',
        month: 12,
        day: 31,
      ),
    ))!;

    final List<GlobalSearchHit> selected =
        await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B124-tap');
    await _settle(tester);

    final Finder row = find.byKey(_hitKey('contact', id));
    expect(row, findsOneWidget);
    expect(find.text('12-31'), findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(selected, hasLength(1));
    expect(selected.single.category, GlobalSearchCategory.contactEvent);
    expect(selected.single.id, id);
    expect(selected.single.title, 'B124-tap 李四');
    expect(selected.single.date, '12-31');
    expect(selected.single.detail, 'anniversary');
    expect(find.byKey(_dialogKey), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('联系人纪念日命中 >5 条：前 5 可见，切换键用 contact 前缀展开全部', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final List<String> ids = (await tester.runAsync(
      () => _seedContacts(harness, 'B124-fold', 7),
    ))!;
    expect(ids, hasLength(7));

    await _mountDialogHost(tester, harness);
    await tester.enterText(find.byKey(_fieldKey), 'B124-fold');
    await _settle(tester);

    for (int i = 0; i < 5; i++) {
      expect(
        find.byKey(_hitKey('contact', ids[i])),
        findsOneWidget,
        reason: '折叠态前 5 条第 ${i + 1} 条应可见',
      );
    }
    expect(find.byKey(_hitKey('contact', ids[5])), findsNothing);
    expect(find.byKey(_hitKey('contact', ids[6])), findsNothing);
    expect(find.byKey(_toggleKey('contact')), findsOneWidget);

    final Finder toggle = find.byKey(_toggleKey('contact'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    for (int i = 0; i < 7; i++) {
      expect(
        find.byKey(_hitKey('contact', ids[i])),
        findsOneWidget,
        reason: '展开后第 ${i + 1} 条应可见',
      );
    }

    await _flushTimers(tester);
  });

  testWidgets('ShellHost：点击联系人纪念日命中后关闭弹层并切到日历页', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedContact(harness, 'B124-nav 王五'),
    ))!;

    await harness.mountHost(tester);
    await _settle(tester);
    await _openSearch(tester);
    await tester.enterText(find.byKey(_fieldKey), 'B124-nav');
    await _settle(tester);

    expect(find.byKey(_groupKey('contact')), findsOneWidget);
    final Finder row = find.byKey(_hitKey('contact', id));
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _settle(tester);

    expect(find.byKey(_dialogKey), findsNothing);
    expect(find.byType(CalendarPage), findsOneWidget);

    await _flushTimers(tester);
  });

  testWidgets('英文态分组标题为 Contact events，类型标签为 Birthday', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    final String id = (await tester.runAsync(
      () => _seedContact(harness, 'B124-en John'),
    ))!;

    await _mountDialogHost(tester, harness, language: AppLanguage.en);
    await tester.enterText(find.byKey(_fieldKey), 'B124-en');
    await _settle(tester);

    final Text groupTitle =
        tester.widget<Text>(find.byKey(_groupKey('contact')));
    expect(groupTitle.data, AppLocalizations.en.shellSearchGroupContact);
    expect(groupTitle.data, 'Contact events');
    expect(find.byKey(_hitKey('contact', id)), findsOneWidget);
    final Text label =
        tester.widget<Text>(find.byKey(_hitLabelKey('contact', id)));
    expect(label.data, AppLocalizations.en.calendarContactEventBirthday);
    expect(label.data, 'Birthday');

    await _flushTimers(tester);
  });
}
