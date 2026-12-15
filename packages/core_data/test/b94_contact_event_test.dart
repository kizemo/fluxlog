// =============================================================================
// core_data · B94 联系人纪念日仓储测试（schema v14）
// =============================================================================
// 覆盖派工书 §5.1 判据 1–6，外加 §5.3 迁移验证：
//   - `(contact_key, event_type)` 幂等 upsert（不产生第二行）；
//   - 重复导入不覆盖用户设过的提醒字段；
//   - 软删 → 再导入 ⇒ 复活同一行（UNIQUE 不炸）；
//   - `listForMonthDay` / `listForMonth` 命中口径；
//   - `setReminder` 值域与幂等；
//   - v13 库升级到 v14（两张新表建出、可写可读、既有表数据存活）与
//     `from = 0` 全新建库路径。
//
// §5.3 本应放一个 `core_db/test/b94_schema_v14_migration_test.dart`（照
// `b90_schema_v13_migration_test.dart` 的先例），但 B94-W1 的写集只允许改
// `core_db/test/schema_consistency_test.dart`，所以迁移验证落在这里：用
// `openFluxLogDatabase` 打开真实磁盘库、再用 raw SQL 把 v14 副作用回退成 v13
// 形态，重开即可触发真实的 `onUpgrade` 分支。
// =============================================================================

import 'dart:io';

// `hide`：`core_db` 的表类 `ContactEvent` 与 `core_domain` 的实体同名。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide ContactEvent;
import 'package:test/test.dart';

/// 表内总行数（**含**软删墓碑；仓储的 `listAll` 只看未删除行）。
Future<int> _rowCount(FluxLogDatabase db) async {
  final rows = await db.select(db.contactEvent).get();
  return rows.length;
}

/// 磁盘上的 `PRAGMA user_version`（drift 把 schema 版本存在这里）。
Future<int> _userVersion(FluxLogDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version').getSingle();
  return row.read<int>('user_version');
}

/// `sqlite_master` 里的用户表名集合。
Future<Set<String>> _tableNames(FluxLogDatabase db) async {
  final rows = await db.customSelect(
    "SELECT name FROM sqlite_master "
    "WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
  ).get();
  return rows.map((row) => row.read<String>('name')).toSet();
}

/// 逐表行数（列无关，脏数据也能数）。
Future<Map<String, int>> _rowCounts(
  FluxLogDatabase db,
  Iterable<String> tables,
) async {
  final out = <String, int>{};
  for (final table in tables) {
    final row = await db
        .customSelect('SELECT COUNT(*) AS c FROM "$table"')
        .getSingle();
    out[table] = row.read<int>('c');
  }
  return out;
}

