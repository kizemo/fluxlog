import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

/// B42 · B1（导航外壳）：判据是「9 项导航每项文本左侧加一枚语义对应、
/// 彼此不重复的 Material 图标」。
///
/// 本文件只盯图标契约，不重复 `shell_nav_rail_test.dart` 的宽度/溢出几何用例：
/// 1. 10 个 id 全部登记 + 值两两不同 + 不落在退化值上；
/// 2. id → IconData 逐项对照（C7 裁决表，改一处就红）；
/// 3. 未登记 id 退化为 `circle_outlined`（不抛异常）；
/// 4. 渲染期：每项文字左侧确实挂着一枚对应该项 id 的 Icon。
void main() {
  /// 契约表（`docs/b42-plan.md` §2 C7 + §6.5.2）。顺序即导航顺序。
  const Map<String, IconData> expectedIcons = <String, IconData>{
    'today': Icons.today,
    'inbox': Icons.checklist,
    'habit_manager': Icons.repeat,
    'blueprint': Icons.architecture,
    'goals': Icons.flag,
    'projects': Icons.folder,
    'learning': Icons.school,
    'calendar': Icons.calendar_month,
    'mood': Icons.self_improvement,
    // B76：`sync` 不再是导航项，也不再登记图标（该项并入设置页标签）。
  };

  group('B42 · C7 导航图标表', () {
    test('9 个导航 id 全部登记图标，且值两两不同', () {
      expect(
        kShellNavIcons.length,
        9,
        reason: 'B76 导航回到 9 项，每项都要有一枚图标',
      );
      expect(
        kShellNavItems.length,
        9,
        reason: 'kShellNavItems 也必须同步到 9 项',
      );

      // 每项都能查到自己的键。
      for (final ShellNavItem item in kShellNavItems) {
        expect(
          kShellNavIcons.containsKey(item.id),
          isTrue,
          reason: '导航项 ${item.id} 缺少图标登记',
        );
      }

      // 不重复：9 项图标值去重后仍是 9 个。
      final Set<IconData> distinct = kShellNavIcons.values.toSet();
      expect(
        distinct.length,
        9,
        reason: '9 项图标必须互不重复（语义对应各自导航项）',
      );

      // 没有任何一项落到退化值上。
      expect(
        distinct.contains(Icons.circle_outlined),
        isFalse,
        reason: 'circle_outlined 是未登记 id 的退化值，不能给正式导航项用',
      );
    });

    test('id → IconData 逐项对照与 C7 裁决表一致', () {
      expect(kShellNavIcons.keys.toList(), expectedIcons.keys.toList());
      for (final MapEntry<String, IconData> entry in expectedIcons.entries) {
        expect(
          shellNavIconFor(entry.key),
          entry.value,
          reason: '导航项 ${entry.key} 的图标应为 ${entry.value.codePoint}',
        );
      }
    });

    test('未登记的 id 退化为 circle_outlined，不抛异常', () {
      expect(shellNavIconFor('mood'), isNot(Icons.circle_outlined));
      expect(shellNavIconFor('no-such-nav-item'), Icons.circle_outlined);
      expect(shellNavIconFor(''), Icons.circle_outlined);
    });

    test('「心态」是第 9 项（末项）、图标 self_improvement；sync 已不是导航项', () {
      expect(kShellNavItems.length, 9);
      expect(kShellNavItems[8].id, 'mood');
      expect(kShellNavItems[8].label, '心态');
      expect(shellNavIconFor(kShellNavItems[8].id), Icons.self_improvement);
      // B76：`sync` 撤出导航 ⇒ 常量清单末项不再是它，图标也退化为退化值。
      expect(kShellNavItems.map((ShellNavItem i) => i.id), isNot(contains('sync')));
      expect(shellNavIconFor('sync'), Icons.circle_outlined);
      // 与第 8 项「日历」的图标不同。
      expect(
        shellNavIconFor('mood'),
        isNot(shellNavIconFor('calendar')),
        reason: '心态与日历必须是两枚不同图标',
      );
    });
  });

  group('B42 · C7 渲染期：图标在文字左侧', () {
    /// 只给真实高度的最小宿主，导航区滚动视口才有界。
    Future<void> pumpNav(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1300, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(DensityProfile.comfortable),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: NavRail.width,
                height: 800,
                child: NavRail(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// 取某项导航文字所在行里唯一那枚 Icon。
    Finder rowOf(String label) => find
        .ancestor(of: find.text(label), matching: find.byType(Row))
        .first;

    Icon iconOf(WidgetTester tester, String label) {
      final Finder icons = find.descendant(
        of: rowOf(label),
        matching: find.byType(Icon),
      );
      expect(
        icons,
        findsOneWidget,
        reason: '导航项「$label」那一行应恰好挂一枚 Icon',
      );
      return tester.widget<Icon>(icons);
    }

    testWidgets('9 项每项都有一枚对应图标，且排在文字左侧', (WidgetTester tester) async {
      await pumpNav(tester);

      for (int i = 0; i < kShellNavItems.length; i++) {
        final ShellNavItem item = kShellNavItems[i];
        final Icon icon = iconOf(tester, item.label);

        expect(
          icon.icon,
          shellNavIconFor(item.id),
          reason: '导航项 ${item.id}（${item.label}）渲染的图标应与图标表一致',
        );

        final double iconLeft = tester.getTopLeft(
          find.descendant(of: rowOf(item.label), matching: find.byType(Icon)),
        ).dx;
        final double textLeft = tester.getTopLeft(find.text(item.label)).dx;
        expect(
          iconLeft,
          lessThan(textLeft),
          reason: '导航项「${item.label}」的图标必须在文字左侧',
        );
      }
    });

    testWidgets('10 项图标左缘对齐同一条竖线（视觉成列）', (WidgetTester tester) async {
      await pumpNav(tester);

      final List<double> lefts = <double>[];
      for (final ShellNavItem item in kShellNavItems) {
        lefts.add(
          tester.getTopLeft(
            find.descendant(of: rowOf(item.label), matching: find.byType(Icon)),
          ).dx,
        );
      }

      expect(lefts, hasLength(9));
      for (final double left in lefts) {
        expect(
          (left - lefts.first).abs(),
          lessThanOrEqualTo(1.0),
          reason: '10 项图标左缘应在同一条竖线上（误差 ≤ 1px），实测：$lefts',
        );
      }
    });
  });
}