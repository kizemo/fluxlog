// apps/desktop/test/b121_global_search_v2_logic_test.dart
//
// B121 全局检索 v2 —— 纯检索逻辑判别性测试。
//
// 锁住：
//  1. 分组枚举顺序固定：日志 → 计划条目 → 待办池 → 目标 → 项目 → 学习资料 → 习惯
//     → 循环任务 → 联系人纪念日；
//  2. 待办池字段（title / detail）、目标字段（title / note / keywords / reviewNote /
//     improveNote，archivedAt != null 排除）、习惯字段（name / description）；
//  3. 新组排序保持仓储返回顺序，并记录在结果模型中；
//  4. 每类 50 条上限边界：51 条命中只保留前 50，50 条全保留（九类全覆盖）；
//  5. 结果模型聚合：empty / isEmpty / total / allInOrder / groupOf；
//  6. 高亮切分纯函数 `splitHighlightSegments`：大小写不敏感、全部出现处；
//  7. `searchGlobal` 真库取数：八类汇总，归档目标 / 归档资料排除。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show
        DayLogData,
        FluxLogDatabase,
        HabitData,
        LearningMaterialData,
        PlanItemData,
        RecurringTaskData,
        openInMemoryFluxLogDatabase;
import 'package:core_domain/core_domain.dart'
    show ContactEvent, GoalKind, GoalStatus, Todo;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/goal_store.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

/// 内存真库 + 真仓储。
final class _Harness {
  _Harness._(this.repos);

  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b121-logic-test');
    addTearDown(db.close);
    return _Harness._(repos);
  }

  Future<String> addTodo({required String title, String detail = ''}) {
    return repos.todo.create(title: title, detail: detail);
  }

  Future<String> addGoal({
    required String title,
    String? note,
    String? keywords,
    String? reviewNote,
    String? improveNote,
    GoalKind kind = GoalKind.weekly,
  }) {
    return GoalStore(repos).createGoal(
      kind: kind,
      title: title,
      note: note,
      keywords: keywords,
      reviewNote: reviewNote,
      improveNote: improveNote,
    );
  }

  Future<String> addHabit({
    required String name,
    String description = '',
    String domain = '',
  }) {
    return repos.habit.createHabit(
      name: name,
      description: description,
      domain: domain,
      startDate: '2026-10-01',
    );
  }

  Future<GlobalSearchResult> search(String query) {
    return searchGlobal(repos: repos, todayIso: _today, query: query);
  }
}

List<DayLogData> _logs(int count, String needle) =>
    List<DayLogData>.generate(count, (int i) {
      return DayLogData(
        id: 'log-$i',
        date: shiftIsoDate(_today, -i),
        mode: 'full',
        learning: '$needle 日志 $i',
        good: '',
        improve: '',
        controllable: '',
        uncontrollable: '',
        nextAction: '',
        moodNote: '',
        moodFailed: 0,
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
        rev: 1,
      );
    });

List<PlanItemData> _plans(int count, String needle) =>
    List<PlanItemData>.generate(count, (int i) {
      return PlanItemData(
        id: 'plan-$i',
        date: _today,
        title: '$needle 计划 $i',
        detail: '',
        sourceType: 'manual',
        domain: '',
        status: 'open',
        resultNote: '',
        isHabitRef: 0,
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
        rev: 1,
      );
    });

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

List<GoalRow> _goals(int count, String needle) =>
    List<GoalRow>.generate(count, (int i) {
      return GoalRow(
        id: 'goal-$i',
        kind: GoalKind.weekly,
        title: '$needle 目标 $i',
        status: GoalStatus.active,
        periodStart: 0,
        createdAt: i,
        updatedAt: i,
      );
    });

List<ProjectRow> _projects(int count, String needle) =>
    List<ProjectRow>.generate(count, (int i) {
      return ProjectRow(
        id: 'project-$i',
        name: '$needle 项目 $i',
        goal: '',
        startDate: null,
        endDate: null,
        status: 'active',
        milestones: const <MilestoneRow>[],
      );
    });

