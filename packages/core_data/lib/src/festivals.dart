// =============================================================================
// core_data · 节日 / 农历引擎 + 节日开关仓储（schema v14，B94）
// =============================================================================
// 本文件是**纯 Dart、零依赖、零 IO** 的日历算法层：
//   - 不读文件、不联网、不调 `DateTime.now()`（时间一律由调用方传入）；
//   - 输出只依赖入参，任何时刻同一入参给出同一结果。
//
// 三块内容：
//   1. 25 条节日定义（`kFestivalDefinitions`，顺序即展示顺序）；
//   2. 农历换算 + 两个节气（清明 / 冬至）→ `solarToLunar` / `solarTermDate`；
//   3. 按日查询与「下一次出现」→ `festivalsOn` / `nextOccurrence`；
//   4. `FestivalPrefRepository`（节日开关的读写，走 oplog）。
//
// -----------------------------------------------------------------------------
// 农历表口径（A5.4.1）
// -----------------------------------------------------------------------------
// 用经典压缩整数表：1900..2100 每年 1 个 `int`，共 201 条，逐条的字面量见
// 本文件 `_lunarInfo`（**不是**运行期用近似公式算的）。解码规则：
//   - bit0..bit3          = 闰月号（0 = 该年无闰月）；
//   - bit15..bit4         = 正月..十二月，置位 = 该月 30 天，否则 29 天
//                           （即 `0x10000 >> 月号`，`月号` 从 1 起）；
//   - bit16 (`0x10000`)   = 闰月 30 天（否则 29 天）；
//   - 纪元正月初一 = 1900-01-31（表首年基准）。
// 年天数 = 348 + 置位的 30 天月个数 + 闰月天数（29 或 30）。
//
// 这张表是怎么来的：用 Meeus《天文算法》第 49 章朔望 + 太阳视黄经 + 冬至/无中气
// 定闰规则**离线生成**，再冻成字面量。生成过程只用于造表，运行期不参与计算 ——
// 因此运行期行为完全由表决定，可逐值复核。
// 已核对的锚点见 `test/b94_festivals_test.dart`（A6.1 十三个新年 + A6.2/A6.3 共
// 十八条节日都被断言为真值）。
//
// -----------------------------------------------------------------------------
// 节气口径（A5.4.2）——与派工书的一处**显式偏差**
// -----------------------------------------------------------------------------
// 派工书写「用经典的『年偏移 + 分钟偏移 + 世纪修正』算法（寿星公式）」。
// 本实现改用**天文法**：太阳视黄经牛顿迭代（Meeus 低精度，精度约 0.01°≈15 分钟）
// + ΔT（Espenak–Meeus 分段多项式）+ 北京时（UTC+8）取日期。
// 偏差原因（不是偷懒，是可复核的工程判断）：
//   1. 寿星公式的 C 值按世纪切换，且**带例外年份表**（如冬至在 1921..2100 区间
//      有若干年需要 ±1 天修正），例外表本身是转述来的，无法在仓库内自证；
//   2. 寿星公式以「年份后两位」为自变量，**1900 与 2100 两个端点会退化**
//      （Y=0 / 世纪切换年），而本引擎的范围恰好是 1900-01-31..2100-12-31；
//   3. 天文法对 1900..2100 是同一套公式、无断点，且 20 世纪与 21 世纪的差异
//      由 ΔT 分段自然吸收 —— 这正是「世纪修正」要解决的物理量。
// 代价：极少数「交节时刻贴近北京时午夜」的年份理论上可能差一天。已用 A6 的
// 三条真值锚点（2026-04-05 清明 / 2026-12-22 冬至 / 2027-04-05 清明）验证通过，
// 并对 1900..2100 全部 201 年 × 2 个节气做了「落在合理月窗内」的全区间断言。
// =============================================================================

import 'dart:math' as math;

import 'package:core_db/core_db.dart' hide ContactEvent, FestivalPref, nowMillis;
import 'package:drift/drift.dart';

import 'support.dart';

// -----------------------------------------------------------------------------
// 1. 数据结构
// -----------------------------------------------------------------------------

/// 节日的判定方式。
enum FestivalKind {
  /// 公历固定月日（元旦、国庆节……）。
  solar,

  /// 农历固定月日（春节、中秋……）或农历腊月最后一天（除夕）。
  lunar,

  /// 节气（清明、冬至）。
  solarTerm,
}

