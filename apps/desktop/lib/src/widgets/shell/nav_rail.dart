import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/density_profile.dart';
import '../../theme/motion_tokens.dart';
import 'key_bar.dart';
import '../../theme/spacing_tokens.dart';

/// 导航行内容左右内边距（B41）。
///
/// 导航行与底部「设置」行**共用这一个值**：去掉 mono 序号后，导航文字的左缘
/// 就是这段内边距，设置行的齿轮图标也走同一个值 ⇒ 两者左缘逐像素对齐。
/// 密度取值集中在这里，不在 widget 里逐处写死（§7.1）。
const double _navContentInsetX = 8;

/// 导航图标与文案之间的水平间距。
///
/// B42 / C7：导航项与底部「设置」行**共用**这一个值 ⇒ 两处图标左缘对齐、
/// 两处文字左缘对齐（图标对图标、文字对文字）。
const double _navIconGap = 8;

/// 导航图标边长（B42 / C7 起导航项与「设置」行共用）。
///
/// 原自绘齿轮画布 16px；Material 图标在 16px 下细节糊成一团，抬到 18px
/// 才「比较明显、通用」，仍在导航文案（14.5px）的同一视觉量级。
const double _navIconSize = 18;

/// 导航文案字号 / 行高（导航行与「设置」行共用，保证两处文字同规格）。
const double _navLabelFontSize = AppFonts.fs14_5;
const double _navLabelHeight = 1.35;

/// 竖排活动指示条宽度（B135）。
///
/// 3px 墨色竖条，贴在活动行**左缘**、与活动行同高、直角（不圆角、不胶囊化）。
const double _navIndicatorWidth = 3;

/// 横排活动指示条高度（B135）。
///
/// 顶栏（`< 1280`）模式里活动项是横排的 ⇒ 竖条改**底部 2px 横条**。
const double _navIndicatorHeight = 2;

/// 一个主导航项。
@immutable
class ShellNavItem {
  /// 创建导航项。
  const ShellNavItem({
    required this.id,
    required this.label,
    this.enabled = true,
  });

  /// 稳定标识（页面路由键，不是显示文案）。
  final String id;

  /// 显示文案。
  final String label;

  /// 是否有真实落点。[false] 时渲染为禁用态（无点击、无焦点）。
  final bool enabled;
}

/// 原型主导航（Task 72 / D-72-b 起 7 项；B16 曾扩到 8 项；B17 起回到 7 项）。
///
/// 七项都有真实落点（Task 56 起「项目」页落地；Task 72 起「蓝图」独立成页；
/// B16 起「学习」占位落地）。顺序（B41 起导航不再渲染序号，此处只是序位）：
/// 日志 / 待办 / 蓝图 / 目标 / 项目 / 学习管理 / 日历。
///
/// 口径（Task 61）：这一份**中文常量**保留不动（既有测试直接断言它），
/// 但运行期不再用它渲染 —— 渲染走 [shellNavItemsFor]，按当前语言现搭。
/// 口径（Task 64）：第 6 项由「设置」换成「目标」；「设置」沉底（B41 起为
/// Material 齿轮图标 + 文字，见 [_SettingsRow]）。
/// 口径（Task 72）：「蓝图」排在「目标」之后（裁决 D-72-b），图标沿用
/// `Icons.map_outlined`，不新建蓝图图标。
/// 口径（B16）：序位重排为日志 / 待办 / 习惯 / 蓝图 / 目标 / 项目 / 学习 / 日历。
/// 「学习」是可点击的占位项（壳内联占位，不建数据层 / 路由 / 新页面）；
/// 既有七个页面的 id → 页面映射一个都没动。
/// 口径（B17）：「习惯」退出导航清单（`HabitsPage` 与 `habits` 页面映射
/// **保留**，只是不再占编号、也不再吃 `Ctrl+N`）；「学习」改称「学习管理」，
/// 序位回到日志 / 待办 / 蓝图 / 目标 / 项目 / 学习管理 / 日历。
/// 口径（B41 / B2）：「习惯」以**新页**回归，id 用 `habit_manager`（旧 `habits`
/// 映射不动），插在「待办池」之后、「蓝图」之前 ⇒ 8 项、`Ctrl+1…8`。
/// 口径（B42 / C7）：「待办池」→「待办」、「学习管理」→「学习」（只改 l10n
/// 取值，id 不动）；「心态」追加为第 9 项（id `mood`，排在「日历」之后）⇒
/// 显示序 = 日志 / 待办 / 习惯 / 蓝图 / 目标 / 项目 / 学习 / 日历 / 心态；
/// 快捷键沿用既有「显示序 ≠ 快捷键序」的约定：digit1…8 一字不动，
/// 新项 = `Ctrl+9`（见 `app.dart`）。
const List<ShellNavItem> kShellNavItems = <ShellNavItem>[
  ShellNavItem(id: 'today', label: '日志'),
  ShellNavItem(id: 'inbox', label: '待办'),
  ShellNavItem(id: 'habit_manager', label: '习惯'),
  ShellNavItem(id: 'blueprint', label: '蓝图'),
  ShellNavItem(id: 'goals', label: '目标'),
  ShellNavItem(id: 'projects', label: '项目'),
  ShellNavItem(id: 'learning', label: '学习'),
  ShellNavItem(id: 'calendar', label: '日历'),
  ShellNavItem(id: 'mood', label: '心态'),
  // 口径（B76 W1-C2）：「同步」不再占独立导航项，页面并入设置页的
  // `sync` 标签（旧 id `sync` 仍可路由，落成设置页 + 同步标签）。
];

