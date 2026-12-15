// =============================================================================
// core_data · 节日 / 农历引擎判据（B94-W1，派工书 §5.1 判据 1–7）
// =============================================================================
// 真值来源：派工书 A6.1 / A6.2 / A6.3（控制器多源交叉核实）。按 A6.4 的纪律，
// **真值优先于实现**：本文件里的日期是断言，不是实现输出的抄写。任何一条变红
// 都要先复核农历表与节气算法，不许改这里的日期让测试变绿。
//
// 与派工书 §5.1.6 的一处**已确认矛盾**（已在回报里单列）：
//   派工书要求 `nextOccurrence('chuxi','2026-01-01') == '2027-02-05'`，
//   而 A6.2 明确 2026 年除夕是 **2026-02-16**（距 2026-01-01 仅 46 天）。
//   两者不可能同真。本文件按 A6.4「真值优先」断 2026-02-16，并另加一条
//   `('chuxi','2026-03-01') == '2027-02-05'` 覆盖派工书本想验的「跨年取下一次」。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide ContactEvent, FestivalPref;
import 'package:test/test.dart';

/// A6.1：农历正月初一（春节）的公历日期锚点，13 条。
const Map<int, String> _springFestivalAnchors = <int, String>{
  1900: '1900-01-31',
  1949: '1949-01-29',
  1976: '1976-01-31',
  1984: '1984-02-02',
  2000: '2000-02-05',
  2008: '2008-02-07',
  2020: '2020-01-25',
  2024: '2024-02-10',
  2025: '2025-01-29',
  2026: '2026-02-17',
  2033: '2033-01-31',
  2034: '2034-02-19',
  2050: '2050-01-23',
};

/// A6.2：2026 年 13 条农历 / 节气节日。
const Map<String, String> _festivals2026 = <String, String>{
  'laba_festival': '2026-01-26',
  'xiaonian': '2026-02-10',
  'chuxi': '2026-02-16',
  'spring_festival': '2026-02-17',
  'lantern_festival': '2026-03-03',
  'dragon_head_day': '2026-03-20',
  'qingming_festival': '2026-04-05',
  'dragon_boat_festival': '2026-06-19',
  'qixi_festival': '2026-08-19',
  'ghost_festival': '2026-08-27',
  'mid_autumn_festival': '2026-09-25',
  'double_ninth_festival': '2026-10-18',
  'winter_solstice': '2026-12-22',
};

/// A6.3：2027 年 5 条。
const Map<String, String> _festivals2027 = <String, String>{
  'chuxi': '2027-02-05',
  'spring_festival': '2027-02-06',
  'qingming_festival': '2027-04-05',
  'dragon_boat_festival': '2027-06-09',
  'mid_autumn_festival': '2027-09-15',
};

Set<String> _lunarKeysOn(String date) {
  final all = festivalsOn(date, includeLunar: true).toSet();
  return all.where((key) {
    final def = kFestivalDefinitions.firstWhere((d) => d.key == key);
    return def.kind != FestivalKind.solar;
  }).toSet();
}

Set<String> _solarKeysOn(String date) {
  final all = festivalsOn(date, includeLunar: true).toSet();
  return all.where((key) {
    final def = kFestivalDefinitions.firstWhere((d) => d.key == key);
    return def.kind == FestivalKind.solar;
  }).toSet();
}