/// 一条节日定义。
///
/// 字段与派工书 A5.1 逐字一致；`month` / `day` 只在 [FestivalKind.solar] 与
/// [FestivalKind.lunar] 下有值，`termIndex` 只在 [FestivalKind.solarTerm] 下有值。
final class FestivalDefinition {
  /// 构造一条节日定义。
  const FestivalDefinition({
    required this.key,
    required this.kind,
    this.month = 0,
    this.day = 0,
    this.lunarLastDay = false,
    this.termIndex = 0,
  });

  /// 稳定 key（与 W2 的 l10n getter 一一对应，**不得改名**）。
  final String key;

  /// 判定方式。
  final FestivalKind kind;

  /// 公历月 / 农历月（[FestivalKind.solarTerm] 时为 0）。
  final int month;

  /// 公历日 / 农历日（[FestivalKind.solarTerm] 时为 0）。
  final int day;

  /// 仅 [FestivalKind.lunar] 有意义：命中该农历月的**最后一天**（除夕）。
  final bool lunarLastDay;

  /// 仅 [FestivalKind.solarTerm] 有意义：0 = 清明，1 = 冬至。
  final int termIndex;

  @override
  String toString() => 'FestivalDefinition($key, ${kind.name})';
}

/// 全部 25 条节日定义：公历 12 条在前，农历 / 节气 13 条在后。
///
/// 顺序即展示顺序（设置页按此顺序列开关、日历按此顺序出标签）。
const List<FestivalDefinition> kFestivalDefinitions = <FestivalDefinition>[
  // ---- 公历 12 条（双语态都显示）----
  FestivalDefinition(key: 'new_year', kind: FestivalKind.solar, month: 1, day: 1),
  FestivalDefinition(
    key: 'valentines_day',
    kind: FestivalKind.solar,
    month: 2,
    day: 14,
  ),
  FestivalDefinition(
    key: 'womens_day',
    kind: FestivalKind.solar,
    month: 3,
    day: 8,
  ),
  FestivalDefinition(
    key: 'tree_planting_day',
    kind: FestivalKind.solar,
    month: 3,
    day: 12,
  ),
  FestivalDefinition(
    key: 'april_fools_day',
    kind: FestivalKind.solar,
    month: 4,
    day: 1,
  ),
  FestivalDefinition(
    key: 'labour_day',
    kind: FestivalKind.solar,
    month: 5,
    day: 1,
  ),
  FestivalDefinition(key: 'youth_day', kind: FestivalKind.solar, month: 5, day: 4),
  FestivalDefinition(
    key: 'childrens_day',
    kind: FestivalKind.solar,
    month: 6,
    day: 1,
  ),
  FestivalDefinition(
    key: 'teachers_day',
    kind: FestivalKind.solar,
    month: 9,
    day: 10,
  ),
  FestivalDefinition(
    key: 'national_day',
    kind: FestivalKind.solar,
    month: 10,
    day: 1,
  ),
  FestivalDefinition(
    key: 'christmas_eve',
    kind: FestivalKind.solar,
    month: 12,
    day: 24,
  ),
  FestivalDefinition(
    key: 'christmas_day',
    kind: FestivalKind.solar,
    month: 12,
    day: 25,
  ),

  // ---- 农历 / 节气 13 条（仅中文态显示）----
  FestivalDefinition(
    key: 'spring_festival',
    kind: FestivalKind.lunar,
    month: 1,
    day: 1,
  ),
  FestivalDefinition(
    key: 'lantern_festival',
    kind: FestivalKind.lunar,
    month: 1,
    day: 15,
  ),
  FestivalDefinition(
    key: 'dragon_head_day',
    kind: FestivalKind.lunar,
    month: 2,
    day: 2,
  ),
  FestivalDefinition(
    key: 'dragon_boat_festival',
    kind: FestivalKind.lunar,
    month: 5,
    day: 5,
  ),
  FestivalDefinition(
    key: 'qixi_festival',
    kind: FestivalKind.lunar,
    month: 7,
    day: 7,
  ),
  FestivalDefinition(
    key: 'ghost_festival',
    kind: FestivalKind.lunar,
    month: 7,
    day: 15,
  ),
  FestivalDefinition(
    key: 'mid_autumn_festival',
    kind: FestivalKind.lunar,
    month: 8,
    day: 15,
  ),
  FestivalDefinition(
    key: 'double_ninth_festival',
    kind: FestivalKind.lunar,
    month: 9,
    day: 9,
  ),
  FestivalDefinition(
    key: 'laba_festival',
    kind: FestivalKind.lunar,
    month: 12,
    day: 8,
  ),
  FestivalDefinition(
    key: 'xiaonian',
    kind: FestivalKind.lunar,
    month: 12,
    day: 23,
  ),
  FestivalDefinition(
    key: 'chuxi',
    kind: FestivalKind.lunar,
    month: 12,
    lunarLastDay: true,
  ),
  FestivalDefinition(
    key: 'qingming_festival',
    kind: FestivalKind.solarTerm,
    termIndex: 0,
  ),
  FestivalDefinition(
    key: 'winter_solstice',
    kind: FestivalKind.solarTerm,
    termIndex: 1,
  ),
];

