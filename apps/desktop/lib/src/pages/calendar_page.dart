import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import '../widgets/calendar_day_plan.dart';
import '../widgets/calendar_month_view.dart';
import '../widgets/date_bar.dart';
import '../theme/spacing_tokens.dart';

/// 日历页：进入任意一天的唯一入口（B 版「墨径 · 账页流」）。
///
/// 今日页只能 `←` / `→` 一天天挪，跨到上个月或下周要按几十次。本页把
/// [CalendarMonthView] 铺进账页，用户点哪一天就切到哪一天：过去日进补录
/// 模式、未来日进预排模式，判定统一交给 [DateBar] 与今日页（spec §13.3）。
///
/// B90 需求 3 之后，本页**不跳走**：点格子只把
/// [selectedDateProvider] 写成那一天，网格下方的 [CalendarDayPlan] 就地换成
/// 那天的计划列表，页面留在原地继续看。因此本页不再需要「点完一天之后回哪儿」
/// 的跳转回调（旧的 `onDayPicked` 与 `Navigator.pop` 两条通道一起下线）。
///
/// 与今日页一样，本页**不自建壳**：`Scaffold` / `AppBar` 由 `LedgerShell`
/// 承担。
///
/// B103（D2 日历编辑闭环）：本日历页多一个出口 —— 当日列表区那个
/// 「在今日页打开这一天」动作位。动作位的回调由壳层注入（[onOpenToday]），
/// 点它就把壳层切到今日页；今日页的日期态是全局 provider，所以那边显示的
/// 仍是**这一天**，可以照常编辑那天的条目。
class CalendarPage extends ConsumerStatefulWidget {
  /// 创建日历页。
  ///
  /// [onOpenToday] 是「在今日页打开这一天」的动作回调（壳层注入）；`null`
  /// ⇒ 当日列表区那个动作位禁用（安全退化，不崩）。
  const CalendarPage({super.key, this.onOpenToday});

  /// 「在今日页打开这一天」的动作回调（壳层注入）。
  final VoidCallback? onOpenToday;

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

    // 节日开关与联系人纪念日：两个 provider 都可能还在 loading（或出错），
    // 此时按「没有数据」处理 —— 副文本行是锦上添花，不该让整月网格停在
    // 转圈上，更不该因为一条节日查询失败就把日历整页变成错误态。
    final Set<String> disabledFestivals =
        ref.watch(festivalPrefsProvider).asData?.value ?? const <String>{};
    final int viewMonth = monthOfKey(_month) ?? DateTime.now().month;
    final List<ContactEvent> contactEvents =
        ref.watch(contactEventsProvider(viewMonth)).asData?.value ??
        const <ContactEvent>[];

    // 整页可滚：网格 + 当日计划列表叠起来可能超过视口高度。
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
                        fontSize: AppFonts.fs24,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: SpacingTokens.micro),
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
              padding: EdgeInsets.symmetric(vertical: SpacingTokens.xl),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
            error: (error, stack) => Padding(
              padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
              child: SelectableText(
                '$error',
                style: TextStyle(
                  fontFamily: AppFonts.body,
                  fontFamilyFallback: AppFonts.bodyFallback,
                  fontSize: AppFonts.fs12_5,
                  color: t.accentInk,
                ),
              ),
            ),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // 单列版式（B90）：网格独占主区全宽，右栏下线。
                // 网格下面接「当日计划」：点哪天的格子就换哪天的列表。
                CalendarMonthView(
                  month: _month,
                  days: data.days,
                  today: today,
                  // 两行副文本在页面这层就算成「日期 → 文本」，控件只管画：
                  // 过滤（关掉的节日 / 英文态的农历节日）与拼接（`张三·生日`）
                  // 都依赖语言与设置，放在页面里才不会渗进控件。
                  festivalLabels: _festivalLabels(l10n, disabledFestivals),
                  contactLabels: _contactLabels(contactEvents, l10n),
                  onPickDay: _pickDay,
                ),
                const SizedBox(height: AppTokens.gapSec),
                CalendarDayPlan(
                  key: const ValueKey<String>('calendar-day-plan'),
                  onOpenToday: widget.onOpenToday,
                ),
              ],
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

  /// 选中一天：只写回 [selectedDateProvider]。
  ///
  /// B90 需求 3：本页点格子后**留在原地** —— 网格下方的 [CalendarDayPlan]
  /// 自己看 [selectedDateProvider]，写进去就换成那天的列表。因此这里不再调用
  /// 任何跳转回调，也不再 `pop`（旧行为是「点完就回今日页」，那样用户看不到
  /// 那天的计划）。
  void _pickDay(String date) {
    ref.read(selectedDateProvider.notifier).state = date;
  }

  /// 本月逐日的节日副文本（第一行）。
  ///
  /// 日期串从**视图月份**推出来，不从 `data.days` 反查：副文本回答的是「这个月
  /// 哪天有什么节日」，与「这天有没有记录」无关；补白格（上下月的灰日）不需要
  /// 它，控件也只在本月格上渲染副文本。
  ///
  /// 农历节日跟着语言走：中文态显示（春节、中秋、清明……），英文态只显示公历
  /// 节日 —— 英文用户看到 `Spring Festival` 会读成「春天的节日」，`Mid-Autumn`
  /// 更是无从对应，显示出来只是噪音。
  Map<String, List<String>> _festivalLabels(
    AppLocalizations l10n,
    Set<String> disabledKeys,
  ) {
    final bool includeLunar = l10n.language == AppLanguage.zh;
    final DateTime first = DateTime.parse('$_month-01');
    final int length = DateTime(first.year, first.month + 1, 0).day;
    final Map<String, List<String>> result = <String, List<String>>{};
    for (int day = 1; day <= length; day++) {
      final String date = isoDate(DateTime(first.year, first.month, day));
      final List<String> keys = festivalsOn(
        date,
        includeLunar: includeLunar,
        disabledKeys: disabledKeys,
      );
      if (keys.isEmpty) {
        continue;
      }
      result[date] = <String>[for (final key in keys) l10n.festivalLabel(key)];
    }
    return result;
  }

  /// 本月逐日的联系人纪念日副文本（第二行）。
  ///
  /// 只算**当前展示年份**里真实存在的日子：2 月 29 日在平年不落格，必须跳过
  /// （`DateTime(2026, 2, 29)` 会自动滚到 3 月 1 日，不校验就会把纪念日挂到
  /// 错的那一天）。同一天有多人时按名字排序，控件只取第一条。
  Map<String, List<String>> _contactLabels(
    List<ContactEvent> events,
    AppLocalizations l10n,
  ) {
    final int year = DateTime.parse('$_month-01').year;
    final Map<String, List<String>> result = <String, List<String>>{};
    final List<ContactEvent> sorted = <ContactEvent>[...events]
      ..sort((ContactEvent a, ContactEvent b) {
        final int byName = a.contactName.compareTo(b.contactName);
        return byName != 0 ? byName : a.eventType.compareTo(b.eventType);
      });
    for (final ContactEvent event in sorted) {
      final DateTime when = DateTime(year, event.month, event.day);
      if (when.month != event.month || when.day != event.day) {
        continue;
      }
      final String label =
          '${event.contactName}·${l10n.contactEventTypeLabel(event.eventType)}';
      result.putIfAbsent(isoDate(when), () => <String>[]).add(label);
    }
    return result;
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