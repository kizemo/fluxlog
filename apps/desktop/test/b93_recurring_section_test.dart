// apps/desktop/test/b93_recurring_section_test.dart
//
// B93 需求 2 的页面侧判据（派工书 §6.1 第 6–9 条）：
//   6. 待办池页出现「循环任务」区块（标题走 l10n）；
//   7. 点行标题打开**编辑**对话框，既有标题 / 时刻 / 时长 / 双端提醒已载入；
//   8. 编辑保存 ⇒ `recurring_task` 行回读与输入一致；
//   9. 「添加」打开**新建**对话框，保存能新增一行。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/reminders/reminder_checkboxes.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/time_field.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';

const ValueKey<String> _kSection = ValueKey<String>('recurring-section');
const ValueKey<String> _kSectionTitle = ValueKey<String>(
  'recurring-section-title',
);
const ValueKey<String> _kAdd = ValueKey<String>('recurring-add');
const ValueKey<String> _kDialog = ValueKey<String>('recurring-task-dialog');
const ValueKey<String> _kDialogTitle = ValueKey<String>('recurring-dialog-title');
const ValueKey<String> _kDialogDuration = ValueKey<String>(
  'recurring-dialog-duration',
);
const ValueKey<String> _kDialogSave = ValueKey<String>('recurring-dialog-save');

/// 内存真库 + 真仓储 + 固定今天 / 选中日（本文件只看待办池页）。
final class _Harness {
  _Harness._(this.container, this.repos);

  final ProviderContainer container;
  final FluxLogRepositories repos;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b93-recurring-test');
    final container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
      ],
    );
    // LIFO ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos);
  }

  /// 挂待办池页（内容体，宿主由 [LedgerShell] 提供）。
  Future<void> mount(WidgetTester tester) {
    return tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: l10nScope(
          const MaterialApp(
            home: LedgerShell(content: TodoPoolPage(), currentNavId: 'inbox'),
          ),
        ),
      ),
    );
  }
}

/// 撑高测试面：待办表单 + 表格 + 循环任务区块在 800×600 下会被挤。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  testWidgets('判据 6：待办池页出现「循环任务」区块，标题走 l10n', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    expect(find.byKey(_kSection), findsOneWidget);
    final title = tester.widget<Text>(find.byKey(_kSectionTitle));
    expect(title.data, AppLocalizations.zh.todoPoolRecurringTitle);

    await _flushTimers(tester);
  });

  testWidgets('判据 9：「添加」打开新建对话框，保存新增一行', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    await harness.mount(tester);
    await _settle(tester);

    final before = (await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    ))!;
    expect(before, isEmpty);

    await tester.tap(find.byKey(_kAdd));
    await _settle(tester);
    expect(find.byKey(_kDialog), findsOneWidget);
    expect(find.text(AppLocalizations.zh.recurringTaskAddTitle), findsOneWidget);

    await tester.enterText(find.byKey(_kDialogTitle), 'B93-周会');
    await tester.enterText(find.byKey(_kDialogDuration), '20');
    await tester.tap(find.byKey(const ValueKey<String>('recurring-dialog-weekday-3')));
    await tester.pump();
    await tester.tap(find.byKey(_kDialogSave));
    await _settle(tester);

    // 对话框关掉，库里真的多了一行。
    expect(find.byKey(_kDialog), findsNothing);
    final after = (await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    ))!;
    expect(after, hasLength(1));
    expect(after.single.title, 'B93-周会');
    expect(after.single.durationMinutes, 20);
    expect(after.single.active, 1);

    await _flushTimers(tester);
  });

  testWidgets('判据 7：点行标题打开编辑对话框，既有值已载入', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String ruleId = (await tester.runAsync(
      () => harness.repos.recurring.create(
        title: 'B93-晨跑',
        weekdayMask: WeekdayMask.workdays,
        startMinute: 480,
        durationMinutes: 45,
        notifyPc: true,
      ),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    await tester.tap(find.byKey(ValueKey<String>('recurring-title-$ruleId')));
    await _settle(tester);

    expect(find.byKey(_kDialog), findsOneWidget);
    expect(find.text(AppLocalizations.zh.recurringTaskEditTitle), findsOneWidget);

    final title = tester.widget<TextField>(find.byKey(_kDialogTitle));
    expect(title.controller!.text, 'B93-晨跑');
    final duration = tester.widget<TextField>(find.byKey(_kDialogDuration));
    expect(duration.controller!.text, '45');

    // 08:00 = 480 分 ⇒ 小时下拉 8、分钟下拉 0。
    final hour = tester.widget<DropdownButton<int>>(find.byKey(TimeField.hourKey));
    expect(hour.value, 8);
    final minute = tester.widget<DropdownButton<int>>(
      find.byKey(TimeField.minuteKey),
    );
    expect(minute.value, 0);

    // 双端提醒：建规则时只开了 PC，移动端必须是关的。
    final pc = tester.widget<CheckboxListTile>(
      find.byKey(ReminderCheckboxes.pcKey),
    );
    expect(pc.value, isTrue);
    final mobile = tester.widget<CheckboxListTile>(
      find.byKey(ReminderCheckboxes.mobileKey),
    );
    expect(mobile.value, isFalse);

    await _flushTimers(tester);
  });

  testWidgets('判据 8：编辑保存 ⇒ 标题 / 时刻 / 时长 / 双端提醒回读一致', (tester) async {
    _useTallSurface(tester);
    final harness = _Harness.create();
    final String ruleId = (await tester.runAsync(
      () => harness.repos.recurring.create(
        title: 'B93-晚间复盘',
        weekdayMask: WeekdayMask.workdays,
        startMinute: 480,
        durationMinutes: 45,
        notifyPc: true,
      ),
    ))!;
    await harness.mount(tester);
    await _settle(tester);

    await tester.tap(find.byKey(ValueKey<String>('recurring-title-$ruleId')));
    await _settle(tester);

    await tester.enterText(find.byKey(_kDialogTitle), 'B93-晚间复盘（改）');
    await tester.enterText(find.byKey(_kDialogDuration), '30');
    // 07:00 = 420 分：直接驱动小时下拉的回调（下拉菜单弹出不便点）。
    tester
        .widget<DropdownButton<int>>(find.byKey(TimeField.hourKey))
        .onChanged!(7);
    await tester.pump();
    await tester.tap(find.byKey(ReminderCheckboxes.mobileKey));
    await tester.pump();
    await tester.tap(find.byKey(_kDialogSave));
    await _settle(tester);

    expect(find.byKey(_kDialog), findsNothing);
    final rows = (await tester.runAsync(
      () => harness.repos.recurring.listActive(),
    ))!;
    final row = rows.single;
    expect(row.id, ruleId);
    expect(row.title, 'B93-晚间复盘（改）');
    expect(row.startMinute, 420);
    expect(row.durationMinutes, 30);
    expect(row.notifyPc, 1);
    expect(row.notifyMobile, 1);
    expect(row.active, 1);
    // 星期掩码没被动过 ⇒ 仍是工作日。
    expect(row.weekdayMask, WeekdayMask.workdays);

    await _flushTimers(tester);
  });
}
