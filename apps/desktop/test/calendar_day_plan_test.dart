// apps/desktop/test/calendar_day_plan_test.dart
//
// B90 需求 3 的列表本体：日历页网格下方的「当日计划」（`CalendarDayPlan`）。
//
// 守五件事：
//   1. **真库种进去的行能显示**：日期、标题、时段（`09:00–09:30` / 只有起点 /
//      未排时段）、来源标签、状态词都从 `plan_item` 原样读出来；
//   2. **换日换内容**：数据源是 `selectedDateProvider`，provider 一改，列表整段
//      换成那天的条目，旧日的一条不剩；
//   3. **空态**：那天没有任何未删除条目时给空态文案，而不是空白；
//   4. **来源标签的分辨力**：`learning:` / `recurring:` 两种结构化前缀优先于
//      `source_type`（后者在库里被冻结成五值，分不出学习加入与循环任务）；
//   5. **中英双态**：英文态下中文文案一处都不残留（阴性对照）。
//
// 断言一律断**字面量**：全文件没有一处 `find.text(t.xxx)`（同义反复）。
// 播种走真仓储（`FluxLogRepositories.planItem`），不打桩 —— 列表的口径就是
// 「库里那天的行」，桩掉仓储等于没测这层。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/calendar_day_plan.dart';

import 'l10n_harness.dart';

/// 主日：本文件绝大多数用例的「选中日」。
const String _dayA = '2026-11-05';

/// 次日：专供「切日期后内容替换」用例。
const String _dayB = '2026-11-06';

/// 内存真库 + 真仓储 + 可切日的 ProviderContainer。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create({String selected = _dayA}) {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'calendar-day-plan-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(selected),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => selected),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先登记关库、后登记销毁容器，
    // 实际顺序是「先 dispose 容器、再 db.close」。反过来会永久挂起。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 改选中日（界面上的写入口也走这一句）。
  void selectDay(String date) {
    container.read(selectedDateProvider.notifier).state = date;
  }
}

/// 等 drift 流把首帧数据吐回来。
///
/// 不能用 `pumpAndSettle`：数据没回来时列表里是无限转圈的
/// `CircularProgressIndicator`，settle 会一直等下去。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  for (int i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅，否则容器销毁会挂住。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

/// 只挂列表本体（页面版式由 `calendar_page_test.dart` 守）。
Future<void> _pumpPlan(
  WidgetTester tester,
  _Harness harness, {
  AppLanguage language = AppLanguage.zh,
}) async {
  await tester.pumpWidget(
    l10nScope(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: CalendarDayPlan(),
            ),
          ),
        ),
      ),
      language: language,
    ),
  );
  await _settle(tester);
}

