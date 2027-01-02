// =============================================================================
// 目标 · 周目标表（Task 65 UI 半批 B1）
// =============================================================================
// 列口径（计划 §5.1）：优先顺序 | 目标 | 象限 | 完成期限 | 完成 | 服务于。
//
// 三条口径纪律：
//  1. **完成度是派生量**，不入库（`GoalExecutionStats.completionRate` 现算）；
//     界面上不写回任何列。
//  2. **同一时刻只显示一套标签**：一条目标同时有象限与 ABC 时，本表显示象限，
//     没有象限才退到 ABC，都没有才显示「未分级」—— 绝不同屏并列两套标签
//     （与 `packages\core_data\lib\src\priority.dart` 的口径一致）。
//  3. 文案全走 l10n：象限 / ABC 标签复用 `parts\domain.dart` 里既有的
//     `quadrantQxShortLabel` / `abcXLabel`，**不建第二套**。
//
// 标题格可**就地编辑**（B16 项 7）：点标题变单行输入框、Esc 取消、回车/失焦
// 提交；模式与 `goal_blueprint_matrix.dart` 的 `_inlineEditor` 一致。编辑状态
// 由页面持有（`editingId` + controller + focusNode），本组件只负责渲染与回调。
// =============================================================================

import 'dart:math' as math;

import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/goal_store.dart';
import '../l10n/app_localizations.dart';
import '../theme/theme_tokens.dart';
import 'goals/goal_form_dialog.dart';
import 'goals/goal_section.dart';
import '../theme/spacing_tokens.dart';

/// 周目标表（表头 + 若干行）。
class GoalWeekTable extends StatelessWidget {
  /// 创建周目标表。
  const GoalWeekTable({
    required this.view,
    required this.t,
    this.onEdit,
    this.onDelete,
    this.onToggleDone,
    this.editingId,
    this.titleController,
    this.titleFocus,
    this.onTitleTap,
    this.onTitleSubmit,
    this.onTitleCancel,
    super.key,
  });

  /// 周视图读模型。
  final GoalWeekView view;

  /// 文案表。
  final AppLocalizations t;

  /// 点某一行的「编辑」；与 [onDelete] 同时非 null 时才显示操作列。
  final void Function(GoalRow goal)? onEdit;

  /// 点某一行的「删除」。
  final void Function(GoalRow goal)? onDelete;

  /// 点某一行的完成单选（B17 F 条）；null ⇒ 不渲染该按钮（宽度仍 56）。
  final void Function(GoalRow goal)? onToggleDone;

  /// 正在就地编辑的目标 id（null = 无编辑）。
  final String? editingId;

  /// 就地编辑的标题控制器。
  final TextEditingController? titleController;

  /// 就地编辑的焦点。
  final FocusNode? titleFocus;

  /// 点标题开始就地编辑（null = 标题只读）。
  final void Function(GoalRow goal)? onTitleTap;

  /// 提交就地编辑（目标 + 新标题）。
  final void Function(GoalRow goal, String value)? onTitleSubmit;

  /// 取消就地编辑（Esc）。
  final VoidCallback? onTitleCancel;

  /// 「优先顺序」列宽。
  static const double orderWidth = 44;

  /// 「象限」列宽。
  static const double quadrantWidth = 56;

  /// 「完成期限」列宽。
  static const double dueWidth = 92;

  /// 「完成」列宽。
  static const double doneWidth = 64;

  /// 操作列总宽（表头预留列必须与行尾按钮组同宽）。
  ///
  /// 不带完成单选时是 `GoalRowActions.width`（56）；带时是 `56 + 24`
  /// —— 与行内 `GoalRowActions.totalWidth` 同一算法。
  double get _actionsWidth => onToggleDone == null
      ? GoalRowActions.width
      : GoalRowActions.width + GoalRowActions.doneWidth;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final TextStyle? headerStyle = _weekHeaderStyle(context, tokens);
    final TextStyle? metaStyle = _weekMetaStyle(context, tokens);

