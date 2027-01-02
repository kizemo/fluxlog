// =============================================================================
// 甘特图 · 自绘（Task 56 / B22 改版，B23 增点选与拖拽把手）
// =============================================================================
// 口径（控制器裁决，不得另做设计决策）：
//   · 横条 = 项目区间（`project.start_date`..`project.end_date`）。只知道一端时
//     退化成该已知日的单日条；两端都不知道就**不画条**（不臆造另一端）。
//   · 块 = 任务（`project_milestone.start_date`..`target_date`）。两端都有 ⇒ 跨列
//     长条；只有 `target_date` ⇒ 单日块；`target_date` 为空 ⇒ 不画块，只在项目
//     行上记「未排期 N 条」。
//   · 布局 = **项目行 + 每个有目标日的任务各一行**，左标签列与右图表列逐行对齐
//     （B22 D4：任务区间要能一眼看出起止，挤在同一行里画不出跨日条）。
//   · 可视区间 = 所有项目起止日 + 所有任务起止日里的最小 / 最大日（闭区间）；
//     一个端点都没有 ⇒ 画不出任何东西（空态）。
//
// B23（契约 D5）追加：
//   · 点选：块上挂 `onTap` ⇒ `onMilestoneTap(id)`；`selectedMilestoneId` 命中的块
//     换高亮样式（选中态**由页面单一持有**，本组件只是受控显示）。
//   · 拖拽：任务块左右两端各挂一枚 8px 把手（`handleStartKey` / `handleEndKey`），
//     拖动时块的位置与宽度**实时跟随**，松开才 `onMilestoneRangeChanged` 提交换期。
//     像素 → 天数 = `round(累计 dx / dayWidth)`；左把手不越过右端、右把手不越过
//     左端；临时结果超出可视区间时**可视区间跟着扩**（不把日期夹回旧区间）。
//   · **默认参数下行为逐字不变**（坑 48）：不传回调就不画把手、不换样式，块与横条
//     的几何（`blockKey` / `barKey` 的 rect）与 B22 完全一致。
//
// 为什么不用纯 `CustomPaint`：任务块要能被 widget test 定位（取 `getRect` 比
// x 坐标，判别「块落在目标日」），所以用 `Stack` + `Positioned`，每块带一枚
// `ValueKey`（见 [GanttChart.blockKey]）。
//
// 颜色一律取 `context.tokens`（浅色 / 深色两态都由 `ThemeTokens` 下发），
// 本文件没有一处静态色值。
// =============================================================================

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';

/// 甘特图里的一条任务块（项目下的一条里程碑）。
@immutable
class GanttMilestone {
  /// 构造。
  const GanttMilestone({
    required this.id,
    required this.title,
    required this.targetDate,
    this.startDate,
  });

  /// `project_milestone.id`（同时用作块的定位 key）。
  final String id;

  /// 任务标题（块里显示的字）。
  final String title;

  /// 结束日 / 目标日（`YYYY-MM-DD`）；`null` = 未排期 ⇒ **不画块**。
  final String? targetDate;

  /// 开始日（`YYYY-MM-DD`）；`null` = 单日任务（块宽固定一格）。
  ///
  /// 与 [targetDate] 都给了时块宽按跨天数拉伸；早于 [targetDate] 由数据层
  /// 保证，这里不重复校验（画图不做业务裁决，越界只会被 clamp 到图内）。
  final String? startDate;
}

/// 甘特图里的一行项目。
@immutable
class GanttProject {
  /// 构造。
  const GanttProject({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.milestones,
  });

  /// `project.id`（同时用作横条的定位 key）。
  final String id;

  /// 项目名称（左侧标签列显示）。
  final String name;

  /// 开始日期（`YYYY-MM-DD`）；`null` = 未定。
  final String? startDate;

  /// 结束日期（`YYYY-MM-DD`）；`null` = 未定。
  final String? endDate;

  /// 该项目的全部任务。
  final List<GanttMilestone> milestones;

  /// 未排期（`target_date` 为空）的任务条数。
  int get unscheduledCount => milestones
      .where((GanttMilestone milestone) => milestone.targetDate == null)
      .length;
}

/// 甘特图（多项目 × 多任务，自绘）。
class GanttChart extends StatefulWidget {
  /// 创建甘特图。
  const GanttChart({
    required this.projects,
    this.dayWidth = 26,
    this.headerLabel = '项目 / 任务',
    this.emptyLabel = '没有可排期的日期',
    this.unscheduledLabelBuilder,
    this.selectedMilestoneId,
    this.onMilestoneTap,
    this.onMilestoneRangeChanged,
    this.resizeStartHint,
    this.resizeEndHint,
    super.key,
  });

