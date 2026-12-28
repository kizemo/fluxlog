// apps/desktop/test/b123_global_search_v4_logic_test.dart
//
// B123 全局检索 v4 —— 纯逻辑判别性测试（第 8 组：循环任务）。
//
// 锁住：
//  1. 分组枚举顺序固定：`recurringTask` 位于 `habit` 之后、`contactEvent` 位于
//     `recurringTask` 之后（B124 起枚举共 9 成员）；
//  2. `title` 命中：matchedField='title'、snippet 为空、date 为 null、title 为规则标题；
//  3. `note` 命中：matchedField='note'、snippet 走 snippetAround；
//  4. 空查询 / 空白查询返回空结果；
//  5. 顺序保持仓储返回顺序（不重排），上限 50 条截断；
//  6. `searchGlobal` 真库取数能搜到已停用规则（watchAll 口径，含已停用）；
//  7. 结果模型 isEmpty / total / allInOrder / groupOf 覆盖新组；
//  8. 旧调用点不传 `recurringTasks` 仍工作（新组为空表）。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show
        DayLogData,
        FluxLogDatabase,
        LearningMaterialData,
        PlanItemData,
        RecurringTaskData,
        openInMemoryFluxLogDatabase;
import 'package:core_domain/core_domain.dart' show WeekdayMask;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

RecurringTaskData _task(
  int i, {
  String? title,
  String note = '',
  int startMinute = 540,
  int active = 1,
}) {
  return RecurringTaskData(
    id: 'recurring-$i',
    title: title ?? '循环 $i',
    note: note,
    weekdayMask: 127,
    startMinute: startMinute,
    durationMinutes: 30,
    active: active,
    createdAt: i,
    updatedAt: i,
    originDeviceId: 'dev',
    rev: 1,
    notifyPc: 0,
    notifyMobile: 0,
  );
}

GlobalSearchResult _search({
  required String query,
  List<RecurringTaskData> recurringTasks = const <RecurringTaskData>[],
}) {
  return runGlobalSearch(
    query: query,
    todayIso: _today,
    logs: const <DayLogData>[],
    planItems: const <PlanItemData>[],
    projects: const <ProjectRow>[],
    materials: const <LearningMaterialData>[],
    recurringTasks: recurringTasks,
  );
}

