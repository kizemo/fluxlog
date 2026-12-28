// apps/desktop/test/b124_global_search_v5_logic_test.dart
//
// B124 全局检索 v5 —— 纯逻辑判别性测试（第 9 组：联系人纪念日）。
//
// 锁住：
//  1. 分组枚举第九成员 `contactEvent` 位于 `recurringTask` 之后；
//  2. `contactName` 命中：大小写不敏感、matchedField='contactName'、snippet 为空、
//     title 为姓名、`date` 承载 `'MM-DD'`、`detail` 承载类型码；
//  3. 不命中：姓名不含查询词 ⇒ 该组为空，且不会串到其它组；
//  4. 空查询 / 空白查询返回空结果；
//  5. 顺序保持 `listAll()` 顺序（不重排），上限 50 条截断；
//  6. 结果模型 isEmpty / total / allInOrder / groupOf 覆盖新组；
//  7. 类型码（`birthday` / `anniversary`）与月日补零格式正确；
//  8. `searchGlobal` 真库取数：能搜到联系人纪念日，墓碑行不出现，顺序按姓名升序。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show
        DayLogData,
        FluxLogDatabase,
        LearningMaterialData,
        PlanItemData,
        openInMemoryFluxLogDatabase;
import 'package:core_domain/core_domain.dart' show ContactEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

/// 造一条联系人纪念日实体（字段名与 `core_domain` 的 `ContactEvent` 一致）。
ContactEvent _event(
  int i, {
  String? contactName,
  String eventType = 'birthday',
  int month = 3,
  int day = 14,
  String? contactKey,
}) {
  return ContactEvent(
    id: 'contact-$i',
    contactKey: contactKey ?? 'ck-$i',
    contactName: contactName ?? '联系人 $i',
    eventType: eventType,
    month: month,
    day: day,
    createdAt: i,
    updatedAt: i,
    originDeviceId: 'dev',
  );
}

GlobalSearchResult _search({
  required String query,
  List<ContactEvent> contactEvents = const <ContactEvent>[],
}) {
  return runGlobalSearch(
    query: query,
    todayIso: _today,
    logs: const <DayLogData>[],
    planItems: const <PlanItemData>[],
    projects: const <ProjectRow>[],
    materials: const <LearningMaterialData>[],
    contactEvents: contactEvents,
  );
}

