// apps/desktop/test/b95_clear_time_test.dart
//
// B95 · W2 判别性测试：桌面端「清除时刻」真的落库（D-①）+ 未排期条目不再被
// 静默排到 09:00（D-②）。
//
// 锁六件事（契约：docs/b95-dispatch-w2-desktop-clear-time.md §4）：
//   1. 已排条目在详情窗清掉时刻并保存 ⇒ `planned_start` / `planned_end` 两列
//      变 NULL、**行未被删**（D-①：旧行为是「清完保存，旧值还在」）；
//   2. 未排期条目打开详情窗 ⇒ 显示「未排时段」空态、**不含 09:00**（D-②）；
//   3. 未排期条目不选时间直接保存 ⇒ 仍为未排期（两列保持 NULL、**不落 oplog**）；
//   4. 未排期条目选了时间保存 ⇒ 照常写入所选时刻；
//   5. 桌面侧确实调的是 core_data 的 `clearSchedule` —— oplog payload 带两列的
//      **null**；`reschedule(09:00)` 的 payload 带的是 540 / 570 ⇒ 两者可区分；
//   6. 提醒语义不变：时刻为空 ⇒ 不新建提醒；既有活提醒落墓碑。
//
// 判别力（红样本 ⇒ 对应变红）：
//   · `unscheduled_strip` 改回塞 09:00 落位 ⇒ 判据 2 / 3 红；
//   · 保存分支跳过 `clearSchedule` ⇒ 判据 1 / 5 红。
//
// 判据必须能区分「真落库」与「只是 UI 变空」：所有断言都读**真实库**
// （`plan_item` 的列值 + `oplog` 的 payload），不靠界面截图。
//
// 注意 `Reminder` 在 core_db（drift 表类）与 core_domain（实体）各有一个同名符号，
// 本文件只能给 core_domain 加前缀，不能裸用。
import 'dart:convert';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart' as domain;
import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/time_field.dart';
import 'package:fluxlog/src/widgets/timeline/plan_item_detail_dialog.dart';
import 'package:fluxlog/src/widgets/timeline/plan_item_detail_save.dart';
import 'package:fluxlog/src/widgets/timeline/timeline_store.dart';
import 'package:fluxlog/src/widgets/timeline/unscheduled_strip.dart';

/// 固定「今天」：2026-12-05 是周六。
const String _today = '2026-12-05';

/// 详情窗里的键（与 `plan_item_detail_dialog.dart` 一一对应）。
const ValueKey<String> _kSave = ValueKey<String>('plan-detail-save');
const ValueKey<String> _kClearTime = ValueKey<String>('plan-detail-clear-time');
const ValueKey<String> _kUnscheduled = ValueKey<String>('plan-detail-unscheduled');
// B96 · W2：开始 / 结束两个时刻选择器的稳定锚点。
const ValueKey<String> _kStartTime = ValueKey<String>('plan-detail-start-time');
const ValueKey<String> _kEndTime = ValueKey<String>('plan-detail-end-time');

/// 详情窗返回值的 holder（窗关掉后 Future 才完成 ⇒ 用外部变量接）。
final class _ResultHolder {
  PlanItemDetailResult? value;
}

/// 内存真库 + 真仓储 + 固定「今天」/「选中日」。
final class _Harness {
  _Harness._(this.db, this.repos);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b95-w2-clear-time-test',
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

  /// 计划行的**原始列值**（含墓碑列，绕开 `listByDate` 的软删过滤）。
  ///
  /// 行不存在 ⇒ 抛 `StateError`（「行不许被删」这条判据会直接炸出来）。
  Future<QueryRow> rawPlanRow(String id) async {
    final QueryRow? row = await db
        .customSelect(
          'SELECT id, title, planned_start, planned_end, deleted_at '
          'FROM plan_item WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(id)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw StateError('plan_item $id 不存在');
    }
    return row;
  }

