// ignore_for_file: public_member_api_docs
// =============================================================================
// core_data · B104「循环任务不做历史回填」仓储门禁
// =============================================================================
// 契约：docs/b104-plan.md §4.3（设计裁决）+ §6 判据 A1–A4。
//
// 用户当轮的原话是「填写循环任务后，不要在计划主页面回填历史日期，而是从
// **添加循环任务当日**开始填入」。这句话拆成两个可断言的事实：
//   1. **新建**规则的有效起始日不得早于创建当日（A1）—— 落库值就是答案；
//   2. **物化**不得落在规则的实际生效下界之前（A2 / A3 / A4）。
//
// 「下界」的口径集中在 `RecurringTaskRepository.effectiveStartDateOf`：
//   · `start_date` 为空（v13 之前建的老规则）⇒ 下界 = 该规则的 `created_at` 当日；
//   · `start_date` 有值 ⇒ 下界 = max(`start_date`, `created_at` 当日)。
// 下界取**规则自己的诞生当日**，不是「今天」—— 老规则要能继续补记它创建日
// 之后的日期（派工书 §4.3-4）。
//
// 判别性（红样本）：
//   · 把 `create` 里的夹下界删掉 ⇒ A1 红；
//   · 把 `materializeDate` 的下界换回 `task.startDate` 原值 ⇒ A3 红；
//   · 把下界取成「今天」而不是 `created_at` 当日 ⇒ A3 红（老规则被抬到今天）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:test/test.dart';

const String _device = 'dev-b104-backfill';

/// 任意一天都命中的掩码（bit0..bit6 全开）—— 把「星期几」这个变量从
/// 这些用例里拿掉，只留下「日期 vs 下界」这一件事。
const int _everyDay = 0x7F;

/// 在 [date] 基础上平移 [days] 天，返回本地日历日 `YYYY-MM-DD`。
String _shiftDays(String date, int days) {
  return isoDate(DateTime.parse(date).add(Duration(days: days)));
}

