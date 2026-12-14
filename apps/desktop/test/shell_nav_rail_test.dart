import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';

import 'package:fluxlog/src/widgets/shell/app_top_bar.dart';
import 'package:fluxlog/src/widgets/shell/nav_rail.dart';

/// 包一层最小宿主：只有真实高度，导航区的滚动视口才有界。
Future<void> _pumpNav(
  WidgetTester tester, {
  String? currentId,
  ValueChanged<String>? onSelected,
  bool horizontal = false,
}) async {
  // 测试默认视口只有 800 宽，横排模式要 1200 必须先把视口撑开。
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(DensityProfile.comfortable),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: horizontal ? 1200 : NavRail.width,
            height: 800,
            child: NavRail(
              currentId: currentId,
              onSelected: onSelected,
              horizontal: horizontal,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 挂一个**同时含顶栏与左导航**的最小宿主。
///
/// B67 的判据「全局只有一块方形品牌资产」必须把顶栏和导航栏放进**同一棵树**
/// 里数，否则数不到「重复」这件事本身。
Future<void> _pumpShell(
  WidgetTester tester, {
  String? currentId,
  ValueChanged<String>? onSelected,
}) async {
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(DensityProfile.comfortable),
      home: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppTopBar(isMaximized: ValueNotifier<bool>(false)),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: NavRail.width,
                  height: 800,
                  child: NavRail(
                    currentId: currentId,
                    onSelected: onSelected,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 按指定文字缩放挂竖排 `NavRail`。
///
/// `ACTLOG_TEXT_SCALE=2` 的等价物就是 `MediaQuery.textScaler` 变成
/// `TextScaler.linear(2)`（见 `lib/src/app.dart`）。注意 MediaQuery 必须放在
/// `MaterialApp` **内部**：`WidgetsApp` 会用 `MediaQuery.fromView` 覆盖顶层那份，
/// 套在外面不会生效。
Future<void> _pumpNavScaled(WidgetTester tester, {required double scale}) async {
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(DensityProfile.comfortable),
      home: Builder(
        builder: (BuildContext context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: NavRail.width,
                height: 800,
                child: const NavRail(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 从主题取 `labelSmall` 的实际字号（不猜、不硬编码）。
double _labelSizeOf(WidgetTester tester, Finder anchor) =>
    Theme.of(tester.element(anchor)).textTheme.labelSmall?.fontSize ??
    DensityProfile.comfortable.labelSize;

/// B42 起的九项导航文案（`docs/b42-plan.md` §2 C7）。
const List<String> _navLabels = <String>[
  '日志',
  '待办',
  '习惯',
  '蓝图',
  '目标',
  '项目',
  '学习',
  '日历',
  '心态',
];

void main() {
  testWidgets('竖排导航渲染 9 项、不再渲染序号', (WidgetTester tester) async {
    await _pumpNav(tester);

    expect(NavRail.width, 196);
    for (final String label in _navLabels) {
      expect(find.text(label), findsOneWidget, reason: '缺少导航项 $label');
    }
    // B41 / B1：导航不再渲染 mono 序号 ⇒ 01–09 全部不存在。
    for (final String index
        in <String>['01', '02', '03', '04', '05', '06', '07', '08', '09']) {
      expect(find.text(index), findsNothing, reason: '不应出现序号 $index');
    }
    // B66：中文态品牌块 = 主标题「知行日志」+ 副标题 `FluxLog`（B67 起为纯文字）。
    expect(find.text('知行日志'), findsOneWidget);
    expect(find.text('FluxLog'), findsOneWidget);
    // Task 72 / D-72-a：左栏底部常驻的快捷键底注已删除，竖排也不再出现。
    expect(find.text('页面切换'), findsNothing);
  });

  testWidgets('B67 品牌块：不再重复画方块，主标题左缘仍是 20（与顶栏方块同一基准线）', (
    WidgetTester tester,
  ) async {
    await _pumpNav(tester);

    // ① 导航栏品牌块**不再有**方形品牌资产（用户 2026-12-08 真机反馈：主标题
    //    上方出现两个重复的 1:1 图标 ⇒ 重复的那一块在导航栏，已删）。
    //    两份资产（深褐底 / 浅褐底）都要查：B68 起浅色主题用的是
    //    `brand_tile_dark.png`，只查一份会让「导航栏画了另一份」蒙混过关。
    for (final String assetName in <String>[
      'assets/brand_tile.png',
      'assets/brand_tile_dark.png',
    ]) {
      final Finder tile = find.byWidgetPredicate(
        (Widget w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName == assetName,
      );
      expect(tile, findsNothing, reason: '竖排品牌块不得再渲染方形品牌资产 $assetName');
    }

    // ② 品牌块里连一张图片都不该有（判别性：任何图片回归本用例都红）。
    expect(
      find.descendant(of: find.byType(NavRail), matching: find.byType(Image)),
      findsNothing,
      reason: '导航栏里不得再有任何图片（品牌方块由顶栏独占）',
    );

    // ③ 文字盒左缘仍是 20 = nav_rail 容器 padding 14 + 品牌块 padding 6
    //    （与顶栏那块 32×32 方块同一条基准线）。
    final Rect rail = tester.getRect(find.byType(NavRail));
    final Rect title = tester.getRect(find.text('知行日志'));
    expect(title.left - rail.left, closeTo(20, 0.01));
    final Rect subtitle = tester.getRect(find.text('FluxLog'));
    expect(subtitle.left - rail.left, closeTo(20, 0.01));

    // ④ 主标题仍排在副标题之上（删掉方块后没把顺序弄反）。
    expect(title.top, lessThan(subtitle.top));
  });

  testWidgets('B67/B68 品牌方块全局唯一：顶栏恰好一块 32×32，导航栏一块都没有', (
    WidgetTester tester,
  ) async {
    await _pumpShell(tester);

    // ① 顶栏那块 32×32 品牌标记仍在（用 `AppTopBar.brandMarkKey` 精确定位）。
    final Finder mark = find.byKey(AppTopBar.brandMarkKey);
    expect(mark, findsOneWidget, reason: '顶栏必须仍恰好有一块品牌标记');
    expect(tester.getSize(mark), const Size(32, 32));

    // ② 整棵树里方形品牌资产（深褐底 / 浅褐底两份都算）**只出现一次**，
    //    且那一次在顶栏里。
    final Finder tile = find.byWidgetPredicate((Widget w) {
      if (w is! Image || w.image is! AssetImage) {
        return false;
      }
      final String name = (w.image as AssetImage).assetName;
      return name == 'assets/brand_tile.png' ||
          name == 'assets/brand_tile_dark.png';
    });
    expect(tile, findsOneWidget, reason: '全局只允许一块方形品牌资产');
    expect(
      find.descendant(of: find.byType(AppTopBar), matching: tile),
      findsOneWidget,
      reason: '唯一那块方形品牌资产必须在顶栏',
    );
    expect(
      find.descendant(of: find.byType(NavRail), matching: tile),
      findsNothing,
      reason: '导航栏不得再有重复的方形品牌资产',
    );
  });

  testWidgets('九项都可点：「学习」「心态」也有真实落点', (WidgetTester tester) async {
    final List<String> tapped = <String>[];
    await _pumpNav(tester, onSelected: tapped.add);

    // 九项全部启用 ⇒ 9 个可点项各一个 InkWell；
    // 「设置」沉底成齿轮 ⇒ 再加 1 个 InkWell，共 10 个可点元素。
    // B76 起「同步」不再是导航项（已并入设置页的「同步」标签）⇒ 10 → 9。
    expect(find.byType(InkWell), findsNWidgets(10));

    await tester.tap(find.text('待办'));
    await tester.pump();
    expect(tapped, <String>['inbox']);

    // B41 / B2：「习惯」重新成为导航项，落在独立页 `habit_manager`。
    await tester.tap(find.text('习惯'));
    await tester.pump();
    expect(tapped, <String>['inbox', 'habit_manager']);

    await tester.tap(find.text('日历'));
    await tester.pump();
    expect(tapped, <String>['inbox', 'habit_manager', 'calendar']);

    // 设置页现在有真实落点（Task 39 指令 7）；Task 64 起「设置」不再是导航项，
    // 沉底成齿轮；B41 / B1 起改用 Material `Icons.settings` + 文字「设置」，
    // 点击仍回调 `settings`。
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pump();
    expect(tapped, <String>['inbox', 'habit_manager', 'calendar', 'settings']);

    // 项目页现在也有真实落点（Task 56）。
    await tester.tap(find.text('项目'));
    await tester.pump();
    expect(
      tapped,
      <String>['inbox', 'habit_manager', 'calendar', 'settings', 'projects'],
      reason: '「项目」已启用，必须触发选中',
    );

    // 「学习」是真页面（B32 W4 起 `LearningPage`），导航项本身可点、回调真实。
    await tester.tap(find.text('学习'));
    await tester.pump();
    expect(
      tapped,
      <String>[
        'inbox',
        'habit_manager',
        'calendar',
        'settings',
        'projects',
        'learning',
      ],
      reason: '「学习」必须有真实落点',
    );

    // B42 / C7：第 9 项「心态」是本轮新增的占位页载体，回调 id = mood。
    await tester.tap(find.text('心态'));
    await tester.pump();
    expect(
      tapped,
      <String>[
        'inbox',
        'habit_manager',
        'calendar',
        'settings',
        'projects',
        'learning',
        'mood',
      ],
      reason: '「心态」必须有真实落点',
    );

    // 可点项（非当前页）走 meta 色，不再是禁用态的 faint。
    final Text projectsLabel = tester.widget<Text>(find.text('项目'));
    expect(projectsLabel.style?.color, ThemeTokens.light.meta);
    final Text learningLabel = tester.widget<Text>(find.text('学习'));
    expect(learningLabel.style?.color, ThemeTokens.light.meta);
  });

  testWidgets('当前页 = ink 洗底 + ink 字 + 500 字重（不是反白）', (WidgetTester tester) async {
    await _pumpNav(tester, currentId: 'today');

    final Finder washed = find.byWidgetPredicate(
      (Widget widget) => widget is Material && widget.color == ThemeTokens.light.inkWash,
    );
    expect(washed, findsOneWidget, reason: '当前页必须且只能用 inkWash 洗底');
    expect(
      find.descendant(of: washed, matching: find.text('日志')),
      findsOneWidget,
    );

    final Text current = tester.widget<Text>(find.text('日志'));
    expect(current.style?.color, ThemeTokens.light.ink);
    expect(current.style?.fontWeight, FontWeight.w500);

    // 非当前页保持 meta 色。
    final Text other = tester.widget<Text>(find.text('日历'));
    expect(other.style?.color, ThemeTokens.light.meta);
  });

  testWidgets('横排模式：撑满宽度、隐藏底注与品牌副标', (WidgetTester tester) async {
    await _pumpNav(tester, horizontal: true);

    expect(tester.getSize(find.byType(NavRail)).width, 1200);
    expect(find.text('页面切换'), findsNothing);
    expect(find.text('FluxLog'), findsNothing, reason: '横排隐藏品牌副标题');
    expect(find.text('知行日志'), findsOneWidget, reason: '横排保留品牌主标题');
    expect(find.text('日志'), findsOneWidget);
  });

  testWidgets('200% 下导航标签单行不换行，高度按缩放后字号算', (
    WidgetTester tester,
  ) async {
    await _pumpNavScaled(tester, scale: 2);

    // B41 / B1：导航不再渲染 01–08 序号；几何基准改用真实标签「学习」。
    final Finder anchor = find.text('学习');
    final double labelSize = _labelSizeOf(tester, anchor);
    final TextScaler scaler = MediaQuery.textScalerOf(tester.element(anchor));

    // 先证明 200% 真的生效：否则「单行」可能只是因为根本没放大。
    expect(scaler.scale(labelSize), labelSize * 2);

    // 结构兜底：即使将来字号再变，也只横向不折行。
    final Size size = tester.getSize(anchor);
    // 单行高度 ≈ 字号 × 1.3；两行会翻倍，1.6 倍容差仍能判出换行。
    expect(
      size.height,
      lessThanOrEqualTo(scaler.scale(labelSize) * 1.3 * 2 * 1.6),
      reason: '200% 下标签被压成多行',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('100% 下导航标签字号零变化：仍是 comfortable.labelSize', (
    WidgetTester tester,
  ) async {
    await _pumpNavScaled(tester, scale: 1);

    final Finder anchor = find.text('学习');
    final double labelSize = _labelSizeOf(tester, anchor);
    expect(labelSize, DensityProfile.comfortable.labelSize);

    final TextScaler scaler = MediaQuery.textScalerOf(tester.element(anchor));
    // 100% 下缩放在数学上是恒等的。
    expect(scaler.scale(labelSize), labelSize);

    for (final String label in _navLabels) {
      expect(
        tester.getSize(find.text(label)).height,
        lessThanOrEqualTo(labelSize * 1.3 * 1.6),
        reason: '导航项 $label 的标签高度异常（字号被改动或多行）',
      );
    }
    expect(tester.takeException(), isNull);
  });
}