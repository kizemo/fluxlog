// apps/desktop/test/b126_global_search_v7_logic_test.dart
//
// B126 全局检索 v7 —— 纯逻辑判别性测试（多词 AND 语义 + 多词片段 / 高亮）。
//
// 锁住：
//  1. `splitGlobalSearchTerms`：按空白分词；连续空白算一个边界；不含空白的输入
//     仍是 1 个词（短语）；纯空白 ⇒ 0 个词；全角 ASCII 先折叠再分词；重复词不去重；
//  2. 多词 AND：每个词都要命中（同字段可、跨字段也可）；缺一个词 ⇒ 不命中；
//  3. 九组（日志 / 计划条目 / 待办池 / 目标 / 项目 / 学习资料 / 习惯 / 循环任务 /
//     联系人纪念日）多词语义一致；
//  4. `matchedField`：命中词最多的字段优先；并列取字段表靠前者；单词与既有一致；
//  5. 打分：各词 base 分取所有字段上的最大值；聚合分区间仍是 30..120；高分在前；
//     同分保序；
//  6. 单词路径不回归：分数口径、命中字段与排序与既有逐字一致；
//  7. 片段：围绕命中字段里按查询词序命中的第一个词展开；命中词仍是**原文**；
//  8. 高亮：每个词的全部出现处都被标出；段文本取**原文**；单词路径与既有逐字一致；
//  9. 空查询 / 纯空白 ⇒ 无结果；大小写不敏感与全角折叠在多词下仍成立；
// 10. 重复词按集合判定：不会让记录永远不命中；真的缺一个词仍然不命中。
import 'package:core_db/core_db.dart'
    show
        DayLogData,
        HabitData,
        LearningMaterialData,
        PlanItemData,
        RecurringTaskData;
import 'package:core_domain/core_domain.dart'
    show ContactEvent, GoalKind, GoalStatus, Todo;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/goal_store.dart' show GoalRow;
import 'package:fluxlog/src/data/project_store.dart' show ProjectRow;

const String _today = '2026-11-09';

/// 造一条待办。
Todo _todo(String id, {String title = '', String detail = ''}) {
  return Todo(
    id: id,
    title: title,
    detail: detail,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
  );
}

/// 造一条日志。
DayLogData _log(String id, {String good = '', String nextAction = ''}) {
  return DayLogData(
    id: id,
    date: _today,
    mode: 'full',
    learning: '',
    good: good,
    improve: '',
    controllable: '',
    uncontrollable: '',
    nextAction: nextAction,
    moodNote: '',
    moodFailed: 0,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
  );
}

/// 造一条计划条目。
PlanItemData _plan(String id, {String title = '', String detail = ''}) {
  return PlanItemData(
    id: id,
    date: _today,
    title: title,
    detail: detail,
    sourceType: 'manual',
    domain: '',
    status: 'open',
    resultNote: '',
    isHabitRef: 0,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
  );
}

/// 造一条目标。
GoalRow _goal(String id, {String title = '', String? note}) {
  return GoalRow(
    id: id,
    kind: GoalKind.weekly,
    title: title,
    status: GoalStatus.active,
    periodStart: 0,
    createdAt: 0,
    updatedAt: 0,
    note: note,
  );
}

/// 造一个项目。
ProjectRow _project(String id, {String name = '', String goal = ''}) {
  return ProjectRow(
    id: id,
    name: name,
    goal: goal,
    startDate: null,
    endDate: null,
    status: 'active',
    milestones: const [],
  );
}

/// 造一条学习资料。
LearningMaterialData _material(
  String id, {
  String title = '',
  String? source,
  String? summary,
}) {
  return LearningMaterialData(
    id: id,
    categoryId: 'cat',
    title: title,
    source: source,
    summary: summary,
    totalMinutes: 0,
    archived: 0,
    sortOrder: 0,
    createdAt: 0,
    updatedAt: 0,
    favorite: 0,
  );
}

