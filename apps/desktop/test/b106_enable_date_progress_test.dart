// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B106「habitProgressProvider 单周进度接启用日期下界」门禁
// =============================================================================
// 契约：docs\b106-plan.md §3 口径 D1–D4 + §5 测试清单 T1–T5。
//
// 口径（唯一夹法，仅周口径）：
//
//   start = max(monday, enableDate)
//   start > sunday（monday + 6）⇒ done = 0（不抛错）
//   total 恒为 query.target；日口径不夹启用日期
//
// 判别性（红样本）：
//   · 周口径不夹启用日期 ⇒ T1 红（11-09 的打卡也被计入，done == 2）；
//   · 启用日早于或等于周一时错误丢数据 / 返回 0（例如把下界夹成启用日或
//     在 start <= monday 时直接归零）⇒ T2 红；
//   · 启用日晚于周日时抛错 / 回退到未夹起点 ⇒ T3 红；
//   · 分母被改成 done 或固定值 ⇒ T4 红；
//   · 日口径误夹启用日期 ⇒ T5 红（启用日晚于当日时 done 变 0）。
//
// 确定性：today 固定 `2026-11-11`（周三）；启用日期**显式**落 settings KV
// （不靠派生默认值），免得随库内容漂移。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/habit_manager_page.dart';
import 'package:fluxlog/src/providers.dart';

/// 固定「今天」= 2026-11-11（周三）。
/// 所在周 = `2026-11-09`（周一）.. `2026-11-15`（周日）。
const String _today = '2026-11-11';

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos, this.db);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b106-enable-date-progress',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
      ],
    );
    // `addTearDown` 按 LIFO 执行 ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(container, repos, db);
  }

  /// **显式**落启用日期（`settings` KV）。不落它的话，启用日期会退化成
  /// 「库里的最早内容日」，断言就随夹具漂移了。
  Future<void> setEnableDate(String date) =>
      repos.settings.set(settingsKeyEnableDate, date);

  /// 落一条习惯（周 / 日频次按参数写库）。
  Future<String> addHabit(
    String name, {
    HabitFrequencyUnit? unit,
    int? times,
  }) {
    return repos.habit.createHabit(
      name: name,
      frequencyUnit: unit,
      frequencyTimes: times,
      startDate: '2026-10-01',
    );
  }

  /// 落一次「已完成」打卡。
  Future<void> checkin(String habitId, String date) =>
      repos.habit.upsertCheckin(habitId: habitId, date: date);

  /// 读单习惯进度（周口径 / 日口径由 [unit] 决定）。
  Future<HabitProgress> progress({
    required String habitId,
    required HabitFrequencyUnit unit,
    required int times,
    String date = _today,
  }) {
    return container.read(
      habitProgressProvider(
        HabitProgressQuery(
          habitId: habitId,
          date: date,
          unitCode: unit.code,
          times: times,
        ),
      ).future,
    );
  }
}

