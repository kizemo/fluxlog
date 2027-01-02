// =============================================================================
// 移动时间轴（B63 W1）：今天 tab 的图形化网格 + 移动原生交互
// =============================================================================
// 与桌面的关系：
//   · 逻辑层**直接复用** `widgets/timeline/slot_state.dart`（四态 / 几何 /
//     `gridEntriesOf`）、`slot_layout.dart`（切段与车道装箱）与
//     `timeline_store.dart`（真写库通道）。这三个文件的平台纯净性已逐文件
//     核验并写进 `docs/b63-w1-report.md` §2：没有 import 桌面壳 / 窗口 / 托盘。
//   · 渲染层**移动原生重写**：桌面 `day_grid.dart` import 了 `providers_p1`、
//     `learning_store`、`outcome_composer` 等桌面件，拖进移动壳会污染平台
//     纯净性。所以刻度、条目块、现在线全部在这里用 `CustomPaint` + `Stack` 重画。
//   · 交互**不复刻鼠标**：桌面是 hover / 拖拽 / 右键；移动端是
//     点按空位 → 新建、点按条目 → 详情、长按条目 → 回填 / 移动。
//
// 数据全部来自仓储（`mobileTodayEntriesProvider` → `planItem.listByDate`），
// 与桌面 `today_page` 同一份查询：没有一条写死的假数据。
// =============================================================================

import 'dart:math' as math;

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import '../widgets/timeline/slot_layout.dart';
import '../widgets/timeline/slot_state.dart';
import '../widgets/timeline/timeline_store.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_entry_detail_sheet.dart';
import 'mobile_strings.dart';
import 'mobile_timeline_rules.dart';

/// 左侧整点刻度栏宽度。
///
/// W1b：40 → 44。100% 字号下「HH:mm」约 33px 宽，200% 下会到 66px；旧值扣掉
/// 右内边距只剩 34px，真机上整点刻度被折成一字一行。加宽 4px 之外，刻度文字
/// 还套了 `FittedBox(scaleDown)`（见 `_MobileAxis`），保证任何字号都单行。
const double _kAxisWidth = 44;

/// 网格线的视觉权重。
///
/// W1b 缺陷③：一刻钟竖线原来是 alpha 0.22 / 线宽 0.7，在真机高 DPI 屏上几乎
/// 看不见。这些常量是**可测**的：`mobileGridLinePaint` 与
/// `mobileQuarterLineXPositions` 直接暴露判据，测试不必去读 `CustomPainter`
/// 的私有字段。
///
/// 层级必须保持「整点 > 一刻钟」：整点横线 alpha 0.55 / 线宽 1，一刻钟竖线
/// 0.46 / 线宽 1。
const double kMobileGridHourAlpha = 0.55;
const double kMobileGridHourStroke = 1;
const double kMobileGridQuarterAlpha = 0.46;
const double kMobileGridQuarterStroke = 1;

/// 网格线画笔。整点与一刻钟只差这两个旋钮，测试可直接断言层级关系。
@visibleForTesting
Paint mobileGridLinePaint(Color lineColor, {required bool hour}) => Paint()
  ..color = lineColor.withValues(
    alpha: hour ? kMobileGridHourAlpha : kMobileGridQuarterAlpha,
  )
  ..strokeWidth = hour ? kMobileGridHourStroke : kMobileGridQuarterStroke;

/// 每行里一刻钟竖线的 x 坐标（第 1..[kGridCols]-1 列，不含左右边界）。
///
/// 整点竖线就是格子本身的外边界（轴线与网格左右两侧），所以这里只给内部
/// 三条 —— 每行恰好 3 条竖线，不多画一套。
@visibleForTesting
List<double> mobileQuarterLineXPositions(double width) => <double>[
  for (int col = 1; col < kGridCols; col++) col * width / kGridCols,
];

/// 一天的时间轴网格（纯展示 + 回调，不含任何读写）。
///
/// 之所以把它做成**无仓储依赖**的控件：widget 测试可以直接喂合成的
/// [GridEntry] 列表验证「渲染位置 / 点按分钟 / 长按目标」，不需要建库。
/// 真实写入在 [MobileTimelineSection] 里。
///
/// W1b：控件**不自带滚动**。整日网格按自然高度（[SlotLayout.totalHeight]，
/// 无并发车道时等于 `kGridHeight` = 792）一次铺开，滚动交给外层「今天」页
/// 唯一的 `SingleChildScrollView`。旧实现里套了一层同向 `SingleChildScrollView`
/// + 260–560 的高度预算，形成嵌套滚动：内层窗口停在「现在」附近后，外层再也
/// 滚不动，真机上 21:00 以后看不全。
class MobileDayTimeline extends StatelessWidget {
  /// 构造。
  const MobileDayTimeline({
    super.key,
    required this.entries,
    required this.nowMinute,
    this.window = kMobileDayWindow,
    this.onTapEmpty,
    this.onTapEntry,
    this.onLongPressEntry,
  });

