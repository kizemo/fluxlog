// apps/desktop/test/b120_global_search_logic_test.dart
//
// B120（D3）桌面端全局检索窄版 —— 纯检索逻辑判别性测试。
//
// 锁住：
//  1. 查询归一化：`trim().toLowerCase()`，大小写 / 首尾空白不敏感；空查询无结果；
//  2. 四类字段命中：日志 7 字段 / 计划条目 3 字段 / 项目 2 字段 / 学习资料 3 字段；
//  3. 排序固定：日志与计划条目按日期倒序（计划同日按 createdAt 倒序、id 兜底）；
//     项目保持 listProjects() 顺序、学习资料保持 watchMaterials() 顺序；
//  4. 90 天窗口边界：today-89 含、today-90 不含（含今天共 90 天）；
//  5. 无匹配返回空结果；
//  6. `searchGlobal` 真库取数（含归档资料不进入结果）。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/data/global_search.dart';
import 'package:fluxlog/src/data/project_store.dart';

const String _today = '2026-11-09';

/// 内存真库 + 真仓储。
final class _Harness {
  _Harness._(this.db, this.repos);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos =
        FluxLogRepositories(db, deviceId: 'b120-logic-test');
    addTearDown(db.close);
    return _Harness._(db, repos);
  }

  /// 写入某天日志的复盘五段。
  Future<String> addLogReview(String date, ReviewDraft draft) async {
    final DayLogData row = await repos.dayLog.ensureByDate(date);
    await repos.dayLog.saveReview(row.id, draft);
    return row.id;
  }

  /// 写入某天日志的心态侧（情绪备注 + 下一步可控动作）。
  Future<String> addLogMood(
    String date, {
    String note = '',
    String? nextAction,
  }) async {
    final DayLogData row = await repos.dayLog.ensureByDate(date);
    await repos.dayLog.saveMood(
      row.id,
      MoodSummary(
        scores: const <MoodDimension, int>{},
        failed: false,
        note: note,
      ),
      nextAction: nextAction,
    );
    return row.id;
  }

  /// 写入一条计划条目（可带 detail / resultNote）。
  Future<String> addPlan({
    required String date,
    required String title,
    String detail = '',
    String resultNote = '',
  }) async {
    final String id = await repos.planItem.create(
      date: date,
      title: title,
      detail: detail,
    );
    if (resultNote.isNotEmpty) {
      await repos.planItem.setResultNote(id, resultNote);
    }
    return id;
  }

  /// 写入一个项目（name / goal）。
  Future<String> addProject({required String name, String goal = ''}) {
    return ProjectStore(repos).createProject(name: name, goal: goal);
  }

  /// 写入一份学习资料（title / source / summary），返回资料 id。
  Future<String> addMaterial({
    required String categoryId,
    required String title,
    String source = '',
    String summary = '',
  }) {
    return repos.learning.upsertMaterial(
      categoryId: categoryId,
      title: title,
      source: source,
      summary: summary,
    );
  }

  /// 从库中读回四类数据（与 `searchGlobal` 同一口径）。
  Future<GlobalSearchResult> search(String query) async {
    final String start = globalSearchWindowStart(_today);
    final List<DayLogData> logs =
        await repos.dayLog.listRange(start, _today);
    final List<PlanItemData> plans =
        await repos.planItem.listRange(start, _today);
    final List<ProjectRow> projects = await ProjectStore(repos).listProjects();
    final List<LearningMaterialData> materials =
        await repos.learning.watchMaterials().first;
    return runGlobalSearch(
      query: query,
      todayIso: _today,
      logs: logs,
      planItems: plans,
      projects: projects,
      materials: materials,
    );
  }
}

