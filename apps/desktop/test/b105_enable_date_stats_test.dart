// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B105「统计侧接启用日期下界」门禁（判据 S1–S5；S6 = 既有套件全绿）
// =============================================================================
// 契约：docs\b105-plan.md §3.2（唯一夹法）+ §5 判据 S1–S6。
//
// 夹法（唯一一条，两处共用）：
//
//   effectiveStart = max(区间起点, enableDate)
//   effectiveStart > 区间终点 ⇒ 空集（不抛错、不回退到未夹的起点）
//
// 判别性（红样本）：
//   · 不夹下界 ⇒ S1 红（区间查询仍返回启用日期之前的打卡）；
//   · 夹过头（取 min 而不是 max）⇒ S2 红（启用日期早于区间起点时丢数据）；
//   · 启用日期晚于今天时抛错 / 回退到未夹的起点 ⇒ S3 红；
//   · 折线图不收缩横轴（仍按 rangeDays 分桶）⇒ S4 红（桶数与归一化位置都不对）；
//   · 默认参数被改坏 ⇒ S5 红（既有 b42 / b43 用例同时转红）。
//
// 确定性：日期全部写死；「今天」用被测代码同一套 `todayProvider` 注入；
// 启用日期**显式**落 `settings` KV（不靠派生默认值），免得随库内容漂移。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/habit_manager_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/habits/habit_completion_chart.dart';

import 'l10n_harness.dart';

/// 固定「今天」。区间天数 30 ⇒ 区间起点 = `2026-10-11`。
const String _today = '2026-11-09';

/// 30 天档的区间起点（`today - 29`）。
const String _rangeStart = '2026-10-11';

/// 测试用色板（一枚就够，折线只需要有色可取）。
const List<Color> _palette = <Color>[Color(0xFF8C5A2B)];

/// 内存真库 + 真仓储 + 固定今天。
final class _Harness {
  _Harness._(this.container, this.repos, this.db);

  final ProviderContainer container;
  final FluxLogRepositories repos;
  final FluxLogDatabase db;

  static _Harness create() {
    final db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'b105-enable-date-stats');
    final container = ProviderContainer(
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

  /// 落一条习惯（无频次 ⇒ 折线图按**日**分桶）。
  Future<String> addHabit(String name) =>
      repos.habit.createHabit(name: name, startDate: '2026-10-01');

  /// 落一次「已完成」打卡。
  Future<void> checkin(String habitId, String date) =>
      repos.habit.upsertCheckin(habitId: habitId, date: date);
}

/// 折线序列里取某条习惯的线。
HabitChartSeries _lineOf(List<HabitChartSeries> series, String habitId) =>
    series.firstWhere(
      (HabitChartSeries line) => line.habitId == habitId,
      orElse: () => throw StateError('缺少习惯 $habitId 的折线'),
    );

/// 序列里所有桶的合计值。
double _total(List<double> values) =>
    values.fold<double>(0, (double a, double b) => a + b);

/// 等真库流回来；刻意不用 `pumpAndSettle`（加载动画可能永不静止）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 收尾：卸掉界面放掉 drift 流订阅，避免 tearDown 撞 pending timer。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

void main() {
  group('B105 统计侧接启用日期下界', () {
    test('S1 · 区间查询结果不含启用日期之前的打卡', () async {
      final _Harness harness = _Harness.create();
      await harness.setEnableDate('2026-11-05');
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, '2026-11-03'); // 启用日期**之前**
      await harness.checkin(habitId, '2026-11-05'); // 启用日期当天
      await harness.checkin(habitId, _today); // 今天

      final List<HabitCheckinData> rows = await harness.container.read(
        habitManagerRangeCheckinsProvider(30).future,
      );

      expect(
        rows.map((HabitCheckinData row) => row.date).toList(),
        <String>['2026-11-05', _today],
        reason: '启用日期之前的打卡必须被夹掉',
      );
      expect(
        rows.every(
          (HabitCheckinData row) => row.date.compareTo('2026-11-05') >= 0,
        ),
        isTrue,
        reason: '返回集里不得有早于启用日期的行',
      );
    });

    test('S2 · 启用日期早于区间起点 ⇒ 与不夹的结果一致（不夹过头）', () async {
      final _Harness harness = _Harness.create();
      // 区间起点是 2026-10-11 ⇒ 启用日期取更早的一天，不该夹掉任何一行。
      await harness.setEnableDate('2026-10-01');
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, '2026-10-12');
      await harness.checkin(habitId, _today);

      final List<HabitCheckinData> clamped = await harness.container.read(
        habitManagerRangeCheckinsProvider(30).future,
      );
      // 「不夹」的基准 = 直接查整个区间。
      final List<HabitCheckinData> unclamped = await harness.repos.habit
          .listCheckinsRange(_rangeStart, _today);

      expect(
        clamped.map((HabitCheckinData row) => row.date).toList(),
        unclamped.map((HabitCheckinData row) => row.date).toList(),
        reason: '启用日期早于区间起点时，返回集必须与不夹时逐行相同',
      );
      expect(clamped, hasLength(2));
    });

    test('S3 · 启用日期晚于今天 ⇒ 空列表，且不抛异常', () async {
      final _Harness harness = _Harness.create();
      await harness.setEnableDate('2026-11-20'); // 晚于今天
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, _today);

      // 这里若抛异常（而不是返回空集），测试会直接红 —— 不需要额外断言。
      final List<HabitCheckinData> rows = await harness.container.read(
        habitManagerRangeCheckinsProvider(30).future,
      );

      expect(rows, isEmpty, reason: '启用日期晚于今天 ⇒ 空集');
    });

