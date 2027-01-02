import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../../providers_p1.dart';
import '../../reminders/reminder_selection.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../priority_hover_bubble.dart';
import 'todo_plan_dialog.dart';
import '../../theme/spacing_tokens.dart';

/// 右轨「待办列表」面板：待办池的**拖拽源**（只列待办，不再混排习惯）。
///
/// 结构上是既有 `ShellRailPanel` 的子节点（不是新面板类型），由
/// `app.dart` 的 `todayRailPanels()` 注入到今日页右轨第一块。
///
/// payload 契约与 `day_grid.dart` 的 `DragTarget<String>` 严格对齐：
/// 未排期待办 ⇒ `todo:<todo.id>`。
///
/// 已排期判定按 §0 的派生口径：只要存在未删除的 `plan_item` 且
/// `source_todo_id = todo.id`（跨日期，不只看所选日），该待办就算已排期。
/// 已排期条目渲染为**只读**（不包 `Draggable`）并弱化字色 —— 否则用户会把
/// 同一条待办排进两天。
class TodoRailPanel extends ConsumerWidget {
  /// 创建右轨待办列表面板。
  const TodoRailPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todosAsync = ref.watch(todoPoolProvider);
    final slottedAsync = ref.watch(slottedTodosProvider);
    final l10n = ref.watch(appLocalizationsProvider);