  /// 当天所有带排期的条目投影（[gridEntriesOf] 的输出）。
  final List<GridEntry> entries;

  /// 当前分钟数（`hour * 60 + minute`），用来画「现在」线。
  final int nowMinute;

  /// 可见整点窗口。
  final DayWindow window;

  /// 点按空时段：回调该段的起始分钟（已对齐到格首）。
  final ValueChanged<int>? onTapEmpty;

  /// 点按既有条目。
  final ValueChanged<GridEntry>? onTapEntry;

  /// 长按既有条目。
  final ValueChanged<GridEntry>? onLongPressEntry;

  @override
  Widget build(BuildContext context) {
    final SlotLayout layout = layoutSlots(window, entries);

    return SizedBox(
      key: const ValueKey<String>('mobile-timeline'),
      // 整日自然高度，不按屏高预算裁剪 —— 滚动交给外层页面。
      height: layout.totalHeight,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double gridWidth =
              math.max(0, constraints.maxWidth - _kAxisWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: _kAxisWidth,
                child: _MobileAxis(window: window, layout: layout),
              ),
              SizedBox(
                width: gridWidth,
                height: layout.totalHeight,
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _MobileGridPainter(
                          window: window,
                          layout: layout,
                          lineColor:
                              Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    // 空时段命中区在下层：条目块压在上面，点条目优先。
                    ..._emptySlots(layout, gridWidth),
                    ..._segments(context, layout, gridWidth),
                    if (nowMinute >= window.startMinute &&
                        nowMinute <= window.endMinute)
                      _nowLine(context, layout, gridWidth),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 72 个透明命中格（18 行 × 4 列）。逐格挂 key，设备判据与 widget 测试都能
  /// 按分钟精确定位，不依赖坐标换算。
  List<Widget> _emptySlots(SlotLayout layout, double gridWidth) {
    final double cellWidth = gridWidth / kGridCols;
    final List<Widget> slots = <Widget>[];
    for (int row = 0; row < window.rows; row++) {
      for (int col = 0; col < kGridCols; col++) {
        final int minute =
            window.startMinute + row * 60 + col * kSlotMinutes;
        slots.add(Positioned(
          left: col * cellWidth,
          top: layout.rowTops[row],
          width: cellWidth,
          height: layout.rowHeights[row],
          child: GestureDetector(
            key: ValueKey<String>('mobile-timeline-slot-$minute'),
            behavior: HitTestBehavior.opaque,
            onTap: onTapEmpty == null ? null : () => onTapEmpty!(minute),
            child: const SizedBox.shrink(),
          ),
        ));
      }
    }
    return slots;
  }

  List<Widget> _segments(
    BuildContext context,
    SlotLayout layout,
    double gridWidth,
  ) {
    final List<Widget> tiles = <Widget>[];
    for (final SlotSegment segment in layout.segments) {
      final GridEntry entry = segment.entry;
      tiles.add(Positioned.fromRect(
        rect: layout.tileRect(segment, gridWidth),
        child: GestureDetector(
          // 同一条目跨行会切出多段，key 带行号才不会撞。
          key: ValueKey<String>(
            'mobile-timeline-entry-${entry.id}-r${segment.row}',
          ),
          behavior: HitTestBehavior.opaque,
          onTap: onTapEntry == null ? null : () => onTapEntry!(entry),
          onLongPress: onLongPressEntry == null
              ? null
              : () => onLongPressEntry!(entry),
          child: _MobileSlotChip(entry: entry),
        ),
      ));
    }
    return tiles;
  }

  Widget _nowLine(BuildContext context, SlotLayout layout, double gridWidth) {
    final double y = _yOfMinute(layout, nowMinute);
    return Positioned(
      key: const ValueKey<String>('mobile-timeline-now'),
      left: 0,
      top: y,
      width: gridWidth,
      height: 1.5,
      child: const IgnorePointer(
        child: ColoredBox(color: TimelinePalette.nowLine),
      ),
    );
  }
}

/// 分钟 → 像素纵坐标。
///
/// 不能用 `window.yOf`：行高会被并发车道撑高（[SlotLayout.rowHeights]），
/// 必须按**实际行高**换算，否则「现在」线在并发行会偏。
double _yOfMinute(SlotLayout layout, int minute) {
  final int row = layout.rowOfMinute(minute);
  final int rowStart = layout.window.startMinute + row * 60;
  final double within = ((minute - rowStart).clamp(0, 60)) / 60;
  return layout.rowTops[row] + within * layout.rowHeights[row];
}

/// 左侧整点刻度。
class _MobileAxis extends StatelessWidget {
  const _MobileAxis({required this.window, required this.layout});

  final DayWindow window;
  final SlotLayout layout;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int row = 0; row < window.rows; row++)
          SizedBox(
            height: layout.rowHeights[row],
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.only(right: SpacingTokens.fine, top: SpacingTokens.micro),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topRight,
                  child: Text(
                    formatMinute(window.startMinute + row * 60),
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 网格线：整点实线 + 一刻钟淡线。
class _MobileGridPainter extends CustomPainter {
  const _MobileGridPainter({
    required this.window,
    required this.layout,
    required this.lineColor,
  });

  final DayWindow window;
  final SlotLayout layout;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint hour = mobileGridLinePaint(lineColor, hour: true);
    final Paint quarter = mobileGridLinePaint(lineColor, hour: false);
    final List<double> quarterXs = mobileQuarterLineXPositions(size.width);
    for (int row = 0; row < window.rows; row++) {
      final double top = layout.rowTops[row];
      final double bottom = layout.rowTops[row + 1];
      canvas.drawLine(Offset(0, top), Offset(size.width, top), hour);
      for (final double x in quarterXs) {
        canvas.drawLine(Offset(x, top), Offset(x, bottom), quarter);
      }
    }
    final double bottom = layout.rowTops[window.rows];
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), hour);
  }

  @override
  bool shouldRepaint(covariant _MobileGridPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.lineColor != lineColor;
}

/// 一个条目块。四态底色与桌面 `day_grid.dart` 的语义一一对应（不共享代码，
/// 共享判据）：已完成 → primaryContainer；习惯 → tertiaryContainer；
/// 回填（已过去未打勾）→ secondaryContainer；预排 → surface 系。
class _MobileSlotChip extends StatelessWidget {
  const _MobileSlotChip({required this.entry});

  final GridEntry entry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool completed = entry.completed;
    final Color fill;
    final Color fg;
    if (completed) {
      fill = scheme.primaryContainer;
      fg = scheme.onPrimaryContainer;
    } else if (entry.kind == SlotKind.habit) {
      fill = scheme.tertiaryContainer;
      fg = scheme.onTertiaryContainer;
    } else if (entry.kind == SlotKind.backfill) {
      fill = scheme.secondaryContainer;
      fg = scheme.onSecondaryContainer;
    } else {
      fill = scheme.surfaceContainerHighest;
      fg = scheme.onSurfaceVariant;
    }
    final String range =
        '${formatMinute(entry.startMinute)}–${formatMinute(entry.endMinute)}';
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: fg.withValues(alpha: 0.25), width: 0.7),
      ),
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.xs),
      alignment: Alignment.centerLeft,
      child: Text(
        '$range ${entry.title}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: fg,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 今天 tab 的时间轴区块：接仓储、写库、开弹层。
class MobileTimelineSection extends ConsumerWidget {
  /// 构造。
  const MobileTimelineSection({super.key, this.clock});

  /// 取「现在」的方式；测试可注入固定时钟，生产走 [DateTime.now]。
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final String date = ref.watch(todayProvider);
    final DateTime now = (clock ?? DateTime.now)();
    final int nowMinute = now.hour * 60 + now.minute;
    final AsyncValue<List<PlanItemData>> async =
        ref.watch(mobileTodayEntriesProvider);
    final List<PlanItemData> rows = <PlanItemData>[
      ...?async.asData?.value,
    ];
    final List<GridEntry> grid = gridEntriesOf(
      rows,
      date: date,
      todayIso: date,
      nowMinute: nowMinute,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(t.mobileTimelineTitle, style: theme.textTheme.titleMedium),
            ),
            Text(
              formatMinute(nowMinute),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: SpacingTokens.micro),
        Text(t.mobileTimelineHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.sm),
        if (async.isLoading && rows.isEmpty)
          Text(t.mobileLoading)
        else if (async.hasError)
          Text(
            t.mobileLoadFailed('${async.error}'),
            style: TextStyle(color: theme.colorScheme.error),
          )
        else
          MobileDayTimeline(
            entries: grid,
            nowMinute: nowMinute,
            onTapEmpty: (int startMinute) =>
                _openCreateSheet(context, ref, date, nowMinute, startMinute),
            onTapEntry: (GridEntry entry) => _openDetail(context, rows, entry),
            onLongPressEntry: (GridEntry entry) =>
                _openActions(context, ref, rows, date, nowMinute, entry),
          ),
      ],
    );
  }
}

