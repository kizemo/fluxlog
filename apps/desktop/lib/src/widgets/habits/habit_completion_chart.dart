import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/spacing_tokens.dart';

// 自绘折线图（B41 初版 / B42-B2 改口径）。零新依赖：只用 `CustomPainter`。
//
// 口径（B42 / C3）：
//   - 纵轴 = **时间桶内完成次数**（不是连续值，也不是完成率）；
//   - 横轴 = 时间桶，**桶宽由每条习惯自己的频次单位决定**：
//       `frequencyUnit == week` ⇒ 7 天一个桶（周一起点）；
//       日频 / 月频 / 未设频次 ⇒ 1 天一个桶（`null` 与 `month` 退化为「日」口径）；
//   - 桶内把打卡 `value` 求和（只算 `status == done`），`>= frequencyTimes` 记达标；
//   - 标记颜色区分**达标 / 未达标**；
//   - 图例（习惯名 + 分桶单位 + 达标图例）在**图的上方**。
//
// 折线图**不做**插值平滑：桶是离散区间，折线只表达「趋势」。

/// 图高（含上下留白）。
const double _chartHeight = 132;

/// 端点标记半径。
const double _markerRadius = 2.6;

/// 折线线宽。
const double _lineWidth = 1.6;

/// 横向网格线条数（不含基线）。
const int _gridRows = 4;

/// 「7 天」档的上界：不超过它按**天**分桶（`habitChartBucketDays` 兼容口径）。
const int _dailyRangeDays = 7;

/// 「30 天」档的上界：不超过它按**周**分桶（`habitChartBucketDays` 兼容口径）。
const int _weeklyRangeDays = 30;

/// 周桶天数。
const int _weeklyBucketDays = 7;

/// 月桶天数（`habitChartBucketDays` 兼容口径）。
const int _monthlyBucketDays = 30;

/// 一条折线：一个习惯在**它自己的时间桶**里的完成次数。
class HabitChartSeries {
  /// 创建折线。
  const HabitChartSeries({
    required this.habitId,
    required this.label,
    required this.color,
    required this.dashed,
    required this.values,
    this.positions = const <double>[],
    this.met = const <bool>[],
    this.bucketDays = 1,
    this.target = 1,
  });

  /// 习惯 id（测试与 key 用）。
  final String habitId;

  /// 图例文案（习惯名）。
  final String label;

  /// 在册语义色。
  final Color color;

  /// 是否画虚线（同一组色板里区分更多习惯）。
  final bool dashed;

  /// 每个时间桶的完成次数。
  final List<double> values;

  /// 每个桶中心在时间轴上的归一化位置：`0` = 区间首日，`1` = 区间末日。
  final List<double> positions;

  /// 每个桶是否达标（长度与 [values] 相同）。
  final List<bool> met;

  /// 该习惯的桶宽（天）：周频 `7`，其余 `1`。
  final int bucketDays;

  /// 该习惯的达标阈值（`HabitData.frequencyTimes`，缺省 / 非法值取 1）。
  final int target;

  /// 是否周桶。
  bool get weekly => bucketDays == _weeklyBucketDays;

  /// 该习惯的达标次数是否至少一个桶达成。
  bool get anyMet => met.any((bool value) => value);
}

/// 横轴每个桶覆盖的天数（B41 兼容口径，按**整页**判一次）。
///
/// B42 起折线图已改为**逐习惯**决定桶宽（见 [buildHabitChartSeries]），本函数
/// 只为不打断既有调用方与测试而保留。
///
/// - `rangeDays ≤ 7`：每 1 天一个桶；
/// - `rangeDays ≤ 30`：每 7 天一个桶；
/// - 90 天档：默认仍按周；只有**在册习惯全是月频**时降到 30 天桶。
int habitChartBucketDays(int rangeDays, {bool monthlyOnly = false}) {
  if (rangeDays <= _dailyRangeDays) {
    return 1;
  }
  if (monthlyOnly && rangeDays > _weeklyRangeDays) {
    return _monthlyBucketDays;
  }
  return _weeklyBucketDays;
}

