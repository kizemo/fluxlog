// =============================================================================
// 方格时间轴 · 18×4 网格本体
// =============================================================================
// 为什么背景用 `CustomPaint` 而不是 72 个 `InkWell`：
//   72 个可聚焦控件会把 Tab 序列撑成一场灾难，而且每格一个 `InkWell` 的
//   命中测试开销与重建面积都远超收益。这里只有**一个**右键入口 + **一个**
//   `DragTarget`，坐标由像素反算分钟。
//
// 为什么条目单独一层 `Positioned`：
//   格子是 15 分钟的**刻度**，条目是**连续区间**。两者混在一层会让「条目
//   跨格」这件事变得表达不出来。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../providers_p1.dart';
import '../../reminders/reminder_selection.dart';
import '../../theme/app_tokens.dart';
import '../confirm_dialog.dart';
import '../day_timeline.dart';
import '../focus_ring.dart';
import '../ledger_checkbox.dart';
import '../priority_hover_bubble.dart';
import 'plan_item_detail_dialog.dart';
import 'plan_item_detail_save.dart';
import 'slot_context_menu.dart';
import 'slot_fill.dart';
import 'slot_hover_card.dart';
import 'slot_layout.dart';
import 'slot_range_dialog.dart';
import 'slot_state.dart';
import 'timeline_store.dart';
import '../../theme/spacing_tokens.dart';
import '../../theme/app_fonts.dart';

/// 四态 → 底色。绘制层只做这一处映射，判定顺序在 `slot_state.dart`。
///
/// 颜色由调用方传入（`build` 顶部取一次 `context.tokens`）：`CustomPainter`
/// 与条目外壳都要用它，而它们都不该各自去碰 `BuildContext`。
Color colorOfSlotKind(SlotKind kind, ThemeTokens tokens) => switch (kind) {
  SlotKind.habit => tokens.slotHabit,
  SlotKind.backfill => tokens.slotBackfill,
  SlotKind.done => tokens.slotDone,
  SlotKind.plannedOpen => tokens.slotPlan,
};

/// 条目该用哪个**底色**：类型轴（习惯）+ 完成轴叠加后的结果。
///
/// Task 54 · 诉求 2 的落点：用户打完勾，格子底色要退到去彩度的 `slotDone`，
/// 没做完的才留在 `slotPlan` / `slotBackfill` 的暖色里 —— 未完成的因此更显眼。
///
/// 为什么不能只看 `kind`：四态判定顺序是铁律 `habit → backfill → done →
/// plannedOpen`（见 `slot_state.dart` 文件头）。任何「计划起点已到」的条目
/// `kind` 恒为 `SlotKind.backfill`，**打勾之后也还是 `backfill`** —— 完成态从
/// `kind` 上根本读不出来。完成状态因此挂在 `GridEntry.completed`（显式位
/// `isDone`）上，由这一层叠加到 `kind` 的底色之上。
///
/// [colorOfSlotKind] 的映射本身不动：它仍是「kind → 该 kind 的底色」，
/// 既有逐值断言（`timeline_contrast_test.dart` / `task54_done_desaturate_test.dart`）
/// 因此逐字不变。
/// 悬停态叠墨不透明度（B24 · W3 / D4）。
///
/// 旧值是 0.06：在浅色 `slotPlan`（`0xFFF2EEE6`）上合成后最大通道差不足
/// 9/255，与「没悬停」几乎看不出区别 —— D4 要求「悬停与选中都可辨」当场落空。
/// 0.16 在同一个底色上把墨色通道压低约 32 单位，是「明显能看出被指着」而仍不
/// 盖住正文的下限侧。
const double kSlotHoverInkAlpha = 0.16;

/// 选中态叠墨不透明度（B24 · W3 / D4）。
///
/// 旧值 0.10 与旧悬停值只差 4 个百分点，两态互相分不开；现在与悬停拉开 6 个
/// 百分点（+ 选中环 1.5px 作为第二重区分），在 `slotPlan` 上通道差约 44 单位，
/// 深色主题的 `ink` 是亮色，同向单调提亮，不会出现「深色下反而变浅」的反转。
const double kSlotSelectedInkAlpha = 0.22;

Color fillOfSlot(
  GridEntry entry,
  ThemeTokens tokens, {
  bool hovered = false,
  bool selected = false,
}) {
  // 习惯是**类型轴**，优先级最高、不受完成态影响：打卡条目的底色不随勾选变化。
  // B44：网格内的习惯回填改用专用底 `slotHabitCheckin` —— `slotHabit` 仍被
  // 心情页 / 习惯管理页复用，语义不变，两者刻意分开。
  final Color base;
  if (entry.kind == SlotKind.habit) {
    base = tokens.slotHabitCheckin;
  } else if (entry.origin == GridOrigin.learning) {
    // B44：学习计划落到日程的行。来源**先于**完成态判定 —— 否则已完成的学习行
    // 会被 `slotDone` 吞掉，学习底色永远不可见。
    base = tokens.slotLearning;
  } else if (entry.origin == GridOrigin.recurring) {
    // B44：循环任务物化出的日程，同上。
    base = tokens.slotRecurring;
  } else if (entry.completed) {
    base = tokens.slotDone;
  } else {
    // 未完成的回填仍是 `slotBackfill`，未完成的计划仍是 `slotPlan` —— 与改动前一致。
    base = colorOfSlotKind(entry.kind, tokens);
  }
  // B23 · D6-1 / D6-2：悬停与选中只在上面那条四态底色上**叠一层墨色**，
  // 不改四态映射本身。两个开关都为假时直接返回 `base` ⇒ 既有「底色逐值等于
  // 某个 token」的断言（`timeline_contrast_test` / `task54_done_desaturate_test`）
  // 逐字不变。
  if (!hovered && !selected) {
    return base;
  }
  return Color.alphaBlend(
    tokens.ink.withValues(
      alpha: selected ? kSlotSelectedInkAlpha : kSlotHoverInkAlpha,
    ),
    base,
  );
}

/// 条目正文的最小可排版宽度。
///
/// 为什么需要它：条目宽度现在由「起始分钟 → 列」决定（`slot_layout.dart` 的
/// `col`）。窄视口下 15 分钟只占 `658 / 4 = 164.5px`，减掉左右各 2px 缝与
/// 内边距 8px 只剩 152.5px；而正文那串**不可压缩**的子项（复选框 22 +
/// 字形 11 及各处 3–6px 间隔）在测试字体
/// （Ahem，每字符宽 = 字号）下就要 180px 左右，`Row` 会在窄档当场
/// `RenderFlex overflowed`。
///
/// Task 50 把「起始时刻」与「进展：」从正文里搬进了悬停浮窗
/// （`slot_hover_card.dart`），正文的实际需求又降了一档；跨行续接的弯折箭头
/// 另各占 12px。这里仍**不下调**：宽视口（1400 ⇒ 内宽 262.5）本来就走
/// `maxWidth` 原值、逐像素不变；窄档与 2 倍字号档多裁一点，比让 `Row` 溢出安全。
const double kChipContentMinWidth = 260;

/// 左右边界把手（B25 · F3 / D9–D10）的**命中带宽**（像素）。
///
/// 判据下限是 10px：6px 的窄带要求用户「瞄准」才抓得住，而他报的缺陷正是
/// 「抓不到」。这里取 12px，并把整条带都放在**段内**（起点贴左缘、终点贴
/// 右缘）：命中带一旦跨出段边界，把手矩形与段边缘就会差 5px 以上，「与段
/// 边缘差 ≤2px」这条判据当场判红；段外那一半还可能被 `day-grid` 容器的
/// `Clip.antiAlias` 裁掉。
const double kEdgeHandleHitWidth = 12;

/// 把手竖线本身的宽 / 高（视觉层，比命中带窄得多）。
const double kEdgeHandleBarWidth = 2;
const double kEdgeHandleBarHeight = 12;

/// 上下边界把手（B23 · D6-3 / B27 · R1）的单条**命中带高度**（像素）。
///
/// 段自身只有 [kLaneContentHeight] = 18px：上下各 7px 之后中间仍留 4px 给整条
/// 拖动（B23 已验收能力，不得削弱）。B27 起这两个把手挂在**网格级** `Stack`，
/// 且排在左右把手之后 —— 段左上 / 右上角因此归纵向改边界，而不是被 12px 宽的
/// 横向把手先接走（那正是 D2「拖不到上一行 / 下一行」的形态之一）。
const double kResizeHandleBandHeight = 7;

/// 任务名相对行盒的**光学**竖直偏移（负值 = 上移）。
///
/// 为什么需要：`○` 与任务名的**盒**中心已经齐了（B24 实测差 0.0px），但
/// 墨迹重心不在盒中心 —— `○` 是 `JetBrains Mono` 13px 里的几何圆，几乎占满
/// em 方框；任务名是 `Inter` / `Noto Sans SC` 11px，汉字墨迹整体偏上。用户
/// 当轮原话「位置偏低」指的就是这半个像素级的错位。
///
/// 取值由 `b25_day_grid_label_optical_test.dart` 实测确定（真实字体 +
/// `toImage(pixelRatio: 2)` 像素扫描）：任务名墨迹 bbox `y=[146.5, 157.0]`
/// 中心 151.75、灰度加权重心 151.68；`○` 字形墨迹 bbox `y=[146.0, 155.5]`
/// 中心 150.75、重心 150.73 —— bbox 中心差 **1.00px**、光学重心差
/// **0.96px**，故取 `-0.5`（上移半个逻辑像素）。
///
/// 为什么必须上 2 倍栅格：dpr=1 且 `pixelRatio=1` 时，0.5px 位移会被整数化
/// 抹平，常量 0 与 -0.5 的扫描结果**逐位相同**（bbox 与重心都测不出差异）。
/// 这条数值只能由像素扫描给出，`tester.getRect` 看不见。
///
/// 为什么是半个像素而不是整数：汉字与 `○` 的**盒**中心本来就齐（B24 实测
/// 差 0.00px），光学差只来自两者字形在各自盒内的重心差。取 -1 会过冲，
/// 比不修还偏。
///
/// 为什么用 `Transform.translate` 而不是改行高 / 内边距：位移只该落在墨迹上。
/// 一改布局，B24 那条「任务名盒中心与勾选框盒中心 ≤1px」的契约会当场破掉
/// （本棒只有**升级**判据的授权，没有放宽的授权）；`Transform` 只进绘制层，
/// 盒几何逐像素不变。
const double kChipLabelOpticalOffsetY = -0.5;

/// 纵轴小时 / 横轴分钟的方格时间轴。
///
/// 数据全部走现有 provider；只有真正发生写操作时才去碰 `TimelineStore`，
/// 所以纯渲染路径不需要数据库（widget 测试因此可以裸 pump）。
class DayGrid extends ConsumerStatefulWidget {
  /// 创建网格。
  const DayGrid({super.key, required this.date, this.minimal = false});

  /// 所属日期（`YYYY-MM-DD`）。
  final String date;

  /// 极简模式：悬停浮窗里不显示详情与进展串，不藏数据。
  ///
  /// Task 50 把起始时刻与「进展：」从条目正文搬进了悬停浮窗
  /// （`slot_hover_card.dart`），正文因此只剩标题。极简/完整开关的可见回落
  /// 也跟着搬进浮窗：完整档浮窗给起止时间、标题、详情、进展、状态、级别；
  /// 极简档去掉详情与进展两行。没有它这个开关就是假按钮。
  final bool minimal;

  @override
  ConsumerState<DayGrid> createState() => _DayGridState();
}

class _DayGridState extends ConsumerState<DayGrid> {
  final GlobalKey _gridKey = GlobalKey();

  /// 最近一次 build 的条目，供拖动/右键反查时长。
  List<GridEntry> _entries = const <GridEntry>[];

  /// 最近一次 build 的布局（行高 + 车道 + 段）。
  ///
  /// 存成字段而不是每次现算：`_minuteAt` 在右键 / 拖放回调里要用它做
  /// 「像素 → 分钟」，而那时 `build` 的局部变量已经不在了。它与 [_entries]
  /// 同为「上一次渲染的输入」，两者永远同步更新。
  SlotLayout? _layout;

  /// 写操作串行化，避免连点产生重复行。
  bool _busy = false;

  TimelineStore? _store;

  TimelineStore get _storeOf =>
      _store ??= TimelineStore(ref.read(repositoriesProvider));

  /// 最近一次 build 的计划行原始数据，供条目按 id 反查状态 / 进展串。
  List<PlanItemData> _rows = const <PlanItemData>[];

  /// 选中日是否晚于今天（未来日只可预排：不可勾选、不回填）。
  ///
  /// Task 45 · W6 收窄了它的作用面：**只拦「完成 / 打勾」类动作**
  /// （[_toggleStatus]）。编辑与删除搬进详情窗后，未来日若仍拦
  /// [_openDetail]，预排的条目就既改不了级别 / 内容 / 时长、也删不掉 ——
  /// 与 [_setQuadrant] 既有口径（分级不拦未来日）自相矛盾。
  bool _future = false;

  /// 极简模式的当前值（见 [DayGrid.minimal]）：只影响悬停浮窗的内容行。
  bool _minimal = false;

  /// 悬停中的计划条目 id（B23 · D6-1）；`null` = 没有条目被悬停。
  ///
  /// 存的是**条目 id** 而不是「段」：同一条任务跨行时会被切成多段，悬停任意
  /// 一段都要让整条（含续段）一起变色 —— 用 id 做键才能一次到位，不必逐段
  /// 各记一份悬停状态、也不需要它们互相同步。
  String? _hoveredPlanItemId;

  /// 点选中的计划条目 id（B23 · D6-2）；`null` = 未选中。
  ///
  /// 选中是**单选**：点另一块直接改选，点空白清空。契约 §9.3 明确不实现
  /// 「再次单击同一块取消选中」—— 已经选中的块再点一次是**开详情**。
  String? _selectedPlanItemId;

  /// 正在拖边界改起止的条目 id（B23 · D6-3）；`null` = 没在拖。
  ///
  /// 拖动过程只写本地字段、**不落库**：`TimelineStore.reschedule` 只在
  /// `onVerticalDragEnd`（[_endResize]）里调用一次。松手前被打断不会留下
  /// 半截写入。
  String? _resizingId;

  /// 拖的是上边界（`true`，改开始）还是下边界（`false`，改结束）。
  bool _resizingStartEdge = true;

  /// 拖动中的预览起止（分钟）。松手时才作为 `reschedule` 的入参。
  int _resizeStartMinute = 0;
  int _resizeEndMinute = 0;