void main() {
  test('枚举成员顺序固定：recurringTask 位于 habit 之后、contactEvent 位于 recurringTask 之后', () {
    expect(
      GlobalSearchCategory.values.map((GlobalSearchCategory c) => c.name).toList(),
      <String>[
        'log',
        'planItem',
        'todo',
        'goal',
        'project',
        'learning',
        'habit',
        'recurringTask',
        'contactEvent',
      ],
    );
  });

  test('title 命中：matchedField=title、snippet 空、date 为 null、title 为规则标题', () {
    final GlobalSearchResult result = _search(
      query: '  TOK-TITLE ',
      recurringTasks: <RecurringTaskData>[
        _task(0, title: 'tok-title 晨间拉伸', note: '普通备注'),
        _task(1, title: '无关规则', note: '也没有'),
      ],
    );
    expect(result.recurringTasks, hasLength(1));
    final GlobalSearchHit hit = result.recurringTasks.single;
    expect(hit.category, GlobalSearchCategory.recurringTask);
    expect(hit.id, 'recurring-0');
    expect(hit.title, 'tok-title 晨间拉伸');
    expect(hit.matchedField, 'title');
    expect(hit.snippet, '');
    expect(hit.date, isNull);
  });

  test('note 命中：matchedField=note、snippet 走 snippetAround', () {
    final String note = '${'前' * 60} tok-note 关键备注 ${'后' * 60}';
    final GlobalSearchResult result = _search(
      query: 'tok-note',
      recurringTasks: <RecurringTaskData>[
        _task(0, title: '普通规则', note: note),
      ],
    );
    expect(result.recurringTasks, hasLength(1));
    final GlobalSearchHit hit = result.recurringTasks.single;
    expect(hit.matchedField, 'note');
    expect(hit.snippet, snippetAround(note, 'tok-note'));
    expect(hit.snippet, contains('tok-note'));
    expect(hit.title, '普通规则');
    expect(hit.date, isNull);
  });

  test('空查询 / 空白查询无结果', () {
    final List<RecurringTaskData> rows = <RecurringTaskData>[
      _task(0, title: '任意规则'),
    ];
    expect(_search(query: '', recurringTasks: rows).isEmpty, isTrue);
    expect(_search(query: '   ', recurringTasks: rows).isEmpty, isTrue);
    expect(_search(query: '   ', recurringTasks: rows).recurringTasks, isEmpty);
  });

  test('顺序保持传入顺序（不重排）；51 条截断为前 50 条', () {
    // 故意传非 startMinute 升序，验证不重排、原样保序。
    final List<RecurringTaskData> rows = <RecurringTaskData>[
      _task(0, title: 'tok-order 第 0 条', startMinute: 900),
      _task(1, title: 'tok-order 第 1 条', startMinute: 100),
      _task(2, title: 'tok-order 第 2 条', startMinute: 500),
    ];
    final GlobalSearchResult ordered = _search(
      query: 'tok-order',
      recurringTasks: rows,
    );
    expect(
      ordered.recurringTasks.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['recurring-0', 'recurring-1', 'recurring-2'],
    );

    final List<RecurringTaskData> many = List<RecurringTaskData>.generate(
      51,
      (int i) => _task(i, title: 'tok-cap 循环 $i'),
    );
    final GlobalSearchResult capped = _search(
      query: 'tok-cap',
      recurringTasks: many,
    );
    expect(capped.recurringTasks, hasLength(kGlobalSearchPerCategoryLimit));
    expect(capped.recurringTasks.first.id, 'recurring-0');
    expect(capped.recurringTasks.last.id, 'recurring-49');
    expect(
      capped.recurringTasks.any((GlobalSearchHit hit) => hit.id == 'recurring-50'),
      isFalse,
      reason: '第 51 条必须被 50 条上限截断',
    );
  });

  test('结果模型聚合：isEmpty / total / allInOrder / groupOf 覆盖新组', () {
    expect(GlobalSearchResult.empty.isEmpty, isTrue);
    expect(GlobalSearchResult.empty.recurringTasks, isEmpty);
    expect(GlobalSearchResult.empty.total, 0);

    final GlobalSearchResult result = _search(
      query: 'tok-agg',
      recurringTasks: <RecurringTaskData>[
        _task(0, title: 'tok-agg 一'),
        _task(1, note: 'tok-agg 二'),
      ],
    );
    expect(result.isEmpty, isFalse);
    expect(result.total, 2);
    expect(
      result.allInOrder.map((GlobalSearchHit hit) => hit.category).toList(),
      <GlobalSearchCategory>[
        GlobalSearchCategory.recurringTask,
        GlobalSearchCategory.recurringTask,
      ],
    );
    expect(result.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
        <String>['recurring-0', 'recurring-1']);
    expect(result.groupOf(GlobalSearchCategory.recurringTask), result.recurringTasks);
    expect(result.groupOf(GlobalSearchCategory.recurringTask), hasLength(2));
    // 其它组仍为空：recurringTask 的命中不会串到别的组。
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      if (category == GlobalSearchCategory.recurringTask) {
        continue;
      }
      expect(result.groupOf(category), isEmpty);
    }
  });

  test('旧调用点不传 recurringTasks 仍工作：新组为空表', () {
    final GlobalSearchResult result = runGlobalSearch(
      query: 'anything',
      todayIso: _today,
      logs: const <DayLogData>[],
      planItems: const <PlanItemData>[],
      projects: const <ProjectRow>[],
      materials: const <LearningMaterialData>[],
    );
    expect(result.isEmpty, isTrue);
    expect(result.recurringTasks, isEmpty);
    expect(result.total, 0);
    expect(
      result.groupOf(GlobalSearchCategory.recurringTask),
      isEmpty,
    );
  });

  test('searchGlobal 真库取数：停用规则也能被搜到（watchAll 口径）', () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b123-logic-test');

    final String activeId = await repos.recurring.create(
      title: 'tok-real 启用规则',
      weekdayMask: WeekdayMask.monday,
      startMinute: 540,
      note: '启用备注',
    );
    final String inactiveId = await repos.recurring.create(
      title: 'tok-real 停用规则',
      weekdayMask: WeekdayMask.monday,
      startMinute: 600,
      note: 'tok-real 停用备注',
    );
    await repos.recurring.setActive(inactiveId, false);

    // 确认仓储侧：listActive 只看到启用项，watchAll 两者都在。
    final List<RecurringTaskData> active =
        await repos.recurring.listActive();
    final List<RecurringTaskData> all = await repos.recurring.watchAll().first;
    expect(active.map((RecurringTaskData r) => r.id).toList(), <String>[activeId]);
    expect(
      all.map((RecurringTaskData r) => r.id).toSet(),
      <String>{activeId, inactiveId},
    );

    final GlobalSearchResult result = await searchGlobal(
      repos: repos,
      todayIso: _today,
      query: 'TOK-REAL',
    );
    expect(result.recurringTasks, hasLength(2));
    final Iterable<String> ids =
        result.recurringTasks.map((GlobalSearchHit hit) => hit.id);
    expect(ids, contains(activeId));
    expect(ids, contains(inactiveId), reason: '已停用规则也必须出现在检索结果中');

    final GlobalSearchHit inactiveHit = result.recurringTasks
        .firstWhere((GlobalSearchHit hit) => hit.id == inactiveId);
    expect(inactiveHit.matchedField, 'title');
    expect(inactiveHit.snippet, '');

    // 只命中停用规则备注：同样能搜到，且走 note 片段。
    final GlobalSearchResult noteOnly = await searchGlobal(
      repos: repos,
      todayIso: _today,
      query: '停用备注',
    );
    expect(noteOnly.recurringTasks, hasLength(1));
    expect(noteOnly.recurringTasks.single.id, inactiveId);
    expect(noteOnly.recurringTasks.single.matchedField, 'note');

    // 未命中任何字段：无结果。
    final GlobalSearchResult miss = await searchGlobal(
      repos: repos,
      todayIso: _today,
      query: 'tok-real-no-such',
    );
    expect(miss.recurringTasks, isEmpty);
  });
}