/// 造一条习惯。
HabitData _habit(String id, {String name = '', String description = ''}) {
  return HabitData(
    id: id,
    name: name,
    description: description,
    type: 'normal',
    targetUnit: '',
    scheduleType: 'daily',
    weekdays: '',
    checklistJson: '[]',
    domain: '',
    startDate: '2026-10-01',
    archived: 0,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
  );
}

/// 造一条循环任务。
RecurringTaskData _recurring(
  String id, {
  String title = '',
  String note = '',
}) {
  return RecurringTaskData(
    id: id,
    title: title,
    note: note,
    weekdayMask: 127,
    startMinute: 0,
    durationMinutes: 30,
    active: 1,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
    notifyPc: 0,
    notifyMobile: 0,
  );
}

/// 造一个联系人纪念日（只有姓名一个可搜索字段）。
ContactEvent _contact(String id, {String name = ''}) {
  return ContactEvent(
    id: id,
    contactKey: 'ck-$id',
    contactName: name,
    eventType: 'birthday',
    month: 3,
    day: 14,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
  );
}

/// 跑一次检索（九组都可传）。
GlobalSearchResult _search({
  required String query,
  List<DayLogData> logs = const <DayLogData>[],
  List<PlanItemData> planItems = const <PlanItemData>[],
  List<Todo> todos = const <Todo>[],
  List<GoalRow> goals = const <GoalRow>[],
  List<ProjectRow> projects = const <ProjectRow>[],
  List<LearningMaterialData> materials = const <LearningMaterialData>[],
  List<HabitData> habits = const <HabitData>[],
  List<RecurringTaskData> recurringTasks = const <RecurringTaskData>[],
  List<ContactEvent> contactEvents = const <ContactEvent>[],
}) {
  return runGlobalSearch(
    query: query,
    todayIso: _today,
    logs: logs,
    planItems: planItems,
    projects: projects,
    materials: materials,
    todos: todos,
    goals: goals,
    habits: habits,
    recurringTasks: recurringTasks,
    contactEvents: contactEvents,
  );
}

List<String> _ids(List<GlobalSearchHit> hits) =>
    hits.map((GlobalSearchHit hit) => hit.id).toList();

