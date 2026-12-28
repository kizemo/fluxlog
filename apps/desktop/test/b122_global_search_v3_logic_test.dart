// apps/desktop/test/b122_global_search_v3_logic_test.dart
//
// B122 全局检索 v3 —— 纯逻辑判别性测试。
//
// 锁住：
//  1. 分组预览条数常量 `kGlobalSearchGroupPreviewCount = 5`；
//  2. `visibleSearchHits`：每组 >5 只可见前 5 条、≤5 全可见、展开组显示全部；
//  3. 可见列表顺序与分组固定顺序一致（日志 → 计划条目 → 待办池 → 目标 → 项目
//     → 学习资料 → 习惯 → 循环任务 → 联系人纪念日），组内保持原顺序；
//  4. `clampSearchSelectionIndex`：首项再上仍首项、末项再下仍末项、空列表 -1；
//  5. 每类 50 条上限与展开叠加：展开后仍只到 50 条，第 51 条永远不出现。
import 'package:core_db/core_db.dart'
    show DayLogData, HabitData, LearningMaterialData, PlanItemData;
import 'package:core_domain/core_domain.dart' show Todo;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

GlobalSearchHit _hit(GlobalSearchCategory category, String id) {
  return GlobalSearchHit(
    category: category,
    id: id,
    matchedField: 'title',
    snippet: '',
    title: 'title-$id',
  );
}

List<GlobalSearchHit> _group(GlobalSearchCategory category, int count) {
  return List<GlobalSearchHit>.generate(
    count,
    (int i) => _hit(category, '${category.name}-$i'),
  );
}

GlobalSearchResult _resultWith(Map<GlobalSearchCategory, int> counts) {
  List<GlobalSearchHit> make(GlobalSearchCategory category) =>
      _group(category, counts[category] ?? 0);
  return GlobalSearchResult(
    logs: make(GlobalSearchCategory.log),
    planItems: make(GlobalSearchCategory.planItem),
    todos: make(GlobalSearchCategory.todo),
    goals: make(GlobalSearchCategory.goal),
    projects: make(GlobalSearchCategory.project),
    learning: make(GlobalSearchCategory.learning),
    habits: make(GlobalSearchCategory.habit),
    recurringTasks: make(GlobalSearchCategory.recurringTask),
    contactEvents: make(GlobalSearchCategory.contactEvent),
  );
}

List<Todo> _todos(int count, String needle) =>
    List<Todo>.generate(count, (int i) {
      return Todo(
        id: 'todo-$i',
        title: '$needle 待办 $i',
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
      );
    });

List<HabitData> _habits(int count, String needle) =>
    List<HabitData>.generate(count, (int i) {
      return HabitData(
        id: 'habit-$i',
        name: '$needle 习惯 $i',
        description: '',
        type: 'normal',
        targetUnit: '',
        scheduleType: 'daily',
        weekdays: '',
        checklistJson: '[]',
        domain: '',
        startDate: '2026-10-01',
        archived: 0,
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
        rev: 1,
      );
    });

