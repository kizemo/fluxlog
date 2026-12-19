// apps/desktop/test/b63_mobile_recurring_test.dart
//
// B63 W2（B 组）判别性测试。锁七件事：
//  1. 没有规则时显示空态（不是假装有数据）；
//  2. 新建规则真的写库：掩码 / 起始时刻 / 时长 / 启用位都对；
//     「今天」是周六，默认掩码 = 工作日 ∪ 今天，再点周日 ⇒ 全部七天；
//  3. 保存时 `materializeDate(today)` 真把今天的条目排进 `plan_item`；
//  4. 起始时刻早于 06:00 被夹到 360（桌面时间轴起算点），并在界面上告知；
//     同一用例再建一条 07:30 的规则 ⇒ 450 原样落库（反证「恒夹 / 夹值丢失」）；
//  5. 关掉开关写 `active=0`，规则仍留在列表里（不是从列表消失）；
//  6. 空标题被挡住：库不变；
//  7. 两个纯函数（星期组合 / 时刻 + 时长）与 200% 字号不溢出。
//
// 判别性样本（实测见 docs/b63-w2-report.md）：
//  * 夹值常量 360 改成 0 ⇒ 用例 4 红；
//  * 用 `watchActive()` 而不是 `watchAll()` ⇒ 用例 5 红（规则从列表消失）；
//  * 只 `create` 不 `materializeDate` ⇒ 用例 3 红；
//  * 星期求和写成「取最小位」⇒ 用例 7 的掩码拼接断言红。
//
// B93 起时刻输入改为小时/分下拉（契约：`docs/b93-dispatch-w2-time-reminder.md`
// §3 B1/B2）：原「手填 `HH:mm`」的 05:30 改为在两个下拉里选 05 / 30；夹值
// 语义（早于 06:00 ⇒ 360）是 B63 的既有产品决定，逐字保留。
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/mobile/mobile_home.dart';
import 'package:fluxlog/src/mobile/mobile_strings.dart';
import 'package:fluxlog/src/mobile_shell.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/time_field.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 固定「今天」：**相对真实今天的下一个周六（含今天）**（ISO weekday 6，
/// 掩码位 1<<5 = 32）。
///
/// 两件事必须同时成立：① B104 起新建规则的生效下界 = 规则创建当日 ⇒ 这天
/// 不能早于真实今天；② 默认掩码 = 工作日 ∪ {今天}，再点周日 ⇒ 必须补上
/// 周六才凑齐七天 ⇒ 这天必须落在周六。合起来 = 「今天起的下一个周六」。
final String _today = _nextWeekday(DateTime.saturday);

/// 相对真实今天的下一个指定星期（ISO 1..7，含今天）。
String _nextWeekday(int isoWeekday) {
  final DateTime now = DateTime.now();
  final int offset = (isoWeekday - now.weekday + 7) % 7;
  return isoDate(now.add(Duration(days: offset)));
}

class _Harness {
  _Harness(this.db, this.repos, this.container);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b63-w2-recurring-test',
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
    return _Harness(db, repos, container);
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

Future<void> _pumpMoreTab(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: _app(const Scaffold(body: MobileMoreTab())),
    ),
  );
  await _settle(tester);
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
/// 都是驱动控件回调；真实点击在底部弹层裁剪下判 miss，见 B93-W2 报告），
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

