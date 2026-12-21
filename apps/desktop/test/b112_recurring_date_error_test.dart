// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B112「循环任务起止日校验错误 l10n」门禁
// =============================================================================
// 契约：B112 派工书 T1–T4。
//
// 判别性（红样本）：
//   · 新建时截止日早于「生效起始日（创建当天）」仍显示英文 / 中文的 l10n 文案
//     （不是仓储中文原文「截止日不能早于起始日」），且不写库、不关面板；
//   · 编辑时截止日早于起始日显示编辑场景 l10n 文案，原行不被改写；
//   · 导出区间显式早于启用日期时不抛异常、不被夹取（回归）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show Value;
import 'package:fluxlog/src/export/export_markdown.dart';
import 'package:fluxlog/src/export/export_models.dart';
import 'package:fluxlog/src/export/export_service.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/recurring_task_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

/// 仓储层原文（需要被映射成 l10n 文案的中文错误）。
const String _repoRawMessage = '截止日不能早于起始日';

/// 内存真库 + 真仓储的夹具。
///
/// 与 b104 同一口径：`todayProvider` **不** override，让界面与仓储层
/// 的「今天」同源（都取真实时钟）。
final class _Harness {
  _Harness._(this.container, this.repos, this.db, this.language);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;
  final AppLanguage language;

  String get today => container.read(todayProvider);

  static _Harness create({AppLanguage language = AppLanguage.zh}) {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b112-desktop',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos, db, language);
  }

  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      // `AppLocalizations.of` 走严格 `L10nScope.of` ⇒ 必须补祖先。
      l10nScope(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(DensityProfile.comfortable),
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
        language: language,
      ),
    );
    await _settle(tester);
  }
}

/// 撑高测试面：对话框（480 宽）在默认 800×600 下会溢出。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来（不用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅，再等一拍落库。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump();
}

/// 面板 + 「打开添加弹窗」按钮。
class _CreateDialogHost extends StatelessWidget {
  const _CreateDialogHost();

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (BuildContext context) => TextButton(
        onPressed: () => showRecurringTaskDialog(context),
        child: const Text('open-create'),
      ),
    );
  }
}

/// 「打开编辑弹窗」按钮（编辑模式：[showRecurringTaskDialog] 带 `existing`）。
class _EditDialogHost extends StatelessWidget {
  const _EditDialogHost(this.row);

  final RecurringTaskData row;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (BuildContext context) => TextButton(
        onPressed: () => showRecurringTaskDialog(context, existing: row),
        child: const Text('open-edit'),
      ),
    );
  }
}

/// 通过 Material 日期选择器把字段 [fieldKey] 改成 [date]。
///
/// 选择器的初始月从 `DatePickerDialog.initialDate` 读出，跨月则翻页到目标月
/// 再点日号；最后点 `OK`（MaterialApp 未配本地化代理 ⇒ 默认英文 OK）。
Future<void> _pickDateField(
  WidgetTester tester, {
  required String fieldKey,
  required DateTime date,
}) async {
  await tester.tap(find.byKey(ValueKey<String>(fieldKey)));
  await _settle(tester);
  expect(
    find.byType(DatePickerDialog),
    findsOneWidget,
    reason: '点日期字段必须弹出日期选择器',
  );

  final DatePickerDialog picker = tester.widget<DatePickerDialog>(
    find.byType(DatePickerDialog),
  );
  final DateTime initial = picker.initialDate ?? DateTime.now();
  DateTime shown = DateTime(initial.year, initial.month);
  final DateTime target = DateTime(date.year, date.month);
  while (shown.isAfter(target)) {
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    shown = DateTime(shown.year, shown.month - 1);
  }
  while (shown.isBefore(target)) {
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    shown = DateTime(shown.year, shown.month + 1);
  }
  await tester.tap(
    find
        .descendant(
          of: find.byType(CalendarDatePicker),
          matching: find.text('${date.day}'),
        )
        .first,
  );
  await tester.pump();
  await tester.tap(find.widgetWithText(TextButton, 'OK'));
  await _settle(tester);
}

/// 测试用文案表（英文，避免依赖 l10n 作用域）。
ExportLabels _exportLabels() {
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
    },
    milestoneUnscheduled: '未排期',
    milestoneOpenParen: '（',
    milestoneCloseParen: '）',
    milestoneSeparator: '；',
  );
}

/// 昨天（相对 `todayProvider` 的「今天」；月初/年初由 `DateTime` 自动归一）。
DateTime _yesterdayOf(String today) {
  final DateTime day = parseIsoDate(today)!;
  return DateTime(day.year, day.month, day.day - 1);
}

/// 新建场景共用流程：起始日与截止日都选「昨天」再保存。
Future<void> _submitCreateWithBothDatesYesterday(
  WidgetTester tester,
  _Harness harness, {
  required String title,
}) async {
  await tester.tap(find.text('open-create'));
  await _settle(tester);
  expect(find.byType(RecurringTaskDialog), findsOneWidget);

  await tester.enterText(
    find.byKey(const ValueKey<String>('recurring-dialog-title')),
    title,
  );
  await tester.pump();

  final DateTime yesterday = _yesterdayOf(harness.today);
  await _pickDateField(
    tester,
    fieldKey: 'recurring-dialog-start-date',
    date: yesterday,
  );
  await _pickDateField(
    tester,
    fieldKey: 'recurring-dialog-end-date',
    date: yesterday,
  );

  await tester.tap(find.byKey(const ValueKey<String>('recurring-dialog-save')));
  await _settle(tester);
}