    // D-1：列宽按**本列实测文本**自适应，量测要先拿到真实可用宽 ⇒ 整表外包
    // 一层 `LayoutBuilder`；`maxWidth` 无界（例如被塞进横向滚动）时退回旧常量
    // + `Expanded(flex: 3 / 2)`，由外层容器负责滚动。
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final _WeekColumns columns = _resolveWeekColumns(
          context: context,
          avail: constraints.maxWidth,
          actions: _actionsWidth,
          t: t,
          items: view.items,
          headerStyle: headerStyle,
          metaStyle: metaStyle,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              // 表头行的定位键（B18 W1）：表头各格都是同一 `headerStyle` 的单行
              // 文本，几何上分不出 start / center ⇒ 对齐口径只能按结构断言。
              key: const ValueKey<String>('goal-week-header-row'),
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: columns.order,
                  child: Text(t.goalsColumnOrder, style: headerStyle),
                ),
                _weekElasticCell(
                  width: columns.goal,
                  flex: _legacyGoalFlex,
                  child: Text(t.goalsColumnGoal, style: headerStyle),
                ),
                SizedBox(
                  width: columns.quadrant,
                  child: Text(t.goalsColumnQuadrant, style: headerStyle),
                ),
                SizedBox(
                  width: columns.due,
                  child: Text(t.goalsColumnDue, style: headerStyle),
                ),
                SizedBox(
                  width: columns.done,
                  child: Text(t.goalsColumnDone, style: headerStyle),
                ),
                _weekElasticCell(
                  width: columns.serves,
                  flex: _legacyServesFlex,
                  child: Text(t.goalsColumnServes, style: headerStyle),
                ),
                // 操作列表头留空：宽度必须与行尾按钮组同宽（带完成单选时是
                // 56 + 24，不带时仍是 56）。
                if (onEdit != null && onDelete != null)
                  SizedBox(width: _actionsWidth),
              ],
            ),
            const SizedBox(height: SpacingTokens.fine),
            // B17 F 条：按类别分区渲染（顺序与标题全部委托 `goal_category.dart`，
            // 本表只把 `GoalWeekItem` 喂给泛型分组函数）。分区键 ⇒
            // `goal-section-<displayKey>` / `goal-section-title-<displayKey>`。
            GoalSectionList<GoalWeekItem>(
              groups: groupSectionsByCategory<GoalWeekItem>(
                t,
                view.items,
                domainOf: (GoalWeekItem item) => item.goal.domain,
              ),
              // 一行 = 分隔线 + 行本体 + 行间距：与分组之前的视觉节奏保持一致。
              rowBuilder: (BuildContext context, GoalWeekItem item) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Divider(height: 1, thickness: 1, color: tokens.hair),
                  _WeekRow(
                    columns: columns,
                    item: item,
                    t: t,
                    onEdit: onEdit,
                    onDelete: onDelete,
                    onToggleDone: onToggleDone,
                    editingId: editingId,
                    titleController: titleController,
                    titleFocus: titleFocus,
                    onTitleTap: onTitleTap,
                    onTitleSubmit: onTitleSubmit,
                    onTitleCancel: onTitleCancel,
                  ),
                  const SizedBox(height: SpacingTokens.fine),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 周目标表的一行。
class _WeekRow extends StatelessWidget {
  /// 创建一行。
  const _WeekRow({
    required this.columns,
    required this.item,
    required this.t,
    this.onEdit,
    this.onDelete,
    this.onToggleDone,
    this.editingId,
    this.titleController,
    this.titleFocus,
    this.onTitleTap,
    this.onTitleSubmit,
    this.onTitleCancel,
  });

  /// 本次布局算出的列宽（与表头共用同一份预算）。
  final _WeekColumns columns;

  /// 行数据。
  final GoalWeekItem item;

  /// 文案表。
  final AppLocalizations t;

  /// 点本行的「编辑」（null = 不显示操作列）。
  final void Function(GoalRow goal)? onEdit;

  /// 点本行的「删除」。
  final void Function(GoalRow goal)? onDelete;

  /// 点本行的完成单选（null ⇒ 本行不渲染该按钮）。
  final void Function(GoalRow goal)? onToggleDone;

  /// 正在就地编辑的目标 id（null = 无编辑）。
  final String? editingId;

  /// 就地编辑的标题控制器。
  final TextEditingController? titleController;

  /// 就地编辑的焦点。
  final FocusNode? titleFocus;

  /// 点标题开始就地编辑。
  final void Function(GoalRow goal)? onTitleTap;

  /// 提交就地编辑。
  final void Function(GoalRow goal, String value)? onTitleSubmit;

  /// 取消就地编辑。
  final VoidCallback? onTitleCancel;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final TextStyle? bodyStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: tokens.ink);
    final TextStyle? metaStyle = _weekMetaStyle(context, tokens);
    final GoalRow goal = item.goal;
    final GoalExecutionStats stats = item.stats;

    return Row(
      // B18 R2：行内各格高度不等（顺序号 16.25 / 完成单选 28 / 标题格两行），
      // 上缘对齐会让矮格整体偏上 ⇒ 改垂直居中（只改纵向；标题格内部的
      // `Column(crossAxisAlignment: start)` 是**横向**语义，不动）。
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        SizedBox(
          width: columns.order,
          child: Text(
            '${item.order}',
            // B18 W1：顺序号是本行最矮的直接子格（labelSmall 单行），与行尾
            // 28px 高的完成单选构成「垂直中心线是否一致」的判别对。
            key: ValueKey<String>('goal-week-order-${goal.id}'),
            style: metaStyle,
          ),
        ),
        _weekElasticCell(
          width: columns.goal,
          flex: _legacyGoalFlex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _titleCell(goal, bodyStyle),
              const SizedBox(height: SpacingTokens.micro),
              Text(_subLine(stats), style: metaStyle),
              if (stats.isUnplaced) ...<Widget>[
                const SizedBox(height: SpacingTokens.micro),
                Text(
                  t.goalsUnplaced,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: tokens.accentInk),
                ),
              ],
            ],
          ),
        ),
        SizedBox(
          width: columns.quadrant,
          child: Text(_weekPriorityLabel(t, goal), style: metaStyle),
        ),
        SizedBox(
          width: columns.due,
          child: Text(_weekDueLabel(goal), style: metaStyle),
        ),
        SizedBox(
          width: columns.done,
          child: Text(
            '${(stats.completionRate * 100).round()}%',
            style: metaStyle,
          ),
        ),
        _weekElasticCell(
          width: columns.serves,
          flex: _legacyServesFlex,
          child: Text(item.servedGoal?.title ?? '—', style: metaStyle),
        ),
        if (onEdit != null && onDelete != null)
          GoalRowActions(
            editKey: 'goal-week-row-edit-${goal.id}',
            deleteKey: 'goal-week-row-delete-${goal.id}',
            onEdit: () => onEdit!(goal),
            onDelete: () => onDelete!(goal),
            // B17 任务 F：行内完成单选（`onToggleDone == null` 时不渲染，
            // 宽度回落 56，见 `GoalRowActions`）。
            goalId: goal.id,
            isDone: goal.isDone,
            onToggleDone:
                onToggleDone == null ? null : () => onToggleDone!(goal),
            t: t,
          ),
      ],
    );
  }

  /// 标题格：编辑中 → 单行输入框；否则 → 可点的标题文本。
  ///
  /// 用 `GestureDetector` 而不是 `InkWell`：本组件没有 Material 祖先
  /// （与 `goal_blueprint_matrix.dart` 的标题入口同口径）。
  Widget _titleCell(GoalRow goal, TextStyle? bodyStyle) {
    final TextEditingController? controller = titleController;
    final FocusNode? focus = titleFocus;
    if (editingId == goal.id && controller != null && focus != null) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              onTitleCancel?.call(),
        },
        child: TextField(
          key: ValueKey<String>('goal-week-title-edit-${goal.id}'),
          controller: controller,
          focusNode: focus,
          autofocus: true,
          maxLines: 1,
          textInputAction: TextInputAction.done,
          onSubmitted: (String value) => onTitleSubmit?.call(goal, value),
          style: bodyStyle,
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: SpacingTokens.micro, vertical: SpacingTokens.micro),
            border: InputBorder.none,
          ),
        ),
      );
    }
    final Widget text = Text(goal.title, style: bodyStyle);
    final void Function(GoalRow goal)? onTap = onTitleTap;
    if (onTap == null) {
      return text;
    }
    return GestureDetector(
      key: ValueKey<String>('goal-week-title-${goal.id}'),
      onTap: () => onTap(goal),
      child: text,
    );
  }

  /// 目标格下面的次级行：完成度 + 关联计划项。
  String _subLine(GoalExecutionStats stats) =>
      '${t.goalsCompletion} ${(stats.completionRate * 100).round()}% · '
      '${t.goalsPlanItems} ${stats.planItemDone}/${stats.planItemTotal}';

  }