/// 运行时构建 9 项主导航（文案走 l10n）。
///
/// `const` 顶层列表不能在编译期常量里调 `t.xxx`，所以运行期的清单在这里现搭；
/// zh 态的取值与 [kShellNavItems] 逐字相同（那一份常量保留下来，供既有测试
/// 直接断言，也留作中文快照）。项的 id / 启用态与常量那份完全一致 ⇒ 导航行为
/// 不因本地化而变。
List<ShellNavItem> shellNavItemsFor(AppLocalizations t) => <ShellNavItem>[
  ShellNavItem(id: 'today', label: t.shellNavToday),
  ShellNavItem(id: 'inbox', label: t.shellNavInbox),
  ShellNavItem(id: 'habit_manager', label: t.shellNavHabits),
  ShellNavItem(id: 'blueprint', label: t.shellNavBlueprint),
  ShellNavItem(id: 'goals', label: t.shellNavGoals),
  ShellNavItem(id: 'projects', label: t.shellNavProjects),
  ShellNavItem(id: 'learning', label: t.shellNavLearning),
  ShellNavItem(id: 'calendar', label: t.shellNavCalendar),
  ShellNavItem(id: 'mood', label: t.shellNavMood),
];

/// 导航项图标表（B42 / C7）：id → Material 图标。
///
/// 判据「每项文本左侧一枚语义对应、彼此不重复的图标」：9 个 id 各绑一个
/// 图标，值全部互不相同（`b42_nav_icons_test.dart` 直接断言这一点）。
/// 用 id 作键而不是给 [ShellNavItem] 加字段：`kShellNavItems` 保持原来的
/// `const` 形状（既有测试直接构造 / 断言它），图标只是渲染期的派生属性。
const Map<String, IconData> kShellNavIcons = <String, IconData>{
  'today': Icons.today,
  'inbox': Icons.checklist,
  'habit_manager': Icons.repeat,
  'blueprint': Icons.architecture,
  'goals': Icons.flag,
  'projects': Icons.folder,
  'learning': Icons.school,
  'calendar': Icons.calendar_month,
  'mood': Icons.self_improvement,
};

/// 取导航项图标；未登记的 id 退化为 [Icons.circle_outlined]（不抛异常）。
IconData shellNavIconFor(String id) =>
    kShellNavIcons[id] ?? Icons.circle_outlined;

