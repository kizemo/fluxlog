// ignore_for_file: public_member_api_docs
// =============================================================================
// apps/desktop/test/b104_recurring_backfill_test.dart
// =============================================================================
// B104 需求 3「循环任务不做历史回填」的**桌面端**门禁。
// 契约：docs/b104-plan.md §4.3（设计裁决）+ §6 判据 A5。
//
// 判据 A5 = 「桌面弹窗新建规则的**默认起始日 = 今天**（断言，不是观感）」。
//
// 夹具口径（很重要，别改）：本文件**刻意不** override `todayProvider`，
// 让「今天」取真实时钟 —— 仓储层的「创建当日」也是真实时钟，两边同源。
// 注入一个过去的假今天会让「夹下界」与夹具互相打架（规则从真实今天起生效，
// 而界面在假今天上物化 ⇒ 断言必红），那是夹具自相矛盾，不是判据要验的东西。
// 面板的「选中日」则**故意**设成 30 天前：它必须**不**成为起始日的默认值
// —— 那正是 B104 之前的旧行为（「默认 = 当前选中日」），是判别性的关键。
//
// 三个用例：
//   1. A5：起始日字段显示今天，且不显示面板选中日；
//   2. A5 落库 + 不回填：保存后规则 `start_date` = 今天，选中日（历史日）
//      零计划行（面板挂载时物化过那一天，也没有被回填）；
//   3. §4.3-4：编辑老规则（`start_date IS NULL`）**不**把下界抬到今天。
// =============================================================================

import 'package:core_data/core_data.dart';
// `RecurringTaskData` / `RecurringTaskCompanion` 是 drift 生成物，只在 core_db 导出。
// core_db 与 core_domain 都导出叫 `Todo` 的名字，本文件只用实体，故把表的那个藏掉。
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show Value;
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/recurring_rail_panel.dart';
import 'package:fluxlog/src/widgets/recurring_task_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

/// 面板「选中日」：今天往前 30 天（相对真实今天算 ⇒ 夹具不会随日历漂移）。
String _daysAgo(int days) {
  return isoDate(DateTime.now().subtract(Duration(days: days)));
}

/// 内存真库 + 真仓储 + 固定「选中日」的夹具。
///
/// `todayProvider` **不**被 override（= 真实今天，与仓储层时钟同源）。
final class _Harness {
  _Harness._(this.container, this.repos, this.db, this.selectedDate);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;

  /// 面板当前选中的那天（故意是过去日）。
  final String selectedDate;

  /// 今天（= 真实今天）。
  String get today => container.read(todayProvider);

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b104-desktop');
    final String past = _daysAgo(30);
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        repositoriesProvider.overrideWithValue(repos),
        // 只钉「选中日」；`todayProvider` 保持真实值。
        selectedDateProvider.overrideWith((ref) => past),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos, db, past);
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
        language: AppLanguage.zh,
      ),
    );
    await _settle(tester);
  }
}

/// 撑高测试面：面板 + 对话框（480 宽）在默认 800×600 下会溢出。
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

/// 面板 + 「打开新建弹窗」按钮。
///
/// 面板必须在场：它一挂上就会物化「选中日」（`recurringMaterializeProvider`），
/// 这正是「计划主页面被回填历史日期」的那条真实路径。
class _PanelAndDialogHost extends StatelessWidget {
  const _PanelAndDialogHost();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RecurringRailPanel(),
        Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showRecurringTaskDialog(context),
            child: const Text('打开添加循环任务'),
          ),
        ),
      ],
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
        child: const Text('编辑老规则'),
      ),
    );
  }
}

/// 起始日字段（`_DateField` 的键是公开的，控件本身是私有的）。
final Finder _startDateField = find.byKey(
  const ValueKey<String>('recurring-dialog-start-date'),
);

