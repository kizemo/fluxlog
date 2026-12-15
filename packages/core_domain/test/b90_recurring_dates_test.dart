// ignore_for_file: public_member_api_docs
// =============================================================================
// B90-W1 · core_domain 循环任务生效区间（schema v13 的 start_date / end_date）
// =============================================================================
// 判据（红 = … / 绿 = …）：
//   1. 起点当天 / 终点当天被判 false        ⇒ 红（把闭区间写成了开区间）
//   2. 区间外一天被判 true                  ⇒ 红（边界算错）
//   3. null 端被当成「当天」                ⇒ 红（留空必须等于不限）
//   4. 非法日期判 true 或抛异常             ⇒ 红（物化会被脏数据整批中断）
//   5. 起点留空 / 非法时没退回 today        ⇒ 红（「留空 = 添加当天」没实现）
// =============================================================================

import 'package:core_domain/core_domain.dart';
import 'package:test/test.dart';

void main() {
  group('isWithinRecurringRange · 闭区间', () {
    test('区间内的日子为 true', () {
      expect(
        isWithinRecurringRange('2026-03-10', '2026-03-01', '2026-03-31'),
        isTrue,
      );
    });

    test('起点当天与终点当天都算生效（闭区间）', () {
      expect(
        isWithinRecurringRange('2026-03-01', '2026-03-01', '2026-03-31'),
        isTrue,
        reason: '起点当天必须生效（开区间会漏掉用户设的第一天）',
      );
      expect(
        isWithinRecurringRange('2026-03-31', '2026-03-01', '2026-03-31'),
        isTrue,
        reason: '终点当天必须生效（开区间会漏掉截止日）',
      );
    });

    test('起点前一天 / 终点后一天为 false', () {
      expect(
        isWithinRecurringRange('2026-02-28', '2026-03-01', '2026-03-31'),
        isFalse,
      );
      expect(
        isWithinRecurringRange('2026-04-01', '2026-03-01', '2026-03-31'),
        isFalse,
      );
    });

    test('跨年与闰日按日历比较，不按文本长度比较', () {
      expect(
        isWithinRecurringRange('2024-02-29', '2024-01-01', '2024-12-31'),
        isTrue,
        reason: '闰年的 2-29 存在，必须被判为合法且在区间内',
      );
      expect(
        isWithinRecurringRange('2025-01-01', '2024-12-31', '2025-01-02'),
        isTrue,
      );
    });

    test('起点晚于终点时任何合法日期都不生效', () {
      expect(
        isWithinRecurringRange('2026-03-15', '2026-04-01', '2026-03-01'),
        isFalse,
      );
    });
  });

  group('isWithinRecurringRange · null 端', () {
    test('起点为 null ⇒ 不限起点（很久以前也生效）', () {
      expect(isWithinRecurringRange('1990-01-01', null, '2026-03-31'), isTrue);
    });

    test('终点为 null ⇒ 永不截止（很久以后也生效）', () {
      expect(isWithinRecurringRange('2099-12-31', '2026-03-01', null), isTrue);
    });

    test('两端都 null ⇒ 任意合法日期都生效', () {
      expect(isWithinRecurringRange('2026-03-10', null, null), isTrue);
    });

    test('起点 null 时仍受终点约束', () {
      expect(isWithinRecurringRange('2026-04-01', null, '2026-03-31'), isFalse);
    });
  });

  group('isWithinRecurringRange · 非法日期', () {
    test('待判日期非法 ⇒ false（不抛异常）', () {
      for (final String bad in <String>[
        '',
        '   ',
        '2026-3-1',
        '2026/03/01',
        'not-a-date',
        '2026-13-01',
        '2026-02-30',
        '2026-00-10',
        '2026-03-00',
        '2026-02-29',
      ]) {
        expect(
          isWithinRecurringRange(bad, null, null),
          isFalse,
          reason: '非法日期 "$bad" 必须判 false，不能抛异常',
        );
      }
    });

    test('起点或终点非法 ⇒ false（不能当作不限）', () {
      expect(
        isWithinRecurringRange('2026-03-10', 'bad-start', '2026-03-31'),
        isFalse,
      );
      expect(
        isWithinRecurringRange('2026-03-10', '2026-03-01', 'bad-end'),
        isFalse,
      );
    });

    test('合法日期只判年月日，不受前后空白影响', () {
      expect(
        isWithinRecurringRange(' 2026-03-10 ', '2026-03-01', '2026-03-31'),
        isTrue,
        reason: 'Validate.calendarDate 会 trim，函数不该与它口径不一',
      );
    });
  });

  group('effectiveRecurringStartDate', () {
    test('起点为空 ⇒ 退回 today（留空 = 添加当天）', () {
      expect(effectiveRecurringStartDate(null, '2026-03-10'), '2026-03-10');
      expect(effectiveRecurringStartDate('', '2026-03-10'), '2026-03-10');
      expect(effectiveRecurringStartDate('   ', '2026-03-10'), '2026-03-10');
    });

    test('起点非法 ⇒ 退回 today', () {
      expect(effectiveRecurringStartDate('2026-02-30', '2026-03-10'), '2026-03-10');
      expect(effectiveRecurringStartDate('abc', '2026-03-10'), '2026-03-10');
    });

    test('起点合法 ⇒ 原样返回（不做时区/格式改写）', () {
      expect(
        effectiveRecurringStartDate('2026-01-05', '2026-03-10'),
        '2026-01-05',
      );
    });

    test('与 isWithinRecurringRange 同源：算出的起点当天必然生效', () {
      final String start = effectiveRecurringStartDate(null, '2026-03-10');
      expect(isWithinRecurringRange(start, start, null), isTrue);
      expect(isWithinRecurringRange('2026-03-09', start, null), isFalse);
    });
  });
}
