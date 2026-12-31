// =============================================================================
// B135 · W1 · 左侧导航滑动式指示器（守卫用例）
// =============================================================================
// 本文件锁住 B135 方案书 §6.5 的 T1–T6：
//   T1 竖排指示条存在、颜色 = `tokens.ink`、宽 = 3、位置与活动行对齐（≤ 1px）
//   T2 切换选中项 ⇒ 指示条 `top` 变化（> 0），且是「滑」过去的（有过渡中态）
//   T3 活动项 `inkWash` 洗底仍**唯一**（指示条不是第二个 inkWash `Material`）
//   T4 既有契约不破：`InkWell` 仍恰 10 个、`NavRail.width` 仍 196
//   T5 reduced-motion（`disableAnimations: true`）⇒ 指示条**瞬时到位**
//   T6 横排模式存在底部 2px 横条指示物，且随选中项移动
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/theme/theme_tokens.dart';

import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

/// 最小宿主：竖排 / 横排导航 + 可切换的当前项。
class _NavHost extends StatefulWidget {
  const _NavHost({
    required this.initialId,
    this.horizontal = false,
    this.disableAnimations = false,
  });

  /// 初始活动项 id。
  final String initialId;

  /// 是否顶栏横排模式。
  final bool horizontal;

  /// 是否开启「减少动态效果」（系统无障碍开关的等价物）。
  final bool disableAnimations;

  @override
  State<_NavHost> createState() => _NavHostState();
}

class _NavHostState extends State<_NavHost> {
  late String _currentId = widget.initialId;

  /// 切到另一项（模拟点导航）。
  void select(String id) => setState(() => _currentId = id);

  @override
  Widget build(BuildContext context) {
    final Widget nav = SizedBox(
      width: widget.horizontal ? 1200 : NavRail.width,
      height: 800,
      child: NavRail(currentId: _currentId, horizontal: widget.horizontal),
    );
    // `MediaQuery` 必须放在 `MaterialApp` **内部**：`WidgetsApp` 会用
    // `MediaQuery.fromView` 覆盖顶层那份（与 `shell_nav_rail_test.dart` 同款）。
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: widget.disableAnimations),
      child: Scaffold(body: Align(alignment: Alignment.topLeft, child: nav)),
    );
  }
}

/// 挂宿主并跑到指示条实测落位。
Future<void> _pumpHost(
  WidgetTester tester, {
  required String initialId,
  bool horizontal = false,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(DensityProfile.comfortable),
      home: _NavHost(
        initialId: initialId,
        horizontal: horizontal,
        disableAnimations: disableAnimations,
      ),
    ),
  );
  await _settle(tester);
}

/// 跑到「指示条实测」落位。
///
/// 实测发生在帧末的 `postFrameCallback` 里（build 阶段还没有布局，读不到
/// `RenderBox` 偏移）⇒ 需要几帧才能把几何写进去。
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 4; i++) {
    await tester.pump();
  }
}

/// 某个导航项的**行盒**（= 活动项那块 `inkWash` 洗底 `Material`）。
Finder _rowOf(WidgetTester tester, String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(Material)).first;