/// 左主导航（等价原型 `nav.nav`）。
///
/// 竖排：[width] 固定宽、右侧 1px `hair` 边、`18/14/12` 内边距，
/// 品牌块 + 9 项（B42 / C7 起，浮标可滚动）+ 沉底的「设置」行（Material 齿轮 + 文字）。
/// 横排（`< 1280`）：撑满宽度、顶栏横排、下边 1px `hair` 边。
///
/// 口径（Task 72 / D-72-a）：左栏底部**不再有**快捷键常驻文本；快捷键说明只在
/// 窄屏 `KeyBar` 与宽屏右轨 `KeyHintList` 两处，`Ctrl+1…8` 与导航序位逐位绑定
/// （B42 / C7：导航 9 项，`Ctrl+9` 另绑第 9 项「心态」，前言位映射一字不动）。
///
/// 口径（B135）：活动项除 `inkWash` 洗底外，另有一条**滑动式指示条**
/// （竖排 = 左缘 3px 墨色竖条；横排 = 底缘 2px 墨色横条）。指示条位置由
/// [_NavRailState] **实测**活动行得出，不写死行距；洗底仍是**唯一**的
/// `inkWash` `Material`（指示条不是 `Material`）。
class NavRail extends StatefulWidget {
  /// 创建主导航。
  const NavRail({
    this.items,
    this.currentId,
    this.onSelected,
    this.horizontal = false,
    super.key,
  });

  /// 竖排栏宽（`--nav-w`）。
  ///
  /// Task 46 / D-46-a：214 → 196。取 196 而非原型的 194，是为了让
  /// 1280 视口下 `b30` 周表宽度链算出的 412 不与判定的 414 相撞
  /// （`b30_week_table_no_word_break_test.dart` 的宽度唯一性断言）。
  static const double width = 196;

  /// 竖排活动指示条（3px 竖条）的定位 key（B135）。
  ///
  /// 公开出来是为了让守卫用例能**精确定位**这一条指示条（`find.byKey`），
  /// 而不是靠「找深色 widget」这种会误判的间接法。
  static const Key verticalIndicatorKey = Key('nav-rail.indicator.vertical');

  /// 横排活动指示条（底部 2px 横条）的定位 key（B135）。
  static const Key horizontalIndicatorKey = Key('nav-rail.indicator.horizontal');

  /// 导航项列表；`null` ⇒ 按当前语言现搭（[shellNavItemsFor]）。
  final List<ShellNavItem>? items;

  /// 当前页 id；命中项渲染 ink 洗底。
  final String? currentId;

  /// 选中回调；禁用项不会触发。
  final ValueChanged<String>? onSelected;

  /// 是否为顶栏横排模式（`< 1280`）。
  final bool horizontal;

  @override
  State<NavRail> createState() => _NavRailState();
}

/// 导航栏状态（B135）：只负责**活动指示条的几何实测**。
///
/// 指示条的位置**不写死行距**：行高是内容自适应的（字号 / 文字缩放 / 文案都会
/// 改它），写死 pitch 会在改行高时静默错位 ⇒ 既有像素断言会炸。所以这里给每个
/// 导航项挂 [GlobalKey]，选中变化后在帧末**实测**活动行相对内容 `Stack` 的偏移，
/// 再写进 `AnimatedPositioned` 的 `top` / `height`（横排则实测 `left` / `width`）。
///
/// 正确性只由 `currentId` 决定，动画**只是视觉**：连续快速切换时旧动画由隐式
/// 动画控制器自动替换（可取消），**不用** `animationend` 之类回调去写状态。
class _NavRailState extends State<NavRail> {
  /// 每个导航项的定位 key（按 id 索引 ⇒ 不写死 9 个字段）。
  final Map<String, GlobalKey> _rowKeys = <String, GlobalKey>{};

