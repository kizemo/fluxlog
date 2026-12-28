// apps/desktop/test/b125_global_search_v6_logic_test.dart
//
// B125 全局检索 v6 —— 纯逻辑判别性测试（等长折叠归一化 + 相关度打分与排序）。
//
// 锁住：
//  1. `foldGlobalSearchText`：全角 ASCII（U+FF01..U+FF5E）/ 全角空格（U+3000）
//     → 半角；**长度保持不变**；中文 / ASCII / emoji 原样；
//  2. `normalizeGlobalSearchQuery`：既有口径不变（`'  Tok '` → `'tok'`）+ 全角查询
//     归一化为半角（`'  ＡＢＣ  '` → `'abc'`）；
//  3. 半角查询命中全角内容 / 全角查询命中半角内容（九组共用同一判定）；
//  4. 片段与高亮**不错位**：命中段文本仍是**原文**（全角不会被改成半角）；
//  5. `globalSearchMatchScore` 分档：相等 100 / 前缀 70 / 词边界 50 / 内部 30；
//     主字段（`title` / `name` / `contactName`）各 +20；
//  6. 组内按相关度排序：标题精确命中排在说明字段命中之前；前缀命中排在内部命中之前；
//  7. 稳定排序：同分命中保持传入顺序；
//  8. **先排序后截断**：51 条命中里源序最后一条质量最高 ⇒ 仍在结果内；
//     51 条同分命中 ⇒ 仍是源序前 50 条；
//  9. 日志组同分保持日期倒序；
// 10. 空查询 / 空白查询仍无结果；大小写不敏感仍成立；`matchedField` 仍是字段表里
//     第一个命中的字段。
import 'package:core_db/core_db.dart'
    show DayLogData, LearningMaterialData, PlanItemData;
import 'package:core_domain/core_domain.dart' show Todo;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

/// 造一条待办。
Todo _todo(int i, {String title = '', String detail = ''}) {
  return Todo(
    id: 'todo-$i',
    title: title,
    detail: detail,
    createdAt: i,
    updatedAt: i,
    originDeviceId: 'dev',
  );
}

/// 造一条日志（五段复盘写在 `good` 上）。
DayLogData _log(String date, String good) {
  return DayLogData(
    id: 'log-$date',
    date: date,
    mode: 'full',
    learning: '',
    good: good,
    improve: '',
    controllable: '',
    uncontrollable: '',
    nextAction: '',
    moodNote: '',
    moodFailed: 0,
    createdAt: 0,
    updatedAt: 0,
    originDeviceId: 'dev',
    rev: 1,
  );
}

/// 造一条命中（只用于直接测排序函数）。
GlobalSearchHit _hit(String id) {
  return GlobalSearchHit(
    category: GlobalSearchCategory.todo,
    id: id,
    matchedField: 'title',
    snippet: '',
    title: id,
  );
}

GlobalSearchResult _search({
  required String query,
  List<Todo> todos = const <Todo>[],
  List<DayLogData> logs = const <DayLogData>[],
}) {
  return runGlobalSearch(
    query: query,
    todayIso: _today,
    logs: logs,
    planItems: const <PlanItemData>[],
    projects: const <ProjectRow>[],
    materials: const <LearningMaterialData>[],
    todos: todos,
  );
}