void main() {
  testWidgets('T1 竖排：指示条存在、颜色 = ink、宽 = 3，且与活动行左缘对齐（≤ 1px）', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today');

    final Finder indicator = find.byKey(NavRail.verticalIndicatorKey);
    expect(indicator, findsOneWidget, reason: '活动项必须有滑动指示条');

    // 颜色 = 墨色 `tokens.ink`（§7.1 禁彩色指示条 / 禁紫渐变）。
    final DecoratedBox bar = tester.widget<DecoratedBox>(
      find.descendant(of: indicator, matching: find.byType(DecoratedBox)),
    );
    expect((bar.decoration as BoxDecoration).color, ThemeTokens.light.ink);

    // 宽 = 3px，直角（不是胶囊、不是圆角卡）。
    expect(tester.getSize(indicator).width, 3);

    // 位置与活动行对齐：左缘同一条线、上缘齐平、同高（误差 ≤ 1px）。
    final Rect barRect = tester.getRect(indicator);
    final Rect rowRect = tester.getRect(_rowOf(tester, '日志'));
    expect(
      (barRect.left - rowRect.left).abs(),
      lessThanOrEqualTo(1),
      reason: '指示条左缘必须贴住活动行左缘',
    );
    expect(
      (barRect.top - rowRect.top).abs(),
      lessThanOrEqualTo(1),
      reason: '指示条上缘必须与活动行齐平',
    );
    expect(
      (barRect.height - rowRect.height).abs(),
      lessThanOrEqualTo(1),
      reason: '指示条必须与活动行同高',
    );
  });

  testWidgets('T2 切换选中项：指示条 top 变化（> 0）且是「滑」过去的', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today');
    final Finder indicator = find.byKey(NavRail.verticalIndicatorKey);
    final double topBefore = tester.getRect(indicator).top;

    tester.state<_NavHostState>(find.byType(_NavHost)).select('inbox');
    await tester.pump(); // ① build：新洗底已到位；帧末实测 → setState
    await tester.pump(); // ② build：指示条目标变了 → 动画开始

    // 过渡中：指示条在旧位置与新位置**之间** ⇒ 是滑动，不是瞬移。
    await tester.pump(const Duration(milliseconds: 45));
    final double midTop = tester.getRect(indicator).top;
    final double newRowTop = tester.getRect(_rowOf(tester, '待办')).top;
    expect(
      midTop,
      greaterThan(topBefore),
      reason: '指示条必须朝新活动行方向移动',
    );
    expect(
      midTop,
      lessThan(newRowTop),
      reason: '走了一半时长还没走完 ⇒ 是过渡中态，不是瞬移',
    );

    // 走完：落到新活动行（变化量 ≈ 一个行距，> 0）。
    await tester.pump(const Duration(milliseconds: 200));
    final double endTop = tester.getRect(indicator).top;
    expect((endTop - newRowTop).abs(), lessThanOrEqualTo(1));
    expect(endTop - topBefore, greaterThan(0), reason: '变化量必须 > 0');
  });

  testWidgets('T3 活动项 inkWash 洗底仍唯一：指示条不是第二个 inkWash Material', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today');

    final Finder washed = find.byWidgetPredicate(
      (Widget widget) =>
          widget is Material && widget.color == ThemeTokens.light.inkWash,
    );
    expect(
      washed,
      findsOneWidget,
      reason: '当前页必须且只能用 inkWash 洗底（指示条不得再加一个）',
    );
  });

  testWidgets('T4 既有契约不破：InkWell 仍恰 10 个、栏宽仍 196', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today');

    expect(
      find.byType(InkWell),
      findsNWidgets(10),
      reason: '指示条不得引入可点 / 可聚焦控件',
    );
    expect(NavRail.width, 196);
    expect(tester.getSize(find.byType(NavRail)).width, 196);
  });

  testWidgets('T5 reduced-motion：指示条瞬时到位（一帧内到位，无过渡中态）', (
    WidgetTester tester,
  ) async {
    await _pumpHost(
      tester,
      initialId: 'today',
      disableAnimations: true,
    );
    final Finder indicator = find.byKey(NavRail.verticalIndicatorKey);
    final double topBefore = tester.getRect(indicator).top;

    tester.state<_NavHostState>(find.byType(_NavHost)).select('inbox');
    await tester.pump(); // ① build + 帧末实测 → setState
    await tester.pump(); // ② build：时长为零 ⇒ 立即到位

    final double newRowTop = tester.getRect(_rowOf(tester, '待办')).top;
    expect(
      (tester.getRect(indicator).top - newRowTop).abs(),
      lessThanOrEqualTo(1),
      reason: '减少动态效果 ⇒ 指示条必须瞬时到位',
    );
    expect(newRowTop - topBefore, greaterThan(0));
  });

  testWidgets('T5b 判别性：动效开启时同一时刻仍在过渡中（T5 的瞬时到位不是巧合）', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today');
    final Finder indicator = find.byKey(NavRail.verticalIndicatorKey);
    final double topBefore = tester.getRect(indicator).top;

    tester.state<_NavHostState>(find.byType(_NavHost)).select('inbox');
    await tester.pump();
    await tester.pump();

    // 同样两帧、时钟未走 ⇒ 指示条仍在旧位置（动画刚开始）。
    expect(
      tester.getRect(indicator).top,
      closeTo(topBefore, 0.01),
      reason: '动效开启时不应瞬时到位 ⇒ T5 的断言才有判别性',
    );

    // 走完时长后到位。
    await tester.pump(const Duration(milliseconds: 200));
    final double newRowTop = tester.getRect(_rowOf(tester, '待办')).top;
    expect((tester.getRect(indicator).top - newRowTop).abs(), lessThanOrEqualTo(1));
  });

  testWidgets('T6 横排模式：底部 2px 横条指示物存在，且随选中项移动', (
    WidgetTester tester,
  ) async {
    await _pumpHost(tester, initialId: 'today', horizontal: true);

    final Finder indicator = find.byKey(NavRail.horizontalIndicatorKey);
    expect(indicator, findsOneWidget, reason: '横排模式要有底部横条指示物');
    expect(
      find.byKey(NavRail.verticalIndicatorKey),
      findsNothing,
      reason: '横排模式不画竖排指示条',
    );

    final Rect barRect = tester.getRect(indicator);
    final Rect rowRect = tester.getRect(_rowOf(tester, '日志'));
    expect(barRect.height, 2, reason: '横排指示条 = 底部 2px 横条');
    expect((barRect.left - rowRect.left).abs(), lessThanOrEqualTo(1));
    expect((barRect.width - rowRect.width).abs(), lessThanOrEqualTo(1));
    expect((barRect.bottom - rowRect.bottom).abs(), lessThanOrEqualTo(1));

    // 切换选中项 ⇒ 横条跟着移到新活动项底下。
    tester.state<_NavHostState>(find.byType(_NavHost)).select('inbox');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final Rect moved = tester.getRect(indicator);
    final Rect movedRow = tester.getRect(_rowOf(tester, '待办'));
    expect(
      moved.left,
      greaterThan(barRect.left),
      reason: '横条必须跟着选中项移动',
    );
    expect((moved.left - movedRow.left).abs(), lessThanOrEqualTo(1));
    expect((moved.bottom - movedRow.bottom).abs(), lessThanOrEqualTo(1));
  });
}
