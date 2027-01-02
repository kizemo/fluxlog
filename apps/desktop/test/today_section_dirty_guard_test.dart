// apps/desktop/test/today_section_dirty_guard_test.dart
//
// 今日页「离开即空写」缺陷的判别性回归测试：`ReviewSection` /
// `MoodSection` 只在内容真的偏离库里的基线时才落库
// （`handoff-p3-closeout` §3）。
//
// 每条都在真 in-memory 库上数 `oplog` / `day_log.rev` /
// `sync_state.lamport`，不靠界面状态冒充落库证据：
//   A. 预置内容只读打开再离开 ⇒ `day_log` 一条 oplog 都不多、rev / lamport 不变；
//   B. 改一个字后不等到 700ms 防抖就离开 ⇒ `dispose()` 补写恰好 1 次（不丢字）；
//   C. 防抖到点只在有改动时写 1 次；改回基线后一次仓储都不调；
//      写成功后基线更新，再等一轮防抖或卸载都不重复写；
//   D. 切换到另一条日志 ⇒ 旧日志的脏改动按旧 id 冲掉（不丢字），
//      新日志不被旧值污染（一列都不写）。
import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/widgets/mood_section.dart';
import 'package:fluxlog/src/widgets/review_section.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _otherDay = '2026-11-10';

final AppLocalizations _t = AppLocalizations.forLanguage(AppLanguage.zh);

const ValueKey<String> _kNextAction = ValueKey<String>('mood-next-action');
const ValueKey<String> _kClearAll = ValueKey<String>('mood-clear-all');
const ValueKey<String> _kScore7 = ValueKey<String>(
  'mood-dim-fulfillment-score-7',
);

final class _Harness {
  _Harness._(this.db, this.repos, this.container);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;

  static _Harness create({Stream<DayLogData?>? feed}) {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'dirty-guard-test',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((ref) => _today),
        appLocalizationsProvider.overrideWithValue(_t),
        if (feed != null) dayLogProvider.overrideWith((ref) => feed),
      ],
    );
    // LIFO ⇒ 先 dispose 容器、再 db.close。
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(db, repos, container);
  }

  /// `oplog` 里 `entity_table = 'day_log'` 的条数（= day_log 写次数）。
  Future<int> dayLogOplogCount() async {
    final List<OplogData> rows = await db.select(db.oplog).get();
    return rows.where((OplogData row) => row.entityTable == 'day_log').length;
  }

  /// `oplog` 里 `day_log` 的最新一条。
  Future<OplogData?> latestDayLogOplog() async {
    final List<OplogData> rows = await db.select(db.oplog).get();
    OplogData? latest;
    for (final OplogData row in rows) {
      if (row.entityTable != 'day_log') {
        continue;
      }
      if (latest == null || row.id > latest.id) {
        latest = row;
      }
    }
    return latest;
  }

  /// `sync_state.key = 'lamport'` 的当前值；还没写过 oplog 时为 0。
  Future<int> lamport() async {
    final List<SyncStateData> rows = await db.select(db.syncState).get();
    for (final SyncStateData row in rows) {
      if (row.key == 'lamport') {
        return int.tryParse(row.value) ?? 0;
      }
    }
    return 0;
  }

  Future<DayLogData?> read(String date) => repos.dayLog.findByDate(date);
}

/// 撑宽测试面：心态维度行是横排、复盘是三段输入框。
void _useSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来（禁用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

Future<void> _mount(
  WidgetTester tester,
  ProviderContainer container,
  Widget child,
) {
  return tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: l10nScope(
        MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
}

/// 卸掉界面，给 `dispose()` 里那次 `unawaited` 补写留出完成时间。
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pump();
}