/// 把「习惯 + 区间内打卡」折成折线序列。
///
/// [endDate] 为区间末日（含），[rangeDays] 为区间长度（含两端）。
/// 只统计 `status == done` 的打卡 —— `skip` / `failed` 不是完成。
///
/// 桶宽逐习惯决定：周频 ⇒ 7 天（周一起点），其余 ⇒ 1 天。跨桶宽的序列用
/// [HabitChartSeries.positions] 落到同一条归一化时间轴上，画笔不需要知道桶宽。
///
/// [habitId] 非空时**只画这一条**（B43 / C4：图谱按习惯分开，切到哪个只看哪个）；
/// 传 `null` 与既有调用完全一致（全部习惯叠加）。
///
/// B105：可选的 [startDate]（= 启用日期）把区间**下界**夹住：
/// 生效区间 = `[max(endDate-(rangeDays-1), startDate), endDate]`；
/// 横轴起点 = 生效区间首日，桶数 = 生效区间天数（含两端），归一化分母随之
/// 改成「生效天数 - 1」，**启用日期之前的打卡不计入任何桶**。
/// [startDate] 为 `null` ⇒ 行为与 B104 **逐字一致**（既有调用方与测试不受影响）；
/// `startDate > endDate` ⇒ 返回**空序列**（不抛错、不回退到未夹的起点）。
List<HabitChartSeries> buildHabitChartSeries({
  required List<HabitData> habits,
  required List<HabitCheckinData> checkins,
  required int rangeDays,
  required String endDate,
  required List<Color> palette,
  String? habitId,
  String? startDate,
}) {
  final List<HabitData> selected = habitId == null
      ? habits
      : habits
            .where((HabitData habit) => habit.id == habitId)
            .toList(growable: false);
  if (selected.isEmpty || palette.isEmpty || rangeDays <= 0) {
    return const <HabitChartSeries>[];
  }

  // B105：启用日期夹住区间下界。日期比较用**字符串比较**
  // （`YYYY-MM-DD` 定长 ⇒ 字典序 = 时间序），不解析成 `DateTime` 再格式化。
  //
  //   生效区间 = `[max(区间起点, startDate), endDate]`
  //
  // `startDate == null` ⇒ 生效区间 = 原区间 ⇒ 与 B104 逐字一致。
  final String rangeStart = _shiftDate(endDate, -(rangeDays - 1));
  final String effectiveStart = startDate == null
      ? rangeStart
      : (rangeStart.compareTo(startDate) >= 0 ? rangeStart : startDate);
  if (effectiveStart.compareTo(endDate) > 0) {
    // 生效区间为空（启用日期晚于末日）⇒ 空序列，不抛错、不回退。
    return const <HabitChartSeries>[];
  }

  // 生效区间内的日期（升序）→ 距**生效首日**的偏移（0 基），插入顺序即时间序。
  final List<String> effectiveDates = <String>[
    for (var offset = 0; offset < rangeDays; offset++)
      _shiftDate(endDate, -(rangeDays - 1 - offset)),
  ];
  effectiveDates.removeWhere(
    (String date) => date.compareTo(effectiveStart) < 0,
  );
  final int effectiveDays = effectiveDates.length;
  final Map<String, int> offsetOfDate = <String, int>{
    for (var index = 0; index < effectiveDates.length; index++)
      effectiveDates[index]: index,
  };

  // 每习惯每天完成的次数（只算 done；`value` 缺省 1）。
  final Map<String, Map<String, double>> doneByHabit = <String, Map<String, double>>{
    for (final HabitData habit in selected) habit.id: <String, double>{},
  };
  for (final HabitCheckinData checkin in checkins) {
    if (checkin.status != CheckinStatus.done.code) {
      continue;
    }
    final Map<String, double>? byDate = doneByHabit[checkin.habitId];
    if (byDate == null) {
      continue;
    }
    // `habit_checkin.value` 是 `REAL NOT NULL DEFAULT 1`（drift 生成类型为
    // 非空 double）⇒ 这里不需要 `?? 1` 兜底。
    byDate[checkin.date] = (byDate[checkin.date] ?? 0) + checkin.value;
  }

  final List<HabitChartSeries> series = <HabitChartSeries>[];
  for (var index = 0; index < selected.length; index++) {
    final HabitData habit = selected[index];
    final HabitFrequencyUnit? unit = HabitFrequencyUnit.fromCode(
      habit.frequencyUnit,
    );
    // 只有周频按周切；`day` / `month` / 未设频次一律退化为「日」。
    final bool weekly = unit == HabitFrequencyUnit.week;
    final int bucketDays = weekly ? _weeklyBucketDays : 1;
    final int rawTarget = habit.frequencyTimes ?? 1;
    final int target = rawTarget < 1 ? 1 : rawTarget;
    final Map<String, double> byDate =
        doneByHabit[habit.id] ?? const <String, double>{};

    // 桶键 → 累计值；同时记下桶在区间内的偏移范围（用来算桶中心）。
    final Map<String, double> bucketValues = <String, double>{};
    final Map<String, int> bucketFirst = <String, int>{};
    final Map<String, int> bucketLast = <String, int>{};
    for (final MapEntry<String, int> entry in offsetOfDate.entries) {
      final String date = entry.key;
      final int offset = entry.value;
      final String key = weekly ? _weekStartOf(date) : date;
      bucketValues[key] = (bucketValues[key] ?? 0) + (byDate[date] ?? 0);
      final int? first = bucketFirst[key];
      if (first == null || offset < first) {
        bucketFirst[key] = offset;
      }
      final int? last = bucketLast[key];
      if (last == null || offset > last) {
        bucketLast[key] = offset;
      }
    }

    final List<String> keys = bucketValues.keys.toList()
      ..sort(
        (String a, String b) =>
            (bucketFirst[a] ?? 0).compareTo(bucketFirst[b] ?? 0),
      );
    final List<double> values = <double>[];
    final List<bool> met = <bool>[];
    final List<double> positions = <double>[];
    for (final String key in keys) {
      final double value = bucketValues[key] ?? 0;
      values.add(value);
      met.add(value >= target);
      final double center =
          ((bucketFirst[key] ?? 0) + (bucketLast[key] ?? 0)) / 2;
      positions.add(effectiveDays > 1 ? center / (effectiveDays - 1) : 0.5);
    }

    series.add(
      HabitChartSeries(
        habitId: habit.id,
        label: habit.name,
        color: palette[index % palette.length],
        dashed: index.isOdd,
        values: List<double>.unmodifiable(values),
        positions: List<double>.unmodifiable(positions),
        met: List<bool>.unmodifiable(met),
        bucketDays: bucketDays,
        target: target,
      ),
    );
  }
  return List<HabitChartSeries>.unmodifiable(series);
}

