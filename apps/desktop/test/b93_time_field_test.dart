// apps/desktop/test/b93_time_field_test.dart
//
// B93-W2 判别性测试：共用「小时下拉 + 分钟下拉」控件（契约 §3 B1）。
//
// 锁四件事：
//  1. `minuteOfDay == null` ⇒ 两个 hint 出现、分钟下拉**禁用**、清除按钮可见但禁用；
//  2. `minuteOfDay = 570` ⇒ 小时 = 9、分钟 = 30；改小时**沿用**原分钟（8 → 510）；
//  3. 改分钟**沿用**原小时（45 → 585）；清除按钮上抛 `null`；
//  4. `enabled == false` ⇒ 两个下拉与清除按钮全部禁用。
//
// 判别性样本：把分钟下拉的 `hour == null` 条件去掉 ⇒ 用例 1 红；把改小时的
// `minutePart ?? 0` 换成写死 0 ⇒ 用例 2 红；把清除按钮的 `enabled &&` 去掉 ⇒
// 用例 4 红。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/time_field.dart';

Widget _app(Widget child) => L10nScope(
  localizations: AppLocalizations.forLanguage(AppLanguage.zh),
  child: MaterialApp(
    theme: AppTheme.light(DensityProfile.comfortable),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(12), child: child),
    ),
  ),
);

Future<void> _pump(WidgetTester tester, Widget field) async {
  await tester.pumpWidget(_app(field));
  await tester.pump();
}

void main() {
  group('B93-W2 · TimeField', () {
    testWidgets('未选时刻 ⇒ 两个 hint、分钟下拉禁用、清除可见但禁用', (
      WidgetTester tester,
    ) async {
      int? captured;
      int calls = 0;
      await _pump(
        tester,
        TimeField(
          minuteOfDay: null,
          onChanged: (int? value) {
            calls += 1;
            captured = value;
          },
        ),
      );

      expect(find.text('选择小时'), findsOneWidget);
      expect(find.text('选择分钟'), findsOneWidget);

      final DropdownButton<int> hour = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.hourKey),
      );
      expect(hour.value, isNull);
      // 没有小时也能先定小时：小时下拉必须可用。
      expect(hour.onChanged, isNotNull);

      final DropdownButton<int> minute = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.minuteKey),
      );
      expect(minute.value, isNull);
      expect(minute.onChanged, isNull);

      final IconButton clear = tester.widget<IconButton>(
        find.byKey(TimeField.clearKey),
      );
      expect(clear.onPressed, isNull);
      expect(calls, 0);
      expect(captured, isNull);
    });

    testWidgets('570（09:30）⇒ 取值正确；改小时沿用原分钟、改分钟沿用原小时', (
      WidgetTester tester,
    ) async {
      final List<int?> seen = <int?>[];
      await _pump(tester, TimeField(minuteOfDay: 570, onChanged: seen.add));

      final DropdownButton<int> hour = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.hourKey),
      );
      final DropdownButton<int> minute = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.minuteKey),
      );
      expect(hour.value, 9);
      expect(minute.value, 30);
      expect(find.text('选择小时'), findsNothing);

      // 8 点 + 原 30 分 = 510。控件是受控组件，这里不重建，故分钟回调仍绑 9 点。
      hour.onChanged!(8);
      expect(seen.single, 510);

      // 9 点（原值）+ 45 分 = 585。
      minute.onChanged!(45);
      expect(seen.last, 585);

      tester.widget<IconButton>(find.byKey(TimeField.clearKey)).onPressed!();
      expect(seen.last, isNull);
    });

    testWidgets('enabled=false ⇒ 两个下拉与清除按钮全部禁用', (
      WidgetTester tester,
    ) async {
      final List<int?> seen = <int?>[];
      await _pump(
        tester,
        TimeField(minuteOfDay: 600, enabled: false, onChanged: seen.add),
      );

      final DropdownButton<int> hour = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.hourKey),
      );
      final DropdownButton<int> minute = tester.widget<DropdownButton<int>>(
        find.byKey(TimeField.minuteKey),
      );
      expect(hour.value, 10);
      expect(hour.onChanged, isNull);
      expect(minute.onChanged, isNull);
      expect(
        tester.widget<IconButton>(find.byKey(TimeField.clearKey)).onPressed,
        isNull,
      );
      expect(seen, isEmpty);
    });
  });
}