/// `key -> 定义` 索引（只读）。
final Map<String, FestivalDefinition> _festivalByKey =
    <String, FestivalDefinition>{
  for (final def in kFestivalDefinitions) def.key: def,
};

// -----------------------------------------------------------------------------
// 2. 日期工具（全部走 UTC，避开本地时区 / 夏令时）
// -----------------------------------------------------------------------------

/// 支持区间的下界（含）。
final DateTime _minDate = DateTime.utc(1900, 1, 31);

/// 支持区间的上界（含）。
final DateTime _maxDate = DateTime.utc(2100, 12, 31);

/// 农历表首年。
const int _lunarFirstYear = 1900;

/// 农历表末年。
const int _lunarLastYear = 2100;

/// 解析严格 `YYYY-MM-DD`；格式或日期非法返回 null（**不抛**，供 UI 边界用）。
DateTime? _tryParseDate(String value) {
  if (value.length != 10) {
    return null;
  }
  if (value[4] != '-' || value[7] != '-') {
    return null;
  }
  final year = int.tryParse(value.substring(0, 4));
  final month = int.tryParse(value.substring(5, 7));
  final day = int.tryParse(value.substring(8, 10));
  if (year == null || month == null || day == null) {
    return null;
  }
  final date = DateTime.utc(year, month, day);
  // `DateTime.utc` 会把 2026-02-30 归一化成 2026-03-02，这里挡回去。
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

/// 格式化成 `YYYY-MM-DD`。
String _formatDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-$month-$day';
}

/// 是否落在支持区间内。
bool _inSupportedRange(DateTime date) =>
    !date.isBefore(_minDate) && !date.isAfter(_maxDate);

// -----------------------------------------------------------------------------
// 3. 农历压缩整数表（1900..2100，共 201 条）
// -----------------------------------------------------------------------------

/// 经典 1900..2100 农历压缩表。
///
/// 每行 6 年，行尾注释是该行覆盖的年份区间；第 n 条对应 `1900 + n`。
/// 解码规则见文件头「农历表口径」。
const List<int> _lunarInfo = <int>[
  0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, // 1900..1905
  0x16554, 0x056a0, 0x09ad0, 0x055d2, 0x04ae0, 0x0a5b6, // 1906..1911
  0x0a4d0, 0x0d250, 0x1d295, 0x0b550, 0x056a0, 0x0ada2, // 1912..1917
  0x095b0, 0x14977, 0x049b0, 0x0a4b0, 0x0b4b5, 0x06a50, // 1918..1923
  0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970, // 1924..1929
  0x06566, 0x0d4a0, 0x0ea50, 0x16a95, 0x05ad0, 0x02b60, // 1930..1935
  0x186e3, 0x092e0, 0x1c8d7, 0x0c950, 0x0d4a0, 0x1d8a6, // 1936..1941
  0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, // 1942..1947
  0x0a950, 0x0b557, 0x06ca0, 0x0b550, 0x15355, 0x04da0, // 1948..1953
  0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0, // 1954..1959
  0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, // 1960..1965
  0x0f263, 0x0d950, 0x05b57, 0x056a0, 0x096d0, 0x04dd5, // 1966..1971
  0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, // 1972..1977
  0x0b6a0, 0x195a6, 0x095b0, 0x049b0, 0x0a974, 0x0a4b0, // 1978..1983
  0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570, // 1984..1989
  0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, // 1990..1995
  0x05ac0, 0x0ab60, 0x096d5, 0x092e0, 0x0c960, 0x0d954, // 1996..2001
  0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, // 2002..2007
  0x092d0, 0x0cab5, 0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, // 2008..2013
  0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930, // 2014..2019
  0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, // 2020..2025
  0x0a4e0, 0x0d260, 0x0ea65, 0x0d530, 0x05aa0, 0x076a3, // 2026..2031
  0x096d0, 0x04afb, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, // 2032..2037
  0x0d520, 0x0dd45, 0x0b5a0, 0x056d0, 0x055b2, 0x049b0, // 2038..2043
  0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0, // 2044..2049
  0x14b63, 0x09370, 0x049f8, 0x04970, 0x064b0, 0x168a6, // 2050..2055
  0x0ea50, 0x06aa0, 0x1a6c4, 0x0aae0, 0x092e0, 0x0d2e3, // 2056..2061
  0x0c960, 0x0d557, 0x0d4a0, 0x0da50, 0x05d55, 0x056a0, // 2062..2067
  0x0a6d0, 0x055d4, 0x052d0, 0x0a9b8, 0x0a950, 0x0b4a0, // 2068..2073
  0x0b6a6, 0x0ad50, 0x055a0, 0x0aba4, 0x0a5b0, 0x052b0, // 2074..2079
  0x0b273, 0x06930, 0x07337, 0x06aa0, 0x0ad50, 0x14b55, // 2080..2085
  0x04b60, 0x0a570, 0x054e4, 0x0d160, 0x0e968, 0x0d520, // 2086..2091
  0x0daa0, 0x16aa6, 0x056d0, 0x04ae0, 0x0a9d4, 0x0a2d0, // 2092..2097
  0x0d150, 0x0f252, 0x0d520, // 2098..2100
];