  /// 被拖那条边界在拖动开始时的**锚点像素**（B27 · D2）：段的**渲染上缘**
  /// （= [_segmentRectFor] 的静态 `top`），**不是** `yOfMinute(起止分钟)`。
  ///
  /// 段是行内**顶对齐**的：09:50 起手的段画在 09:00 那一行的顶上，而
  /// `yOfMinute(09:50)` 已经往下走了 36.7px。拿后者当基准，`accum == 0` 的那
  /// 一帧预览就会从行顶跳到 09:50 的像素位置（实测 34.7px），用户看到的是
  /// 「一按下去整块先蹦一下」。B27 · R2 的硬判据就是这一帧不许跳。
  double _resizeAnchorY = 0;

  /// 被拖那条边界在拖动开始时的分钟值（起点 `startMinute` / 终点 `endMinute`）。
  ///
  /// 纵向换算改成「锚点像素处的分钟差」之后，落点 = 本值 + 分钟差，不再依赖
  /// `yOfMinute(起止分钟)` 与段渲染位置之间的相对偏移（B27 · R2 的 `accum == 0`
  /// 严格等于本值，靠的就是两个 `minuteAt` 入参完全相同 ⇒ 差值为 0）。
  int _resizeBaseMinute = 0;

  /// 累计位移（像素）。
  ///
  /// 用「累计值 + 固定基准」而不是「逐次增量的当前值」重算：换基准一旦被
  /// 夹取后的预览值反噬，快速拖动时会出现「拖过去又弹回来」的粘滞感。
  double _resizeAccumDy = 0;

  /// 这次拖动改的是**横向**边界（左右把手）还是纵向边界（上下把手）。
  ///
  /// 两条轴共用 [_resizingId] / [_resizeStartMinute] / [_resizeEndMinute] 这套
  /// 预览状态，只在这里分叉：纵向按 `yOfMinute` 换算分钟，横向按「累计 dx
  /// ÷ 列宽」换算列。混用会让上下把手在松手时按错基准落库一次。
  bool _resizeHorizontal = false;

  /// 横向拖动的累计位移（像素），与 [_resizeAccumDy] 同款「累计 + 固定基准」。
  double _resizeAccumDx = 0;

  /// 拖动开始时的列宽（`gridWidth / kGridCols`），拖动期间不变。
  ///
  /// 存下来而不是每次问布局要：`SlotLayout` 本身不含宽度，而 `build` 的
  /// `gridWidth` 在 `onHorizontalDragUpdate` 里已经不在作用域内。
  double _resizeCellWidth = 0;

  /// 每个条目一个稳定焦点节点：条目会被拖动/重建，节点不能跟着重建。
  final Map<String, FocusNode> _rowNodes = <String, FocusNode>{};