// =============================================================================
// 列宽自适应（B30 · D-1…D-3）
// =============================================================================
// 缺陷：列宽写死成常量 ⇒ 英文态表头「Quadrant」比 56 宽、Q2 标签
// 「Schedule it」比 56 宽 ⇒ 被**硬断词**（`Quadran` + `t`、`Schedul` + `e it`）。
//
// 修法不是「英文另给一套常量」（那就是语言分支表，D-1 明令禁止），而是
// **按断行语义量测**：
//  1. 把格里的文本切成「不可断单位」（[_weekBreakUnits]）：空白是可断点；
//     CJK 每个码点各自可断（中文没有词间空格，按字折行就是它的正常规则，
//     不是特例分支）；其余连续字符（英文词、数字、`2026-12-31`）整体不可断。
//  2. 列宽 ≥ 「表头 + 该列所有数据格」里最宽的那个单位 + 4px 余量 ⇒ 任何
//     单位都能整块落行，只有词间/字间才会折行（D-3）；不设省略号。
//  3. 中文态每个单位只有一个汉字宽（≤ 旧常量）⇒ 量测值一律被旧常量兜住
//     ⇒ 列宽与 flex 3:2 份额都与改动前**逐像素一致**。
//
// 预算（D-2）：旧常量之和 256 + 操作列是**下限**，标题列的旧 flex 份额
// （`free / 5 * 3`）是它的下限；超预算时先由弹性「服务于」列让出，仍不够
// 才从「优先顺序」回收（下限 = 该列实测需求），**绝不从标题列扣**。
//
// 窄视口还有一个反向问题：预算被塞满后「服务于」列只剩 20~30px，而它同样是
// **固定宽**（不是 `Expanded`）⇒ 表头「Serves」也被硬断词。所以这一列另设
// 一条「表头整词」下限，缺口的来源依次是「完成」→「完成期限」→「象限」的
// 余量（各止于自身实测需求，都不低于该列最宽单位）⇒ D-2 与 D-3 同时成立。
// =============================================================================