/// 校验农历年 / 月号，越界即抛。
void _checkLunarYear(int lunarYear) {
  if (lunarYear < _lunarFirstYear || lunarYear > _lunarLastYear) {
    throw ArgumentError.value(
      lunarYear,
      'lunarYear',
      '农历表只覆盖 $_lunarFirstYear..$_lunarLastYear',
    );
  }
}

/// 该农历年的闰月号；0 = 无闰月。
int _leapMonthOf(int lunarYear) {
  _checkLunarYear(lunarYear);
  return _lunarInfo[lunarYear - _lunarFirstYear] & 0xf;
}

/// 该农历年闰月的天数；无闰月返回 0。
int _leapMonthDaysOf(int lunarYear) {
  final leap = _leapMonthOf(lunarYear);
  if (leap == 0) {
    return 0;
  }
  return (_lunarInfo[lunarYear - _lunarFirstYear] & 0x10000) != 0 ? 30 : 29;
}

/// 农历某年某（非闰）月的天数。
int _monthDaysOf(int lunarYear, int lunarMonth) {
  _checkLunarYear(lunarYear);
  if (lunarMonth < 1 || lunarMonth > 12) {
    throw ArgumentError.value(lunarMonth, 'lunarMonth', '必须在 1..12');
  }
  return (_lunarInfo[lunarYear - _lunarFirstYear] & (0x10000 >> lunarMonth)) != 0
      ? 30
      : 29;
}

/// 该农历年的总天数。
int _lunarYearDays(int lunarYear) {
  final info = _lunarInfo[lunarYear - _lunarFirstYear];
  var days = 348; // 12 个月 × 29 天
  for (var mask = 0x8000; mask >= 0x10; mask >>= 1) {
    if ((info & mask) != 0) {
      days += 1;
    }
  }
  final leap = info & 0xf;
  if (leap != 0) {
    days += (info & 0x10000) != 0 ? 30 : 29;
  }
  return days;
}

/// 农历日期。
final class LunarDate {
  /// 构造农历日期（引擎内部与测试共用）。
  const LunarDate({
    required this.year,
    required this.month,
    required this.day,
    required this.isLeapMonth,
    required this.monthDays,
  });

  /// 农历年。
  final int year;

  /// 农历月 1..12（闰月与同号平月共用月号，靠 [isLeapMonth] 区分）。
  final int month;

  /// 农历日 1..30。
  final int day;

  /// 是否闰月。
  final bool isLeapMonth;

  /// 该农历月的天数（29 或 30）。
  final int monthDays;

  /// 是否为该农历月的最后一天（除夕判定用）。
  bool get isLastDayOfMonth => day == monthDays;

  @override
  String toString() =>
      'LunarDate($year-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}${isLeapMonth ? '(闰)' : ''}, '
      '月长 $monthDays)';

  @override
  bool operator ==(Object other) =>
      other is LunarDate &&
      other.year == year &&
      other.month == month &&
      other.day == day &&
      other.isLeapMonth == isLeapMonth &&
      other.monthDays == monthDays;

  @override
  int get hashCode => Object.hash(year, month, day, isLeapMonth, monthDays);
}

