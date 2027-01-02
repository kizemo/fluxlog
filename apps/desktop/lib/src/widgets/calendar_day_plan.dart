import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import '../theme/spacing_tokens.dart';

/// 日历页网格下方的「当日计划」列表（B90 需求 3）。
///
/// 口径（派工书 D-2）：看的就是**选中日那一天**的计划，
/// `plan_item.date == selectedDateProvider`。数据源直接用现成的
/// [planItemsProvider]（`watchByDate`，已按「收口沉底 + 优先级权重 + 创建时间」
/// 排好序），本页零新增查询、`packages/` 零改动。
///
/// 本列表**只读**：不提供勾选、编辑、拖拽、右键菜单。要改计划回今日页的时间轴，
/// 这里只负责让用户「在日历上点一天就能看见那天排了什么」。
///
/// B103（D2 日历编辑闭环）：列表**本体仍然只读**，但列表区多了一个**动作位**
/// 「在今日页打开这一天」—— 点它就把壳层切到今日页，今日页因为日期态是全局
/// [selectedDateProvider]，会渲染**这一天**的方格时间轴，于是「看」接上了「改」。
/// 回调由壳层注入（`app.dart` 的 `case 'calendar'`）；为 `null` 时动作位**禁用**
/// （安全退化：不崩，也不假装能跳）。
class CalendarDayPlan extends ConsumerWidget {
  /// 创建当日计划列表。
  ///
  /// 日期不通过构造参数传：列表自己 [selectedDateProvider]，与页面点格子的写入口
  /// 是同一个 provider，切换日期自动重建，不需要页面再往下传一遍。
  ///
  /// [onOpenToday] 是唯一的对外动作口（跳今日页）；`null` ⇒ 动作位禁用。
  const CalendarDayPlan({super.key, this.onOpenToday});

  /// 「在今日页打开这一天」的动作回调（壳层注入）；`null` ⇒ 动作位禁用。
  final VoidCallback? onOpenToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String date = ref.watch(selectedDateProvider);
    final AsyncValue<List<PlanItemData>> items = ref.watch(planItemsProvider);
    final t = context.tokens;
    final density = _densityOf(Theme.of(context));
    final AppLocalizations l10n = _l10nOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.calendarDayPlanTitle(date),
          key: const ValueKey<String>('calendar-day-plan-title'),
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontFamilyFallback: AppFonts.displayFallback,
            fontSize: AppFonts.fs16,
            fontWeight: FontWeight.w600,
            height: 1.25,
            color: t.ink,
          ),
        ),
        const SizedBox(height: AppTokens.gapCard),
        // 动作位：标题正下方（列表仍只读，这一位负责「去改」）。
        _OpenTodayButton(
          label: l10n.calendarDayPlanOpenToday,
          onPressed: onOpenToday == null
              ? null
              : () {
                  // 先把选中日钉在列表当前这一天（幂等写回，防「列表已换日、
                  // 动作位还拿着旧日期」的时序错位），再叫壳层切页。
                  ref.read(selectedDateProvider.notifier).state = date;
                  onOpenToday!();
                },
        ),
        const SizedBox(height: AppTokens.gapCard),
        items.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: SpacingTokens.lg),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (Object error, StackTrace stack) => Padding(
            padding: const EdgeInsets.symmetric(vertical: SpacingTokens.sm),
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
          data: (List<PlanItemData> data) {
            if (data.isEmpty) {
              return Text(
                l10n.calendarDayPlanEmpty,
                key: const ValueKey<String>('calendar-day-plan-empty'),
                style: TextStyle(
                  fontFamily: AppFonts.body,
                  fontFamilyFallback: AppFonts.bodyFallback,
                  fontSize: density.labelSize,
                  height: 1.4,
                  color: t.meta,
                ),
              );
            }
            final List<Widget> rows = <Widget>[];
            for (int i = 0; i < data.length; i++) {
              if (i > 0) {
                rows.add(Container(height: 1, color: t.hair));
              }
              rows.add(
                _PlanRow(
                  key: ValueKey<String>(
                    'calendar-day-plan-item-${data[i].id}',
                  ),
                  item: data[i],
                  density: density,
                  l10n: l10n,
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: rows,
            );
          },
        ),
      ],
    );
  }
}

/// 「在今日页打开这一天」动作位（B103 · D2 日历编辑闭环）。
///
/// 形状：一张小卡片按钮（`card` 底 + `hairStrong` 边），与日历页页头那套
/// 按钮同一语言（见 `pages\calendar_page.dart` 的 `_HeaderButton`）。
/// 禁用态（回调缺失）：底色下沉、字色转 `faint`，点不动 —— 安全退化，不崩。
class _OpenTodayButton extends StatelessWidget {
  /// 创建动作位按钮。
  ///
  /// 不带 `key`：动作位的 key 挂在里层的 `TextButton` 上（`TextButton` 自己
  /// 才是可点、可断的那个节点）。
  const _OpenTodayButton({required this.label, this.onPressed});

  /// 按钮文案（中英各一份，走 l10n）。
  final String label;