/// 造一条「v13 之前建的老规则」：`start_date` 为 NULL、`created_at` 是 [daysAgo] 天前。
///
/// 直接写库而不是走仓储层 —— 仓储层的 `create` 现在必然落一个非空 `start_date`
/// （判据 A1），老规则只能由历史数据构成。
Future<void> insertLegacyRule(
  FluxLogDatabase db, {
  required String id,
  required int daysAgo,
}) async {
  final DateTime createdAt = DateTime.now().subtract(Duration(days: daysAgo));
  await db.into(db.recurringTask).insert(
    RecurringTaskCompanion.insert(
      id: id,
      title: '老规则',
      weekdayMask: _everyDay,
      startMinute: 600,
      startDate: const Value<String?>(null),
      createdAt: createdAt.millisecondsSinceEpoch,
      updatedAt: createdAt.millisecondsSinceEpoch,
      originDeviceId: _device,
    ),
  );
}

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

  /// 直接读规则行（`listActive()` 读不到停用 / 软删的行）。
  Future<RecurringTaskData> rowOf(String id) {
    return (db.select(db.recurringTask)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// `plan_item` 总行数（判据 A2 的「行数不增加」用它来数）。
  Future<int> planItemCount() async {
    return (await db.select(db.planItem).get()).length;
  }

  group('A1 · 新建规则的有效起始日不得早于创建当日', () {
    test('传入「昨天」⇒ 落库的有效起始日 = 创建当日', () async {
      final String todayStr = today();
      final String id = await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
        startDate: _shiftDays(todayStr, -1),
      );

      final RecurringTaskData row = await rowOf(id);
      expect(
        row.startDate,
        todayStr,
        reason: '落库的有效起始日必须夹到创建当日（不再回填昨天）',
      );
    });

    test('留空起始日 ⇒ 落创建当日（口径不变）', () async {
      final String id = await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
      );

      expect((await rowOf(id)).startDate, today());
    });

    test('传入未来的起始日 ⇒ 原样保留（不能被夹成今天）', () async {
      final String future = _shiftDays(today(), 10);
      final String id = await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
        startDate: future,
      );

      expect(
        (await rowOf(id)).startDate,
        future,
        reason: '夹的是「下界」，不是「上界」：用户选的未来起始日必须保留',
      );
    });

    test('夹下界之后，截止日早于生效起始日 ⇒ ArgumentError（不留死规则）', () async {
      // 起始日选了昨天、截止日也选了昨天 ⇒ 夹到创建当日后窗口为空 ⇒ 拒收。
      await expectLater(
        repos.recurring.create(
          title: '晨间复盘',
          weekdayMask: _everyDay,
          startMinute: 570,
          startDate: _shiftDays(today(), -1),
          endDate: _shiftDays(today(), -1),
        ),
        throwsArgumentError,
      );
    });
  });

  group('A2 · 今天新建规则后不向历史回填', () {
    test('访问 3 天前 ⇒ plan_item 行数不增加；今天照常物化', () async {
      await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
      );

      final int before = await planItemCount();
      expect(
        await repos.recurring.materializeDate(_shiftDays(today(), -3)),
        0,
        reason: '创建当日之前的日子一律不物化',
      );
      expect(await planItemCount(), before, reason: 'plan_item 行数不能增加');

      // 规则没被「关掉」：今天照常排一条。
      expect(await repos.recurring.materializeDate(today()), 1);
      expect(await planItemCount(), before + 1);
    });
  });

  group('A3 · 老规则（start_date IS NULL）的下界 = created_at 当日', () {
    test('created_at 之前不物化；created_at 当日正常物化', () async {
      const int daysAgo = 5;
      await insertLegacyRule(db, id: 'legacy-rule', daysAgo: daysAgo);

      final RecurringTaskData row = await rowOf('legacy-rule');
      expect(row.startDate, isNull, reason: '老规则的 start_date 确实是 NULL');
      final String createdDay = isoDate(
        DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      );
      expect(
        repos.recurring.effectiveStartDateOf(row),
        createdDay,
        reason: '下界 = 该规则的 created_at 当日（不是「今天」，也不是任意过去日）',
      );

      final int before = await planItemCount();
      expect(
        await repos.recurring.materializeDate(_shiftDays(createdDay, -1)),
        0,
        reason: 'created_at 之前的日子不物化',
      );
      expect(await planItemCount(), before);

      expect(
        await repos.recurring.materializeDate(createdDay),
        1,
        reason: 'created_at 当日正常物化',
      );
      expect(await planItemCount(), before + 1);
    });

    test('编辑老规则不把下界抬到今天（仍能补记创建日之后的日期）', () async {
      await insertLegacyRule(db, id: 'legacy-rule', daysAgo: 5);
      final RecurringTaskData row = await rowOf('legacy-rule');
      final String createdDay = isoDate(
        DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      );

      // 只改标题，不给起始日 ⇒ 起始日保持 NULL，下界仍是创建当日。
      await repos.recurring.update(
        'legacy-rule',
        title: '老规则（改名）',
        weekdayMask: _everyDay,
        startMinute: 600,
        durationMinutes: 30,
      );

      final RecurringTaskData after = await rowOf('legacy-rule');
      expect(after.startDate, isNull);
      expect(repos.recurring.effectiveStartDateOf(after), createdDay);

      expect(await repos.recurring.materializeDate(_shiftDays(createdDay, 1)), 1);
    });
  });

  group('A4 · 起始日在未来的规则', () {
    test('未来之前不物化；起始日当天正常物化', () async {
      final String future = _shiftDays(today(), 10);
      await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
        startDate: future,
      );

      expect(await repos.recurring.materializeDate(today()), 0);
      expect(await repos.recurring.materializeDate(_shiftDays(future, -1)), 0);

      final int before = await planItemCount();
      expect(await repos.recurring.materializeDate(future), 1);
      expect(await planItemCount(), before + 1);
    });
  });

  group('边界 · 只阻止新增回填，不删除已物化的历史行', () {
    test('把起始日改到未来，已物化的那一行仍在库里', () async {
      final String id = await repos.recurring.create(
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
      );
      expect(await repos.recurring.materializeDate(today()), 1);
      final int before = await planItemCount();

      await repos.recurring.update(
        id,
        title: '晨间复盘',
        weekdayMask: _everyDay,
        startMinute: 570,
        durationMinutes: 30,
        startDate: _shiftDays(today(), 10),
      );

      expect(
        await planItemCount(),
        before,
        reason: '下界抬高只挡新增，绝不撤掉已经物化出来的行',
      );
      expect(await repos.planItem.listByDate(today()), hasLength(1));
    });
  });
}
