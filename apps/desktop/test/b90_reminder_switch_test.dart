// apps/desktop/test/b90_reminder_switch_test.dart
//
// B90 W1（B6）判别性测试：三个新增「提醒开关 / 起止日期」入口的界面接线。
//
// 锁五件事（规格 `docs/b90-reminders-recurring-dates-dispatch.md` D-2/D-3/D-4）：
//  1. 待办入计划（D-2）：时刻留空 ⇒ 两个勾选框**禁用** + 说明文案出现，出参
//     `plannedStart == null` 且两通道恒为 false（勾了也不带出去）；
//  2. 待办入计划（D-2）：选合法时刻 ⇒ 勾选框可用，勾 PC 通道后出参是
//     `plannedStart = 570`（09:30）+ `notifyPc = true`；
//  3. 循环任务（D-3）：起始日默认 = **添加当日**（B104 需求 3：循环任务不再向
//     计划主页面回填历史日期），截止日默认「不限」（null），
//     勾 PC 通道保存 ⇒ `recurring_task.notify_pc = 1` / `notify_mobile = 0`；
//  4. 循环任务（D-3）：不动勾选框 ⇒ 两通道落库都是 0（行为与 B90 之前一致）；
//  5. 学习计划（D-4）：没选提醒时刻 ⇒ 勾选框禁用 + 分钟下拉禁用；
//     选 07:15 + 勾 PC ⇒ `learning_plan.remind_minute = 435` / `notify_pc = 1`。
//
// B93 起时刻输入改为小时/分下拉（契约：`docs/b93-dispatch-w2-time-reminder.md`
// §3 B1/B2）：原「手填 `HH:mm`」的合法 / 非法两条断言平移到新契约 —— 合法时刻
// 改为在 `TimeField` 的两个下拉里选；非法时刻（`25:99`）物理不存在，改钉下拉的
// 取值域边界（小时 0..23 共 24 项、分钟 0..59 共 60 项）。
//
// 落库侧（`pullToPlan` 的 `planned_start` / reminder 行、`create` 的起止日期语义）
// 由 `packages/core_data` 的 B90 测试覆盖（W1 轮次 2），本文件只锁**界面把用户
// 选择原样交给仓储**这一段，两层不重复。
//
// 判别性样本：
//  * 把 `CheckboxListTile.onChanged` 的 `reminderEnabled ? ... : null` 去掉 ⇒ 用例 1 红；
//  * `_confirm()` 里把 `notifyPc: start != null && _notifyPc` 改回 `_notifyPc` ⇒ 用例 1 红；
//  * 循环对话框 `create(...)` 漏传 `notifyPc` ⇒ 用例 3 红；
//  * 学习对话框 `enabled: _remindMinute != null` 改成 `true` ⇒ 用例 5 红；
//  * `TimeField` 选分钟时漏加 `next`（`hour * 60 + next` → `hour * 60`）⇒ 用例 2/5 红；
//  * 小时下拉生成范围改宽（`h < 24` → `h < 26`）⇒ 取值域边界用例红。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/pages/learning_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/recurring_task_dialog.dart';
import 'package:fluxlog/src/widgets/time_field.dart';
import 'package:fluxlog/src/widgets/timeline/todo_plan_dialog.dart';

/// 固定「今天」：2026-12-05 是周六。
const String _today = '2026-12-05';

/// 学习模块的种子资料（`seedLearningModule` 写入的那条）。
const String _materialId = 'lmat-seed-100words';

final class _Harness {
  _Harness._(this.db, this.repos, this.container);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b90-w1-reminder-switch-test',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        repositoriesProvider.overrideWithValue(repos),
        todayProvider.overrideWithValue(_today),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(db, repos, container);
  }
}

Widget _app(Widget home) => L10nScope(
  localizations: AppLocalizations.forLanguage(AppLanguage.zh),
  child: MaterialApp(
    theme: AppTheme.light(DensityProfile.comfortable),
    home: home,
  ),
);

/// 等真库流回来（禁用 `pumpAndSettle`：drift 的流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 2; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    for (int j = 0; j < 10; j++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }
}

/// 收尾：把还挂着的定时器 / 弹层路由清干净，否则用例结束时报 pending timer。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final Finder target = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