void main() {
  testWidgets('当天条目原样显示：时段 / 标题 / 来源 / 状态', (tester) async {
    final harness = _Harness.create();

    final String scheduled = await harness.repos.planItem.createScheduled(
      date: _dayA,
      title: '站会',
      plannedStart: 540,
      plannedEnd: 570,
    );
    final String noTime = await harness.repos.planItem.create(
      date: _dayA,
      title: '写周报',
      sourceType: PlanSourceType.todo.code,
    );
    final String? learned = await harness.repos.planItem.createLearningBackfill(
      date: _dayA,
      materialId: 'material-1',
      sectionId: 'section-1',
      title: '第一章',
      plannedStart: 600,
      plannedEnd: 630,
    );
    expect(learned, isNotNull, reason: '新种子行不该撞幂等键');

    await _pumpPlan(tester, harness);

    // 标题跟着选中日走。
    expect(find.text('11 月 5 日的计划'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('calendar-day-plan-empty')),
        findsNothing);

    // 时段：有起终点走区间，只有起点走单值。
    expect(find.text('09:00–09:30'), findsOneWidget);
    expect(find.text('10:00–10:30'), findsOneWidget);
    expect(find.text('未排时段'), findsOneWidget);

    // 标题。
    expect(find.text('站会'), findsOneWidget);
    expect(find.text('写周报'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);

    // 来源：手工 / 待办拉入 / 学习加入。
    expect(find.text('手工'), findsOneWidget);
    expect(find.text('待办拉入'), findsOneWidget);
    expect(find.text('学习加入'), findsOneWidget);

    // 状态：学习回填行直接落成 done；其余两行是 pending，不占字。
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('已取消'), findsNothing);
    expect(find.text('已推迟'), findsNothing);

    // 三行都在，且行 key 用的是库里的 id（不是标题）。
    for (final String id in <String>[scheduled, noTime, learned!]) {
      expect(
        find.byKey(ValueKey<String>('calendar-day-plan-item-$id')),
        findsOneWidget,
        reason: '行 key 必须是真实 plan_item id',
      );
    }

    await _flushTimers(tester);
  });

  testWidgets('换选中日：列表整段换成那天的条目，旧日的一条不剩', (tester) async {
    final harness = _Harness.create();
    await harness.repos.planItem.create(date: _dayA, title: '五号的计划');
    await harness.repos.planItem.create(date: _dayB, title: '六号的计划');

    await _pumpPlan(tester, harness);
    expect(find.text('11 月 5 日的计划'), findsOneWidget);
    expect(find.text('五号的计划'), findsOneWidget);
    expect(find.text('六号的计划'), findsNothing);

    harness.selectDay(_dayB);
    await _settle(tester);

    expect(find.text('11 月 6 日的计划'), findsOneWidget);
    expect(find.text('六号的计划'), findsOneWidget);
    expect(
      find.text('五号的计划'),
      findsNothing,
      reason: '换日之后旧日的条目不能还挂在下面',
    );

    await _flushTimers(tester);
  });

  testWidgets('那天没有计划时给空态文案', (tester) async {
    final harness = _Harness.create();
    // 种在别的日子：证明空态看的是**选中日**，不是「库里一条都没有」。
    await harness.repos.planItem.create(date: _dayB, title: '别日的计划');

    await _pumpPlan(tester, harness);

    expect(find.text('11 月 5 日的计划'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('calendar-day-plan-empty')),
      findsOneWidget,
    );
    expect(find.text('这一天还没有计划'), findsOneWidget);
    expect(find.text('别日的计划'), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('来源标签：结构化前缀优先于 source_type 五值', (tester) async {
    final harness = _Harness.create();

    // `recurring:` 前缀 —— 库里 source_type 仍是 manual，光看它分不出来。
    await harness.repos.planItem.createScheduled(
      date: _dayA,
      title: '循环 · 周检',
      plannedStart: 480,
      plannedEnd: 510,
      originRef: 'recurring:rule-1',
    );
    // 习惯回填行。
    await harness.repos.planItem.createHabitRef(
      date: _dayA,
      habitId: 'habit-1',
      title: '晨跑',
    );
    // 项目 / 增量两值。
    await harness.repos.planItem.create(
      date: _dayA,
      title: '项目任务',
      sourceType: PlanSourceType.project.code,
    );
    await harness.repos.planItem.create(
      date: _dayA,
      title: '增量任务',
      sourceType: PlanSourceType.increment.code,
    );

    await _pumpPlan(tester, harness);

    expect(find.text('循环任务'), findsOneWidget);
    expect(find.text('习惯回填'), findsOneWidget);
    expect(find.text('项目'), findsOneWidget);
    expect(find.text('增量'), findsOneWidget);
    // 阴性对照：前缀已经分辨出来了，不该再落回「手工」。
    expect(find.text('手工'), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('状态词只给收口三态出字，pending 不占字', (tester) async {
    final harness = _Harness.create();

    final String done = await harness.repos.planItem.create(
      date: _dayA,
      title: '已完成的事',
    );
    final String cancelled = await harness.repos.planItem.create(
      date: _dayA,
      title: '取消的事',
    );
    await harness.repos.planItem.setStatus(done, PlanStatus.done);
    await harness.repos.planItem.setStatus(cancelled, PlanStatus.cancelled);

    await _pumpPlan(tester, harness);

    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('已取消'), findsOneWidget);
    expect(find.text('已推迟'), findsNothing);

    // 另起一天，只放一条 pending：三态词一个都不该出现。
    harness.selectDay(_dayB);
    await harness.repos.planItem.create(date: _dayB, title: '还没开始');
    await _settle(tester);

    expect(find.text('还没开始'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);
    expect(find.text('已取消'), findsNothing);
    expect(find.text('已推迟'), findsNothing);

    await _flushTimers(tester);
  });

  testWidgets('en 态：标题 / 时段 / 来源 / 状态全为英文，中文一处不残留',
      (tester) async {
    final harness = _Harness.create();

    await harness.repos.planItem.createScheduled(
      date: _dayA,
      title: 'Standup',
      plannedStart: 540,
      plannedEnd: 570,
    );
    await harness.repos.planItem.create(date: _dayA, title: 'Write report');
    await harness.repos.planItem.createLearningBackfill(
      date: _dayA,
      materialId: 'material-1',
      sectionId: 'section-1',
      title: 'Chapter one',
      plannedStart: 600,
      plannedEnd: 630,
    );

    await _pumpPlan(tester, harness, language: AppLanguage.en);

    expect(find.text('Plan for Nov 5'), findsOneWidget);
    expect(find.text('09:00–09:30'), findsOneWidget);
    expect(find.text('No time set'), findsOneWidget);
    expect(find.text('Manual'), findsNWidgets(2));
    expect(find.text('From study'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    // 阴性对照：中文文案一处都不该在。
    expect(find.text('11 月 5 日的计划'), findsNothing);
    expect(find.text('未排时段'), findsNothing);
    expect(find.text('手工'), findsNothing);
    expect(find.text('学习加入'), findsNothing);
    expect(find.text('已完成'), findsNothing);

    await _flushTimers(tester);
  });
}