/// 「优先顺序」旧常量份额（也是 D-2 里可回收的唯一固定列）。
const int _legacyGoalFlex = 3;

/// 「服务于」旧常量份额（弹性列，超预算时第一个让）。
const int _legacyServesFlex = 2;

/// 列宽余量：量测是「文本宽度」，再留 4px 给字形侧承与抗锯齿。
const double _columnGutter = 4;

/// 一格待量测的文本（文本 + 它真实的渲染样式）。
class _WeekCell {
  /// 构造。
  const _WeekCell(this.text, this.style);

  /// 文本。
  final String text;

  /// 实际渲染样式（null ⇒ 用量测时的兜底样式）。
  final TextStyle? style;
}

/// 一行（表头 + 每个数据行）共用的列宽预算。
///
/// [goal] / [serves] 为 null 表示**退回旧的 `Expanded(flex: 3 / 2)`**：
/// 只在可用宽无界、或连标题格都放不下时发生（退化兜底，行为与改动前一致）。
class _WeekColumns {
  /// 构造。
  const _WeekColumns({
    required this.order,
    required this.goal,
    required this.quadrant,
    required this.due,
    required this.done,
    required this.serves,
  });

  /// 退化布局：旧常量 + 弹性列。
  const _WeekColumns.fallback()
    : order = GoalWeekTable.orderWidth,
      goal = null,
      quadrant = GoalWeekTable.quadrantWidth,
      due = GoalWeekTable.dueWidth,
      done = GoalWeekTable.doneWidth,
      serves = null;