void main() {
  test('splitGlobalSearchTerms：按空白分词；短语保持 1 词；纯空白 0 词；全角先折叠', () {
    expect(splitGlobalSearchTerms('a b'), <String>['a', 'b']);
    expect(splitGlobalSearchTerms('  a   b  '), <String>['a', 'b']);
    expect(splitGlobalSearchTerms('a\tb\nc'), <String>['a', 'b', 'c']);
    expect(
      splitGlobalSearchTerms('db-token'),
      <String>['db-token'],
      reason: '不含空白的输入仍是短语（1 个词）',
    );
    expect(splitGlobalSearchTerms('a.b'), <String>['a.b']);
    expect(
      splitGlobalSearchTerms('\uFF21\u3000\uFF22'),
      <String>['a', 'b'],
      reason: '全角 ASCII 先折叠再分词；全角空格也是分隔符',
    );
    expect(splitGlobalSearchTerms(''), isEmpty);
    expect(splitGlobalSearchTerms('   '), isEmpty);
    expect(splitGlobalSearchTerms('\t\n\r'), isEmpty);
    expect(
      splitGlobalSearchTerms('a a'),
      <String>['a', 'a'],
      reason: '重复词不去重（判定时按集合处理）',
    );
  });

  test('多词 AND：每个词都要命中（同字段 / 跨字段均可）；缺一个词就不命中', () {
    final GlobalSearchResult same = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-same', title: 'alpha beta')],
    );
    expect(same.todos, hasLength(1));
    expect(same.todos.single.matchedField, 'title');

    final GlobalSearchResult cross = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-cross', title: 'alpha', detail: 'beta')],
    );
    expect(cross.todos, hasLength(1), reason: '跨字段 AND：两个词落在不同字段也要命中');
    expect(cross.todos.single.matchedField, 'title');

    final GlobalSearchResult missing = _search(
      query: 'alpha gamma',
      todos: <Todo>[_todo('todo-missing', title: 'alpha beta')],
    );
    expect(missing.todos, isEmpty, reason: '缺一个词 ⇒ 不命中');

    final GlobalSearchResult single = _search(
      query: 'alpha',
      todos: <Todo>[_todo('todo-single', title: 'alpha beta')],
    );
    expect(single.todos, hasLength(1), reason: '单词语义不变');
  });

  test('九组多词语义一致：两个词都在才命中，只命中一个词就不命中', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      logs: <DayLogData>[
        _log('log-hit', good: 'alpha', nextAction: 'beta'),
        _log('log-miss', good: 'alpha'),
      ],
      planItems: <PlanItemData>[
        _plan('plan-hit', title: 'alpha', detail: 'beta'),
        _plan('plan-miss', title: 'alpha'),
      ],
      todos: <Todo>[
        _todo('todo-hit', title: 'alpha', detail: 'beta'),
        _todo('todo-miss', title: 'alpha'),
      ],
      goals: <GoalRow>[
        _goal('goal-hit', title: 'alpha', note: 'beta'),
        _goal('goal-miss', title: 'alpha'),
      ],
      projects: <ProjectRow>[
        _project('project-hit', name: 'alpha', goal: 'beta'),
        _project('project-miss', name: 'alpha'),
      ],
      materials: <LearningMaterialData>[
        _material('mat-hit', title: 'alpha', source: 'beta'),
        _material('mat-miss', title: 'alpha'),
      ],
      habits: <HabitData>[
        _habit('habit-hit', name: 'alpha', description: 'beta'),
        _habit('habit-miss', name: 'alpha'),
      ],
      recurringTasks: <RecurringTaskData>[
        _recurring('rec-hit', title: 'alpha', note: 'beta'),
        _recurring('rec-miss', title: 'alpha'),
      ],
      contactEvents: <ContactEvent>[
        _contact('contact-hit', name: 'alpha beta'),
        _contact('contact-miss', name: 'alpha'),
      ],
    );
    expect(_ids(result.logs), <String>['log-hit']);
    expect(_ids(result.planItems), <String>['plan-hit']);
    expect(_ids(result.todos), <String>['todo-hit']);
    expect(_ids(result.goals), <String>['goal-hit']);
    expect(_ids(result.projects), <String>['project-hit']);
    expect(_ids(result.learning), <String>['mat-hit']);
    expect(_ids(result.habits), <String>['habit-hit']);
    expect(_ids(result.recurringTasks), <String>['rec-hit']);
    expect(_ids(result.contactEvents), <String>['contact-hit']);
  });

  test('matchedField：命中词最多的字段优先；并列取字段表靠前者；单词与既有一致', () {
    final GlobalSearchResult most = _search(
      query: 'alpha beta gamma',
      todos: <Todo>[_todo('todo-1', title: 'alpha', detail: 'beta gamma')],
    );
    expect(
      most.todos.single.matchedField,
      'detail',
      reason: '命中词更多的字段优先',
    );

    final GlobalSearchResult tie = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-2', title: 'alpha', detail: 'beta')],
    );
    expect(
      tie.todos.single.matchedField,
      'title',
      reason: '命中词数并列时取字段表靠前者',
    );

    final GlobalSearchResult onlyDetail = _search(
      query: 'beta',
      todos: <Todo>[_todo('todo-3', title: 'alpha', detail: 'beta')],
    );
    expect(
      onlyDetail.todos.single.matchedField,
      'detail',
      reason: '单词仍是字段表里第一个命中的字段',
    );

    final GlobalSearchResult onlyTitle = _search(
      query: 'alpha',
      todos: <Todo>[_todo('todo-4', title: 'alpha', detail: 'beta')],
    );
    expect(onlyTitle.todos.single.matchedField, 'title');
  });

  test('多词聚合分：各词 base 取所有字段最大值，区间 30..120；高分在前、同分保序', () {
    expect(globalSearchTermBaseScore(matchedValue: 'alpha', term: 'alpha'), 100);
    expect(globalSearchTermBaseScore(matchedValue: 'alpha beta', term: 'alpha'), 70);
    expect(
      globalSearchTermBaseScore(matchedValue: 'x alpha', term: 'alpha'),
      50,
      reason: '词边界命中',
    );
    expect(
      globalSearchTermBaseScore(matchedValue: 'xalpha', term: 'alpha'),
      30,
      reason: '内部命中',
    );
    expect(globalSearchFieldWeight('title'), 20);
    expect(globalSearchFieldWeight('detail'), 0);

    // 源序故意打乱：若聚合分算错（只用命中字段的 base / 漏掉字段权重），
    // 同分保序会把 todo-2 排到 todo-1 之前 ⇒ 顺序断言有牙。
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      todos: <Todo>[
        _todo('todo-4', title: '', detail: 'xalpha xbeta'), // 30
        _todo('todo-2', title: 'alpha beta'), // 80
        _todo('todo-1', title: 'alpha beta', detail: 'alpha'), // 95
        _todo('todo-3', title: '', detail: 'alpha beta'), // 60
        _todo('todo-0', title: 'alpha', detail: 'beta'), // 120
      ],
    );
    expect(
      _ids(result.todos),
      <String>['todo-0', 'todo-1', 'todo-2', 'todo-3', 'todo-4'],
      reason: '聚合分 120 > 95 > 80 > 60 > 30 ⇒ 排序必须逐级递降',
    );
  });

  test('多词聚合分区间仍是 30..120（base 30..100 平均 + 字段权重 0/20）', () {
    const List<int> bases = <int>[30, 50, 70, 100];
    for (final int a in bases) {
      for (final int b in bases) {
        expect(
          (a + b) ~/ 2 + globalSearchFieldWeight('title'),
          inInclusiveRange(30, 120),
        );
        expect(
          (a + b) ~/ 2 + globalSearchFieldWeight('detail'),
          inInclusiveRange(30, 120),
        );
      }
    }
  });

  test('单词路径不回归：分数口径、命中字段与排序与既有逐字一致', () {
    expect(
      globalSearchMatchScore(matchedValue: 'todo', needle: 'todo', fieldName: 'detail'),
      100,
    );
    expect(
      globalSearchMatchScore(matchedValue: 'todo plan', needle: 'todo', fieldName: 'title'),
      90,
    );
    expect(
      globalSearchMatchScore(matchedValue: 'plantodo', needle: 'todo', fieldName: 'title'),
      50,
    );

    final GlobalSearchResult result = _search(
      query: 'tok-exact',
      todos: <Todo>[
        _todo('todo-detail', title: '普通待办', detail: '说明里有 tok-exact'),
        _todo('todo-title', title: 'tok-exact'),
      ],
    );
    expect(
      _ids(result.todos),
      <String>['todo-title', 'todo-detail'],
      reason: '标题精确命中（120）必须排在说明字段命中（50）之前',
    );
    expect(result.todos.first.matchedField, 'title');
    expect(result.todos.last.matchedField, 'detail');
  });

  test('multi-term snippet: covers every hit term (even one far away in the same field); hit terms stay verbatim', () {
    // 'beta' comes first in the detail text and 'alpha' comes last, 100 chars
    // apart => B127 keeps BOTH hit terms in the snippet (two blocks).
    final String long = 'beta ${'x' * 100} alpha';
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-1', title: '普通待办', detail: long)],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.matchedField, 'detail');
    final String snippet = result.todos.single.snippet;
    expect(snippet, contains('alpha'));
    expect(
      snippet,
      contains('beta'),
      reason: 'the term far away in the same field must be visible too',
    );
    expect(snippet, contains('…'), reason: 'the snippet is clipped with an ellipsis');

    // 原文不半角化：命中词是全角时，片段里仍是全角。
    final GlobalSearchResult full = _search(
      query: 'todo 准备',
      todos: <Todo>[_todo('todo-2', title: '普通待办', detail: '准备 ＴＯＤＯ 训练')],
    );
    expect(full.todos, hasLength(1));
    expect(full.todos.single.snippet, contains('ＴＯＤＯ'));
    expect(full.todos.single.snippet, isNot(contains('TODO')));
  });

  test('多词跨字段命中：片段取自命中字段（命中词最多的那个字段）', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta gamma',
      todos: <Todo>[
        _todo('todo-1', title: '标题里有 alpha', detail: '说明里有 beta 和 gamma'),
      ],
    );
    expect(result.todos.single.matchedField, 'detail');
    expect(result.todos.single.snippet, contains('beta'));
    expect(result.todos.single.snippet, contains('gamma'));
  });

  test('多词高亮：每个词的全部出现处都被标出；段文本取原文；单词路径与既有逐字一致', () {
    const String value = 'alpha and beta and alpha';
    final List<SearchHighlightSegment> segments = splitHighlightSegments(
      value,
      'alpha beta',
    );
    expect(
      segments
          .where((SearchHighlightSegment segment) => segment.isMatch)
          .map((SearchHighlightSegment segment) => segment.text)
          .toList(),
      <String>['alpha', 'beta', 'alpha'],
      reason: '每个词的全部出现处都要高亮',
    );
    expect(
      segments.map((SearchHighlightSegment segment) => segment.text).join(),
      value,
      reason: '高亮各段拼起来必须逐字等于原文',
    );

    // 原文：全角命中词仍以全角出现在命中段里。
    const String full = '准备 ＴＯＤＯ 训练';
    final List<SearchHighlightSegment> fullSegments = splitHighlightSegments(
      full,
      'todo 准备',
    );
    final List<String> fullMatches = fullSegments
        .where((SearchHighlightSegment segment) => segment.isMatch)
        .map((SearchHighlightSegment segment) => segment.text)
        .toList();
    expect(fullMatches, contains('准备'));
    expect(fullMatches, contains('ＴＯＤＯ'));
    expect(fullMatches, isNot(contains('TODO')));
    expect(
      fullSegments.map((SearchHighlightSegment segment) => segment.text).join(),
      full,
    );
  });

  test('单词路径的片段与高亮与既有逐字一致', () {
    const String value = '准备 ＴＯＤＯ 训练';
    expect(snippetAround(value, 'todo'), '准备 ＴＯＤＯ 训练');
    final List<SearchHighlightSegment> segments = splitHighlightSegments(
      value,
      'todo',
    );
    expect(segments, hasLength(3));
    expect(segments[0].isMatch, isFalse);
    expect(segments[1].isMatch, isTrue);
    expect(segments[1].text, 'ＴＯＤＯ');
    expect(segments[2].isMatch, isFalse);
    expect(
      segments.map((SearchHighlightSegment segment) => segment.text).join(),
      value,
    );
  });

  test('空查询 / 纯空白查询仍无结果', () {
    final List<Todo> rows = <Todo>[_todo('todo-1', title: 'alpha beta')];
    expect(_search(query: '', todos: rows).isEmpty, isTrue);
    expect(_search(query: '   ', todos: rows).isEmpty, isTrue);
    expect(_search(query: '\t\n ', todos: rows).isEmpty, isTrue);
  });

  test('多词下大小写不敏感与全角折叠仍成立', () {
    final List<Todo> rows = <Todo>[_todo('todo-1', title: 'alpha beta')];
    expect(_search(query: '   alpha   beta   ', todos: rows).todos, hasLength(1));
    expect(
      _search(query: 'ALPHA BETA', todos: rows).todos,
      hasLength(1),
      reason: '多词也大小写不敏感',
    );
    expect(
      _search(query: 'ＡＬＰＨＡ ＢＥＴＡ', todos: rows).todos,
      hasLength(1),
      reason: '全角查询折半角后仍是多词 AND',
    );
  });

  test('重复词按集合判定：不会让记录永远不命中；真的缺一个词仍然不命中', () {
    final GlobalSearchResult result = _search(
      query: 'alpha alpha',
      todos: <Todo>[_todo('todo-1', title: 'alpha')],
    );
    expect(result.todos, hasLength(1));

    final GlobalSearchResult missing = _search(
      query: 'alpha alpha gamma',
      todos: <Todo>[_todo('todo-1', title: 'alpha')],
    );
    expect(missing.todos, isEmpty, reason: '真的缺一个词仍然不命中');
  });
}