List<LearningMaterialData> _materials(int count, String needle) =>
    List<LearningMaterialData>.generate(count, (int i) {
      return LearningMaterialData(
        id: 'mat-$i',
        categoryId: 'cat',
        title: '$needle 资料 $i',
        totalMinutes: 0,
        archived: 0,
        sortOrder: i,
        createdAt: i,
        updatedAt: i,
        favorite: 0,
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

List<RecurringTaskData> _recurringTasks(int count, String needle) =>
    List<RecurringTaskData>.generate(count, (int i) {
      return RecurringTaskData(
        id: 'recurring-$i',
        title: '$needle 循环 $i',
        note: '',
        weekdayMask: 127,
        startMinute: i,
        durationMinutes: 30,
        active: 1,
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
        rev: 1,
        notifyPc: 0,
        notifyMobile: 0,
      );
    });

List<ContactEvent> _contactEvents(int count, String needle) =>
    List<ContactEvent>.generate(count, (int i) {
      return ContactEvent(
        id: 'contact-$i',
        contactKey: 'ck-$i',
        contactName: '$needle 联系人 $i',
        eventType: 'birthday',
        month: 3,
        day: 14,
        createdAt: i,
        updatedAt: i,
        originDeviceId: 'dev',
      );
    });

GlobalSearchResult _runAll({
  required int count,
  String query = 'cap',
}) {
  return runGlobalSearch(
    query: query,
    todayIso: _today,
    logs: _logs(count, 'cap'),
    planItems: _plans(count, 'cap'),
    todos: _todos(count, 'cap'),
    goals: _goals(count, 'cap'),
    projects: _projects(count, 'cap'),
    materials: _materials(count, 'cap'),
    habits: _habits(count, 'cap'),
    recurringTasks: _recurringTasks(count, 'cap'),
    contactEvents: _contactEvents(count, 'cap'),
  );
}

void main() {
  test('分组枚举顺序固定：九类按约定顺序声明', () {
    expect(
      GlobalSearchCategory.values
          .map((GlobalSearchCategory c) => c.name)
          .toList(),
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
    expect(kGlobalSearchPerCategoryLimit, 50);
    expect(kGlobalSearchDebounceMs, 200);
  });

  test('待办池字段（title / detail）：title 命中 snippet 置空；detail 命中带片段；顺序保持 listOpen()', () async {
    final _Harness h = _Harness.create();
    final String titleId = await h.addTodo(title: '待办标题 tok-todo-title');
    final String detailId = await h.addTodo(
      title: '普通待办',
      detail: '详情里有 tok-todo-detail',
    );
    final List<Todo> openRows = await h.repos.todo.listOpen();

    final GlobalSearchResult titleHit = await h.search('tok-todo-title');
    expect(titleHit.todos, hasLength(1));
    expect(titleHit.todos.single.id, titleId);
    expect(titleHit.todos.single.category, GlobalSearchCategory.todo);
    expect(titleHit.todos.single.matchedField, 'title');
    expect(titleHit.todos.single.title, '待办标题 tok-todo-title');
    expect(titleHit.todos.single.snippet, isEmpty);

    final GlobalSearchResult detailHit = await h.search('tok-todo-detail');
    expect(detailHit.todos, hasLength(1));
    expect(detailHit.todos.single.id, detailId);
    expect(detailHit.todos.single.matchedField, 'detail');
    expect(detailHit.todos.single.snippet, contains('tok-todo-detail'));

    final GlobalSearchResult allHit = await h.search('待办');
    expect(
      allHit.todos.map((GlobalSearchHit hit) => hit.id).toList(),
      openRows.map((Todo row) => row.id).toList(),
      reason: '待办池保持 listOpen() 顺序',
    );
  });

  test('目标 5 个字段逐一命中；archivedAt != null 的目标排除', () async {
    final _Harness h = _Harness.create();
    await h.addGoal(title: '目标标题 tok-goal-title');
    await h.addGoal(title: '普通目标一', note: '说明里有 tok-goal-note');
    await h.addGoal(title: '普通目标二', keywords: '标签 tok-goal-keywords');
    await h.addGoal(title: '普通目标三', reviewNote: '复盘 tok-goal-review');
    await h.addGoal(title: '普通目标四', improveNote: '改进 tok-goal-improve');

    final Map<String, String> tokens = <String, String>{
      'title': 'tok-goal-title',
      'note': 'tok-goal-note',
      'keywords': 'tok-goal-keywords',
      'reviewNote': 'tok-goal-review',
      'improveNote': 'tok-goal-improve',
    };
    for (final MapEntry<String, String> entry in tokens.entries) {
      final GlobalSearchResult result = await h.search(entry.value);
      expect(result.goals, hasLength(1), reason: '字段 ${entry.key} 应命中一条目标');
      expect(result.goals.single.matchedField, entry.key);
      expect(result.goals.single.category, GlobalSearchCategory.goal);
      if (entry.key == 'title') {
        expect(result.goals.single.snippet, isEmpty);
        expect(result.goals.single.title, contains(entry.value));
      } else {
        expect(result.goals.single.snippet.toLowerCase(), contains(entry.value));
      }
    }

    // 已完成（带 archivedAt）的目标不进入结果。
    final String archivedId = await h.addGoal(title: '已归档目标 tok-goal-archived');
    await GoalStore(h.repos).updateGoal(archivedId, status: GoalStatus.done);
    final GoalRow archivedRow =
        (await GoalStore(h.repos).findGoal(archivedId))!;
    expect(archivedRow.archivedAt, isNotNull, reason: 'done 目标必须带 archivedAt');
    final GlobalSearchResult archivedHit = await h.search('tok-goal-archived');
    expect(archivedHit.goals, isEmpty);
  });

  test('目标 / 习惯排序保持仓储返回顺序', () async {
    final _Harness h = _Harness.create();
    await h.addGoal(title: '排序 tok-order-goal 甲');
    await h.addGoal(title: '排序 tok-order-goal 乙');
    await h.addGoal(title: '排序 tok-order-goal 丙');
    final List<GoalRow> goalRows = await GoalStore(h.repos).listGoals();

    await h.addHabit(name: '排序 tok-order-habit 甲');
    await h.addHabit(name: '排序 tok-order-habit 乙');
    final List<HabitData> habitRows = await h.repos.habit.listActive();

    final GlobalSearchResult goalHit = await h.search('tok-order-goal');
    expect(
      goalHit.goals.map((GlobalSearchHit hit) => hit.id).toList(),
      goalRows
          .where((GoalRow row) => row.title.contains('tok-order-goal'))
          .map((GoalRow row) => row.id)
          .toList(),
      reason: '目标保持 listGoals() 顺序',
    );

    final GlobalSearchResult habitHit = await h.search('tok-order-habit');
    expect(
      habitHit.habits.map((GlobalSearchHit hit) => hit.id).toList(),
      habitRows.map((HabitData row) => row.id).toList(),
      reason: '习惯保持 listActive() 顺序',
    );
  });

  test('习惯字段（name / description）：name 命中 snippet 置空；description 命中带片段', () async {
    final _Harness h = _Harness.create();
    final String nameId = await h.addHabit(name: '习惯名 tok-habit-name');
    final String descId = await h.addHabit(
      name: '普通习惯',
      description: '描述里有 tok-habit-desc',
    );

    final GlobalSearchResult nameHit = await h.search('tok-habit-name');
    expect(nameHit.habits, hasLength(1));
    expect(nameHit.habits.single.id, nameId);
    expect(nameHit.habits.single.category, GlobalSearchCategory.habit);
    expect(nameHit.habits.single.matchedField, 'name');
    expect(nameHit.habits.single.title, '习惯名 tok-habit-name');
    expect(nameHit.habits.single.snippet, isEmpty);

    final GlobalSearchResult descHit = await h.search('tok-habit-desc');
    expect(descHit.habits, hasLength(1));
    expect(descHit.habits.single.id, descId);
    expect(descHit.habits.single.matchedField, 'description');
    expect(descHit.habits.single.snippet, contains('tok-habit-desc'));
  });

  test('每类上限 50：51 条命中只保留前 50，50 条全保留（九类全覆盖）', () {
    // --- 51 条命中：每组只保留前 50 -----------------------------------------
    final GlobalSearchResult capped = _runAll(count: 51);
    expect(capped.logs, hasLength(50));
    expect(capped.planItems, hasLength(50));
    expect(capped.todos, hasLength(50));
    expect(capped.goals, hasLength(50));
    expect(capped.projects, hasLength(50));
    expect(capped.learning, hasLength(50));
    expect(capped.habits, hasLength(50));
    expect(capped.recurringTasks, hasLength(50));
    expect(capped.contactEvents, hasLength(50));

    // 日志：日期倒序，丢弃最旧的第 51 条（today-50）。
    expect(capped.logs.first.date, _today);
    expect(capped.logs.last.date, shiftIsoDate(_today, -49));
    expect(
      capped.logs.any(
        (GlobalSearchHit hit) => hit.date == shiftIsoDate(_today, -50),
      ),
      isFalse,
    );
    // 计划条目：createdAt 倒序，丢弃 createdAt 最小的 plan-0。
    expect(capped.planItems.first.id, 'plan-50');
    expect(
      capped.planItems.any((GlobalSearchHit hit) => hit.id == 'plan-0'),
      isFalse,
    );
    // 其余七类保持仓储顺序：保留前 50 条（0..49），丢弃第 51 条（50）。
    for (final (String label, List<GlobalSearchHit> hits, String prefix)
        in <(String, List<GlobalSearchHit>, String)>[
      ('待办池', capped.todos, 'todo'),
      ('目标', capped.goals, 'goal'),
      ('项目', capped.projects, 'project'),
      ('学习资料', capped.learning, 'mat'),
      ('习惯', capped.habits, 'habit'),
      ('循环任务', capped.recurringTasks, 'recurring'),
      ('联系人纪念日', capped.contactEvents, 'contact'),
    ]) {
      expect(hits.first.id, '$prefix-0', reason: '$label 保留第 1 条');
      expect(hits.last.id, '$prefix-49', reason: '$label 保留第 50 条');
      expect(
        hits.any((GlobalSearchHit hit) => hit.id == '$prefix-50'),
        isFalse,
        reason: '$label 第 51 条必须被截断',
      );
    }

    // --- 50 条命中：全部保留 -----------------------------------------------
    final GlobalSearchResult full = _runAll(count: 50);
    expect(full.logs, hasLength(50));
    expect(full.planItems, hasLength(50));
    expect(full.todos, hasLength(50));
    expect(full.goals, hasLength(50));
    expect(full.projects, hasLength(50));
    expect(full.learning, hasLength(50));
    expect(full.habits, hasLength(50));
    expect(full.recurringTasks, hasLength(50));
    expect(full.contactEvents, hasLength(50));
    expect(full.total, 450);
    expect(full.planItems.first.id, 'plan-49');
    expect(
      full.planItems.any((GlobalSearchHit hit) => hit.id == 'plan-0'),
      isTrue,
    );
    expect(full.todos.last.id, 'todo-49');
    expect(full.goals.last.id, 'goal-49');
    expect(full.habits.last.id, 'habit-49');
    expect(full.recurringTasks.last.id, 'recurring-49');
    expect(full.contactEvents.last.id, 'contact-49');
  });

  test('结果模型聚合：empty / isEmpty / total / allInOrder / groupOf 覆盖九组', () {
    expect(GlobalSearchResult.empty.isEmpty, isTrue);
    expect(GlobalSearchResult.empty.isNotEmpty, isFalse);
    expect(GlobalSearchResult.empty.total, 0);
    expect(GlobalSearchResult.empty.allInOrder, isEmpty);

    final GlobalSearchResult result = _runAll(count: 1);
    expect(result.isEmpty, isFalse);
    expect(result.total, 9);
    expect(
      result.allInOrder.map((GlobalSearchHit hit) => hit.category).toList(),
      GlobalSearchCategory.values,
      reason: 'allInOrder 按九组固定顺序拼接',
    );
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      expect(result.groupOf(category), hasLength(1));
      expect(result.groupOf(category).single.category, category);
    }
  });

  test('splitHighlightSegments：大小写不敏感、全部出现处、空查询 / 无命中 / 空文本', () {
    final List<SearchHighlightSegment> multi =
        splitHighlightSegments('Learn FLUTTER flutter', 'flutter');
    expect(
      multi.map((SearchHighlightSegment s) => s.text).toList(),
      <String>['Learn ', 'FLUTTER', ' ', 'flutter'],
    );
    expect(
      multi.map((SearchHighlightSegment s) => s.isMatch).toList(),
      <bool>[false, true, false, true],
    );

    // 首尾空白归一化 + 大小写不敏感得多处。
    final List<SearchHighlightSegment> trimmed =
        splitHighlightSegments('abc XYZ abc', '  AbC ');
    expect(
      trimmed.map((SearchHighlightSegment s) => s.text).toList(),
      <String>['abc', ' XYZ ', 'abc'],
    );
    expect(
      trimmed.map((SearchHighlightSegment s) => s.isMatch).toList(),
      <bool>[true, false, true],
    );

    // 重叠出现按非重叠从左到右切分。
    final List<SearchHighlightSegment> overlap =
        splitHighlightSegments('aaa', 'aa');
    expect(
      overlap.map((SearchHighlightSegment s) => s.text).toList(),
      <String>['aa', 'a'],
    );
    expect(
      overlap.map((SearchHighlightSegment s) => s.isMatch).toList(),
      <bool>[true, false],
    );

    // 空查询 / 无命中：整段非命中。
    for (final String query in <String>['', '   ', 'zzz']) {
      final List<SearchHighlightSegment> single =
          splitHighlightSegments('abc', query);
      expect(single, hasLength(1));
      expect(single.single.text, 'abc');
      expect(single.single.isMatch, isFalse);
    }

    // 空文本：空列表。
    expect(splitHighlightSegments('', 'abc'), isEmpty);
  });

  test('searchGlobal 真库取数：八类命中汇总，归档目标 / 归档资料不进入结果', () async {
    final _Harness h = _Harness.create();

    // 日志
    final DayLogData log = await h.repos.dayLog.ensureByDate('2026-11-05');
    await h.repos.dayLog.saveReview(
      log.id,
      const ReviewDraft(good: 'v2-token 日志'),
    );
    // 计划条目
    await h.repos.planItem.create(
      date: '2026-11-03',
      title: 'v2-token 计划',
    );
    // 待办池
    await h.addTodo(title: 'v2-token 待办');
    // 目标（活跃 + 已归档）
    await h.addGoal(title: 'v2-token 目标');
    final String archivedGoalId =
        await h.addGoal(title: 'v2-token 已归档目标');
    await GoalStore(h.repos)
        .updateGoal(archivedGoalId, status: GoalStatus.done);
    // 项目
    await ProjectStore(h.repos)
        .createProject(name: 'v2-token 项目', goal: 'v2-token 项目目标');
    // 学习资料（活跃 + 已归档）
    final String categoryId =
        await h.repos.learning.upsertCategory(name: 'v2 分类');
    await h.repos.learning.upsertMaterial(
      categoryId: categoryId,
      title: 'v2-token 资料',
    );
    final String archivedMatId = await h.repos.learning.upsertMaterial(
      categoryId: categoryId,
      title: 'v2-token 已归档资料',
    );
    await h.repos.learning.archiveMaterial(archivedMatId);
    // 习惯
    await h.addHabit(name: 'v2-token 习惯');
    // 联系人纪念日（B124 新增第 9 组）
    await h.repos.contactEvent.upsertFromContact(
      contactKey: 'ck-v2-token',
      contactName: 'v2-token 联系人',
      eventType: 'birthday',
      month: 3,
      day: 14,
    );

    final GlobalSearchResult result = await h.search('  V2-TOKEN ');
    expect(result.logs, hasLength(1));
    expect(result.planItems, hasLength(1));
    expect(result.todos, hasLength(1));
    expect(result.goals, hasLength(1));
    expect(result.projects, hasLength(1));
    expect(result.learning, hasLength(1));
    expect(result.habits, hasLength(1));
    expect(result.contactEvents, hasLength(1));
    expect(result.total, 8);
    expect(
      result.goals.any((GlobalSearchHit hit) => hit.id == archivedGoalId),
      isFalse,
      reason: '已归档（done）目标不进入结果',
    );
    expect(
      result.learning.any((GlobalSearchHit hit) => hit.id == archivedMatId),
      isFalse,
      reason: '归档资料不进入结果',
    );

    final GlobalSearchResult empty = await h.search('   ');
    expect(empty.isEmpty, isTrue);
  });
}
