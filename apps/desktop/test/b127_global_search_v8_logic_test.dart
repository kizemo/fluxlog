// apps/desktop/test/b127_global_search_v8_logic_test.dart
//
// B127 global search v8 -- pure logic tests (multi-term in-row visibility).
//
// Locks down:
//  1. Cross-field multi-term hit: primary line + snippet covers every hit term;
//  2. Same-field multi-term: every term is visible in the primary line => empty
//     snippet;
//  3. No invisible term => empty snippet;
//  4. Log group (no primary line): every hit term lands inside the snippet;
//  5. Single-term path stays byte-identical to `snippetAround`;
//  6. Snippet blocks are joined with the ellipsis separator and ordered by query
//     term order;
//  7. Two far-apart terms in one field split the snippet into two blocks;
//  8. Fullwidth hit terms stay fullwidth inside the snippet;
//  9. `matchedField` keeps its own semantics (value domain and rule unchanged);
// 10. Scoring and ordering do not regress;
// 11. Empty / whitespace-only query => no result; case-insensitive matching and
//     fullwidth folding still hold for multi-term queries;
// 12. All nine groups behave the same: visible content covers every hit term;
// 13. The snippet source field is independent from `matchedField`;
// 14. Duplicate terms still hit;
// 15. Single-term snippets equal `snippetAround` in every group;
// 16. An empty primary line still leaves every hit term inside the snippet.
//
// Every non-ASCII fixture is written as a code point escape, so this file stays
// pure ASCII and no CJK literal ever reaches the source.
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

/// Block separator used between snippet blocks: space + U+2026 + space.
const String _separator = ' \u2026 ';

/// The horizontal ellipsis itself (U+2026).
const String _ellipsis = '\u2026';

/// Fullwidth "TODO" (U+FF34 U+FF2F U+FF24 U+FF2F).
const String _fullWidthTodo = '\uFF34\uFF2F\uFF24\uFF2F';

/// Fullwidth "ALPHA" (U+FF21 U+FF2C U+FF30 U+FF28 U+FF21).
const String _fullWidthAlpha = '\uFF21\uFF2C\uFF30\uFF28\uFF21';

/// Fullwidth "BETA" (U+FF22 U+FF25 U+FF34 U+FF21).
const String _fullWidthBeta = '\uFF22\uFF25\uFF34\uFF21';

/// Build a todo row.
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

/// Build a day log row.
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

/// Build a plan item row.
PlanItemData _plan(
  String id, {
  String title = '',
  String detail = '',
  String resultNote = '',
}) {
  return PlanItemData(
    id: id,
    date: _today,
    title: title,
    detail: detail,
    sourceType: 'manual',
    domain: '',
    status: 'open',
    resultNote: resultNote,
    isHabitRef: 0,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
  );
}

/// Build a goal row.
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

/// Build a project row.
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

/// Build a learning material row.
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

/// Build a habit row.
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

/// Build a recurring task row.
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

/// Build a contact event row (only the name is searchable).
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

/// Run one search (all nine groups can be passed in).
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

/// The visible content of one hit row: primary line text plus snippet.
String _visible(GlobalSearchHit hit) => '${hit.title ?? ''}${hit.snippet}';

