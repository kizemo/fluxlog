// =============================================================================
// core_domain · 循环任务的纯领域工具
// =============================================================================
// 本文件只做两件与 IO 无关的事，因此可以放在领域层并被 UI / 仓储共同复用：
//   1. `weekday_mask` 的位序换算（**bit0 = 周一** … bit6 = 周日，取值 0..127）；
//   2. 「一天中的第几分钟」（0..1439）↔ `HH:mm` 文本的互转；
//   3. 生效区间的判定与起始日归一（schema v13 的 `start_date` / `end_date`）。
//
// 位序为什么以**周一**为 bit0：
//   Dart 的 `DateTime.weekday` 是 1=周一 … 7=周日，`bit = 1 << (weekday - 1)`
//   是最短的一条映射；若以周日为 bit0，映射里就要多一次取模，容易写错。
//   换算只在 [WeekdayMask.bitOf] 一处发生，其余代码一律走这个函数。
//
// 时间为什么存「分钟数」而不是 `HH:mm` 文本：
//   排期比较、排序、加时长都要做算术，文本每次都要解析；而且 `plan_item` 的
//   `planned_start` / `planned_end` 本来就是毫秒时间戳，分钟数离它更近。
//   文本形式只在**输入与展示**两个边界出现，边界上各转一次即可。
// =============================================================================

import 'entities.dart';

/// 星期位掩码工具。
///
/// 掩码是 7 位整数：bit0 = 周一、bit1 = 周二、…、bit6 = 周日。
/// 合法范围 0..127；0 表示「一天都不排」，仓储层会拒绝这种任务（见
/// `RecurringRepository.create` 的校验）。
abstract final class WeekdayMask {
  /// 周一（bit0）。
  static const int monday = 1 << 0;

  /// 周二（bit1）。
  static const int tuesday = 1 << 1;

  /// 周三（bit2）。
  static const int wednesday = 1 << 2;

  /// 周四（bit3）。
  static const int thursday = 1 << 3;

  /// 周五（bit4）。
  static const int friday = 1 << 4;

  /// 周六（bit5）。
  static const int saturday = 1 << 5;

  /// 周日（bit6）。
  static const int sunday = 1 << 6;

  /// 一天都不排（空掩码）。
  static const int none = 0;

  /// 工作日：周一至周五（`0x1F` = 31）。
  static const int workdays = monday | tuesday | wednesday | thursday | friday;

  /// 周末：周六 + 周日（`0x60` = 96）。
  static const int weekend = saturday | sunday;

  /// 每天（`0x7F` = 127）。
  static const int all =
      monday |
      tuesday |
      wednesday |
      thursday |
      friday |
      saturday |
      sunday;

  /// 掩码上界（7 位全开）。
  static const int maxValue = all;

  /// 掩码是否落在合法范围 0..127。
  static bool isValid(int mask) => mask >= none && mask <= maxValue;

  /// ISO 星期（1 = 周一 … 7 = 周日）对应的单个比特。
  static int bitOf(int isoWeekday) {
    if (isoWeekday < 1 || isoWeekday > 7) {
      throw ArgumentError.value(isoWeekday, 'isoWeekday', '必须在 1..7');
    }
    return 1 << (isoWeekday - 1);
  }

  /// 掩码是否包含某个 ISO 星期（1 = 周一 … 7 = 周日）。
  static bool includes(int mask, int isoWeekday) =>
      (mask & bitOf(isoWeekday)) != 0;

  /// 掩码里选中的 ISO 星期列表（升序，1..7）。
  static List<int> weekdaysOf(int mask) => <int>[
    for (var weekday = 1; weekday <= 7; weekday++)
      if (includes(mask, weekday)) weekday,
  ];

  /// 某个日期落在星期几上的单比特（用来判断「今天是否该排」）。
  static int bitOfDate(DateTime date) => bitOf(date.weekday);

