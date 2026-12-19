// =============================================================================
// core_data · 农历中文标签判据（B97-W1，派工书 §3 判据 1–7）
// =============================================================================
// 真值来源：
//   - 日名表 / 月名表：派工书 §2.1 / §2.2 **逐字**（本文件自带一份独立副本，
//     不从实现里抄，避免「实现和断言同源」导致假绿）；
//   - 农历日期锚点：既有 `solarToLunar` 的真值（与 `test/b94_festivals_test.dart`
//     的 A6.1 / A6.2 锚点同源），本文件只额外锁住**标签**这一层。
// 纪律（同 b94）：任何一条变红都要先复核期望值，**不许**改期望值让测试变绿。
//
// 与派工书 §3 判据 5 的一处**实测偏差**（已在回报里单列）：
//   派工书把「2026-12-31 = 腊月廿二」当作示例（原文带「之类」），
//   实测（`solarToLunar` + 本仓库农历表）是 **腊月廿三**（2026 腊月初一 =
//   2026-12-09，冬至 2026-12-22 = 腊月十四）。本文件按实测的「廿三」断，
//   断的是标签层：腊月廿三 → 日名「廿三」。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:test/test.dart';

/// 派工书 §2.1 日名表（30 条，逐字）。
const Map<int, String> _dayNames = <int, String>{
  1: '初一',
  2: '初二',
  3: '初三',
  4: '初四',
  5: '初五',
  6: '初六',
  7: '初七',
  8: '初八',
  9: '初九',
  10: '初十',
  11: '十一',
  12: '十二',
  13: '十三',
  14: '十四',
  15: '十五',
  16: '十六',
  17: '十七',
  18: '十八',
  19: '十九',
  20: '二十',
  21: '廿一',
  22: '廿二',
  23: '廿三',
  24: '廿四',
  25: '廿五',
  26: '廿六',
  27: '廿七',
  28: '廿八',
  29: '廿九',
  30: '三十',
};

/// 派工书 §2.2 月名表（12 条，逐字；十一月 = 冬月、十二月 = 腊月）。
const Map<int, String> _monthNames = <int, String>{
  1: '正月',
  2: '二月',
  3: '三月',
  4: '四月',
  5: '五月',
  6: '六月',
  7: '七月',
  8: '八月',
  9: '九月',
  10: '十月',
  11: '冬月',
  12: '腊月',
};

/// `YYYY-MM-DD`（只用于 UTC 扫描）。
String _fmt(DateTime date) => date.toIso8601String().substring(0, 10);

/// 逐日校验：标签必须与 [solarToLunar] 的口径自洽
/// （农历月首日 ⇒ 月名，其余 ⇒ 日名）。返回全部不一致项（空 = 全对）。
List<String> _sweep(DateTime from, DateTime to) {
  final bad = <String>[];
  var d = from;
  while (!d.isAfter(to)) {
    final lunar = solarToLunar(d.year, d.month, d.day);
    final expected = lunar.day == 1
        ? lunarMonthName(lunar.month, isLeapMonth: lunar.isLeapMonth)
        : lunarDayName(lunar.day);
    final actual = lunarDayLabel(d);
    if (actual != expected) {
      bad.add('${_fmt(d)}: "$actual" ≠ "$expected"');
    }
    d = d.add(const Duration(days: 1));
  }
  return bad;
}