void main() {
  test('cross-field multi-term hit: primary line plus snippet covers every hit term', () {
    final GlobalSearchResult result = _search(
      query: 'weekly project',
      todos: <Todo>[
        _todo('todo-1', title: 'weekly report', detail: 'project sync meeting'),
      ],
    );
    expect(result.todos, hasLength(1));
    final GlobalSearchHit hit = result.todos.single;
    expect(
      hit.matchedField,
      'title',
      reason: 'both fields match one term each => the earlier field wins',
    );
    expect(
      hit.snippet,
      contains('project'),
      reason: 'the term missing from the primary line must show up in the snippet',
    );
    expect(
      _visible(hit),
      contains('weekly'),
      reason: 'the primary line keeps the term it already shows',
    );
    expect(
      _visible(hit),
      contains('project'),
      reason: 'visible content = primary line + snippet must cover every hit term',
    );
  });

  test('same-field multi-term: every term visible in the primary line => empty snippet', () {
    final GlobalSearchResult result = _search(
      query: 'project weekly',
      todos: <Todo>[
        _todo('todo-1', title: 'project weekly report', detail: ''),
      ],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.matchedField, 'title');
    expect(
      result.todos.single.snippet,
      isEmpty,
      reason: 'nothing is missing from the primary line => no snippet',
    );
    expect(_visible(result.todos.single), contains('project'));
    expect(_visible(result.todos.single), contains('weekly'));
  });

  test('no invisible term => empty snippet (goal group)', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      goals: <GoalRow>[_goal('goal-1', title: 'alpha beta')],
    );
    expect(result.goals, hasLength(1));
    expect(result.goals.single.matchedField, 'title');
    expect(result.goals.single.snippet, isEmpty);
  });

  test('log group has no primary line: every hit term lands inside the snippet', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      logs: <DayLogData>[_log('log-1', good: 'alpha', nextAction: 'beta')],
    );
    expect(result.logs, hasLength(1));
    final GlobalSearchHit hit = result.logs.single;
    expect(hit.title, isNull, reason: 'the log group has no primary line');
    expect(hit.snippet, contains('alpha'));
    expect(hit.snippet, contains('beta'));
    expect(
      _visible(hit),
      contains('alpha'),
      reason: 'visible content = primary line + snippet must cover every hit term',
    );
    expect(_visible(hit), contains('beta'));
  });

  test('single-term path stays byte-identical to snippetAround', () {
    final GlobalSearchResult result = _search(
      query: 'tok-exact',
      todos: <Todo>[
        _todo('todo-1', title: 'ordinary', detail: 'note with tok-exact inside'),
      ],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.matchedField, 'detail');
    expect(
      result.todos.single.snippet,
      snippetAround('note with tok-exact inside', 'tok-exact'),
      reason: 'the single-term snippet must be byte-identical to the old path',
    );

    final GlobalSearchResult logs = _search(
      query: 'alpha',
      logs: <DayLogData>[_log('log-1', good: 'alpha note')],
    );
    expect(logs.logs.single.snippet, snippetAround('alpha note', 'alpha'));
  });

  test('snippet blocks are joined with the ellipsis separator and ordered by query term order', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta gamma',
      planItems: <PlanItemData>[
        _plan('plan-1', title: 'alpha', detail: 'beta', resultNote: 'gamma'),
      ],
    );
    expect(result.planItems, hasLength(1));
    final String snippet = result.planItems.single.snippet;
    expect(snippet, contains(_separator), reason: 'two blocks => one separator');
    final List<String> blocks = snippet.split(_separator);
    expect(blocks, hasLength(2));
    expect(
      blocks[0],
      contains('beta'),
      reason: 'blocks are ordered by query term order (beta before gamma)',
    );
    expect(blocks[1], contains('gamma'));
    expect(
      blocks[0],
      isNot(contains('alpha')),
      reason: 'a visible term is never repeated inside the snippet',
    );
    expect(blocks[1], isNot(contains('alpha')));
  });

  test('two far-apart terms in one field split the snippet into two blocks', () {
    final String long = 'beta ${'x' * 100} alpha';
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-1', title: 'ordinary', detail: long)],
    );
    expect(result.todos, hasLength(1));
    final String snippet = result.todos.single.snippet;
    expect(snippet, contains('alpha'));
    expect(snippet, contains('beta'));
    expect(snippet, contains(_separator), reason: 'far apart terms => two blocks');
    final List<String> blocks = snippet.split(_separator);
    expect(blocks, hasLength(2));
    expect(blocks[0], contains('alpha'), reason: 'query term order decides');
    expect(blocks[1], contains('beta'));
  });

  test('fullwidth hit terms stay fullwidth inside the snippet', () {
    final GlobalSearchResult result = _search(
      query: 'todo draft',
      todos: <Todo>[
        _todo(
          'todo-1',
          title: 'ordinary',
          detail: 'plan $_fullWidthTodo draft',
        ),
      ],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.snippet, contains(_fullWidthTodo));
    expect(
      result.todos.single.snippet,
      isNot(contains('TODO')),
      reason: 'the source text is never halfwidth converted',
    );
  });

  test('matchedField keeps its own semantics: value domain and rule unchanged', () {
    final GlobalSearchResult tie = _search(
      query: 'alpha beta',
      todos: <Todo>[_todo('todo-1', title: 'alpha', detail: 'beta')],
    );
    expect(
      tie.todos.single.matchedField,
      'title',
      reason: 'one term per field => the earlier field wins',
    );

    final GlobalSearchResult most = _search(
      query: 'alpha beta gamma',
      todos: <Todo>[
        _todo('todo-1', title: 'alpha', detail: 'beta gamma'),
      ],
    );
    expect(
      most.todos.single.matchedField,
      'detail',
      reason: 'the field holding the most hit terms wins',
    );

    final GlobalSearchResult single = _search(
      query: 'beta',
      todos: <Todo>[_todo('todo-1', title: 'alpha', detail: 'beta')],
    );
    expect(
      single.todos.single.matchedField,
      'detail',
      reason: 'a single term hits the first matching field in the field table',
    );
  });

  test('scoring and ordering do not regress', () {
    expect(globalSearchTermBaseScore(matchedValue: 'alpha', term: 'alpha'), 100);
    expect(globalSearchTermBaseScore(matchedValue: 'alpha beta', term: 'alpha'), 70);
    expect(globalSearchFieldWeight('title'), 20);
    expect(globalSearchFieldWeight('detail'), 0);
    expect(
      globalSearchMatchScore(
        matchedValue: 'todo',
        needle: 'todo',
        fieldName: 'detail',
      ),
      100,
      reason: 'the single-term score keeps the old formula',
    );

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

    // Source order is deliberately shuffled: a wrong aggregate score would flip
    // the order of the equal-score neighbours.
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
      reason: 'aggregate score 120 > 95 > 80 > 60 > 30 must stay descending',
    );
  });

  test('empty query and whitespace-only query return no result', () {
    final List<Todo> rows = <Todo>[_todo('todo-1', title: 'alpha beta')];
    expect(_search(query: '', todos: rows).isEmpty, isTrue);
    expect(_search(query: '   ', todos: rows).isEmpty, isTrue);
    expect(_search(query: '\t\n ', todos: rows).isEmpty, isTrue);
  });

  test('multi-term keeps case-insensitive matching and fullwidth folding', () {
    final List<Todo> rows = <Todo>[_todo('todo-1', title: 'alpha beta')];
    expect(_search(query: '   alpha   beta   ', todos: rows).todos, hasLength(1));
    expect(
      _search(query: 'ALPHA BETA', todos: rows).todos,
      hasLength(1),
      reason: 'multi-term queries are case-insensitive',
    );
    expect(
      _search(query: '$_fullWidthAlpha $_fullWidthBeta', todos: rows).todos,
      hasLength(1),
      reason: 'fullwidth terms fold to halfwidth before the AND check',
    );
  });

  test('all nine groups behave the same: visible content covers every hit term', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      logs: <DayLogData>[
        _log('log-1', good: 'alpha', nextAction: 'beta'),
      ],
      planItems: <PlanItemData>[
        _plan('plan-1', title: 'alpha', detail: 'beta'),
      ],
      todos: <Todo>[
        _todo('todo-1', title: 'alpha', detail: 'beta'),
      ],
      goals: <GoalRow>[
        _goal('goal-1', title: 'alpha', note: 'beta'),
      ],
      projects: <ProjectRow>[
        _project('project-1', name: 'alpha', goal: 'beta'),
      ],
      materials: <LearningMaterialData>[
        _material('mat-1', title: 'alpha', source: 'beta'),
      ],
      habits: <HabitData>[
        _habit('habit-1', name: 'alpha', description: 'beta'),
      ],
      recurringTasks: <RecurringTaskData>[
        _recurring('rec-1', title: 'alpha', note: 'beta'),
      ],
      contactEvents: <ContactEvent>[
        _contact('contact-1', name: 'alpha beta'),
      ],
    );
    expect(result.logs, hasLength(1));
    expect(result.planItems, hasLength(1));
    expect(result.todos, hasLength(1));
    expect(result.goals, hasLength(1));
    expect(result.projects, hasLength(1));
    expect(result.learning, hasLength(1));
    expect(result.habits, hasLength(1));
    expect(result.recurringTasks, hasLength(1));
    expect(result.contactEvents, hasLength(1));

    for (final GlobalSearchHit hit in result.allInOrder) {
      expect(
        _visible(hit),
        contains('alpha'),
        reason: '${hit.category} must show the first hit term',
      );
      expect(
        _visible(hit),
        contains('beta'),
        reason: '${hit.category} must show the second hit term',
      );
    }

    expect(
      result.contactEvents.single.snippet,
      isEmpty,
      reason: 'the contact event group has one field => the primary line shows every term',
    );
  });

  test('the snippet source field is independent from matchedField', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta gamma',
      todos: <Todo>[
        _todo('todo-1', title: 'alpha beta', detail: 'gamma'),
      ],
    );
    expect(result.todos, hasLength(1));
    expect(
      result.todos.single.matchedField,
      'title',
      reason: 'matchedField keeps the label semantics',
    );
    expect(
      result.todos.single.snippet,
      contains('gamma'),
      reason: 'the snippet comes from the field that owns the missing term',
    );
    expect(
      result.todos.single.snippet,
      isNot(contains('alpha')),
      reason: 'terms already visible in the primary line are not repeated',
    );
  });

  test('duplicate terms still hit and never duplicate the snippet', () {
    final GlobalSearchResult hit = _search(
      query: 'alpha alpha',
      todos: <Todo>[_todo('todo-1', title: 'alpha')],
    );
    expect(hit.todos, hasLength(1));
    expect(hit.todos.single.snippet, isEmpty);

    final GlobalSearchResult missing = _search(
      query: 'alpha alpha gamma',
      todos: <Todo>[_todo('todo-1', title: 'alpha')],
    );
    expect(missing.todos, isEmpty, reason: 'a really missing term still fails');
  });

  test('single-term snippets equal snippetAround in every group', () {
    final GlobalSearchResult result = _search(
      query: 'tok-term',
      logs: <DayLogData>[_log('log-1', good: 'tok-term log')],
      planItems: <PlanItemData>[
        _plan('plan-1', title: 'ordinary', detail: 'tok-term plan'),
      ],
      todos: <Todo>[
        _todo('todo-1', title: 'ordinary', detail: 'tok-term todo'),
      ],
      goals: <GoalRow>[
        _goal('goal-1', title: 'ordinary', note: 'tok-term goal'),
      ],
      projects: <ProjectRow>[
        _project('project-1', name: 'ordinary', goal: 'tok-term project'),
      ],
      materials: <LearningMaterialData>[
        _material('mat-1', title: 'ordinary', summary: 'tok-term material'),
      ],
      habits: <HabitData>[
        _habit('habit-1', name: 'ordinary', description: 'tok-term habit'),
      ],
      recurringTasks: <RecurringTaskData>[
        _recurring('rec-1', title: 'ordinary', note: 'tok-term recurring'),
      ],
      contactEvents: <ContactEvent>[
        _contact('contact-1', name: 'tok-term contact'),
      ],
    );
    expect(result.logs.single.snippet, snippetAround('tok-term log', 'tok-term'));
    expect(
      result.planItems.single.snippet,
      snippetAround('tok-term plan', 'tok-term'),
    );
    expect(result.todos.single.snippet, snippetAround('tok-term todo', 'tok-term'));
    expect(result.goals.single.snippet, snippetAround('tok-term goal', 'tok-term'));
    expect(
      result.projects.single.snippet,
      snippetAround('tok-term project', 'tok-term'),
    );
    expect(
      result.learning.single.snippet,
      snippetAround('tok-term material', 'tok-term'),
    );
    expect(
      result.habits.single.snippet,
      snippetAround('tok-term habit', 'tok-term'),
    );
    expect(
      result.recurringTasks.single.snippet,
      snippetAround('tok-term recurring', 'tok-term'),
    );
    expect(
      result.contactEvents.single.snippet,
      isEmpty,
      reason: 'the contact event primary line already shows the term',
    );
  });

  test('an empty primary line still leaves every hit term inside the snippet', () {
    final GlobalSearchResult result = _search(
      query: 'alpha beta',
      todos: <Todo>[
        _todo('todo-1', title: '', detail: 'alpha and beta'),
      ],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.title, isEmpty);
    expect(result.todos.single.snippet, contains('alpha'));
    expect(result.todos.single.snippet, contains('beta'));
    expect(
      result.todos.single.snippet,
      isNot(contains(_ellipsis)),
      reason: 'adjacent windows merge into one block',
    );
  });
}