  /// 「优先顺序」列宽。
  final double order;

  /// 「目标」列宽（null ⇒ `Expanded(flex: 3)`）。
  final double? goal;

  /// 「象限」列宽。
  final double quadrant;

  /// 「完成期限」列宽。
  final double due;

  /// 「完成」列宽。
  final double done;

  /// 「服务于」列宽（null ⇒ `Expanded(flex: 2)`）。
  final double? serves;
}

/// 表头样式（与表头 `Text` 用的是同一个表达式）。
TextStyle? _weekHeaderStyle(BuildContext context, ThemeTokens tokens) =>
    Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.faint);

/// 数据格样式（与 `_WeekRow` 里的 `metaStyle` 是同一个表达式）。
TextStyle? _weekMetaStyle(BuildContext context, ThemeTokens tokens) =>
    Theme.of(context).textTheme.labelSmall?.copyWith(color: tokens.meta);

/// 弹性列：算得出具体宽度就用它，否则退回旧的 `Expanded(flex:)`。
Widget _weekElasticCell({
  required double? width,
  required int flex,
  required Widget child,
}) => width == null
    ? Expanded(flex: flex, child: child)
    : SizedBox(width: width, child: child);

/// 算出一行的列宽预算。
_WeekColumns _resolveWeekColumns({
  required BuildContext context,
  required double avail,
  required double actions,
  required AppLocalizations t,
  required List<GoalWeekItem> items,
  required TextStyle? headerStyle,
  required TextStyle? metaStyle,
}) {
  const double legacyFixed =
      GoalWeekTable.orderWidth +
      GoalWeekTable.quadrantWidth +
      GoalWeekTable.dueWidth +
      GoalWeekTable.doneWidth;
  final double legacyFree = avail - legacyFixed - actions;
  // 可用宽无界（横向滚动里）/ 连旧固定列都放不下 ⇒ 与改动前完全一致地退回
  // flex 布局（旧代码在负剩余空间下把弹性列压成 0，这里语义相同）。
  if (!avail.isFinite || legacyFree < 1) {
    return const _WeekColumns.fallback();
  }

  final TextScaler scaler = MediaQuery.textScalerOf(context);
  final TextDirection direction = Directionality.of(context);
  final TextStyle fallbackStyle = DefaultTextStyle.of(context).style;

  /// 一列的实测需求 = 该列所有格（表头 + 数据）里最宽**不可断单位** + 余量。
  double requirement(Iterable<_WeekCell> cells) {
    double widest = 0;
    for (final _WeekCell cell in cells) {
      final double unit = _weekMaxUnitWidth(
        cell.text,
        cell.style ?? fallbackStyle,
        scaler,
        direction,
      );
      if (unit > widest) {
        widest = unit;
      }
    }
    return widest + _columnGutter;
  }

  final double orderRequirement = requirement(<_WeekCell>[
    _WeekCell(t.goalsColumnOrder, headerStyle),
    for (final GoalWeekItem item in items) _WeekCell('${item.order}', metaStyle),
  ]);
  final double quadrantRequirement = requirement(<_WeekCell>[
    _WeekCell(t.goalsColumnQuadrant, headerStyle),
    for (final GoalWeekItem item in items)
      _WeekCell(_weekPriorityLabel(t, item.goal), metaStyle),
  ]);
  final double dueRequirement = requirement(<_WeekCell>[
    _WeekCell(t.goalsColumnDue, headerStyle),
    for (final GoalWeekItem item in items)
      _WeekCell(_weekDueLabel(item.goal), metaStyle),
  ]);
  final double doneRequirement = requirement(<_WeekCell>[
    _WeekCell(t.goalsColumnDone, headerStyle),
    for (final GoalWeekItem item in items)
      _WeekCell('${(item.stats.completionRate * 100).round()}%', metaStyle),
  ]);

  // 旧常量是下限：中文态所有需求都 ≤ 旧常量 ⇒ 这里原样返回旧值。
  double order = math.max(GoalWeekTable.orderWidth, orderRequirement);
  double quadrant = math.max(GoalWeekTable.quadrantWidth, quadrantRequirement);
  double due = math.max(GoalWeekTable.dueWidth, dueRequirement);
  double done = math.max(GoalWeekTable.doneWidth, doneRequirement);

  // 旧 flex 3:2 下标题列拿到的份额 —— D-2 要求调整后不低于它。
  final double aimGoal = legacyFree / 5 * _legacyGoalFlex;
  double free = avail - order - quadrant - due - done - actions;
  if (free < aimGoal) {
    // 先让「服务于」让（下面 serves 只会拿超出 aimGoal 的部分），不够再动
    // 「优先顺序」，且不低于它自己的实测需求。
    final double give = math.min(
      aimGoal - free,
      math.max(0.0, order - orderRequirement),
    );
    order -= give;
    free += give;
  }

  // 「服务于」也是固定宽列（`SizedBox`，不是 `Expanded`）⇒ 它需要自己的
  // 整词下限，否则窄视口下只剩 `free - aimGoal`（约 20~30px）时表头
  // 「Serves」被硬断词。下限**只取表头**：数据格是目标标题，词间可折行，
  // 不该让某个超长单词把这一列撑宽（那是标题列的语义）。
  final double servesFloor =
      _weekMaxUnitWidth(
        t.goalsColumnServes,
        headerStyle ?? fallbackStyle,
        scaler,
        direction,
      ) +
      _columnGutter;
  double deficit = servesFloor - math.max(0.0, free - aimGoal);
  // 缺口依次从「完成」→「完成期限」→「象限」的余量里出，各止于自身实测
  // 需求（回收后列宽仍 ≥ 该列最宽单位 ⇒ D-3 不被破坏）；**绝不从标题列扣**
  // （D-2）。三列都已被压到实测需求仍不够时，剩余缺口只能落在「服务于」
  // 列上（物理上放不下的退化情形，不虚构更小的需求）。
  if (deficit > 0) {
    final double take = math.min(deficit, math.max(0.0, done - doneRequirement));
    done -= take;
    free += take;
    deficit -= take;
  }
  if (deficit > 0) {
    final double take = math.min(deficit, math.max(0.0, due - dueRequirement));
    due -= take;
    free += take;
    deficit -= take;
  }
  if (deficit > 0) {
    final double take = math.min(
      deficit,
      math.max(0.0, quadrant - quadrantRequirement),
    );
    quadrant -= take;
    free += take;
    deficit -= take;
  }
  if (free <= 0) {
    return const _WeekColumns.fallback();
  }
  final double serves = math.max(0.0, free - aimGoal);
  return _WeekColumns(
    order: order,
    goal: free - serves,
    quadrant: quadrant,
    due: due,
    done: done,
    serves: serves,
  );
}