  /// 导航内容 `Stack` 的定位 key。
  ///
  /// 指示条作为**定位子件**放在这个 `Stack` 里 ⇒ 它在**滚动内容内部**，
  /// 随内容一起滚 ⇒ 滚到哪都对得上活动行（视口级覆盖层方案会随滚动错位）。
  final GlobalKey _stackKey = GlobalKey();

  /// 指示条的实测几何（相对内容 `Stack` 的坐标系）。
  ///
  /// 竖排用 [_indicatorTop] / [_indicatorHeight]；横排用 [_indicatorLeft] /
  /// [_indicatorWidth] / [_indicatorTop]。
  double? _indicatorTop;
  double? _indicatorHeight;
  double? _indicatorLeft;
  double? _indicatorWidth;

  /// 本帧是否已排了实测回调（防重复排程）。
  bool _measureScheduled = false;

  /// 取（并登记）某个导航项的定位 key。
  GlobalKey _rowKeyOf(String id) =>
      _rowKeys.putIfAbsent(id, () => GlobalKey());

  /// 指示条几何是否已实测出来（没实测出来之前**不渲染**指示条：
  /// 否则它会从 0 位置「滑」上来，多一次无意义的位移）。
  bool get _indicatorReady =>
      _indicatorTop != null &&
      _indicatorHeight != null &&
      _indicatorLeft != null &&
      _indicatorWidth != null;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = shellLocalizationsOf(context);
    final List<ShellNavItem> resolvedItems =
        widget.items ?? shellNavItemsFor(t);
    // 每次 build 后都重新实测一次活动项位置（实测在帧末做 ⇒ 这里只排程）。
    _scheduleMeasure();
    return widget.horizontal
        ? _buildBar(context, t, resolvedItems)
        : _buildColumn(context, t, resolvedItems);
  }

  /// 排一次「帧末实测」。
  ///
  /// 排程而不是直接测：build 阶段还没有布局，`RenderBox` 的偏移此刻读不到。
  void _scheduleMeasure() {
    if (_measureScheduled) {
      return;
    }
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      _measureScheduled = false;
      _applyMeasured();
    });
  }

  /// 实测活动项相对内容 `Stack` 的偏移，写进指示条几何。
  ///
  /// 竖排：3px 竖条贴在活动行**左缘**、与活动行同高；
  /// 横排：底部 2px 横条贴在活动项**底缘**，宽 = 活动项宽。
  void _applyMeasured() {
    if (!mounted) {
      return;
    }
    final String? id = widget.currentId;
    final GlobalKey? rowKey = id == null ? null : _rowKeys[id];
    final BuildContext? rowContext = rowKey?.currentContext;
    final BuildContext? stackContext = _stackKey.currentContext;
    if (rowContext == null || stackContext == null) {
      // 没有活动项（或还没布局好）⇒ 不画指示条。
      _clearIndicator();
      return;
    }
    final RenderObject? rowObject = rowContext.findRenderObject();
    final RenderObject? stackObject = stackContext.findRenderObject();
    if (rowObject is! RenderBox || stackObject is! RenderBox) {
      return;
    }
    if (!rowObject.attached || !stackObject.attached) {
      return;
    }
    // 活动行相对内容 `Stack` 的左上角偏移（实测，不写死行距）。
    final Offset offset = rowObject.localToGlobal(
      Offset.zero,
      ancestor: stackObject,
    );

    final double top;
    final double height;
    final double left;
    final double width;
    if (widget.horizontal) {
      // 横排：底部 2px 横条，贴在活动项**底缘**。
      top = offset.dy + rowObject.size.height - _navIndicatorHeight;
      height = _navIndicatorHeight;
      left = offset.dx;
      width = rowObject.size.width;
    } else {
      // 竖排：3px 竖条，贴在活动行**左缘**，与活动行同高。
      top = offset.dy;
      height = rowObject.size.height;
      left = 0;
      width = _navIndicatorWidth;
    }

    if (_indicatorTop == top &&
        _indicatorHeight == height &&
        _indicatorLeft == left &&
        _indicatorWidth == width) {
      return;
    }
    setState(() {
      _indicatorTop = top;
      _indicatorHeight = height;
      _indicatorLeft = left;
      _indicatorWidth = width;
    });
  }

  /// 清掉指示条几何（没有活动项时）。
  void _clearIndicator() {
    if (_indicatorTop == null &&
        _indicatorHeight == null &&
        _indicatorLeft == null &&
        _indicatorWidth == null) {
      return;
    }
    setState(() {
      _indicatorTop = null;
      _indicatorHeight = null;
      _indicatorLeft = null;
      _indicatorWidth = null;
    });
  }

  Widget _buildColumn(
    BuildContext context,
    AppLocalizations t,
    List<ShellNavItem> items,
  ) {
    final ThemeTokens tokens = context.tokens;
    final List<Widget> children = <Widget>[
      _Brand(t: t, showSubtitle: true, padded: true),
      const SizedBox(height: SpacingTokens.sm),
    ];
    children.add(
      // B42 / C7：导航 8 → 9 项 ⇒ 导航区改为**可滚动**，底部「设置」仍沉底。
      // 为什么不是 `Spacer()`：它在无界滚动区里非法（松约束下 flex 无意义，
      // 会抛 `RenderFlex children have non-zero flex but incoming height
      // constraints are unbounded`）。`Expanded` + 单列滚动 = 撑得下时不滚
      // （视觉与改前逐像素一致）、撑不下时只滚导航行，品牌块与「设置」行
      // 始终可见（C7「常用窗口高度下不得溢出」）。
      Expanded(
        child: SingleChildScrollView(
          // B135：导航项 `Column` 包进 `Stack`，指示条作为**定位子件**放在
          // **滚动内容内部** ⇒ 它随内容一起滚，绝不与视口错位。
          // `StackFit.passthrough`：非定位子件（`Column`）拿到的约束与改前
          // **逐字相同**（它原先就是滚动视图的直接子件）⇒ 行高 / 像素布局不变。
          child: Stack(
            key: _stackKey,
            fit: StackFit.passthrough,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final ShellNavItem item in items)
                    Padding(
                      padding: const EdgeInsets.only(top: SpacingTokens.fine),
                      child: _NavRow(
                        key: _rowKeyOf(item.id),
                        item: item,
                        selected: item.id == widget.currentId,
                        onSelected: widget.onSelected,
                      ),
                    ),
                ],
              ),
              if (_indicatorReady)
                AnimatedPositioned(
                  key: NavRail.verticalIndicatorKey,
                  duration: MotionTokens.resolve(context, MotionTokens.base),
                  curve: MotionTokens.easeOut,
                  left: 0,
                  top: _indicatorTop,
                  height: _indicatorHeight,
                  width: _navIndicatorWidth,
                  child: _NavIndicatorBar(color: tokens.ink),
                ),
            ],
          ),
        ),
      ),
    );
    // 「设置」沉底（Task 64 起沉底，B41 起为 Material 齿轮 + 文字）：
    // 位置在底注之上，仍是左栏最后一个可点元素。
    children.add(
      Padding(
        padding: const EdgeInsets.only(top: SpacingTokens.sm, bottom: SpacingTokens.sm),
        child: _SettingsRow(
          label: t.shellNavSettings,
          onSelected: widget.onSelected,
        ),
      ),
    );
    return Container(
      width: NavRail.width,
      padding: const EdgeInsets.fromLTRB(SpacingTokens.snugWide, SpacingTokens.loose, SpacingTokens.snugWide, SpacingTokens.md),
      decoration: BoxDecoration(
        // 原型 `linear-gradient(180deg,#F3F1EA 0%,var(--paper) 46%)`；
        // `#F3F1EA` 不在 token 里，用最近的下沉色 sunken 作起点，不新增颜色常量。
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[tokens.sunken, tokens.paper],
          stops: const <double>[0, 0.46],
        ),
        border: Border(right: BorderSide(color: tokens.hair)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _buildBar(
    BuildContext context,
    AppLocalizations t,
    List<ShellNavItem> items,
  ) {
    final ThemeTokens tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snugWide, vertical: SpacingTokens.snug),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[tokens.sunken, tokens.paper],
          stops: const <double>[0, 0.46],
        ),
        border: Border(bottom: BorderSide(color: tokens.hair)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // B135：横排模式的指示条改**底部 2px 横条**，同样放在滚动内容内部的
        // `Stack` 里（随内容一起横滚），位置实测选中项的 `left` / `width`。
        child: Stack(
          key: _stackKey,
          fit: StackFit.passthrough,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: SpacingTokens.md),
                  child: _Brand(t: t, showSubtitle: false, padded: false),
                ),
                for (int i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: SpacingTokens.micro),
                    child: _NavRow(
                      key: _rowKeyOf(items[i].id),
                      item: items[i],
                      selected: items[i].id == widget.currentId,
                      onSelected: widget.onSelected,
                    ),
                  ),
                // 「设置」沉底（Task 64 起沉底，B41 起为 Material 齿轮 + 文字）：
                // 横排模式下挂在行末。
                Padding(
                  padding: const EdgeInsets.only(left: SpacingTokens.sm),
                  child: _SettingsRow(
                    label: t.shellNavSettings,
                    onSelected: widget.onSelected,
                  ),
                ),
              ],
            ),
            if (_indicatorReady)
              AnimatedPositioned(
                key: NavRail.horizontalIndicatorKey,
                duration: MotionTokens.resolve(context, MotionTokens.base),
                curve: MotionTokens.easeOut,
                left: _indicatorLeft,
                top: _indicatorTop,
                width: _indicatorWidth,
                height: _navIndicatorHeight,
                child: _NavIndicatorBar(color: tokens.ink),
              ),
          ],
        ),
      ),
    );
  }
}