void main() {
  group('判据 1 · lunarDayName 逐字日名', () {
    test('1..30 逐字命中派工书 §2.1 日名表', () {
      final bad = <String>[];
      for (final entry in _dayNames.entries) {
        final actual = lunarDayName(entry.key);
        if (actual != entry.value) {
          bad.add('${entry.key} => "$actual"（期望 "${entry.value}"）');
        }
      }
      expect(bad, isEmpty, reason: '日名表不一致：${bad.join(' / ')}');
    });

    test('派工书点名的八档逐字命中', () {
      expect(lunarDayName(1), '初一');
      expect(lunarDayName(10), '初十');
      expect(lunarDayName(11), '十一');
      expect(lunarDayName(19), '十九');
      expect(lunarDayName(20), '二十');
      expect(lunarDayName(21), '廿一');
      expect(lunarDayName(29), '廿九');
      expect(lunarDayName(30), '三十');
    });

    test('11..19 写「十一…十九」，21..29 用「廿」字（两段不混）', () {
      for (var day = 11; day <= 19; day++) {
        expect(
          lunarDayName(day),
          isNot(startsWith('廿')),
          reason: '$day 不该用「廿」字',
        );
      }
      for (var day = 21; day <= 29; day++) {
        expect(
          lunarDayName(day),
          startsWith('廿'),
          reason: '$day 该用「廿」字',
        );
      }
      expect(lunarDayName(20), isNot(startsWith('廿')));
    });
  });

  group('判据 2 · lunarDayName 非法日抛 ArgumentError', () {
    test('0 / 31 / -1 抛 ArgumentError', () {
      expect(() => lunarDayName(0), throwsArgumentError);
      expect(() => lunarDayName(31), throwsArgumentError);
      expect(() => lunarDayName(-1), throwsArgumentError);
    });
  });

  group('判据 3 · lunarMonthName 逐字月名', () {
    test('1..12 逐字命中派工书 §2.2 月名表（十一月=冬月、十二月=腊月）', () {
      final bad = <String>[];
      for (final entry in _monthNames.entries) {
        final actual = lunarMonthName(entry.key);
        if (actual != entry.value) {
          bad.add('${entry.key} => "$actual"（期望 "${entry.value}"）');
        }
      }
      expect(bad, isEmpty, reason: '月名表不一致：${bad.join(' / ')}');
      // 万年历惯例：十一 / 十二**不写**「十一月」「十二月」。
      expect(lunarMonthName(11), isNot('十一月'));
      expect(lunarMonthName(12), isNot('十二月'));
    });

    test('闰月加「闰」前缀', () {
      expect(lunarMonthName(4, isLeapMonth: true), '闰四月');
      expect(lunarMonthName(2, isLeapMonth: true), '闰二月');
      expect(lunarMonthName(6, isLeapMonth: true), '闰六月');
      expect(lunarMonthName(12, isLeapMonth: true), '闰腊月');
      expect(lunarMonthName(11, isLeapMonth: true), '闰冬月');
    });
  });

  group('判据 4 · lunarMonthName 非法月号抛 ArgumentError', () {
    test('0 / 13 抛 ArgumentError', () {
      expect(() => lunarMonthName(0), throwsArgumentError);
      expect(() => lunarMonthName(13), throwsArgumentError);
      expect(() => lunarMonthName(0, isLeapMonth: true), throwsArgumentError);
      expect(() => lunarMonthName(13, isLeapMonth: true), throwsArgumentError);
    });
  });

  group('判据 5 · lunarDayLabel 与 solarToLunar 交叉校验', () {
    test('已知锚点逐字命中', () {
      // 春节 = 正月初一 ⇒ 标签是月名「正月」。
      expect(lunarDayLabel(DateTime(2024, 2, 10)), '正月');
      expect(lunarDayLabel(DateTime(2025, 1, 29)), '正月');
      expect(lunarDayLabel(DateTime(2026, 2, 17)), '正月');
      // 闰二月初一 ⇒ 月名带「闰」。
      expect(lunarDayLabel(DateTime(2023, 3, 22)), '闰二月');
      // 端午 = 五月初五 ⇒ 标签是日名「初五」。
      expect(lunarDayLabel(DateTime(2026, 6, 19)), '初五');
      // 中秋 = 八月十五 ⇒ 标签是日名「十五」。
      expect(lunarDayLabel(DateTime(2026, 9, 25)), '十五');
      // 2026-12-31 = 腊月廿三（实测值；派工书示例写的是「廿二」，见文件头说明）。
      expect(lunarDayLabel(DateTime(2026, 12, 31)), '廿三');
    });

    test('逐日扫描：标签与 solarToLunar(day/month) 自洽', () {
      final bad = <String>[
        ..._sweep(DateTime.utc(2023, 3, 1), DateTime.utc(2023, 4, 30)),
        ..._sweep(DateTime.utc(2024, 2, 1), DateTime.utc(2024, 3, 31)),
        ..._sweep(DateTime.utc(2026, 1, 1), DateTime.utc(2026, 12, 31)),
      ];
      expect(bad, isEmpty, reason: '标签与农历换算不自洽：${bad.join(' / ')}');
    });

    test('农历月首日 ⇒ 月名，其余 ⇒ 日名', () {
      var monthStarts = 0;
      var otherDays = 0;
      // 扫满一个公历年 ⇒ 12 个农历月首日（外加跨年的那一个）都被走到。
      for (var date = DateTime.utc(2026, 1, 1);
          !date.isAfter(DateTime.utc(2026, 12, 31));
          date = date.add(const Duration(days: 1))) {
        final lunar = solarToLunar(date.year, date.month, date.day);
        final label = lunarDayLabel(date);
        if (lunar.day == 1) {
          monthStarts++;
          expect(
            label,
            lunarMonthName(lunar.month, isLeapMonth: lunar.isLeapMonth),
            reason: '${_fmt(date)} 是农历月首日，应给月名',
          );
        } else {
          otherDays++;
          expect(label, lunarDayName(lunar.day),
              reason: '${_fmt(date)} 不是月首日，应给日名');
        }
      }
      expect(monthStarts, greaterThanOrEqualTo(12));
      expect(otherDays, greaterThan(0));
    });
  });

  group('判据 6 · 越界返回空串', () {
    test('1899-12-31 / 2101-01-01 返回空串且不抛', () {
      expect(() => lunarDayLabel(DateTime(1899, 12, 31)), returnsNormally);
      expect(lunarDayLabel(DateTime(1899, 12, 31)), isEmpty);
      expect(() => lunarDayLabel(DateTime(2101, 1, 1)), returnsNormally);
      expect(lunarDayLabel(DateTime(2101, 1, 1)), isEmpty);
    });

    test('区间内侧两端（1900-01-31 / 2100-12-31）返回非空', () {
      expect(lunarDayLabel(DateTime(1900, 1, 30)), isEmpty,
          reason: '1900-01-30 早于引擎下界');
      expect(lunarDayLabel(DateTime(1900, 1, 31)), isNotEmpty);
      expect(lunarDayLabel(DateTime(2100, 12, 31)), isNotEmpty);
      expect(lunarDayLabel(DateTime(2101, 1, 1)), isEmpty);
    });
  });

  group('判据 7 · 闰月月首日带「闰」前缀', () {
    test('四个闰月的月首日标签以「闰」开头', () {
      expect(lunarDayLabel(DateTime(2020, 5, 23)), '闰四月');
      expect(lunarDayLabel(DateTime(2023, 3, 22)), '闰二月');
      expect(lunarDayLabel(DateTime(2025, 7, 25)), '闰六月');
      expect(lunarDayLabel(DateTime(2028, 6, 23)), '闰五月');
    });

    test('闰月的非首日仍是日名（不含「闰」）', () {
      for (var day = 1; day <= 29; day++) {
        final date = DateTime.utc(2023, 3, 22).add(Duration(days: day - 1));
        final lunar = solarToLunar(date.year, date.month, date.day);
        if (!lunar.isLeapMonth || lunar.day == 1) {
          continue;
        }
        final label = lunarDayLabel(date);
        expect(label, lunarDayName(lunar.day), reason: '${_fmt(date)} 是闰月非首日');
        expect(label, isNot(startsWith('闰')),
            reason: '${_fmt(date)} 是闰月非首日，不该带「闰」');
      }
    });
  });

  group('判据 8 · 标签与时区无关', () {
    test('本地时区与 UTC 传入同一日历日 ⇒ 标签一致', () {
      expect(
        lunarDayLabel(DateTime(2026, 2, 17)),
        lunarDayLabel(DateTime.utc(2026, 2, 17)),
      );
      expect(
        lunarDayLabel(DateTime(2023, 3, 22)),
        lunarDayLabel(DateTime.utc(2023, 3, 22)),
      );
    });
  });
}
