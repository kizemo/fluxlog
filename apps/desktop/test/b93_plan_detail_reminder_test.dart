// apps/desktop/test/b93_plan_detail_reminder_test.dart
//
// B93-W2 判别性测试：详情窗「时刻下拉 + 提醒开关」的落库链路（契约 §3 B4/B5）。
//
// 锁五件事：
//  1. 勾 PC ⇒ `reminder` 表落 `notify_pc = 1` / `notify_mobile = 0`；
//  2. 清空时刻 ⇒ **两列落成 NULL**（B95 · W2 起仓储有了 `clearSchedule` 入口，
//     B93 当时「不写 `planned_start`」正是 D-① 缺陷本身），既有活提醒落墓碑
//     （活动提醒列表里不再有它；通道值按既有契约原样保留）；
//  3. 未来日 ⇒ 回填（`result_note`）不落库，但排期照落；
//  4. 今天 ⇒ 回填落库；时刻变化 ⇒ `planned_start` 跟着走；
//  5. 详情窗真的用上了 `TimeField`，且 `initialReminder` 回填成 PC 勾选。
//
// 判别性样本：把 `_syncReminder` 的调用删掉 ⇒ 用例 1 红；把 `start == null` 的
// 墓碑分支删掉 ⇒ 用例 2 红；把 `savePlanItemDetails` 里 `todayIso` 的比较去掉 ⇒
// 用例 3 红；详情窗不传 `initialReminder` ⇒ 用例 5 红。
//
// 注意 `Reminder` 在 core_db（drift 表类）与 core_domain（实体）各有一个同名符号，
// 本文件只能给 core_domain 加前缀，不能裸用。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart' as domain;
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
import 'package:fluxlog/src/widgets/timeline/plan_item_detail_save.dart';

/// 固定「今天」：2026-12-05 是周六。
const String _today = '2026-12-05';

/// 固定「明天」：用来验「未来日不落回填」。
const String _tomorrow = '2026-12-06';

final class _Harness {
  _Harness._(this.db, this.repos);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b93-w2-plan-detail-test',
    );
    addTearDown(db.close);
    return _Harness._(db, repos);
  }

  /// 库 / 仓储 / 固定「今天」三层 override（与 b90 同口径）。
  ///
  /// 不写 `List<Override>` 显式类型：`Override` 在不同 riverpod 版本里的导出路径
  /// 不一样，让字面量自己推断更稳。
  ProviderScope wrap(Widget child) {
    final overrides = [
      databaseProvider.overrideWithValue(db),
      repositoriesProvider.overrideWithValue(repos),
      todayProvider.overrideWithValue(_today),
    ];
    return ProviderScope(overrides: overrides, child: child);
  }

  /// 造一条有时刻的计划行，并回读成 drift 行（`savePlanItemDetails` 要的就是它）。
  Future<PlanItemData> seed(
    String title, {
    String date = _today,
    int start = 540,
    int end = 570,
  }) async {
    await repos.planItem.createScheduled(
      date: date,
      title: title,
      plannedStart: start,
      plannedEnd: end,
    );
    final List<PlanItemData> rows = await repos.planItem.listByDate(date);
    return rows.firstWhere((PlanItemData row) => row.title == title);
  }

  /// 回读某一行（落库断言用）。
  Future<PlanItemData> reload(String id, {String date = _today}) async {
    final List<PlanItemData> rows = await repos.planItem.listByDate(date);
    return rows.firstWhere((PlanItemData row) => row.id == id);
  }

  /// 某条计划行身上的提醒。
  Future<List<domain.Reminder>> remindersOf(String planItemId) {
    return repos.reminder.listForTarget(
      domain.ReminderTargetType.planItem,
      planItemId,
    );
  }
}

