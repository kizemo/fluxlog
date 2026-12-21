// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B113「循环任务起止日期校验 · 两条路径」分层单测
// =============================================================================
// 契约：B112 在 `_submit` 里有两条相关逻辑，B113 原样抽成文件内公开纯函数：
//   1) 调仓储前的客户端日期范围校验：`recurringDialogDateRangeError`
//      （新建按「创建当日起生效」夹出有效起点；编辑仅比较两端）；
//   2) catch 中把仓储 `ArgumentError` 原文「截止日不能早于起始日」按新建/编辑
//      映射到 l10n：`recurringDialogSubmitErrorMessage`。
//
// 分层：T1/T2 纯单测客户端校验（新建 / 编辑），T3 纯单测 catch 映射；
// T4/T5 用内存真库 + 真仓储验证两条路径各自的判别性（红样本）：
//   · T4 = 客户端拦截（发生在调仓储之前）：todayProvider=明天，起止都选真实今天
//     ⇒ 客户端按「生效起点=明天」拦截；若客户端校验被移除，仓储用真实时钟
//     （创建日=真实今天）会接受 start=end=今天并成功插入规则 ⇒ 本测试变红。
//   · T5 = catch 映射（客户端放行、仓储抛错后再映射）：todayProvider=昨天，起点
//     默认昨天、截止也选昨天 ⇒ 客户端按 yesterday 放行并真的调用仓储；仓储用
//     真实时钟（创建日=真实今天）夹下界后抛中文「截止日不能早于起始日」，
//     catch 映射成英文 l10n。若 catch 映射被移除，界面会显示仓储中文原文 ⇒
//     本测试变红；该路径也证明客户端确实先放行了（不是客户端拦截）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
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

/// 仓储层原文（需要被 catch 映射成 l10n 文案的中文错误）。
const String _repoRawMessage = '截止日不能早于起始日';

/// 内存真库 + 真仓储的夹具。
///
/// 与 b112 同口径，额外允许 override `todayProvider`：T4/T5 需要让「界面假
/// 今天」与「仓储真实时钟」错开，才能把客户端拦截与 catch 映射两条路径分开验。
final class _Harness {
  _Harness._(this.container, this.repos, this.db, this.language);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;
  final AppLanguage language;

  String get today => container.read(todayProvider);