/// 习惯记录折线图（图例在上方）。
class HabitCompletionChart extends StatelessWidget {
  /// 创建折线图。
  const HabitCompletionChart({
    required this.series,
    required this.startDate,
    required this.endDate,
    required this.l10n,
    super.key,
  });

  /// 折线序列；空 ⇒ 渲染空态。
  final List<HabitChartSeries> series;

  /// 区间首日（含）。
  final String startDate;

  /// 区间末日（含）。
  final String endDate;

  /// 文案。
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    if (series.isEmpty) {
      return Text(
        l10n.habitManagerChartEmpty,
        key: const ValueKey<String>('habit-chart-empty'),
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          height: 1.5,
          color: t.meta,
        ),
      );
    }
    final double maxValue = series
        .expand((HabitChartSeries line) => line.values)
        .fold<double>(0, (double a, double b) => a > b ? a : b);
    final double axisMax = maxValue < 1 ? 1 : maxValue;
    return Column(
      key: const ValueKey<String>('habit-chart'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 图例在**图的上方**（B42 / C3）：习惯名 + 分桶单位 + 达标图例。
        Wrap(
          key: const ValueKey<String>('habit-chart-legend'),
          spacing: SpacingTokens.snugWide,
          runSpacing: SpacingTokens.fine,
          children: <Widget>[
            for (final HabitChartSeries line in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 14,
                    height: _lineWidth,
                    color: line.color,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    line.label,
                    style: TextStyle(
                      fontFamily: AppFonts.body,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs11,
                      height: 1.4,
                      color: t.ink2,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    line.weekly
                        ? l10n.habitManagerChartUnitWeek
                        : l10n.habitManagerChartUnitDay,
                    key: ValueKey<String>('habit-chart-legend-unit-${line.habitId}'),
                    style: TextStyle(
                      fontFamily: AppFonts.mono,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs10,
                      height: 1.4,
                      color: t.faint,
                    ),
                  ),
                ],
              ),
            _markerLegend(t.accent, l10n.habitManagerChartMet, 'met'),
            _markerLegend(t.faint, l10n.habitManagerChartUnmet, 'unmet'),
          ],
        ),
        const SizedBox(height: SpacingTokens.sm),
        SizedBox(
          height: _chartHeight,
          child: CustomPaint(
            key: const ValueKey<String>('habit-chart-plot'),
            painter: _HabitLinePainter(
              series: series,
              axisMax: axisMax,
              gridColor: t.hairSoft,
              axisColor: t.hair,
              metColor: t.accent,
              unmetColor: t.faint,
            ),
          ),
        ),
        const SizedBox(height: SpacingTokens.fine),
        Row(
          children: <Widget>[
            Text(_axisLabel(startDate), style: _axisStyle(t)),
            const Spacer(),
            Text(_axisLabel(endDate), style: _axisStyle(t)),
          ],
        ),
      ],
    );
  }

  /// 达标 / 未达标的标记图例项。
  Widget _markerLegend(Color color, String label, String id) {
    return Row(
      key: ValueKey<String>('habit-chart-legend-$id'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: _markerRadius * 2,
          height: _markerRadius * 2,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: AppFonts.fs11, height: 1.4),
        ),
      ],
    );
  }

  TextStyle _axisStyle(ThemeTokens t) => TextStyle(
        fontFamily: AppFonts.mono,
        fontFamilyFallback: AppFonts.bodyFallback,
        fontSize: AppFonts.fs10,
        height: 1.4,
        color: t.faint,
      );

  /// `2026-12-02` ⇒ `12-02`（横轴端点只留月日）。
  String _axisLabel(String date) =>
      date.length >= 10 ? date.substring(5) : date;
}

