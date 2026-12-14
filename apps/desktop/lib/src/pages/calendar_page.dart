import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import '../widgets/calendar_month_view.dart';
import '../widgets/calendar_side_rail.dart';
import '../widgets/date_bar.dart';

/// 日历页：进入任意一天的唯一入口（B 版「墨径 · 账页流」）。
///
/// 今日页只能 `←` / `→` 一天天挪，跨到上个月或下周要按几十次。本页把
/// [CalendarMonthView] 铺进账页，用户点哪一天就切到哪一天：过去日进补录
/// 模式、未来日进预排模式，判定统一交给 [DateBar] 与今日页（spec §13.3）。
///
/// 与今日页一样，本页**不自建壳**：`Scaffold` / `AppBar` 由 `LedgerShell`
/// 承担。因此「点完一天之后回哪儿」不能靠 `Navigator.pop`，需要调用方
/// 通过 [onDayPicked] 指路；路由模式下（深链 / 单测）仍然回退到 `pop`。
class CalendarPage extends ConsumerStatefulWidget {
  /// 创建日历页。
  const CalendarPage({super.key, this.onDayPicked});

  /// 选中一天后的回调（壳内切页用）。
  ///
  /// 传 null 表示调用方自己负责后续跳转；此时若本页在可弹栈的路由里，
  /// 仍旧 `pop` 回上一页，保持旧的「日历 → 今日」行为不变。
  final VoidCallback? onDayPicked;

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  /// 当前展示的月份（`yyyy-MM`）。
  ///
  /// 初值取选中日所在月，而不是今天所在月 —— 用户翻到别的月份再进日历，
  /// 打开时应停在正在看的那个月。
  late String _month;

  @override
  void initState() {
    super.initState();
    _month = ref.read(selectedDateProvider).substring(0, 7);
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final summary = ref.watch(calendarMonthProvider(_month));
    final theme = Theme.of(context);
    final t = context.tokens;
    final density = _densityOf(theme);
    final AppLocalizations l10n = _l10nOf(context);

    // 整页可滚：窄视口下右栏会落到网格下方，页面高度可能超过视口高度。
    // 生产环境里 `LedgerPaper` 本身就是滚动容器，这层在无界高度下按内容
    // 收缩、版式不变；测试里视口有界，这层把溢出变成滚动。
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const DateBar(),
          const SizedBox(height: AppTokens.gapCard),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.calendarPageTitle,
                      style: TextStyle(
                        fontFamily: AppFonts.display,
                        fontFamilyFallback: AppFonts.displayFallback,
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.calendarMonthLabel(_month),
                      style: TextStyle(
                        fontFamily: AppFonts.mono,
                        fontFamilyFallback: AppFonts.monoFallback,
                        fontSize: density.labelSize,
                        color: t.meta,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.gapCard),
              _HeaderButton(
                key: const ValueKey<String>('calendar-prev-month'),
                tooltip: l10n.calendarPrevMonth,
                icon: Icons.chevron_left,
                onPressed: () => _shiftMonth(-1),
              ),
              SizedBox(width: density.calendarCellPadV),
              _HeaderButton(
                key: const ValueKey<String>('calendar-next-month'),
                tooltip: l10n.calendarNextMonth,
                icon: Icons.chevron_right,
                onPressed: () => _shiftMonth(1),
              ),
              const SizedBox(width: AppTokens.gapCard),
              _HeaderButton(
                key: const ValueKey<String>('calendar-today-button'),
                label: l10n.calendarToday,
                onPressed: _goToday,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.gapCard),
          summary.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            error: (error, stack) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: SelectableText(
                '$error',
                style: TextStyle(
                  fontFamily: AppFonts.body,
                  fontFamilyFallback: AppFonts.bodyFallback,
                  fontSize: 12.5,
                  color: t.accentInk,
                ),
              ),
            ),
            data: (data) => LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final Widget grid = CalendarMonthView(
                  month: _month,
                  days: data.days,
                  today: today,
                  onPickDay: _pickDay,
                );
                // 右栏的数据还是 `calendarMonthProvider` 已经取回来的逐日摘要：
                // 不新增任何查询，口径也全部取自月视图那份 `CalendarMonthTally`。
                final Widget rail = CalendarSideRail(
                  key: const ValueKey<String>('calendar-side-rail'),
                  days: data.days,
                  month: _month,
                  onPickDay: _pickDay,
                );
                // 版式按**真实正文宽度**算，不按视口断点：壳把正文封顶在
                // `LedgerPaper.standardMaxWidth`（770）/ `wideMaxWidth`（860），
                // 写死视口断点会让并列分支永远不可达（B87-W4 的问题）。
                // 规则：先给网格留够最小列距，剩下的给右栏；右栏夹在
                // [240, 300] 里。算不下 ⇒ 堆叠，不把网格压扁。
                final double available =
                    constraints.maxWidth - AppTokens.gapCard;
                final double minGrid =
                    7 * AppTokens.calendarCellMinPitch; // 420
                if (available - AppTokens.calendarRailMinWidth < minGrid) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      grid,
                      const SizedBox(height: AppTokens.gapCard),
                      rail,
                    ],
                  );
                }
                final double railWidth = (available - minGrid)
                    .clamp(
                      AppTokens.calendarRailMinWidth,
                      AppTokens.calendarRailMaxWidth,
                    )
                    .toDouble();
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(child: grid),
                    const SizedBox(width: AppTokens.gapCard),
                    SizedBox(width: railWidth, child: rail),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 翻月：交给 `DateTime` 归一化，12 月 +1 自动落到次年 1 月。
  void _shiftMonth(int delta) {
    final first = DateTime.parse('$_month-01');
    final next = isoDate(DateTime(first.year, first.month + delta, 1));
    setState(() => _month = next.substring(0, 7));
  }

  /// 「今天」：把视图月份拉回今天所在月。
  ///
  /// 只挪视图、**不改选中日**：翻回本月通常是想看本月的完成情况，不是想
  /// 切到某一天；真要进今天，点今天的格子即可（与壳内跳转口径一致）。
  /// 已经在本月时什么都不做 —— 不重建、不闪一下。
  void _goToday() {
    final String month = ref.read(todayProvider).substring(0, 7);
    if (month == _month) {
      return;
    }
    setState(() => _month = month);
  }

  /// 选中一天：写回 [selectedDateProvider]，再交给调用方。
  ///
  /// 顺序不能反：先写 provider，回调里读到的就已经是新日期。
  /// 壳内（[CalendarPage.onDayPicked] 非空）靠回调切回今日页；没有回调时
  /// 才尝试 `pop` —— 本页被单独挂成根路由时 `pop` 会断言失败，而切日本身
  /// 已经生效，没必要连界面一起炸掉（`canPop` 兜这一层）。
  void _pickDay(String date) {
    ref.read(selectedDateProvider.notifier).state = date;
    final callback = widget.onDayPicked;
    if (callback != null) {
      callback();
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }
}