/// 按 id 找回仓储行：`GridEntry` 只带渲染需要的字段，写库要整行。
PlanItemData? _rowOf(List<PlanItemData> rows, String id) {
  for (final PlanItemData row in rows) {
    if (row.id == id) {
      return row;
    }
  }
  return null;
}

void _refreshTimeline(WidgetRef ref) {
  ref.invalidate(mobileTodayEntriesProvider);
  ref.invalidate(mobileHistoryEntriesProvider);
}

/// 点空位 → 新建弹层。意图（回填 / 预排）在这一刻定下，写库时原样传下去。
Future<void> _openCreateSheet(
  BuildContext context,
  WidgetRef ref,
  String date,
  int nowMinute,
  int startMinute,
) {
  final MobileSlotIntent intent = mobileSlotIntentOf(
    date: date,
    startMinute: startMinute,
    todayIso: date,
    nowMinute: nowMinute,
  );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => MobileTimelineCreateSheet(
      date: date,
      todayIso: date,
      nowMinute: nowMinute,
      startMinute: startMinute,
      intent: intent,
    ),
  );
}

/// 点条目 → 复用既有详情弹层（B60 W1 / B61 T3 的同一份实现）。
Future<void> _openDetail(
  BuildContext context,
  List<PlanItemData> rows,
  GridEntry entry,
) {
  final PlanItemData? row = _rowOf(rows, entry.id);
  if (row == null) {
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) =>
        MobileEntryDetailSheet(entry: row),
  );
}