/// 活动指示条（B135）：直角墨色实条。
///
/// 为什么**不用** `Material`：活动行的 `inkWash` 洗底必须**全树唯一**
/// （`shell_nav_rail_test.dart` 直接断言 `findsOneWidget`）；指示条若也做成
/// `Material`，就会多出一个同色 `Material` ⇒ 那条断言会炸。用 [DecoratedBox]
/// 承载 ⇒ 既不进语义树、也不新增可点 / 可聚焦控件（`InkWell` 仍是 10 个）。
///
/// 颜色只用墨系 `tokens.ink`（§7.1 禁彩色指示条）；直角，不圆角、不胶囊化。
class _NavIndicatorBar extends StatelessWidget {
  const _NavIndicatorBar({required this.color});

  /// 指示条颜色（墨系 `tokens.ink`）。
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(decoration: BoxDecoration(color: color));
  }
}

/// 品牌块（`div.brand`）：**纯文字** —— 知行日志 / FluxLog。
///
/// **不再画方形图标**（B67，用户 2026-12-08 真机反馈「APP 主标题上面出现了重复的
/// 两个 1:1 图标」）：品牌图标位由**顶栏**那块 16×16 方块独占，导航栏这一块只留
/// 文字，免得同款方块上下叠着被读成「重复」。
///
/// 文字盒左缘仍是**逻辑 20**（导航容器 `padding.left` 14 + `_Brand` 自身
/// `padding.left` 6），与顶栏方块同一条基准线。像素实测（真机 SCALE=1.75 /
/// DPI=168）：顶栏方块墨迹左缘 **35** 物理 px、主标题墨迹左缘 **36** 物理 px，
/// 只差 **1** 物理 px（≈0.57 逻辑 px，源于 CJK 字形左侧边距，低于感知阈值）
/// ⇒ **不需要再右移**，`kBrandMarkLeftInset` 保持 20。
///
/// 文案口径（用户 2026-12 真机反馈）：
/// * 中文态 —— 主标题「知行日志」，副标题「FluxLog」（大小写按产品名）；
/// * 英文态 —— 主标题 `t.appName`（`fluxlog`），**不显示**副标题：英文态主标题本身
///   就是 `fluxlog`，两行同字就是重复（Task 61 已登记的取舍，不为它新增 getter）。
///
/// `t.appName` 本身**不动**：窗口标题、任务栏、`MaterialApp.title` 仍在用它，
/// 中文品牌名只落在这一处界面文案上。
class _Brand extends StatelessWidget {
  const _Brand({
    required this.t,
    required this.showSubtitle,
    required this.padded,
  });

