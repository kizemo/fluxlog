/// 参与闭环统计的一条计划条目（只看状态与是否回填）。
final class PlanItemStat {
  /// 创建一条统计输入。
  const PlanItemStat({required this.status, required this.hasResultNote});

  /// 计划状态（`pending` / `done` / `deferred` / `cancelled`）。
  final String status;

  /// 是否已回填（`result_note` 去空白后非空）。
  final bool hasResultNote;
}

/// 四通道闭合位：计划 · 回填 · 复盘 · 心态。
///
/// 为什么收成一个类型而不是四个散装 getter：日历格的脊线要「哪几段闭合了」，
/// 当日闭环统计要「闭了几段」，两处各写一遍判定，就会在「回填的分母是
/// `planDone` 而不是 `planTotal`」「`0/0` 不算 100%」这类细节上走偏。
/// 判定只在这里写一次，两边都从它取位。
final class ChannelClosures {
  /// 创建四通道闭合位。
  const ChannelClosures({
    required this.plan,
    required this.backfill,
    required this.review,
    required this.mood,
  });

  /// 计划段：当天有计划，且全部完成。
  final bool plan;

  /// 回填段：当天有完成条目，且完成的全回填了。
  ///
  /// `planDone == 0` 时**不算**闭合 —— 0/0 不是 100%，与
  /// [DayStats.backfillRate] 的 `null` 口径一致。
  final bool backfill;

  /// 复盘段：`day_log` 的三个复盘字段任一非空白。
  final bool review;

  /// 心态段：八维打过分，或显式标记了「今天没打分」。
  final bool mood;

  /// 按「计划 · 回填 · 复盘 · 心态」的**固定顺序**取四位。
  ///
  /// 顺序即脊线四段的从左到右顺序，界面不得另排。
  List<bool> get bits => <bool>[plan, backfill, review, mood];

  /// 闭合段数（0–4）。
  int get count =>
      (plan ? 1 : 0) +
      (backfill ? 1 : 0) +
      (review ? 1 : 0) +
      (mood ? 1 : 0);

  /// 四段全闭。
  bool get sealed => count == 4;

  /// 一位都没闭（用于「无记录 / 什么都没做」的默认值）。
  static const ChannelClosures none = ChannelClosures(
    plan: false,
    backfill: false,
    review: false,
    mood: false,
  );

  @override
  String toString() =>
      'ChannelClosures(plan: $plan, backfill: $backfill, '
      'review: $review, mood: $mood)';
}

/// 一天的闭环统计（spec §G-1 的**唯一口径实现处**）。
///
/// 口径：
/// - 计划 `x/y`：`y` = 状态非 `cancelled` 的条目数；`x` = `done` 数；
/// - 回填 `m/x`：`m` = `done` 且已回填的条目数；
/// - 复盘 ✓ / 心态 ✓ 由调用方按 `day_log` 字段传入。
final class DayStats {
  /// 创建统计结果。
  const DayStats({
    required this.planTotal,
    required this.planDone,
    required this.backfilled,
    required this.reviewDone,
    required this.moodDone,
  });

  /// 计划分母（不含 cancelled）。
  final int planTotal;

  /// 计划分子（done）。
  final int planDone;

  /// 已回填数。
  final int backfilled;

  /// 复盘是否已处理。
  final bool reviewDone;

  /// 心态是否已处理。
  final bool moodDone;

  /// 未完成数。
  int get planPending => planTotal - planDone;

  /// 四通道闭合位（唯一口径，见 [ChannelClosures]）。
  ChannelClosures get channels => ChannelClosures(
    plan: planTotal > 0 && planDone == planTotal,
    backfill: planDone > 0 && backfilled == planDone,
    review: reviewDone,
    mood: moodDone,
  );

  /// 闭合段数（0–4）。
  int get closedChannels => channels.count;

  /// 回填率；分母为 0 时返回 null（显示 `—`，**不算 100%**）。
  double? get backfillRate {
    if (planDone == 0) {
      return null;
    }
    return backfilled / planDone;
  }
}

/// 计算一天的闭环统计（纯函数，便于单测）。
DayStats computeDayStats({
  required Iterable<PlanItemStat> items,
  required bool hasReview,
  required bool hasMood,
}) {
  var total = 0;
  var done = 0;
  var backfilled = 0;
  for (final item in items) {
    if (item.status == 'cancelled') {
      continue;
    }
    total++;
    if (item.status == 'done') {
      done++;
      if (item.hasResultNote) {
        backfilled++;
      }
    }
  }
  return DayStats(
    planTotal: total,
    planDone: done,
    backfilled: backfilled,
    reviewDone: hasReview,
    moodDone: hasMood,
  );
}