Future<List<RecurringTaskData>> _rules(WidgetTester tester, _Harness harness) async {
  final List<RecurringTaskData>? rules = await tester.runAsync(
    () => harness.repos.recurring.watchAll().first,
  );
  return rules!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('没有规则时显示空态', (WidgetTester tester) async {
    final _Harness harness = _Harness.create();
    await _pumpMoreTab(tester, harness);
    expect(
      find.byKey(const ValueKey<String>('mobile-recurring-empty')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('mobile-recurring-new')),
        findsOneWidget);
  });

  testWidgets('新建规则：掩码/时刻/时长/启用位写库 + 今日已排 + 界面回显', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness.create();
    await _pumpMoreTab(tester, harness);

    await _tap(tester, 'mobile-recurring-new');
    await tester.enterText(
      find.byKey(const ValueKey<String>('mobile-recurring-title')),
      'B63 循环规则',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('mobile-recurring-duration')),
      '45',
    );
    // 默认掩码 = 工作日 ∪ 今天（周六）；再点周日 ⇒ 七天全选。
    await _tap(tester, 'mobile-recurring-weekday-7');
    await _tap(tester, 'mobile-recurring-save');

    final List<RecurringTaskData> rules = await _rules(tester, harness);
    expect(rules, hasLength(1));
    expect(rules.single.weekdayMask, WeekdayMask.all);
    expect(rules.single.startMinute, 540);
    expect(rules.single.durationMinutes, 45);
    expect(rules.single.active, 1);

    final plan =
        (await tester.runAsync(() => harness.repos.planItem.listByDate(_today)))!;
    expect(plan.map((item) => item.title), contains('B63 循环规则'));

    expect(find.byKey(const ValueKey<String>('mobile-recurring-create-sheet')),
        findsNothing);
    expect(find.text('B63 循环规则'), findsOneWidget);
  });

  testWidgets('起始时刻 05:30 被夹到 06:00（桌面时间轴起算点）；07:30 原样落库', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness.create();
    await _pumpMoreTab(tester, harness);

    await _tap(tester, 'mobile-recurring-new');
    await tester.enterText(
      find.byKey(const ValueKey<String>('mobile-recurring-title')),
      'B63 早起规则',
    );
    await _pickTime(tester, hour: 5, minute: 30);
    await _tap(tester, 'mobile-recurring-save');

    final List<RecurringTaskData> rules = await _rules(tester, harness);
    expect(rules.single.startMinute, 6 * 60);
    expect(find.textContaining('06:00'), findsWidgets);

    // 反证：再建一条 07:30 的规则 ⇒ 450 原样落库。只钉 360 一条无法区分
    // 「正确夹值」与「恒夹 / 夹值丢失」，两侧都钉住才算不弱化。
    await _tap(tester, 'mobile-recurring-new');
    await tester.enterText(
      find.byKey(const ValueKey<String>('mobile-recurring-title')),
      'B63 正常规则',
    );
    await _pickTime(tester, hour: 7, minute: 30);
    await _tap(tester, 'mobile-recurring-save');

    final List<RecurringTaskData> rulesAfter = await _rules(tester, harness);
    expect(rulesAfter, hasLength(2));
    final RecurringTaskData normal = rulesAfter.firstWhere(
      (RecurringTaskData rule) => rule.title == 'B63 正常规则',
    );
    expect(normal.startMinute, 450);
  });

  testWidgets('关掉开关：写 active=0，规则仍留在列表里', (WidgetTester tester) async {
    final _Harness harness = _Harness.create();
    final String? id = await tester.runAsync(
      () => harness.repos.recurring.create(
        title: 'B63 待停用',
        weekdayMask: WeekdayMask.all,
        startMinute: 600,
        durationMinutes: 30,
      ),
    );
    final AppLocalizations t = AppLocalizations.forLanguage(AppLanguage.zh);

    await _pumpMoreTab(tester, harness);
    expect(find.text('B63 待停用'), findsOneWidget);
    expect(find.text(t.mobileRecurringActive), findsOneWidget);

    await _tap(tester, 'mobile-recurring-switch-$id');

    final List<RecurringTaskData> rules = await _rules(tester, harness);
    expect(rules.single.active, 0);
    expect(find.text('B63 待停用'), findsOneWidget);
    expect(find.text(t.mobileRecurringPaused), findsOneWidget);
  });

  testWidgets('空标题挡住保存：不写库、弹层留在原地', (WidgetTester tester) async {
    final _Harness harness = _Harness.create();
    await _pumpMoreTab(tester, harness);

    await _tap(tester, 'mobile-recurring-new');
    await _tap(tester, 'mobile-recurring-save');

    expect(await _rules(tester, harness), isEmpty);
    expect(find.byKey(const ValueKey<String>('mobile-recurring-create-sheet')),
        findsOneWidget);
  });

  test('纯函数：星期组合按掩码逐位拼，0 掩码给空串', () {
    final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
    expect(mobileWeekdaySummary(zh, 0), isEmpty);
    expect(mobileWeekdaySummary(zh, WeekdayMask.all), zh.mobileRecurringEveryday);
    expect(
      mobileWeekdaySummary(zh, WeekdayMask.workdays),
      zh.mobileRecurringWorkdays,
    );
    expect(
      mobileWeekdaySummary(zh, WeekdayMask.weekend),
      zh.mobileRecurringWeekend,
    );
    expect(
      mobileWeekdaySummary(
        zh,
        WeekdayMask.monday | WeekdayMask.wednesday,
      ),
      '${zh.mobileWeekdayName(1)} · ${zh.mobileWeekdayName(3)}',
    );
  });

  test('纯函数：时刻 + 时长文案，越界回落 --:--', () {
    final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
    expect(
      mobileRecurringTimeLabel(zh, 540, 30),
      '09:00 · ${zh.mobileRecurringDurationSummary(30)}',
    );
    expect(
      mobileRecurringTimeLabel(zh, -1, 30),
      '--:-- · ${zh.mobileRecurringDurationSummary(30)}',
    );
    expect(
      mobileRecurringTimeLabel(zh, minutesPerDay, 30),
      '--:-- · ${zh.mobileRecurringDurationSummary(30)}',
    );
  });

  testWidgets('411 dp × 200% 字号：更多 tab 与新建弹层都不溢出', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness.create();
    await tester.runAsync(() async {
      await harness.repos.recurring.create(
        title: '一条非常长的循环规则标题'.padRight(60, '长'),
        weekdayMask: 0x5F,
        startMinute: 420,
        durationMinutes: 1440,
        note: '很长很长的备注' * 10,
      );
    });

    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MobileShellApp(
          language: AppLanguage.zh,
          textScale: 2.0,
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey<String>('mobile-tab-more')));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey<String>('mobile-recurring-new')));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('mobile-recurring-create-sheet')),
        findsOneWidget);
  });

  test('新增文案中英确实不同（不是单语硬编码）', () {
    final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
    final AppLocalizations en = AppLocalizations.forLanguage(AppLanguage.en);
    expect(zh.mobileRecurringTitle, isNot(en.mobileRecurringTitle));
    expect(zh.mobileRecurringNew, isNot(en.mobileRecurringNew));
    expect(zh.mobileRecurringEmpty, isNot(en.mobileRecurringEmpty));
    expect(zh.mobileRecurringActive, isNot(en.mobileRecurringActive));
    expect(zh.mobileWeekdayName(1), isNot(en.mobileWeekdayName(1)));
  });
}