  /// 要画的行（顺序即渲染顺序）。
  final List<GanttProject> projects;

  /// 一天的宽（像素）。
  final double dayWidth;

  /// 左上角表头文案。
  final String headerLabel;

  /// 没有任何可排期日期时的空态文案。
  final String emptyLabel;

  /// 「未排期 N 条」文案（由页面用当前语言的文案表拼好）。
  final String Function(int count)? unscheduledLabelBuilder;

  /// 受控选中态：命中的任务块用高亮样式。
  final String? selectedMilestoneId;

  /// 点选任务块 ⇒ 通知页面（选中态由页面单一持有）。
  final void Function(String id)? onMilestoneTap;

  /// 拖动把手松开 ⇒ 提交新区间（`YYYY-MM-DD`，`null` = 该端为空）。
  ///
  /// `null`（默认）= **不画把手**、块不可拖 ⇒ 几何与 B22 逐字一致。
  final void Function(String id, String? startDate, String? endDate)?
      onMilestoneRangeChanged;

  /// 拖左把手的提示文案；`null` = 不挂 `Tooltip`。
  final String? resizeStartHint;

  /// 拖右把手的提示文案；`null` = 不挂 `Tooltip`。
  final String? resizeEndHint;

  /// 任务块的定位 key（测试与页面定位用）。
  static Key blockKey(String milestoneId) =>
      ValueKey<String>('gantt-block-$milestoneId');

  /// 项目横条的定位 key。
  static Key barKey(String projectId) =>
      ValueKey<String>('gantt-bar-$projectId');

  /// 未排期计数的定位 key。
  static Key unscheduledKey(String projectId) =>
      ValueKey<String>('gantt-unscheduled-$projectId');

  /// 任务块**左端**拖拽把手的定位 key（B23 D5）。
  static Key handleStartKey(String milestoneId) =>
      ValueKey<String>('gantt-handle-start-$milestoneId');

  /// 任务块**右端**拖拽把手的定位 key（B23 D5）。
  static Key handleEndKey(String milestoneId) =>
      ValueKey<String>('gantt-handle-end-$milestoneId');

  /// 项目行的高度（横条垂直居中）。
  static const double rowHeight = 34;

  /// 每个任务行的高度。
  static const double taskRowHeight = 26;

  /// 横条高度。
  static const double barHeight = 10;

  /// 任务块高度。
  static const double blockHeight = 20;

  /// 拖拽把手的宽度（覆盖在块边缘内，不撑大块的 rect）。
  static const double handleWidth = 8;

  /// 甘特图的可视区间（闭区间，两端都是日历日）。
  ///
  /// 取「所有项目的起止日」与「所有任务的起止日」里的最小 / 最大日；一个端点
  /// 都没有时返回 `null`（画不出任何东西）。
  static ({DateTime from, DateTime to})? visibleRange(
    List<GanttProject> projects,
  ) {
    DateTime? min;
    DateTime? max;
    for (final GanttProject project in projects) {
      for (final String? iso in <String?>[
        project.startDate,
        project.endDate,
        for (final GanttMilestone milestone in project.milestones) ...<String?>[
          milestone.startDate,
          milestone.targetDate,
        ],
      ]) {
        final DateTime? day = parseDay(iso);
        if (day == null) {
          continue;
        }
        final DateTime? curMin = min;
        final DateTime? curMax = max;
        if (curMin == null || day.isBefore(curMin)) {
          min = day;
        }
        if (curMax == null || day.isAfter(curMax)) {
          max = day;
        }
      }
    }
    final DateTime? lo = min;
    final DateTime? hi = max;
    if (lo == null || hi == null) {
      return null;
    }
    return (from: lo, to: hi);
  }

  /// 解析 `YYYY-MM-DD`（严格四段数字 + 真实日期）；不是日历日返回 `null`。
  static DateTime? parseDay(String? iso) {
    if (iso == null) {
      return null;
    }
    final Match? match =
        RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(iso.trim());
    if (match == null) {
      return null;
    }
    final int year = int.parse(match.group(1)!);
    final int month = int.parse(match.group(2)!);
    final int day = int.parse(match.group(3)!);
    final DateTime parsed = DateTime.utc(year, month, day);
    // `DateTime.utc` 会把越界值顺延（2 月 30 日 ⇒ 3 月 2 日），这里比回去。
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  /// `DateTime` ⇒ `YYYY-MM-DD`。
  static String formatDay(DateTime day) {
    final String m = day.month.toString().padLeft(2, '0');
    final String d = day.day.toString().padLeft(2, '0');
    return '${day.year}-$m-$d';
  }

  static String _defaultUnscheduledLabel(int count) => '未排期 $count 条';

  @override
  State<GanttChart> createState() => _GanttChartState();
}

/// 拖的是任务块的哪一端。
enum _GanttDragEdge {
  /// 左把手 = 开始日。
  start,

