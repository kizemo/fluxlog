// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B95 W1「清除时刻」仓储入口（PlanItemRepository.clearSchedule）
// =============================================================================
// 背景：桌面端详情窗里「清除时刻」保存后**不落库** —— 仓储没有把
// `planned_start` / `planned_end` 写回 NULL 的入口（`TimelineStore.reschedule`
// 两参都非空），于是用户在详情窗清掉时刻后保存，两列仍保留旧值，
// 「清除时刻」等于无效。根因在数据层，本轮补这个入口。
//
// 盯四件事（契约：docs/b95-dispatch-w1-core-clear-schedule.md §3）：
//   1. 两列同时清成 NULL，**行仍在**（不删、不软删），其它列不动；
//   2. 行不存在 ⇒ 抛 `StateError`；
//   3. 两列已是 NULL 再调一次 ⇒ **幂等**（不写库、不落 oplog）；
//   4. 正常清除**确实产生 oplog 记录**（同步侧要收得到）。
//
// 判别性（红样本 ⇒ 对应变红）：
//   · 只清 `planned_start`、不清 `planned_end` ⇒ 判据 1 红；
//   · 直接改行、不走 oplog ⇒ 判据 4 红；
//   · 去掉「两列已 NULL 就直接返回」的守卫 ⇒ 判据 3 红。
// =============================================================================

import 'dart:convert';

import 'package:core_data/core_data.dart';
// `core_db` 也导出同名 `Todo` / `Reminder`（drift 表类），这里要的是
// `core_domain` 的实体，故把表类藏起来，避免裸用时歧义。
import 'package:core_db/core_db.dart' hide Reminder, Todo;
import 'package:core_domain/core_domain.dart';
import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:test/test.dart';

const String _device = 'dev-b95-w1';