  // Task 68 W9：掩码 → 文案的映射已迁到 l10n（星期名 `mon`…`sun` + 整词
  // `every` / `workdays` / `weekend` / `none`）。域层只留结构化取值：
  // `weekdaysOf(mask)` 逐日给出 ISO 星期，拼接与分隔符都由调用方按语种决定。
}

/// 一天的分钟数（`00:00` 到 `23:59` 共 1440 个取值点）。
const int minutesPerDay = 1440;

/// 把「一天中的第几分钟」格式化成 `HH:mm`。
///
/// 越界直接抛 [ArgumentError]：这是**程序内部**的取值，越界属于 bug，
/// 不该像解析用户输入那样静默兜底。
String formatMinuteOfDay(int minuteOfDay) {
  if (minuteOfDay < 0 || minuteOfDay >= minutesPerDay) {
    throw ArgumentError.value(
      minuteOfDay,
      'minuteOfDay',
      '必须在 0..1439',
    );
  }
  final hour = (minuteOfDay ~/ 60).toString().padLeft(2, '0');
  final minute = (minuteOfDay % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// 把用户输入的 `HH:mm` / `H:mm` 解析成「一天中的第几分钟」。
///
/// 非法输入返回 null（不抛异常）—— 与 `parseIsoDate` / 枚举 `fromCode` 的
/// 约定一致：解析用户输入不该把界面搞崩，错误由调用方就地显示。
int? parseMinuteOfDay(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 2) {
    return null;
  }
  if (parts[0].isEmpty || parts[1].length != 2) {
    return null;
  }
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) {
    return null;
  }
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return null;
  }
  return hour * 60 + minute;
}

/// 判断某一天是否落在循环规则的生效区间内（**闭区间**）。
///
/// 日期一律是 `'YYYY-MM-DD'` 文本（与 schema 的 `start_date` / `end_date` 同口径）。
/// [startDate] / [endDate] 为 null 表示该侧不设限（null 起点 = 不限起点，
/// null 终点 = 永不截止）。**非法日期一律判 false**（不抛异常），
/// 这样物化循环里不会因为一行脏数据整批中断。
///
/// 这是 core_data（物化过滤）与 UI（预览）**共用**的唯一实现 —— 不要在别处
/// 再写一份，否则「区间边界算不算生效」会出现两套口径。
bool isWithinRecurringRange(String date, String? startDate, String? endDate) {
  final day = _tryParseCalendarDate(date);
  if (day == null) {
    return false;
  }
  if (startDate != null) {
    final start = _tryParseCalendarDate(startDate);
    if (start == null || day.isBefore(start)) {
      return false;
    }
  }
  if (endDate != null) {
    final end = _tryParseCalendarDate(endDate);
    if (end == null || day.isAfter(end)) {
      return false;
    }
  }
  return true;
}

/// 算出循环规则**实际生效的起始日**（`'YYYY-MM-DD'`）。
///
/// [startDate] 为空或非法 ⇒ 返回 [today]（即「留空 = 添加当天」）；
/// 非空且合法 ⇒ 原样返回 [startDate]。
///
/// 与 [isWithinRecurringRange] 同源：物化前先算出生效起点，再判断区间，
/// 避免「起点留空」在 UI 与物化两处各自解释成不同日子。
String effectiveRecurringStartDate(String? startDate, String today) {
  if (startDate != null && _tryParseCalendarDate(startDate) != null) {
    return startDate;
  }
  return today;
}

/// `'YYYY-MM-DD'` → 当日零点的 `DateTime`；非法（含不存在的日子）返回 null。
///
/// 校验规则直接复用 [Validate.calendarDate]（同一套闰年 / 月末判断），
/// 只是把「抛异常」换成「返回 null」——域层纯函数不该为了判非法而抛。
DateTime? _tryParseCalendarDate(String value) {
  final String v;
  try {
    v = Validate.calendarDate(value, 'date');
  } on DomainValidationException {
    return null;
  }
  return DateTime(
    int.parse(v.substring(0, 4)),
    int.parse(v.substring(5, 7)),
    int.parse(v.substring(8, 10)),
  );
}