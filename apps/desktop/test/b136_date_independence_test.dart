// ignore_for_file: public_member_api_docs
// =============================================================================
// B136 W2 · 选日路径的「日期无关性」判别用例（合成日期 · 跨月 + 跨年）
// =============================================================================
// 为什么要有这个文件：b113 的 T4/T5 过去把「界面今天」绑在**真实时钟**上，
// 于是选日路径（翻月 → 点日格）能不能走通取决于当天是几号 —— 真实今天是当月
// 最后一天时，选一个上个月的日号必翻页，旧的选法（盲点「几号」+ 翻页不过
// 动画）就会点到**旧月的同号日格**上，字段没变 ⇒ 用例变红。这是长期定时炸弹。
//
// 本文件用**合成日期**（「界面今天」由 `todayProvider` 覆盖喂进去）+ **真实**
// `RecurringTaskDialog` 把这条路径钉死：
//   · T1 跨月：界面今天 2026-03-15 → 选 2026-02-28；
//   · T2 跨年：界面今天 2026-01-10 → 选 2025-12-31。
// 两例都断言：
//   ① 日期字段真的变成了目标 ISO 日期（点到了、没被静默吞掉）；
//   ② 被点中的那个日格**属于目标月/目标年**且处于选中态（不是邻月的同号格）。
// 判别性：只要选日路径退回「盲点几号 / 翻页不过动画」，② 立刻失败。
// =============================================================================

import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/recurring_task_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'b136_date_picker_helper.dart';
import 'l10n_harness.dart';

/// 合成「界面今天」：跨月例的起点。
const String _fakeTodayCrossMonth = '2026-03-15';

/// 合成「界面今天」：跨年例的起点。
const String _fakeTodayCrossYear = '2026-01-10';

/// 撑高测试面：对话框与日期选择器在默认 800×600 下会溢出。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 打开循环任务面板的按钮（走真实 `showDialog`）。
class _OpenButton extends StatelessWidget {
  const _OpenButton();

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (BuildContext context) => TextButton(
        onPressed: () => showRecurringTaskDialog(context),
        child: const Text('open-create'),
      ),
    );
  }
}

/// 以合成的「界面今天」打开真实的循环任务面板。
Future<void> _openDialog(
  WidgetTester tester, {
  required String fakeToday,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [todayProvider.overrideWithValue(fakeToday)],
      child: l10nScope(
        MaterialApp(
          theme: AppTheme.light(DensityProfile.comfortable),
          home: Scaffold(
            body: SingleChildScrollView(child: const _OpenButton()),
          ),
        ),
        language: AppLanguage.en,
      ),
    ),
  );
  await settleUi(tester);
  await tester.tap(find.text('open-create'));
  await settleUi(tester);
  expect(find.byType(RecurringTaskDialog), findsOneWidget);
}

/// 断言「被点中的那一天」确实是目标月、目标年的目标日格。
///
/// 定位方式：Material 的日格自带 `ValueKey<DateTime>(该日 00:00)`（年月精确，
/// 不可能命中邻月的同号补位格）；其语义标签形如
/// `28, Saturday, February 28, 2026`（`MaterialLocalizations` 未配本地化代理
/// ⇒ 英文），标签里带月份名与年份，可据此判「属于目标月」。
void _expectTargetDayCellSelected(
  WidgetTester tester,
  DateTime target, {
  required String monthName,
  required String year,
}) {
  final Finder cell = find.byKey(
    ValueKey<DateTime>(DateTime(target.year, target.month, target.day)),
  );
  expect(cell, findsOneWidget, reason: '目标日格必须唯一存在（年月精确）');
  final Finder labelled = find.descendant(
    of: cell,
    matching: find.byWidgetPredicate(
      (Widget w) =>
          w is Semantics && (w.properties.label ?? '').contains('${target.day}'),
    ),
  );
  expect(labelled, findsOneWidget, reason: '目标日格必须带一条日期语义标签');
  final Semantics semantics = tester.widget<Semantics>(labelled);
  expect(
    semantics.properties.selected,
    isTrue,
    reason: '被点中的必须是目标日格本身，而不是邻月的同号格',
  );
  expect(
    semantics.properties.label,
    contains(monthName),
    reason: '目标日格必须属于目标月',
  );
  expect(
    semantics.properties.label,
    contains(year),
    reason: '目标日格必须属于目标年',
  );
}

void main() {
  testWidgets('T1 · 跨月：界面今天 2026-03-15 → 选 2026-02-28（日期无关）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    await _openDialog(tester, fakeToday: _fakeTodayCrossMonth);

    final DateTime target = DateTime(2026, 2, 28);
    await pickDateField(
      tester,
      fieldKey: 'recurring-dialog-start-date',
      date: target,
      onDayPicked: (WidgetTester tester) => _expectTargetDayCellSelected(
        tester,
        target,
        monthName: 'February',
        year: '2026',
      ),
    );

    expectDateFieldValue(
      tester,
      fieldKey: 'recurring-dialog-start-date',
      date: target,
    );
  });

  testWidgets('T2 · 跨年：界面今天 2026-01-10 → 选 2025-12-31（日期无关）', (
    WidgetTester tester,
  ) async {
    _useTallSurface(tester);
    await _openDialog(tester, fakeToday: _fakeTodayCrossYear);

    final DateTime target = DateTime(2025, 12, 31);
    await pickDateField(
      tester,
      fieldKey: 'recurring-dialog-end-date',
      date: target,
      onDayPicked: (WidgetTester tester) => _expectTargetDayCellSelected(
        tester,
        target,
        monthName: 'December',
        year: '2025',
      ),
    );

    expectDateFieldValue(
      tester,
      fieldKey: 'recurring-dialog-end-date',
      date: target,
    );
  });
}