  /// 该计划条目在 oplog 里的记录条数。
  Future<int> oplogCount(String planItemId) async {
    final QueryRow row = await db
        .customSelect(
          "SELECT COUNT(*) AS c FROM oplog WHERE entity_table = 'plan_item' "
          'AND entity_id = ?',
          variables: <Variable<Object>>[Variable<String>(planItemId)],
        )
        .getSingle();
    return row.read<int>('c');
  }

  /// 该计划条目最新一条 upsert 的 payload（字段级 diff 的 JSON）。
  Future<Map<String, Object?>> latestUpsertDiff(String planItemId) async {
    final QueryRow row = await db
        .customSelect(
          "SELECT payload FROM oplog WHERE entity_table = 'plan_item' "
          "AND entity_id = ? AND op = 'upsert' ORDER BY id DESC LIMIT 1",
          variables: <Variable<Object>>[Variable<String>(planItemId)],
        )
        .getSingle();
    return jsonDecode(row.read<String>('payload')) as Map<String, Object?>;
  }

  /// 某条计划行身上的**活动**提醒（墓碑不计）。
  Future<List<domain.Reminder>> remindersOf(String planItemId) {
    return repos.reminder.listForTarget(
      domain.ReminderTargetType.planItem,
      planItemId,
    );
  }

  /// 提醒行的原始列值（含墓碑列）；行不存在 ⇒ 抛 `StateError`。
  Future<QueryRow> rawReminderRow(String planItemId) async {
    final QueryRow? row = await db
        .customSelect(
          'SELECT notify_pc, notify_mobile, deleted_at FROM reminder '
          'WHERE target_id = ? ORDER BY rowid DESC LIMIT 1',
          variables: <Variable<Object>>[Variable<String>(planItemId)],
        )
        .getSingleOrNull();
    if (row == null) {
      throw StateError('reminder $planItemId 不存在');
    }
    return row;
  }
}

/// 等真库 / 动画走完。
///
/// **禁用 `pumpAndSettle`**：未排期带 watch 着 drift 的流，订阅会让
/// `pumpAndSettle` 挂到超时（与 `timeline_plan_detail_test.dart` 同口径）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 撑大画布：小时下拉有 24 项，小画布里菜单要滚动才看得到。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 收尾：拆掉 widget 树并冲掉 drift 流关闭时留下的 pending timer。
///
/// drift 的 `markAsClosed` 在流被取消时挂了一个 timer；不手动拆树，测试体结束时
/// `flutter_test` 会断言「还有 timer 没跑」。与仓库既有测试同口径。
Future<void> _teardownTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// 某个时刻选择器里的小时下拉（B96 · W2：两个 `TimeField` 共用同一组下拉 Key）。
Finder _hourOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.hourKey),
);

/// 某个时刻选择器里的分钟下拉。
Finder _minuteOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.minuteKey),
);

/// 某个时刻选择器自带的清除图标（⊗）。
///
/// B96 · W2：「清除时刻」**按钮**退场后，清除能力由这个 ⊗ 承担。
Finder _clearIconOf(Key fieldKey) => find.descendant(
  of: find.byKey(fieldKey),
  matching: find.byKey(TimeField.clearKey),
);

