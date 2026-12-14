// packages/core_data/test/calendar_summary_test.dart
import 'package:core_data/core_data.dart';
import 'package:test/test.dart';

void main() {
  test('徽标按形状区分：全完成 ✓ / 有未完成 ● / 全空 ○ / 未来预排 ▸', () {
    expect(const CalendarDaySummary(date: '2026-11-07').badge, '○');
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        planDone: 3,
        planTotal: 3,
      ).badge,
      '✓',
    );
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        planDone: 2,
        planTotal: 3,
      ).badge,
      '●',
    );
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        planDone: 0,
        planTotal: 2,
        future: true,
      ).badge,
      '▸',
    );
  });

  test('未来预排徽标优先于完成态', () {
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        planDone: 3,
        planTotal: 3,
        future: true,
      ).badge,
      '▸',
    );
  });

  // 日历格的四段脊线 / 四档洗底全看这组派生字段；它们必须与 `DayStats`
  // 走同一份判定（`ChannelClosures`），否则「格子上闭了 3 段」和「当日统计说
  // 闭了 2 段」会同时出现在界面上。
  test('四通道闭合位：与 DayStats 同口径（含 0/0 不算闭合）', () {
    // 计划满 + 全回填 + 复盘 + 心态 ⇒ 四段全闭。
    const sealed = CalendarDaySummary(
      date: '2026-11-07',
      planDone: 2,
      planTotal: 2,
      backfilled: 2,
      reviewDone: true,
      moodAverage: 3.5,
    );
    expect(sealed.channels.bits, <bool>[true, true, true, true]);
    expect(sealed.closedChannels, 4);
    expect(sealed.channels.sealed, isTrue);

    // 有计划没做完 ⇒ 计划/回填两段都不闭；心态只靠「没打分」也算一段。
    const partial = CalendarDaySummary(
      date: '2026-11-07',
      planDone: 1,
      planTotal: 3,
      backfilled: 0,
      moodFailed: true,
    );
    expect(partial.channels.bits, <bool>[false, false, false, true]);
    expect(partial.closedChannels, 1);

    // 什么都没做 ⇒ 0 段。`planDone == 0` 时回填位不算闭合（0/0 不是 100%）。
    const empty = CalendarDaySummary(date: '2026-11-07');
    expect(empty.closedChannels, 0);
    expect(empty.channels.bits, everyElement(isFalse));
    expect(empty.hasRecords, isFalse);

    // 对照：`DayStats` 算出来的同一天必须给出同样的四位。
    final stats = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'done', hasResultNote: true),
      ],
      hasReview: true,
      hasMood: true,
    );
    expect(stats.channels.bits, sealed.channels.bits);
    expect(stats.closedChannels, sealed.closedChannels);
  });

  test('hasRecords：有任何一侧记录就算「有记录」，全空才叫未记录', () {
    expect(const CalendarDaySummary(date: '2026-11-07').hasRecords, isFalse);
    // 排了计划（哪怕一件没做）。
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        planTotal: 1,
      ).hasRecords,
      isTrue,
    );
    // 只有应打卡习惯。
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        habitTotal: 1,
      ).hasRecords,
      isTrue,
    );
    // 只写了复盘。
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        reviewDone: true,
      ).hasRecords,
      isTrue,
    );
    // 只标了「今天没打分」。
    expect(
      const CalendarDaySummary(
        date: '2026-11-07',
        moodFailed: true,
      ).hasRecords,
      isTrue,
    );
  });

  test('新增字段全部可选带默认值，既有调用点不需要改动', () {
    const summary = CalendarDaySummary(
      date: '2026-11-07',
      planDone: 1,
      planTotal: 2,
    );
    expect(summary.backfilled, 0);
    expect(summary.reviewDone, isFalse);
    // 徽标语义保持原样（只停止在日历里渲染它，不删不改）。
    expect(summary.badge, '●');
  });

  // 四通道判定现在只有一份：`channels` 必须**就是** `dayStats.channels`，
  // 不是另写一遍的同义判定。否则日历格与当日统计迟早在「回填分母」这类
  // 细节上走偏，而界面上看不出是谁错了。
  test('dayStats 是四通道判定的唯一来源：channels 与它逐位一致', () {
    const partial = CalendarDaySummary(
      date: '2026-11-07',
      planDone: 1,
      planTotal: 3,
      backfilled: 1,
      reviewDone: true,
    );
    expect(partial.dayStats.channels.bits, partial.channels.bits);
    // 计划没做完 ⇒ 计划段不闭；完成的那条已回填 ⇒ 回填段闭；复盘已处理 ⇒ 闭。
    expect(partial.channels.bits, <bool>[false, true, true, false]);

    // 心态段：打过分或显式「今天没打分」都算已处理；两样都没有才算没处理。
    expect(
      const CalendarDaySummary(date: '2026-11-07', moodFailed: true)
          .dayStats
          .moodDone,
      isTrue,
    );
    expect(
      const CalendarDaySummary(date: '2026-11-07', moodAverage: 3.5)
          .dayStats
          .moodDone,
      isTrue,
    );
    expect(
      const CalendarDaySummary(date: '2026-11-07').dayStats.moodDone,
      isFalse,
    );
  });
}