  static _Harness create({
    AppLanguage language = AppLanguage.zh,
    String? todayOverride,
  }) {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b113-desktop',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        repositoriesProvider.overrideWithValue(repos),
        if (todayOverride != null)
          todayProvider.overrideWithValue(todayOverride),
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

/// 真实今天（本地时区，`YYYY-MM-DD`；与仓储 `nowMillis()` 同源）。
String _realToday() => isoDate(DateTime.now());

/// 相对真实今天的偏移日（`days` 可为负；跨月/跨年由 `DateTime` 自动归一）。
String _realDayOffset(int days) {
  final DateTime now = DateTime.now();
  return isoDate(DateTime(now.year, now.month, now.day + days));
}

void main() {
  test('T1 · 纯单测：客户端校验（新建）', () {
    // 起点早于创建日会被夹到创建日 ⇒ 截止 12-20 < 生效起点 12-21。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-12-20',
        endDate: '2026-12-20',
      ),
      RecurringDateRangeError.endBeforeEffectiveStart,
    );
    // 起点为空 ⇒ 同样夹到创建日。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        endDate: '2026-12-20',
      ),
      RecurringDateRangeError.endBeforeEffectiveStart,
    );
    // 闭区间：start=end=创建日通过。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-12-21',
        endDate: '2026-12-21',
      ),
      isNull,
    );
    // 夹后起点=创建日，截止=创建日 ⇒ 通过。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-01-01',
        endDate: '2026-12-21',
      ),
      isNull,
    );
    // 截止日为空 / 空白 ⇒ 不限截止，不拦。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-12-20',
      ),
      isNull,
    );
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-12-20',
        endDate: '  ',
      ),
      isNull,
    );
    // 非法截止日格式交仓储兜底（客户端不拦）。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: '2026-12-20',
        endDate: 'bad-date',
      ),
      isNull,
    );
    // today 不可解析 ⇒ 新建跳过校验。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: 'bad-date',
        startDate: '2026-12-20',
        endDate: '2026-12-20',
      ),
      isNull,
    );
    // 两端带空白先 trim 再比较。
    expect(
      recurringDialogDateRangeError(
        isEditing: false,
        today: '2026-12-21',
        startDate: ' 2026-12-21 ',
        endDate: ' 2026-12-20 ',
      ),
      RecurringDateRangeError.endBeforeEffectiveStart,
    );
  });

  test('T2 · 纯单测：客户端校验（编辑）', () {
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: '2026-05-10',
        endDate: '2026-05-01',
      ),
      RecurringDateRangeError.endBeforeStart,
    );
    // 闭区间：两端相等通过。
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: '2026-05-01',
        endDate: '2026-05-01',
      ),
      isNull,
    );
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: '2026-05-01',
        endDate: '2026-05-10',
      ),
      isNull,
    );
    // 任一端为空 ⇒ 不比较。
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        endDate: '2026-05-01',
      ),
      isNull,
    );
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: '2026-05-10',
      ),
      isNull,
    );
    // 任一端非法 ⇒ 交仓储兜底。
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: 'bad',
        endDate: '2026-05-01',
      ),
      isNull,
    );
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        startDate: '2026-05-10',
        endDate: 'bad',
      ),
      isNull,
    );
    // 编辑不看 today（today 非法也照常比较两端）。
    expect(
      recurringDialogDateRangeError(
        isEditing: true,
        today: 'bad',
        startDate: '2026-05-10',
        endDate: '2026-05-01',
      ),
      RecurringDateRangeError.endBeforeStart,
    );
  });

  test('T3 · 纯单测：catch 映射', () {
    final ArgumentError repoError = ArgumentError.value(
      '2026-05-01',
      'endDate',
      _repoRawMessage,
    );
    // 仓储原文按新建 / 编辑映射到对应 l10n（en / zh 各两条）。
    expect(
      recurringDialogSubmitErrorMessage(
        error: repoError,
        isEditing: false,
        l10n: AppLocalizations.en,
      ),
      AppLocalizations.en.dialogRecurringEndBeforeEffectiveStart,
    );
    expect(
      recurringDialogSubmitErrorMessage(
        error: repoError,
        isEditing: true,
        l10n: AppLocalizations.en,
      ),
      AppLocalizations.en.dialogRecurringEndBeforeStart,
    );
    expect(
      recurringDialogSubmitErrorMessage(
        error: repoError,
        isEditing: false,
        l10n: AppLocalizations.zh,
      ),
      AppLocalizations.zh.dialogRecurringEndBeforeEffectiveStart,
    );
    expect(
      recurringDialogSubmitErrorMessage(
        error: repoError,
        isEditing: true,
        l10n: AppLocalizations.zh,
      ),
      AppLocalizations.zh.dialogRecurringEndBeforeStart,
    );

    // 其他 ArgumentError 保留原文（新建 / 编辑都原样）。
    final ArgumentError otherArg = ArgumentError.value(
      'x',
      'endDate',
      '必须是合法的 YYYY-MM-DD 日历日',
    );
    for (final bool isEditing in <bool>[false, true]) {
      expect(
        recurringDialogSubmitErrorMessage(
          error: otherArg,
          isEditing: isEditing,
          l10n: AppLocalizations.en,
        ),
        '必须是合法的 YYYY-MM-DD 日历日',
      );
    }

    // StateError 取 message 原文；任意非 ArgumentError ⇒ '$error' 原样。
    expect(
      recurringDialogSubmitErrorMessage(
        error: StateError('boom'),
        isEditing: false,
        l10n: AppLocalizations.en,
      ),
      'boom',
    );
    final FormatException fmt = FormatException('bad');
    expect(
      recurringDialogSubmitErrorMessage(
        error: fmt,
        isEditing: true,
        l10n: AppLocalizations.en,
      ),
      '$fmt',
    );
  });

  testWidgets('T4 · Widget：新建「客户端拦截」发生在调仓储之前（判别性红样本）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    final String realToday = _realToday();
    final DateTime realTodayDate = parseIsoDate(realToday)!;
    // 界面假今天 = 真实明天；仓储层仍读真实时钟（创建日 = 真实今天）。
    final _Harness harness = _Harness.create(
      language: AppLanguage.en,
      todayOverride: _realDayOffset(1),
    );
    await harness.mount(tester, const _CreateDialogHost());

    await tester.tap(find.text('open-create'));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('recurring-dialog-title')),
      'B113 client guard rule',
    );
    await tester.pump();

    // 新建默认起始日 = todayProvider（明天）⇒ 把起始日与截止日都改成真实今天。
    await _pickDateField(
      tester,
      fieldKey: 'recurring-dialog-start-date',
      date: realTodayDate,
    );
    await _pickDateField(
      tester,
      fieldKey: 'recurring-dialog-end-date',
      date: realTodayDate,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('recurring-dialog-save')),
    );
    await _settle(tester);

    final String expected =
        AppLocalizations.en.dialogRecurringEndBeforeEffectiveStart;
    expect(find.text(expected), findsOneWidget);
    expect(
      find.textContaining(_repoRawMessage),
      findsNothing,
      reason: '客户端拦截直接出 l10n 文案，不是仓储中文原文',
    );
    expect(
      find.byType(RecurringTaskDialog),
      findsOneWidget,
      reason: '客户端拦截后不得关闭面板',
    );
    final List<RecurringTaskData>? rules = await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    );
    expect(rules, isEmpty, reason: '客户端拦截发生在调仓储之前，不得写库');

    await _flushTimers(tester);
  });

  testWidgets('T5 · Widget：新建「catch 映射」路径（客户端放行、仓储抛错后再映射）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    // 界面假今天 = 真实昨天；仓储层仍读真实时钟（创建日 = 真实今天）。
    final _Harness harness = _Harness.create(
      language: AppLanguage.en,
      todayOverride: _realDayOffset(-1),
    );
    final String yesterday = harness.today;
    final DateTime yesterdayDate = parseIsoDate(yesterday)!;
    await harness.mount(tester, const _CreateDialogHost());

    await tester.tap(find.text('open-create'));
    await _settle(tester);
    expect(find.byType(RecurringTaskDialog), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('recurring-dialog-title')),
      'B113 catch mapping rule',
    );
    await tester.pump();

    // 不改起始日（默认 = todayProvider = 昨天）；只把截止日选成昨天。
    // 客户端按 yesterday 算：起点=截止=昨天 ⇒ 放行并真的调用仓储；
    // 仓储按真实时钟夹下界后抛「截止日不能早于起始日」，走 catch 映射。
    await _pickDateField(
      tester,
      fieldKey: 'recurring-dialog-end-date',
      date: yesterdayDate,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('recurring-dialog-save')),
    );
    await _settle(tester);

    final String expected =
        AppLocalizations.en.dialogRecurringEndBeforeEffectiveStart;
    expect(find.text(expected), findsOneWidget);
    expect(
      find.textContaining(_repoRawMessage),
      findsNothing,
      reason: 'catch 必须把仓储中文原文映射为英文 l10n 文案',
    );
    expect(
      find.byType(RecurringTaskDialog),
      findsOneWidget,
      reason: '仓储抛错后不得关闭面板',
    );
    final List<RecurringTaskData>? rules = await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    );
    expect(rules, isEmpty, reason: '仓储抛错不得写库');

    await _flushTimers(tester);
  });
}
