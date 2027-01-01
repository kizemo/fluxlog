// ignore_for_file: public_member_api_docs
// =============================================================================
// B136 W2 · 日期选择器「选日」共享装置
// =============================================================================
// 用途：b113 的 T4/T5 与「日期无关性」判别用例（`b136_date_independence_test.dart`）
// 共用**同一条**选日路径，避免两处逻辑分叉。
//
// 为什么原来的选法会随日期翻车（根因；SDK 行号见 `reports/b136/w2-report.md`）：
//  1. Material 的月份翻页是**动画**：`_monthScrollDuration = 200ms`
//     （`calendar_date_picker.dart:29`），翻页按钮走
//     `previousPage/nextPage(duration: …)`（:755 / :748），显示月只在
//     `onPageChanged`（:957）时才更新 —— 只 `pump()` 一帧，月份根本没翻过去；
//  2. 旧写法按「几号」盲点 `find.text('${date.day}').first`：那会落到**旧月**的
//     同号日格上（甚至落在屏幕外，tap 静默不命中）。
//
// 本装置的三条硬约束（缺一条，用例就会重新绑回真实日期）：
//  · 翻页后等动画走完（`pump(300ms)` + `pump()`）；
//  · 日格按 Material 自带的 key `ValueKey<DateTime>(该日 00:00)` 定位：年月精确，
//    不可能命中邻月的同号格；`findsOneWidget` 顺带证明它唯一；
//  · 选完由调用方用 `expectDateFieldValue` 断言字段真变了 —— 把「静默没点到」
//    变成响亮失败，而不是让下游断言给出误导性结论。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 等真库流回来 + 动画落定（不用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> settleUi(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 等月份翻页动画走完。
///
/// Material 的月份过渡是 200ms（`calendar_date_picker.dart:29` 的
/// `_monthScrollDuration`），显示月在 `onPageChanged`（:957）里才更新 —— 所以
/// 翻页后必须推进时钟越过动画，否则看到的仍是**旧月**。
Future<void> _pumpMonthScroll(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

/// 通过 Material 日期选择器把字段 [fieldKey] 改成 [date]。
///
/// 选择器的初始月从 `DatePickerDialog.initialDate` 读出，跨月则翻页到目标月
/// 再点**目标年月那一天的日格**（按 Material 自带的 `ValueKey<DateTime>` 定位，
/// 年月精确）；最后点 `OK`（MaterialApp 未配本地化代理 ⇒ 默认英文 OK）。
///
/// [onDayPicked] 在「点完日格、点 OK 之前」触发，供调用方断言那个日格确实
/// 处于选中态（而不是邻月的同号格）。
Future<void> pickDateField(
  WidgetTester tester, {
  required String fieldKey,
  required DateTime date,
  void Function(WidgetTester tester)? onDayPicked,
}) async {
  await tester.tap(find.byKey(ValueKey<String>(fieldKey)));
  await settleUi(tester);
  expect(
    find.byType(DatePickerDialog),
    findsOneWidget,
    reason: '点日期字段必须弹出日期选择器',
  );

  final DatePickerDialog picker = tester.widget<DatePickerDialog>(
    find.byType(DatePickerDialog),
  );
  final DateTime initial = picker.initialDate ?? DateTime(date.year, date.month);
  DateTime shown = DateTime(initial.year, initial.month);
  final DateTime target = DateTime(date.year, date.month);
  while (shown.isAfter(target)) {
    await tester.tap(find.byIcon(Icons.chevron_left));
    await _pumpMonthScroll(tester);
    shown = DateTime(shown.year, shown.month - 1);
  }
  while (shown.isBefore(target)) {
    await tester.tap(find.byIcon(Icons.chevron_right));
    await _pumpMonthScroll(tester);
    shown = DateTime(shown.year, shown.month + 1);
  }

  // 日格 key = `ValueKey<DateTime>(该日 00:00)`：年月精确，不会命中邻月同号格。
  // 必须限定在日格 GridView 内：当目标日是 1 号时，`_DayPicker` 自身也带
  // `ValueKey<DateTime>(month)`（calendar_date_picker.dart:876），与 1 号日格
  // 的 key 相同 ⇒ 不限定范围会命中 2 个 widget。
  final Finder dayCell = find.descendant(
    of: find.byType(GridView),
    matching: find.byKey(
      ValueKey<DateTime>(DateTime(date.year, date.month, date.day)),
    ),
  );
  expect(
    dayCell,
    findsOneWidget,
    reason: '目标月的目标日格必须唯一存在（${date.year}-${date.month}-${date.day}）',
  );
  await tester.ensureVisible(dayCell);
  await tester.pump();
  await tester.tap(dayCell);
  await tester.pump();
  if (onDayPicked != null) {
    onDayPicked(tester);
  }
  await tester.tap(find.widgetWithText(TextButton, 'OK'));
  await settleUi(tester);
}

/// 断言日期字段 [fieldKey] 真的显示 [date]。
///
/// 选日若被静默吞掉（点歪 / 没翻到目标月），这里就会**响亮**失败，而不是
/// 让下游断言给出「文案不对」这种误导性结论。
void expectDateFieldValue(
  WidgetTester tester, {
  required String fieldKey,
  required DateTime date,
}) {
  final Finder field = find.byKey(ValueKey<String>(fieldKey));
  expect(field, findsOneWidget, reason: '日期字段必须存在：$fieldKey');
  expect(
    find.descendant(of: field, matching: find.text(isoDate(date))),
    findsOneWidget,
    reason: '日期字段 $fieldKey 必须真的显示目标日期 ${isoDate(date)}',
  );
}