    // 三种状态（失败 / 加载 / 空）的文案走 l10n。
    // 「优先级分布」块已删（Task 45 需求 5）：右栏「待办列表」只显示待办时间列表。
    final List<Widget> rows;
    if (todosAsync.hasError || slottedAsync.hasError) {
      rows = <Widget>[_RailNote(text: l10n.timelineTodoLoadFailed, danger: true)];
    } else if (!todosAsync.hasValue || !slottedAsync.hasValue) {
      rows = <Widget>[_RailNote(text: l10n.timelineTodoLoading)];
    } else {
      // 已排期集合按 `todo.id` 计（跨日期），与待办池「已排期」徽标同一事实源。
      final slottedIds = slottedAsync.value!.keys.toSet();
      final todos = todosAsync.value!;
      // B23 · D3.2-2 / B24 · D1：按 `due_date` 分组，组间升序、**空日期组排
      // 最后**，组内保持原序。
      //
      // 为什么不用 `todos.sort(...)`：Dart 的 `List.sort` 不保证稳定，两条都
      // 没有日期时顺序会漂。这里给每条记下原下标，比较器在日期相等时回落到
      // 下标 ⇒ 真稳定，且「按 created_at 升序」的原序（见
      // `todo_repository_test.dart` 的 `listOpen` 用例）被完整保留。
      //
      // 也不按日期过滤：右栏是待办池的**全量**视图，任何一条都不许丢。
      final List<MapEntry<int, Todo>> ordered = <MapEntry<int, Todo>>[
        for (int i = 0; i < todos.length; i++)
          MapEntry<int, Todo>(i, todos[i]),
      ];
      ordered.sort((MapEntry<int, Todo> a, MapEntry<int, Todo> b) {
        final String? dueA = a.value.dueDate;
        final String? dueB = b.value.dueDate;
        if (dueA == null && dueB == null) {
          return a.key.compareTo(b.key);
        }
        if (dueA == null) {
          return 1;
        }
        if (dueB == null) {
          return -1;
        }
        final int byDate = dueA.compareTo(dueB);
        return byDate != 0 ? byDate : a.key.compareTo(b.key);
      });
      final String dueLabel = l10n.timelineTodoDueLabel;
      // 组头就地插在「日期变了」的位置：`ordered` 已升序 ⇒ 换键即换组，
      // 组内顺序就是原序（不做二次排序，避免抖动）。
      final List<Widget> grouped = <Widget>[];
      String? lastDue;
      bool started = false;
      for (final MapEntry<int, Todo> kept in ordered) {
        final Todo todo = kept.value;
        if (!started || todo.dueDate != lastDue) {
          grouped.add(_TodoGroupHeader(dueDate: todo.dueDate));
          lastDue = todo.dueDate;
          started = true;
        }
        if (slottedIds.contains(todo.id)) {
          grouped.add(
            _ReadOnlyEntry(
              label: todo.title,
              quadrant: todo.quadrant,
              dueText: _dueTextOf(todo.dueDate, dueLabel),
              slottedLabel: l10n.timelineTodoSlotted,
            ),
          );
        } else {
          grouped.add(
            _DraggableEntry(
              entry: _RailEntry(
                key: 'rail-todo-${todo.id}',
                todoId: todo.id,
                payload: 'todo:${todo.id}',
                label: todo.title,
                quadrant: todo.quadrant,
                // B23 · D3.2-1：条目显示**自己的** `due_date`，不是选中日的。
                dueText: _dueTextOf(todo.dueDate, dueLabel),
              ),
              planTooltip: l10n.dialogTodoPlanTitle,
              onPlan: () => _planToMain(context, ref, todo),
            ),
          );
        }
      }
      // 口径（B76 W1-C1）：右栏只列未完成待办。
      // 已完成的行不再出现在这里（此前 B43 · C3 的「已完成」分组已整体移除，
      // 含其专用数据源 `todoPoolWithDoneProvider` 的订阅与两枚私有 widget）。
      rows = <Widget>[
        if (todos.isEmpty)
          _RailNote(text: l10n.timelineTodoEmpty)
        else
          ...grouped,
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }

  /// 条目的截止日期文案（B23 · D3.2-1）：非空 ⇒ `<label> YYYY-MM-DD`。
  ///
  /// 空日期返回空串 —— 调用方据此**不渲染**该节点，不占位也不留空档。
  /// 日期原样透传：域层已用 `Validate.calendarDate` 保证是 `YYYY-MM-DD`
  /// （见 `packages\core_domain\lib\src\entities.dart` 的 `Todo`）。
  ///
  /// 为什么由 `build` 算好再下传：子 widget 不依赖 l10n（与
  /// `slottedLabel` 的既有约定一致），否则每个条目都要各自去取一次。
  static String _dueTextOf(String? dueDate, String label) =>
      dueDate == null || dueDate.isEmpty ? '' : '$label $dueDate';

  /// B90（D-1 / D-2）：右轨的「加入主页计划」入口。
  ///
  /// 与待办池页共用 `showTodoPlanDialog`：确认后走 `pullToPlan`，再让两个
  /// 待办 provider 失效 —— 面板据此把该条切成「已排期」只读态。
  static Future<void> _planToMain(
    BuildContext context,
    WidgetRef ref,
    Todo todo,
  ) async {
    // B93 需求 1 + 5：落点 = 主页当前显示的那一天（不走 `todo.due_date`，
    // 也不走既有行的 `date`）—— 若对话框默认开在旧日期，用户直接确认就留在
    // 旧日期，与需求 1「放进主页正在显示的那一天」冲突。
    // 既有行只用来回填两端提醒：否则二次点开会看到一张空白表单，直接确认
    // 还会把既有提醒静默清掉（`pullToPlan` 把 `false` 当显式关闭）。
    // `findTodoPlan` 只认未删除、未完成/取消的行，与 `pullToPlan` 的幂等口径一致。
    final TodoPlanState? existing =
        await ref.read(repositoriesProvider).todo.findTodoPlan(todo.id);
    if (!context.mounted) {
      return;
    }
    final TodoPlanResult? result = await showTodoPlanDialog(
      context,
      title: todo.title,
      initialDate: ref.read(selectedDateProvider),
      initialReminder: existing == null
          ? ReminderSelection.none
          : ReminderSelection(
              notifyPc: existing.notifyPc,
              notifyMobile: existing.notifyMobile,
            ),
    );
    if (result == null) {
      return;
    }
    try {
      await ref.read(repositoriesProvider).todo.pullToPlan(
        todo.id,
        result.date,
        plannedStart: result.plannedStart,
        // 对话框在「没排时刻」时把两通道压成 `false`（`_confirm` 里的
        // `start != null &&`），而 `pullToPlan` 把 `false` 当**显式关闭**。
        // 用户没选时刻 ⇒ 交 `null`（改期时 = 保持既有通道值），
        // 否则「加入主页计划」会静默清掉这一行既有的提醒。
        notifyPc: result.plannedStart == null ? null : result.notifyPc,
        notifyMobile: result.plannedStart == null ? null : result.notifyMobile,
      );
      ref.invalidate(todoPoolProvider);
      ref.invalidate(slottedTodosProvider);
    } on StateError catch (error) {
      // 同一天已经捞过 ⇒ 仓储层抛 StateError。右轨没有错误展示位，
      // 用 SnackBar 兜住，不让异常冒到 framework。
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }
}

/// 日期组头（B24 · D1）：右栏按 `due_date` 分组后，每组上方的那个日期。
///
/// 只显示**裸** `YYYY-MM-DD`（域层已用 `Validate.calendarDate` 保证格式）：
/// - 不加「截止」之类前缀 —— 右栏本来就窄，且条目尾部已有
///   `截止 YYYY-MM-DD`（B23 · D3.2-1），组头再带一次会让同一行文重复两遍；
/// - 不新增 l10n 键：日期本身是语言无关的数字串，因此本 widget 不依赖 l10n，
///   与 `_DraggableEntry` / `_ReadOnlyEntry` 的既有约定一致。
///
/// 无日期组（`dueDate == null` 或空串）**不渲染任何文案**，只留 6px 间隔：它恒排
/// 在最后一组（见 [TodoRailPanel.build] 的排序），渲染空文案会白吃一行高度。
/// key 仍然给，供测试断言「无日期组落在最后一组之后」。
class _TodoGroupHeader extends StatelessWidget {
  const _TodoGroupHeader({required this.dueDate});

  /// 该组的日期键；null / 空串 = 无日期组。
  final String? dueDate;

  @override
  Widget build(BuildContext context) {
    final String? date = dueDate;
    if (date == null || date.isEmpty) {
      return const SizedBox(
        key: ValueKey<String>('rail-todo-group-undated'),
        height: SpacingTokens.fine,
      );
    }
    final ThemeTokens t = context.tokens;
    return Padding(
      key: ValueKey<String>('rail-todo-group-$date'),
      padding: const EdgeInsets.only(top: SpacingTokens.fine, bottom: SpacingTokens.micro),
      child: Text(
        date,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _monoStyle(size: AppFonts.fs10_5, color: t.ink2),
      ),
    );
  }
}

/// 一条可拖动条目的显示数据。
@immutable
class _RailEntry {
  const _RailEntry({
    required this.key,
    required this.todoId,
    required this.payload,
    required this.label,
    this.quadrant,
    this.dueText = '',
  });

  /// 测试与去重用的稳定 key。
  final String key;

  /// 这条待办自己的 id —— 「加入计划」按钮的 key / 埋点用它（B90）。
  final String todoId;

  /// 拖拽 payload（`todo:<id>`）。
  final String payload;

  /// 显示文案。
  final String label;

  /// 四维度优先级；null = 未分级（名称前不画标记）。
  final Quadrant? quadrant;

  /// 截止日期文案（`<截止> YYYY-MM-DD`，B23 · D3.2-1）；空串 = 没有截止日期。
  ///
  /// 由 [TodoRailPanel.build] 用 l10n 拼好后下传：本组子 widget 都不依赖
  /// l10n（与 `slottedLabel` 的既有约定相同）。
  final String dueText;
}

/// 单条 `Draggable<String>`（前导 `○` + 标题）。
///
/// `feedback` 必须是自带 `Material` 的窄条：拖起后它挂在 overlay 上，
/// 没有 `Material` 祖先会让文字退化成无底色的裸文本。
class _DraggableEntry extends StatelessWidget {
  const _DraggableEntry({
    required this.entry,
    this.onPlan,
    this.planTooltip = '',
  });

  final _RailEntry entry;

  /// 「加入主页计划」回调（B90 · D-1 的第二处入口）；null ⇒ 不渲染按钮。
  final Future<void> Function()? onPlan;

  /// 按钮 tooltip（由面板用 l10n 拼好下传，本 widget 不依赖 l10n）。
  final String planTooltip;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final row = Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.xs),
      child: Row(
        children: <Widget>[
          Text('○', style: _monoStyle(size: AppFonts.fs11_5, color: t.faint)),
          const SizedBox(width: 6),
          if (entry.quadrant != null) ...<Widget>[
            // 悬停即可读两维取值；待办侧暂为只读（见 `_ReadOnlyEntry` 注释）。
            PriorityHoverBubble(
              quadrant: entry.quadrant,
              title: entry.label,
              ownerKey: 'rail-${entry.key}',
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              entry.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _bodyStyle(size: AppFonts.fs12_5, color: t.ink2),
            ),
          ),
          // B23 · D3.2-1：截止日期挂在条目尾部（没有日期就整块不出现）。
          if (entry.dueText.isNotEmpty) ...<Widget>[
            const SizedBox(width: 6),
            Text(
              entry.dueText,
              maxLines: 1,
              style: _monoStyle(size: AppFonts.fs10_5, color: t.faint),
            ),
          ],
          // B90 · D-1 第二处入口：与拖拽并存 —— 既能拖进时间轴，也能点它
          // 精确排时刻 + 选提醒通道。
          if (onPlan != null) ...<Widget>[
            const SizedBox(width: 2),
            IconButton(
              key: ValueKey<String>('rail-todo-plan-${entry.todoId}'),
              onPressed: onPlan,
              icon: const Icon(Icons.event_available, size: 14),
              tooltip: planTooltip,
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            ),
          ],
        ],
      ),
    );

