// packages/core_data/lib/src/calendar_summary.dart

import 'day_stats.dart';

/// 一天在月历格里的摘要（spec §8.1 的三层信息）。
final class CalendarDaySummary {
  /// 创建一天摘要。
  const CalendarDaySummary({
    required this.date,
    this.planDone = 0,
    this.planTotal = 0,
    this.backfilled = 0,
    this.habitDone = 0,
    this.habitTotal = 0,
    this.moodAverage,
    this.moodFailed = false,
    this.reviewDone = false,
    this.future = false,
  });

  /// 日历日。
  final String date;

  /// 当天完成数。
  final int planDone;

  /// 当天计划总数（不含 cancelled）。
  final int planTotal;

  /// 当天已完成条目里**已回填**的条数（`result_note` 去空白后非空）。
  ///
  /// 只在 `planDone > 0` 时有意义：回填的分母是 `planDone`，不是 `planTotal`。
  final int backfilled;

  /// 当天打卡完成数。
  final int habitDone;

  /// 当天应打卡总数。
  final int habitTotal;

  /// 当天心态八维均值（全 NULL 时为 null）。
  final double? moodAverage;

  /// 当天是否「今天没打分」。
  final bool moodFailed;

  /// 当天复盘是否已处理（`good` / `improve` / `learning` 任一非空白）。
  final bool reviewDone;

  /// 是否未来日期（未来只可预排）。
  final bool future;

  /// 当天的四通道统计（唯一口径的入口）。
  ///
  /// 为什么绕这一圈：日历格与当日统计用的是**同四条判定**，两处各写一遍，
  /// 迟早在「回填的分母是 `planDone`」「`0/0` 不算闭合」这类细节上走偏。
  /// 这里把自身字段折成 [DayStats]，判定只留在 `DayStats.channels` 一处。
  ///
  /// 心态段的 `moodDone` = `moodFailed || moodAverage != null`：显式标记了
  /// 「今天没打分」也是一种**已处理**（当天的态度已经表态了），与包层
  /// `computeDayStats` 的 `hasMood` 同一口径。
  DayStats get dayStats => DayStats(
    planTotal: planTotal,
    planDone: planDone,
    backfilled: backfilled,
    reviewDone: reviewDone,
    moodDone: moodFailed || moodAverage != null,
  );

  /// 四通道闭合位（计划 · 回填 · 复盘 · 心态）。
  ///
  /// 判定只有一份：[DayStats.channels]。日历格与当日统计因此不可能各说各话。
  ChannelClosures get channels => dayStats.channels;

  /// 闭合段数（0–4）：脊线四段里有几段填了墨、洗底铺第几档。
  int get closedChannels => channels.count;

  /// 当天是否有任何记录。
  ///
  /// 日历用它区分「有记录但没闭合」（脊线 + 赭石批注线）与「完全未记录」
  /// （空格 + `hairStrong` 描边）。应打卡的习惯也算记录：那是当天**该做**
  /// 的事实，不是空白。
  bool get hasRecords =>
      planTotal > 0 ||
      habitTotal > 0 ||
      backfilled > 0 ||
      reviewDone ||
      moodFailed ||
      moodAverage != null;

  /// 形状徽标（不只靠颜色）。
  ///
  /// `✓` 全完成 · `●` 有未完成 · `○` 完全空白 · `▸` 未来带排期。
  String get badge {
    if (future && planTotal > 0) {
      return '▸';
    }
    if (planTotal == 0 &&
        habitTotal == 0 &&
        moodAverage == null &&
        !moodFailed) {
      return '○';
    }
    if (planTotal > 0 && planDone == planTotal) {
      return '✓';
    }
    return '●';
  }
}

/// 一个月历月的摘要。
final class CalendarMonthSummary {
  /// 创建月度摘要。
  const CalendarMonthSummary({required this.month, required this.days});

  /// 月份 `YYYY-MM`。
  final String month;

  /// 逐日摘要。
  final List<CalendarDaySummary> days;
}