void main() {
  testWidgets('A5 · 新建弹窗的默认起始日 = 今天（不是面板选中日）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await harness.mount(tester, const _PanelAndDialogHost());

    await tester.tap(find.text('打开添加循环任务'));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsOneWidget);

    // 判据 A5：起始日字段显示的就是今天。
    expect(
      find.descendant(of: _startDateField, matching: find.text(harness.today)),
      findsOneWidget,
      reason: '判据 A5：新建弹窗的默认起始日必须是今天',
    );
    // 判别性：面板选中日（过去日）**不得**成为默认值 —— 那是 B104 之前的旧行为。
    expect(
      find.descendant(
        of: _startDateField,
        matching: find.text(harness.selectedDate),
      ),
      findsNothing,
      reason: '默认起始日不能是面板当前选中的那天（旧行为，本批要改掉）',
    );

    await _flushTimers(tester);
  });

  testWidgets('A5 落库 · 新建规则从今天起生效，历史日零回填', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();
    await harness.mount(tester, const _PanelAndDialogHost());

    await tester.tap(find.text('打开添加循环任务'));
    await _settle(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('recurring-dialog-title')),
      'B104 晨间复盘',
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('recurring-dialog-save')),
    );
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsNothing);

    // 落库的有效起始日 = 今天（创建当日）。
    final List<RecurringTaskData>? rules =
        await tester.runAsync(() => harness.repos.recurring.listActive());
    expect(rules, hasLength(1));
    expect(rules!.single.startDate, harness.today);
    expect(
      harness.repos.recurring.effectiveStartDateOf(rules.single),
      harness.today,
    );

    // 今天照常排出一条（规则没被「关掉」）。
    final List<PlanItemData>? todayItems =
        await tester.runAsync(() => harness.repos.planItem.listByDate(harness.today));
    expect(todayItems!.map((row) => row.title), contains('B104 晨间复盘'));

    // 面板物化的是「选中日」（历史日）—— 但规则从今天起生效 ⇒ 那里一行都没有。
    final List<PlanItemData>? pastItems =
        await tester.runAsync(
          () => harness.repos.planItem.listByDate(harness.selectedDate),
        );
    expect(pastItems, isEmpty, reason: '历史日不得被回填');
    final List<RecurringOccurrenceView>? pastOccurrences =
        await tester.runAsync(
          () => harness.repos.recurring.listOccurrencesByDate(
            harness.selectedDate,
          ),
        );
    expect(pastOccurrences, isEmpty, reason: '历史日不得被回填（occurrence 同理）');

    await _flushTimers(tester);
  });

  testWidgets('§4.3-4 · 编辑老规则不把下界抬到今天', (WidgetTester tester) async {
    _useTallSurface(tester);
    final _Harness harness = _Harness.create();

    // 造一条 v13 之前建的老规则：`start_date` 为 NULL、`created_at` 是 30 天前。
    final DateTime createdAt = DateTime.now().subtract(const Duration(days: 30));
    await harness.db.into(harness.db.recurringTask).insert(
      RecurringTaskCompanion.insert(
        id: 'legacy-b104',
        title: '老规则',
        weekdayMask: WeekdayMask.all,
        startMinute: 540,
        startDate: const Value<String?>(null),
        createdAt: createdAt.millisecondsSinceEpoch,
        updatedAt: createdAt.millisecondsSinceEpoch,
        originDeviceId: 'b104-desktop',
      ),
    );
    final RecurringTaskData row =
        await (harness.db.select(harness.db.recurringTask)
              ..where((t) => t.id.equals('legacy-b104')))
            .getSingle();
    expect(row.startDate, isNull, reason: '老规则的 start_date 确实是 NULL');

    await harness.mount(tester, _EditDialogHost(row));
    await tester.tap(find.text('编辑老规则'));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsOneWidget);

    // 编辑模式不得把起始日填成今天（老规则要能继续补记它创建日之后的日期）。
    expect(
      find.descendant(of: _startDateField, matching: find.text(harness.today)),
      findsNothing,
      reason: '编辑老规则不得把下界抬到今天',
    );

    // 直接保存（标题 / 时刻 / 时长都已预填）⇒ 起始日仍应是 NULL。
    await tester.tap(find.byKey(const ValueKey<String>('recurring-dialog-save')));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsNothing);

    final RecurringTaskData after =
        await (harness.db.select(harness.db.recurringTask)
              ..where((t) => t.id.equals('legacy-b104')))
            .getSingle();
    expect(after.startDate, isNull);
    expect(
      harness.repos.recurring.effectiveStartDateOf(after),
      isoDate(createdAt),
      reason: '下界仍是老规则自己的创建日，不是今天',
    );

    await _flushTimers(tester);
  });
}