  /// 右把手 = 结束日。
  end,
}

class _GanttChartState extends State<GanttChart> {
  /// 正在拖的任务 id；`null` = 没在拖。
  String? _dragId;

  String? get _dragKey => _dragId;

  /// 正在拖的是哪一端。
  _GanttDragEdge? _dragEdge;

  /// 拖起手时的原始起点 / 终点（只存在于本 state，不写库）。
  DateTime? _dragBaseStart;
  DateTime? _dragBaseEnd;

  /// 本次拖拽的累计水平位移（像素）。
  double _dragDx = 0;

  /// 累计位移 ⇒ 天数（一天 = `dayWidth` 像素，四舍五入到整天）。
  int get _dragDays => (_dragDx / widget.dayWidth).round();

  void _startDrag(GanttMilestone milestone, _GanttDragEdge edge) {
    final DateTime? end = GanttChart.parseDay(milestone.targetDate);
    if (end == null) {
      return;
    }
    setState(() {
      _dragId = milestone.id;
      _dragEdge = edge;
      _dragBaseStart = GanttChart.parseDay(milestone.startDate) ?? end;
      _dragBaseEnd = end;
      _dragDx = 0;
    });
  }

  void _updateDrag(DragUpdateDetails details) {
    setState(() => _dragDx += details.delta.dx);
  }

  void _resetDrag() {
    if (_dragId == null && _dragEdge == null && _dragDx == 0) {
      return;
    }
    setState(() {
      _dragId = null;
      _dragEdge = null;
      _dragBaseStart = null;
      _dragBaseEnd = null;
      _dragDx = 0;
    });
  }

  void _endDrag() {
    final String? id = _dragKey;
    final _GanttDragEdge? edge = _dragEdge;
    final DateTime? baseStart = _dragBaseStart;
    final DateTime? baseEnd = _dragBaseEnd;
    final int days = _dragDays;
    final GanttMilestone? milestone = _milestoneById(id);
    _resetDrag();
    if (id == null || edge == null || baseStart == null || baseEnd == null) {
      return;
    }
    if (milestone == null || days == 0) {
      return;
    }
    final ({DateTime start, DateTime end}) next =
        _shiftRange(baseStart, baseEnd, edge, days);
    final bool wasSingleDay = GanttChart.parseDay(milestone.startDate) == null;
    final String startIso = GanttChart.formatDay(next.start);
    final String endIso = GanttChart.formatDay(next.end);
    // 本来就是单日任务（`start_date` 为空，只有一个目标日）且拖的是右端 ⇒
    // 仍然只有「一天」这一处落点，保持 `start_date` 为空，不凭空把它变成
    // 「起止相等的区间」（语义与数据都更干净）。
    widget.onMilestoneRangeChanged?.call(
      id,
      wasSingleDay && edge == _GanttDragEdge.end ? null : startIso,
      endIso,
    );
  }

  GanttMilestone? _milestoneById(String? id) {
    if (id == null) {
      return null;
    }
    for (final GanttProject project in widget.projects) {
      for (final GanttMilestone milestone in project.milestones) {
        if (milestone.id == id) {
          return milestone;
        }
      }
    }
    return null;
  }

  /// 按拖拽端把区间平移 [days] 天，并夹取（开始不晚于结束）。
  static ({DateTime start, DateTime end}) _shiftRange(
    DateTime baseStart,
    DateTime baseEnd,
    _GanttDragEdge edge,
    int days,
  ) {
    DateTime start = baseStart;
    DateTime end = baseEnd;
    if (edge == _GanttDragEdge.start) {
      start = baseStart.add(Duration(days: days));
      if (start.isAfter(end)) {
        start = end;
      }
    } else {
      end = baseEnd.add(Duration(days: days));
      if (end.isBefore(start)) {
        end = start;
      }
    }
    return (start: start, end: end);
  }

  /// 拖拽中的临时区间（`null` = 没在拖）。
  ({DateTime start, DateTime end})? get _dragTemp {
    final _GanttDragEdge? edge = _dragEdge;
    final DateTime? baseStart = _dragBaseStart;
    final DateTime? baseEnd = _dragBaseEnd;
    if (_dragId == null || edge == null || baseStart == null || baseEnd == null) {
      return null;
    }
    return _shiftRange(baseStart, baseEnd, edge, _dragDays);
  }