void main() {
  testWidgets('复盘：预置内容只读打开再离开，day_log 一条 oplog 都不多',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      final DayLogData row = await h.repos.dayLog.ensureByDate(_today);
      await h.repos.dayLog.saveReview(
        row.id,
        const ReviewDraft(
          learning: '旧学习',
          good: '旧做得好',
          improve: '旧待改进',
          controllable: '旧可控',
          uncontrollable: '旧不可控',
        ),
      );
      seeded = (await h.repos.dayLog.findByDate(_today))!;
    });
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await _mount(tester, h.container, const ReviewSection());
    await _settle(tester);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '旧学习',
      reason: '必须真的 _seed 过，否则证明不了「只读打开」',
    );
    // 挂载本身不写。
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);
    expect((await tester.runAsync(h.lamport))!, lamportBefore);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);
    expect((await tester.runAsync(h.lamport))!, lamportBefore);
    final DayLogData? after = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(after!.rev, seeded.rev);
    expect(after.learning, '旧学习');
    expect(after.good, '旧做得好');
    expect(after.improve, '旧待改进');
    expect(after.controllable, '旧可控');
    expect(after.uncontrollable, '旧不可控');
  });

  testWidgets('心态：预置内容只读打开再离开，day_log 一条 oplog 都不多',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      final DayLogData row = await h.repos.dayLog.ensureByDate(_today);
      await h.repos.dayLog.saveMood(
        row.id,
        const MoodSummary(
          scores: <MoodDimension, int>{
            MoodDimension.diligent: 9,
            MoodDimension.fast: 6,
            MoodDimension.optimistic: 4,
          },
          failed: false,
          note: '旧备注',
        ),
        nextAction: '旧改进点',
      );
      seeded = (await h.repos.dayLog.findByDate(_today))!;
    });
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await _mount(tester, h.container, const MoodSection());
    await _settle(tester);
    expect(find.byKey(_kNextAction), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_kNextAction)).controller!.text,
      '旧改进点',
    );
    // diligent → 效率主存列、fast → 效率佐证列、optimistic → 积极心态主存列
    // ⇒ 新 5 维里评了 2 维。
    expect(find.text('已评 2/5 维'), findsOneWidget);
    // 挂载本身不写。
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);
    expect((await tester.runAsync(h.lamport))!, lamportBefore);
    final DayLogData? after = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(after!.rev, seeded.rev);
    expect(after.mood1, 9);
    expect(after.nextAction, '旧改进点');
    expect(after.moodNote, '旧备注');
  });

  testWidgets('复盘：改一个字后不等防抖就离开，dispose 恰好补写 1 次',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      seeded = await h.repos.dayLog.ensureByDate(_today);
    });
    await _mount(tester, h.container, const ReviewSection());
    await _settle(tester);
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await tester.enterText(find.byType(TextField).first, '离开前写的一个字');
    await tester.pump();
    // 不等 700ms 防抖：直接卸载。
    await _unmount(tester);

    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);
    final DayLogData? after = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(after!.learning, '离开前写的一个字');
    expect(after.rev, seeded.rev + 1);
  });

  testWidgets('心态：改一个字后不等防抖就离开，dispose 恰好补写 1 次',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      seeded = await h.repos.dayLog.ensureByDate(_today);
    });
    await _mount(tester, h.container, const MoodSection());
    await _settle(tester);
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await tester.enterText(find.byKey(_kNextAction), '离开前写的改进点');
    await tester.pump();
    await _unmount(tester);

    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);
    final DayLogData? after = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(after!.nextAction, '离开前写的改进点');
    expect(after.rev, seeded.rev + 1);
  });

  testWidgets('复盘：防抖只在有改动时写 1 次；改回基线不写、写后再卸载不重复写',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      final DayLogData row = await h.repos.dayLog.ensureByDate(_today);
      await h.repos.dayLog.saveReview(
        row.id,
        const ReviewDraft(learning: '原文'),
      );
      seeded = (await h.repos.dayLog.findByDate(_today))!;
    });
    await _mount(tester, h.container, const ReviewSection());
    await _settle(tester);
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await tester.enterText(find.byType(TextField).first, '原文改了');
    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    final DayLogData? afterWrite = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(afterWrite!.learning, '原文改了');
    expect(afterWrite.rev, seeded.rev + 1);

    // 写成功后基线已更新：再等一轮防抖不重复写。
    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);

    // 改一下又改回基线值：防抖到点仍与基线一致 ⇒ 一次仓储都不调。
    await tester.enterText(find.byType(TextField).first, '又改了一下');
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '原文改了');
    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);

    // 卸载（基线一致）也不补写。
    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);
  });

  testWidgets('心态：打分后防抖到点写 1 次，写成功后再等或卸载都不重复写',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      seeded = await h.repos.dayLog.ensureByDate(_today);
    });
    await _mount(tester, h.container, const MoodSection());
    await _settle(tester);
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await tester.tap(find.byKey(_kScore7));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);

    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    final DayLogData? afterWrite = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(afterWrite!.mood3, 7);
    expect(afterWrite.rev, seeded.rev + 1);

    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);
  });

  testWidgets('心态：打分后清回原值，防抖到点一次仓储都不调',
      (WidgetTester tester) async {
    _useSurface(tester);
    final _Harness h = _Harness.create();
    late DayLogData seeded;
    await tester.runAsync(() async {
      seeded = await h.repos.dayLog.ensureByDate(_today);
    });
    await _mount(tester, h.container, const MoodSection());
    await _settle(tester);
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    await tester.tap(find.byKey(_kScore7));
    await tester.pump();
    // 清除全部：回到「一维都没评」的初始基线。
    await tester.tap(find.byKey(_kClearAll));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await _settle(tester);

    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);
    expect((await tester.runAsync(h.lamport))!, lamportBefore);
    final DayLogData? after = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    expect(after!.mood3, isNull);
    expect(after.rev, seeded.rev);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore);
  });

  testWidgets('复盘：切换日志时旧日志的脏改动按旧 id 冲掉，新日志不被旧值污染',
      (WidgetTester tester) async {
    _useSurface(tester);
    final StreamController<DayLogData?> feed = StreamController<DayLogData?>();
    addTearDown(feed.close);
    final _Harness h = _Harness.create(feed: feed.stream);
    late DayLogData logA;
    late DayLogData logB;
    await tester.runAsync(() async {
      logA = await h.repos.dayLog.ensureByDate(_today);
      logB = await h.repos.dayLog.ensureByDate(_otherDay);
    });
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    feed.add(logA);
    await _mount(tester, h.container, const ReviewSection());
    await _settle(tester);

    await tester.enterText(find.byType(TextField).first, '只属于日志A');
    await tester.pump();
    // 防抖还没到点就切到日志 B。
    feed.add(logB);
    await _settle(tester);

    final DayLogData? afterA = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    final DayLogData? afterB = await tester.runAsync<DayLogData?>(
      () => h.read(_otherDay),
    );
    expect(afterA!.learning, '只属于日志A', reason: '旧日志的改动不许丢');
    expect(afterA.rev, logA.rev + 1);
    expect(afterB!.learning, '', reason: '旧日志的值不许写进新日志');
    expect(afterB.rev, logB.rev, reason: '新日志没改过 ⇒ 一列都不写');
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '',
      reason: '输入框必须回填新日志的内容（空），旧值不能留在里面',
    );

    final int oplogAfter = (await tester.runAsync(h.dayLogOplogCount))!;
    final OplogData latest = (await tester.runAsync(
      () async => (await h.latestDayLogOplog())!,
    ))!;
    expect(oplogAfter, oplogBefore + 1, reason: '只允许给旧日志补写一条');
    expect(latest.entityId, logA.id);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    final DayLogData? finalB = await tester.runAsync<DayLogData?>(
      () => h.read(_otherDay),
    );
    expect(finalB!.rev, logB.rev);
  });

  testWidgets('心态：切换日志时旧日志的脏改动按旧 id 冲掉，新日志不被旧值污染',
      (WidgetTester tester) async {
    _useSurface(tester);
    final StreamController<DayLogData?> feed = StreamController<DayLogData?>();
    addTearDown(feed.close);
    final _Harness h = _Harness.create(feed: feed.stream);
    late DayLogData logA;
    late DayLogData logB;
    await tester.runAsync(() async {
      logA = await h.repos.dayLog.ensureByDate(_today);
      logB = await h.repos.dayLog.ensureByDate(_otherDay);
    });
    final int oplogBefore = (await tester.runAsync(h.dayLogOplogCount))!;
    final int lamportBefore = (await tester.runAsync(h.lamport))!;

    feed.add(logA);
    await _mount(tester, h.container, const MoodSection());
    await _settle(tester);

    await tester.enterText(find.byKey(_kNextAction), '只属于日志A的改进');
    await tester.pump();
    feed.add(logB);
    await _settle(tester);

    final DayLogData? afterA = await tester.runAsync<DayLogData?>(
      () => h.read(_today),
    );
    final DayLogData? afterB = await tester.runAsync<DayLogData?>(
      () => h.read(_otherDay),
    );
    expect(afterA!.nextAction, '只属于日志A的改进');
    expect(afterA.rev, logA.rev + 1);
    expect(afterB!.nextAction, '', reason: '旧日志的值不许写进新日志');
    expect(afterB.rev, logB.rev, reason: '新日志没改过 ⇒ 一列都不写');
    expect(
      tester.widget<TextField>(find.byKey(_kNextAction)).controller!.text,
      '',
    );

    final int oplogAfter = (await tester.runAsync(h.dayLogOplogCount))!;
    final OplogData latest = (await tester.runAsync(
      () async => (await h.latestDayLogOplog())!,
    ))!;
    expect(oplogAfter, oplogBefore + 1);
    expect(latest.entityId, logA.id);
    expect((await tester.runAsync(h.lamport))!, lamportBefore + 1);

    await _unmount(tester);
    expect((await tester.runAsync(h.dayLogOplogCount))!, oplogBefore + 1);
    final DayLogData? finalB = await tester.runAsync<DayLogData?>(
      () => h.read(_otherDay),
    );
    expect(finalB!.rev, logB.rev);
  });
}