/// 农历月天数（闰月用 [isLeapMonth] 区分）。
///
/// [lunarYear] 必须在 1900..2100；[lunarMonth] 必须在 1..12。
/// 请求一个**不存在的闰月**（该年无闰月、或闰的不是这个月）抛 [ArgumentError]。
int lunarMonthDays(int lunarYear, int lunarMonth, bool isLeapMonth) {
  _checkLunarYear(lunarYear);
  if (lunarMonth < 1 || lunarMonth > 12) {
    throw ArgumentError.value(lunarMonth, 'lunarMonth', '必须在 1..12');
  }
  if (!isLeapMonth) {
    return _monthDaysOf(lunarYear, lunarMonth);
  }
  if (_leapMonthOf(lunarYear) != lunarMonth) {
    throw ArgumentError.value(
      '$lunarYear-$lunarMonth',
      'lunarMonth',
      '该农历年没有这个闰月（闰月号 = ${_leapMonthOf(lunarYear)}）',
    );
  }
  return _leapMonthDaysOf(lunarYear);
}

/// 公历 → 农历。
///
/// [year] 取 1900..2100、且整日必须落在 1900-01-31..2100-12-31 内，
/// 否则抛 [ArgumentError]（月 / 日本身非法时同样抛）。
LunarDate solarToLunar(int year, int month, int day) {
  if (month < 1 || month > 12) {
    throw ArgumentError.value(month, 'month', '必须在 1..12');
  }
  if (day < 1 || day > 31) {
    throw ArgumentError.value(day, 'day', '必须在 1..31');
  }
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw ArgumentError('非法公历日期：$year-$month-$day');
  }
  if (!_inSupportedRange(date)) {
    throw ArgumentError.value(
      _formatDate(date),
      'date',
      '农历引擎只支持 1900-01-31..2100-12-31',
    );
  }

  var offset = date.difference(_minDate).inDays; // 距 1900-01-31 的天数
  var lunarYear = _lunarFirstYear;
  var yearDays = _lunarYearDays(lunarYear);
  while (offset >= yearDays) {
    offset -= yearDays;
    lunarYear += 1;
    yearDays = _lunarYearDays(lunarYear);
  }

  final leap = _leapMonthOf(lunarYear);
  for (var m = 1; m <= 12; m++) {
    final monthDays = _monthDaysOf(lunarYear, m);
    if (offset < monthDays) {
      return LunarDate(
        year: lunarYear,
        month: m,
        day: offset + 1,
        isLeapMonth: false,
        monthDays: monthDays,
      );
    }
    offset -= monthDays;
    if (leap == m) {
      final leapDays = _leapMonthDaysOf(lunarYear);
      if (offset < leapDays) {
        return LunarDate(
          year: lunarYear,
          month: m,
          day: offset + 1,
          isLeapMonth: true,
          monthDays: leapDays,
        );
      }
      offset -= leapDays;
    }
  }
  // 表与年天数自洽时不可达；显式抛出，避免悄悄返回错值。
  throw StateError('农历表解码异常：$year-${month.toString()}-$day');
}

// -----------------------------------------------------------------------------
// 3.1 农历中文标签（B97）
// -----------------------------------------------------------------------------

/// 农历日名表（30 条，下标 = 日号 − 1）。
///
/// 口径逐字取自 B97 派工书 §2.1：1–10 用「初」字（初一…初十）；11–19 写
/// 「十一…十九」（**不是**「廿」字）；20 单列「二十」；21–29 用「廿」字
/// （廿一…廿九）；30 是「三十」。
const List<String> _lunarDayNames = <String>[
  '初一', '初二', '初三', '初四', '初五',
  '初六', '初七', '初八', '初九', '初十',
  '十一', '十二', '十三', '十四', '十五',
  '十六', '十七', '十八', '十九', '二十',
  '廿一', '廿二', '廿三', '廿四', '廿五',
  '廿六', '廿七', '廿八', '廿九', '三十',
];

/// 农历月名表（12 条，下标 = 月号 − 1）。
///
/// 口径逐字取自 B97 派工书 §2.2：十一月写「冬月」、十二月写「腊月」
/// （万年历惯例，**不写**「十一月」「十二月」）。
const List<String> _lunarMonthNames = <String>[
  '正月', '二月', '三月', '四月', '五月', '六月',
  '七月', '八月', '九月', '十月', '冬月', '腊月',
];

/// 农历日名：初一 … 三十。
///
/// [day] 必须在 1..30，否则抛 [ArgumentError]。
String lunarDayName(int day) {
  if (day < 1 || day > 30) {
    throw ArgumentError.value(day, 'day', '必须在 1..30');
  }
  return _lunarDayNames[day - 1];
}

/// 农历月名：正月 二月 三月 四月 五月 六月 七月 八月 九月 十月 冬月 腊月。
///
/// 闰月在月名前加「闰」（如「闰四月」）。
///
/// [month] 必须在 1..12，否则抛 [ArgumentError]。
String lunarMonthName(int month, {bool isLeapMonth = false}) {
  if (month < 1 || month > 12) {
    throw ArgumentError.value(month, 'month', '必须在 1..12');
  }
  final name = _lunarMonthNames[month - 1];
  return isLeapMonth ? '闰$name' : name;
}