    return Draggable<String>(
      key: ValueKey<String>(entry.key),
      data: entry.payload,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _DragChip(label: entry.label),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Material(
          color: Colors.transparent,
          child: row,
        ),
      ),
    );
  }
}

/// 已排期条目：**只读**（不包 `Draggable`），弱化字色 + `已排期` 提示。
///
/// 形状与可拖条目一致，只是没有拖拽柄光标、没有 `Draggable` —— 它不可能是
/// 方格时间轴的落点来源。
class _ReadOnlyEntry extends StatelessWidget {
  const _ReadOnlyEntry({
    required this.label,
    required this.slottedLabel,
    this.quadrant,
    this.dueText = '',
  });

  final String label;

  /// 四维度优先级；null = 未分级。
  final Quadrant? quadrant;

  /// 截止日期文案（B23 · D3.2-1）；空串 = 没有截止日期。
  final String dueText;

  /// 「已排期」徽标文案（由调用方从 l10n 取，保持本 widget 无 l10n 依赖）。
  final String slottedLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.xs),
      child: Row(
        children: <Widget>[
          Text('○', style: _monoStyle(size: AppFonts.fs11_5, color: t.faint)),
          const SizedBox(width: 6),
          if (quadrant != null) ...<Widget>[
            // 已排期条目同样只能读：它的数据源是 todo，而 `TodoRepository`
            // 只有 `listOpen` / `create` / `pullToPlan`，没有 `setQuadrant`，
            // 故这里不传 `onChanged`。
            PriorityHoverBubble(
              quadrant: quadrant,
              title: label,
              ownerKey: 'rail-slotted',
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _bodyStyle(size: AppFonts.fs12_5, color: t.faint),
            ),
          ),
          const SizedBox(width: 6),
          // B23 · D3.2-1：已排期条目同样显示**自己的**截止日期。
          if (dueText.isNotEmpty) ...<Widget>[
            Text(
              dueText,
              maxLines: 1,
              style: _monoStyle(size: AppFonts.fs10_5, color: t.faint),
            ),
            const SizedBox(width: 6),
          ],
          Text(slottedLabel, style: _monoStyle(size: AppFonts.fs10_5, color: t.faint)),
        ],
      ),
    );
  }
}