  /// 可视区间：把拖拽中的临时端点也算进去（拖出旧区间时动态扩展）。
  ({DateTime from, DateTime to}) _rangeWithDrag(
    ({DateTime from, DateTime to}) base,
  ) {
    final ({DateTime start, DateTime end})? temp = _dragTemp;
    if (temp == null) {
      return base;
    }
    DateTime from = base.from;
    DateTime to = base.to;
    if (temp.start.isBefore(from)) {
      from = temp.start;
    }
    if (temp.end.isAfter(to)) {
      to = temp.end;
    }
    return (from: from, to: to);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final ({DateTime from, DateTime to})? base =
        GanttChart.visibleRange(widget.projects);
    if (base == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.snugWide, horizontal: SpacingTokens.snug),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTokens.radius),
          border: Border.all(color: tokens.hairSoft, width: 1),
        ),
        child: Text(
          widget.emptyLabel,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppFonts.fs12, color: tokens.faint),
        ),
      );
    }

    final ({DateTime from, DateTime to}) range = _rangeWithDrag(base);
    final int totalDays = range.to.difference(range.from).inDays + 1;
    final double cell = widget.dayWidth;
    final double chartWidth = totalDays * cell;
    // 标签列宽随系统字号缩放一起放大（大字号档下不许挤成一条缝）。
    final double labelWidth = MediaQuery.textScalerOf(context).scale(132);
    final String Function(int count) unscheduledLabel =
        widget.unscheduledLabelBuilder ?? GanttChart._defaultUnscheduledLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            SizedBox(
              width: labelWidth,
              child: Text(
                widget.headerLabel,
                style: TextStyle(fontSize: AppFonts.fs11_5, color: tokens.meta),
              ),
            ),
            Expanded(
              child: Text(
                '${GanttChart.formatDay(range.from)} → '
                '${GanttChart.formatDay(range.to)}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontFamilyFallback: AppFonts.monoFallback,
                  fontSize: AppFonts.fs11_5,
                  color: tokens.meta,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: SpacingTokens.fine),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: labelWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final GanttProject project in widget.projects) ...<Widget>[
                    SizedBox(
                      height: GanttChart.rowHeight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: AppFonts.fs12_5, color: tokens.ink),
                          ),
                          if (project.unscheduledCount > 0)
                            Text(
                              unscheduledLabel(project.unscheduledCount),
                              key: GanttChart.unscheduledKey(project.id),
                              style: TextStyle(fontSize: AppFonts.fs11, color: tokens.faint),
                            ),
                        ],
                      ),
                    ),
                    // 任务行：标题只写在右侧块里（左列留空，避免同一个标题被
                    // `find.text` 命中两份，也不给窄列再挤一行字）。
                    for (final GanttMilestone milestone in project.milestones)
                      if (GanttChart.parseDay(milestone.targetDate) != null)
                        const SizedBox(height: GanttChart.taskRowHeight),
                  ],
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final GanttProject project in widget.projects) ...<Widget>[
                      _projectRow(project, range.from, cell, chartWidth, tokens),
                      for (final GanttMilestone milestone in project.milestones)
                        if (GanttChart.parseDay(milestone.targetDate) != null)
                          _taskRow(
                            milestone,
                            range.from,
                            cell,
                            chartWidth,
                            tokens,
                          ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 一个项目行：只有项目区间的横条（垂直居中）。
  Widget _projectRow(
    GanttProject project,
    DateTime from,
    double cell,
    double chartWidth,
    ThemeTokens tokens,
  ) {
    // 项目横条：只知道一端时退化成单日条；两端都不知道就不画。
    final DateTime? start = GanttChart.parseDay(project.startDate);
    final DateTime? end = GanttChart.parseDay(project.endDate);
    final DateTime? barStart = start ?? end;
    final DateTime? barEnd = end ?? start;
    final List<Widget> layers = <Widget>[];
    if (barStart != null && barEnd != null) {
      final int fromIndex = barStart.difference(from).inDays;
      final int toIndex = barEnd.difference(from).inDays;
      final int left = fromIndex < 0 ? 0 : fromIndex;
      final int right = toIndex < 0 ? 0 : toIndex;
      final int span = right - left + 1;
      final double raw = span * cell - 4;
      layers.add(
        Positioned(
          left: left * cell,
          top: (GanttChart.rowHeight - GanttChart.barHeight) / 2,
          width: raw < 6 ? 6 : raw,
          height: GanttChart.barHeight,
          child: DecoratedBox(
            key: GanttChart.barKey(project.id),
            decoration: BoxDecoration(
              color: tokens.inkWash,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: tokens.hairStrong, width: 1),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: chartWidth,
      height: GanttChart.rowHeight,
      child: Stack(clipBehavior: Clip.none, children: layers),
    );
  }

  /// 一个任务行：块宽按 `startDate..targetDate` 的跨度拉伸。
  Widget _taskRow(
    GanttMilestone milestone,
    DateTime from,
    double cell,
    double chartWidth,
    ThemeTokens tokens,
  ) {
    final DateTime endFallback =
        GanttChart.parseDay(milestone.targetDate)!;
    DateTime start = GanttChart.parseDay(milestone.startDate) ?? endFallback;
    DateTime end = endFallback;
    // 拖拽中的那一块用临时值（不写库，松开才提交）。
    final ({DateTime start, DateTime end})? temp = _dragTemp;
    if (_dragKey == milestone.id && temp != null) {
      start = temp.start;
      end = temp.end;
    }
    final int fromIndex = start.difference(from).inDays;
    final int toIndex = end.difference(from).inDays;
    final int left = fromIndex < 0 ? 0 : fromIndex;
    final int right = toIndex < left ? left : toIndex;
    final int span = right - left + 1;
    final double raw = span * cell - 4;
    final double blockW = raw < 8 ? 8 : raw;
    final bool selected = widget.selectedMilestoneId == milestone.id;

    final bool draggable = widget.onMilestoneRangeChanged != null;
    // 单日任务（`start_date` 为空）起点即终点 ⇒ 只挂右把手（契约 D5）。
    final bool singleDay = GanttChart.parseDay(milestone.startDate) == null;

    return SizedBox(
      width: chartWidth,
      height: GanttChart.taskRowHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: left * cell,
            top: (GanttChart.taskRowHeight - GanttChart.blockHeight) / 2,
            width: blockW,
            height: GanttChart.blockHeight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onMilestoneTap == null
                  ? null
                  : () => widget.onMilestoneTap!(milestone.id),
              child: DecoratedBox(
                key: GanttChart.blockKey(milestone.id),
                decoration: BoxDecoration(
                  color: selected ? tokens.accent : tokens.accentWash,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(
                    color: selected ? tokens.accentInk : tokens.accent,
                    width: selected ? 1.5 : 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    milestone.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppFonts.fs10,
                      color: selected ? tokens.paper : tokens.accentInk,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (draggable) ...<Widget>[
            if (!singleDay)
              _handleLayer(
                key: GanttChart.handleStartKey(milestone.id),
                hint: widget.resizeStartHint,
                edge: _GanttDragEdge.start,
                milestone: milestone,
                left: left * cell,
                blockW: blockW,
              ),
            _handleLayer(
              key: GanttChart.handleEndKey(milestone.id),
              hint: widget.resizeEndHint,
              edge: _GanttDragEdge.end,
              milestone: milestone,
              left: left * cell,
              blockW: blockW,
            ),
          ],
        ],
      ),
    );
  }

  /// 拖拽把手：压在块边缘**内**的 8px 命中区（不撑大 `blockKey` 的 rect）。
  Widget _handleLayer({
    required Key key,
    required String? hint,
    required _GanttDragEdge edge,
    required GanttMilestone milestone,
    required double left,
    required double blockW,
  }) {
    final Widget handle = GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      // 把手只有 8px 宽：按 `.down` 起算，指针位移才 1:1 折成天数（默认 `.start`
      // 会把越过手势斜距的那 20px 吃掉，用户被迫多拖一截才动一天）。
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (_) => _startDrag(milestone, edge),
      onHorizontalDragUpdate: (DragUpdateDetails details) {
        if (_dragKey != milestone.id) {
          return;
        }
        _updateDrag(details);
      },
      onHorizontalDragEnd: (_) => _endDrag(),
      onHorizontalDragCancel: _resetDrag,
      child: const MouseRegion(cursor: SystemMouseCursors.resizeLeftRight),
    );
    final String? text = hint;
    return Positioned(
      left: edge == _GanttDragEdge.start
          ? left
          : left + blockW - GanttChart.handleWidth,
      top: (GanttChart.taskRowHeight - GanttChart.blockHeight) / 2,
      width: GanttChart.handleWidth,
      height: GanttChart.blockHeight,
      child: text == null ? handle : Tooltip(message: text, child: handle),
    );
  }
}