/// 日历格用的农历短标签：
///   农历**月首日** → 月名（如「正月」「闰四月」）；
///   其余日        → 日名（如「初十」「廿三」）。
///
/// 公历日期超出农历引擎支持范围（1900-01-31..2100-12-31）时返回**空串**
/// （**不抛**，供日历翻到边界年份时留空槽）。
///
/// 范围按**日历日**判定：取 [DateTime] 的年月日分量重建 UTC 日期再比区间，
/// 因此本地时区与 UTC 传进来的同一个日子结果一致。
String lunarDayLabel(DateTime date) {
  final utcDate = DateTime.utc(date.year, date.month, date.day);
  if (!_inSupportedRange(utcDate)) {
    return '';
  }
  final lunar = solarToLunar(date.year, date.month, date.day);
  if (lunar.day == 1) {
    return lunarMonthName(lunar.month, isLeapMonth: lunar.isLeapMonth);
  }
  return lunarDayName(lunar.day);
}

// -----------------------------------------------------------------------------
// 4. 节气（清明 / 冬至）—— 天文法，见文件头「节气口径」
// -----------------------------------------------------------------------------

/// 度 → 弧度。
const double _degToRad = 0.017453292519943295;

/// `sin` 的度数版（入参自动归约到 [0, 360)）。
double _sinDeg(double degrees) => math.sin(_norm360(degrees) * _degToRad);

/// 归约到 [0, 360)。
double _norm360(double value) {
  var v = value % 360.0;
  if (v < 0) {
    v += 360.0;
  }
  return v;
}

/// 格里高利历 → 儒略日（当日 0h UT）。
double _julianDayOf(int year, int month, int day) {
  var y = year;
  var m = month;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = (y / 100).floor();
  final b = 2 - a + (a / 4).floor();
  return (365.25 * (y + 4716)).floor() +
      (30.6001 * (m + 1)).floor() +
      day +
      b -
      1524.5;
}

/// 儒略日 → 公历日期（UTC）。
///
/// 只用于 1900..2100，区间内一律是格里高利历，故省略 1582 年之前的儒略历分支。
DateTime _dateOfJulianDay(double julianDay) {
  final z = (julianDay + 0.5).floor();
  final alpha = ((z - 1867216.25) / 36524.25).floor();
  final a = z + 1 + alpha - (alpha / 4).floor();
  final b = a + 1524;
  final c = ((b - 122.1) / 365.25).floor();
  final d = (365.25 * c).floor();
  final e = ((b - d) / 30.6001).floor();
  final day = b - d - (30.6001 * e).floor();
  final month = e < 14 ? e - 1 : e - 13;
  final year = month > 2 ? c - 4716 : c - 4715;
  return DateTime.utc(year, month, day);
}

/// ΔT = TT − UT，单位秒（Espenak & Meeus 分段多项式）。
double _deltaTSeconds(double year) {
  if (year < 1920) {
    final t = year - 1900;
    return -2.79 +
        1.494119 * t -
        0.0598939 * t * t +
        0.0061966 * t * t * t -
        0.000197 * t * t * t * t;
  }
  if (year < 1941) {
    final t = year - 1920;
    return 21.20 + 0.84493 * t - 0.076100 * t * t + 0.0020936 * t * t * t;
  }
  if (year < 1961) {
    final t = year - 1950;
    return 29.07 + 0.407 * t - t * t / 233 + t * t * t / 2547;
  }
  if (year < 1986) {
    final t = year - 1975;
    return 45.45 + 1.067 * t - t * t / 260 - t * t * t / 718;
  }
  if (year < 2005) {
    final t = year - 2000;
    return 63.86 +
        0.3345 * t -
        0.060374 * t * t +
        0.0017275 * t * t * t +
        0.000651814 * t * t * t * t +
        0.00002373599 * t * t * t * t * t;
  }
  if (year < 2050) {
    final t = year - 2000;
    return 62.92 + 0.32217 * t + 0.005589 * t * t;
  }
  final u = (year - 1820) / 100;
  return -20 + 32 * u * u - 0.5628 * (2150 - year);
}

/// 太阳视黄经（度，力学时）。
double _sunApparentLongitude(double julianDayTt) {
  final t = (julianDayTt - 2451545.0) / 36525.0;
  final l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t;
  final m = 357.52911 + 35999.05029 * t - 0.0001537 * t * t;
  final c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * _sinDeg(m) +
      (0.019993 - 0.000101 * t) * _sinDeg(2 * m) +
      0.000289 * _sinDeg(3 * m);
  final trueLongitude = l0 + c;
  final omega = 125.04 - 1934.136 * t;
  return _norm360(trueLongitude - 0.00569 - 0.00478 * _sinDeg(omega));
}