  FocusNode _nodeFor(String id) =>
      _rowNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'grid-row-$id'));

  PlanItemData? _rowOf(String id) {
    for (final PlanItemData row in _rows) {
      if (row.id == id) {
        return row;
      }
    }
    return null;
  }

  @override
  void dispose() {
    for (final FocusNode node in _rowNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(planItemsProvider).asData?.value;
    final String todayIso = ref.watch(todayProvider);
    final DayWindow win = ref.watch(dayWindowProvider);
    if (items == null) {
      return SizedBox(height: win.height);
    }
    final int? nowMinute = widget.date == todayIso ? _nowMinute() : null;
    // 颜色只在 build 这里取一次，往下按参数传：`CustomPainter` 与条目外壳都不碰
    // `BuildContext`，一次 build 内的整棵子树拿到的是同一份 token。
    final ThemeTokens t = context.tokens;
    _rows = items;
    _future = widget.date.compareTo(todayIso) > 0;
    _minimal = widget.minimal;
    _entries = gridEntriesOf(
      items,
      date: widget.date,
      todayIso: todayIso,
      nowMinute: nowMinute ?? -1,
    );
    // 并发车道与行高都在这一处算完：刻度尺、格线、条目、右键落点全部从这里
    // 取几何，任何一方另起换算都会让「起始分钟」与「横轴坐标」重新分叉。
    final SlotLayout layout = layoutSlots(win, _entries);
    _layout = layout;

    // Task 46 / D-46-c：`Delete` / `Backspace` 在**方格区内**删除选中条目。
    // 快捷键挂在 DayGrid 自己身上而不是页面级：右栏、输入框、详情窗都在这个
    // 子树之外，退格不会误触删除；更近的 `EditableText` 也先消费。
    // 无选中时 [_deleteSelected] 直接返回 —— 不弹窗、不写库。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.delete): _deleteSelected,
        const SingleActivator(LogicalKeyboardKey.backspace): _deleteSelected,
      },
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final double axisWidth = tlWidthFor(box.maxWidth);
          final double axisGap = tlGapFor(box.maxWidth);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Task 49：日期表头整行删除（日期只由顶部日期模块表达），
              // 这里保留一条上沿发丝线把网格区与上方内容分开 —— 「表格感」
              // 来自这条线，而不是多套一层容器：线用 `hair`，与格子区边框同阶，
              // 不引入新色。
              Container(height: 1, color: t.hair),
              const SizedBox(height: SpacingTokens.fine),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: axisWidth,
                    height: layout.totalHeight,
                    child: _axis(layout, t),
                  ),
                  SizedBox(width: axisGap),
                  Expanded(
                    child: _gridArea(
                      layout,
                      box.maxWidth - axisWidth - axisGap,
                      t,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// 全天刻度尺（06:00–24:00）：连续竖轴 + 整点/半点双档刻度 + `晨`/`午`/`晚`。
  ///
  /// 竖轴与刻度由 [_RulerPainter] 画（纯装饰，不进语义树），小时数字与锚标仍是
  /// 真 `Text`。三者共用 `kGridRows` / `kHourRowHeight` / `kGridStartHour` 这一套
  /// 基准，和格子区逐行对齐 —— 不另起一份换算，否则刻度尺会随视口漂移。
  ///
  /// 锚标为什么排在整点数字**下方**而不是原型那样放在轴右侧：轴列在窄视口只有
  /// 52px（`tlWidthNarrow`），横排「晨 + 06:00」必然撑出 `RenderFlex`；竖排只是
  /// 读序变了，三锚与三个整点仍一一对应。
  ///
  /// 为什么用 `Stack` 而不是 `Column` + `SizedBox` 堆行：`Positioned` 子节点不参与
  /// `RenderFlex` 的溢出判定，测试字体（每字符等宽方块）把 `06:00` 折成多行时
  /// 只会被裁掉，不会把「看不全」变成一条测试错误。
  Widget _axis(SlotLayout layout, ThemeTokens t) {
    // 窗口仍从布局取：行数、起始整点、可见区间都还是 `DayWindow` 的语义，
    // 变的只有「每行多高、行顶在哪」——那两项必须走 [`SlotLayout`] 的实际
    // 行高表，否则并发任务撑高某一行后，刻度尺会与格线错开。
    final DayWindow win = layout.window;
    return Stack(
      key: const ValueKey<String>('day-grid-ruler'),
      children: <Widget>[
        Positioned.fill(child: CustomPaint(painter: _RulerPainter(layout, t))),
        for (int row = 0; row < win.rows; row++)
          Positioned(
            top: layout.rowTops[row],
            left: 0,
            right: 0,
            height: layout.rowHeights[row],
            child: Align(
              // 垂直居中：文本中心恒等于行中心（`row*44+22`），与右侧 8px
              // 短横线同一条水平中轴。用 `center` 而不是 `top`，是为了不管
              // 测试字体把 `06:00` 折成几行，中心都还是行中心 —— 这样
              // 「数字与短线对齐」才能被几何断言（|Δy| ≤ 2px），而不是靠肉眼。
              alignment: Alignment.centerRight,
              child: Padding(
                // 右侧让出刻度长度（6px）+ 呼吸，数字不压在刻度上。
                padding: const EdgeInsets.only(right: SpacingTokens.snug),
                child: Text(
                  formatMinute(win.startMinute + row * 60),
                  key: ValueKey<String>('day-grid-hour-${win.startHour + row}'),
                  style: TextStyle(
                    fontSize: AppFonts.fs12,
                    height: 1,
                    color: t.faint,
                    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        // 三段起点标记：**只留 8px 短横线，「晨 / 午 / 晚」文字已移除**。
        // 三个时段的名字在段头（`晚 · 复盘与心态`）与复盘区已有语言表达，
        // 52px 宽的窄轴上再写一遍只会把整列撑满，且与 06:00 数字抢同一行。
        // 短横线用绝对 `top` 直接落在行中心：`row*44 + (44-1)/2` ⇒ 中心恰为
        // `row*44 + 22`，与整点数字的 `centerRight` 中心同值，无需再套一层
        // 测量链（避免 `IntrinsicHeight`/`LayoutBuilder` 那类布局坑）。
        // 短横线用绝对 `top` 直接落在**该行**中心：`rowTops[row] +
        // (rowHeights[row]-1)/2`。并发把某行撑到 66px 后，中心也跟着下移
        // 半个增量 —— 与整点数字的 `centerRight` 中心仍同值。
        for (final int hour in _kSegmentStartHours)
          if (win.contains(hour * 60))
            Positioned(
              top:
                  layout.yOfMinute(hour * 60) +
                  (layout.rowHeights[layout.rowOfMinute(hour * 60)] - 1) / 2,
              left: 0,
              child: Container(
                key: ValueKey<String>('day-grid-segment-mark-$hour'),
                width: 8,
                height: 1,
                color: t.hairStrong,
              ),
            ),
      ],
    );
  }

  /// 三段起点（06:00 / 12:00 / 18:00）的整点小时数。
  ///
  /// 与格子区三段底色的切分点**同一份真源**（[_segmentTintsOf] 的顺序即本表
  /// 的顺序）：改这里就得改那里，否则短横线会落在色带之外，标记与底色互相打脸。
  static const List<int> _kSegmentStartHours = <int>[6, 12, 18];

  /// 三段底色，顺序与 [_kSegmentStartHours] 一一对应（06–12 / 12–18 / 18–24）。
  ///
  /// 只取既有中性阶（`card` / `paper` / `sunken`），不新造 hex、不引入新色相；
  /// 赭石在方格区仍然禁用。差异刻意轻微：这是「分区提示」，不是三块卡片。
  ///
  /// 为什么是函数而不是 `static const`：深色主题下这三段底色必须跟着
  /// `ThemeTokens` 换，运行期颜色进不了编译期常量表。
  static List<Color> _segmentTintsOf(ThemeTokens t) => <Color>[
    t.gridSectionMorning,
    t.gridSectionNoon,
    t.gridSectionEvening,
  ];

  Widget _gridArea(SlotLayout layout, double gridOuterWidth, ThemeTokens t) {
    // 段矩形的横轴换算要用**内容区**宽度：`day-grid` 这个 `Container` 的 1px
    // 边框左右各吃 1px，组件堆里所有条目与列线都画在边框之内。
    final double gridWidth = gridOuterWidth - 2 < 0 ? 0 : gridOuterWidth - 2;
    return GestureDetector(
      // B23 · D6-2：点空白处取消选中。手势竞技场里准入顺序由**内向外**，
      // 条目内部的 `InkWell` / 把手识别器先入，所以点条目不会被这里抢走；
      // 只有真正落在格线上的点击才会走到 [_clearSelection]。
      onTap: _clearSelection,
      onSecondaryTapDown: (TapDownDetails details) =>
          _onContextMenu(_minuteAt(details.localPosition)),
      child: DragTarget<String>(
        // 前缀分流全部落在 `_onDrop`：`plan:<id>` / `todo:<id>` / `habit:<id>`
        // 在这里只要求带分隔符。
        onWillAcceptWithDetails: (DragTargetDetails<String> details) =>
            details.data.contains(':'),
        onAcceptWithDetails: (DragTargetDetails<String> details) =>
            _onDrop(details.data, details.offset),
        builder:
            (
              BuildContext context,
              List<String?> candidate,
              List<dynamic> rejected,
            ) {
              return Container(
                key: const ValueKey<String>('day-grid'),
                height: layout.totalHeight,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(AppTokens.radius),
                  border: Border.all(
                    color: candidate.isEmpty ? t.hair : t.hairStrong,
                  ),
                ),
                child: Stack(
                  key: _gridKey,
                  children: <Widget>[
                    // 三段底色必须在**最底层**（Stack 第一子层）：它是格子的
                    // 本来底色，`_SlotPainter` 的网格线要画在它**之上**，否则
                    // 1px 格线会被整片盖掉。放第一子层后：底色在最底 ✅、
                    // 网格线仍可见 ✅，且色带不参与 hit-test（点选仍落在格子上）。
                    // 高度取布局总高（而不是 `Positioned.fill` 的内容区高度）：
                    // 色带与格线必须共用同一套 `rowTops` 坐标；差那 1px 边框就会
                    // 让色带边界与格线错开。多出的 1–2px 由 `Stack` 的硬裁切吃掉
                    // （`Stack` 不像 `RenderFlex` 那样断言溢出），视觉上只是最后
                    // 一段色带的底边贴着容器边框。
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: layout.totalHeight,
                      child: Column(
                        key: const ValueKey<String>('day-grid-section-tint'),
                        children: _sectionTintChildren(layout, t),
                      ),
                    ),
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SlotPainter(layout, t),
                      ),
                    ),
                    // 条目按**段**渲染（一条条目跨行时切成多段），不再整条满宽
                    // 占位：左缘由起点分钟换算的列决定，纵向落位由车道决定。
                    for (final SlotSegment seg in layout.segments)
                      _segmentTile(seg, layout, gridWidth, t),
                    // 左右边界把手（B25 · F3 / D9–D10）挂在**网格级** `Stack`，
                    // 而不是段内那个 `Stack`：段自身只有 18px 高、宽度也就几
                    // 百像素，`Positioned` 的窄带一旦溢出就会被段外裁剪吃掉，
                    // 而且过不了 `RenderBox.size.contains` 的命中判定。
                    // 排在条目之后 ⇒ `Stack` 逆序命中先到把手，指针压在段
                    // 边缘时抓到的是边界（而不是整条拖动）。
                    for (final SlotSegment seg in layout.segments)
                      ..._edgeHandlesOf(seg, layout, gridWidth, t),
                    // 上下边界把手（B27 · R1）同样挂在网格级，并且排在左右把手
                    // **之后**：`Stack` 逆序命中的第一层因此是上下把手 —— 段左
                    // 上 / 右上角（左右把手那条 12px 带的高处两端）抓到的才是
                    // 「改起止」，而不是被横向把手接走（实测：矩形纹丝不动，
                    // 正是用户报的 D2）。中间那条 4px 仍留给整条 `Draggable`。
                    for (final SlotSegment seg in layout.segments)
                      ..._verticalHandlesOf(seg, layout, gridWidth, t),
                    if (_entries.isEmpty)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 12,
                        child: Text(
                          AppLocalizations.of(context).timelineEmptyGridHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: AppFonts.fs12, color: t.faint),
                        ),
                      ),
                  ],
                ),
              );
            },
      ),
    );
  }

  /// 分段底衬：`0–6` 用 `card` 打底，`06–12 / 12–18 / 18–24` 用 [_kSegmentTints]。
  ///
  /// 只画与 [win] 可见区间相交的部分，高度直接问布局要像素（[SlotLayout.yOfMinute]），
  /// 因此默认窗口 `06–24` 得到 `360 / 360 / 360`（与参数化之前的三等分
  /// 逐像素一致），窗口收窄到 `09–18` 则得到 `180 / 360`，比例天然正确。
  List<Widget> _sectionTintChildren(SlotLayout layout, ThemeTokens t) {
    final List<Widget> children = <Widget>[];
    final List<Color> tints = _segmentTintsOf(t);
    final DayWindow win = layout.window;
    for (int i = -1; i < tints.length; i++) {
      final int segStartHour = i < 0 ? 0 : _kSegmentStartHours[i];
      final int segEndHour = i + 1 < _kSegmentStartHours.length
          ? _kSegmentStartHours[i + 1]
          : 24;
      final int from = segStartHour * 60 > win.startMinute
          ? segStartHour * 60
          : win.startMinute;
      final int to = segEndHour * 60 < win.endMinute
          ? segEndHour * 60
          : win.endMinute;
      if (to <= from) {
        continue;
      }
      // 显式高度而不是 `Expanded(flex: 分钟数)`：并发会把某一行撑高，
      // 「按分钟数等分」只在所有行同高时才与色带边界重合。这里直接问布局要
      // 两端像素，色带因此永远与格线对齐。
      final double top = layout.yOfMinute(from);
      final double bottom = layout.yOfMinute(to);
      children.add(
        SizedBox(
          width: double.infinity,
          height: bottom - top < 0 ? 0 : bottom - top,
          child: ColoredBox(color: i < 0 ? t.card : tints[i]),
        ),
      );
    }
    return children;
  }

  /// 一条**段**的落位：横向由「起点分钟 → 列」决定，纵向由「车道 → 行内偏移」决定。
  ///
  /// 为什么按段画而不是按条目画：一条 09:50–10:20 的条目跨两行，两行的实际
  /// 高度可能不同（并发只撑高了其中一行），单一矩形表达不了；切成两段后每段
  /// 各自落在自己的行里，行高怎么变都不会错位。
  ///
  /// 只有 head 段挂正文与行级焦点（见 [SlotSegment.isHead]）。续段画成同色
  /// 空壳、只负责「跨行不断线」：同一条目挂两个 `Focus` 会抢同一个 `FocusNode`
  /// （`_nodeFor(id)` 按 id 缓存），Tab 序里就会出现焦点跳两次的怪象。
  Widget _segmentTile(
    SlotSegment seg,
    SlotLayout layout,
    double gridWidth,
    ThemeTokens t,
  ) {
    final GridEntry entry = seg.entry;
    // 悬停 / 选中都以**条目 id** 为键：同一条任务被切成多段时，任意一段的
    // 悬停或选中都要让整条（含续段）一起变色（B23 · D6-1 / D6-2）。
    final bool hovered = _hoveredPlanItemId == entry.id;
    final bool selected = _selectedPlanItemId == entry.id;
    // 矩形（含拖动预览）统一问 [_segmentRectFor]：左右把手要按同一份矩形
    // 落位，各算一份的话拖动时把手不会跟着走（条目按预览重绘、把手按静态
    // 矩形定位 ⇒ 正在抓的那条竖线从指针下滑走）。
    final Rect rect = _segmentRectFor(seg, layout, gridWidth);
    // head 段沿用并发之前的 key（`day-grid-entry-<id>`），续段另起后缀：
    // 既有断言按 id 取到的是「条目第一段」的矩形，语义没变。
    final String key = seg.isHead
        ? 'day-grid-entry-${entry.id}'
        : 'day-grid-entry-${entry.id}-seg-${seg.row}';
    final Widget shell = _chipShell(
      entry,
      t,
      keyValue: key,
      live: seg.isHead,
      showBody: seg.isHead,
      hovered: hovered,
      selected: selected,
      seg: seg,
      layout: layout,
      gridWidth: gridWidth,
    );
    // 跨行续接的弯折箭头（需求 e）画在**外壳之外**的 `Stack` 里，而不是塞进
    // `_chipShell` 的内容行：外壳里还有 `ClipRRect` + `ClipRect` +
    // `OverflowBox(minWidth: 260)`，塞进去会被裁掉，`Positioned` 也会相对
    // 那 260px 的溢出内容而不是相对条目本身。这里 `Positioned.fill` 给外壳
    // 的紧约束与原实现逐像素相同，箭头因此稳定落在条目的左上 / 右下角。
    final Widget tile = Stack(
      children: <Widget>[
        Positioned.fill(child: shell),
        if (seg.continuesAbove)
          Positioned(
            left: 2,
            top: 0,
            width: 12,
            height: 20,
            child: CustomPaint(
              key: ValueKey<String>(
                'day-grid-continue-up-${entry.id}-${seg.row}',
              ),
              painter: _ContinueArrowPainter(up: true, color: t.ink),
            ),
          ),
        if (seg.continuesBelow)
          Positioned(
            right: 2,
            bottom: 0,
            width: 12,
            height: 20,
            child: CustomPaint(
              key: ValueKey<String>(
                'day-grid-continue-down-${entry.id}-${seg.row}',
              ),
              painter: _ContinueArrowPainter(up: false, color: t.ink),
            ),
          ),
      ],
    );
    return Positioned(
      top: rect.top,
      left: rect.left,
      width: rect.width < 0 ? 0 : rect.width,
      height: rect.height < 0 ? 0 : rect.height,
      child: seg.isHead
          ? _withHover(
              entry,
              Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Draggable<String>(
                      data: 'plan:${entry.id}',
                      // B43 · C5 方式二：拖出图表区边界松手 ⇒ 即时软删。
                      // `wasAccepted == true` 说明落点被格子区的 `DragTarget`
                      // 接走（= 改时刻，`_onDrop` 已处理），这里必须让位，
                      // 否则一次拖动会既排期又删除。
                      onDragEnd: (DraggableDetails details) {
                        if (details.wasAccepted) {
                          return;
                        }
                        if (!_isOutsideGrid(details.offset)) {
                          return;
                        }
                        _deleteByDragOut(entry);
                      },
                      feedback: Material(
                        color: Colors.transparent,
                        // 高度必须自带：反馈块挂在 Overlay 的 `Positioned` 上，
                        // 纵向是**无界**约束，而 `_chipShell` 内层的 `OverflowBox`
                        // 写的是 `maxHeight: double.infinity` —— 无界父约束下会算出
                        // 无限尺寸，debug 直接命中 `performResize` 断言（拖动必崩）。
                        // 取段矩形的高度，反馈块与放下的块也就同高（C4）。
                        child: SizedBox(
                          width: 180,
                          height: rect.height,
                          child: _chipShell(
                            entry,
                            t,
                            keyValue: key,
                            live: false,
                            showBody: true,
                          ),
                        ),
                      ),
                      child: GestureDetector(
                        onDoubleTap: () => _editRange(entry),
                        child: tile,
                      ),
                    ),
                  ),
                  // 选中态高亮环（B23 · D6-2）：独立一层 `IgnorePointer` +
                  // `DecoratedBox` 叠在外壳之上，**不改** `_chipShell` 那条
                  // `BoxDecoration` —— 既有「左边框 2px / 上右下 hair」的逐值
                  // 断言因此逐字不变。环只挂首段：整条只有一个环。
                  if (selected)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          key: ValueKey<String>(
                            'day-grid-selected-ring-${entry.id}',
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              AppTokens.radius,
                            ),
                            border: Border.all(color: t.ink, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                  // 上下两个拖拽把手（B23 · D6-3 / B26 · D2）B27 起**不在这里**
                  // 了：段内这个 `Stack` 整体排在网格级左右把手**之下**，而左右
                  // 把手是 12px 宽、从段顶贯到段底 —— 用户从段左上角（或右上角）
                  // 起手拖起止时间，抓到的是横向把手，纵向拖拽当场被丢弃，矩形
                  // 纹丝不动。两个把手现在由 [_verticalHandlesOf] 在网格级
                  // `Stack` 里、排在左右把手之后再挂，并直接取 [_segmentRectFor]
                  // 的**预览**矩形，因此拖动时跟着指针走。
                  //
                  // 挂载条件（B26 · C8/C10）随之搬进 [_verticalHandlesOf]：悬停 /
                  // 选中 / 正在拖这条边界三者之一。拖动中恒挂这一条不能松 ——
                  // `onVerticalDragEnd` 的写入全靠承载拖拽的那个 `GestureDetector`
                  // 还在树里，B25 踩过「把手移出树 ⇒ 写入丢失」。
                ],
              ),
            )
          // Task 53 · 诉求 2：续段**不画文字**，但它仍是同一条任务的一部分 ——
          // 悬停要能看任务信息、左键要能进详情窗。这里只补交互、不补内容：
          // `_chipShell` 的续段分支仍是空壳（`showBody: false`），所以
          // 「续段里一个 `Text` 都没有」的判据不受影响。
          //
          // 为什么复用 [_hoverCardAround] 而不是再写一份 `SlotHoverCard`：
          // 浮窗的锚点取 `SlotHoverCard` 内部 `MouseRegion` 自己的矩形，
          // 包住续段外壳即锚在续段上（而不是锚在首段那一行）。
          //
          // 为什么不加 `Draggable` / `onDoubleTap`：拖动与「改起止时间」都
          // 是**整条任务**的操作，入口留在首段即可；两个分支的命中区互不
          // 重叠，不会和首段的 `GestureDetector` 抢同一次点击。
          : _withHover(
              entry,
              _hoverCardAround(
                entry,
                InkWell(
                  onTap: () => _onTapEntry(entry),
                  canRequestFocus: false,
                  child: tile,
                ),
              ),
            ),
    );
  }

  /// 条目外壳：四态底色 + 左缘 2px 竖条 + 圆角 + 细边。
  ///
  /// 内容用 `OverflowBox` 拿到自然高度、再由 `ClipRect` 裁掉：15 分钟格只有
  /// 20px 可用，而复选框自己就 22px —— 直接塞进有界约束会触发
  /// 「RenderFlex overflowed」，把「看不全」变成一条测试错误。
  ///
  /// 竖条为什么用**边框**画而不是 `Row` 里的一个 `Container`：边框天然贴在
  /// 外壳最左缘（含圆角），不受 `padding` 影响，也不会被内层 `ClipRect` 裁掉。
  /// 代价是 `BoxBorder` 不允许「非均匀颜色 + `borderRadius`」同时出现
  /// （`box_border.dart` 里有明确断言），所以圆角改由外层 `ClipRRect` 提供 ——
  /// 视觉半径仍是 `AppTokens.radius`，断言也不会触发。
  Widget _chipShell(
    GridEntry entry,
    ThemeTokens t, {
    required String keyValue,
    required bool live,
    bool showBody = true,
    // B23 · D6-1 / D6-2：悬停与选中只影响**底色叠加**，不影响外壳结构与边框。
    bool hovered = false,
    bool selected = false,
    SlotSegment? seg,
    SlotLayout? layout,
    double gridWidth = 0,
  }) {
    final Widget body = showBody
        ? _chipBody(
            entry,
            t,
            seg: seg,
            layout: layout,
            gridWidth: gridWidth,
            hover: live,
          )
        : const SizedBox();
    final Color kindInk = foregroundOfSlotKind(entry.kind, t);
    // Task 51 · 诉求 4：跨小时的「接续段」不再每段都顶 2px 深色左边框 ——
    // 那会让同一任务在跨行处看起来像「两个任务各自起头」。现在只有**首段**
    // （不是从上一行接下来的）保留左边框，任务真正的末端（接下、但不再往下）
    // 把 2px 深色画在**右缘**，读者顺着行读到的是一条连续的带子 + 一个收尾。
    final bool continuesAbove = seg?.continuesAbove ?? false;
    final bool continuesBelow = seg?.continuesBelow ?? false;
    final bool tail = continuesAbove && !continuesBelow;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Container(
        key: ValueKey<String>(keyValue),
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.xs),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: fillOfSlot(
            entry,
            t,
            hovered: hovered,
            selected: selected,
          ),
          border: Border(
            left: continuesAbove
                ? BorderSide(color: t.hair)
                : BorderSide(color: kindInk, width: 2),
            top: BorderSide(color: t.hair),
            right: tail
                ? BorderSide(color: kindInk, width: 2)
                : BorderSide(color: t.hair),
            bottom: BorderSide(color: t.hair),
          ),
        ),
        child: ClipRect(
          // 宽度保底：窄条目（15 分钟只占一列，内宽可能一百五十来像素）装不下
          // 「勾选框 + 四维标记 + 标题」这串不可压缩的固定子项，`Row` 会溢出。
          // 这里给内容一个**固定**宽度（`min == max`，只增不减），右端交给外层
          // `ClipRect` 裁掉：文本节点仍在树里、内容一个不少，只是被切断 ——
          // 比隐藏内容或缩字号更守既有 token 纪律。宽条目（内宽已 ≥ 该值）
          // 走的是 `maxWidth` 原值，逐像素不变。
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final double width = box.maxWidth < kChipContentMinWidth
                  ? kChipContentMinWidth
                  : box.maxWidth;
              return OverflowBox(
                maxHeight: double.infinity,
                minWidth: width,
                maxWidth: width,
                alignment: Alignment.centerLeft,
                child: live ? _liveBody(entry, body) : body,
              );
            },
          ),
        ),
      ),
    );
  }

  /// 可交互外壳：`Space` 切勾选、`Enter` 开详情、点整条开详情。
  ///
  /// 语义直接沿用被删掉的「今日计划」行（`_PlanItemTile`）：行级焦点 +
  /// `requirePrimaryFocus` 的焦点环，焦点落到复选框上时行环**不**跟着亮。
  ///
  /// Task 45 · W2：`Enter` / 左键的目标从「成果 / 进展」回填层改成**任务详情
  /// 窗**。意图类名仍是 [OpenSlotResultIntent]（`slot_fill.dart` 不归本波次
  /// 改），但它的**消费端**已经换成本窗 —— 回填能力没有被删，只是搬进了详情
  /// 窗（回填内容框 + 「成果 / 进展模板」按钮）。
  Widget _liveBody(GridEntry entry, Widget body) {
    final FocusNode node = _nodeFor(entry.id);
    return Actions(
      actions: <Type, Action<Intent>>{
        ToggleSlotStatusIntent: CallbackAction<ToggleSlotStatusIntent>(
          onInvoke: (_) {
            _toggleStatus(entry);
            return null;
          },
        ),
        OpenSlotResultIntent: CallbackAction<OpenSlotResultIntent>(
          onInvoke: (_) {
            _openDetail(entry);
            return null;
          },
        ),
      },
      child: Focus(
        key: ValueKey<String>('plan-row-focus-${entry.id}'),
        focusNode: node,
        // 行级焦点对**所有**日子开放：焦点本身不是「做完了」的记录，
        // 而 `Enter` 是详情窗的键盘入口（未来日也要能编辑 / 删除）。
        // 「未来日不可勾选」由 `LedgerCheckbox` 的 `onChanged: null` 与
        // [_toggleStatus] 的双重守卫保证。
        canRequestFocus: true,
        // Task 46 · D-46-c：焦点落到行上＝「键盘在条目上」，这也是一种选中
        // （[_deleteSelected] 文档里写明的第二条建立路径，此前并未接线）。
        // 指针单击已由 [_onTapEntry] 选中；补上这条后，Tab / 键盘移到行上时
        // 选中环同样点亮，`Delete` 永远有明确目标，不会「看着没选中却删掉」。
        onFocusChange: (bool hasFocus) {
          if (!hasFocus || _selectedPlanItemId == entry.id) {
            return;
          }
          setState(() => _selectedPlanItemId = entry.id);
        },
        onKeyEvent: (FocusNode target, KeyEvent event) =>
            _onKey(target, event, entry),
        child: FocusRing(
          focusNode: node,
          requirePrimaryFocus: true,
          ringKey: const ValueKey<String>('focus-ring-border-plan-row'),
          child: InkWell(
            onTap: () => _onTapEntry(entry),
            canRequestFocus: false,
            child: body,
          ),
        ),
      ),
    );
  }

  /// 一行内容：复选框 · 四维标记 · 标题 · 四态字形。
  ///
  /// 全部单行、全部可省略，唯一会撑宽的是标题（带省略号）。
  ///
  /// Task 50 · W2 又从这里搬走两样东西（用户当轮需求 h）：**起始时刻**与
  /// **「进展：」串**。它们没有消失，只是改挂到悬停浮窗
  /// （`slot_hover_card.dart`）里 —— 单行芯片只留标题，横向空间才够让同一
  /// 小时里的并发条目并排，也才够给内嵌小盒留出标题避让位。
  ///
  /// Task 45 · W2 已从这里移除三样东西（用户当轮需求 2 前半）：**状态词**
  /// （`stateLabelOfSlotKind` 的「打卡 / 回填 / 完成 / 计划」）、**「未分级」
  /// 文本**、**「删除」入口**。状态表达只留背景色 + 四态字形 + 左缘竖条；
  /// 「未分级」靠「不画标记、不留占位」表达（空白本身是信息）；删除移进
  /// 详情窗（`plan_item_detail_dialog.dart`）。
  ///
  /// [hover] 只对 head 段为真：`Draggable.feedback` 的子树不保证有
  /// `Overlay` 祖先，且拖动幽灵不需要悬停卡。
  Widget _chipBody(
    GridEntry entry,
    ThemeTokens t, {
    SlotSegment? seg,
    SlotLayout? layout,
    double gridWidth = 0,
    bool hover = false,
  }) {
    final PlanItemData? row = _rowOf(entry.id);
    final bool done = row?.status == PlanStatus.done.code;
    // B43 · C3：来源为待办的计划行，勾选框管的是「这件事本身做完了没有」
    // （`todo` 表，经 `TodoRepository.markDone/markUndone`），**不是**这一行的
    // `plan_item.status` —— 两份独立事实，互相不代签（仓储注释已钉）。
    final ({String id, bool done})? sourceTodo = _sourceTodoOf(row);
    final bool checked = sourceTodo?.done ?? done;
    // 行里存的是码值字符串，渲染层自己解析；无法识别（未来 schema）就当作
    // 未分级 —— 不画标记，也不抛异常。
    final Quadrant? quadrant = Quadrant.fromCode(row?.quadrant);
    // 需求 g：被更高层的条目包含时，本条的标题必须让出「内嵌小盒左缘」之前
    // 的空间 —— 上限由布局层逐像素算出（宿主标题右缘 / 小盒左缘），这里只
    // 负责把宽度钉死。`null` = 没有宿主，按原样 `Flexible` 铺满。
    final double? titleLimit = seg == null || layout == null || gridWidth <= 0
        ? null
        : layout.titleLimitOf(seg, gridWidth);
    // 标题左侧的固定开销：左缘竖条 2 + 外壳内边距 4 + 勾选框 22 + 与四维标记
    // 的间隔 5 + 四维标记 14（含其后的 4）+ 跨行向上箭头占位 12 + 右侧留白 6。
    final double chrome =
        2 +
        4 +
        22 +
        5 +
        (quadrant != null ? 14 : 0) +
        ((seg?.continuesAbove ?? false) ? 12 : 0) +
        6;
    final Widget titleText = Transform.translate(
      // B25 · F2 / D8：只挪墨迹、不挪盒 —— 为什么必须这样见
      // [kChipLabelOpticalOffsetY] 的注释（改布局会顶破 B24 的盒中心契约）。
      offset: const Offset(0, kChipLabelOpticalOffsetY),
      child: Text(
        entry.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppFonts.fs11,
          color: t.ink2,
          // Task 53 · 诉求 3：完成态**不再**画删除线（用户原话「不要显示删除
          // 线」）。「已完成」已由前置勾选框（第一重）与四态底色（第二重）表达，
          // 删除线是同一件事的第三遍重复，代价却是标题本身变得难读。
        ),
      ),
    );
    final double? titleWidth = titleLimit == null ? null : titleLimit - chrome;
    final Widget title;
    if (titleWidth == null) {
      title = Flexible(child: titleText);
    } else if (titleWidth <= 8) {
      // 宿主标题已经吃掉这一行：连一个字都放不下时宁可不画，也不画一串
      // 省略号去和宿主的文字叠在一起。
      title = const SizedBox.shrink();
    } else {
      title = SizedBox(width: titleWidth, child: titleText);
    }
    // Task 46 / D-46-d：尾部字形**整体移除** —— 回填态的 `▶`（Task 54）与
    // 习惯态的 `●`（B46 用户第 2 条原话「请去除日志页面，填入的习惯条中，
    // 习惯名称后面的黑色圆盘，保持简洁」）都不再画。行内状态由
    // 前置勾选框 + 行底色表达。字形映射 [glyphOfSlotKind] 本身不动：它保留在
    // `slot_state` 里只为兼容既有测试 `timeline_slot_state_test.dart`，
    // 本批渲染层已不再调用它。
    final Widget content = Row(
      children: <Widget>[
        // 账页行序（方向 A）：勾选框 → 四维标记 → 标题 → 四态字形。
        // 勾选框提到最左是「账页行」与「横排芯片」的差别所在：勾是行的第一列，
        // 不是标题的尾巴。行落位仍由 15 分钟格引擎决定。
        //
        // 跨行箭头（需求 e）画在外壳之上的 `Stack` 里；这两个占位块只把文字
        // 让开那 12px，避免标题压到箭头上。
        if (seg?.continuesAbove ?? false) const SizedBox(width: 12),
        LedgerCheckbox(
          value: checked,
          // B44 · 意见 3：网格内一律用单圆圈形态（未勾 = 空心圆，已勾 = 实心
          // 圆 + `✓`），不再画「方框套圆圈」。方形形态仍是控件默认值，
          // 其它调用点（详情窗、待办页）渲染逐字不变。
          shape: LedgerCheckboxShape.circle,
          semanticLabel: entry.title,
          // B43 · 修正：待办来源行**同样**受「未来日不可勾选」约束。
          // 交互裁定 §H-1「未来日只可预排」不区分来源 —— 勾掉待办写的是
          // `todo.status = done`，那同样是「已完成」这一事实，放到未来日就等于
          // 给还没发生的事提前盖章。来源不同只决定**写哪张表**，不决定
          // 「未来日能不能写」。（首版在这里给待办来源行无条件挂回调，门禁
          // `task46_future_edit_guard_test` / `timeline_plan_detail_test` 判 FAIL。）
          onChanged: _future
              ? null
              : (sourceTodo != null
                  ? (_) => _toggleSourceTodo(sourceTodo.id, sourceTodo.done)
                  : (_) => _toggleStatus(entry)),
        ),
        const SizedBox(width: 5),
        if (quadrant != null) ...<Widget>[
          // 悬停/点击标记 ⇒ 气泡说明两维取值，气泡内改选即落库
          // （字形随 `planItemsProvider` 的流自动回写）。
          PriorityHoverBubble(
            quadrant: quadrant,
            title: entry.title,
            onChanged: (Quadrant? next) => _setQuadrant(entry, next),
          ),
          const SizedBox(width: 4),
        ],
        // 标题：宽度未知（无宿主）时自己 `Flexible` 吃满剩余空间；有宿主时
        // 宽度已被 [titleWidth] 钉死，不再参与弹性分配。
        title,
        // 尾部字形已按 Task 46 / D-46-d 整体删除（含习惯态 `●`）。
        // 向下跨行的箭头占在右下角（需求 e），末尾同样让开 12px。
        if (seg?.continuesBelow ?? false) const SizedBox(width: 12),
      ],
    );
    if (!hover) {
      return content;
    }
    // 需求 h：起始时刻 / 标题 / 详情 / 进展 / 状态 / 级别都搬进悬停浮窗。
    return _hoverCardAround(entry, content);
  }

  /// 给一段条目外壳套上悬停浮窗。
  ///
  /// 抽出来是因为它有**两个**调用点：首段的正文（[_chipBody] 的 `hover`
  /// 分支）与跨行续段（[_segmentTile] 的非 head 分支）。两处的浮窗内容必须
  /// 逐字段相同 —— 用户看到的「同一条任务」，不该因为悬停在第二行就少几个
  /// 字段。
  ///
  /// 浮窗必须走 `OverlayPortal`（`SlotHoverCard` 内部）：格子区外层是
  /// `Clip.antiAlias`，普通 `Overlay` 子树会被裁在这一格里。
  Widget _hoverCardAround(GridEntry entry, Widget child) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final PlanItemData? row = _rowOf(entry.id);
    final Quadrant? quadrant = Quadrant.fromCode(row?.quadrant);
    return SlotHoverCard(
      title: entry.title,
      startMinute: entry.startMinute,
      endMinute: entry.endMinute,
      detail: _minimal ? '' : (row?.detail ?? ''),
      note: row?.resultNote ?? '',
      stateLabel: stateLabelOfSlotKind(entry.kind, localizations: l10n),
      levelLabel: _levelLabelOf(quadrant, l10n),
      progressLabel: _learningProgressLabel(entry, l10n),
      showNote: !_minimal,
      child: child,
    );
  }

  /// 学习行浮窗的进度串（B45 · D-45-b）：`第x节 / 共y节 · 已完成z节`。
  ///
  /// 任一环节取不到就返回 null —— 卡片回落成「课程名 + 原有各行」，
  /// 而不是显示一行半成品或 0 值。
  ///
  /// 取数路径刻意**全走已解析缓存**（`asData?.value`），不碰
  /// `StreamProvider.future`：后者在 widget 测试里会挂死。
  String? _learningProgressLabel(GridEntry entry, AppLocalizations l10n) {
    if (entry.origin != GridOrigin.learning) {
      return null;
    }
    final String? originRef = _rowOf(entry.id)?.originRef;
    if (originRef == null) {
      return null;
    }
    // 形如 `learning:<materialId>:<sectionId>`；sectionId 自身可能含冒号，
    // 所以只切前两段，余下整段还原。
    final List<String> parts = originRef.split(':');
    if (parts.length < 3) {
      return null;
    }
    final String materialId = parts[1];
    final String sectionId = parts.sublist(2).join(':');
    final plans = ref
        .watch(learningActivePlansProvider)
        .asData
        ?.value;
    if (plans == null) {
      return null;
    }
    String? planId;
    for (final plan in plans) {
      if (plan.materialId == materialId) {
        planId = plan.id;
        break;
      }
    }
    if (planId == null) {
      return null;
    }
    final progress = ref
        .watch(
          learningSectionProgressProvider((
            planId: planId,
            materialId: materialId,
          )),
        )
        .asData
        ?.value;
    if (progress == null || progress.isEmpty) {
      return null;
    }
    int done = 0;
    int? current;
    for (final section in progress) {
      if (section.done) {
        done++;
      }
      if (section.sectionId == sectionId) {
        current = section.sortOrder;
      }
    }
    if (current == null) {
      return null;
    }
    return l10n.timelineHoverLearningProgress(current, progress.length, done);
  }

  /// 悬停浮窗「级别」行的文案。
  ///
  /// 为什么不再用 `QuadrantStyle.of(quadrant).label`：那是 `core_data` 里的
  /// 硬编码中文 —— 英文界面下这一行会漏出中文（R63-15）。
  ///
  /// 为什么用 `switch` 穷举而不是 `??` 兜底：兜底会把「将来新增象限」静静
  /// 变成某条固定文案，编译期发现不了；穷举后新增枚举值会直接编译报错。
  /// 四个分支的中文与域层 `QuadrantStyle.label` **逐字相同**（见
  /// `l10n\parts\domain.dart` 的 `quadrantQ1Label` … `quadrantQ4Label`），
  /// 所以中文态显示一个字都没变。
  String _levelLabelOf(Quadrant? quadrant, AppLocalizations t) =>
      switch (quadrant) {
        null => t.priorityUnsetLabel,
        Quadrant.q1 => t.quadrantQ1Label,
        Quadrant.q2 => t.quadrantQ2Label,
        Quadrant.q3 => t.quadrantQ3Label,
        Quadrant.q4 => t.quadrantQ4Label,
      };

  /// 写操作统一入口：失败只提示、不吞掉。
  Future<void> _write(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).timelineWriteFailed('$error'),
          ),
        ),
      );
    }
  }

  Future<void> _toggleStatus(GridEntry entry) async {
    if (_future) {
      return;
    }
    final PlanItemData? row = _rowOf(entry.id);
    if (row == null) {
      return;
    }
    final bool done = row.status == PlanStatus.done.code;
    await _write(
      () => ref
          .read(repositoriesProvider)
          .planItem
          .setStatus(row.id, done ? PlanStatus.pending : PlanStatus.done),
    );
  }

  /// 计划条目对应的「来源待办」：`null` = 不是待办来源（或池子里已找不到）。
  ///
  /// 只认 `source_type == todo` **且** `source_todo_id` 非空 —— 两者缺一都不能
  /// 把勾选写回待办池（`PlanItemData` 的同名校验也是这条口径）。
  ///
  /// 为什么用 record 而不是直接返回实体：本文件同时导入 `core_db` 与
  /// `core_domain`，勾选只需要「id + 完成位」两样，不引入类型名最省事。
  ({String id, bool done})? _sourceTodoOf(PlanItemData? row) {
    if (row == null || row.sourceType != PlanSourceType.todo.code) {
      return null;
    }
    final String? todoId = row.sourceTodoId;
    if (todoId == null || todoId.isEmpty) {
      return null;
    }
    final pool = ref.watch(todoPoolWithDoneProvider).value;
    if (pool == null) {
      return null;
    }
    for (final todo in pool) {
      if (todo.id == todoId) {
        return (id: todo.id, done: todo.status == TodoStatus.done);
      }
    }
    return null;
  }

  /// 勾选 / 取消勾选「来源待办」（B43 · C3）。
  ///
  /// 走 `TodoRepository.markDone` / `markUndone`：**只写 `todo` 表**，不碰
  /// `plan_item` —— 这是既有语义（见仓储注释），本波次不改。
  /// 写完后统一失效三个 provider，右栏「已完成」分组与待办池页随之同步。
  Future<void> _toggleSourceTodo(String todoId, bool done) async {
    final todoRepo = ref.read(repositoriesProvider).todo;
    await _write(
      () => done ? todoRepo.markUndone(todoId) : todoRepo.markDone(todoId),
    );
    if (!mounted) {
      return;
    }
    ref.invalidate(todoPoolProvider);
    ref.invalidate(todoPoolWithDoneProvider);
    ref.invalidate(slottedTodosProvider);
  }

  /// 改条目的四象限（`null` = 取消分级）。
  ///
  /// 与 [_toggleStatus] 的差别：**不拦未来日**（[_openDetail] 起同样不拦）。
  /// 状态是「做没做完」的事实，
  /// 未来日不该有；分级是排期前的判断，预排时就该能定下来 —— 在未来日改分级
  /// 不构成伪造记录。
  Future<void> _setQuadrant(GridEntry entry, Quadrant? quadrant) async {
    final PlanItemData? row = _rowOf(entry.id);
    if (row == null) {
      return;
    }
    await _write(
      () =>
          ref.read(repositoriesProvider).planItem.setQuadrant(row.id, quadrant),
    );
  }

  /// 打开任务详情窗（左键 / `Enter`）。
  ///
  /// 一次提交里最多同时改五列（`title` / `detail` / `quadrant` /
  /// `result_note` / `planned_start` + `planned_end`），但只写**确实变了**的
  /// 那些 —— 没改的字段不落库，避免凭空多出 oplog 条目。删除走独立分支：
  /// 详情窗里已经二次确认过（`showConfirmDialog`），这里只负责软删。
  ///
  /// **未来日只拦回填**（Task 46 · W2）：标题 / 内容 / 级别 / 持续时间 /
  /// 删除都是「排期本身的编辑」，预排时就该能改；回填（`result_note`）是
  /// 「做完了」的产物，未来日一律不落 —— 详情窗里输入框已禁用，这里再拦
  /// 一道，窗被别处放开也不会写脏。完成状态仍只由 [_toggleStatus] 管，
  /// 详情窗里没有「标记完成」按钮。
  Future<void> _openDetail(GridEntry entry) async {
    final PlanItemData? row = _rowOf(entry.id);
    if (row == null) {
      return;
    }
    // 既有提醒回填进详情窗的勾选（B93-W2）：没有记录就传 null，由窗口用默认值。
    // `Reminder` 在 core_db 与 core_domain 各有一个同名符号 ⇒ 用推断避开。
    final existing = await ref
        .read(repositoriesProvider)
        .reminder
        .listForTarget(ReminderTargetType.planItem, row.id);
    if (!mounted) {
      return;
    }
    final ReminderSelection? initialReminder = existing.isEmpty
        ? null
        : ReminderSelection(
            notifyPc: existing.first.notifyPc,
            notifyMobile: existing.first.notifyMobile,
          );
    final PlanItemDetailResult? result = await showPlanItemDetailDialog(
      context,
      item: row,
      todayIso: _todayIso,
      defaultStart: entry.startMinute,
      defaultEnd: entry.startMinute + entry.durationMinutes,
      initialReminder: initialReminder,
    );
    // 弹窗期间条目可能已被别处重建/卸载，而 `_write` 要用 `ref` 与 `context`。
    if (!mounted || result == null) {
      return;
    }
    await _write(() async {
      if (result.delete) {
        // 连带撤销回填行的来源记录（打卡 / 学习进度）：网格里这一行是
        // 打卡或学习回填出来的，删掉它就得把那次打卡、那次学习一起撤回，
        // 否则库里留着的记录和用户看到的网格会长期对不上（B48）。
        await _storeOf.deletePlanItem(row.id);
        return;
      }
      // 标题 / 象限 / 回填 / 时刻 / 提醒的落库口径收在共用函数里（B93 契约 §3
      // B5）：「未来日不落回填」与「清空时刻不写 planned_start」这些规则只允许
      // 有一份实现。失败不静默：抛出去让 `_write` 的错误通道给 SnackBar。
      final bool saved = await savePlanItemDetails(
        ref: ref,
        item: row,
        result: result,
        todayIso: _todayIso,
      );
      if (!saved) {
        throw const PlanItemDetailSaveException();
      }
    });
  }

  /// 单击条目（B23 · D6-2 / 契约 §9.3）。
  ///
  /// 未选中 ⇒ 只选中；**已选中再次单击 ⇒ 开详情**。契约 §9.3 明确不实现
  /// 「再次单击取消选中」：取消只有两条路 —— 点空白，或改选另一块。
  void _onTapEntry(GridEntry entry) {
    if (_selectedPlanItemId == entry.id) {
      _openDetail(entry);
      return;
    }
    setState(() => _selectedPlanItemId = entry.id);
    // Task 46 / D-46-c：选中后把焦点交到这一行的焦点节点上，键盘 `Delete`
    // 才能落到条目的 [_onKey] 分支（`primaryFocus != node` 的守卫不再被
    // 复选框等子控件占住）。节点尚未挂到树上时（芯片/落位未渲染）不夺焦。
    final FocusNode node = _nodeFor(entry.id);
    if (node.context != null) {
      node.requestFocus();
    }
  }

  /// Task 46 / D-46-c：`Delete` / `Backspace` 删掉**当前选中**的条目。
  ///
  /// 选中只有两条路建立（点条目、键盘在条目上），点空白即清空；因此这里
  /// 没有选中就什么都不做，不会误删。唯一写入通道仍是 [_confirmDelete]
  /// （二次确认 → `softDeleteWithSource`），与条目级 `Delete` 分支等价。
  void _deleteSelected() {
    final String? id = _selectedPlanItemId;
    if (id == null) {
      return;
    }
    for (final GridEntry entry in _entries) {
      if (entry.id == id) {
        _confirmDelete(entry);
        return;
      }
    }
  }

  /// 点空白处清空选中（B23 · D6-2）。
  void _clearSelection() {
    if (_selectedPlanItemId == null) {
      return;
    }
    setState(() => _selectedPlanItemId = null);
  }

  /// B43 · C5 方式一：键盘删除的二次确认，确认后软删（不物理删 · R4）。
  ///
  /// 复用 `confirm_dialog.dart` 的 `showConfirmDialog`（按钮 key
  /// `confirm-dialog-confirm` / `confirm-dialog-cancel`）；标题与正文复用**既有**
  /// getter，不新造同义文案。
  ///
  /// 取消按钮取 `common.cancel`：派工书写的是 `commonCancel`，但本仓库真实
  /// getter 是 `cancel`（`l10n/parts/common.dart:12`），按源码事实取用。
  Future<void> _confirmDelete(GridEntry entry) async {
    if (_busy || !mounted) {
      return;
    }
    final PlanItemData? row = _rowOf(entry.id);
    if (row == null) {
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool ok = await showConfirmDialog(
      context,
      title: l10n.timelineDeletePlanItemTitle,
      message: l10n.timelineDeletePlanItemMessage(row.title),
      confirmLabel: l10n.commonDelete,
      cancelLabel: l10n.cancel,
    );
    if (!mounted || !ok) {
      return;
    }
    // Delete / Backspace 与右键菜单删除都落到这里：连带撤销来源记录，理由
    // 同上（B48）；提醒一并落墓碑（B79，在 deletePlanItem 里）。
    await _write(() => _storeOf.deletePlanItem(row.id));
    if (!mounted) {
      return;
    }
    if (_selectedPlanItemId == row.id) {
      setState(() => _selectedPlanItemId = null);
    }
  }

  /// B43 · C5 方式二：拖出图表区边界 ⇒ 即时软删 + 右下角 notice。
  ///
  /// 不弹确认：拖出去本身已经是一次有意的、可撤销的动作（软删可恢复）。
  Future<void> _deleteByDragOut(GridEntry entry) async {
    if (_busy || !mounted) {
      return;
    }
    // 拖出即删同样是「用户认为这一行被删了」：来源记录一并撤销（B48），
    // 提醒一并落墓碑（B79）。
    await _write(() => _storeOf.deletePlanItem(entry.id));
    if (!mounted) {
      return;
    }
    if (_selectedPlanItemId == entry.id) {
      setState(() => _selectedPlanItemId = null);
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        key: const ValueKey<String>('day-grid-deleted-notice'),
        content: Text(l10n.planItemDeletedNotice),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 全局坐标是否落在图表区**外**（B43 · C5 的边界判据）。
  ///
  /// 边界取 `_gridKey` 那个 `Stack` 的实际渲染矩形：它与 `_onDrop` 反算落点
  /// 用的是同一个 `RenderBox`，所以「落点判在里面、删除判在外面」这种自相矛盾
  /// 的判定不会发生。拿不到 RenderBox 时一律**不删** —— 宁可漏删，不可误删。
  bool _isOutsideGrid(Offset globalOffset) {
    final RenderBox? box =
        _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) {
      return false;
    }
    return !(box.localToGlobal(Offset.zero) & box.size).contains(globalOffset);
  }

  /// 悬停进出：以条目 id 为键，同一条任务的全部段一起变色（B23 · D6-1）。
  ///
  /// [only] 用于 `onExit`：只有「离开的正是当前悬停的那条」时才清空，
  /// 否则从 A 段移到 B 段会先清后设，整条闪一下。
  void _setHovered(String? id, {String? only}) {
    if (only != null && _hoveredPlanItemId != only) {
      return;
    }
    if (_hoveredPlanItemId == id) {
      return;
    }
    setState(() => _hoveredPlanItemId = id);
  }

  /// 给一段套上悬停监听。
  ///
  /// 抽出来是因为首段与续段都要挂：用户看到的是「同一条任务」，悬停第二行
  /// 也该点亮整条。
  Widget _withHover(GridEntry entry, Widget child) {
    return MouseRegion(
      onEnter: (PointerEnterEvent _) => _setHovered(entry.id),
      onExit: (PointerExitEvent _) => _setHovered(null, only: entry.id),
      child: child,
    );
  }

  /// 拖拽把手：上边界改开始、下边界改结束（B23 · D6-3）。
  ///
  /// 只在**首段**挂载（续段不挂 —— 同一条任务只该有一对边界），但挂载条件
  /// 已从「仅选中态」放开到 [_segmentTile] 里的「悬停 / 选中 / 正在拖这条
  /// 边界」（B26 · C8/C10）。
  ///
  /// 换算全部走 [`SlotLayout.minuteAt`]，**落点按 1 分钟**：原来套
  /// `alignMinuteDown` / `alignMinuteUp` 会把落点吸到 00/15/30/45，用户拖到
  /// 07:07 却写进 07:00 —— 正是 B26 · D1 报的缺陷形态。1 分钟粒度的纯函数
  /// 在 `slot_state.dart`，`slot_range_dialog.dart` 的 15 分钟语义不受影响。
  /// [anchorY] 是段在拖动开始时的**渲染上缘**，由 [_verticalHandlesOf] 现算后
  /// 传进来（B27 · R2）：把手的 `Positioned` 在拖动中会跟着预览矩形走，锚点
  /// 却必须是按下那一帧的静态值，所以在外面算好、只在这里快照一次。
  ///
  /// 这里**不**照抄左右把手的 `MouseRegion.onEnter/onExit`：上下把手的挂载条件
  /// 依赖悬停态，而它们与芯片的 `_withHover` 区域重叠 —— 指针从把手滑进段中间
  /// 时，若 `onExit` 把悬停清掉，两个把手会当场卸载，且芯片的 `MouseRegion`
  /// 已经处于「在里面」状态、不会再发 enter，热区就永久失效了。悬停态由芯片
  /// 自己维持即可（把手区域整体落在段矩形内，指针进入段时一定先触发芯片的
  /// `onEnter`），`cursor` 单独由这一层 `MouseRegion` 负责。
  Widget _resizeHandle(
    GridEntry entry,
    SlotLayout layout, {
    required bool startEdge,
    required double anchorY,
    required ThemeTokens t,
  }) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      label: startEdge
          ? l10n.timelineSlotResizeStartHint
          : l10n.timelineSlotResizeEndHint,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: GestureDetector(
          key: ValueKey<String>(
            'day-grid-handle-${startEdge ? 'start' : 'end'}-${entry.id}',
          ),
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (DragStartDetails _) => _beginResize(
            entry,
            startEdge: startEdge,
            anchorY: anchorY,
          ),
          onVerticalDragUpdate: (DragUpdateDetails details) =>
              _updateResize(entry, layout, details.delta.dy),
          onVerticalDragEnd: (DragEndDetails _) => _endResize(entry),
          onVerticalDragCancel: _cancelResize,
          // 细线仍贴边：上把手贴上缘、下把手贴下缘。热区从 6px 放宽到 7px
          // 是为了好抓，不是把线画到段中间 —— `Center` 会让线在 7px 热区里
          // 取 2.5px，比原来低半像素、观感上离开了边界。
          child: Align(
            alignment: startEdge ? Alignment.topCenter : Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(
                top: startEdge ? 2 : 0,
                bottom: startEdge ? 0 : 2,
              ),
              child: Container(
                width: 28,
                height: 2,
                decoration: BoxDecoration(
                  color: t.ink.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 开始拖边界：只记本地状态，不落库（写入在 [_endResize]）。
  ///
  /// 基准是**段的渲染上缘**（[anchorY]）而不是 `yOfMinute(起止分钟)`：段在行内
  /// 顶对齐，两者在 09:50 这类非整点起点上会差 36.7px，拿后者当基准会让预览在
  /// 按下那一帧整体跳位（B27 · D2，实测跳 34.7px）。
  ///
  /// 之后按「累计位移 + 固定基准」反算分钟 —— 若改用「逐次增量的当前值」，被
  /// 夹取后的预览值会反噬基准，快速拖动时出现「拖过去又弹回来」的粘滞感。
  void _beginResize(
    GridEntry entry, {
    required bool startEdge,
    required double anchorY,
  }) {
    setState(() {
      _resizingId = entry.id;
      _resizingStartEdge = startEdge;
      // 纵向把手走「锚点分钟差」：横向那套「累计 dx ÷ 列宽」必须显式关掉，
      // 否则上一次横向拖动留下的累加量会被这一次当成列位移用。
      _resizeHorizontal = false;
      _resizeStartMinute = entry.startMinute;
      _resizeEndMinute = entry.endMinute;
      _resizeAnchorY = anchorY;
      _resizeBaseMinute = startEdge ? entry.startMinute : entry.endMinute;
      _resizeAccumDy = 0;
      _resizeAccumDx = 0;
    });
  }

  /// 拖动中：只更新预览起止（夹取 `0 ≤ start < end ≤ 1440`）。
  ///
  /// 落点**不吸附**（B26 · C1/C2）：`minuteAt` 出来是哪一分钟就预览哪一分钟，
  /// 预览与落库因此同源（C4）。夹取走 [`clampToDay`] 而不是窗口口径 ——
  /// `DayWindow.clampMinute` 会把往上拖的落点静默压回 `startMinute`，
  /// 用户看到的是「拖不动」（C9）。
  void _updateResize(GridEntry entry, SlotLayout layout, double dy) {
    if (_resizingId != entry.id) {
      return;
    }
    final double accum = _resizeAccumDy + dy;
    // 落点 = 基准分钟 + **锚点处的分钟差**（B27 · R2）：锚点与指针都问
    // [`SlotLayout.minuteAt`]，相减之后只剩位移，段的行内偏移（顶对齐、车道
    // 内缩）自动抵消。`accum == 0` 时两个入参完全相同 ⇒ 差值恒为 0 ⇒ 落点
    // 严格等于 [_resizeBaseMinute]，不存在 ±1 分钟的取整漂移。
    final int raw = clampToDay(
      _resizeBaseMinute +
          (layout.minuteAt(_resizeAnchorY + accum) -
              layout.minuteAt(_resizeAnchorY)),
    );
    setState(() {
      _resizeAccumDy = accum;
      if (_resizingStartEdge) {
        // 最小持续 1 分钟（C6）：`start` 最多贴到 `end - 1`，不吞掉终点。
        int start = raw > _resizeEndMinute - 1
            ? _resizeEndMinute - 1
            : raw;
        if (start < 0) {
          start = 0;
        }
        _resizeStartMinute = start;
      } else {
        int end = raw < _resizeStartMinute + 1
            ? _resizeStartMinute + 1
            : raw;
        if (end > 1440) {
          end = 1440;
        }
        _resizeEndMinute = end;
      }
    });
  }

  /// 松手：预览起止真有变化才落库一次 `reschedule`。
  Future<void> _endResize(GridEntry entry) async {
    if (_resizingId != entry.id) {
      return;
    }
    final int start = _resizeStartMinute;
    final int end = _resizeEndMinute;
    final bool changed =
        start != entry.startMinute || end != entry.endMinute;
    setState(() {
      _resizingId = null;
      _resizeHorizontal = false;
      _resizeAccumDy = 0;
      _resizeAccumDx = 0;
    });
    if (!changed) {
      return;
    }
    await _guard(() async {
      await _storeOf.reschedule(
        planItemId: entry.id,
        startMinute: start,
        endMinute: end,
      );
    });
  }

  /// 拖拽被取消（不是正常松手）：丢弃预览，不落库。
  void _cancelResize() {
    if (_resizingId == null) {
      return;
    }
    setState(() {
      _resizingId = null;
      _resizeHorizontal = false;
      _resizeAccumDy = 0;
      _resizeAccumDx = 0;
    });
  }

  /// 段矩形的**分钟精度**横向几何（B26 · C5）。
  ///
  /// 左缘 = 段起点距本行起点的分钟数 ÷ [kSlotMinutes] × 列宽；纵向沿用
  /// [SlotLayout.tileRect]（行内顶对齐 + 车道 / 内嵌盒偏移 —— 那是 Task 51/53
  /// 的有意设计，本轮不动）。原来横向按 `col` 量化，`06:07` 会被画在 `06:00`
  /// 的列线上：拖动落点已经是分钟精度，视觉却还停在格线上，C4 要求的
  /// 「预览与落库同源」就不成立。
  ///
  /// 15 分钟对齐的段与 [SlotLayout.tileRect] 逐像素相同（左右各内缩 2px），
  /// 所以既有夹具的几何断言不会因为这次改动漂移。
  Rect _minuteRectOf(SlotSegment seg, SlotLayout layout, double gridWidth) {
    final Rect base = layout.tileRect(seg, gridWidth);
    final double cellWidth = gridWidth / kGridCols;
    if (cellWidth <= 0) {
      return base;
    }
    final int rowStart = seg.rowStartMinute;
    final double left =
        (seg.startMinute - rowStart) / kSlotMinutes * cellWidth + 2;
    final double right =
        (seg.endMinute - rowStart) / kSlotMinutes * cellWidth - 2;
    return Rect.fromLTWH(
      left,
      base.top,
      right - left < 0 ? 0 : right - left,
      base.height,
    );
  }

  /// 段矩形的唯一来源：静态矩形 + 拖动预览。
  ///
  /// 条目与左右把手都问它，才保证「抓的那条边」与「看到的那条边」始终是同一条。
  Rect _segmentRectFor(SlotSegment seg, SlotLayout layout, double gridWidth) {
    final Rect base = _minuteRectOf(seg, layout, gridWidth);
    if (_resizingId != seg.entry.id) {
      return base;
    }
    if (_resizeHorizontal) {
      // 只改被拖的那一侧：起点把手那条钉住右缘、终点把手那条钉住左缘，
      // 段宽因此随指针伸缩，而不是整段平移。
      final bool dragged =
          _resizingStartEdge ? !seg.continuesAbove : !seg.continuesBelow;
      if (!dragged) {
        return base;
      }
      final double cellWidth = gridWidth / kGridCols;
      if (cellWidth <= 0) {
        return base;
      }
      // 被拖的那一侧按分钟折算像素（B26 · C3/C4），另一侧钉在本段自己的
      // 边界上。两端都夹在本行内：横向预览不该把段画到隔壁行去。
      final int rowStart = seg.rowStartMinute;
      final int rowEnd = rowStart + kGridCols * kSlotMinutes;
      final int startMinute = _resizingStartEdge
          ? _resizeStartMinute.clamp(rowStart, seg.endMinute - 1)
          : seg.startMinute;
      final int endMinute = _resizingStartEdge
          ? seg.endMinute
          : _resizeEndMinute.clamp(seg.startMinute + 1, rowEnd);
      final double left =
          (startMinute - rowStart) / kSlotMinutes * cellWidth + 2;
      final double right =
          (endMinute - rowStart) / kSlotMinutes * cellWidth - 2;
      final double width = right - left;
      return Rect.fromLTWH(
        left,
        base.top,
        width < 0 ? 0 : width,
        base.height,
      );
    }
    // 纵向预览只作用于**被拖的那一段**（B28）：改开始 ⇒ 首段
    // （`!continuesAbove`），改结束 ⇒ 末段（`!continuesBelow`）。旧实现按
    // `isHead` 一刀切，而 B28 之前下边界把手恰好挂在首段上，于是「被拖的那段」
    // 与「实际动的那段」不是同一段 —— 中间段原地不动，用户以为拖不动。
    final bool dragged =
        _resizingStartEdge ? !seg.continuesAbove : !seg.continuesBelow;
    if (!dragged) {
      return base;
    }
    // 预览按**整段平移**画（B27 · R2 / B28）：位移量取「预览分钟与原始分钟的
    // `yOfMinute` 差」，与落点同源 —— `accum == 0` 时两处都是 0，预览与静态
    // 矩形逐像素重合，按下那一帧不跳（旧实现把 `yOfMinute(起止分钟)` 当绝对
    // 位置，09:50 起手就跳 34.7px）。行高被内容撑高时也自动同源，不按
    // `kHourRowHeight` 硬算。
    //
    // 平移而不是「钉住另一端只拉伸被拖那一侧」：左右把手的纵向拖动按整行位移
    // （时内分钟不变），末段实际就是整体挪到另一行；拉伸会把 18px 的芯片画成
    // 跨两行的长条、把手也跟着离开指针，正是 B28 报的「拖不动」观感。
    final int fromMinute = _resizingStartEdge
        ? seg.entry.startMinute
        : seg.entry.endMinute;
    final int toMinute =
        _resizingStartEdge ? _resizeStartMinute : _resizeEndMinute;
    final double dy =
        layout.yOfMinute(toMinute) - layout.yOfMinute(fromMinute);
    return Rect.fromLTWH(base.left, base.top + dy, base.width, base.height);
  }

  /// 一条段上该挂的上下把手（B23 · D6-3 / B27 · R1 / B28 · D1）。
  ///
  /// **按端点归属挂带**：上带只挂首段（`!continuesAbove`，改开始时间）、下带只
  /// 挂末段（`!continuesBelow`，改结束时间），中间段一个都不挂。B28 之前是一刀
  /// 切「只挂首段、且首段挂一对」，于是跨小时条目的下边界把手落在首段的底 ——
  /// 那正是整点的行界，往下拖一点就被「end 不许越过行界」夹回，用户报的
  /// 「无法把结束时间跨小时减小」就是这么来的。[_segmentRectFor] 的纵向预览同步
  /// 改成只平移**被拖的那一段**，两边口径一致，把手因此始终跟着指针。
  ///
  /// 挂载条件（B26 · C8/C10）：悬停 / 选中 / 正在拖这条边界三者之一。B23 起
  /// 要求「先选中」才给把手，用户报的缺陷就是「第一下无处可落」；悬停即挂
  /// 满足 C8，拖动中恒挂保证 `onVerticalDragEnd` 触发时承载拖拽的
  /// `GestureDetector` 还在树里（B25 踩过「把手移出树 ⇒ 写入丢失」）。
  ///
  /// 几何与 B26 的段内把手**逐像素相同**（上带贴 `rect.top`、下带贴
  /// `rect.bottom`，高度各 `kResizeHandleBandHeight`），差别只在层级：挂在网格
  /// 级 `Stack` 且排在左右把手之后，段左上 / 右上角因此归纵向改边界。段高不足
  /// 两个带时按比例缩带高，中间至少留 2px 给整条 `Draggable`。
  List<Widget> _verticalHandlesOf(
    SlotSegment seg,
    SlotLayout layout,
    double gridWidth,
    ThemeTokens t,
  ) {
    final GridEntry entry = seg.entry;
    // 中间段两个端点都不在它身上（B28 · D1）。
    if (seg.continuesAbove && seg.continuesBelow) {
      return const <Widget>[];
    }
    if (_hoveredPlanItemId != entry.id &&
        _selectedPlanItemId != entry.id &&
        _resizingId != entry.id) {
      return const <Widget>[];
    }
    final Rect rect = _segmentRectFor(seg, layout, gridWidth);
    final double band = rect.height >= kLaneContentHeight
        ? kResizeHandleBandHeight
        : ((rect.height - 2) / 2).clamp(2.0, kResizeHandleBandHeight);
    final List<Widget> handles = <Widget>[];
    if (!seg.continuesAbove) {
      handles.add(
        Positioned(
          left: rect.left,
          top: rect.top,
          width: rect.width,
          height: band,
          child: _resizeHandle(
            entry,
            layout,
            startEdge: true,
            anchorY: rect.top,
            t: t,
          ),
        ),
      );
    }
    if (!seg.continuesBelow) {
      handles.add(
        Positioned(
          left: rect.left,
          top: rect.bottom - band,
          width: rect.width,
          height: band,
          child: _resizeHandle(
            entry,
            layout,
            startEdge: false,
            anchorY: rect.top,
            t: t,
          ),
        ),
      );
    }
    return handles;
  }

  /// 一条段上该挂的左右把手（B25 · F3 / D9–D10）。
  ///
  /// 起点只挂首段（`!continuesAbove`）、终点只挂末段（`!continuesBelow`）：
  /// 同一条任务只有一对左右边界。两个把手**常挂**、不要求先选中 —— 用户报的
  /// 缺陷就是「抓不到」，藏进选中态等于没修；上下把手仍保持原来的「仅选中态」。
  List<Widget> _edgeHandlesOf(
    SlotSegment seg,
    SlotLayout layout,
    double gridWidth,
    ThemeTokens t,
  ) {
    final List<Widget> handles = <Widget>[];
    if (!seg.continuesAbove) {
      handles.add(
        _edgeResizeHandle(seg, layout, gridWidth, t, startEdge: true),
      );
    }
    if (!seg.continuesBelow) {
      handles.add(
        _edgeResizeHandle(seg, layout, gridWidth, t, startEdge: false),
      );
    }
    return handles;
  }

  /// 左右边界把手：起点贴段左缘、终点贴段右缘（与末段右缘那条 2px 收尾
  /// 标记同位），命中带宽 `kEdgeHandleHitWidth`。
  Widget _edgeResizeHandle(
    SlotSegment seg,
    SlotLayout layout,
    double gridWidth,
    ThemeTokens t, {
    required bool startEdge,
  }) {
    final GridEntry entry = seg.entry;
    final Rect rect = _segmentRectFor(seg, layout, gridWidth);
    final bool strong =
        _hoveredPlanItemId == entry.id || _selectedPlanItemId == entry.id;
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Positioned(
      left: startEdge ? rect.left : rect.right - kEdgeHandleHitWidth,
      top: rect.top,
      width: kEdgeHandleHitWidth,
      height: rect.height,
      child: Semantics(
        label: startEdge
            ? l10n.timelineSlotResizeStartHint
            : l10n.timelineSlotResizeEndHint,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (PointerEnterEvent _) => _setHovered(entry.id),
          onExit: (PointerExitEvent _) => _setHovered(null, only: entry.id),
          child: GestureDetector(
            key: ValueKey<String>(
              'day-grid-edge-handle-${startEdge ? 'start' : 'end'}-${entry.id}',
            ),
            behavior: HitTestBehavior.opaque,
            // 把手压在条目之上（`Stack` 逆序命中），被它挡住的单击得自己
            // 补回来 —— D10 明确要求「不得吞掉芯片点击」。
            onTap: () => _onTapEntry(entry),
            onHorizontalDragStart: (DragStartDetails _) => _beginEdgeResize(
              entry,
              startEdge: startEdge,
              cellWidth: gridWidth / kGridCols,
            ),
            onHorizontalDragUpdate: (DragUpdateDetails details) =>
                _updateEdgeResize(entry, details.delta.dx),
            onHorizontalDragEnd: (DragEndDetails _) => _endResize(entry),
            onHorizontalDragCancel: _cancelResize,
            // 同一对把手也接纵向拖动（B28 · D2）：横向改分钟、纵向改整行，
            // 两者共用一个 `GestureDetector`，由 Flutter 按「首个越过 slop 的
            // 方向」仲裁，不自写仲裁、也不削弱任一方向。
            //
            // 锚点换算：`localPosition` 是把手自身（`Positioned.top = rect.top`）
            // 的局部坐标，加上 `rect.top` 才是网格 y。落点口径见
            // [_updateEdgeVerticalResize]（整行 × 60 分钟，时内分钟不变）。
            onVerticalDragStart: (DragStartDetails details) =>
                _beginEdgeVerticalResize(
                  entry,
                  startEdge: startEdge,
                  anchorY: rect.top + details.localPosition.dy,
                ),
            onVerticalDragUpdate: (DragUpdateDetails details) =>
                _updateEdgeVerticalResize(entry, layout, details.delta.dy),
            onVerticalDragEnd: (DragEndDetails _) => _endResize(entry),
            onVerticalDragCancel: _cancelResize,
            child: Align(
              alignment: startEdge
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              // 内缩 3px：段外壳自己就有一条 2px 深色边（起点是左边框、
              // 终点是那条收尾右边界），竖线压在它上面等于看不见。
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.microTight),
                child: Container(
                  width: kEdgeHandleBarWidth,
                  height: kEdgeHandleBarHeight,
                  decoration: BoxDecoration(
                    color: t.ink.withValues(alpha: strong ? 0.5 : 0.24),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 开始横向拖边界：只记本地状态，不落库（写入仍只在 [_endResize]）。
  void _beginEdgeResize(
    GridEntry entry, {
    required bool startEdge,
    required double cellWidth,
  }) {
    setState(() {
      _resizingId = entry.id;
      _resizingStartEdge = startEdge;
      _resizeHorizontal = true;
      _resizeStartMinute = entry.startMinute;
      _resizeEndMinute = entry.endMinute;
      _resizeCellWidth = cellWidth <= 0 ? 1 : cellWidth;
      _resizeAccumDx = 0;
      _resizeAccumDy = 0;
    });
  }

  /// 横向拖动中：位移按「像素 ÷ 列宽 × [kSlotMinutes]」**直接**折算成分钟增量
  /// （B26 · C3），不再先量化成「第几列」：那样 0.3 列会被舍成 0 列（完全拖不
  /// 动）、1.4 列会被舍成 1 列（少走 6 分钟），正是 B26 · D1 报的缺陷形态。
  ///
  /// 基准永远是 [GridEntry.startMinute] / [GridEntry.endMinute]（拖动开始时的
  /// 原值），不是上一次的预览值 —— 被夹取后的预览值一旦反噬基准，快速来回拖
  /// 就会出现「拖过去又弹回来」。
  ///
  /// 符号口径照判据：**向左拖 = 更早**（增量为负、start 变小），
  /// **向右拖 = 更晚**（end 变大）。契约 §5 目标 2 第 3 条正文写的
  /// `oldStart - deltaSlots * kSlotMinutes` 与其括注相反，按括注与验收判据实现。
  void _updateEdgeResize(GridEntry entry, double dx) {
    if (_resizingId != entry.id || !_resizeHorizontal) {
      return;
    }
    final double accum = _resizeAccumDx + dx;
    final int delta = minuteDeltaOfDrag(accum, _resizeCellWidth);
    setState(() {
      _resizeAccumDx = accum;
      if (_resizingStartEdge) {
        // 最小持续 1 分钟（C6）：终点不被起点吞掉。
        int start = clampToDay(entry.startMinute + delta);
        if (start > _resizeEndMinute - 1) {
          start = _resizeEndMinute - 1;
        }
        if (start < 0) {
          start = 0;
        }
        _resizeStartMinute = start;
      } else {
        int end = clampToDay(entry.endMinute + delta);
        if (end < _resizeStartMinute + 1) {
          end = _resizeStartMinute + 1;
        }
        if (end > 1440) {
          end = 1440;
        }
        _resizeEndMinute = end;
      }
    });
  }

  /// 左右把手**纵向**拖动起手（B28 · D2）：按**整行**（60 分钟）改边界。
  ///
  /// 与横向口径刻意不同：横向按「像素 ÷ 列宽」折算分钟（B26 · C3），纵向先把
  /// 像素反算成分钟、再吸附到整小时（`位移分钟 ÷ 60` 四舍五入 × 60）。整小时
  /// 位移不改变「时内分钟数」，段在行内的横向位置因此逐像素不动，预览只需整段
  /// 平移（[_segmentRectFor] 的纵向分支），不会出现「纵向拖一行、横向也跟着漂
  /// 半格」的错觉。
  ///
  /// 吸附用四舍五入而不是截断：截断在锚点落在行内偏后时（如 11:58）会被一个
  /// 像素的抖动推过行界、整小时跳一格；四舍五入的提交点在半行，与上下把手
  /// 「拖过半才换行」的手感一致。
  ///
  /// 锚点 [anchorY] 是按下处的**网格 y**（调用方已把把手的局部坐标换成网格
  /// 坐标）。累计位移记在 `_resizeAccumDy`：与段内把手一样用「累计 + 固定基准」，
  /// 逐次增量会让被夹取后的预览反噬基准，快速来回拖就粘滞。
  void _beginEdgeVerticalResize(
    GridEntry entry, {
    required bool startEdge,
    required double anchorY,
  }) {
    setState(() {
      _resizingId = entry.id;
      _resizingStartEdge = startEdge;
      _resizeHorizontal = false;
      _resizeStartMinute = entry.startMinute;
      _resizeEndMinute = entry.endMinute;
      _resizeAnchorY = anchorY;
      _resizeAccumDy = 0;
      _resizeAccumDx = 0;
    });
  }

  /// 左右把手纵向拖动中：分钟位移 → 整小时吸附，夹取规则与横向完全一致
  /// （`start ≤ end - 1`、`end ≥ start + 1`、`0 ≤ 分钟 ≤ 1440`），落到同一条
  /// [_endResize] 收尾，因此「松手只落一次 `reschedule`」照旧成立。
  void _updateEdgeVerticalResize(
    GridEntry entry,
    SlotLayout layout,
    double dy,
  ) {
    if (_resizingId != entry.id || _resizeHorizontal) {
      return;
    }
    final double accum = _resizeAccumDy + dy;
    // 像素 → 分钟交给 [`SlotLayout.minuteAt`]（行高被内容撑高时自动同源），
    // 再按整小时吸附：半行（30 分钟）是提交门槛，一整行（44px）必然过线。
    final int moved =
        layout.minuteAt(_resizeAnchorY + accum) - layout.minuteAt(_resizeAnchorY);
    final int delta = (moved / 60).round() * 60;
    setState(() {
      _resizeAccumDy = accum;
      if (_resizingStartEdge) {
        int start = clampToDay(entry.startMinute + delta);
        if (start > _resizeEndMinute - 1) {
          start = _resizeEndMinute - 1;
        }
        if (start < 0) {
          start = 0;
        }
        _resizeStartMinute = start;
      } else {
        int end = clampToDay(entry.endMinute + delta);
        if (end < _resizeStartMinute + 1) {
          end = _resizeStartMinute + 1;
        }
        if (end > 1440) {
          end = 1440;
        }
        _resizeEndMinute = end;
      }
    });
  }

  

  /// 条目级按键：`Space` 切勾选、`Enter` 开任务详情窗。
  ///
  /// 焦点不在条目上（落在复选框等子控件上）时让位 —— 就近优先，
  /// 复选框上的 `Space` 因此仍然只切勾选。
  KeyEventResult _onKey(FocusNode node, KeyEvent event, GridEntry entry) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (FocusManager.instance.primaryFocus != node) {
      return KeyEventResult.ignored;
    }
    // B43 · C5 方式一：`Delete` / `Backspace` 删掉选中条目 —— 先二次确认，
    // 确认后才软删。不挂进 `Actions`：它是「一次写库 + 一个弹窗」，不是可复用
    // 的 intent；既有 `Space` / `Enter` 两条分支保持逐字不变。
    //
    // Task 46 · D-46-c：删除**只认选中**。点空白清掉选中环后焦点可能还留在行上，
    // 此处必须让位（返回 `ignored` 交给外层 `_deleteSelected`：无选中即什么都不做），
    // 否则会出现「看着没选中、一按 Delete 却删了」。
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (_selectedPlanItemId != entry.id) {
        return KeyEventResult.ignored;
      }
      _confirmDelete(entry);
      return KeyEventResult.handled;
    }
    final Intent intent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        intent = const ToggleSlotStatusIntent();
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        intent = const OpenSlotResultIntent();
      default:
        return KeyEventResult.ignored;
    }
    final BuildContext? target = node.context;
    if (target != null) {
      Actions.invoke(target, intent);
    }
    return KeyEventResult.handled;
  }

  /// 像素 → 分钟：先落到 15 分钟格线，再夹进网格范围。
  int _minuteAt(Offset local) {
    final DayWindow win = ref.read(dayWindowProvider);
    final SlotLayout? layout = _layout;
    // 像素 → 分钟必须走**实际行高**表：并发把某行撑到 66px 后，等行高近似
    // 会把落点算偏。`_layout` 在 `build` 里写入，任何交互回调都晚于首帧；
    // 为 null 只可能是首帧之前的极端路径，退回等行高近似即可。
    final int raw = layout == null
        ? win.startMinute +
              (local.dy.clamp(0.0, win.height - 1) / kHourRowHeight * 60)
                  .round()
        : layout.minuteAt(local.dy);
    final int aligned = alignMinuteDown(raw);
    if (aligned < win.startMinute) {
      return win.startMinute;
    }
    return aligned > win.endMinute ? win.endMinute : aligned;
  }

  /// 像素 → 分钟（**不吸附**，B26 · C1/C5/C7）。
  ///
  /// 与 [_minuteAt] 的唯一区别是不套 `alignMinuteDown`：整条任务的搬运落点必须
  /// 就是指针所在的那一分钟（判据 5），否则「拖下一行、指针偏 7 分钟」会被吸回
  /// 行首 —— 用户看到放下位置与落库位置差 7 分钟。
  ///
  /// 夹取只夹**整日** `0..1440`（C9）：网格窗口的 `startMinute` 是渲染口径，
  /// 不是数据的合法边界。
  int _dropMinuteAt(Offset local, {required bool fromTile}) {
    final DayWindow win = ref.read(dayWindowProvider);
    final SlotLayout? layout = _layout;
    // 只有从**格子里的任务块**拖起来时，落点才要减掉 `kLaneContentInset`：反馈
    // 块的顶就是段矩形的顶，而段矩形相对行顶还留着这 2px 的缝
    // （`SlotLayout.segmentTop`）。不减的话「块顶看着没动」落库也会晚 3 分钟
    // （判据 5）—— 预览与落库必须同一个参照面（C4）。
    //
    // 待办 / 习惯是从左侧栏拖进来的，反馈块与行几何没有这层内缩关系，减了反而
    // 会让落在整点上的放下偏到 3 分钟前（整点再被弹窗按一格对齐就成了上一格）。
    final double inset = fromTile ? kLaneContentInset : 0;
    final int raw;
    if (layout == null) {
      raw = win.startMinute +
          (local.dy.clamp(0.0, win.height - 1) / kHourRowHeight * 60).round();
    } else {
      raw = layout.minuteAt(local.dy - inset);
    }
    return clampToDay(raw);
  }

  int _nowMinute() {
    final DateTime now = DateTime.now();
    return now.hour * 60 + now.minute;
  }

  /// 写入通道的「今天」：与 `build` 里派生四态读的是同一个 provider。
  ///
  /// 不在这里另算日期，是为了让「格子怎么画」与「落库打不打勾」不可能分叉。
  String get _todayIso => ref.read(todayProvider);

  /// 拖入待办 / 习惯的前置起止弹窗（两条路径共用，免得再次只改一边）。
  ///
  /// 返回 `null` 即用户取消 —— 调用方必须原样返回、不落库。
  Future<SlotRange?> _askDropRange(int startMinute) {
    return SlotRangeDialog.show(
      context,
      date: widget.date,
      initialStart: startMinute,
    );
  }

  /// 从 [start] 起取 [minutes] 分钟，越界就往前让，保证 `end > start`。
  int _endFor(int start, int minutes) {
    final int gridEnd = ref.read(dayWindowProvider).endMinute;
    int end = start + minutes;
    if (end > gridEnd) {
      end = gridEnd;
    }
    if (end <= start) {
      // 兜底只给 1 分钟（C6 最小持续）。原来给 `kSlotMinutes`：落点已经能
      // 到 23:59 之后，再加 15 分钟直接越过 1440，store 会判非法区间。
      end = start < 24 * 60 ? start + 1 : 24 * 60;
    }
    return end;
  }

  GridEntry? _entryOf(String id) {
    for (final GridEntry entry in _entries) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }

  /// 习惯入格 / 右键菜单解析目标习惯的**唯一**来源：在册习惯全集。
  ///
  /// B43 / E2：不能读 [habitsForTodayProvider] —— 那是「当日排程内」的子集，
  /// 把非每日习惯（`weekdays` 周几制 / 隔天制）拖进方格时按 id 查不到，两处
  /// 调用都只剩一个 `return`，用户看到的是「拖了/点了没反应」。入格本身不依赖
  /// 排程：`TimelineStore.createFromHabit` 只按 hit id 建条目并写当天打卡。
  Future<List<HabitData>> _activeHabits() async {
    try {
      return await ref.read(activeHabitsProvider.future);
    } on Object catch (error) {
      // 降级与旧行为一致：读不到就当没有可投放的习惯（调用方走「找不到目标」
      // 分支），不在拖放路径上抛未捕获异常。
      debugPrint('day_grid: 习惯清单读取失败 $error');
      return const <HabitData>[];
    }
  }

  Future<void> _onContextMenu(int startMinute) async {
    if (_busy || !mounted) {
      return;
    }
    final todos = ref.read(todoPoolProvider).asData?.value ?? const <Never>[];
    // 右键菜单与拖放共用同一份清单，避免「拖得进但菜单里没有」这种分叉。
    final habits = await _activeHabits();
    if (!mounted) {
      return;
    }
    final Map<String, SlottedTodo> slotted = await _storeOf.slottedTodosOf(
      widget.date,
    );
    if (!mounted) {
      return;
    }
    final SlotMenuChoice? choice = await SlotContextMenu.show(
      context,
      startMinute: startMinute,
      todos: todos,
      habits: habits,
      slottedTodoIds: slotted.keys.toSet(),
    );
    if (choice == null || !mounted) {
      return;
    }
    final SlotRange? range = await SlotRangeDialog.show(
      context,
      date: widget.date,
      initialStart: startMinute,
    );
    if (range == null || !mounted) {
      return;
    }
    switch (choice) {
      case SlotMenuManual():
        final String? title = await _askTitle(startMinute);
        if (title == null || !mounted) {
          return;
        }
        await _guard(() async {
          await _storeOf.createManual(
            date: widget.date,
            title: title,
            startMinute: range.startMinute,
            endMinute: range.endMinute,
            todayIso: _todayIso,
            nowMinute: _nowMinute(),
            reminder: range.reminder,
          );
        });
      case SlotMenuTodo(:final todo):
        await _guard(() async {
          await _storeOf.createFromTodo(
            date: widget.date,
            todo: todo,
            startMinute: range.startMinute,
            endMinute: range.endMinute,
            todayIso: _todayIso,
            nowMinute: _nowMinute(),
            reminder: range.reminder,
          );
        });
      case SlotMenuHabit(:final habit):
        // 习惯入格恒为 `done`（打卡即已做），没有「回填才打勾」这条分叉，
        // 所以这里不传时钟两参数。
        await _guard(() async {
          await _storeOf.createFromHabit(
            date: widget.date,
            habit: habit,
            startMinute: range.startMinute,
            endMinute: range.endMinute,
            reminder: range.reminder,
          );
        });
      }
  }

  Future<void> _onDrop(String payload, Offset globalOffset) async {
    if (_busy || !mounted) {
      return;
    }
    final RenderBox? box =
        _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      return;
    }
    final List<String> parts = payload.split(':');
    if (parts.length != 2) {
      return;
    }
    final String kind = parts.first;
    final int start = _dropMinuteAt(
      box.globalToLocal(globalOffset),
      fromTile: kind == 'plan',
    ).clamp(0, 24 * 60 - 1);
    final String id = parts.last;

    switch (kind) {
      case 'plan':
        final GridEntry? entry = _entryOf(id);
        if (entry == null) {
          return;
        }
        final int end = _endFor(start, entry.durationMinutes);
        // 值没变就零写库（C7）：落点是分钟精度，位移不足半分钟会四舍五入回
        // 原来那一分钟。不判这一下的话，在条目上按下再松手也会落一条 `rev+1`
        // 的 oplog —— 账目被无意义记录污染，判据 10 也过不了。
        if (start == entry.startMinute && end == entry.endMinute) {
          return;
        }
        await _guard(() async {
          await _storeOf.reschedule(
            planItemId: id,
            startMinute: start,
            endMinute: end,
          );
        });
      case 'todo':
        final todos =
            ref.read(todoPoolProvider).asData?.value ?? const <Never>[];
        for (final todo in todos) {
          if (todo.id != id) {
            continue;
          }
          if (!mounted) {
            return;
          }
          final SlotRange? range = await _askDropRange(start);
          if (range == null || !mounted) {
            return;
          }
          await _guard(() async {
            await _storeOf.createFromTodo(
              date: widget.date,
              todo: todo,
              startMinute: range.startMinute,
              endMinute: range.endMinute,
              todayIso: _todayIso,
              nowMinute: _nowMinute(),
              reminder: range.reminder,
            );
          });
          return;
        }
      case 'habit':
        final habits = await _activeHabits();
        for (final habit in habits) {
          if (habit.id != id) {
            continue;
          }
          if (!mounted) {
            return;
          }
          // 习惯入格同样必须先定起止：过去只写死 30 分钟，用户对
          // 「这一格到底占了多久」没有任何话语权。
          final SlotRange? range = await _askDropRange(start);
          if (range == null || !mounted) {
            return;
          }
          await _guard(() async {
            await _storeOf.createFromHabit(
              date: widget.date,
              habit: habit,
              startMinute: range.startMinute,
              endMinute: range.endMinute,
              reminder: range.reminder,
            );
          });
          return;
        }
      }
  }

  Future<void> _editRange(GridEntry entry) async {
    if (_busy || !mounted) {
      return;
    }
    final SlotRange? range = await SlotRangeDialog.show(
      context,
      date: widget.date,
      initialStart: entry.startMinute,
      initialEnd: entry.endMinute,
      // 只改起止：本批不做「改时刻联动提醒」（派工书 §8），不摆勾选框。
      showReminder: false,
    );
    if (range == null || !mounted) {
      return;
    }
    await _guard(() async {
      await _storeOf.reschedule(
        planItemId: entry.id,
        startMinute: range.startMinute,
        endMinute: range.endMinute,
      );
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  Future<String?> _askTitle(int startMinute) {
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => _TitleDialog(startMinute: startMinute),
    );
  }
}

/// 手填标题输入（起止已在上一弹窗定好，这里只差名字）。
class _TitleDialog extends StatefulWidget {
  const _TitleDialog({required this.startMinute});

  final int startMinute;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String value = _controller.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.timelineSlotPrompt(formatMinute(widget.startMinute))),
      content: TextField(
        key: const ValueKey<String>('slot-title-field'),
        controller: _controller,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(hintText: l10n.timelinePlanTitleHint),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('slot-title-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('slot-title-confirm'),
          onPressed: _submit,
          child: Text(l10n.timelineScheduleAction),
        ),
      ],
    );
  }
}

/// 网格线 + 重叠叠色。
///
/// Task 51 · 追加诉求：这里**不再**给格子铺条目四态底色。用户判据是「没有任务的
/// 位置显示单元格原本的背景色」，而原先按「条目与整格相交」铺色，会连格内没有
/// 任务的分钟也铺满整行高（行高 44，条目芯片只有 18 逻辑高），把三段分区底色
/// 整片吃掉 —— 视觉上就成了「空白格也有底色」。条目色由芯片自己承载
/// （`_chipShell`），格底只留三段色带（`_sectionTintChildren`）+ 本类的网格线。
class _SlotPainter extends CustomPainter {
  _SlotPainter(this.layout, this.tokens);

  /// 行高表与车道几何的唯一真源（见 `slot_layout.dart`）。
  final SlotLayout layout;

  /// 颜色 token：`paint` 拿不到 `BuildContext`，只能由调用方注入。
  final ThemeTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final double cellWidth = size.width / kGridCols;
    final DayWindow window = layout.window;

    // 需求 f：三条带都换不出空位时，重叠处**格底加深**（数据层已在
    // `LaneConflict` 里记下区间），提示读者「这里叠了两条」。
    //
    // 加深一律用 `ink` 叠色，不用 `accent` / `accentWash` —— 方格区是中性
    // 账页，赭石只归「当前/强调」。透明度 0.05 是既有底色之上的最浅一档：
    // 能看出差别，又不至于把四态底色本身染脏。
    //
    // Task 51 · 诉求 3：从 0.08 降到 0.05 —— 四态底色整体变浅之后，0.08 的
    // `ink` 叠色会在浅底上显出一块明显发灰的方块，读起来像「脏」而不是「挤」。
    final Paint conflictFill = Paint()
      ..color = tokens.ink.withValues(alpha: 0.05);
    for (final LaneConflict conflict in layout.conflicts) {
      final int rowStart = window.startMinute + conflict.row * 60;
      final int colStart = ((conflict.startMinute - rowStart) ~/ kSlotMinutes)
          .clamp(0, kGridCols - 1);
      final int colEnd =
          ((conflict.endMinute - rowStart + kSlotMinutes - 1) ~/ kSlotMinutes)
              .clamp(colStart + 1, kGridCols);
      canvas.drawRect(
        Rect.fromLTWH(
          colStart * cellWidth,
          layout.rowTops[conflict.row],
          (colEnd - colStart) * cellWidth,
          layout.rowHeights[conflict.row],
        ),
        conflictFill,
      );
    }

    final Paint line = Paint()
      ..color = tokens.hairSoft
      ..strokeWidth = 1;
    for (int row = 0; row <= window.rows; row++) {
      final double y = layout.rowTops[row];
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    for (int col = 0; col <= kGridCols; col++) {
      final double x = col * cellWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
  }

  @override
  bool shouldRepaint(_SlotPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.tokens != tokens;
}

/// 跨行弯折箭头（需求 e）：一条任务在未完成的小时结束处 / 下一小时开始处
/// 各画一个「折回箭头」，提示「这条还接着上面 / 下面」。
///
/// 为什么必须自绘：`↳`(U+21B3) 与 `↰`(U+21B0) 在随包的 10 个字体里覆盖率
/// 是 0/10，用字符只会渲染成豆腐块。`CustomPainter` + `Path` 不依赖任何
/// 字体，也不进语义树 —— 它纯装饰，信息由布局层（`continuesAbove/Below`）
/// 与悬停浮窗承载。
///
/// 线宽 1.2 + 圆头圆角：落在 20px 高的条目里既不糊成一团，也比 1px 更像
/// 「方向」而非「边框」。
/// 跨行箭头的「竖笔 + 折笔」两个折点序列（`up:true` 指向上方）。
///
/// Task 51 · 诉求 4：`up:false` 的走向由「先上再左」改成「先下再左」——竖笔
/// 从上方起点**往下**画到折点，再折向左，箭尖仍朝左。原先竖笔自下而上，读者
/// 顺着笔画读到的方向是「往上一小时」，与「接续到下一行」的语义相反。
///
/// 只翻竖笔方向、保留折点与箭尖位置：箭头挂在 `Positioned(right: 2,
/// bottom: 0)` 的 20px 底部盒里，整幅上下镜像会把箭头从条目底部搬到顶部，
/// 那样既改方向又改位置，超出「视觉方向」这一诉求。
List<Offset> continueArrowStem(bool up) => up
    ? const <Offset>[Offset(3.5, 1.5), Offset(3.5, 6.5), Offset(9.5, 6.5)]
    : const <Offset>[Offset(8.5, 6.5), Offset(8.5, 13.5), Offset(2.5, 13.5)];

/// 跨行箭头的箭尖（两条短线，从折点张开）。
List<Offset> continueArrowHead(bool up) => up
    ? const <Offset>[Offset(6.8, 3.8), Offset(9.5, 6.5), Offset(6.8, 9.2)]
    : const <Offset>[Offset(5.2, 10.8), Offset(2.5, 13.5), Offset(5.2, 16.2)];

class _ContinueArrowPainter extends CustomPainter {
  const _ContinueArrowPainter({required this.up, required this.color});

  /// `true` = 指向上方（本段是某一小时的首段，任务从上一小时接过来）。
  final bool up;

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path();
    _addPolyline(path, continueArrowStem(up));
    _addPolyline(path, continueArrowHead(up));
    canvas.drawPath(path, stroke);
  }

  static void _addPolyline(Path path, List<Offset> points) {
    if (points.isEmpty) {
      return;
    }
    path.moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
  }

  @override
  bool shouldRepaint(_ContinueArrowPainter oldDelegate) =>
      oldDelegate.up != up || oldDelegate.color != color;
}

/// 刻度尺：1px 连续竖轴 + 整点 6px 刻 + 半点 3px 刻。
///
/// 刻度长度取 `AppTokens.axisTickHour` / `axisTickHalf`（原型 `.ax-hour` /
/// `.ax-half`），颜色复用 `hair` / `hairStrong`。三者都是**装饰线**：不承载
/// 信息、不进语义树、不参与命中测试 —— 这也是它敢用 `CustomPaint` 的原因。
///
/// 分钟基准与格子区共用 `kHourRowHeight`：整点刻 `row * kHourRowHeight`、
/// 半点刻 `+ kHourRowHeight / 2`，与 `_SlotPainter` 的行高完全同源。另起一套
/// 换算会随视口变化漂移，刻度就指不准格线。
class _RulerPainter extends CustomPainter {
  const _RulerPainter(this.layout, this.tokens);

  /// 行高表 + 车道几何的唯一真源（见 `slot_layout.dart`）。
  final SlotLayout layout;

  /// 颜色 token：`paint` 拿不到 `BuildContext`，只能由调用方注入。
  final ThemeTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }
    // 半像素偏移让 1px 线压在像素中心，否则发虚成两列浅灰。
    final double x = size.width - 0.5;
    final DayWindow window = layout.window;

    final Paint spine = Paint()
      ..color = tokens.hair
      ..strokeWidth = 1;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), spine);

    // 整点：起点 → 终点共 `window.rows + 1` 个，含收尾那一条。
    final Paint hourTick = Paint()
      ..color = tokens.hairStrong
      ..strokeWidth = 1;
    for (int row = 0; row <= window.rows; row++) {
      final double y = layout.rowTops[row];
      canvas.drawLine(
        Offset(x - AppTokens.axisTickHour, y),
        Offset(x, y),
        hourTick,
      );
    }

    // 半点：每个整点行中点一条短刻，构成「整点 + 半点」双档。
    final Paint halfTick = Paint()
      ..color = tokens.hair
      ..strokeWidth = 1;
    for (int row = 0; row < window.rows; row++) {
      final double y = layout.rowTops[row] + layout.rowHeights[row] / 2;
      canvas.drawLine(
        Offset(x - AppTokens.axisTickHalf, y),
        Offset(x, y),
        halfTick,
      );
    }
  }

  /// 只在窗口变化时需要重绘。
  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      oldDelegate.layout != layout || oldDelegate.tokens != tokens;
}