void main() {
  test('预览常量 = 5；每组 >5 只可见前 5 条，≤5 全部可见', () {
    expect(kGlobalSearchGroupPreviewCount, 5);

    // 九组各 7 条：折叠态每组只取前 5 条。
    final GlobalSearchResult seven = _resultWith(
      <GlobalSearchCategory, int>{
        for (final GlobalSearchCategory c in GlobalSearchCategory.values) c: 7,
      },
    );
    final List<GlobalSearchHit> collapsed =
        visibleSearchHits(seven, const <GlobalSearchCategory>{});
    expect(collapsed, hasLength(45));
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      final List<String> ids = collapsed
          .where((GlobalSearchHit hit) => hit.category == category)
          .map((GlobalSearchHit hit) => hit.id)
          .toList();
      expect(ids, <String>[
        for (int i = 0; i < 5; i++) '${category.name}-$i',
      ], reason: '折叠态 ${category.name} 只可见前 5 条');
    }

    // 九组各 5 条：全部可见（不触发截断）。
    final GlobalSearchResult five = _resultWith(
      <GlobalSearchCategory, int>{
        for (final GlobalSearchCategory c in GlobalSearchCategory.values) c: 5,
      },
    );
    final List<GlobalSearchHit> fiveVisible =
        visibleSearchHits(five, const <GlobalSearchCategory>{});
    expect(fiveVisible, hasLength(45));
    expect(
      fiveVisible.map((GlobalSearchHit hit) => hit.id).toSet(),
      five.allInOrder.map((GlobalSearchHit hit) => hit.id).toSet(),
    );

    // 少于 5 条：全部可见。
    final GlobalSearchResult three = _resultWith(
      <GlobalSearchCategory, int>{
        GlobalSearchCategory.log: 3,
        GlobalSearchCategory.todo: 2,
        GlobalSearchCategory.habit: 1,
      },
    );
    final List<GlobalSearchHit> threeVisible =
        visibleSearchHits(three, const <GlobalSearchCategory>{});
    expect(threeVisible, hasLength(6));
    expect(
      threeVisible.map((GlobalSearchHit hit) => hit.id).toList(),
      three.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
    );

    // 空结果：空列表。
    expect(
      visibleSearchHits(GlobalSearchResult.empty, const <GlobalSearchCategory>{}),
      isEmpty,
    );
  });

  test('展开组显示该组全部命中；未展开组仍只显示前 5 条', () {
    final GlobalSearchResult result = _resultWith(
      <GlobalSearchCategory, int>{
        GlobalSearchCategory.log: 7,
        GlobalSearchCategory.planItem: 7,
        GlobalSearchCategory.todo: 7,
      },
    );

    final List<GlobalSearchHit> todoExpanded = visibleSearchHits(
      result,
      const <GlobalSearchCategory>{GlobalSearchCategory.todo},
    );
    expect(todoExpanded, hasLength(5 + 5 + 7));
    expect(
      todoExpanded
          .where((GlobalSearchHit hit) => hit.category == GlobalSearchCategory.log)
          .map((GlobalSearchHit hit) => hit.id)
          .toList(),
      <String>['log-0', 'log-1', 'log-2', 'log-3', 'log-4'],
    );
    expect(
      todoExpanded
          .where(
            (GlobalSearchHit hit) => hit.category == GlobalSearchCategory.planItem,
          )
          .map((GlobalSearchHit hit) => hit.id)
          .toList(),
      <String>[
        'planItem-0',
        'planItem-1',
        'planItem-2',
        'planItem-3',
        'planItem-4',
      ],
    );
    expect(
      todoExpanded
          .where(
            (GlobalSearchHit hit) => hit.category == GlobalSearchCategory.todo,
          )
          .map((GlobalSearchHit hit) => hit.id)
          .toList(),
      <String>[for (int i = 0; i < 7; i++) 'todo-$i'],
    );

    // 全部展开：七条 7 条一个不少。
    final List<GlobalSearchHit> allExpanded = visibleSearchHits(
      result,
      GlobalSearchCategory.values.toSet(),
    );
    expect(allExpanded, hasLength(21));
    expect(
      allExpanded.map((GlobalSearchHit hit) => hit.id).toList(),
      result.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
    );
  });

  test('可见列表顺序：始终按九组固定顺序拼接，组内保持原顺序', () {
    final GlobalSearchResult result = _resultWith(
      <GlobalSearchCategory, int>{
        GlobalSearchCategory.contactEvent: 3,
        GlobalSearchCategory.recurringTask: 2,
        GlobalSearchCategory.habit: 2,
        GlobalSearchCategory.learning: 1,
        GlobalSearchCategory.project: 3,
        GlobalSearchCategory.goal: 2,
        GlobalSearchCategory.todo: 4,
        GlobalSearchCategory.planItem: 1,
        GlobalSearchCategory.log: 2,
      },
    );
    const List<GlobalSearchCategory> expectedOrder = <GlobalSearchCategory>[
      GlobalSearchCategory.log,
      GlobalSearchCategory.planItem,
      GlobalSearchCategory.todo,
      GlobalSearchCategory.goal,
      GlobalSearchCategory.project,
      GlobalSearchCategory.learning,
      GlobalSearchCategory.habit,
      GlobalSearchCategory.recurringTask,
      GlobalSearchCategory.contactEvent,
    ];

    // 折叠态（每组都不超过 5）：顺序等于 allInOrder。
    final List<GlobalSearchHit> collapsed =
        visibleSearchHits(result, const <GlobalSearchCategory>{});
    expect(
      collapsed.map((GlobalSearchHit hit) => hit.category).toList(),
      <GlobalSearchCategory>[
        for (final GlobalSearchCategory c in expectedOrder)
          for (int i = 0; i < result.groupOf(c).length; i++) c,
      ],
    );
    expect(
      collapsed.map((GlobalSearchHit hit) => hit.id).toList(),
      result.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
    );

    // 展开 learning 后顺序仍按分组固定顺序（不提前到末尾）。
    final List<GlobalSearchHit> expanded = visibleSearchHits(
      result,
      const <GlobalSearchCategory>{GlobalSearchCategory.learning},
    );
    expect(
      expanded.map((GlobalSearchHit hit) => hit.id).toList(),
      result.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
    );
  });

  test('选中索引夹紧：首项再上仍首项、末项再下仍末项、空列表 -1', () {
    // 空列表：一律 -1。
    expect(clampSearchSelectionIndex(0, 0, 0), -1);
    expect(clampSearchSelectionIndex(0, 1, 0), -1);
    expect(clampSearchSelectionIndex(0, -1, 0), -1);
    expect(clampSearchSelectionIndex(3, -1, -2), -1);

    // 首项再上：夹在 0（不循环到末项）。
    expect(clampSearchSelectionIndex(0, -1, 5), 0);
    expect(clampSearchSelectionIndex(0, 1, 5), 1);

    // 末项再下：夹在 length-1（不循环到首项）。
    expect(clampSearchSelectionIndex(4, 1, 5), 4);
    expect(clampSearchSelectionIndex(4, -1, 5), 3);

    // 中间正常移动。
    expect(clampSearchSelectionIndex(2, 1, 5), 3);
    expect(clampSearchSelectionIndex(2, -1, 5), 1);

    // 单元素：两个方向都停在 0。
    expect(clampSearchSelectionIndex(0, 1, 1), 0);
    expect(clampSearchSelectionIndex(0, -1, 1), 0);

    // 越界初值也夹回合法区间。
    expect(clampSearchSelectionIndex(-1, 0, 3), 0);
    expect(clampSearchSelectionIndex(99, 0, 3), 2);
  });

  test('50 条上限与展开叠加：展开后仍只到 50 条，第 51 条不出现', () {
    final GlobalSearchResult result = runGlobalSearch(
      query: 'cap',
      todayIso: _today,
      logs: const <DayLogData>[],
      planItems: const <PlanItemData>[],
      projects: const <ProjectRow>[],
      materials: const <LearningMaterialData>[],
      todos: _todos(51, 'cap'),
      habits: _habits(51, 'cap'),
    );
    expect(result.todos, hasLength(50));
    expect(result.habits, hasLength(50));

    // 折叠：两组各 5 条。
    final List<GlobalSearchHit> collapsed =
        visibleSearchHits(result, const <GlobalSearchCategory>{});
    expect(collapsed, hasLength(10));
    expect(
      collapsed.where((GlobalSearchHit hit) => hit.id == 'todo-50'),
      isEmpty,
    );
    expect(
      collapsed.where((GlobalSearchHit hit) => hit.id == 'habit-50'),
      isEmpty,
    );

    // 展开待办池：50 条全部可见，仍是第 51 条之前的上限截断。
    final List<GlobalSearchHit> todoExpanded = visibleSearchHits(
      result,
      const <GlobalSearchCategory>{GlobalSearchCategory.todo},
    );
    expect(todoExpanded, hasLength(5 + 50));
    expect(
      todoExpanded
          .where((GlobalSearchHit hit) => hit.category == GlobalSearchCategory.todo)
          .map((GlobalSearchHit hit) => hit.id)
          .toList(),
      <String>[for (int i = 0; i < 50; i++) 'todo-$i'],
    );
    expect(
      todoExpanded.where((GlobalSearchHit hit) => hit.id == 'todo-50'),
      isEmpty,
      reason: '第 51 条被 50 条上限截断，展开也不可见',
    );

    // 两组都展开：50 + 50 = 100。
    final List<GlobalSearchHit> bothExpanded = visibleSearchHits(
      result,
      const <GlobalSearchCategory>{
        GlobalSearchCategory.todo,
        GlobalSearchCategory.habit,
      },
    );
    expect(bothExpanded, hasLength(100));
    expect(
      bothExpanded.where((GlobalSearchHit hit) => hit.id == 'habit-50'),
      isEmpty,
    );
    expect(bothExpanded.last.id, 'habit-49');
  });
}