void main() {
  testWidgets('T1 · 新建（英文态）：截止日早于生效起始日显示英文 l10n 文案', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create(language: AppLanguage.en);
    await harness.mount(tester, const _CreateDialogHost());

    await _submitCreateWithBothDatesYesterday(
      tester,
      harness,
      title: 'B112 en rule',
    );

    final String expected =
        AppLocalizations.en.dialogRecurringEndBeforeEffectiveStart;
    expect(find.text(expected), findsOneWidget);
    expect(
      find.textContaining(_repoRawMessage),
      findsNothing,
      reason: '不得把仓储中文原文透给英文界面',
    );
    expect(
      find.byType(RecurringTaskDialog),
      findsOneWidget,
      reason: '校验失败不得关闭面板',
    );
    final List<RecurringTaskData>? rules = await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    );
    expect(rules, isEmpty, reason: '校验失败不得写库');

    await _flushTimers(tester);
  });

  testWidgets('T2 · 新建（中文态）：截止日早于生效起始日显示中文 l10n 文案', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create(language: AppLanguage.zh);
    await harness.mount(tester, const _CreateDialogHost());

    await _submitCreateWithBothDatesYesterday(
      tester,
      harness,
      title: 'B112 zh rule',
    );

    final String expected =
        AppLocalizations.zh.dialogRecurringEndBeforeEffectiveStart;
    expect(find.text(expected), findsOneWidget);
    expect(
      find.textContaining(_repoRawMessage),
      findsNothing,
      reason: '新建场景走「生效起始日」文案，不是仓储原文',
    );
    expect(
      find.byType(RecurringTaskDialog),
      findsOneWidget,
      reason: '校验失败不得关闭面板',
    );
    final List<RecurringTaskData>? rules = await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    );
    expect(rules, isEmpty, reason: '校验失败不得写库');

    await _flushTimers(tester);
  });

  testWidgets('T3 · 编辑：截止日早于起始日显示编辑场景 l10n 文案且不改写原行', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create(language: AppLanguage.zh);

    // 直接插一条 start_date > end_date 的既有规则（表无日期顺序 CHECK）。
    await tester.runAsync(() async {
      await harness.db.into(harness.db.recurringTask).insert(
        RecurringTaskCompanion.insert(
          id: 'b112-edit',
          title: 'B112 编辑规则',
          weekdayMask: WeekdayMask.all,
          startMinute: 540,
          startDate: const Value<String?>('2026-05-10'),
          endDate: const Value<String?>('2026-05-01'),
          createdAt: 0,
          updatedAt: 0,
          originDeviceId: 'b112-desktop',
        ),
      );
    });
    final RecurringTaskData row = (await tester.runAsync(
      () => (harness.db.select(harness.db.recurringTask)
            ..where((t) => t.id.equals('b112-edit')))
          .getSingle(),
    ))!;

    await harness.mount(tester, _EditDialogHost(row));
    await tester.tap(find.text('open-edit'));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('recurring-dialog-save')));
    await _settle(tester);

    final String expected = AppLocalizations.zh.dialogRecurringEndBeforeStart;
    expect(find.text(expected), findsOneWidget);
    expect(
      find.textContaining(_repoRawMessage),
      findsNothing,
      reason: '编辑场景不得显示仓储中文原文',
    );
    expect(
      find.byType(RecurringTaskDialog),
      findsOneWidget,
      reason: '校验失败不得关闭面板',
    );

    final RecurringTaskData after = (await tester.runAsync(
      () => (harness.db.select(harness.db.recurringTask)
            ..where((t) => t.id.equals('b112-edit')))
          .getSingle(),
    ))!;
    expect(after.startDate, '2026-05-10');
    expect(after.endDate, '2026-05-01');
    expect(after.title, 'B112 编辑规则');
    expect(after.updatedAt, 0, reason: '校验失败不得写库（updated_at 未变）');

    await _flushTimers(tester);
  });

  test('T4 · 导出回归：显式早于启用日期的区间不被夹取也不抛异常', () async {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b112-export',
    );
    addTearDown(db.close);

    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: 'b112-plan',
        date: '2026-01-15',
        title: 'B112 Jan plan',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: 'b112-export',
      ),
    );

    final ExportService service = ExportService(
      repositories: repos,
      defaultStartDate: '2026-02-01',
      todayDate: '2026-02-28',
    );
    const ExportOptions options = ExportOptions(
      format: ExportFormat.markdown,
      categories: <ExportCategory>{ExportCategory.plan},
      startDate: '2026-01-01',
      endDate: '2026-01-31',
    );

    final ExportDocument document = await service.buildDocument(
      options,
      _exportLabels(),
    );
    expect(document.rangeStart, '2026-01-01');
    expect(document.rangeEnd, '2026-01-31');
    final String markdown = buildExportMarkdown(document);
    expect(markdown, contains('2026-01-01 ~ 2026-01-31'));
    expect(markdown, contains('B112 Jan plan'));
  });
}