/// 抠一个 `WidgetRef` 出来 —— `savePlanItemDetails` 的形参就是它。
Future<WidgetRef> _pumpRef(WidgetTester tester, _Harness harness) async {
  WidgetRef? captured;
  await tester.pumpWidget(
    harness.wrap(
      MaterialApp(
        home: Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? child) {
            captured = ref;
            return const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
  return captured!;
}

void main() {
  group('B93-W2 · savePlanItemDetails', () {
    testWidgets('勾 PC ⇒ reminder 落库 notify_pc=1 / notify_mobile=0', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      final WidgetRef ref = await _pumpRef(tester, harness);

      await tester.runAsync(() async {
        final PlanItemData row = await harness.seed('B93 提醒');
        final bool saved = await savePlanItemDetails(
          ref: ref,
          item: row,
          result: const PlanItemDetailResult(
            startMinute: 540,
            endMinute: 570,
            title: 'B93 提醒',
            notifyPc: true,
          ),
          todayIso: _today,
        );
        expect(saved, isTrue);

        final List<domain.Reminder> rows = await harness.remindersOf(row.id);
        expect(rows, hasLength(1));
        expect(rows.first.notifyPc, isTrue);
        expect(rows.first.notifyMobile, isFalse);
      });
    });

    testWidgets('清空时刻 ⇒ 两列落成 NULL，既有活提醒落墓碑', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      final WidgetRef ref = await _pumpRef(tester, harness);

      await tester.runAsync(() async {
        final PlanItemData row = await harness.seed('B93 清空');
        await savePlanItemDetails(
          ref: ref,
          item: row,
          result: const PlanItemDetailResult(
            startMinute: 540,
            endMinute: 570,
            notifyPc: true,
          ),
          todayIso: _today,
        );

        final bool saved = await savePlanItemDetails(
          ref: ref,
          item: row,
          result: const PlanItemDetailResult(startMinute: null, endMinute: 570),
          todayIso: _today,
        );
        expect(saved, isTrue);

        // B95 · W2：仓储有了 `clearSchedule` 入口 ⇒ 清空时刻真的把两列写成
        // NULL（行仍在），不再是「旧值原地不动」。
        final PlanItemData after = await harness.reload(row.id);
        expect(after.plannedStart, isNull);
        expect(after.plannedEnd, isNull);
        expect(after.id, row.id, reason: '清除时刻不许删行');

        final List<domain.Reminder> rows = await harness.remindersOf(row.id);
        expect(
          rows.where(
            (domain.Reminder r) => r.notifyPc || r.notifyMobile,
          ),
          isEmpty,
        );
      });
    });

    testWidgets('未来日 ⇒ 回填不落库但排期照落；今天 ⇒ 回填落库', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      final WidgetRef ref = await _pumpRef(tester, harness);

      await tester.runAsync(() async {
        final PlanItemData future = await harness.seed(
          'B93 未来',
          date: _tomorrow,
        );
        await savePlanItemDetails(
          ref: ref,
          item: future,
          result: const PlanItemDetailResult(
            startMinute: 600,
            endMinute: 630,
            resultNote: '未来日不该写',
          ),
          todayIso: _today,
        );
        final PlanItemData futureAfter = await harness.reload(
          future.id,
          date: _tomorrow,
        );
        expect(futureAfter.resultNote, isEmpty);
        expect(futureAfter.plannedStart, 600);

        final PlanItemData row = await harness.seed('B93 今天');
        await savePlanItemDetails(
          ref: ref,
          item: row,
          result: const PlanItemDetailResult(
            startMinute: 660,
            endMinute: 690,
            resultNote: '今天写完了',
          ),
          todayIso: _today,
        );
        final PlanItemData after = await harness.reload(row.id);
        expect(after.resultNote, '今天写完了');
        expect(after.plannedStart, 660);
      });
    });
  });

  group('B93-W2 · 详情窗接线', () {
    testWidgets('时刻用 TimeField；initialReminder 回填成 PC 勾选', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seed('B93 详情');
      });

      PlanItemDetailResult? result;
      await tester.pumpWidget(
        harness.wrap(
          L10nScope(
            localizations: AppLocalizations.forLanguage(AppLanguage.zh),
            child: MaterialApp(
              theme: AppTheme.light(DensityProfile.comfortable),
              home: Builder(
                builder: (BuildContext context) => TextButton(
                  onPressed: () async {
                    result = await showPlanItemDetailDialog(
                      context,
                      item: row,
                      todayIso: _today,
                      defaultStart: 540,
                      defaultEnd: 570,
                      initialReminder: const ReminderSelection(notifyPc: true),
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
      await tester.pumpAndSettle();

      // B96 · W2：开始 / 结束两个时刻选择器都是 `TimeField`（各带小时 + 分钟下拉）。
      expect(find.byType(TimeField), findsNWidgets(2));
      final CheckboxListTile pc = tester.widget<CheckboxListTile>(
        find.byKey(ReminderCheckboxes.pcKey),
      );
      final CheckboxListTile mobile = tester.widget<CheckboxListTile>(
        find.byKey(ReminderCheckboxes.mobileKey),
      );
      expect(pc.value, isTrue);
      expect(mobile.value, isFalse);
      // 有位选过时刻 ⇒ 勾选框可用（不是禁用态）。
      expect(pc.onChanged, isNotNull);

      expect(result, isNull);
    });
  });
}