void main() {
  test('窗口起点：today-89，含今天共 90 天', () {
    expect(kGlobalSearchWindowDays, 90);
    expect(globalSearchWindowStart('2026-11-09'), '2026-08-12');
    expect(globalSearchWindowStart('2026-03-01'), '2025-12-02');
    expect(normalizeGlobalSearchQuery('  FlUtTeR  '), 'flutter');
    expect(normalizeGlobalSearchQuery('   '), '');
  });

  test('空查询 / 纯空白查询不出结果（即便库里有匹配内容）', () async {
    final _Harness h = _Harness.create();
    await h.addLogReview(
      _today,
      const ReviewDraft(learning: '空查询不该命中'),
    );
    await h.addPlan(date: _today, title: '空查询不该命中');
    await h.addProject(name: '空查询不该命中');
    final String categoryId = await h.repos.learning.upsertCategory(name: '分类');
    await h.addMaterial(categoryId: categoryId, title: '空查询不该命中');

    final GlobalSearchResult empty = await h.search('');
    expect(empty.isEmpty, isTrue);
    expect(empty.total, 0);
    expect((await h.search('   \n\t ')).isEmpty, isTrue);
  });

  test('大小写与首尾空白不敏感', () async {
    final _Harness h = _Harness.create();
    await h.addLogReview(
      '2026-11-05',
      const ReviewDraft(learning: 'Learn FLUTTER Basics'),
    );

    final GlobalSearchResult lower = await h.search('  flutter  ');
    expect(lower.logs, hasLength(1));
    expect(lower.logs.single.date, '2026-11-05');
    expect(lower.logs.single.matchedField, 'learning');
    expect(lower.logs.single.snippet.toLowerCase(), contains('flutter'));

    final GlobalSearchResult upper = await h.search('LEARN');
    expect(upper.logs, hasLength(1));
    expect(upper.logs.single.snippet, contains('Learn FLUTTER Basics'));
  });

  test('日志 7 个可检索字段逐一命中且 matchedField 正确', () async {
    final _Harness h = _Harness.create();
    final Map<String, String> tokens = <String, String>{
      'learning': 'tok-learning',
      'good': 'tok-good',
      'improve': 'tok-improve',
      'controllable': 'tok-controllable',
      'uncontrollable': 'tok-uncontrollable',
      'nextAction': 'tok-nextaction',
      'moodNote': 'tok-moodnote',
    };

    await h.addLogReview(
      '2026-11-01',
      const ReviewDraft(
        learning: '这里写了 tok-learning 的内容',
      ),
    );
    await h.addLogReview(
      '2026-11-02',
      const ReviewDraft(good: '这里写了 tok-good 的内容'),
    );
    await h.addLogReview(
      '2026-11-03',
      const ReviewDraft(improve: '这里写了 tok-improve 的内容'),
    );
    await h.addLogReview(
      '2026-11-04',
      const ReviewDraft(controllable: '这里写了 tok-controllable 的内容'),
    );
    await h.addLogReview(
      '2026-11-05',
      const ReviewDraft(uncontrollable: '这里写了 tok-uncontrollable 的内容'),
    );
    await h.addLogMood(
      '2026-11-06',
      nextAction: '这里写了 tok-nextaction 的内容',
    );
    await h.addLogMood(
      '2026-11-07',
      note: '这里写了 tok-moodnote 的内容',
    );

    for (final MapEntry<String, String> entry in tokens.entries) {
      final GlobalSearchResult result = await h.search(entry.value);
      expect(result.logs, hasLength(1), reason: '字段 ${entry.key} 应命中一条日志');
      expect(result.logs.single.matchedField, entry.key);
      expect(
        result.logs.single.snippet.toLowerCase(),
        contains(entry.value),
        reason: '片段应包含命中词（字段 ${entry.key}）',
      );
      expect(result.planItems, isEmpty);
      expect(result.projects, isEmpty);
      expect(result.learning, isEmpty);
    }
  });

  test('计划条目 3 个字段（title / detail / resultNote）逐一命中', () async {
    final _Harness h = _Harness.create();
    await h.addPlan(
      date: '2026-11-01',
      title: '计划标题 tok-plan-title',
    );
    await h.addPlan(
      date: '2026-11-02',
      title: '普通标题',
      detail: '详情里有 tok-plan-detail',
    );
    await h.addPlan(
      date: '2026-11-03',
      title: '另一个标题',
      resultNote: '成果里写了 tok-plan-result',
    );

    final GlobalSearchResult titleHit = await h.search('tok-plan-title');
    expect(titleHit.planItems, hasLength(1));
    expect(titleHit.planItems.single.matchedField, 'title');
    expect(titleHit.planItems.single.title, '计划标题 tok-plan-title');
    expect(
      titleHit.planItems.single.snippet,
      isEmpty,
      reason: '命中标题时主行已展示，不再重复片段',
    );

    final GlobalSearchResult detailHit = await h.search('tok-plan-detail');
    expect(detailHit.planItems, hasLength(1));
    expect(detailHit.planItems.single.matchedField, 'detail');
    expect(detailHit.planItems.single.date, '2026-11-02');
    expect(detailHit.planItems.single.snippet, contains('tok-plan-detail'));

    final GlobalSearchResult resultHit = await h.search('tok-plan-result');
    expect(resultHit.planItems, hasLength(1));
    expect(resultHit.planItems.single.matchedField, 'resultNote');
    expect(resultHit.planItems.single.snippet, contains('tok-plan-result'));
  });

  test('项目 2 个字段（name / goal）与学习资料 3 个字段（title / source / summary）', () async {
    final _Harness h = _Harness.create();
    await h.addProject(name: '项目名 tok-proj-name', goal: '普通目标');
    await h.addProject(name: '另一个项目', goal: '目标里有 tok-proj-goal');

    final String categoryId = await h.repos.learning.upsertCategory(name: '分类');
    await h.addMaterial(
      categoryId: categoryId,
      title: '资料标题 tok-mat-title',
    );
    await h.addMaterial(
      categoryId: categoryId,
      title: '普通资料一',
      source: '出处 tok-mat-source',
    );
    await h.addMaterial(
      categoryId: categoryId,
      title: '普通资料二',
      summary: '简介 tok-mat-summary',
    );

    final GlobalSearchResult pName = await h.search('tok-proj-name');
    expect(pName.projects, hasLength(1));
    expect(pName.projects.single.matchedField, 'name');
    expect(pName.projects.single.snippet, isEmpty);

    final GlobalSearchResult pGoal = await h.search('tok-proj-goal');
    expect(pGoal.projects, hasLength(1));
    expect(pGoal.projects.single.matchedField, 'goal');
    expect(pGoal.projects.single.snippet, contains('tok-proj-goal'));

    final GlobalSearchResult mTitle = await h.search('tok-mat-title');
    expect(mTitle.learning, hasLength(1));
    expect(mTitle.learning.single.matchedField, 'title');
    expect(mTitle.learning.single.snippet, isEmpty);

    final GlobalSearchResult mSource = await h.search('tok-mat-source');
    expect(mSource.learning, hasLength(1));
    expect(mSource.learning.single.matchedField, 'source');
    expect(mSource.learning.single.snippet, contains('tok-mat-source'));

    final GlobalSearchResult mSummary = await h.search('tok-mat-summary');
    expect(mSummary.learning, hasLength(1));
    expect(mSummary.learning.single.matchedField, 'summary');
    expect(mSummary.learning.single.snippet, contains('tok-mat-summary'));
  });

  test('排序：日志与计划日期倒序；项目 / 学习资料保持仓储顺序', () async {
    final _Harness h = _Harness.create();
    await h.addLogReview('2026-11-01', const ReviewDraft(good: 'sort-token'));
    await h.addLogReview('2026-11-09', const ReviewDraft(good: 'sort-token'));
    await h.addLogReview('2026-11-05', const ReviewDraft(good: 'sort-token'));

    await h.addPlan(date: '2026-11-02', title: 'sort-token 早');
    await h.addPlan(date: '2026-11-08', title: 'sort-token 晚');
    await h.addPlan(date: '2026-11-05', title: 'sort-token 中');

    await h.addProject(name: 'sort-token 项目甲');
    await h.addProject(name: 'sort-token 项目乙');
    final List<ProjectRow> projectRows =
        await ProjectStore(h.repos).listProjects();

    final String categoryId = await h.repos.learning.upsertCategory(name: '分类');
    await h.addMaterial(categoryId: categoryId, title: 'sort-token 资料一');
    await h.addMaterial(categoryId: categoryId, title: 'sort-token 资料二');
    final List<LearningMaterialData> materialRows =
        await h.repos.learning.watchMaterials().first;

    final GlobalSearchResult result = await h.search('sort-token');

    expect(
      result.logs.map((GlobalSearchHit hit) => hit.date).toList(),
      <String>['2026-11-09', '2026-11-05', '2026-11-01'],
      reason: '日志按日期倒序（近 → 远）',
    );
    expect(
      result.planItems.map((GlobalSearchHit hit) => hit.date).toList(),
      <String>['2026-11-08', '2026-11-05', '2026-11-02'],
      reason: '计划条目按日期倒序（近 → 远）',
    );
    expect(
      result.projects.map((GlobalSearchHit hit) => hit.id).toList(),
      projectRows.map((ProjectRow row) => row.id).toList(),
      reason: '项目保持 listProjects() 顺序',
    );
    expect(
      result.learning.map((GlobalSearchHit hit) => hit.id).toList(),
      materialRows.map((LearningMaterialData row) => row.id).toList(),
      reason: '学习资料保持 watchMaterials() 顺序',
    );
  });

  test('90 天窗口边界：第 90 天含、第 91 天不含（日志与计划条目同口径）', () async {
    final _Harness h = _Harness.create();
    expect(globalSearchWindowStart(_today), '2026-08-12');

    // 第 90 天（边界内）与第 91 天（边界外）各埋一条日志 + 一条计划。
    await h.addLogReview(
      '2026-08-12',
      const ReviewDraft(good: 'window-token 边界内'),
    );
    await h.addLogReview(
      '2026-08-11',
      const ReviewDraft(good: 'window-token 边界外'),
    );
    await h.addPlan(date: '2026-08-12', title: 'window-token 边界内');
    await h.addPlan(date: '2026-08-11', title: 'window-token 边界外');
    // 今天（窗口另一端）也在内。
    await h.addPlan(date: _today, title: 'window-token 今天');

    final GlobalSearchResult result = await h.search('window-token');

    expect(
      result.logs.map((GlobalSearchHit hit) => hit.date).toList(),
      <String>['2026-08-12'],
      reason: '第 90 天（2026-08-12）命中，第 91 天（2026-08-11）被裁掉',
    );
    expect(
      result.planItems.map((GlobalSearchHit hit) => hit.date).toList(),
      <String>[_today, '2026-08-12'],
      reason: '计划条目同窗口：今天与第 90 天在内、第 91 天在外，日期倒序',
    );
  });

  test('无匹配返回空结果', () async {
    final _Harness h = _Harness.create();
    await h.addLogReview('2026-11-05', const ReviewDraft(good: '有的内容'));
    await h.addPlan(date: '2026-11-05', title: '有的计划');
    await h.addProject(name: '有的项目');
    final String categoryId = await h.repos.learning.upsertCategory(name: '分类');
    await h.addMaterial(categoryId: categoryId, title: '有的资料');

    final GlobalSearchResult result = await h.search('zzz-不存在的词-zzz');
    expect(result.isEmpty, isTrue);
    expect(result.isNotEmpty, isFalse);
    expect(result.total, 0);
    expect(result.allInOrder, isEmpty);
  });

  test('searchGlobal 真库取数：四类命中汇总，归档资料不进入结果', () async {
    final _Harness h = _Harness.create();
    await h.addLogReview(
      '2026-11-05',
      const ReviewDraft(good: 'db-token 日志'),
    );
    await h.addPlan(date: '2026-11-03', title: 'db-token 计划');
    await h.addProject(name: 'db-token 项目');
    final String categoryId = await h.repos.learning.upsertCategory(name: '分类');
    final String liveId = await h.addMaterial(
      categoryId: categoryId,
      title: 'db-token 活跃资料',
    );
    final String archivedId = await h.addMaterial(
      categoryId: categoryId,
      title: 'db-token 已归档资料',
    );
    await h.repos.learning.archiveMaterial(archivedId);

    final GlobalSearchResult result = await searchGlobal(
      repos: h.repos,
      todayIso: _today,
      query: '  DB-TOKEN ',
    );

    expect(result.logs, hasLength(1));
    expect(result.planItems, hasLength(1));
    expect(result.projects, hasLength(1));
    expect(result.learning, hasLength(1));
    expect(result.learning.single.id, liveId);
    expect(
      result.learning.any((GlobalSearchHit hit) => hit.id == archivedId),
      isFalse,
      reason: '归档资料按既有 watchMaterials(includeArchived: false) 口径排除',
    );

    final GlobalSearchResult empty = await searchGlobal(
      repos: h.repos,
      todayIso: _today,
      query: '   ',
    );
    expect(empty.isEmpty, isTrue);
  });
}
