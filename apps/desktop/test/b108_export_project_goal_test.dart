// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B108「导出内容补 Project / Goal」门禁（判据 T1–T5）
// =============================================================================
// 契约：docs/b108-plan.md §2 D1–D9 + §4 S2。
//
// 判别性（红样本）：
//   · 导出忽略 project / goal 类别 ⇒ T1 / T2 / T5 红；
//   · 项目归属日不按 effectiveStartDate ?? effectiveEndDate ⇒ T1 红；
//   · 目标 periodStart 未转本地日历日 / 过滤失效 ⇒ T2 红；
//   · 默认勾选或旧 4 类被改动 ⇒ T3 红；
//   · 对话框少新芯片或默认被勾选 ⇒ T4 红；
//   · 分区顺序不是 日志→计划→习惯→待办→项目→目标 ⇒ T5 红。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/export/export_dialog.dart';
import 'package:fluxlog/src/export/export_markdown.dart';
import 'package:fluxlog/src/export/export_models.dart';
import 'package:fluxlog/src/export/export_service.dart';
import 'package:fluxlog/src/providers.dart';

import 'l10n_harness.dart';

const String _device = 'dev-b108-export';

/// 启用日期（默认起点）。
const String _enableDate = '2026-01-01';

/// 今天（默认终点）。
const String _today = '2026-01-31';

/// 测试用文案表（英文，避免依赖 l10n 作用域）。
ExportLabels _labels() {
  return const ExportLabels(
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
    statusLabels: <String, String>{
      'pending': 'Pending',
      'done': 'Done',
      'cancelled': 'Cancelled',
      'deferred': 'Deferred',
      'open': 'Open',
      'archived': 'Archived',
      'skip': 'Skipped',
      'failed': 'Failed',
      'active': 'Active',
      // 有意不登记 paused / draft：用于验证「缺键原样透出」。
    },
    milestoneUnscheduled: '未排期',
    milestoneOpenParen: '（',
    milestoneCloseParen: '）',
    milestoneSeparator: '；',
  );
}