void main() {
  group('B106 habitProgressProvider 周口径接启用日期下界', () {
    test('T1 · 周中启用：周一/周二的打卡不计入，仅启用日起计入', () async {
      final _Harness harness = _Harness.create();
      await harness.setEnableDate('2026-11-11'); // 周三（周中）
      final String habitId = await harness.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 3,
      );
      await harness.checkin(habitId, '2026-11-09'); // 启用日期**之前**
      await harness.checkin(habitId, '2026-11-11'); // 启用日期当天

      final HabitProgress progress = await harness.progress(
        habitId: habitId,
        unit: HabitFrequencyUnit.week,
        times: 3,
      );

      expect(progress.done, 1, reason: '11-09 的打卡必须被启用日期夹掉');
      expect(progress.total, 3);
      expect(progress.weekly, isTrue);
    });

    test('T2 · 启用日早于或等于周一：与不夹时一致，不丢数据', () async {
      // 子例 1：启用日 2026-11-02 早于本周周一 2026-11-09 ⇒ start 仍取周一。
      final _Harness harness = _Harness.create();
      await harness.setEnableDate('2026-11-02');
      final String habitId = await harness.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 3,
      );
      await harness.checkin(habitId, '2026-11-09');
      await harness.checkin(habitId, '2026-11-11');

      final HabitProgress progress = await harness.progress(
        habitId: habitId,
        unit: HabitFrequencyUnit.week,
        times: 3,
      );

      expect(progress.done, 2, reason: '启用日早于周一 ⇒ 本周两笔都计入');
      expect(progress.total, 3);
      expect(progress.weekly, isTrue);

      // 子例 2（边界）：启用日恰好等于本周周一 2026-11-09 ⇒ 两笔都计入。
      final _Harness onMonday = _Harness.create();
      await onMonday.setEnableDate('2026-11-09');
      final String habitId2 = await onMonday.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 3,
      );
      await onMonday.checkin(habitId2, '2026-11-09');
      await onMonday.checkin(habitId2, '2026-11-11');

      final HabitProgress progress2 = await onMonday.progress(
        habitId: habitId2,
        unit: HabitFrequencyUnit.week,
        times: 3,
      );

      expect(progress2.done, 2, reason: '启用日等于周一 ⇒ 周一与周三两笔都计入');
      expect(progress2.total, 3);
      expect(progress2.weekly, isTrue);
    });

    test('T3 · 启用日晚于周日：done == 0 且不抛错', () async {
      final _Harness harness = _Harness.create();
      // 本周 = 2026-11-09..2026-11-15；启用日 11-16 晚于周日。
      await harness.setEnableDate('2026-11-16');
      final String habitId = await harness.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 4,
      );
      await harness.checkin(habitId, '2026-11-09');
      await harness.checkin(habitId, '2026-11-11');

      // 若抛异常（而不是返回 0），测试直接红 —— 不需要额外断言。
      final HabitProgress progress = await harness.progress(
        habitId: habitId,
        unit: HabitFrequencyUnit.week,
        times: 4,
      );

      expect(progress.done, 0);
      expect(progress.total, 4);
      expect(progress.weekly, isTrue);
    });

    test('T4 · 分母不变：任意启用日期下 total 恒等于 query.target', () async {
      // 夹到周中（有计入）+ 晚于周日（无计入）两种启用日期都要保持分母。
      final _Harness midWeek = _Harness.create();
      await midWeek.setEnableDate('2026-11-11');
      final String habitA = await midWeek.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 3,
      );
      await midWeek.checkin(habitA, '2026-11-09');
      await midWeek.checkin(habitA, '2026-11-11');
      final HabitProgress clamped = await midWeek.progress(
        habitId: habitA,
        unit: HabitFrequencyUnit.week,
        times: 3,
      );
      expect(clamped.total, 3);
      expect(clamped.done, 1);
      expect(clamped.weekly, isTrue);

      final _Harness afterWeek = _Harness.create();
      await afterWeek.setEnableDate('2026-11-16');
      final String habitB = await afterWeek.addHabit(
        '晨跑',
        unit: HabitFrequencyUnit.week,
        times: 7,
      );
      await afterWeek.checkin(habitB, '2026-11-11');
      final HabitProgress outOfWeek = await afterWeek.progress(
        habitId: habitB,
        unit: HabitFrequencyUnit.week,
        times: 7,
      );
      expect(outOfWeek.total, 7, reason: '只裁计数区间起点，不改用户每周目标');
      expect(outOfWeek.done, 0);
      expect(outOfWeek.weekly, isTrue);
    });

    test('T5 · 日口径不受 enable_date 影响（不夹启用日期）', () async {
      // 子例 1：启用日 = 当日 2026-11-11 ⇒ 当日打卡 done == 1。
      final _Harness sameDay = _Harness.create();
      await sameDay.setEnableDate('2026-11-11');
      final String habitA = await sameDay.addHabit(
        '晨读',
        unit: HabitFrequencyUnit.day,
        times: 2,
      );
      await sameDay.checkin(habitA, _today);
      final HabitProgress dailySameDay = await sameDay.progress(
        habitId: habitA,
        unit: HabitFrequencyUnit.day,
        times: 2,
      );
      expect(dailySameDay.done, 1);
      expect(dailySameDay.total, 2);
      expect(dailySameDay.weekly, isFalse);

      // 子例 2：启用日晚于当日（11-16 > 11-11）⇒ 日口径仍不夹，done == 1。
      final _Harness later = _Harness.create();
      await later.setEnableDate('2026-11-16');
      final String habitB = await later.addHabit(
        '晨读',
        unit: HabitFrequencyUnit.day,
        times: 2,
      );
      await later.checkin(habitB, _today);
      final HabitProgress dailyClamped = await later.progress(
        habitId: habitB,
        unit: HabitFrequencyUnit.day,
        times: 2,
      );
      expect(dailyClamped.done, 1, reason: '日口径为单日实时完成度，不夹启用日期');
      expect(dailyClamped.total, 2);
      expect(dailyClamped.weekly, isFalse);
    });
  });
}
