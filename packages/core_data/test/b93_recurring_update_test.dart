// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B93 W1「循环任务编辑」回归（A3）
// =============================================================================
// 契约：docs/b93-dispatch-w1-core.md §3 A3 + §5.1 判据 7。
//
// 这组断言钉的是编辑路径上的四类**静默错误**：
//   1. 改完回读不一致（少写一列、写错列）；
//   2. 「不给 startDate」被当成「落今天」，把不限制起点的老规则钉死到编辑当天；
//   3. 同值保存也落一条 oplog / bump rev，对端白收敛一轮；
//   4. 非法参数被静默接受，或异常类型不是契约要求的 ArgumentError / StateError。
//
// 判别性（对应 §5.1 判据 8 的红样本）：
//   · 把 startDate 解析改回 `effectiveRecurringStartDate(rawStart, today())`
//     ⇒ 「省略 startDate ⇒ NULL」红；
//   · 把 `changedFields.isEmpty` 的提前 return 删掉 ⇒ no-op 组红；
//   · 把校验段整体删掉 ⇒ 非法参数组红（INSERT/UPDATE 会撞 CHECK 抛 SqliteException）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:test/test.dart';

const String _device = 'dev-b93-w1';

/// 任意日期都命中的掩码（bit0..bit6 全开），把「星期几」这个变量从这些用例里拿掉。
const int _everyDay = 0x7F;

/// 相对真实今天的第 [offset] 天（本地日历日 `YYYY-MM-DD`）。
String _day(int offset) {
  return isoDate(DateTime.now().add(Duration(days: offset)));
}