/// 「今天」取真实当天（与 `plan_item_detail_test.dart` 同口径）。
final String _today = today();

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: _device);
  });

  tearDown(() async {
    await db.close();
  });

  /// 某天的全部 `plan_item` 行（不过滤墓碑）—— 直接读真实列值。
  Future<List<QueryRow>> rowsOfDay(String date) {
    return db
        .customSelect(
          'SELECT id, title, detail, quadrant, status, result_note, '
          'est_minutes, planned_start, planned_end, deleted_at, rev, '
          'updated_at FROM plan_item WHERE date = ? ORDER BY id',
          variables: <Variable<Object>>[Variable<String>(date)],
        )
        .get();
  }

  /// 该计划条目在 oplog 里的记录条数（upsert + delete 都算）。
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
  Future<String> latestUpsertPayload(String planItemId) async {
    final QueryRow row = await db
        .customSelect(
          "SELECT payload FROM oplog WHERE entity_table = 'plan_item' "
          "AND entity_id = ? AND op = 'upsert' ORDER BY id DESC LIMIT 1",
          variables: <Variable<Object>>[Variable<String>(planItemId)],
        )
        .getSingle();
    return row.read<String>('payload');
  }

  /// 建一条带时段的计划行（走仓储自己的 `createScheduled`，落库链路是真的）。
  Future<String> seedScheduled({
    String title = '写周报',
    int plannedStart = 540,
    int plannedEnd = 570,
  }) {
    return repos.planItem.createScheduled(
      date: _today,
      title: title,
      plannedStart: plannedStart,
      plannedEnd: plannedEnd,
      estMinutes: 30,
    );
  }

  group('PlanItemRepository · clearSchedule（B95 W1）', () {
    test('判据 1 · 已有时刻的行：两列清成 NULL、行仍在、其它列不变', () async {
      final String id = await seedScheduled();
      await repos.planItem.setDetail(id, '草稿');
      await repos.planItem.setResultNote(id, '半成品');
      await repos.planItem.setQuadrant(id, Quadrant.q1);

      await repos.planItem.clearSchedule(id);

      final List<QueryRow> rows = await rowsOfDay(_today);
      expect(rows, hasLength(1), reason: '清除时刻不许删行');
      final QueryRow row = rows.single;
      expect(row.read<int?>('planned_start'), isNull, reason: '开始时刻必须清空');
      expect(row.read<int?>('planned_end'), isNull, reason: '结束时刻必须清空');
      expect(row.read<String?>('deleted_at'), isNull, reason: '不许软删');
      expect(row.read<String>('title'), '写周报', reason: '其它列不许动');
      expect(row.read<String>('detail'), '草稿', reason: '其它列不许动');
      expect(row.read<String>('result_note'), '半成品', reason: '其它列不许动');
      expect(row.read<String?>('quadrant'), 'Q1', reason: '其它列不许动');
      expect(row.read<int?>('est_minutes'), 30, reason: '其它列不许动');
      // 行仍在列表里：没被软删 ⇒ `listByDate` 仍返回它。
      expect((await repos.planItem.listByDate(_today)).single.id, id);
    });

    test('判据 2 · 行不存在：抛 StateError（消息带 id，且不留 oplog）', () async {
      await expectLater(
        repos.planItem.clearSchedule('no-such-plan-item'),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('no-such-plan-item'),
          ),
        ),
      );
      expect(
        await oplogCount('no-such-plan-item'),
        0,
        reason: '失败的调用不许留下 oplog 记录',
      );
    });

    test('判据 3 · 两列已是 NULL：幂等，oplog 条数与 rev 都不变', () async {
      final String id = await seedScheduled(title: '已排期');

      await repos.planItem.clearSchedule(id);
      final int oplogAfterFirst = await oplogCount(id);
      final QueryRow afterFirst = (await rowsOfDay(_today)).single;
      expect(afterFirst.read<int?>('planned_start'), isNull);

      // 第二次清除：没有任何新信息。
      await repos.planItem.clearSchedule(id);

      expect(
        await oplogCount(id),
        oplogAfterFirst,
        reason: '无变化不许再写 oplog',
      );
      final QueryRow row = (await rowsOfDay(_today)).single;
      expect(row.read<int?>('planned_start'), isNull);
      expect(row.read<int?>('planned_end'), isNull);
      expect(
        row.read<int>('rev'),
        afterFirst.read<int>('rev'),
        reason: '无变化不许 bump rev（那说明写库了）',
      );
      expect(
        row.read<int>('updated_at'),
        afterFirst.read<int>('updated_at'),
        reason: '无变化不许刷新 updated_at',
      );
    });

    test('判据 4 · 正常清除：落 oplog，payload 带两列的 null', () async {
      final String id = await seedScheduled(title: '留痕');
      final int before = await oplogCount(id);

      await repos.planItem.clearSchedule(id);

      expect(
        await oplogCount(id),
        before + 1,
        reason: '清除必须留痕，同步侧才收得到这次改动',
      );
      final String payload = await latestUpsertPayload(id);
      expect(payload, contains('planned_start'), reason: 'payload 必须带这一列');
      expect(payload, contains('planned_end'), reason: 'payload 必须带这一列');
      final Map<String, Object?> diff =
          jsonDecode(payload) as Map<String, Object?>;
      expect(diff['planned_start'], isNull, reason: 'payload 必须显式带 null');
      expect(diff['planned_end'], isNull, reason: 'payload 必须显式带 null');
    });

    test('判据 5 · 半脏行（只有开始时刻有值）：两列都清成 NULL', () async {
      final String id = await seedScheduled(title: '半脏');
      await db.customUpdate(
        'UPDATE plan_item SET planned_end = NULL WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      );

      await repos.planItem.clearSchedule(id);

      final QueryRow row = (await rowsOfDay(_today)).single;
      expect(row.read<int?>('planned_start'), isNull);
      expect(row.read<int?>('planned_end'), isNull);
    });
  });
}