/// 从主题反查密度档。
///
/// [DensityProfile] 只经 `AppTheme` 落成 `TextTheme` 字号，没有独立读取入口。
/// 口径与 `widgets\section_card.dart` / `widgets\calendar_month_view.dart`
/// 一致：按正文字号反查，查不到回退舒适档（测试里用的 Material 默认主题
/// 就是这样落进舒适档的）。
DensityProfile _densityOf(ThemeData theme) {
  final size = theme.textTheme.bodyLarge?.fontSize;
  for (final density in DensityProfile.values) {
    if (density.bodySize == size) {
      return density;
    }
  }
  return DensityProfile.comfortable;
}

/// 取当前语言的文案表。
///
/// 测试里单独构造本页（`test\calendar_page_test.dart` 直接把本页塞进路由）
/// 时上方没有 [L10nScope] ⇒ 硬取会抛 FlutterError 打挂既有测试。
/// 口径与 `widgets\shell\app_top_bar.dart` 一致：取不到 scope 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;

/// 页头按钮：翻月（图标）与「今天」（文字）共用一套壳。
///
/// `card` 底 + `hairStrong` 边（可交互边界）+ `ink2` 字；hover 只换底与字色。
/// 图标不写 `size`（走 `IconTheme` 的 24），边长由密度档 `controlMinSize`
/// 给最小可点尺寸；文字按钮按 `padH` 加横向内边距，长文案不会被压扁。
/// 翻月的 `tooltip` 与 `key` 全部保留：`calendar-prev-month` /
/// `calendar-next-month` 是既有测试的锚点。
class _HeaderButton extends StatefulWidget {
  const _HeaderButton({
    super.key,
    required this.onPressed,
    this.icon,
    this.label,
    this.tooltip,
  }) : assert(icon != null || label != null, 'need icon or label');

  /// 图标按钮用（翻月）。
  final IconData? icon;

  /// 文字按钮用（今天）；文字已可见，不需要 `tooltip`。
  final String? label;

  /// 悬浮提示；同时作为无障碍标签（图标按钮没有可读文字）。
  final String? tooltip;

  final VoidCallback onPressed;

  @override
  State<_HeaderButton> createState() => _HeaderButtonState();
}

class _HeaderButtonState extends State<_HeaderButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.tokens;
    final density = _densityOf(theme);
    final Color foreground = _hovered ? t.ink : t.ink2;

    final Widget child = widget.icon != null
        ? Icon(widget.icon, color: foreground)
        : Text(
            widget.label ?? '',
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: density.labelSize,
              height: 1,
              color: foreground,
            ),
          );

    Widget button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered ? t.sunken : t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: InkWell(
          onTap: widget.onPressed,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: Container(
            constraints: BoxConstraints(
              minWidth: density.controlMinSize,
              minHeight: density.controlMinSize,
            ),
            padding: widget.icon == null
                ? EdgeInsets.symmetric(horizontal: density.padH)
                : null,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              border: Border.all(color: t.hairStrong, width: 1),
            ),
            child: child,
          ),
        ),
      ),
    );

    final tooltip = widget.tooltip;
    if (tooltip != null) {
      button = Tooltip(
        message: tooltip,
        child: Semantics(button: true, label: tooltip, child: button),
      );
    }
    return button;
  }
}