/// 把一段文本切成「不可断单位」，用于按断行语义量测（见文件末尾注释）。
List<String> _weekBreakUnits(String text) {
  final List<String> units = <String>[];
  final StringBuffer pending = StringBuffer();
  void flush() {
    if (pending.isNotEmpty) {
      units.add(pending.toString());
      pending.clear();
    }
  }

  for (final int rune in text.runes) {
    if (_weekIsBreakSpace(rune)) {
      // 空白本身是**可断点**（不属于任何单位）。
      flush();
      continue;
    }
    if (_weekIsCjk(rune)) {
      // CJK 逐字可断：中文没有词间空格，按字折行就是它的正常断行。
      flush();
      units.add(String.fromCharCode(rune));
      continue;
    }
    pending.writeCharCode(rune);
  }
  flush();
  return units;
}

/// 可断行的空白（含全角空格 `U+3000`：必须先于 CJK 判据命中）。
bool _weekIsBreakSpace(int rune) =>
    rune == 0x20 ||
    rune == 0x09 ||
    rune == 0xA0 ||
    rune == 0x3000 ||
    (rune >= 0x2000 && rune <= 0x200A);

/// CJK（含全角标点 / 兼容区 / 扩展 B 起）—— 逐字可断。
bool _weekIsCjk(int rune) =>
    (rune >= 0x2E80 && rune <= 0x303F) ||
    (rune >= 0x3040 && rune <= 0x9FFF) ||
    (rune >= 0xF900 && rune <= 0xFAFF) ||
    (rune >= 0xFF00 && rune <= 0xFFEF) ||
    (rune >= 0x20000 && rune <= 0x2FA1F);