/// B93 起时刻输入改为小时/分下拉（契约：`docs/b93-dispatch-w2-time-reminder.md`
/// §3 B1/B2）：直接驱动下拉的 `onChanged`（与旧用例的 `enterText` 同一层级 ——
/// 都是驱动控件回调；真实点击在弹层/对话框裁剪下判 miss，见 B93-W2 报告），
/// 「小时 × 60 + 分」的合成仍走控件自己的闭包，漏加分钟即红。
Future<void> _pickTime(
  WidgetTester tester, {
  required int hour,
  required int minute,
}) async {
  await _pickTimePart(tester, TimeField.hourKey, hour);
  await _pickTimePart(tester, TimeField.minuteKey, minute);
}

/// 选中 [key] 下拉里的 [value]；下拉此刻必须可用（禁用态调用即用例失败）。
Future<void> _pickTimePart(WidgetTester tester, Key key, int value) async {
  final DropdownButton<int> dropdown = tester.widget<DropdownButton<int>>(
    find.byKey(key),
  );
  expect(dropdown.onChanged, isNotNull, reason: '$key 下拉此刻应为可用');
  dropdown.onChanged!(value);
  await _settle(tester);
}

/// 取勾选框本体以读 `onChanged`（null = 禁用）。
CheckboxListTile _tile(WidgetTester tester, String key) =>
    tester.widget<CheckboxListTile>(find.byKey(ValueKey<String>(key)));

/// 取分钟下拉本体以读 `onChanged`（null = 禁用，B1 第 4 条）。
DropdownButton<int> _minuteDropdown(WidgetTester tester) =>
    tester.widget<DropdownButton<int>>(find.byKey(TimeField.minuteKey));

Finder _byKey(String key) => find.byKey(ValueKey<String>(key));

/// 待办入计划对话框的宿主：按一次按钮弹出对话框，把出参回显成一行文本，
/// 让用例能直接读到「用户选了什么」，不必去猜 Navigator 的返回值。
class _TodoPlanHost extends StatefulWidget {
  const _TodoPlanHost();

  @override
  State<_TodoPlanHost> createState() => _TodoPlanHostState();
}

class _TodoPlanHostState extends State<_TodoPlanHost> {
  TodoPlanResult? result;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ElevatedButton(
            key: const ValueKey<String>('b90-host-open-plan'),
            onPressed: () async {
              final TodoPlanResult? picked = await showTodoPlanDialog(
                context,
                title: 'B90 待办',
                initialDate: _today,
              );
              if (picked == null || !mounted) {
                return;
              }
              setState(() => result = picked);
            },
            child: const Text('open'),
          ),
          Text(
            result == null
                ? '-'
                : '${result!.date}|${result!.plannedStart}|'
                      '${result!.notifyPc}|${result!.notifyMobile}',
            key: const ValueKey<String>('b90-host-plan-result'),
          ),
        ],
      ),
    ),
  );
}

String _planResult(WidgetTester tester) =>
    tester.widget<Text>(_byKey('b90-host-plan-result')).data!;

Future<void> _pumpTodoPlanHost(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: _app(const _TodoPlanHost()),
    ),
  );
  await _settle(tester);
}

/// 循环任务面板的宿主：与桌面右轨一致，走 `showRecurringTaskDialog`。
class _RecurringHost extends StatelessWidget {
  const _RecurringHost();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        key: const ValueKey<String>('b90-host-open-recurring'),
        onPressed: () => showRecurringTaskDialog(context),
        child: const Text('open'),
      ),
    ),
  );
}