enum _EntryAction { complete, move, detail }

/// 长按条目 → 移动原生操作单：回填完成 / 调整时间 / 打开详情。
///
/// 不复刻桌面右键菜单：三项都指向仓储真写库。
Future<void> _openActions(
  BuildContext context,
  WidgetRef ref,
  List<PlanItemData> rows,
  String date,
  int nowMinute,
  GridEntry entry,
) async {
  final PlanItemData? row = _rowOf(rows, entry.id);
  if (row == null) {
    return;
  }
  final _EntryAction? action = await showModalBottomSheet<_EntryAction>(
    context: context,
    builder: (BuildContext sheetContext) => _EntryActionSheet(entry: row),
  );
  if (!context.mounted) {
    return;
  }
  switch (action) {
    case null:
      return;
    case _EntryAction.detail:
      await _openDetail(context, rows, entry);
    case _EntryAction.complete:
      await _completeEntry(context, ref, row);
    case _EntryAction.move:
      await _moveEntry(context, ref, row);
  }
}

Future<void> _completeEntry(
  BuildContext context,
  WidgetRef ref,
  PlanItemData row,
) async {
  final AppLocalizations t = L10nScope.of(context);
  try {
    await ref.read(repositoriesProvider).planItem.setStatus(
          row.id,
          PlanStatus.done,
        );
    _refreshTimeline(ref);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(t.mobileEntryMarked(t.mobileStatusLabel(PlanStatus.done.code))),
      ),
    );
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.mobileTimelineCompleteFailed('$error'))),
    );
  }
}

/// 调整开始时间：**id 不变**，走 `TimelineStore.reschedule`（与桌面拖动同一条
/// 写入通道），时长按原值保留，最少一格。
Future<void> _moveEntry(
  BuildContext context,
  WidgetRef ref,
  PlanItemData row,
) async {
  final AppLocalizations t = L10nScope.of(context);
  final int? start = row.plannedStart;
  final int? end = row.plannedEnd;
  if (start == null || end == null) {
    return;
  }
  final TimeOfDay? picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: start ~/ 60, minute: start % 60),
  );
  if (picked == null || !context.mounted) {
    return;
  }
  final int newStart = alignMinuteDown(picked.hour * 60 + picked.minute);
  final int duration = math.max(kSlotMinutes, end - start);
  final int newEnd = math.min(kMobileDayWindow.endMinute, newStart + duration);
  try {
    await TimelineStore(ref.read(repositoriesProvider)).reschedule(
      planItemId: row.id,
      startMinute: newStart,
      endMinute: newEnd,
    );
    _refreshTimeline(ref);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.mobileTimelineMoved(formatMinute(newStart)))),
    );
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.mobileTimelineMoveFailed('$error'))),
    );
  }
}