/// 拖拽中的窄条卡片。
class _DragChip extends StatelessWidget {
  const _DragChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.xs),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          border: Border.all(color: t.hairStrong),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _bodyStyle(size: AppFonts.fs12, color: t.ink),
        ),
      ),
    );
  }
}

/// 右轨只读提示（空态 / 加载 / 失败），不带任何按钮。
class _RailNote extends StatelessWidget {
  const _RailNote({required this.text, this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    return Text(
      text,
      style: _bodyStyle(
        size: AppFonts.fs12,
        color: danger ? t.accentInk : t.faint,
      ),
    );
  }
}

/// 正文字体样式（`AppFonts.body` + 兜底族）。
///
/// 颜色必须由调用方从 `context.tokens` 传入：Dart 的默认参数只能是编译期常量，
/// 而主题色是运行期值（浅色 / 深色两套）。
TextStyle _bodyStyle({double size = AppFonts.fs12_5, required Color color}) {
  return TextStyle(
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.bodyFallback,
    fontSize: size,
    color: color,
    height: 1.45,
  );
}

/// 数字/键帽字体样式（`AppFonts.mono` + `tabular-nums`）。
TextStyle _monoStyle({double size = AppFonts.fs11_5, required Color color}) {
  return TextStyle(
    fontFamily: AppFonts.mono,
    fontFamilyFallback: AppFonts.monoFallback,
    fontSize: size,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );
}