/// 本地日历日 00:00 对应的毫秒时间戳。
int _localMillis(int year, int month, int day) {
  return DateTime(year, month, day).millisecondsSinceEpoch;
}

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;
  late ProviderContainer container;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: _device);
    container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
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
    String? note,
    String? reviewNote,
    String? improveNote,
    int? selfScore,
  }) async {
    await db.into(db.goal).insert(
      GoalCompanion.insert(
        id: id,
        kind: 'monthly',
        title: title,
        note: Value<String?>(note),
        status: Value<String>(status),
        periodStart: Value<int>(periodStart),
        selfScore: Value<int?>(selfScore),
        reviewNote: Value<String?>(reviewNote),
        improveNote: Value<String?>(improveNote),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 标准数据集：旧 4 类 + 区间内 / 区间外 / 无日期项目 + 区间内 / 外目标。
  Future<void> seedAll() async {
    await db.into(db.dayLog).insert(
      DayLogCompanion.insert(
        id: 'dl-1',
        date: '2026-01-05',
        learning: const Value<String>('learned in january'),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: 'p-1',
        date: '2026-01-06',
        title: 'Plan one',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.habit).insert(
      HabitCompanion.insert(
        id: 'h-1',
        name: 'Reading',
        startDate: '2026-01-01',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.habitCheckin).insert(
      HabitCheckinCompanion.insert(
        id: 'hc-1',
        habitId: 'h-1',
        date: '2026-01-07',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.todo).insert(
      TodoCompanion.insert(
        id: 't-1',
        title: 'Write report',
        dueDate: const Value<String?>('2026-01-20'),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );

    // 项目：区间内（含三种任务摘要）、仅结束日回落、区间外、无日期。
    await insertProject(
      'prj-in',
      name: 'Project Alpha',
      goal: 'Ship export',
    );
    await insertMilestone(
      'm-1',
      'prj-in',
      'Design',
      startDate: '2026-01-10',
      targetDate: '2026-01-15',
    );
    await insertMilestone('m-2', 'prj-in', 'Build', targetDate: '2026-01-20');
    await insertMilestone('m-3', 'prj-in', 'Launch');
    await insertProject(
      'prj-endonly',
      name: 'Project EndOnly',
      goal: 'Fallback to end date',
      endDate: '2026-01-25',
      status: 'paused',
    );
    await insertProject(
      'prj-out',
      name: 'Project Future',
      goal: 'Outside range',
      startDate: '2026-02-10',
    );
    await insertProject('prj-undated', name: 'Project Undated', goal: 'No dates');

    // 目标：区间内 active、区间内 draft（缺键透出）、区间外。
    await insertGoal(
      'goal-in',
      title: 'Goal Alpha',
      periodStart: _localMillis(2026, 1, 15),
      note: 'Grow exports',
      reviewNote: 'blocked by time',
      improveNote: 'block earlier',
      selfScore: 7,
    );
    await insertGoal(
      'goal-draft',
      title: 'Goal Draft',
      status: 'draft',
      periodStart: _localMillis(2026, 1, 18),
    );
    await insertGoal(
      'goal-out',
      title: 'Goal Previous',
      periodStart: _localMillis(2025, 12, 20),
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

  test('T1 · 勾选 project：区间内项目进正文，区间外 / 无日期 / 未勾类别不出现', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{ExportCategory.project},
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(document.sections.length, 1);
    expect(document.sections.single.heading, 'Projects');
    expect(document.sections.single.entries.length, 2);

    final ExportEntry alpha = document.sections.single.entries.firstWhere(
      (ExportEntry e) => e.headline == 'Project Alpha',
    );
    expect(alpha.date, '2026-01-10');
    expect(
      alpha.fields.map((ExportField f) => '${f.label}=${f.value}').toList(),
      <String>[
        'Status=Active',
        'Detail=Ship export',
        'Note=Design（2026-01-10~2026-01-15）；Build（2026-01-20）；Launch（未排期）',
      ],
    );

    final ExportEntry endOnly = document.sections.single.entries.firstWhere(
      (ExportEntry e) => e.headline == 'Project EndOnly',
    );
    expect(endOnly.date, '2026-01-25');
    expect(
      endOnly.fields.map((ExportField f) => '${f.label}=${f.value}').toList(),
      <String>['Status=paused', 'Detail=Fallback to end date'],
    );

    expect(markdown, contains('## Projects'));
    expect(markdown, contains('Project Alpha'));
    expect(markdown, isNot(contains('Project Future')));
    expect(markdown, isNot(contains('Project Undated')));
    expect(markdown, isNot(contains('## Journal')));
    expect(markdown, isNot(contains('learned in january')));
    expect(markdown, isNot(contains('## Goals')));
  });

  test('T2 · 勾选 goal：periodStart 本地日历日落在区间内才导出', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{ExportCategory.goal},
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(document.sections.length, 1);
    expect(document.sections.single.heading, 'Goals');
    expect(document.sections.single.entries.length, 2);

    final ExportEntry alpha = document.sections.single.entries.firstWhere(
      (ExportEntry e) => e.headline == 'Goal Alpha',
    );
    expect(alpha.date, '2026-01-15');
    expect(
      alpha.fields.map((ExportField f) => '${f.label}=${f.value}').toList(),
      <String>[
        'Status=Active',
        'Detail=Grow exports',
        'Result=block earlier',
        'Note=blocked by time',
      ],
    );

    final ExportEntry draft = document.sections.single.entries.firstWhere(
      (ExportEntry e) => e.headline == 'Goal Draft',
    );
    expect(draft.date, '2026-01-18');
    expect(
      draft.fields.map((ExportField f) => '${f.label}=${f.value}').toList(),
      <String>['Status=draft'],
    );

    expect(markdown, contains('## Goals'));
    expect(markdown, contains('Goal Alpha'));
    expect(markdown, isNot(contains('Goal Previous')));
  });

  test('T3 · 默认 4 类：不含项目 / 目标分区，旧 4 类顺序不变', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{
          ExportCategory.journal,
          ExportCategory.plan,
          ExportCategory.habit,
          ExportCategory.todo,
        },
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(
      document.sections.map((ExportSection s) => s.heading).toList(),
      <String>['Journal', 'Plan items', 'Habit check-ins', 'Todos'],
    );
    expect(markdown, isNot(contains('## Projects')));
    expect(markdown, isNot(contains('## Goals')));
    expect(markdown, isNot(contains('Project Alpha')));
    expect(markdown, isNot(contains('Goal Alpha')));
  });

  testWidgets('T4 · 导出对话框含项目 / 目标芯片且默认未选', (WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(home: Scaffold(body: ExportRecordsDialog())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder projectChip = find.byKey(
      const ValueKey<String>('export-dialog-category-project'),
    );
    final Finder goalChip = find.byKey(
      const ValueKey<String>('export-dialog-category-goal'),
    );
    expect(projectChip, findsOneWidget);
    expect(goalChip, findsOneWidget);
    expect(tester.widget<FilterChip>(projectChip).selected, isFalse);
    expect(tester.widget<FilterChip>(goalChip).selected, isFalse);
    // 既有默认勾选不受影响。
    expect(
      tester
          .widget<FilterChip>(
            find.byKey(
              const ValueKey<String>('export-dialog-category-journal'),
            ),
          )
          .selected,
      isTrue,
    );
  });

  test('T5 · Markdown 端到端：六类全选时新分区标题与条目标题都在正文里', () async {
    await seedAll();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{
          ExportCategory.journal,
          ExportCategory.plan,
          ExportCategory.habit,
          ExportCategory.todo,
          ExportCategory.project,
          ExportCategory.goal,
        },
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(
      document.sections.map((ExportSection s) => s.heading).toList(),
      <String>[
        'Journal',
        'Plan items',
        'Habit check-ins',
        'Todos',
        'Projects',
        'Goals',
      ],
    );
    expect(markdown, contains('# Export records as document'));
    expect(markdown, contains('## Projects'));
    expect(markdown, contains('## Goals'));
    expect(markdown, contains('Project Alpha'));
    expect(markdown, contains('Goal Alpha'));
    expect(markdown, contains('Project EndOnly'));
    expect(markdown, contains('Goal Draft'));
  });

  test('闭区间边界：归属日等于起止日都导出，越界一天不导出', () async {
    await insertProject(
      'prj-start-edge',
      name: 'Project OnStart',
      startDate: '2026-01-01',
    );
    await insertProject(
      'prj-end-edge',
      name: 'Project OnEnd',
      startDate: '2026-01-31',
    );
    await insertProject(
      'prj-before',
      name: 'Project Before',
      startDate: '2025-12-31',
    );
    await insertGoal(
      'goal-start-edge',
      title: 'Goal OnStart',
      periodStart: _localMillis(2026, 1, 1),
    );
    await insertGoal(
      'goal-end-edge',
      title: 'Goal OnEnd',
      periodStart: _localMillis(2026, 1, 31),
    );
    await insertGoal(
      'goal-after',
      title: 'Goal After',
      periodStart: _localMillis(2026, 2, 1),
    );

    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{ExportCategory.project, ExportCategory.goal},
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(markdown, contains('Project OnStart'));
    expect(markdown, contains('Project OnEnd'));
    expect(markdown, isNot(contains('Project Before')));
    expect(markdown, contains('Goal OnStart'));
    expect(markdown, contains('Goal OnEnd'));
    expect(markdown, isNot(contains('Goal After')));
  });
}