class _EntryActionSheet extends StatelessWidget {
  const _EntryActionSheet({required this.entry});

  final PlanItemData entry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.sm),
            child: Text(
              entry.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          ListTile(
            key: const ValueKey<String>('mobile-timeline-action-complete'),
            leading: const Icon(Icons.check_circle_outline),
            title: Text(t.mobileTimelineActionComplete),
            onTap: () => Navigator.of(context).pop(_EntryAction.complete),
          ),
          ListTile(
            key: const ValueKey<String>('mobile-timeline-action-move'),
            leading: const Icon(Icons.schedule),
            title: Text(t.mobileTimelineActionMove),
            onTap: () => Navigator.of(context).pop(_EntryAction.move),
          ),
          ListTile(
            key: const ValueKey<String>('mobile-timeline-action-detail'),
            leading: const Icon(Icons.edit_outlined),
            title: Text(t.mobileTimelineActionDetail),
            onTap: () => Navigator.of(context).pop(_EntryAction.detail),
          ),
          ListTile(
            key: const ValueKey<String>('mobile-timeline-action-cancel'),
            leading: const Icon(Icons.close),
            title: Text(t.mobileTimelineActionCancel),
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// 点空位后的新建弹层：标题 / 备注 + 保存。
///
/// 与 `MobileEntryDetailSheet.newEntry` 的区别：这里必须带**排期**，所以走
/// `TimelineStore.createManual`（桌面同一写入通道），而不是 `planItem.create`。
///
/// B63 W4b 诉求 3：弹层里可以选一个**已建立的习惯**，选了就走
/// `TimelineStore.createFromHabit`（计划行 `source_type='habit'` + 同日打卡行），
/// 没选仍旧是手填条目 —— 两条路都是桌面同一写入通道，UI 层不插裸 `plan_item`。
class MobileTimelineCreateSheet extends ConsumerStatefulWidget {
  /// 构造。
  const MobileTimelineCreateSheet({
    super.key,
    required this.date,
    required this.todayIso,
    required this.nowMinute,
    required this.startMinute,
    required this.intent,
  });

  /// 条目日期（今天 tab ⇒ 恒等于 [todayIso]）。
  final String date;

  /// 真实「今天」，用来判定回填；与 [date] 分开传，未来日预排时口径不变。
  final String todayIso;

  /// 当前分钟数。
  final int nowMinute;

  /// 该时段起始分钟。
  final int startMinute;

  /// 回填 / 预排。
  final MobileSlotIntent intent;

  @override
  ConsumerState<MobileTimelineCreateSheet> createState() =>
      _MobileTimelineCreateSheetState();
}

class _MobileTimelineCreateSheetState
    extends ConsumerState<MobileTimelineCreateSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _detail = TextEditingController();
  bool _busy = false;
  String? _error;

  /// 选中的习惯（`null` = 手填条目）。
  ///
  /// 选了习惯 ⇒ 走 `TimelineStore.createFromHabit`（习惯入格恒为 `done`，
  /// 与桌面 `day_grid` 同一写入通道）；没选 ⇒ 走 `createManual`，行为不变。
  HabitData? _habit;

  int get _endMinute => mobileDefaultEndMinute(
        startMinute: widget.startMinute,
        intent: widget.intent,
      );

  /// 选中 / 取消选中一个习惯。
  void _selectHabit(HabitData? habit) {
    setState(() {
      _habit = habit;
      if (habit != null) {
        // 标题默认取习惯名（PC 侧习惯入格标题＝习惯名），用户仍可改。
        _title.text = habit.name;
      }
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final AppLocalizations t = L10nScope.of(context);
    final String title = _title.text.trim();
    final String detail = _detail.text.trim();
    final HabitData? habit = _habit;
    if (habit == null && title.isEmpty) {
      setState(() => _error = t.mobileCaptureEmptyTitle);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final TimelineStore store = TimelineStore(ref.read(repositoriesProvider));
      final String id = habit == null
          ? await store.createManual(
              date: widget.date,
              title: title,
              detail: detail,
              startMinute: widget.startMinute,
              endMinute: _endMinute,
              todayIso: widget.todayIso,
              nowMinute: widget.nowMinute,
            )
          // 习惯入格恒为 `done`（打卡即已做），没有「回填才打勾」这条分叉，
          // 所以这里不传时钟两参数 —— 与桌面 `day_grid` 逐字同口径。
          : await store.createFromHabit(
              date: widget.date,
              habit: habit,
              startMinute: widget.startMinute,
              endMinute: _endMinute,
            );
      // 习惯入格写进去的标题是习惯名；用户改过标题就补一次改名
      // （`setTitle` 是仓储既有写入通道，不是裸 SQL）。
      if (habit != null && title.isNotEmpty && title != habit.name) {
        await ref.read(repositoriesProvider).planItem.setTitle(id, title);
      }
      // 写库后立刻回读：确认这一行真的带着排期落进了当天（与捕获页同口径）。
      final List<PlanItemData> rows =
          await ref.read(repositoriesProvider).planItem.listByDate(widget.date);
      PlanItemData? created;
      for (final PlanItemData row in rows) {
        if (row.id == id) {
          created = row;
          break;
        }
      }
      if (created == null) {
        throw StateError('created id=$id not found after read-back');
      }
      // 习惯分支额外回读：这一行必须真的挂在选中的习惯上
      // （`source_type='habit'` + `source_id=<习惯 id>`）。
      if (habit != null &&
          (created.sourceType != PlanSourceType.habit.code ||
              created.sourceId != habit.id)) {
        throw StateError(
          'habit slot mismatch: source_type=${created.sourceType} '
          'source_id=${created.sourceId}',
        );
      }
      _refreshTimeline(ref);
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileCaptureSaved)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileEntrySaveFailed('$error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    // 可选习惯清单：口径 = **未归档**习惯（`listActive()`），与「管理习惯」弹层
    // 同一份列表 —— 用户要选的是「已经建立的习惯」，不是「今天恰好排程的习惯」
    // （今天不排程的习惯照样能选进来入格）。
    final AsyncValue<List<HabitData>> habitsAsync =
        ref.watch(mobileActiveHabitsProvider);
    final List<HabitData> habits = <HabitData>[...?habitsAsync.asData?.value];
    final String range =
        '${formatMinute(widget.startMinute)}–${formatMinute(_endMinute)}';
    return Padding(
      key: const ValueKey<String>('mobile-timeline-create-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            Text(
              t.mobileTimelineCreateTitle(range),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: SpacingTokens.micro),
            Text(
              widget.intent == MobileSlotIntent.backfill
                  ? t.mobileTimelineBackfillNote
                  : t.mobileTimelinePlannedNote,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: SpacingTokens.lg),
            // 习惯选择（B63 W4b 诉求 3）：一个习惯都没有时整块不出现，不留空白区。
            if (habits.isNotEmpty) ...<Widget>[
              Text(t.mobileHabitTitle, style: theme.textTheme.labelLarge),
              const SizedBox(height: SpacingTokens.sm),
              Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.xs,
                children: <Widget>[
                  for (final HabitData habit in habits)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'mobile-timeline-create-habit-${habit.id}',
                      ),
                      label: Text(
                        habit.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: _habit?.id == habit.id,
                      onSelected: (bool selected) =>
                          _selectHabit(selected ? habit : null),
                    ),
                ],
              ),
              const SizedBox(height: SpacingTokens.lg),
            ],
            TextField(
              key: const ValueKey<String>('mobile-timeline-create-title'),
              controller: _title,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: t.mobileEntryTitleLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-timeline-create-detail'),
              controller: _detail,
              minLines: 2,
              maxLines: 4,
              // 习惯入格没有备注字段（`createFromHabit` 不写 detail）：选了习惯
              // 就把备注置灰，免得用户以为写了会保存。
              enabled: _habit == null,
              decoration: InputDecoration(
                labelText: t.mobileEntryDetailLabel,
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.md),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: SpacingTokens.lg),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              children: <Widget>[
                FilledButton(
                  key: const ValueKey<String>('mobile-timeline-create-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(t.mobileEntrySave),
                ),
                TextButton(
                  key: const ValueKey<String>('mobile-timeline-create-cancel'),
                  onPressed:
                      _busy ? null : () => Navigator.of(context).pop(),
                  child: Text(t.mobileEntryCancel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}