Future<void> _pumpRecurringHost(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: _app(const _RecurringHost()),
    ),
  );
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('B90 W1 · 待办入计划（D-2）', () {
    testWidgets('时刻留空 ⇒ 勾选框禁用 + 说明文案，出参不带通道', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await _pumpTodoPlanHost(tester, harness);
      await _tap(tester, 'b90-host-open-plan');

      expect(_byKey('todo-plan-dialog'), findsOneWidget);
      // 没时刻 ⇒ 两个勾选框都禁用，并给出「无法设置提醒」说明。
      expect(_tile(tester, 'todo-plan-notify-pc').onChanged, isNull);
      expect(_tile(tester, 'todo-plan-notify-mobile').onChanged, isNull);
      expect(_byKey('todo-plan-notify-disabled-hint'), findsOneWidget);

      await _tap(tester, 'todo-plan-confirm');
      expect(_byKey('todo-plan-dialog'), findsNothing);
      // 留空 ⇒ 不排时刻、两通道恒关。
      expect(_planResult(tester), '$_today|null|false|false');

      await _flushTimers(tester);
    });

    testWidgets('选 09:30 + 勾 PC ⇒ 出参 plannedStart=570、notifyPc=true', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await _pumpTodoPlanHost(tester, harness);
      await _tap(tester, 'b90-host-open-plan');

      await _pickTime(tester, hour: 9, minute: 30);
      // 选到 09:30 ⇒ 说明文案撤掉、勾选框可用。
      expect(_byKey('todo-plan-notify-disabled-hint'), findsNothing);
      expect(_tile(tester, 'todo-plan-notify-pc').onChanged, isNotNull);

      await _tap(tester, 'todo-plan-notify-pc');
      await _tap(tester, 'todo-plan-confirm');

      expect(_planResult(tester), '$_today|570|true|false');

      await _flushTimers(tester);
    });

    testWidgets('下拉取值域：小时 0..23 共 24 项、分钟 0..59 共 60 项，未选小时 ⇒ 分钟禁用', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await _pumpTodoPlanHost(tester, harness);
      await _tap(tester, 'b90-host-open-plan');

      expect(_byKey('todo-plan-dialog'), findsOneWidget);
      // 旧「手填 25:99 ⇒ 报错且不关闭」在新契约下物理不可达（没有文本框了），
      // 改为钉住下拉自身的取值域：生成范围改宽一格（`h < 26` / `m < 60` 之外）
      // 这条就红，且 25 / 99 永远不可能被选中。
      final DropdownButton<int> hour = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.hourKey),
      );
      final List<int> hourValues = hour.items!
          .map((DropdownMenuItem<int> item) => item.value!)
          .toList();
      expect(hourValues, hasLength(24));
      expect(hourValues.first, 0);
      expect(hourValues.last, 23);
      expect(hourValues, isNot(contains(25)));

      final DropdownButton<int> minute = _minuteDropdown(tester);
      final List<int> minuteValues = minute.items!
          .map((DropdownMenuItem<int> item) => item.value!)
          .toList();
      expect(minuteValues, hasLength(60));
      expect(minuteValues.first, 0);
      expect(minuteValues.last, 59);
      expect(minuteValues, isNot(contains(99)));

      // 未选小时 ⇒ 分钟下拉禁用（B1 第 4 条）；同理也没有可提醒的时刻。
      expect(minute.onChanged, isNull);
      expect(_tile(tester, 'todo-plan-notify-pc').onChanged, isNull);

      await _flushTimers(tester);
    });
  });

  group('B90 W1 · 循环任务（D-3）', () {
    testWidgets('起始日默认 = 添加当日、截止日不限；勾 PC ⇒ 1/0 落库', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await _pumpRecurringHost(tester, harness);
      await _tap(tester, 'b90-host-open-recurring');

      expect(_byKey('recurring-dialog-start-date'), findsOneWidget);
      expect(_byKey('recurring-dialog-end-date'), findsOneWidget);
      await tester.enterText(_byKey('recurring-dialog-title'), 'B90 循环规则');
      await _settle(tester);
      await _tap(tester, 'reminder-pc-checkbox');
      // 「添加当日」的墙上时钟锚点：保存前后各取一个本地日历日 —— 跨零点时
      // 规则可能落在其中任一天，两个都接受就不会在午夜边界上假红。
      final DateTime beforeSave = DateTime.now();
      await _tap(tester, 'recurring-dialog-save');
      final DateTime afterSave = DateTime.now();

      expect(_byKey('recurring-dialog-save'), findsNothing);
      final List<RecurringTaskData> rules = (await tester.runAsync(
        () => harness.repos.recurring.watchAll().first,
      ))!;
      expect(rules, hasLength(1));
      expect(rules.single.title, 'B90 循环规则');
      // 起始日默认 = **添加当日**（B104 需求 3：循环任务不再向计划主页面回填
      // 历史日期）；截止日留空 = 不限。
      //
      // 期望值由**落库规则自己**的创建时间戳推导 —— 不写死任何具体日期。
      // 仓储层夹下界时用的 `creationDay` 与行里的 `created_at` 同源（同一次
      // 写入的时间戳），所以这条断言钉的是「起始日 = 规则诞生的那天」。
      final String creationDay = isoDate(
        DateTime.fromMillisecondsSinceEpoch(rules.single.createdAt),
      );
      expect(rules.single.startDate, creationDay);
      // 更强的区分：落库起始日**不得**等于面板所对选中日（`_today` = 2026-12-05）
      // —— 一旦相等，就说明又退回了「向历史回填」的旧语义。
      expect(rules.single.startDate, isNot(_today));
      // 「添加当日」= 规则真的诞生在今天（不只是行里自称的 `created_at`）。
      expect(creationDay, anyOf(isoDate(beforeSave), isoDate(afterSave)));
      expect(rules.single.endDate, isNull);
      expect(rules.single.notifyPc, 1);
      expect(rules.single.notifyMobile, 0);

      await _flushTimers(tester);
    });

    testWidgets('不动勾选框 ⇒ 两通道落库都是 0（与 B90 前一致）', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await _pumpRecurringHost(tester, harness);
      await _tap(tester, 'b90-host-open-recurring');

      await tester.enterText(_byKey('recurring-dialog-title'), 'B90 默认关');
      await _settle(tester);
      await _tap(tester, 'recurring-dialog-save');

      final List<RecurringTaskData> rules = (await tester.runAsync(
        () => harness.repos.recurring.watchAll().first,
      ))!;
      expect(rules, hasLength(1));
      expect(rules.single.notifyPc, 0);
      expect(rules.single.notifyMobile, 0);

      await _flushTimers(tester);
    });
  });

  group('B90 W1 · 加入学习计划（D-4）', () {
    testWidgets('没选时刻 ⇒ 通道与分钟下拉禁用；选 07:15 + PC ⇒ 落库 435', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      // 种子自带一条生效计划 ⇒ 先收尾，避免干扰读数。
      await tester.runAsync(
        () => harness.repos.learning.setPlanStatus(
          learningSeedFluxLogPlanId,
          LearningPlanStatus.done,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: _app(const Scaffold(body: SingleChildScrollView(child: LearningPage()))),
        ),
      );
      await _settle(tester);
      await _tap(tester, 'learning-material-add-$_materialId');

      // 1) 没选提醒时刻 ⇒ 两个通道禁用 + 说明文案；分钟下拉也禁用（没有小时
      //    就没有「几分」，B1 第 4 条）。
      expect(_byKey('learning-plan-dialog'), findsOneWidget);
      expect(find.byKey(TimeField.hourKey), findsOneWidget);
      expect(_minuteDropdown(tester).onChanged, isNull);
      expect(_tile(tester, 'reminder-pc-checkbox').onChanged, isNull);
      expect(_byKey('reminder-disabled-hint'), findsOneWidget);

      // 2) 只选小时 ⇒ 07:00 立刻成立、分钟下拉与两个通道一起解禁。旧断言
      //    「手填 25:99 ⇒ 确定禁用」那一态在新契约下物理不存在，改为钉住
      //    「先定小时」的输入顺序（同上，B1 第 4 条）。
      await _pickTimePart(tester, TimeField.hourKey, 7);
      expect(_minuteDropdown(tester).onChanged, isNotNull);
      expect(_tile(tester, 'reminder-pc-checkbox').onChanged, isNotNull);

      // 3) 再选 15 分 ⇒ 07:15；可选日、可勾通道、可确认。
      await _pickTimePart(tester, TimeField.minuteKey, 15);
      expect(_tile(tester, 'reminder-pc-checkbox').onChanged, isNotNull);
      await _tap(tester, 'learning-plan-weekday-1');
      await _tap(tester, 'reminder-pc-checkbox');
      expect(
        tester
            .widget<TextButton>(_byKey('learning-plan-confirm'))
            .onPressed,
        isNotNull,
      );
      await _tap(tester, 'learning-plan-confirm');
      expect(_byKey('learning-plan-dialog'), findsNothing);

      final List<LearningPlanData> plans = (await tester.runAsync(
        () => harness.repos.learning.listActivePlans(),
      ))!;
      expect(plans, hasLength(1));
      final LearningPlanData plan = plans.single;
      expect(plan.materialId, _materialId);
      expect(plan.weekdayMask, WeekdayMask.monday);
      // 07:15 = 当天第 435 分钟。
      expect(plan.remindMinute, 435);
      expect(plan.notifyPc, 1);
      expect(plan.notifyMobile, 0);

      await _flushTimers(tester);
    });
  });
}