void main() {
  test('枚举第九成员 contactEvent 位于 recurringTask 之后', () {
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
    expect(GlobalSearchCategory.values, hasLength(9));
  });

  test('姓名命中：大小写不敏感、matchedField=contactName、snippet 空', () {
    final GlobalSearchResult result = _search(
      query: '  TOK-CONTACT ',
      contactEvents: <ContactEvent>[
        _event(0, contactName: 'tok-contact 张三', eventType: 'birthday'),
        _event(1, contactName: '无关联系人'),
      ],
    );
    expect(result.contactEvents, hasLength(1));
    final GlobalSearchHit hit = result.contactEvents.single;
    expect(hit.category, GlobalSearchCategory.contactEvent);
    expect(hit.id, 'contact-0');
    expect(hit.title, 'tok-contact 张三');
    expect(hit.matchedField, 'contactName');
    expect(hit.snippet, '');
    expect(hit.date, '03-14');
    expect(hit.detail, 'birthday');
  });

  test('不命中：姓名不含查询词 ⇒ 该组为空，且不串到其它组', () {
    final GlobalSearchResult result = _search(
      query: 'tok-nomatch',
      contactEvents: <ContactEvent>[
        _event(0, contactName: '张三'),
        _event(1, contactName: '李四'),
      ],
    );
    expect(result.contactEvents, isEmpty);
    expect(result.isEmpty, isTrue);
    expect(result.total, 0);
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      expect(result.groupOf(category), isEmpty);
    }
  });

  test('空查询 / 空白查询无结果', () {
    final List<ContactEvent> rows = <ContactEvent>[
      _event(0, contactName: '任意联系人'),
    ];
    expect(_search(query: '', contactEvents: rows).isEmpty, isTrue);
    expect(_search(query: '   ', contactEvents: rows).isEmpty, isTrue);
    expect(
      _search(query: '   ', contactEvents: rows).contactEvents,
      isEmpty,
    );
  });

  test('顺序保持传入顺序（不重排）；51 条截断为前 50 条', () {
    // 故意传非姓名升序，验证检索层不重排、原样保序（排序由仓储 `listAll()` 负责）。
    final List<ContactEvent> rows = <ContactEvent>[
      _event(0, contactName: 'tok-order 丙'),
      _event(1, contactName: 'tok-order 甲'),
      _event(2, contactName: 'tok-order 乙'),
    ];
    final GlobalSearchResult ordered = _search(
      query: 'tok-order',
      contactEvents: rows,
    );
    expect(
      ordered.contactEvents.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['contact-0', 'contact-1', 'contact-2'],
    );

    final List<ContactEvent> many = List<ContactEvent>.generate(
      51,
      (int i) => _event(i, contactName: 'tok-cap 联系人 $i'),
    );
    final GlobalSearchResult capped = _search(
      query: 'tok-cap',
      contactEvents: many,
    );
    expect(capped.contactEvents, hasLength(kGlobalSearchPerCategoryLimit));
    expect(capped.contactEvents.first.id, 'contact-0');
    expect(capped.contactEvents.last.id, 'contact-49');
    expect(
      capped.contactEvents.any((GlobalSearchHit hit) => hit.id == 'contact-50'),
      isFalse,
      reason: '第 51 条必须被 50 条上限截断',
    );
  });

  test('结果模型聚合：empty / isEmpty / total / allInOrder / groupOf 覆盖新组', () {
    expect(GlobalSearchResult.empty.isEmpty, isTrue);
    expect(GlobalSearchResult.empty.contactEvents, isEmpty);
    expect(GlobalSearchResult.empty.total, 0);
    expect(GlobalSearchResult.empty.allInOrder, isEmpty);

    final GlobalSearchResult result = _search(
      query: 'tok-agg',
      contactEvents: <ContactEvent>[
        _event(0, contactName: 'tok-agg 一'),
        _event(1, contactName: 'tok-agg 二'),
      ],
    );
    expect(result.isEmpty, isFalse);
    expect(result.total, 2);
    expect(
      result.allInOrder.map((GlobalSearchHit hit) => hit.category).toList(),
      <GlobalSearchCategory>[
        GlobalSearchCategory.contactEvent,
        GlobalSearchCategory.contactEvent,
      ],
    );
    expect(
      result.allInOrder.map((GlobalSearchHit hit) => hit.id).toList(),
      <String>['contact-0', 'contact-1'],
    );
    expect(
      result.groupOf(GlobalSearchCategory.contactEvent),
      result.contactEvents,
    );
    expect(result.groupOf(GlobalSearchCategory.contactEvent), hasLength(2));
    // 其它组仍为空：新组的命中不会串到别的组。
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      if (category == GlobalSearchCategory.contactEvent) {
        continue;
      }
      expect(result.groupOf(category), isEmpty);
    }
  });

  test('旧调用点不传 contactEvents 仍工作：新组为空表', () {
    final GlobalSearchResult result = runGlobalSearch(
      query: 'anything',
      todayIso: _today,
      logs: const <DayLogData>[],
      planItems: const <PlanItemData>[],
      projects: const <ProjectRow>[],
      materials: const <LearningMaterialData>[],
    );
    expect(result.isEmpty, isTrue);
    expect(result.contactEvents, isEmpty);
    expect(result.total, 0);
    expect(
      result.groupOf(GlobalSearchCategory.contactEvent),
      isEmpty,
    );
  });

  test('类型码与月日格式：birthday / anniversary，月日补零', () {
    final GlobalSearchResult result = _search(
      query: 'tok-type',
      contactEvents: <ContactEvent>[
        _event(
          0,
          contactName: 'tok-type 生日',
          eventType: 'birthday',
          month: 3,
          day: 4,
        ),
        _event(
          1,
          contactName: 'tok-type 纪念',
          eventType: 'anniversary',
          month: 12,
          day: 31,
        ),
      ],
    );
    expect(result.contactEvents, hasLength(2));
    expect(result.contactEvents[0].detail, 'birthday');
    expect(result.contactEvents[0].date, '03-04');
    expect(result.contactEvents[1].detail, 'anniversary');
    expect(result.contactEvents[1].date, '12-31');
    // 展示串由公共函数给出，界面层与数据层口径一致。
    expect(contactEventMonthDayLabel(3, 4), '03-04');
    expect(contactEventMonthDayLabel(12, 31), '12-31');
  });

  test('searchGlobal 真库取数：联系人纪念日能搜到，墓碑行不出现', () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    addTearDown(db.close);
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b124-logic-test');

    await repos.contactEvent.upsertFromContact(
      contactKey: 'ck-live-1',
      contactName: 'tok-real 存活联系人',
      eventType: 'birthday',
      month: 5,
      day: 20,
    );
    await repos.contactEvent.upsertFromContact(
      contactKey: 'ck-tomb-1',
      contactName: 'tok-real 墓碑联系人',
      eventType: 'anniversary',
      month: 6,
      day: 21,
    );
    final List<ContactEvent> all = await repos.contactEvent.listAll();
    expect(all, hasLength(2));
    final ContactEvent tomb = all.firstWhere(
      (ContactEvent row) => row.contactName.contains('墓碑'),
    );
    await repos.contactEvent.softDelete(tomb.id);

    final GlobalSearchResult result = await searchGlobal(
      repos: repos,
      todayIso: _today,
      query: 'TOK-REAL',
    );
    expect(result.contactEvents, hasLength(1));
    final GlobalSearchHit hit = result.contactEvents.single;
    expect(hit.title, 'tok-real 存活联系人');
    expect(hit.matchedField, 'contactName');
    expect(hit.snippet, '');
    expect(hit.date, '05-20');
    expect(hit.detail, 'birthday');
    expect(hit.id, isNot(tomb.id));

    // 姓名不含查询词：无结果。
    final GlobalSearchResult miss = await searchGlobal(
      repos: repos,
      todayIso: _today,
      query: 'tok-real-no-such',
    );
    expect(miss.contactEvents, isEmpty);
  });
}