/// 折线画笔：网格 + 基线 + 折线 + 端点标记（达标 / 未达标两色）。
class _HabitLinePainter extends CustomPainter {
  const _HabitLinePainter({
    required this.series,
    required this.axisMax,
    required this.gridColor,
    required this.axisColor,
    required this.metColor,
    required this.unmetColor,
  });

  final List<HabitChartSeries> series;
  final double axisMax;
  final Color gridColor;
  final Color axisColor;
  final Color metColor;
  final Color unmetColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double left = _markerRadius;
    final double right = size.width - _markerRadius;
    final double top = _markerRadius;
    final double bottom = size.height - _markerRadius;
    final double width = right - left;
    final double height = bottom - top;
    if (width <= 0 || height <= 0) {
      return;
    }

    final Paint grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var row = 0; row <= _gridRows; row++) {
      final double y = top + height * row / _gridRows;
      canvas.drawLine(Offset(left, y), Offset(right, y), grid);
    }
    canvas.drawLine(
      Offset(left, bottom),
      Offset(right, bottom),
      Paint()
        ..color = axisColor
        ..strokeWidth = 1,
    );

    for (final HabitChartSeries line in series) {
      final List<Offset> points = _pointsOf(line, left, width, top, height);
      if (points.isEmpty) {
        continue;
      }
      final Paint stroke = Paint()
        ..color = line.color
        ..strokeWidth = _lineWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      if (line.dashed) {
        for (var i = 0; i + 1 < points.length; i++) {
          canvas.drawLine(points[i], points[i + 1], stroke);
        }
      } else if (points.length > 1) {
        final Path path = Path()..moveTo(points.first.dx, points.first.dy);
        for (final Offset point in points.skip(1)) {
          path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path, stroke);
      }
      for (var i = 0; i < points.length; i++) {
        final bool done = i < line.met.length && line.met[i];
        final Paint mark = Paint()..color = done ? metColor : unmetColor;
        if (line.dashed) {
          canvas.drawRect(
            Rect.fromCenter(
              center: points[i],
              width: _markerRadius * 2,
              height: _markerRadius * 2,
            ),
            mark,
          );
        } else {
          canvas.drawCircle(points[i], _markerRadius, mark);
        }
      }
    }
  }

  List<Offset> _pointsOf(
    HabitChartSeries line,
    double left,
    double width,
    double top,
    double height,
  ) {
    final List<double> values = line.values;
    if (values.isEmpty) {
      return const <Offset>[];
    }
    final bool hasPositions = line.positions.length == values.length;
    return <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          left +
              width *
                  (hasPositions
                      ? line.positions[i]
                      : (values.length > 1 ? i / (values.length - 1) : 0.5)),
          top + height - (values[i] / axisMax) * height,
        ),
    ];
  }

  @override
  bool shouldRepaint(_HabitLinePainter oldDelegate) => true;
}

/// `2026-12-02` 平移 [days] 天；解析失败时原样返回。
String _shiftDate(String date, int days) {
  final DateTime? parsed = DateTime.tryParse(date);
  if (parsed == null) {
    return date;
  }
  final DateTime shifted = DateTime(
    parsed.year,
    parsed.month,
    parsed.day + days,
  );
  final String month = shifted.month.toString().padLeft(2, '0');
  final String day = shifted.day.toString().padLeft(2, '0');
  return '${shifted.year.toString().padLeft(4, '0')}-$month-$day';
}

/// 所在周的周一（周桶起点）；解析失败时原样返回。
String _weekStartOf(String date) {
  final DateTime? parsed = DateTime.tryParse(date);
  if (parsed == null) {
    return date;
  }
  return _shiftDate(date, -(parsed.weekday - 1));
}