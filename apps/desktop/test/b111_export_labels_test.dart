// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B111「导出状态与任务摘要标点 l10n」门禁（判据 L1–L4）
// =============================================================================
// 契约：B111 派工书 A–F。
//
// 判别性（红样本）：
//   · statusLabels 缺 active / paused / draft ⇒ L1 / L2 红；
//   · _milestonesSummary 硬编码中文 `未排期` 与全角括号 / 分号 ⇒ L2 / L3 红；
//   · 缺键透出语义被削弱（表里没有的码被吞或替换）⇒ L4 红。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/export/export_dialog.dart';
import 'package:fluxlog/src/export/export_markdown.dart';
import 'package:fluxlog/src/export/export_models.dart';
import 'package:fluxlog/src/export/export_service.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';

const String _device = 'dev-b111-export-labels';

/// 启用日期（默认起点）。
const String _enableDate = '2026-01-01';

/// 今天（默认终点）。
const String _today = '2026-01-31';

/// 本地日历日 00:00 对应的毫秒时间戳。
int _localMillis(int year, int month, int day) {
  return DateTime(year, month, day).millisecondsSinceEpoch;
}

/// 自定义文案表（用于验证「缺键原样透出」）。
ExportLabels _customLabels(Map<String, String> statusLabels) {
  return ExportLabels(
    documentTitle: 'Export records as document',
    rangeLabel: 'Date range',
    journalHeading: 'Journal',
    planHeading: 'Plan items',
    habitHeading: 'Habit check-ins',
    todoHeading: 'Todos',
    projectHeading: 'Projects',
    goalHeading: 'Goals',
    fieldLearn: 'Learned',
    fieldGood: 'Good',
    fieldImprove: 'Improve',
    fieldControllable: 'Controllable',
    fieldUncontrollable: 'Uncontrollable',
    fieldNextAction: 'Next step',
    fieldDetail: 'Detail',
    fieldResult: 'Result',
    fieldNote: 'Note',
    fieldStatus: 'Status',
    fieldValue: 'Count',
    statusLabels: statusLabels,
    milestoneUnscheduled: '未排期',
    milestoneOpenParen: '（',
    milestoneCloseParen: '）',
    milestoneSeparator: '；',
  );
}

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: _device);
  });

  tearDown(() async {
    await db.close();
  });

  /// 插一个项目。
  Future<void> insertProject(
    String id, {
    required String name,
    String goal = '',
    String? startDate,
    String? endDate,
    String status = 'active',
  }) async {
    await db.into(db.project).insert(
      ProjectCompanion.insert(
        id: id,
        name: name,
        goal: Value<String>(goal),
        startDate: Value<String?>(startDate),
        endDate: Value<String?>(endDate),
        status: Value<String>(status),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 插一个项目任务。
  Future<void> insertMilestone(
    String id,
    String projectId,
    String title, {
    String? startDate,
    String? targetDate,
  }) async {
    await db.into(db.projectMilestone).insert(
      ProjectMilestoneCompanion.insert(
        id: id,
        projectId: projectId,
        title: title,
        startDate: Value<String?>(startDate),
        targetDate: Value<String?>(targetDate),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 插一条目标。
  Future<void> insertGoal(
    String id, {
    required String title,
    required int periodStart,
    String status = 'active',
  }) async {
    await db.into(db.goal).insert(
      GoalCompanion.insert(
        id: id,
        kind: 'monthly',
        title: title,
        status: Value<String>(status),
        periodStart: Value<int>(periodStart),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 标准数据集：
  ///   · 项目 Alpha（active，含「有起止日」与「未排期」两条任务）
  ///   · 项目 Beta（paused，仅结束日）
  ///   · 目标 Alpha（active）
  ///   · 目标 Draft（draft）
  Future<void> seedAll() async {
    await insertProject('prj-active', name: 'Project Alpha', goal: 'Ship export');
    await insertMilestone(
      'm-1',
      'prj-active',
      'Design',
      startDate: '2026-01-10',
      targetDate: '2026-01-15',
    );
    await insertMilestone('m-2', 'prj-active', 'Launch');
    await insertProject(
      'prj-paused',
      name: 'Project Beta',
      goal: 'Paused work',
      endDate: '2026-01-25',
      status: 'paused',
    );
    await insertGoal(
      'goal-active',
      title: 'Goal Alpha',
      periodStart: _localMillis(2026, 1, 15),
    );
    await insertGoal(
      'goal-draft',
      title: 'Goal Draft',
      status: 'draft',
      periodStart: _localMillis(2026, 1, 18),
    );
  }

  /// 造一个服务（默认起点 = 启用日期）。
  ExportService service() {
    return ExportService(
      repositories: repos,
      defaultStartDate: _enableDate,
      todayDate: _today,
    );
  }

  /// 同时勾选项目 + 目标。
  const ExportOptions projectAndGoal = ExportOptions(
    format: ExportFormat.markdown,
    categories: <ExportCategory>{ExportCategory.project, ExportCategory.goal},
  );

  test('L1 · 真实 labels：zh / en 的 active / paused / draft 与既有 8 键', () {
    final ExportLabels zh = exportLabelsFromLocalizations(
      AppLocalizations.zh,
    );
    final ExportLabels en = exportLabelsFromLocalizations(
      AppLocalizations.en,
    );

    expect(zh.statusLabels['active'], '进行中');
    expect(zh.statusLabels['paused'], '已暂停');
    expect(zh.statusLabels['draft'], '草稿');
    expect(en.statusLabels['active'], 'Active');
    expect(en.statusLabels['paused'], 'Paused');
    expect(en.statusLabels['draft'], 'Draft');

    // 既有 8 键仍在，且取值来自 l10n。
    const Map<String, List<String>> existing = <String, List<String>>{
      'pending': <String>['未开始', 'Not started'],
      'done': <String>['已完成', 'Done'],
      'cancelled': <String>['已取消', 'Cancelled'],
      'deferred': <String>['已推迟', 'Deferred'],
      'open': <String>['待处理', 'Open'],
      'archived': <String>['已归档', 'Archived'],
      'skip': <String>['已跳过', 'Skipped'],
      'failed': <String>['未完成', 'Failed'],
    };
    for (final MapEntry<String, List<String>> entry in existing.entries) {
      expect(zh.statusLabels.containsKey(entry.key), isTrue, reason: entry.key);
      expect(en.statusLabels.containsKey(entry.key), isTrue, reason: entry.key);
      expect(zh.statusLabels[entry.key], entry.value[0], reason: entry.key);
      expect(en.statusLabels[entry.key], entry.value[1], reason: entry.key);
    }

    // 任务摘要标点也来自 l10n。
    expect(zh.milestoneUnscheduled, '未排期');
    expect(zh.milestoneOpenParen, '（');
    expect(zh.milestoneCloseParen, '）');
    expect(zh.milestoneSeparator, '；');
    expect(en.milestoneUnscheduled, 'Unscheduled');
    expect(en.milestoneOpenParen, '(');
    expect(en.milestoneCloseParen, ')');
    expect(en.milestoneSeparator, '; ');
  });

  test('L2 · zh 端到端：状态中文、任务摘要含未排期与全角标点，无原码透出', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      projectAndGoal,
      exportLabelsFromLocalizations(AppLocalizations.zh),
    );
    final String markdown = buildExportMarkdown(document);

    // 字段级：label=value（状态取值不出现原码）。
    expect(_fieldLines(document), contains('状态=进行中'));
    expect(_fieldLines(document), contains('状态=已暂停'));
    expect(_fieldLines(document), contains('状态=草稿'));
    expect(_fieldLines(document), isNot(contains('状态=active')));
    expect(_fieldLines(document), isNot(contains('状态=paused')));
    expect(_fieldLines(document), isNot(contains('状态=draft')));
    // 文档级（Markdown 渲染为 `- 状态: x`）。
    expect(markdown, contains('- 状态: 进行中'));
    expect(markdown, contains('- 状态: 已暂停'));
    expect(markdown, contains('- 状态: 草稿'));
    expect(markdown, isNot(contains('- 状态: active')));
    expect(markdown, isNot(contains('- 状态: paused')));
    expect(markdown, isNot(contains('- 状态: draft')));

    expect(markdown, contains('Design（2026-01-10~2026-01-15）；Launch（未排期）'));
    expect(markdown, contains('未排期'));
    expect(markdown, contains('（'));
    expect(markdown, contains('）'));
    expect(markdown, contains('；'));
  });

  test('L3 · en 端到端：状态英文、任务摘要用半角标点，无中文与全角标点', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      projectAndGoal,
      exportLabelsFromLocalizations(AppLocalizations.en),
    );
    final String markdown = buildExportMarkdown(document);

    expect(_fieldLines(document), contains('Status=Active'));
    expect(_fieldLines(document), contains('Status=Paused'));
    expect(_fieldLines(document), contains('Status=Draft'));
    expect(markdown, contains('- Status: Active'));
    expect(markdown, contains('- Status: Paused'));
    expect(markdown, contains('- Status: Draft'));
    expect(markdown, isNot(contains('- Status: active')));
    expect(markdown, isNot(contains('- Status: paused')));
    expect(markdown, isNot(contains('- Status: draft')));
    expect(
      markdown,
      contains('Design(2026-01-10~2026-01-15); Launch(Unscheduled)'),
    );
    expect(markdown, contains('Unscheduled'));
    expect(markdown, contains('('));
    expect(markdown, contains(')'));
    expect(markdown, contains('; '));

    expect(markdown, isNot(contains('（')));
    expect(markdown, isNot(contains('）')));
    expect(markdown, isNot(contains('；')));
    expect(markdown, isNot(contains('未排期')));
  });

  test('L4 · 缺键透出语义仍在：未登记 paused 时项目仍输出原码', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      projectAndGoal,
      _customLabels(<String, String>{
        'active': '进行中',
        'done': '已完成',
        'cancelled': '已取消',
        // 有意不登记 paused / draft：用于验证「缺键原样透出」。
      }),
    );
    final String markdown = buildExportMarkdown(document);

    final ExportEntry beta = document.sections
        .firstWhere((ExportSection s) => s.heading == 'Projects')
        .entries
        .firstWhere((ExportEntry e) => e.headline == 'Project Beta');
    expect(
      beta.fields.map((ExportField f) => '${f.label}=${f.value}').toList(),
      <String>['Status=paused', 'Detail=Paused work'],
    );
    expect(markdown, contains('- Status: paused'));
    expect(markdown, contains('- Status: draft'));
    expect(markdown, contains('- Status: 进行中'));
  });
}

/// 全文档「字段名=取值」扁平列表（便于断言状态取值）。
List<String> _fieldLines(ExportDocument document) {
  return <String>[
    for (final ExportSection section in document.sections)
      for (final ExportEntry entry in section.entries)
        for (final ExportField field in entry.fields)
          '${field.label}=${field.value}',
  ];
}
