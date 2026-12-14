import 'package:core_data/core_data.dart';
import 'package:test/test.dart';

void main() {
  test('cancelled 不计入分母，deferred 计入', () {
    final stats = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'done', hasResultNote: false),
        PlanItemStat(status: 'pending', hasResultNote: false),
        PlanItemStat(status: 'cancelled', hasResultNote: false),
      ],
      hasReview: false,
      hasMood: false,
    );
    expect(stats.planTotal, 3);
    expect(stats.planDone, 2);
    expect(stats.backfilled, 1);
    expect(stats.planPending, 1);
  });

  test('x=0 时回填率为 null（显示 —，不算 100%）', () {
    final stats = computeDayStats(
      items: const <PlanItemStat>[],
      hasReview: false,
      hasMood: false,
    );
    expect(stats.backfillRate, isNull);
  });

  // 四通道闭合位：日历格脊线与当日统计共用同一组判定。本用例**故意**把四条
  // 判定在测试侧再复述一遍（而不是调实现），这样口径一改就先红。
  test('四通道闭合数与计划/回填/复盘/心态四条判定逐条一致', () {
    int expected({
      required int total,
      required int done,
      required int backfilled,
      required bool review,
      required bool mood,
    }) {
      var n = 0;
      if (total > 0 && done == total) {
        n++;
      }
      if (done > 0 && backfilled == done) {
        n++;
      }
      if (review) {
        n++;
      }
      if (mood) {
        n++;
      }
      return n;
    }

    // 计划两条完成且都回填 + 复盘 + 心态 ⇒ 四位全闭。
    final sealed = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'done', hasResultNote: true),
      ],
      hasReview: true,
      hasMood: true,
    );
    expect(sealed.closedChannels, 4);
    expect(sealed.channels.bits, <bool>[true, true, true, true]);
    expect(sealed.channels.sealed, isTrue);

    // 完成但一条没回填 ⇒ 只有「计划」位。
    final planOnly = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: false),
        PlanItemStat(status: 'done', hasResultNote: false),
      ],
      hasReview: false,
      hasMood: false,
    );
    expect(planOnly.closedChannels, 1);
    expect(planOnly.channels.bits, <bool>[true, false, false, false]);
    expect(planOnly.channels.sealed, isFalse);

    // 完成一条没回填？不 —— 这里完成的一条**已经**回填了，所以「回填」段自
    // 己闭合，与「计划」段有没有做满无关：一段只回答一件事。计划段不闭
    //（1/2），加上复盘 ⇒ 闭 2 段。
    final partial = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'pending', hasResultNote: false),
      ],
      hasReview: true,
      hasMood: false,
    );
    expect(partial.closedChannels, 2);
    expect(partial.channels.bits, <bool>[false, true, true, false]);

    // 空日 ⇒ 0 位；`done == 0` 时回填位不算闭合（0/0 不是 100%）。
    final empty = computeDayStats(
      items: const <PlanItemStat>[],
      hasReview: false,
      hasMood: false,
    );
    expect(empty.closedChannels, 0);
    expect(empty.channels.bits, <bool>[false, false, false, false]);

    // 只有心态有记录 ⇒ 仍是 1 位，且只落在第 4 位。
    final moodOnly = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'cancelled', hasResultNote: false),
      ],
      hasReview: false,
      hasMood: true,
    );
    expect(moodOnly.closedChannels, 1);
    expect(moodOnly.channels.bits, <bool>[false, false, false, true]);

    // 逐条与测试侧复述对齐（防止上面只钉了 5 个孤立点）。
    for (final stats in <DayStats>[
      sealed,
      planOnly,
      partial,
      empty,
      moodOnly,
    ]) {
      expect(
        stats.closedChannels,
        expected(
          total: stats.planTotal,
          done: stats.planDone,
          backfilled: stats.backfilled,
          review: stats.reviewDone,
          mood: stats.moodDone,
        ),
        reason: '判定与 closedChannels 走偏：$stats',
      );
    }
  });

  test('回填率 = backfilled / planDone', () {
    final stats = computeDayStats(
      items: const <PlanItemStat>[
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'done', hasResultNote: true),
        PlanItemStat(status: 'done', hasResultNote: false),
        PlanItemStat(status: 'done', hasResultNote: false),
      ],
      hasReview: true,
      hasMood: true,
    );
    expect(stats.backfillRate, 0.5);
    expect(stats.reviewDone, isTrue);
    expect(stats.moodDone, isTrue);
  });
}