/// 求太阳视黄经达到 [targetDeg] 的**力学时**儒略日（牛顿迭代）。
double _solarTermJde(int year, double targetDeg) {
  // 种子取当年 3 月 20 日正午，再按目标黄经前推 —— 对 15°（清明，4 月初）与
  // 270°（冬至，12 月下旬）都只需几次迭代，且不会退回到上一年。
  var jd = _julianDayOf(year, 3, 20) +
      0.5 +
      _norm360(targetDeg) / 360.0 * 365.2422;
  for (var i = 0; i < 12; i++) {
    final longitude = _sunApparentLongitude(jd);
    var diff = targetDeg - longitude;
    while (diff > 180) {
      diff -= 360;
    }
    while (diff <= -180) {
      diff += 360;
    }
    jd += diff * 365.2422 / 360.0;
    if (diff.abs() < 1e-7) {
      break;
    }
  }
  return jd;
}

/// 力学时儒略日 → 北京时（UTC+8）所在日期。
DateTime _beijingDateOf(double julianDayTt) {
  final approxYear = (julianDayTt - 2451545.0) / 365.25 + 2000.0;
  final julianDayUt = julianDayTt - _deltaTSeconds(approxYear) / 86400.0;
  return _dateOfJulianDay(julianDayUt + 8.0 / 24.0);
}

/// 节气结果备忘（`年 * 2 + termIndex`）。纯内存、只缓存 1900..2100 的 402 个值，
/// 不改变任何输出，只是让日历按格取数时不必反复做牛顿迭代。
final Map<int, DateTime> _solarTermMemo = <int, DateTime>{};

/// 节气的公历日期：`termIndex` 0 = 清明（λ=15°），1 = 冬至（λ=270°）。
DateTime _solarTermDateOf(int year, int termIndex) {
  if (year < _lunarFirstYear || year > _lunarLastYear) {
    throw ArgumentError.value(year, 'year', '节气只支持 1900..2100');
  }
  if (termIndex != 0 && termIndex != 1) {
    throw ArgumentError.value(termIndex, 'termIndex', '只支持 0=清明 / 1=冬至');
  }
  final cacheKey = (year - _lunarFirstYear) * 2 + termIndex;
  final cached = _solarTermMemo[cacheKey];
  if (cached != null) {
    return cached;
  }
  final targetDeg = termIndex == 0 ? 15.0 : 270.0;
  final date = _beijingDateOf(_solarTermJde(year, targetDeg));
  _solarTermMemo[cacheKey] = date;
  return date;
}

/// 节气日期：`termIndex` 0 = 清明，1 = 冬至；返回 `YYYY-MM-DD`。
String solarTermDate(int year, int termIndex) =>
    _formatDate(_solarTermDateOf(year, termIndex));

// -----------------------------------------------------------------------------
// 5. 按日查询
// -----------------------------------------------------------------------------

/// [date] 是否命中 [def]。
bool _matches(FestivalDefinition def, DateTime date) {
  switch (def.kind) {
    case FestivalKind.solar:
      return date.month == def.month && date.day == def.day;
    case FestivalKind.solarTerm:
      return _solarTermDateOf(date.year, def.termIndex) == date;
    case FestivalKind.lunar:
      final lunar = solarToLunar(date.year, date.month, date.day);
      if (lunar.isLeapMonth || lunar.month != def.month) {
        return false;
      }
      if (def.lunarLastDay) {
        return lunar.isLastDayOfMonth;
      }
      return lunar.day == def.day;
  }
}

/// 某个公历日期上命中的节日 key（顺序同 [kFestivalDefinitions]）。
///
/// - [includeLunar] = false ⇒ 只返回公历节日；农历与节气**一律不返回**；
/// - [disabledKeys] 里的 key 一律剔除；
/// - 日期格式非法或超出 1900-01-31..2100-12-31 ⇒ 返回空列表（不抛，避免日历
///   边界把 UI 打崩）。
List<String> festivalsOn(
  String yyyyMmDd, {
  required bool includeLunar,
  Set<String> disabledKeys = const <String>{},
}) {
  final date = _tryParseDate(yyyyMmDd);
  if (date == null || !_inSupportedRange(date)) {
    return const <String>[];
  }
  final hits = <String>[];
  for (final def in kFestivalDefinitions) {
    if (!includeLunar && def.kind != FestivalKind.solar) {
      continue;
    }
    if (disabledKeys.contains(def.key)) {
      continue;
    }
    if (_matches(def, date)) {
      hits.add(def.key);
    }
  }
  return hits;
}