void main() {
  test('foldGlobalSearchText：全角 → 半角 1:1，且长度保持不变', () {
    expect(foldGlobalSearchText('ＡＢＣ'), 'ABC');
    expect(foldGlobalSearchText('ａｂｃ'), 'abc');
    expect(foldGlobalSearchText('！＂＃％'), '!"#%');
    expect(foldGlobalSearchText('～'), '~');
    expect(foldGlobalSearchText('　'), ' ');
    expect(foldGlobalSearchText('a　b'), 'a b');
    // 中文 / 普通 ASCII / emoji 原样。
    expect(foldGlobalSearchText('中文原样'), '中文原样');
    expect(foldGlobalSearchText('todo'), 'todo');
    expect(foldGlobalSearchText('🙂🙂'), '🙂🙂');
    // 长度保持（硬约束）：折叠后的长度必须与原文逐字相同。
    for (final String sample in <String>[
      'ＡＢＣ',
      '　',
      '准备 ＴＯＤＯ 训练',
      '普通 ASCII 123',
      '中文与 emoji 🙂🙂 混合',
      '',
    ]) {
      expect(
        foldGlobalSearchText(sample).length,
        sample.length,
        reason: '折叠必须保持长度：$sample',
      );
    }
  });

  test('normalizeGlobalSearchQuery：既有口径不变 + 全角查询折半角', () {
    expect(normalizeGlobalSearchQuery('  Tok '), 'tok');
    expect(normalizeGlobalSearchQuery('  FlUtTeR  '), 'flutter');
    expect(normalizeGlobalSearchQuery('   '), '');
    expect(normalizeGlobalSearchQuery('  ＡＢＣ  '), 'abc');
    expect(normalizeGlobalSearchQuery('  ＡＢＣ  ').length, 3);
  });

  test('半角查询命中全角内容 / 全角查询命中半角内容', () {
    final GlobalSearchResult half = _search(
      query: 'todo',
      todos: <Todo>[_todo(0, title: 'ＴＯＤＯ 计划')],
    );
    expect(half.todos, hasLength(1));
    expect(half.todos.single.id, 'todo-0');
    expect(half.todos.single.matchedField, 'title');
    expect(half.todos.single.title, 'ＴＯＤＯ 计划');

    final GlobalSearchResult full = _search(
      query: 'ＴＯＤＯ',
      todos: <Todo>[_todo(0, title: 'todo 计划')],
    );
    expect(full.todos, hasLength(1));
    expect(full.todos.single.id, 'todo-0');
    expect(full.todos.single.matchedField, 'title');
    expect(full.todos.single.title, 'todo 计划');
  });

  test('globalSearchValueMatches：半角 / 全角互认（查询词须先归一化）', () {
    expect(globalSearchValueMatches('ＴＯＤＯ', 'todo'), isTrue);
    expect(globalSearchValueMatches('todo', 'todo'), isTrue);
    expect(globalSearchValueMatches('计划 TODO 训练', 'todo'), isTrue);
    expect(globalSearchValueMatches('计划 计划', 'todo'), isFalse);
    // 查询词未归一化（全角）时不做折叠：调用方必须先过 normalizeGlobalSearchQuery。
    expect(globalSearchValueMatches('todo', 'ＴＯＤＯ'), isFalse);
  });

  test('片段 / 高亮不错位：命中段仍是原文（全角不被改成半角）', () {
    const String value = '准备 ＴＯＤＯ 训练';
    // 片段函数：下标在折叠串上算、切的是原文 ⇒ 命中词仍是全角原文。
    expect(snippetAround(value, 'todo'), contains('ＴＯＤＯ'));
    expect(snippetAround(value, 'todo'), isNot(contains('todo ')));

    // 检索结果里的片段（命中 detail 字段）同样保留原文。
    final GlobalSearchResult result = _search(
      query: 'todo',
      todos: <Todo>[_todo(0, title: '普通待办', detail: value)],
    );
    expect(result.todos, hasLength(1));
    expect(result.todos.single.matchedField, 'detail');
    expect(result.todos.single.snippet, contains('ＴＯＤＯ'));

    // 高亮切分：命中段文本 == 原文全角，且各段拼回原文（没有错位）。
    final List<SearchHighlightSegment> segments = splitHighlightSegments(
      value,
      'todo',
    );
    final SearchHighlightSegment matched = segments.firstWhere(
      (SearchHighlightSegment segment) => segment.isMatch,
    );
    expect(matched.text, 'ＴＯＤＯ');
    expect(
      segments.map((SearchHighlightSegment segment) => segment.text).join(),
      value,
      reason: '高亮各段拼起来必须逐字等于原文',
    );
  });

  test('globalSearchMatchScore：相等 100 / 前缀 70 / 词边界 50 / 内部 30，主字段 +20', () {
    expect(
      globalSearchMatchScore(matchedValue: 'todo', needle: 'todo', fieldName: 'detail'),
      100,
    );
    expect(
      globalSearchMatchScore(matchedValue: 'todo 计划', needle: 'todo', fieldName: 'detail'),
      70,
    );
    expect(
      globalSearchMatchScore(matchedValue: '计划 todo', needle: 'todo', fieldName: 'detail'),
      50,
      reason: '命中前一个字符是空白 ⇒ 词边界',
    );
    expect(
      globalSearchMatchScore(matchedValue: '计划todo', needle: 'todo', fieldName: 'detail'),
      30,
      reason: '命中前一个字符不是分隔符 ⇒ 内部命中',
    );
    // 主字段权重 +20（title / name / contactName）。
    expect(
      globalSearchMatchScore(matchedValue: 'todo', needle: 'todo', fieldName: 'title'),
      120,
    );
    expect(
      globalSearchMatchScore(matchedValue: 'todo 计划', needle: 'todo', fieldName: 'name'),
      90,
    );
    expect(
      globalSearchMatchScore(
        matchedValue: 'todo 计划',
        needle: 'todo',
        fieldName: 'contactName',
      ),
      90,
    );
    expect(
      globalSearchMatchScore(matchedValue: '计划todo', needle: 'todo', fieldName: 'title'),
      50,
    );
    // CJK 标点按码点常量算作分隔符（源码里不写中文字面量）。
    expect(
      globalSearchMatchScore(
        matchedValue: '计划\u3001todo',
        needle: 'todo',
        fieldName: 'detail',
      ),
      50,
    );
    expect(
      globalSearchMatchScore(
        matchedValue: '计划\uFF0Ctodo',
        needle: 'todo',
        fieldName: 'detail',
      ),
      50,
    );
    expect(
      globalSearchMatchScore(
        matchedValue: '计划\u3002todo',
        needle: 'todo',
        fieldName: 'detail',
      ),
      50,
    );
  });

  test('组内排序：标题精确命中排在说明字段命中之前；前缀命中排在内部命中之前', () {
    final GlobalSearchResult exact = _search(
      query: 'tok-exact',
      todos: <Todo>[
        _todo(0, title: '普通待办', detail: '说明里有 tok-exact'),
        _todo(1, title: 'tok-exact'),
      ],
    );
    expect(
      exact.todos.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['todo-1', 'todo-0'],
      reason: '标题精确命中（120）必须排在说明字段命中（50）之前',
    );

    final GlobalSearchResult prefix = _search(
      query: 'tok-order',
      todos: <Todo>[
        _todo(0, title: '计划tok-order'),
        _todo(1, title: 'tok-order 计划'),
      ],
    );
    expect(
      prefix.todos.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['todo-1', 'todo-0'],
      reason: '前缀命中（90）必须排在内部命中（50）之前',
    );
  });

  test('稳定排序：同分命中保持传入顺序', () {
    final GlobalSearchResult result = _search(
      query: 'tok-stable',
      todos: <Todo>[
        _todo(0, title: 'tok-stable 甲'),
        _todo(1, title: 'tok-stable 乙'),
        _todo(2, title: 'tok-stable 丙'),
      ],
    );
    expect(
      result.todos.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['todo-0', 'todo-1', 'todo-2'],
    );

    // 排序函数本身：分降序 + 原下标升序（同分保序）。
    final List<GlobalSearchHit> sorted = sortGlobalSearchHits(
      <GlobalSearchHit>[
        _hit('a'),
        _hit('b'),
        _hit('c'),
        _hit('d'),
      ],
      scores: <int>[30, 100, 30, 70],
    );
    expect(
      sorted.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['b', 'd', 'a', 'c'],
    );
  });

  test('先排序后截断：源序最后一条质量最高时仍在结果内；同分时仍是源序前 50 条', () {
    // 51 条命中：源序最后一条（todo-50）标题精确命中，质量最高。
    final List<Todo> many = List<Todo>.generate(
      51,
      (int i) => _todo(i, title: 'tok-cap 条目 $i'),
    );
    many[50] = _todo(50, title: 'tok-cap');
    final GlobalSearchResult result = _search(query: 'tok-cap', todos: many);
    expect(result.todos, hasLength(kGlobalSearchPerCategoryLimit));
    expect(
      result.todos.first.id,
      'todo-50',
      reason: '质量最高的命中必须排到第一位（先排序后截断）',
    );
    expect(
      result.todos.any((GlobalSearchHit hit) => hit.id == 'todo-50'),
      isTrue,
      reason: '质量最高的命中不能被 50 条上限挤掉',
    );
    expect(
      result.todos.any((GlobalSearchHit hit) => hit.id == 'todo-49'),
      isFalse,
      reason: '排序后被挤掉的是源序靠后、同分的那一条',
    );
    expect(result.todos.last.id, 'todo-48');

    // 51 条**同分**命中：仍是源序前 50 条（既有语义不变）。
    final List<Todo> same = List<Todo>.generate(
      51,
      (int i) => _todo(i, title: 'tok-same 条目 $i'),
    );
    final GlobalSearchResult sameResult = _search(query: 'tok-same', todos: same);
    expect(sameResult.todos, hasLength(kGlobalSearchPerCategoryLimit));
    expect(sameResult.todos.first.id, 'todo-0');
    expect(sameResult.todos.last.id, 'todo-49');
    expect(
      sameResult.todos.any((GlobalSearchHit hit) => hit.id == 'todo-50'),
      isFalse,
      reason: '第 51 条必须被 50 条上限截断',
    );
  });

  test('日志组同分保持日期倒序', () {
    final GlobalSearchResult result = _search(
      query: 'tok-log',
      logs: <DayLogData>[
        _log('2026-11-01', 'tok-log 条目'),
        _log('2026-11-09', 'tok-log 条目'),
        _log('2026-11-05', 'tok-log 条目'),
      ],
    );
    expect(
      result.logs.map((GlobalSearchHit hit) => hit.date).toList(),
      <String>['2026-11-09', '2026-11-05', '2026-11-01'],
      reason: '同分时保持日期倒序',
    );
  });

  test('空查询 / 空白查询仍无结果；大小写不敏感；matchedField 仍是第一个命中字段', () {
    final List<Todo> rows = <Todo>[
      _todo(0, title: '标题里有 TOK-Case', detail: '详情也有 tok-case'),
    ];
    expect(_search(query: '', todos: rows).isEmpty, isTrue);
    expect(_search(query: '   ', todos: rows).isEmpty, isTrue);
    expect(_search(query: '\t\n ', todos: rows).isEmpty, isTrue);

    final GlobalSearchResult upper = _search(query: 'TOK-CASE', todos: rows);
    expect(upper.todos, hasLength(1));
    expect(
      upper.todos.single.matchedField,
      'title',
      reason: 'matchedField 仍是字段表里第一个命中的字段',
    );

    final GlobalSearchResult detail = _search(
      query: 'tok-detail',
      todos: <Todo>[_todo(0, title: '普通待办', detail: '详情里有 tok-detail')],
    );
    expect(detail.todos, hasLength(1));
    expect(detail.todos.single.matchedField, 'detail');
  });
}