  /// 点击动作；`null` ⇒ 禁用。
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final DensityProfile density = _densityOf(Theme.of(context));

    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const ValueKey<String>('calendar-day-plan-open-today'),
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: t.ink2,
          disabledForegroundColor: t.faint,
          backgroundColor: t.card,
          disabledBackgroundColor: t.sunken,
          side: BorderSide(color: t.hairStrong, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radius),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: density.padH,
            vertical: density.padV,
          ),
          minimumSize: Size(0, density.controlMinSize),
          textStyle: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: density.labelSize,
            height: 1.2,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

/// 列表单行：时段 → 标题 → 来源 / 状态。
///
/// 三段都是纯文本，没有可交互包装：这一版列表只读（派工书 D-7）。
class _PlanRow extends StatelessWidget {
  const _PlanRow({
    super.key,
    required this.item,
    required this.density,
    required this.l10n,
  });

  final PlanItemData item;
  final DensityProfile density;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bool closed =
        item.status == PlanStatus.done.code ||
        item.status == PlanStatus.cancelled.code;
    final String? status = _statusLabelOf(item.status, l10n);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 92,
            child: Text(
              _timeLabelOf(item, l10n),
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontFamilyFallback: AppFonts.monoFallback,
                fontSize: density.labelSize,
                height: 1.4,
                color: item.plannedStart == null ? t.meta : t.ink2,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppTokens.gapCard),
          Expanded(
            child: Text(
              item.title,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: density.bodySize,
                height: 1.4,
                color: closed ? t.meta : t.ink,
                decoration: item.status == PlanStatus.cancelled.code
                    ? TextDecoration.lineThrough
                    : null,
                decorationColor: t.meta,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.gapCard),
          Text(
            _sourceLabelOf(item, l10n),
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: density.labelSize,
              height: 1.4,
              color: t.meta,
            ),
          ),
          if (status != null) ...<Widget>[
            const SizedBox(width: 8),
            Text(
              status,
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: density.labelSize,
                height: 1.4,
                color: item.status == PlanStatus.done.code ? t.accentInk : t.meta,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 时段读数：`09:00–09:30`；只排了起点就是 `09:00`；没排时段走占位文案。
String _timeLabelOf(PlanItemData item, AppLocalizations l10n) {
  final int? start = item.plannedStart;
  if (start == null) {
    return l10n.calendarDayPlanNoTime;
  }
  final int? end = item.plannedEnd;
  if (end == null) {
    return _clockLabel(start);
  }
  return '${_clockLabel(start)}–${_clockLabel(end)}';
}

/// 分钟数 → `HH:mm`。
///
/// 不复用 `widgets\timeline\slot_state.dart` 的 `formatMinute`：那个函数会先把
/// 分钟对齐到 5 分钟格（时间轴拖拽需要），而这里的时长是对话框里填的**原始值**，
/// 对齐过去会把 `09:07` 显示成 `09:05`，等于篡改读数。
String _clockLabel(int minute) {
  final String hour = (minute ~/ 60).toString().padLeft(2, '0');
  final String rest = (minute % 60).toString().padLeft(2, '0');
  return '$hour:$rest';
}

/// 来源标签：`origin_ref` 的两种结构化前缀优先，其余按 `source_type` 五值。
///
/// `learning:<materialId>:<stepId>` / `recurring:<ruleId>` 是 B45 / B90 写进来的
/// 结构化出处（见 `packages\core_db\lib\src\connection.g.dart` 的 `originRef`），
/// 光看 `source_type` 分不出「学习加入」与「循环任务」。
String _sourceLabelOf(PlanItemData item, AppLocalizations l10n) {
  final String originRef = item.originRef ?? '';
  if (originRef.startsWith('learning:')) {
    return l10n.calendarDayPlanSourceLearning;
  }
  if (originRef.startsWith('recurring:')) {
    return l10n.calendarDayPlanSourceRecurring;
  }
  if (item.sourceType == PlanSourceType.habit.code) {
    return l10n.calendarDayPlanSourceHabit;
  }
  if (item.sourceType == PlanSourceType.todo.code) {
    return l10n.calendarDayPlanSourceTodo;
  }
  if (item.sourceType == PlanSourceType.project.code) {
    return l10n.calendarDayPlanSourceProject;
  }
  if (item.sourceType == PlanSourceType.increment.code) {
    return l10n.calendarDayPlanSourceIncrement;
  }
  return l10n.calendarDayPlanSourceManual;
}

/// 状态标签：`pending` 是常态、不占字；其余三态各有读词。
String? _statusLabelOf(String status, AppLocalizations l10n) {
  if (status == PlanStatus.done.code) {
    return l10n.calendarDayPlanStatusDone;
  }
  if (status == PlanStatus.cancelled.code) {
    return l10n.calendarDayPlanStatusCancelled;
  }
  if (status == PlanStatus.deferred.code) {
    return l10n.calendarDayPlanStatusDeferred;
  }
  return null;
}

/// 从主题反查密度档（口径与 `pages\calendar_page.dart` 的 `_densityOf` 一致）。
DensityProfile _densityOf(ThemeData theme) {
  final size = theme.textTheme.bodyLarge?.fontSize;
  for (final density in DensityProfile.values) {
    if (density.bodySize == size) {
      return density;
    }
  }
  return DensityProfile.comfortable;
}

/// 取当前语言的文案表；测试里上方没有 [L10nScope] 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;