/// 夹具里的起止日期一律**相对真实今天**表达，不再硬编码过去的日历日。
///
/// B104 起新建规则的有效起始日不得早于创建当日（落库值 = max(所选, 创建当日)）
/// —— 硬编码过去的起始日会被夹到创建当日，于是「回读一致」「同值保存是 no-op」
/// 这两类断言全部失真。`+1 天` 起算是因为：夹具日期必须**不早于**创建当日，
/// 又要避开「跨零点」那一毫秒的抖动。
final String _seedStart = _day(1);
final String _seedEnd = _day(30);
final String _updatedStart = _day(5);
final String _updatedEnd = _day(60);
/// 「截止日早于起始日」用例里那个更晚的起始日（配 `_seedStart` 构成非法区间）。
final String _laterStart = _day(10);
/// 被物化的那一天。
final String _materializedDay = _day(2);
/// 被物化日之后的一天（停用后不应再排）。
final String _nextDay = _day(3);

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

  /// 直接读规则行（含墓碑，`listActive()` 读不到停用 / 软删的行）。
  Future<RecurringTaskData> rowOf(String id) {
    return (db.select(db.recurringTask)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// 该规则在 oplog 里落了几条（只数条数，不猜 `op` 取值）。
  Future<int> oplogRowsOf(String id) async {
    final rows = await db.select(db.oplog).get();
    return rows
        .where((o) => o.entityTable == 'recurring_task' && o.entityId == id)
        .length;
  }

  Future<String> seed({
    String title = '晨跑',
    String note = '',
    int weekdayMask = _everyDay,
    int startMinute = 420,
    int durationMinutes = 30,
    // 默认值必须是常量 ⇒ 起始日的默认值在函数体里兜（`?? _seedStart`）。
    String? startDate,
    String? endDate,
    bool notifyPc = false,
    bool notifyMobile = false,
  }) {
    return repos.recurring.create(
      title: title,
      note: note,
      weekdayMask: weekdayMask,
      startMinute: startMinute,
      durationMinutes: durationMinutes,
      startDate: startDate ?? _seedStart,
      endDate: endDate,
      notifyPc: notifyPc,
      notifyMobile: notifyMobile,
    );
  }

  group('A3 · RecurringTaskRepository.update', () {
    test('判据 7a · 改标题/星期/时刻/时长/起止日期/双端提醒 ⇒ 回读一致', () async {
      final String id = await seed(
        title: '晨跑',
        note: '旧备注',
        weekdayMask: 0x01,
        startMinute: 420,
        durationMinutes: 30,
        startDate: _seedStart,
        endDate: _seedEnd,
      );
      final RecurringTaskData before = await rowOf(id);

      await repos.recurring.update(
        id,
        title: '  夜跑  ',
        note: ' 新备注 ',
        weekdayMask: 0x03,
        startMinute: 1230,
        durationMinutes: 90,
        startDate: _updatedStart,
        endDate: _updatedEnd,
        notifyPc: true,
        notifyMobile: true,
      );

      final RecurringTaskData after = await rowOf(id);
      expect(after.title, '夜跑', reason: '标题要 trim 后落库');
      expect(after.note, '新备注', reason: '备注要 trim 后落库');
      expect(after.weekdayMask, 0x03);
      expect(after.startMinute, 1230);
      expect(after.durationMinutes, 90);
      expect(after.startDate, _updatedStart);
      expect(after.endDate, _updatedEnd);
      expect(after.notifyPc, 1);
      expect(after.notifyMobile, 1);
      // 身份与生命周期字段不动。
      expect(after.id, id);
      expect(after.createdAt, before.createdAt);
      expect(after.active, 1, reason: '不带 active ⇒ 保持启用');
      expect(after.deletedAt, isNull);
      expect(after.rev, before.rev + 1, reason: '业务字段变了就要 bump rev');
      expect(
        after.updatedAt,
        greaterThanOrEqualTo(before.updatedAt),
        reason: 'updated_at 必须刷新（同一毫秒内允许相等）',
      );
      expect(await oplogRowsOf(id), 2, reason: 'create 一条 + update 一条');
    });

    test('判据 7b · 省略 startDate / endDate ⇒ 落 NULL（不落今天）', () async {
      final String id = await seed(startDate: _seedStart, endDate: _seedEnd);

      // 只改标题，起止日期都不给。
      await repos.recurring.update(
        id,
        title: '晨跑（改名）',
        weekdayMask: _everyDay,
        startMinute: 420,
        durationMinutes: 30,
      );

      final RecurringTaskData after = await rowOf(id);
      expect(after.title, '晨跑（改名）');
      expect(
        after.startDate,
        isNull,
        reason: 'update 省略起始日 ⇒ NULL（不限制起点），不能按 create 落「今天」',
      );
      expect(after.endDate, isNull, reason: '省略截止日 ⇒ NULL（无截止）');
      expect(await oplogRowsOf(id), 2);
    });

    test('判据 7c · 同值保存是 no-op：不 bump rev / 不刷新 updated_at / 不落 oplog', () async {
      final String id = await seed(
        title: '晨跑',
        note: '备注',
        weekdayMask: _everyDay,
        startMinute: 420,
        durationMinutes: 30,
        startDate: _seedStart,
        notifyPc: true,
      );
      final RecurringTaskData before = await rowOf(id);
      final int oplogsBefore = await oplogRowsOf(id);

      await repos.recurring.update(
        id,
        title: '晨跑',
        note: '备注',
        weekdayMask: _everyDay,
        startMinute: 420,
        durationMinutes: 30,
        startDate: _seedStart,
        notifyPc: true,
        notifyMobile: false,
      );

      final RecurringTaskData after = await rowOf(id);
      expect(after.rev, before.rev, reason: '无变化不该 bump rev');
      expect(after.updatedAt, before.updatedAt, reason: '无变化不该刷新 updated_at');
      expect(
        await oplogRowsOf(id),
        oplogsBefore,
        reason: '无变化不该落空 oplog（对端不该白收敛一轮）',
      );
    });

    test('判据 7d · 非法参数一律 ArgumentError，且库内一字未改', () async {
      final String id = await seed(title: '晨跑', startDate: _seedStart);
      final RecurringTaskData before = await rowOf(id);
      final int oplogsBefore = await oplogRowsOf(id);

      Future<void> expectRejected({
        required String caseName,
        String title = '晨跑',
        int weekdayMask = _everyDay,
        int startMinute = 420,
        int durationMinutes = 30,
        String? startDate,
        String? endDate,
      }) async {
        await expectLater(
          repos.recurring.update(
            id,
            title: title,
            weekdayMask: weekdayMask,
            startMinute: startMinute,
            durationMinutes: durationMinutes,
            startDate: startDate ?? _seedStart,
            endDate: endDate,
          ),
          throwsArgumentError,
          reason: caseName,
        );
      }

      await expectRejected(caseName: '标题只有空白', title: '   ');
      await expectRejected(caseName: '掩码越界', weekdayMask: 128);
      await expectRejected(caseName: '掩码为 0（一个星期都没选）', weekdayMask: 0);
      await expectRejected(caseName: '起始时刻为负', startMinute: -1);
      await expectRejected(caseName: '起始时刻 1440', startMinute: 1440);
      await expectRejected(caseName: '时长为 0', durationMinutes: 0);
      await expectRejected(caseName: '时长 1441', durationMinutes: 1441);
      await expectRejected(caseName: '起始日不是日历日', startDate: 'not-a-date');
      await expectRejected(caseName: '截止日不是日历日', endDate: '2026-13-01');
      await expectRejected(
        caseName: '截止日早于起始日',
        startDate: _laterStart,
        endDate: _seedStart,
      );

      final RecurringTaskData after = await rowOf(id);
      expect(after.title, before.title);
      expect(after.rev, before.rev);
      expect(after.updatedAt, before.updatedAt);
      expect(await oplogRowsOf(id), oplogsBefore, reason: '被拒的调用不能留下写入');
    });

    test('判据 7e · id 不存在 / 已软删 ⇒ StateError', () async {
      await expectLater(
        repos.recurring.update(
          'no-such-recurring-task',
          title: '晨跑',
          weekdayMask: _everyDay,
          startMinute: 420,
          durationMinutes: 30,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('不存在'),
          ),
        ),
      );

      final String id = await seed(title: '晨跑');
      await repos.recurring.archive(id);
      final RecurringTaskData tombstone = await rowOf(id);

      await expectLater(
        repos.recurring.update(
          id,
          title: '晨跑（改名）',
          weekdayMask: _everyDay,
          startMinute: 420,
          durationMinutes: 30,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('已删除'),
          ),
        ),
      );

      final RecurringTaskData after = await rowOf(id);
      expect(after.title, '晨跑', reason: '墓碑行不能被就地修改');
      expect(after.deletedAt, tombstone.deletedAt, reason: '墓碑时间不能被改写');
    });

    test('判据 7f · active=false 只影响后续物化，已生成的条目保留', () async {
      final String id = await seed(title: '晨跑', startDate: _seedStart);
      expect(await repos.recurring.materializeDate(_materializedDay), 1);

      await repos.recurring.update(
        id,
        title: '晨跑',
        weekdayMask: _everyDay,
        startMinute: 420,
        durationMinutes: 30,
        startDate: _seedStart,
        active: false,
      );

      expect((await rowOf(id)).active, 0);
      expect(
        await repos.recurring.materializeDate(_nextDay),
        0,
        reason: '停用后不再物化新实例',
      );
      expect(
        await repos.planItem.listByDate(_materializedDay),
        hasLength(1),
        reason: '已生成的实例不因停用而消失',
      );
    });

    test('判据 7g · 编辑规则不回溯改写已物化的 plan_item', () async {
      final String id = await seed(title: '晨跑', startDate: _seedStart);
      expect(await repos.recurring.materializeDate(_materializedDay), 1);
      final PlanItemData before = (await repos.planItem.listByDate(_materializedDay))
          .single;

      await repos.recurring.update(
        id,
        title: '夜跑',
        weekdayMask: _everyDay,
        startMinute: 1230,
        durationMinutes: 90,
        startDate: _seedStart,
      );

      final PlanItemData after = (await repos.planItem.listByDate(_materializedDay))
          .single;
      expect(after.id, before.id);
      expect(after.title, '晨跑', reason: '契约：编辑规则不回溯已物化实例');
      expect(after.plannedStart, before.plannedStart);
      expect(after.plannedEnd, before.plannedEnd);
      expect(after.rev, before.rev, reason: '实例行完全不该被写');
    });
  });
}
