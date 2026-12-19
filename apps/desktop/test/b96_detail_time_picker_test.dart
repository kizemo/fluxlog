// apps/desktop/test/b96_detail_time_picker_test.dart
//
// B96 · W2 判别性测试：任务详情 / 清单编辑窗的起止时刻改成「点小时 / 点分钟
// 弹下拉选数字」，并退场「持续时间」区块与「清除时刻」按钮
// （契约：docs/b96-dispatch-w2-detail-time-picker.md）。
//
// 锁六件事：
//   1. 窗内**没有** `plan-detail-duration` / `plan-detail-start` /
//      `plan-detail-end` / `plan-detail-clear-time`（旧控件真的退场，不是被
//      挪走或改名）；
//   2. 窗内**有**两个「小时 + 分钟」下拉（`time-field-hour` / `time-field-minute`
//      各出现两次），且带「开始」「结束」两个标签；
//   3. 结束时刻选到**不晚于**开始 ⇒ 顺延一格（`end == start + kSlotMinutes`），
//      零长 / 负长条目不产生；
//   4. 经 `TimeField` 自带的 ⊗ 清空 ⇒ 起止双空 + 两个提醒勾选**归零**
//      （旧「清除时刻」按钮的能力不许跟着按钮一起消失）；
//   5. 没有开始时刻 ⇒ 提醒勾选**禁用**（B5 / B79 口径），且「未排时段」空态
//      仍在；
//   6. 结束时刻是当日最后一格 24:00（1440）⇒ 下拉显示夹成 23:59（小时下拉
//      只有 0..23，value 不在 items 里会断言失败），**模型里的 1440 原样保留**。
//
// 判别力（红样本 ⇒ 对应变红）：
//   · 把「结束时刻顺延一格」去掉 ⇒ 判据 3 红；
//   · 把 ⊗ 的「提醒勾选归零」去掉 ⇒ 判据 4 红；
//   · 把「持续时间」区块加回来 ⇒ 判据 1 红。
//
// 注意：`Reminder` 在 core_db（drift 表类）与 core_domain（实体）各有一个同名
// 符号，本文件不需要直接引用它。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/reminders/reminder_checkboxes.dart';
import 'package:fluxlog/src/reminders/reminder_selection.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/time_field.dart';
import 'package:fluxlog/src/widgets/timeline/plan_item_detail_dialog.dart';

/// 固定「今天」：2026-12-05 是周六。
const String _today = '2026-12-05';

/// 旧控件的键（B96 · W2 起**必须找不到**）。
const ValueKey<String> _kDuration = ValueKey<String>('plan-detail-duration');
const ValueKey<String> _kStartStepper = ValueKey<String>('plan-detail-start');
const ValueKey<String> _kEndStepper = ValueKey<String>('plan-detail-end');
const ValueKey<String> _kClearTime = ValueKey<String>('plan-detail-clear-time');

/// 新控件的键：开始 / 结束两个选择器各自的稳定锚点。
const ValueKey<String> _kStartTime = ValueKey<String>('plan-detail-start-time');
const ValueKey<String> _kEndTime = ValueKey<String>('plan-detail-end-time');

/// 空态与保存按钮。
const ValueKey<String> _kUnscheduled = ValueKey<String>('plan-detail-unscheduled');
const ValueKey<String> _kSave = ValueKey<String>('plan-detail-save');

/// 详情窗返回值的 holder（窗关掉后 Future 才完成 ⇒ 用外部变量接）。
final class _ResultHolder {
  PlanItemDetailResult? value;
}

/// 内存真库 + 真仓储 + 固定「今天」。
final class _Harness {
  _Harness._(this.db, this.repos);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b96-w2-detail-time-picker-test',
    );
    addTearDown(db.close);
    return _Harness._(db, repos);
  }

  /// 库 / 仓储 / 日期三层 override。
  ProviderScope wrap(Widget child) {
    final overrides = [
      databaseProvider.overrideWithValue(db),
      repositoriesProvider.overrideWithValue(repos),
      todayProvider.overrideWithValue(_today),
      selectedDateProvider.overrideWith((ref) => _today),
    ];
    return ProviderScope(overrides: overrides, child: child);
  }

  /// 一条**已排期**的计划行（回读成 drift 行）。
  Future<PlanItemData> seedScheduled(
    String title, {
    int start = 540,
    int end = 570,
  }) async {
    await repos.planItem.createScheduled(
      date: _today,
      title: title,
      plannedStart: start,
      plannedEnd: end,
    );
    final List<PlanItemData> rows = await repos.planItem.listByDate(_today);
    return rows.firstWhere((PlanItemData row) => row.title == title);
  }

  /// 一条**未排期**的计划行（两列皆空）。
  Future<PlanItemData> seedUnscheduled(String title) async {
    await repos.planItem.create(date: _today, title: title);
    final List<PlanItemData> rows = await repos.planItem.listByDate(_today);
    return rows.firstWhere((PlanItemData row) => row.title == title);
  }
}