  /// 当前语言的文案表。
  final AppLocalizations t;

  /// 是否显示副标题行（横排模式下不显示）。
  final bool showSubtitle;

  /// 是否带品牌块的边框与内边距。
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final double labelSize =
        Theme.of(context).textTheme.labelSmall?.fontSize ??
        DensityProfile.comfortable.labelSize;
    // 中文品牌名与英文主标题都在这里定：不新增 l10n key，也不改 t.appName。
    final String title = t.language == AppLanguage.zh ? '知行日志' : t.appName;
    return Container(
      padding: padded
          ? const EdgeInsets.only(left: SpacingTokens.fine, right: SpacingTokens.fine, bottom: SpacingTokens.snugWide)
          : EdgeInsets.zero,
      decoration: padded
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: tokens.hair)),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // B67：这里**只留文字**。方形品牌资产由顶栏那块 16×16 方块独占，
          // 导航栏再画一块就成了用户 2026-12-08 反馈的「主标题上方两个重复的
          // 1:1 图标」。
          Text(
            title,
            style: TextStyle(
              fontFamily: AppFonts.display,
              fontFamilyFallback: AppFonts.displayFallback,
              fontSize: AppFonts.fs19,
              height: 1.25,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.38,
              color: tokens.ink,
            ),
          ),
          if (showSubtitle && t.language == AppLanguage.zh) ...<Widget>[
            const SizedBox(height: SpacingTokens.microTight),
            Text(
              'FluxLog',
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontFamilyFallback: AppFonts.monoFallback,
                fontSize: labelSize,
                height: 1.3,
                letterSpacing: labelSize * 0.07,
                color: tokens.faint,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单个导航项：文案（B41 起不再渲染 mono 序号）。
///
/// 选中 = `inkWash` 洗底 + `ink` 字 + w500（裁定 A：反白只给 `.btn.pri` / `.chk` / `.cell`）。
/// 禁用项不渲染任何可点击/可聚焦控件。
class _NavRow extends StatefulWidget {
  const _NavRow({
    super.key,
    required this.item,
    required this.selected,
    required this.onSelected,
  });

  final ShellNavItem item;
  final bool selected;
  final ValueChanged<String>? onSelected;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final bool enabled = widget.item.enabled;
    final bool selected = widget.selected;

    final Color background = selected
        ? tokens.inkWash
        : (_hovered && enabled ? tokens.sunken : Colors.transparent);
    final Color labelColor = !enabled
        ? tokens.faint
        : (selected || _hovered ? tokens.ink : tokens.meta);

    final Widget content = Padding(
      // 与底部「设置」行共用同一个左右内边距 + 同一个图标边长 / 间距 ⇒
      // 图标左缘 == 齿轮左缘、文字左缘 == 「设置」文字左缘。
      padding: const EdgeInsets.symmetric(
        horizontal: _navContentInsetX,
        vertical: SpacingTokens.fineTight,
      ),
      child: Row(
        // B42 / C7：行首加了图标 ⇒ 垂直对齐由 `baseline` 改为 `center`。
        // `baseline` 下 `Icon` 没有文字基线可对，会按自身底边贴基线，视觉
        // 上比文案高一截；`center` 与「设置」行（本来就没有 baseline）一致。
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            shellNavIconFor(widget.item.id),
            size: _navIconSize,
            color: labelColor,
          ),
          const SizedBox(width: _navIconGap),
          // 标签用 `Flexible`（**松**配合），不是写死宽度，也不是 `Expanded`：
          // * 中文标签只有 2–3 个汉字（实测 29.5 / 44.25px），远小于净宽
          //   ⇒ 松配合下它仍按自身宽度渲染，**中文态逐像素不变**（同宽同位置）；
          // * 英文标签更长（实测最长 `To-do Pool` 147.5px）⇒ 松配合把剩余空间
          //   整块留给标签，超出就**换行**，既不截断也不丢字形；
          // * 用 `Expanded`（紧配合）会把中文标签的盒子也拉满整行，中文态的
          //   字形位置虽不变、盒子却变了 ⇒ 不用。
          // 横排模式（< 1280）那行在**横向滚动视图**里 ⇒ 主轴无界 ⇒
          // `Flexible` 退化成非弹性子件（标签仍按自身宽度排），行为与改前一致。
          Flexible(
            child: Text(
              widget.item.label,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: _navLabelFontSize,
                height: _navLabelHeight,
                color: labelColor,
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );

    if (!enabled) {
      return Semantics(
        enabled: false,
        selected: false,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: content,
        ),
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      enabled: true,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: InkWell(
          onTap: widget.onSelected == null
              ? null
              : () => widget.onSelected!(widget.item.id),
          onHover: (bool value) {
            if (_hovered != value) {
              setState(() => _hovered = value);
            }
          },
          // 底色由上面的 Material 承担，屏蔽 InkWell 自带的涂色避免叠色。
          hoverColor: Colors.transparent,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: content,
        ),
      ),
    );
  }
}

/// 底部「设置」行（B41）：Material 齿轮图标 + 文字。
///
/// 为什么换成 Material 齿轮：原 16px 自绘 6 齿小齿轮在左栏底部辨识度不足，
/// 用户要求「比较明显、通用的齿轮图标」。`Icons.settings` 是实心齿轮，18px
/// 下齿形清晰；`Icons.settings_outlined` 在同等尺寸下线条更细、显得偏轻，
/// 与相邻的中文导航字重（w400 / w500）不匹配 ⇒ 取实心款。
/// 单色、语义明确、有文字伴生，符合 §7.1 的 Material 图标口径。
///
/// 交互与 [_NavRow] 同款：hover 洗底、tooltip、`Semantics(button)`，
/// 点击回调 `onSelected('settings')`；左右内边距走同一个 [_navContentInsetX]
/// ⇒ 齿轮左缘与上部导航文字左缘逐像素对齐。
class _SettingsRow extends StatefulWidget {
  const _SettingsRow({required this.label, required this.onSelected});

  /// 「设置」文案（既有 l10n key `shellNavSettings`，中英双态）。
  final String label;

  /// 选中回调；`null` ⇒ 禁用态（不响应点击）。
  final ValueChanged<String>? onSelected;

  @override
  State<_SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<_SettingsRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final bool enabled = widget.onSelected != null;
    final Color background = _hovered && enabled
        ? tokens.sunken
        : Colors.transparent;
    final Color color = !enabled
        ? tokens.faint
        : (_hovered ? tokens.ink : tokens.meta);

    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _navContentInsetX,
        vertical: SpacingTokens.fineTight,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.settings, size: _navIconSize, color: color),
          const SizedBox(width: _navIconGap),
          // 与 [_NavRow] 同款松配合：`ACTLOG_TEXT_SCALE=200%` 下英文「Settings」
          // 字号翻倍，硬排会横向溢出；`Flexible` 让它超出时换行而不是撑破左栏。
          Flexible(
            child: Text(
              widget.label,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: _navLabelFontSize,
                height: _navLabelHeight,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );

    return Tooltip(
      message: widget.label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: InkWell(
            onTap: enabled ? () => widget.onSelected!('settings') : null,
            onHover: (bool value) {
              if (_hovered != value) {
                setState(() => _hovered = value);
              }
            },
            // 底色由上面的 Material 承担，屏蔽 InkWell 自带的涂色避免叠色。
            hoverColor: Colors.transparent,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            borderRadius: BorderRadius.circular(AppTokens.radius),
            child: content,
          ),
        ),
      ),
    );
  }
}