    test('S4 · 折线图按启用日期收缩横轴：起点 = 启用日期、桶数 = 生效天数、旧打卡不计入', () async {
      final _Harness harness = _Harness.create();
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, '2026-11-02'); // 启用日期**之前**
      await harness.checkin(habitId, '2026-11-07'); // 生效区间内

      final List<HabitData> habits = await harness.repos.habit.listActive();
      final List<HabitCheckinData> checkins = await harness.repos.habit
          .listCheckinsRange(_rangeStart, _today);

      final List<HabitChartSeries> series = buildHabitChartSeries(
        habits: habits,
        checkins: checkins,
        rangeDays: 30,
        endDate: _today,
        palette: _palette,
        startDate: '2026-11-05',
      );

      final HabitChartSeries line = _lineOf(series, habitId);
      // 生效区间 2026-11-05..2026-11-09 = 5 天（含两端）⇒ 5 个日桶。
      expect(line.values, hasLength(5));
      expect(line.positions, hasLength(5));
      expect(line.positions.first, 0, reason: '横轴起点 = 生效区间首日');
      expect(line.positions.last, 1, reason: '归一化分母 = 生效天数 - 1');
      expect(line.values[0], 0, reason: '11-05 那天没有打卡');
      expect(line.values[2], 1, reason: '11-07 落在第三个桶');
      expect(
        _total(line.values),
        1,
        reason: '启用日期之前的打卡不计入任何桶',
      );
    });

    test('S5 · 不传 startDate ⇒ 行为与 B104 逐字一致（原区间 30 个桶）', () async {
      final _Harness harness = _Harness.create();
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, '2026-11-02');
      await harness.checkin(habitId, '2026-11-07');

      final List<HabitData> habits = await harness.repos.habit.listActive();
      final List<HabitCheckinData> checkins = await harness.repos.habit
          .listCheckinsRange(_rangeStart, _today);

      final List<HabitChartSeries> series = buildHabitChartSeries(
        habits: habits,
        checkins: checkins,
        rangeDays: 30,
        endDate: _today,
        palette: _palette,
      );
      final HabitChartSeries line = _lineOf(series, habitId);

      expect(line.values, hasLength(30), reason: '不传 startDate ⇒ 原区间天数');
      expect(line.positions.first, 0);
      expect(line.positions.last, 1);
      // 11-02 在原区间内（起点 2026-10-11）⇒ 下标 22。
      expect(line.values[22], 1);
      expect(line.positions[22], closeTo(22 / 29, 1e-9));

      // 显式传 `null` 与不传必须完全一致。
      final List<HabitChartSeries> explicitNull = buildHabitChartSeries(
        habits: habits,
        checkins: checkins,
        rangeDays: 30,
        endDate: _today,
        palette: _palette,
        startDate: null,
      );
      expect(explicitNull.single.values, line.values);
      expect(explicitNull.single.positions, line.positions);
    });
  });

  group('B105 页面接线', () {
    testWidgets('W1 · 横轴标签 = 生效起点，数据下界与之一致', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _Harness harness = _Harness.create();
      await harness.setEnableDate('2026-11-05');
      final String habitId = await harness.addHabit('晨跑');
      await harness.checkin(habitId, '2026-11-02'); // 启用日期**之前**
      await harness.checkin(habitId, '2026-11-07'); // 生效区间内

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: l10nScope(
            MaterialApp(
              theme: AppTheme.light(DensityProfile.comfortable),
              home: const Scaffold(body: HabitManagerPage()),
            ),
          ),
        ),
      );
      await _settle(tester);

      final HabitCompletionChart chart = tester.widget<HabitCompletionChart>(
        find.byType(HabitCompletionChart),
      );
      expect(
        chart.startDate,
        '2026-11-05',
        reason: '轴标签必须是生效起点（否则与桶对不上）',
      );
      expect(chart.endDate, _today);
      expect(chart.series, hasLength(1));
      expect(
        chart.series.single.values,
        hasLength(5),
        reason: '生效区间 2026-11-05..2026-11-09 = 5 天 ⇒ 5 个桶',
      );
      expect(chart.series.single.values[2], 1);
      expect(
        _total(chart.series.single.values),
        1,
        reason: '启用日期之前的打卡不进桶',
      );

      await _flushTimers(tester);
    });
  });
}