/// 等真库 / 动画走完（**禁用 `pumpAndSettle`**：drift 流会把它挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 撑大画布：下拉菜单有 24 / 60 项，小画布里菜单要滚动才看得到。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 收尾：拆掉 widget 树并冲掉 drift 流关闭时留下的 pending timer。
Future<void> _teardownTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// 某个选择器里的小时下拉。
///
/// 两个 `TimeField` 共用 `TimeField.hourKey` / `minuteKey`（同一棵树里出现两次）
/// ⇒ 必须按**父选择器**收敛，否则分不清是开始还是结束。
Finder _hourOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.hourKey),
);

/// 某个选择器里的分钟下拉。
Finder _minuteOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.minuteKey),
);

/// 某个选择器自带的清除图标（⊗）。
Finder _clearIconOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.clearKey),
);

/// 打开详情窗，返回接住窗内提交结果的 holder。
Future<_ResultHolder> _openDialog(
  WidgetTester tester,
  _Harness harness,
  PlanItemData row, {
  int? defaultStart,
  int? defaultEnd,
  ReminderSelection? initialReminder,
}) async {
  final _ResultHolder holder = _ResultHolder();
  await tester.pumpWidget(
    harness.wrap(
      L10nScope(
        localizations: AppLocalizations.forLanguage(AppLanguage.zh),
        child: MaterialApp(
          theme: AppTheme.light(DensityProfile.comfortable),
          home: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () async {
                holder.value = await showPlanItemDetailDialog(
                  context,
                  item: row,
                  todayIso: _today,
                  defaultStart: defaultStart,
                  defaultEnd: defaultEnd,
                  initialReminder: initialReminder,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
  return holder;
}

/// 在某个下拉里点一个数字（真开菜单、真点条目）。
///
/// [text] 是菜单项的显示文本（两位补零，如 '03' / '30'）。
Future<void> _pickInDropdown(
  WidgetTester tester,
  Finder dropdown,
  String text,
) async {
  await tester.tap(dropdown);
  await _settle(tester);
  await tester.tap(find.text(text).last);
  await _settle(tester);
}

void main() {
  group('B96 · W2 · 旧控件退场', () {
    testWidgets('判据 1 · 窗内没有「持续时间」区块与「清除时刻」按钮', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B96 退场');
      });

      await _openDialog(
        tester,
        harness,
        row,
        defaultStart: 540,
        defaultEnd: 570,
      );

      expect(find.byKey(_kDuration), findsNothing, reason: '「持续时间」文本应退场');
      expect(find.byKey(_kStartStepper), findsNothing, reason: '开始步进行应退场');
      expect(find.byKey(_kEndStepper), findsNothing, reason: '结束步进行应退场');
      expect(find.byKey(_kClearTime), findsNothing, reason: '「清除时刻」按钮应退场');
      // 「共 N 分钟」与「清除时刻」两段文案也不许残留。
      expect(find.text('共 15 分钟'), findsNothing);
      expect(find.text('清除时刻'), findsNothing);
      // 步进按钮（− / +）整体退场。
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byIcon(Icons.remove), findsNothing);

      await _teardownTree(tester);
    });
  });

  group('B96 · W2 · 起止时刻改下拉', () {
    testWidgets('判据 2 · 两个「小时 + 分钟」下拉，各带「开始」「结束」标签', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B96 两个下拉');
      });

      await _openDialog(
        tester,
        harness,
        row,
        defaultStart: 540,
        defaultEnd: 570,
      );

      // 两个选择器 + 各自的小时 / 分钟下拉（`TimeField` 的键各出现两次）。
      expect(find.byType(TimeField), findsNWidgets(2));
      expect(find.byKey(TimeField.hourKey), findsNWidgets(2));
      expect(find.byKey(TimeField.minuteKey), findsNWidgets(2));
      expect(find.byKey(_kStartTime), findsOneWidget);
      expect(find.byKey(_kEndTime), findsOneWidget);
      // 标签复用既有 l10n getter（零新增 l10n）。
      expect(find.text('开始'), findsOneWidget);
      expect(find.text('结束'), findsOneWidget);

      // 初值 = 库里的时刻（09:00 / 09:30，即 540 / 570）。
      expect(tester.widget<DropdownButton<int>>(_hourOf(_kStartTime)).value, 9);
      expect(tester.widget<DropdownButton<int>>(_minuteOf(_kStartTime)).value, 0);
      expect(tester.widget<DropdownButton<int>>(_hourOf(_kEndTime)).value, 9);
      expect(tester.widget<DropdownButton<int>>(_minuteOf(_kEndTime)).value, 30);

      await _teardownTree(tester);
    });

    testWidgets('判据 3 · 结束选到不晚于开始 ⇒ 顺延一格（零长条目不产生）', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B96 顺延');
      });

      final _ResultHolder holder = await _openDialog(
        tester,
        harness,
        row,
        defaultStart: 540,
        defaultEnd: 570,
      );

      // 结束的小时选 03 ⇒ 03:15 早于开始 09:00 ⇒ 必须顺延成 09:15（= 开始 + 一格）。
      await _pickInDropdown(tester, _hourOf(_kEndTime), '03');

      expect(
        tester.widget<DropdownButton<int>>(_hourOf(_kEndTime)).value,
        9,
        reason: '结束早于开始 ⇒ 应顺延到开始 + 一格',
      );
      expect(tester.widget<DropdownButton<int>>(_minuteOf(_kEndTime)).value, 15);

      // 保存后落库的是顺延后的区间（540 / 555），不是用户选的 03:15。
      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final PlanItemDetailResult? result = holder.value;
      expect(result, isNotNull, reason: '窗没交回结果');
      expect(result!.startMinute, 540, reason: '开始不该被顺延动');
      expect(result.endMinute, 555, reason: '结束 = 开始 + 一格（540 + 15）');

      await _teardownTree(tester);
    });
  });

  group('B96 · W2 · 清除能力与提醒语义', () {
    testWidgets('判据 4 · ⊗ 清空 ⇒ 起止双空 + 两个提醒勾选归零', (tester) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B96 清除');
      });

      final _ResultHolder holder = await _openDialog(
        tester,
        harness,
        row,
        defaultStart: 540,
        defaultEnd: 570,
        initialReminder: const ReminderSelection(notifyPc: true),
      );

      // 前置：PC 提醒是勾上的（有开始时刻 ⇒ 提醒勾选可用）。
      expect(
        tester.widget<CheckboxListTile>(find.byKey(ReminderCheckboxes.pcKey)).value,
        isTrue,
      );

      // ⊗（`TimeField` 自带的清除图标）承担旧「清除时刻」按钮的能力。
      await tester.tap(_clearIconOf(_kStartTime));
      await _settle(tester);

      expect(
        tester.widget<DropdownButton<int>>(_hourOf(_kStartTime)).value,
        isNull,
        reason: '⊗ ⇒ 开始时刻为空',
      );
      expect(
        find.byKey(_kEndTime),
        findsNothing,
        reason: '起止同时为空 ⇒ 结束选择器不再渲染',
      );
      expect(find.byKey(_kUnscheduled), findsOneWidget, reason: '回到「未排时段」空态');

      // 提醒勾选归零 + 禁用（没有开始时刻就没有提醒时刻）。
      final CheckboxListTile pc = tester.widget<CheckboxListTile>(
        find.byKey(ReminderCheckboxes.pcKey),
      );
      final CheckboxListTile mobile = tester.widget<CheckboxListTile>(
        find.byKey(ReminderCheckboxes.mobileKey),
      );
      expect(pc.value, isFalse, reason: '⊗ ⇒ 提醒勾选归零');
      expect(mobile.value, isFalse, reason: '⊗ ⇒ 提醒勾选归零');
      expect(pc.onChanged, isNull, reason: '没有开始时刻 ⇒ 提醒勾选禁用');

      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final PlanItemDetailResult? result = holder.value;
      expect(result, isNotNull, reason: '窗没交回结果');
      expect(result!.startMinute, isNull, reason: '清时刻 ⇒ 开始为空');
      expect(result.endMinute, isNull, reason: '清时刻 ⇒ 结束同时为空');

      await _teardownTree(tester);
    });

    testWidgets('判据 5 · 没有开始时刻 ⇒ 提醒勾选禁用 + 「未排时段」空态', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedUnscheduled('B96 未排期');
      });

      await _openDialog(tester, harness, row);

      expect(find.byKey(_kUnscheduled), findsOneWidget);
      expect(find.text('未排时段'), findsOneWidget);
      // 没有开始 ⇒ 没有结束可设（结束选择器不渲染）。
      expect(find.byKey(_kEndTime), findsNothing);
      // 提醒勾选禁用（B5 / B79 口径）+ 说明文案在。
      final CheckboxListTile pc = tester.widget<CheckboxListTile>(
        find.byKey(ReminderCheckboxes.pcKey),
      );
      expect(pc.onChanged, isNull, reason: '没有开始时刻 ⇒ 提醒勾选禁用');
      expect(find.byKey(ReminderCheckboxes.disabledHintKey), findsOneWidget);

      await _teardownTree(tester);
    });

    testWidgets('判据 6 · 结束时刻 24:00（1440）⇒ 显示夹成 23:59、模型仍是 1440', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B96 24 点', start: 1425, end: 1440);
      });

      final _ResultHolder holder = await _openDialog(
        tester,
        harness,
        row,
        defaultStart: 1425,
        defaultEnd: 1440,
      );

      // 小时下拉只有 0..23 ⇒ 1440（24:00）在下拉里表达不出来 ⇒ 显示层夹成 1439。
      expect(
        tester.widget<DropdownButton<int>>(_hourOf(_kEndTime)).value,
        23,
        reason: '24:00 的小时在 0..23 的下拉里只能显示成 23',
      );
      expect(tester.widget<DropdownButton<int>>(_minuteOf(_kEndTime)).value, 59);

      // 不动下拉直接保存 ⇒ 模型里仍是 1440（当日最后一格 23:45–24:00）。
      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final PlanItemDetailResult? result = holder.value;
      expect(result, isNotNull, reason: '窗没交回结果');
      expect(result!.startMinute, 1425);
      expect(result.endMinute, 1440, reason: '显示层夹取不许改模型值');

      await _teardownTree(tester);
    });
  });
}