/// 文本里最宽的那个**不可断单位**的宽度（单行 `TextPainter` 实测）。
double _weekMaxUnitWidth(
  String text,
  TextStyle style,
  TextScaler scaler,
  TextDirection direction,
) {
  double widest = 0;
  for (final String unit in _weekBreakUnits(text)) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: unit, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    widest = math.max(widest, painter.width);
    painter.dispose();
  }
  return widest;
}

/// 象限 / ABC 标签（同一时刻只显示一套）。
String _weekPriorityLabel(AppLocalizations t, GoalRow goal) {
  final Quadrant? quadrant = goal.quadrant;
  if (quadrant != null) {
    return switch (quadrant) {
      Quadrant.q1 => t.quadrantQ1ShortLabel,
      Quadrant.q2 => t.quadrantQ2ShortLabel,
      Quadrant.q3 => t.quadrantQ3ShortLabel,
      Quadrant.q4 => t.quadrantQ4ShortLabel,
    };
  }
  final PriorityAbc? abc = goal.priorityAbc;
  if (abc != null) {
    return switch (abc) {
      PriorityAbc.a => t.abcALabel,
      PriorityAbc.b => t.abcBLabel,
      PriorityAbc.c => t.abcCLabel,
    };
  }
  return t.priorityUnsetLabel;
}

/// 完成期限（`due_date` 毫秒 → `yyyy-MM-dd`；空 = 无期限）。
///
/// 口径：`goal.due_date` 存的是**本地午夜毫秒**（写入方
/// `goal_form_dialog.dart` 用 `DateTime.tryParse('yyyy-MM-dd')` 解析，串里没有
/// `Z` ⇒ 落库就是本地时区的当天零点；`task73_b8_w1_blueprint_edit_test.dart`
/// 的 `_dayOf` 助手亦按本地解析并断言 `2026-12-31`）⇒ 这里必须按**本地时区**
/// 解读。若按 UTC 解读（`isUtc: true`），东八区会整整少一天（显示成前一天）。
///
/// 注意：`period_start` / `period_end` 是**另一套并存口径**（蓝图目标是本地
/// 午夜，年/月/周目标是 `GoalPeriod` 的 UTC 午夜），本函数只管 `due_date`。
String _weekDueLabel(GoalRow goal) {
  final int? due = goal.dueDate;
  if (due == null) {
    return '—';
  }
  final DateTime moment = DateTime.fromMillisecondsSinceEpoch(due);
  final String month = moment.month.toString().padLeft(2, '0');
  final String day = moment.day.toString().padLeft(2, '0');
  return '${moment.year}-$month-$day';
}