void main() {
  group('ContactEventRepository', () {
    late FluxLogDatabase db;
    late FluxLogRepositories repos;

    setUp(() {
      db = openInMemoryFluxLogDatabase();
      repos = FluxLogRepositories(db, deviceId: 'dev-b94-w1');
    });

    tearDown(() async {
      await db.close();
    });

    test('判据 1：同一 (contact_key, event_type) 导两次只有 1 行，月日年被更新', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-1',
        contactName: '张三',
        eventType: 'birthday',
        month: 3,
        day: 4,
        year: 1990,
      );
      expect(await _rowCount(db), 1);
      var entity = (await repos.contactEvent.listAll()).single;
      expect(entity.month, 3);
      expect(entity.day, 4);
      expect(entity.year, 1990);
      expect(entity.rev, 0);
      // 首次导入不带任何提醒。
      expect(entity.notifyPc, isFalse);
      expect(entity.notifyMobile, isFalse);
      expect(entity.remindMinute, isNull);

      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-1',
        contactName: '张三',
        eventType: 'birthday',
        month: 3,
        day: 5,
        year: 1991,
      );
      expect(await _rowCount(db), 1, reason: 'UNIQUE(contact_key, event_type) 必须挡住第二行');
      entity = (await repos.contactEvent.listAll()).single;
      expect(entity.month, 3);
      expect(entity.day, 5);
      expect(entity.year, 1991);
      expect(entity.rev, 1);
    });

    test('判据 1 补充：完全相同的导入不写库（rev 不涨、账本不涨）', () async {
      Future<void> importOnce() => repos.contactEvent.upsertFromContact(
            contactKey: 'contact-1',
            contactName: '张三',
            eventType: 'birthday',
            month: 3,
            day: 4,
            year: 1990,
          );
      await importOnce();
      final oplogBefore = (await db.select(db.oplog).get()).length;
      await importOnce();
      final entity = (await repos.contactEvent.listAll()).single;
      expect(entity.rev, 0, reason: '无差异导入不许涨 rev');
      expect((await db.select(db.oplog).get()).length, oplogBefore);
    });

    test('判据 2：重复导入不覆盖 notify_pc / notify_mobile / remind_minute', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-2',
        contactName: '李四',
        eventType: 'birthday',
        month: 5,
        day: 6,
      );
      final id = (await repos.contactEvent.listAll()).single.id;
      await repos.contactEvent.setReminder(
        id,
        notifyPc: true,
        notifyMobile: true,
        remindMinute: 540,
      );

      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-2',
        contactName: '李四（改名）',
        eventType: 'birthday',
        month: 5,
        day: 7,
      );

      final row = (await db.select(db.contactEvent).get()).single;
      expect(row.contactName, '李四（改名）');
      expect(row.day, 7);
      expect(row.notifyPc, 1, reason: '导入不许把 PC 提醒关掉');
      expect(row.notifyMobile, 1, reason: '导入不许把移动端提醒关掉');
      expect(row.remindMinute, 540, reason: '导入不许把提醒时刻清掉');
    });

    test('判据 3：软删后再导入复活同一行，不产生新行', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-3',
        contactName: '王五',
        eventType: 'anniversary',
        month: 9,
        day: 10,
      );
      final id = (await repos.contactEvent.listAll()).single.id;
      await repos.contactEvent.softDelete(id);
      expect(await repos.contactEvent.listAll(), isEmpty);
      expect(await _rowCount(db), 1, reason: '软删只写墓碑，不物理删');
      expect((await db.select(db.contactEvent).get()).single.rev, 1);

      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-3',
        contactName: '王五',
        eventType: 'anniversary',
        month: 9,
        day: 11,
      );
      expect(await _rowCount(db), 1, reason: '复活必须复用同一行，UNIQUE 不许炸');
      final row = (await db.select(db.contactEvent).get()).single;
      expect(row.id, id);
      expect(row.deletedAt, isNull);
      expect(row.day, 11);
      expect(row.rev, 2);
      expect((await repos.contactEvent.listAll()).single.id, id);
    });

    test('判据 3 补充：softDelete 幂等（重复删不涨 rev，不存在的 id 直接返回）', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-3',
        contactName: '王五',
        eventType: 'anniversary',
        month: 9,
        day: 10,
      );
      final id = (await repos.contactEvent.listAll()).single.id;
      await repos.contactEvent.softDelete(id);
      final afterFirst = (await db.select(db.contactEvent).get()).single.rev;
      await repos.contactEvent.softDelete(id);
      expect((await db.select(db.contactEvent).get()).single.rev, afterFirst);
      await repos.contactEvent.softDelete('no-such-id');
    });

    test('判据 4：listForMonthDay 命中「每年重复」与指定年份，listForMonth 只返回该月', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'c-annual',
        contactName: '每年-甲',
        eventType: 'birthday',
        month: 5,
        day: 6,
      );
      await repos.contactEvent.upsertFromContact(
        contactKey: 'c-year',
        contactName: '指定年-乙',
        eventType: 'birthday',
        month: 5,
        day: 6,
        year: 2026,
      );
      await repos.contactEvent.upsertFromContact(
        contactKey: 'c-other-day',
        contactName: '同日不同天-丙',
        eventType: 'birthday',
        month: 5,
        day: 7,
      );
      await repos.contactEvent.upsertFromContact(
        contactKey: 'c-other-month',
        contactName: '别月-丁',
        eventType: 'anniversary',
        month: 6,
        day: 6,
      );

      final sameDay = await repos.contactEvent.listForMonthDay(5, 6);
      // 命中口径只看月日 ⇒ 「每年重复」与「指明年份」都要返回；
      // 行序按 contact_name 码位升序（'指' U+6307 < '每' U+6BCF），故这里比集合。
      expect(
        sameDay.map((e) => e.contactKey).toSet(),
        <String>{'c-annual', 'c-year'},
      );
      expect(sameDay.where((e) => e.year == null).length, 1);
      expect(sameDay.where((e) => e.year == 2026).length, 1);

      final may = await repos.contactEvent.listForMonth(5);
      expect(
        may.map((e) => e.contactKey).toSet(),
        <String>{'c-annual', 'c-year', 'c-other-day'},
      );
      expect(
        may.map((e) => e.day).toList(),
        <int>[6, 6, 7],
        reason: '按 day 升序',
      );

      expect(await repos.contactEvent.listForMonth(6), hasLength(1));
      expect(await repos.contactEvent.listForMonthDay(5, 8), isEmpty);
    });

    test('判据 4 补充：软删的行不出现在 listForMonthDay / listForMonth', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'c-gone',
        contactName: '已删',
        eventType: 'birthday',
        month: 7,
        day: 1,
      );
      final id = (await repos.contactEvent.listAll()).single.id;
      await repos.contactEvent.softDelete(id);
      expect(await repos.contactEvent.listForMonthDay(7, 1), isEmpty);
      expect(await repos.contactEvent.listForMonth(7), isEmpty);
    });

    test('判据 5：setReminder 改开关与时刻；remindMinute = 1500 抛 ArgumentError', () async {
      await repos.contactEvent.upsertFromContact(
        contactKey: 'contact-4',
        contactName: '赵六',
        eventType: 'birthday',
        month: 12,
        day: 31,
      );
      final id = (await repos.contactEvent.listAll()).single.id;

      await repos.contactEvent.setReminder(
        id,
        notifyPc: true,
        notifyMobile: false,
        remindMinute: 0,
      );
      var entity = (await repos.contactEvent.listAll()).single;
      expect(entity.notifyPc, isTrue);
      expect(entity.notifyMobile, isFalse);
      expect(entity.remindMinute, 0);
      expect(entity.rev, 1);

      await repos.contactEvent.setReminder(
        id,
        notifyPc: true,
        notifyMobile: true,
        remindMinute: 1439,
      );
      entity = (await repos.contactEvent.listAll()).single;
      expect(entity.notifyMobile, isTrue);
      expect(entity.remindMinute, 1439);
      expect(entity.rev, 2);

      // 值不变 ⇒ 不写库。
      await repos.contactEvent.setReminder(
        id,
        notifyPc: true,
        notifyMobile: true,
        remindMinute: 1439,
      );
      expect((await repos.contactEvent.listAll()).single.rev, 2);

      // null = 不提醒。
      await repos.contactEvent.setReminder(
        id,
        notifyPc: false,
        notifyMobile: false,
      );
      entity = (await repos.contactEvent.listAll()).single;
      expect(entity.remindMinute, isNull);
      expect(entity.rev, 3);

      await expectLater(
        repos.contactEvent.setReminder(
          id,
          notifyPc: true,
          notifyMobile: true,
          remindMinute: 1500,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.setReminder(
          id,
          notifyPc: true,
          notifyMobile: true,
          remindMinute: -1,
        ),
        throwsArgumentError,
      );
      // 非法入参不许留下半截写入。
      expect((await repos.contactEvent.listAll()).single.rev, 3);

      await expectLater(
        repos.contactEvent.setReminder(
          'no-such-id',
          notifyPc: true,
          notifyMobile: true,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('判据 6：非法 eventType / month / day / contactKey 抛 ArgumentError 且不写库', () async {
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: 'c-bad',
          contactName: '甲',
          eventType: 'graduation',
          month: 1,
          day: 1,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: 'c-bad',
          contactName: '甲',
          eventType: 'birthday',
          month: 0,
          day: 1,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: 'c-bad',
          contactName: '甲',
          eventType: 'birthday',
          month: 13,
          day: 1,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: 'c-bad',
          contactName: '甲',
          eventType: 'birthday',
          month: 1,
          day: 0,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: 'c-bad',
          contactName: '甲',
          eventType: 'birthday',
          month: 1,
          day: 32,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.upsertFromContact(
          contactKey: '',
          contactName: '甲',
          eventType: 'birthday',
          month: 1,
          day: 1,
        ),
        throwsArgumentError,
      );
      expect(await _rowCount(db), 0, reason: '被拒的入参不许落库');

      await expectLater(
        repos.contactEvent.listForMonthDay(0, 1),
        throwsArgumentError,
      );
      await expectLater(
        repos.contactEvent.listForMonthDay(1, 32),
        throwsArgumentError,
      );
      await expectLater(repos.contactEvent.listForMonth(13), throwsArgumentError);
    });

    test('两种事件类型可以共存于同一个联系人', () async {
      for (final type in <String>['birthday', 'anniversary']) {
        await repos.contactEvent.upsertFromContact(
          contactKey: 'contact-5',
          contactName: '孙七',
          eventType: type,
          month: 2,
          day: 14,
          year: 2010,
        );
      }
      expect(await _rowCount(db), 2);
      expect(
        (await repos.contactEvent.listAll()).map((e) => e.eventType).toSet(),
        kContactEventTypes,
      );
    });
  });

  group('schema v14 迁移（§5.3）', () {
    test('全新建库路径（from = 0）：直接建出 v14 的两张新表，可写可读', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);

      expect(db.schemaVersion, 14);
      expect(await _userVersion(db), db.schemaVersion);
      expect(
        await _tableNames(db),
        containsAll(<String>['contact_event', 'festival_pref']),
      );

      final repos = FluxLogRepositories(db, deviceId: 'dev-b94-w1');
      await repos.contactEvent.upsertFromContact(
        contactKey: 'fresh',
        contactName: '新库',
        eventType: 'birthday',
        month: 1,
        day: 2,
      );
      expect(await repos.contactEvent.listAll(), hasLength(1));

      await repos.festivalPref.setEnabled('new_year', false);
      expect(await repos.festivalPref.disabledKeys(), <String>{'new_year'});
    });

    test('v13 → v14 升级：两表建出可写回读，既有表数据全部存活', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_b94_w1_');
      addTearDown(() {
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final file = File(
        '${dir.path}${Platform.pathSeparator}fluxlog_b94.sqlite',
      );

      // —— 造一个 v13 形态的库 ——
      var db = openFluxLogDatabase(file);
      expect(await _userVersion(db), 14, reason: '全新建库应当直接是 v14');

      await db.customStatement('DROP TABLE IF EXISTS contact_event');
      await db.customStatement('DROP TABLE IF EXISTS festival_pref');
      await db.customStatement('PRAGMA user_version = 13');

      final v13Tables = await _tableNames(db);
      expect(v13Tables, isNot(contains('contact_event')));
      expect(v13Tables, isNot(contains('festival_pref')));
      final before = await _rowCounts(db, v13Tables);
      await db.close();

      // —— 重开触发 onUpgrade(v13 → v14) ——
      db = openFluxLogDatabase(file);
      addTearDown(db.close);

      expect(await _userVersion(db), 14, reason: '升级后 user_version 必须停在 14');
      final after = await _tableNames(db);
      expect(after, contains('contact_event'));
      expect(after, contains('festival_pref'));
      expect(
        after.difference(<String>{'contact_event', 'festival_pref'}),
        v13Tables,
        reason: '升级不许丢表，也不许凭空多出别的表',
      );

      final afterCounts = await _rowCounts(db, v13Tables);
      expect(afterCounts, before, reason: '既有表的数据必须逐表存活');

      // 两张新表在升级路径上可写、可回读。
      final repos = FluxLogRepositories(db, deviceId: 'dev-b94-w1');
      await repos.contactEvent.upsertFromContact(
        contactKey: 'upgraded',
        contactName: '升级库',
        eventType: 'anniversary',
        month: 8,
        day: 9,
        year: 2001,
      );
      final events = await repos.contactEvent.listAll();
      expect(events, hasLength(1));
      expect(events.single.contactName, '升级库');
      expect(events.single.year, 2001);

      await repos.festivalPref.setEnabled('spring_festival', false);
      expect(
        await repos.festivalPref.disabledKeys(),
        <String>{'spring_festival'},
      );
      await repos.festivalPref.setEnabled('spring_festival', true);
      expect(await repos.festivalPref.disabledKeys(), isEmpty);

      // 新表也进了 oplog（同步表必须记账）。
      final oplogRows = await db.select(db.oplog).get();
      expect(
        oplogRows.where((row) => row.entityTable == 'contact_event'),
        isNotEmpty,
      );
      expect(
        oplogRows.where((row) => row.entityTable == 'festival_pref'),
        isNotEmpty,
      );
    });

    test('v13 → v14 升级幂等：连开两次不会重复建表或报错', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_b94_w1_idem_');
      addTearDown(() {
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.sqlite');

      var db = openFluxLogDatabase(file);
      await db.customStatement('DROP TABLE IF EXISTS contact_event');
      await db.customStatement('DROP TABLE IF EXISTS festival_pref');
      await db.customStatement('PRAGMA user_version = 13');
      await db.close();

      for (var round = 0; round < 2; round++) {
        db = openFluxLogDatabase(file);
        expect(await _userVersion(db), 14);
        expect(
          await _tableNames(db),
          containsAll(<String>['contact_event', 'festival_pref']),
        );
        await db.close();
      }
    });
  });
}