/// 挂「打开详情窗」的按钮，并交出同一棵树的 `WidgetRef`。
///
/// [holder] 接窗里保存后的返回值 —— 窗的 Future 在关掉后才完成。
Future<WidgetRef> _mountDialogLauncher(
  WidgetTester tester,
  _Harness harness,
  PlanItemData row,
  _ResultHolder holder, {
  required int? defaultStart,
  required int? defaultEnd,
}) async {
  WidgetRef? captured;
  await tester.pumpWidget(
    harness.wrap(
      L10nScope(
        localizations: AppLocalizations.forLanguage(AppLanguage.zh),
        child: MaterialApp(
          theme: AppTheme.light(DensityProfile.comfortable),
          home: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? child) {
              captured = ref;
              return Builder(
                builder: (BuildContext context) => TextButton(
                  onPressed: () async {
                    holder.value = await showPlanItemDetailDialog(
                      context,
                      item: row,
                      todayIso: _today,
                      defaultStart: defaultStart,
                      defaultEnd: defaultEnd,
                    );
                  },
                  child: const Text('open'),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  return captured!;
}

/// 挂「未排期带」（D-② 的真实入口：点芯片 ⇒ 开详情窗）。
Future<void> _mountStrip(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(
    harness.wrap(
      L10nScope(
        localizations: AppLocalizations.forLanguage(AppLanguage.zh),
        child: const MaterialApp(
          home: Scaffold(body: UnscheduledStrip()),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  group('B95 · W2 · D-① 清除时刻落库', () {
    testWidgets('判据 1 · 已排条目：窗内清时刻 + 保存 ⇒ 两列 NULL、行未删', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B95 清除时刻');
      });

      final _ResultHolder holder = _ResultHolder();
      final WidgetRef ref = await _mountDialogLauncher(
        tester,
        harness,
        row,
        holder,
        defaultStart: 540,
        defaultEnd: 570,
      );
      await tester.tap(find.text('open'));
      await _settle(tester);

      // B96 · W2：「清除时刻」**按钮**退场（文案复用既有 l10n getter
      // `todayClearTime` 的按钮整体删掉），清除能力由 `TimeField` 自带的 ⊗ 承担。
      expect(find.byKey(_kClearTime), findsNothing, reason: '「清除时刻」按钮应退场');
      expect(find.text('清除时刻'), findsNothing);
      await tester.ensureVisible(_clearIconOf(_kStartTime));
      await tester.tap(_clearIconOf(_kStartTime));
      await _settle(tester);
      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final PlanItemDetailResult? result = holder.value;
      expect(result, isNotNull, reason: '窗没交回结果');
      expect(result!.startMinute, isNull, reason: '清时刻 ⇒ 开始为空');
      expect(result.endMinute, isNull, reason: '清时刻 ⇒ 结束同时为空');

      await tester.runAsync(() async {
        expect(
          await savePlanItemDetails(
            ref: ref,
            item: row,
            result: result,
            todayIso: _today,
          ),
          isTrue,
        );
      });

      // 真库证据：两列落成 NULL，行仍在、没软删、其它列没动。
      final QueryRow raw =
          (await tester.runAsync(() => harness.rawPlanRow(row.id)))!;
      expect(raw, isNotNull, reason: '行不许被删');
      expect(raw.read<int?>('planned_start'), isNull);
      expect(raw.read<int?>('planned_end'), isNull);
      expect(raw.read<int?>('deleted_at'), isNull, reason: '不许软删');
      expect(raw.read<String>('title'), 'B95 清除时刻', reason: '其它列不许动');
      await _teardownTree(tester);
    });

    testWidgets('判据 5 · 桌面侧走的是 core_data 的 clearSchedule（oplog 带两列 null）', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedScheduled('B95 落库');
      });

      final _ResultHolder holder = _ResultHolder();
      final WidgetRef ref = await _mountDialogLauncher(
        tester,
        harness,
        row,
        holder,
        defaultStart: 540,
        defaultEnd: 570,
      );
      await tester.tap(find.text('open'));
      await _settle(tester);
      // B96 · W2：「清除时刻」按钮已退场 ⇒ 清除能力改由 `TimeField` 自带的 ⊗ 承担。
      await tester.ensureVisible(_clearIconOf(_kStartTime));
      await tester.tap(_clearIconOf(_kStartTime));
      await _settle(tester);
      await tester.tap(find.byKey(_kSave));
      await _settle(tester);
      final PlanItemDetailResult result = holder.value!;

      await tester.runAsync(() async {
        expect(
          await savePlanItemDetails(
            ref: ref,
            item: row,
            result: result,
            todayIso: _today,
          ),
          isTrue,
        );
      });

      // `clearSchedule` 的 oplog 签名：两列显式带 null。
      final Map<String, Object?> diff =
          (await tester.runAsync(() => harness.latestUpsertDiff(row.id)))!;
      expect(diff.containsKey('planned_start'), isTrue);
      expect(diff['planned_start'], isNull);
      expect(diff['planned_end'], isNull);

      // 桌面侧 store 必须**委托**仓储入口（没有自己另写一份 SQL）：
      // 另一条行走 `TimelineStore.clearSchedule`，payload 与仓储入口逐字一致。
      late String otherId;
      await tester.runAsync(() async {
        otherId = (await harness.seedScheduled('B95 委托对照')).id;
        await TimelineStore(harness.repos).clearSchedule(otherId);
      });
      final Map<String, Object?> storeDiff =
          (await tester.runAsync(() => harness.latestUpsertDiff(otherId)))!;
      expect(storeDiff, diff, reason: '桌面侧 store 必须委托仓储的 clearSchedule');

      // 对照：`reschedule` 的 payload 带的是具体分钟数 ⇒ 两条路径可区分。
      late String reschedId;
      await tester.runAsync(() async {
        reschedId = (await harness.seedScheduled('B95 reschedule 对照')).id;
        await TimelineStore(harness.repos).reschedule(
          planItemId: reschedId,
          startMinute: 540,
          endMinute: 570,
        );
      });
      final Map<String, Object?> reschedDiff =
          (await tester.runAsync(() => harness.latestUpsertDiff(reschedId)))!;
      expect(reschedDiff['planned_start'], 540);
      expect(reschedDiff['planned_end'], 570);
      await _teardownTree(tester);
    });
  });

  group('B95 · W2 · D-② 未排期不再回落 09:00', () {
    testWidgets('判据 2 · 未排期条目开详情窗 ⇒ 「未排时段」空态、不含 09:00', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() async {
        await harness.seedUnscheduled('B95 未排期');
      });

      await _mountStrip(tester, harness);
      await tester.tap(find.text('B95 未排期'));
      await _settle(tester);

      // 空态：复用既有 l10n getter `unscheduledStripTitle`（zh「未排时段」）。
      expect(find.byKey(_kUnscheduled), findsOneWidget);
      expect(find.text('未排时段'), findsOneWidget);
      // 任何 09:00 落位都不许出现（步进行只在有开始时刻时渲染）。
      expect(find.text('09:00'), findsNothing);
      expect(find.text('09:30'), findsNothing);
      // 时刻下拉也没有初值。
      expect(
        tester.widget<DropdownButton<int>>(_hourOf(_kStartTime)).value,
        isNull,
        reason: '未排期条目的小时下拉不该有 09:00 初值',
      );
      expect(tester.widget<DropdownButton<int>>(_minuteOf(_kStartTime)).value, isNull);
      // B96 · W2：没有开始时刻 ⇒ 结束选择器整块不渲染（没有开始就没有结束）。
      expect(find.byKey(_kEndTime), findsNothing);
      await _teardownTree(tester);
    });

    testWidgets('判据 3 · 未排期条目不选时间直接保存 ⇒ 仍为未排期、不落 oplog', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedUnscheduled('B95 保持未排期');
      });
      final int before =
          (await tester.runAsync(() => harness.oplogCount(row.id)))!;

      await _mountStrip(tester, harness);
      await tester.tap(find.text('B95 保持未排期'));
      await _settle(tester);
      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final QueryRow raw =
          (await tester.runAsync(() => harness.rawPlanRow(row.id)))!;
      expect(raw, isNotNull);
      expect(raw.read<int?>('planned_start'), isNull, reason: '不该被写成 09:00');
      expect(raw.read<int?>('planned_end'), isNull);
      final int after =
          (await tester.runAsync(() => harness.oplogCount(row.id)))!;
      expect(
        after,
        before,
        reason: '未选时间 ⇒ 不写时刻列、不落 oplog（不许触发 reschedule）',
      );
      await _teardownTree(tester);
    });

    testWidgets('判据 4 · 未排期条目选了时间保存 ⇒ 照常写入所选时刻', (
      tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      late PlanItemData row;
      await tester.runAsync(() async {
        row = await harness.seedUnscheduled('B95 选了时间');
      });

      await _mountStrip(tester, harness);
      await tester.tap(find.text('B95 选了时间'));
      await _settle(tester);

      // 用「小时 + 分钟」下拉选 03:00（菜单顶部 ⇒ 不用滚动）。
      await tester.tap(_hourOf(_kStartTime));
      await _settle(tester);
      await tester.tap(find.text('03').last);
      await _settle(tester);

      await tester.tap(find.byKey(_kSave));
      await _settle(tester);

      final QueryRow raw =
          (await tester.runAsync(() => harness.rawPlanRow(row.id)))!;
      expect(raw, isNotNull);
      expect(raw.read<int?>('planned_start'), 180, reason: '写用户选的时刻');
      expect(raw.read<int?>('planned_end'), 195, reason: '结束 = 开始 + 一格');
      await _teardownTree(tester);
    });
  });

  group('B95 · W2 · 提醒语义不变', () {
    testWidgets('判据 6 · 时刻为空 ⇒ 不新建提醒；既有活提醒落墓碑', (tester) async {
      final _Harness harness = _Harness.create();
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
      final WidgetRef ref = captured!;

      // (a) 未排期条目（本来没有提醒）保存 ⇒ 不凭空造一条。
      late PlanItemData plain;
      await tester.runAsync(() async {
        plain = await harness.seedUnscheduled('B95 无提醒');
        expect(
          await savePlanItemDetails(
            ref: ref,
            item: plain,
            result: const PlanItemDetailResult(
              startMinute: null,
              endMinute: null,
            ),
            todayIso: _today,
          ),
          isTrue,
        );
      });
      expect(
        await tester.runAsync(() => harness.remindersOf(plain.id)),
        isEmpty,
        reason: '时刻为空 ⇒ 不新建提醒',
      );

      // (b) 已排条目有活提醒 ⇒ 清时刻保存后活提醒落墓碑（不是删行）。
      late PlanItemData withReminder;
      await tester.runAsync(() async {
        withReminder = await harness.seedScheduled('B95 有提醒');
        await harness.repos.reminder.upsertForPlanItem(
          planItemId: withReminder.id,
          remindAt: 1764973200000,
          notifyPc: true,
          notifyMobile: false,
        );
      });
      expect(
        await tester.runAsync(() => harness.remindersOf(withReminder.id)),
        hasLength(1),
        reason: '预置条件：有一条活提醒',
      );

      await tester.runAsync(() async {
        expect(
          await savePlanItemDetails(
            ref: ref,
            item: withReminder,
            result: const PlanItemDetailResult(
              startMinute: null,
              endMinute: null,
            ),
            todayIso: _today,
          ),
          isTrue,
        );
      });

      expect(
        await tester.runAsync(() => harness.remindersOf(withReminder.id)),
        isEmpty,
        reason: '既有活提醒必须落墓碑（不再是活动提醒）',
      );
      final QueryRow tomb =
          (await tester.runAsync(() => harness.rawReminderRow(withReminder.id)))!;
      expect(tomb, isNotNull, reason: '提醒行不许被删，只能落墓碑');
      // 既有契约（B5 / B79）：墓碑只写 `deleted_at` / `updated_at` / `rev`，
      // **通道值原样保留** ⇒ 这两条锁的是「提醒语义没被本次改动碰到」。
      expect(tomb.read<int>('notify_pc'), 1, reason: '墓碑不改通道值');
      expect(tomb.read<int>('notify_mobile'), 0, reason: '墓碑不改通道值');
      expect(
        tomb.read<int?>('deleted_at'),
        isNotNull,
        reason: '必须是墓碑（deleted_at 非空）',
      );
      await _teardownTree(tester);
    });
  });
}