void main() {
  group('A6.1 十三个农历新年锚点', () {
    _springFestivalAnchors.forEach((int lunarYear, String date) {
      test('$lunarYear 年春节 = $date', () {
        final parts = date.split('-').map(int.parse).toList();
        final lunar = solarToLunar(parts[0], parts[1], parts[2]);
        expect(lunar.year, lunarYear);
        expect(lunar.month, 1, reason: '$date 应是农历正月');
        expect(lunar.day, 1, reason: '$date 应是正月初一');
        expect(lunar.isLeapMonth, isFalse);
        // `monthDays` 必须是该农历月的真实天数，且与独立入口一致。
        expect(lunar.monthDays, anyOf(29, 30));
        expect(lunar.monthDays, lunarMonthDays(lunarYear, 1, false));
        // 反查：正月初一必须在 festivalsOn 里命中 spring_festival。
        expect(
          festivalsOn(date, includeLunar: true),
          contains('spring_festival'),
        );
      });
    });
  });

  group('A6.2 2026 年 13 条农历 / 节气节日', () {
    _festivals2026.forEach((String key, String date) {
      test('$key = $date（且当天不命中其它农历/节气 key）', () {
        expect(festivalsOn(date, includeLunar: true), contains(key));
        expect(_lunarKeysOn(date), <String>{key});
      });
    });
  });

  group('A6.3 2027 年 5 条节日', () {
    _festivals2027.forEach((String key, String date) {
      test('$key = $date（且当天不命中其它农历/节气 key）', () {
        expect(festivalsOn(date, includeLunar: true), contains(key));
        expect(_lunarKeysOn(date), <String>{key});
      });
    });
  });

  group('公历 12 条与 includeLunar 开关', () {
    test('2026-01-01 命中 new_year，且当天无其它节日', () {
      expect(festivalsOn('2026-01-01', includeLunar: true), <String>['new_year']);
      expect(_solarKeysOn('2026-01-01'), <String>{'new_year'});
    });

    test('公历 12 条逐条命中（includeLunar: true）', () {
      const Map<String, String> solar = <String, String>{
        'new_year': '2026-01-01',
        'valentines_day': '2026-02-14',
        'womens_day': '2026-03-08',
        'tree_planting_day': '2026-03-12',
        'april_fools_day': '2026-04-01',
        'labour_day': '2026-05-01',
        'youth_day': '2026-05-04',
        'childrens_day': '2026-06-01',
        'teachers_day': '2026-09-10',
        'national_day': '2026-10-01',
        'christmas_eve': '2026-12-24',
        'christmas_day': '2026-12-25',
      };
      solar.forEach((String key, String date) {
        expect(festivalsOn(date, includeLunar: true), contains(key));
        expect(_solarKeysOn(date), <String>{key}, reason: '$date 应只命中 $key');
      });
    });

    test('includeLunar: false ⇒ 不返回任何农历/节气 key', () {
      for (final date in <String>[
        '2026-02-17', // 春节
        '2026-04-05', // 清明（节气）
        '2026-12-22', // 冬至（节气）
        '2026-09-25', // 中秋
      ]) {
        expect(
          festivalsOn(date, includeLunar: false),
          isEmpty,
          reason: '$date 只有农历/节气节日，关掉 includeLunar 后必须为空',
        );
      }
      // 公历节日不受开关影响。
      expect(festivalsOn('2026-10-01', includeLunar: false), <String>[
        'national_day',
      ]);
    });
  });

  group('disabledKeys 剔除', () {
    test('传入 {new_year} ⇒ 2026-01-01 不再命中 new_year', () {
      expect(
        festivalsOn(
          '2026-01-01',
          includeLunar: true,
          disabledKeys: const <String>{'new_year'},
        ),
        isEmpty,
      );
    });

    test('只剔除传入的 key，其余照常返回', () {
      final result = festivalsOn(
        '2026-02-17',
        includeLunar: true,
        disabledKeys: const <String>{'new_year'},
      );
      expect(result, <String>['spring_festival']);
    });
  });

  group('nextOccurrence', () {
    test('spring_festival 从 2026-03-01 起 = 2027-02-06', () {
      expect(nextOccurrence('spring_festival', '2026-03-01'), '2027-02-06');
    });

    test('new_year 从 2026-01-01 起 = 当天（闭区间，含当日）', () {
      expect(nextOccurrence('new_year', '2026-01-01'), '2026-01-01');
      expect(nextOccurrence('new_year', '2026-01-02'), '2027-01-01');
    });

    test('chuxi 从 2026-01-01 起 = 2026-02-16（按 A6.2 真值）', () {
      expect(nextOccurrence('chuxi', '2026-01-01'), '2026-02-16');
    });

    test('chuxi 从 2026-03-01 起 = 2027-02-05（跨年取下一次）', () {
      expect(nextOccurrence('chuxi', '2026-03-01'), '2027-02-05');
    });

    test('未知 key 抛 ArgumentError', () {
      expect(() => nextOccurrence('no_such_festival', '2026-01-01'),
          throwsArgumentError);
    });

    test('起点非法 / 越界 ⇒ null', () {
      expect(nextOccurrence('new_year', '2026-13-01'), isNull);
      expect(nextOccurrence('new_year', '2100-12-31'), isNull);
    });
  });

  group('区间与边界（A5.4.4）', () {
    test('solarToLunar(1899, 1, 1) 抛 ArgumentError', () {
      expect(() => solarToLunar(1899, 1, 1), throwsArgumentError);
    });

    test('solarToLunar 早于 1900-01-31 抛 ArgumentError', () {
      expect(() => solarToLunar(1900, 1, 30), throwsArgumentError);
    });

    test('solarToLunar 晚于 2100-12-31 抛 ArgumentError', () {
      expect(() => solarToLunar(2101, 1, 1), throwsArgumentError);
    });

    test('festivalsOn 对越界日期返回空列表（不抛）', () {
      expect(festivalsOn('1900-01-01', includeLunar: true), isEmpty);
      expect(festivalsOn('2101-01-01', includeLunar: true), isEmpty);
      expect(festivalsOn('2026-02-30', includeLunar: true), isEmpty);
      expect(festivalsOn('not-a-date', includeLunar: true), isEmpty);
    });

    test('1900-01-31 当天是正月初一（表首年基准）', () {
      final lunar = solarToLunar(1900, 1, 31);
      expect(lunar.year, 1900);
      expect(lunar.month, 1);
      expect(lunar.day, 1);
    });
  });

  group('全区间自洽（1900-01-31 .. 2100-12-31，逐日）', () {
    test('每天都能换算，日号不超过该月天数，农历年恰好 201 个', () {
      final start = DateTime.utc(1900, 1, 31);
      final end = DateTime.utc(2100, 12, 31);
      final seenYears = <int>{};
      var days = 0;
      for (var day = start;
          !day.isAfter(end);
          day = day.add(const Duration(days: 1))) {
        final lunar = solarToLunar(day.year, day.month, day.day);
        expect(lunar.month, inInclusiveRange(1, 12));
        expect(lunar.day, inInclusiveRange(1, lunar.monthDays));
        expect(lunar.monthDays, anyOf(29, 30));
        seenYears.add(lunar.year);
        days++;
      }
      expect(seenYears.length, 201, reason: '1900..2100 应恰好覆盖 201 个农历年');
      expect(days, greaterThan(70000));
    });
  });

  group('节气（清明 / 冬至）', () {
    test('A6.2 / A6.3 的四个节气锚点', () {
      expect(solarTermDate(2026, 0), '2026-04-05');
      expect(solarTermDate(2026, 1), '2026-12-22');
      expect(solarTermDate(2027, 0), '2027-04-05');
      expect(solarTermDate(2025, 1), '2025-12-21');
    });

    test('1900..2100 每年清明落在 4/4–4/6，冬至落在 12/21–12/23', () {
      for (var year = 1900; year <= 2100; year++) {
        final qingming = solarTermDate(year, 0);
        expect(qingming.substring(0, 7), '$year-04', reason: '$year 清明月份异常');
        expect(
          int.parse(qingming.substring(8)),
          inInclusiveRange(4, 6),
          reason: '$year 清明日期异常：$qingming',
        );
        final solstice = solarTermDate(year, 1);
        expect(solstice.substring(0, 7), '$year-12', reason: '$year 冬至月份异常');
        expect(
          int.parse(solstice.substring(8)),
          inInclusiveRange(21, 23),
          reason: '$year 冬至日期异常：$solstice',
        );
      }
    });

    test('termIndex 只接受 0 / 1', () {
      expect(() => solarTermDate(2026, 2), throwsArgumentError);
      expect(() => solarTermDate(1899, 0), throwsArgumentError);
    });
  });

  group('农历月天数入口', () {
    test('不存在的闰月抛 ArgumentError', () {
      // 2026 年（丙午）无闰月。
      expect(() => lunarMonthDays(2026, 6, true), throwsArgumentError);
    });

    test('月号越界抛 ArgumentError', () {
      expect(() => lunarMonthDays(2026, 0, false), throwsArgumentError);
      expect(() => lunarMonthDays(2026, 13, false), throwsArgumentError);
      expect(() => lunarMonthDays(1899, 1, false), throwsArgumentError);
    });
  });

  group('FestivalPrefRepository', () {
    late FluxLogDatabase db;
    late FluxLogRepositories repos;

    setUp(() {
      db = openInMemoryFluxLogDatabase();
      repos = FluxLogRepositories(db, deviceId: 'dev-b94-pref');
    });

    tearDown(() async {
      await db.close();
    });

    test('无行 ⇒ disabledKeys() 为空（默认全部启用）', () async {
      expect(await repos.festivalPref.disabledKeys(), isEmpty);
    });

    test('setEnabled(k,false) ⇒ 出现在 disabledKeys()，再 true ⇒ 消失', () async {
      await repos.festivalPref.setEnabled('spring_festival', false);
      expect(await repos.festivalPref.disabledKeys(), <String>{
        'spring_festival',
      });

      await repos.festivalPref.setEnabled('spring_festival', true);
      expect(await repos.festivalPref.disabledKeys(), isEmpty);
    });

    test('setEnabled 幂等：同值重复设置只有 1 行', () async {
      await repos.festivalPref.setEnabled('chuxi', false);
      await repos.festivalPref.setEnabled('chuxi', false);
      final rows = await db.customSelect('SELECT COUNT(*) AS c FROM festival_pref')
          .getSingle();
      expect(rows.data['c'], 1);
    });

    test('setAll 批量生效', () async {
      await repos.festivalPref.setAll(<String, bool>{
        'spring_festival': false,
        'mid_autumn_festival': false,
        'new_year': true,
      });
      expect(
        await repos.festivalPref.disabledKeys(),
        <String>{'spring_festival', 'mid_autumn_festival'},
      );
    });

    test('关掉的 key 传给 disabledKeys ⇒ 引擎不再返回它', () async {
      await repos.festivalPref.setEnabled('spring_festival', false);
      final disabled = await repos.festivalPref.disabledKeys();
      expect(
        festivalsOn('2026-02-17', includeLunar: true, disabledKeys: disabled),
        isEmpty,
      );
    });

    test('setEnabled 往 oplog 记一行', () async {
      await repos.festivalPref.setEnabled('xiaonian', false);
      final rows = await db
          .customSelect(
            "SELECT COUNT(*) AS c FROM oplog WHERE entity_table = 'festival_pref'",
          )
          .getSingle();
      expect(rows.data['c'], 1);
    });
  });
}