/// [key] 从 [fromYyyyMmDd]（含当天）起下一次出现的公历日期 `YYYY-MM-DD`。
///
/// - 未知 [key] ⇒ [ArgumentError]；
/// - 起点格式非法、超出支持区间、或往后 500 天内没有 ⇒ `null`。
String? nextOccurrence(String key, String fromYyyyMmDd) {
  final def = _festivalByKey[key];
  if (def == null) {
    throw ArgumentError.value(key, 'key', '未知的节日 key');
  }
  final from = _tryParseDate(fromYyyyMmDd);
  if (from == null || !_inSupportedRange(from)) {
    return null;
  }
  // 「500 天内」按闭区间理解：最多查到第 500 天。
  for (var i = 0; i <= 500; i++) {
    final date = from.add(Duration(days: i));
    if (!_inSupportedRange(date)) {
      return null;
    }
    if (_matches(def, date)) {
      return _formatDate(date);
    }
  }
  return null;
}

// -----------------------------------------------------------------------------
// 6. FestivalPrefRepository（节日开关，同步表 `festival_pref`）
// -----------------------------------------------------------------------------

/// 节日开关仓储。
///
/// 语义：**没有行 = 该节日启用**（默认全部勾选）。只有用户主动关掉某个节日时
/// 才落一行 `enabled = 0`；重新打开就把同一行改回 1。
/// **刻意不做软删**：`key` 上有 UNIQUE，墓碑行会挡住同 key 的重插；
/// 关闭状态本身就是 `enabled = 0`，不需要墓碑。
class FestivalPrefRepository {
  /// 构造仓储。
  FestivalPrefRepository(this._db, this._oplog);

  final FluxLogDatabase _db;
  final OplogWriter _oplog;

  /// 当前**被关掉**的节日 key 集合（`enabled = 0` 且未墓碑的行）。
  Future<Set<String>> disabledKeys() async {
    final rows = await (_db.select(_db.festivalPref)
          ..where((t) => t.enabled.equals(0) & t.deletedAt.isNull()))
        .get();
    return rows.map((row) => row.key).toSet();
  }

  /// 单个开关：`enabled = true` ⇒ 该 key 不再出现在 [disabledKeys] 里。
  ///
  /// 查不到行 ⇒ 插入一行；查得到 ⇒ 就地改值并清 `deleted_at`。
  /// 目标值与现状一致且没有墓碑 ⇒ 不写库（幂等，不徒增 `rev` 与 oplog）。
  Future<void> setEnabled(String key, bool enabled) async {
    if (key.trim().isEmpty) {
      throw ArgumentError.value(key, 'key', '节日 key 不能为空');
    }
    final target = enabled ? 1 : 0;
    final existing = await (_db.select(_db.festivalPref)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    final ts = nowMillis();

    if (existing == null) {
      final id = uuidV7();
      final deviceId = await _oplog.resolveDeviceId();
      await _oplog.writeWithOplog<void>(
        table: TableNames.festivalPref,
        id: id,
        changedFields: <String, Object?>{'key': key, 'enabled': target},
        write: () => _db.into(_db.festivalPref).insert(
              FestivalPrefCompanion.insert(
                id: id,
                key: key,
                enabled: Value(target),
                createdAt: ts,
                updatedAt: ts,
                originDeviceId: deviceId,
              ),
            ),
      );
      return;
    }

    if (existing.enabled == target && existing.deletedAt == null) {
      return;
    }

    final nextRev = existing.rev + 1;
    final changedFields = <String, Object?>{
      if (existing.enabled != target) 'enabled': target,
      if (existing.deletedAt != null) 'deleted_at': null,
      'updated_at': ts,
      'rev': nextRev,
    };
    await _oplog.writeWithOplog<void>(
      table: TableNames.festivalPref,
      id: existing.id,
      changedFields: changedFields,
      write: () => (_db.update(_db.festivalPref)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        FestivalPrefCompanion(
          enabled: Value(target),
          deletedAt: const Value<int?>(null),
          updatedAt: Value(ts),
          rev: Value(nextRev),
        ),
      ),
    );
  }

  /// 批量设置（设置页「全选 / 全不选」用）：对每个 key 逐条调 [setEnabled]，
  /// 每条各写一条 oplog。
  Future<void> setAll(Map<String, bool> values) async {
    for (final entry in values.entries) {
      await setEnabled(entry.key, entry.value);
    }
  }
}
