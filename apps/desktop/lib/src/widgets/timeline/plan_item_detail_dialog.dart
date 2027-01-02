// =============================================================================
// 方格时间轴 · 任务详情 / 编辑窗
// =============================================================================
// 为什么需要它（Task 45 · W2 · 用户当轮需求 2）：
//   条目 chip 右侧的「未分级」「删除」「状态词」已移除，编辑入口改由**左键 /
//   Enter** 打开本窗：标题只读、内容 / 级别 / 回填内容 / 起止时刻可编辑、
//   删除独立成按钮。chip 上仍留勾选框（完成与否的主入口）与四态字形。
//
// 为什么保存是**一次性提交**：
//   四块编辑各自落库会产生 4 次 oplog + 4 次流刷新，用户点「取消」时还要
//   回滚一半。本窗只在「保存」时把四块值一次性返回，由调用方
//   （`day_grid.dart` 的 `_openDetail`）比对后统一写库；「取消」一个字节都不写。
//
// 为什么删除要二次确认、且确认后**本窗先关**：
//   与 chip 上原有删除入口的语义一致（需求 9），确认框复用
//   `widgets\confirm_dialog.dart`；确认后本窗自己不关就会挂在一条已软删的
//   行上，所以先 pop 再交回调用方软删。
//
// Task 46 · W2 改了两件事（用户当轮口径）：
//   ① 标题从只读改成可编辑（写 `plan_item.title`，列早已存在、无迁移）；
//   ② 未来日（预排日）补上回填守卫：回填框禁用 + 可见锁定提示，保存时再把
//      `resultNote` 强制还原成库里的原值。`day_grid._openDetail` 侧另有
//      `!_future` 守卫 —— 窗与调用方双保险，任一处被放开也不会写脏。
//   标题 / 内容 / 级别 / 起止时刻 / 删除对**未来日照常开放**：那是排期本身的
//   编辑，不是「做完了」的事实；打卡 / 回填 / 复盘 / 心态仍只限今天与过去。
//
// Task 53 · W3（用户当轮需求 4）：「回填部分直接显示可选择的项，不要增加一次
//   跳转」。此前回填的选项只藏在 `plan-detail-template` ⇒ `showSlotFillDialog`
//   的第二层里，必须多跳一次才看得见「结论 / 原因 / 下一步」。本窗把这三组芯片
//   **内联**进回填 section，点一下就写进回填文本框；模板按钮保留（完整 composer
//   能力不删）。取值语义一字未改：落库仍是 `plan-detail-note` 那段纯文本，
//   `_submit` 的结果类型也没动 —— 芯片只是这段文本的快捷写法。
//
// B95 · W2（清除时刻 + 未排期不再回落 09:00）改了三件事：
//   ① `endMinute` 与 `startMinute` **同步可空**：「清除时刻」必须能表达成
//      「起止同时为空」，否则仓储的「两列同时置 NULL」没法表达；
//   ② `defaultStart` / `defaultEnd` **同步可空**：未排期条目不再由调用方硬塞
//      09:00 落位（那会让「不动直接保存」把该条静默排进方格）；
//   ③ 窗内新增「清除时刻」按钮（文案复用既有 `todayClearTime`）与「未排时段」
//      空态（文案复用既有 `unscheduledStripTitle`），**零新增 l10n getter**。
//
// B96 · W2（用户当轮口径「去除持续时间、清除时刻按钮；开始和结束时间点小时 /
// 分钟弹出下拉选数字」）改了三件事：
//   ① 「持续时间」区块整体退场（标签 + 两个 −/+ 步进行 + 「共 N 分钟」文本）；
//   ② 「清除时刻」按钮退场，**清除能力由 `TimeField` 自带的 ⊗ 承担** ⇒ 起止
//      同时为空 + 两个提醒勾选归零（与旧 `_clearTime` 逐条等价），保存时照旧
//      走仓储的 `clearSchedule`；
//   ③ 起止时刻**都**是「小时 + 分钟」下拉（结束时刻原为 −/+ 步进）。15 分钟
//      粒度是**网格**语义、不是**输入**语义 —— 同一个窗里摆两套分钟口径会让人
//      怀疑数据，故结束时刻同样 0..59。结束时刻选到不晚于开始 ⇒ 顺延一格
//      （`kSlotMinutes`），零长 / 负长条目没有意义。
//      **零新增 l10n getter**（复用既有 `timelineStartLabel` / `timelineEndLabel`）。
//   `slot_range_dialog.dart`（双击行走的那个窗）**不动**：它的步进与「共 N 分钟」
//   保持原样。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../reminders/reminder_checkboxes.dart';
import '../../reminders/reminder_selection.dart';
import '../../theme/app_tokens.dart';
import '../chip_row.dart';
import '../confirm_dialog.dart';
import '../outcome_composer.dart';
import '../priority_marks.dart';
import '../time_field.dart';
import 'slot_fill.dart';
import 'slot_state.dart';
import '../../theme/spacing_tokens.dart';
import '../../theme/app_fonts.dart';

/// 详情窗的提交结果。
///
/// 五个可编辑区块 + 提醒通道 + 一个删除标记：调用方按字段与旧值比对，只写
/// 变化的列。
class PlanItemDetailResult {
  /// 创建一次提交结果。
  const PlanItemDetailResult({
    required this.startMinute,
    required this.endMinute,
    this.title,
    this.detail = '',
    this.resultNote = '',
    this.quadrant,
    this.notifyPc = false,
    this.notifyMobile = false,
    this.delete = false,
  });

  /// 标题（`plan_item.title`）；null = 调用方不该写这一列。
  ///
  /// 只有「保存」分支会带上它；「删除」分支保持 null，因此不会顺带改标题。
  final String? title;

  /// 内容（`plan_item.detail`）。
  final String detail;

  /// 回填内容（`plan_item.result_note`）。
  final String resultNote;

  /// 级别（`plan_item.quadrant`）；null = 未分级。
  final Quadrant? quadrant;

  /// 起始分钟（`plan_item.planned_start`）；`null` = 未排时段。
  ///
  /// B93 起可为 `null`：时间改成「小时 + 分钟」下拉后，用户能把时刻清掉。
  /// B95 起 `null` 的含义**升级**为「两列都空」：调用方（`savePlanItemDetails`）
  /// 见 `null` ⇒ 调仓储的 `clearSchedule`，把 `planned_start` / `planned_end`
  /// 同时落成 NULL（行不删 ⇒ 该条回到未排期带）。
  final int? startMinute;

  /// 结束分钟（`plan_item.planned_end`）；`null` = 未排时段。
  ///
  /// B95 起与 [startMinute] 同为空：**清时刻 ⇒ 起止同时为空**，否则「清除时刻」
  /// 没法表达成「两列一起落成 NULL」。
  final int? endMinute;

  /// PC 端是否提醒（写 `reminder.notify_pc`）。
  final bool notifyPc;

  /// 手机端是否提醒（写 `reminder.notify_mobile`）。
  final bool notifyMobile;

  /// 是否为「删除」提交（此时其余字段无意义）。
  final bool delete;
}

/// 弹出任务详情窗；取消返回 null。
///
/// [defaultStart] / [defaultEnd] 是条目在网格上的实际区间，用于
/// `planned_start` / `planned_end` 为空的老数据 —— 不拿 0 当兜底。
///
/// B95 起两者**可空**：`null` = 调用方手上也没有落位（未排期条目）⇒ 窗内
/// 显示「未排时段」空态，**不再由调用方硬塞 09:00**（塞了会让「不动直接
/// 保存」把该条静默排进方格）。
/// [todayIso] 是调用方手上的「今天」（本地 `YYYY-MM-DD`）：窗内不自己调
/// `DateTime.now()`，否则测试无法把日期钉死。
/// [initialReminder] 是该条目既有 reminder 的通道状态（B93 · B4）；
/// `null` = 取不到既有状态 ⇒ 两个开关初始都关。
Future<PlanItemDetailResult?> showPlanItemDetailDialog(
  BuildContext context, {
  required PlanItemData item,
  required String todayIso,
  required int? defaultStart,
  required int? defaultEnd,
  ReminderSelection? initialReminder,
}) {
  return showDialog<PlanItemDetailResult>(
    context: context,
    builder: (BuildContext ctx) => PlanItemDetailDialog(
      item: item,
      todayIso: todayIso,
      defaultStart: defaultStart,
      defaultEnd: defaultEnd,
      initialReminder: initialReminder,
    ),
  );
}

/// 任务详情 / 编辑窗本体。
class PlanItemDetailDialog extends StatefulWidget {
  /// 创建详情窗。
  const PlanItemDetailDialog({
    super.key,
    required this.item,
    required this.todayIso,
    required this.defaultStart,
    required this.defaultEnd,
    this.initialReminder,
  });

  /// 当前条目（构建时传入的行快照）。
  final PlanItemData item;

  /// 调用方的「今天」（本地 `YYYY-MM-DD`）。
  final String todayIso;

  /// 网格上的实际起始分钟（`planned_start` 为空时兜底）；`null` = 未排时段。
  final int? defaultStart;

  /// 网格上的实际结束分钟（`planned_end` 为空时兜底）；`null` = 未排时段。
  final int? defaultEnd;

  /// 既有提醒的通道状态；`null` = 都关。
  final ReminderSelection? initialReminder;

  @override
  State<PlanItemDetailDialog> createState() => _PlanItemDetailDialogState();
}

class _PlanItemDetailDialogState extends State<PlanItemDetailDialog> {
  late final TextEditingController _title =
      TextEditingController(text: widget.item.title);
  late final TextEditingController _content =
      TextEditingController(text: widget.item.detail);
  late final TextEditingController _note =
      TextEditingController(text: widget.item.resultNote);

  /// 本条目所在日期是否晚于今天（本地日期字符串比较，与 `day_grid` 同口径）。
  ///
  /// 未来日只锁**回填**（打卡 / 回填 / 复盘 / 心态）；标题 / 内容 / 级别 /
  /// 持续时间 / 删除照常可改 —— 那是排期本身的编辑。
  late final bool _future = widget.item.date.compareTo(widget.todayIso) > 0;

  /// 级别当前值：`null` = 未分级（与 `plan_item.quadrant` 的 null 同构）。
  late Quadrant? _quadrant = Quadrant.fromCode(widget.item.quadrant);

  /// 第二层（「成果 / 进展模板」合成器）是否正开着。
  ///
  /// 开着时收起内联可选项：两层同时摆一批同样的标签，用户分不清点的是哪一层。
  bool _composing = false;

  /// 内联可选项三组芯片条的 Key（测试按组定位标签，避免与「取消」按钮撞名）。
  static const ValueKey<String> _kChipOutcome =
      ValueKey<String>('plan-detail-chip-outcome');
  static const ValueKey<String> _kChipReason =
      ValueKey<String>('plan-detail-chip-reason');
  static const ValueKey<String> _kChipNextStep =
      ValueKey<String>('plan-detail-chip-next-step');

  /// 开始时刻选择器的 Key（B96 · W2）。
  ///
  /// `TimeField` 内部的小时 / 分钟下拉共用 `TimeField.hourKey` / `minuteKey`
  /// （同一棵树里出现两次）⇒ 这里给**整个控件**一个独立 Key，测试按它区分
  /// 「开始」与「结束」哪一个下拉。
  static const ValueKey<String> _kStartTime =
      ValueKey<String>('plan-detail-start-time');

  /// 结束时刻选择器的 Key（B96 · W2）。
  static const ValueKey<String> _kEndTime =
      ValueKey<String>('plan-detail-end-time');

  /// 标签之间的分隔（回填文本切片口径）。
  static final RegExp _wordGap = RegExp(r'\s+');

  /// 网格起点兜底；`null` = 未排时段（库里与调用方都没给落位）。
  ///
  /// B95 起不再是「永远有值」：未排期条目由调用方传 `defaultStart = null`，
  /// 窗内显示「未排时段」空态，而不是凭空造一个 09:00 落位。
  late final int? _gridStart = _alignedStart();

  /// 当前开始时刻；`null` = 未排时段（用户在时间下拉里清空了时刻）。
  ///
  /// B93 起可为 `null`：`TimeField` 的清除按钮必须真的能被点，否则「未选时刻
  /// ⇒ 提醒开关禁用」这条口径在窗内永远走不到。
  late int? _start = _gridStart;

  /// 当前结束时刻；`null` = 未排时段（与 [_start] 同步为空）。
  late int? _end = _alignedEnd(_gridStart);

  /// 提醒通道当前值（B93 · B4）：初值来自调用方传入的既有 reminder 状态。
  late ReminderSelection _reminder =
      widget.initialReminder ?? ReminderSelection.none;

  /// 开始时刻的落位：库里优先，其次调用方的网格落位，都没有 ⇒ 未排时段。
  int? _alignedStart() {
    final int? raw = widget.item.plannedStart ?? widget.defaultStart;
    return raw == null ? null : alignMinuteDown(raw);
  }

  /// 结束时刻的落位；`null` = 未排时段。
  ///
  /// 没有结束落位但有开始落位 ⇒ 补一格（零长条目没有意义，与
  /// `SlotRangeDialog` 同口径）；起止都没有 ⇒ 未排时段。
  int? _alignedEnd(int? start) {
    final int? raw = widget.item.plannedEnd ?? widget.defaultEnd;
    if (raw == null) {
      return start == null ? null : start + kSlotMinutes;
    }
    final int end = alignMinuteUp(raw);
    if (start == null) {
      return end;
    }
    // 零长条目没有意义：结束不足一格时强制补一格（与 `SlotRangeDialog` 同口径）。
    return end <= start ? start + kSlotMinutes : end;
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    _note.dispose();
    super.dispose();
  }

  /// 开始时刻的下拉换了值（B93 · B4 / B95 · W2 / B96 · W2）。
  ///
  /// 清空（`null`）⇒ 未排时段：**起止同时为空**（B95：清除时刻要能表达成
  /// 「两列一起落成 NULL」），提醒随之撤销、勾选状态归零 —— 不留「已勾但无
  /// 时刻」的假象。
  ///
  /// B96 · W2：选出的开始时刻**不早于**结束时刻 ⇒ 结束顺延一格
  /// （`kSlotMinutes`）：零长 / 负长条目没有意义（与 `SlotRangeDialog` 同口径）。
  void _onStartPicked(int? minuteOfDay) {
    setState(() {
      if (minuteOfDay == null) {
        _clearTimeState();
        return;
      }
      _start = minuteOfDay;
      final int? end = _end;
      if (end == null || end <= minuteOfDay) {
        _end = _endAfterStart(minuteOfDay);
      }
    });
  }

  /// 结束时刻的下拉换了值（B96 · W2）。
  ///
  /// 选出的结束时刻**不晚于**开始时刻 ⇒ 顺延一格（与开始侧同口径）。
  ///
  /// 清空（`null`）⇒ 与旧「清除时刻」按钮**逐条等价**：起止同时为空 + 两个
  /// 提醒勾选归零。⊗ 是共用控件 `TimeField` 自带的清除图标；「清除时刻」按钮
  /// 退场后，清除能力**不许**跟着消失（保存时照旧走仓储的 `clearSchedule`）。
  void _onEndPicked(int? minuteOfDay) {
    setState(() {
      if (minuteOfDay == null) {
        _clearTimeState();
        return;
      }
      final int? start = _start;
      if (start == null) {
        // 结束选择器只在有时刻时渲染 ⇒ 这条分支只是兜底，不产生零长条目。
        _end = minuteOfDay;
        return;
      }
      _end = minuteOfDay <= start ? _endAfterStart(start) : minuteOfDay;
    });
  }

  /// 清除时刻（B96 · W2）：起止同时清空，回到未排时段。
  ///
  /// 提醒勾选同步归零 —— 「没有开始时刻就没有提醒时刻」这条口径优先。
  void _clearTimeState() {
    _start = null;
    _end = null;
    _reminder = ReminderSelection.none;
  }

  /// 开始时刻之后的第一格结束时刻（B96 · W2）。
  ///
  /// 上限 `1440`（当日 24:00）：不许越过当日边界（与既有 `_bumpEnd` /
  /// `SlotRangeDialog` 的夹取口径一致）。
  int _endAfterStart(int start) {
    final int next = start + kSlotMinutes;
    return next > 1440 ? 1440 : next;
  }

  /// 下拉要显示的时刻（B96 · W2）。
  ///
  /// `TimeField` 的小时下拉只有 0..23 ⇒ `1440`（24:00）在下拉里**表达不出来**
  /// （`DropdownButton` 的 value 不在 items 里会断言失败）。显示层因此把
  /// `1440` 夹成 `1439`（23:59）；**模型里的 1440 原样保留**（当日最后一格的
  /// 结束时刻就是 24:00），只有用户真去动下拉时才会变成 23:59。
  int? _displayMinute(int? minute) {
    if (minute == null) {
      return null;
    }
    if (minute >= 1440) {
      return 1439;
    }
    if (minute < 0) {
      return 0;
    }
    return minute;
  }

  // ---------------------------------------------------------------------------
  // Task 53 · W3：回填 section 的内联可选项（结论 / 原因 / 下一步）。
  //
  // 语义（**唯一的真源仍是回填文本框那段纯文本**）：
  //   · 标签以「空白分隔」的形式写进 `plan-detail-note`，所以「已选」= 该标签
  //     作为**整词**出现在文本里；用户在框里手打同一个词也算选中，不再另存一份
  //     状态 —— 两处状态迟早会漂。
  //   · 组内单选：点同组另一枚时先把该组其余标签从文本里摘掉，再写入新的一枚。
  //   · 再点已选的一枚 = 取消：只摘掉这一枚（连同它前面那个分隔），其余文本原样。
  //   · 组间可并存；写不进去的语义不存在（它就是文本框，`_submit` 照旧读它）。
  // ---------------------------------------------------------------------------

  /// 文本里出现过的词（按空白切）。
  Set<String> _tokens(String text) => text
      .split(_wordGap)
      .where((String s) => s.isNotEmpty)
      .toSet();

  /// 追加一个标签：不动已有文本，只在末尾补一个分隔。
  String _appendLabel(String text, String label) {
    final String head = text.trimRight();
    return head.isEmpty ? label : '$head $label';
  }

  /// 摘掉一个**整词**标签，连同一个相邻分隔，保留其余文本的原有形状。
  String _removeLabel(String text, String label) {
    final String escaped = RegExp.escape(label);
    // ① 前面有分隔（最常见）：一起摘掉。
    final RegExpMatch? lead =
        RegExp(r'\s+' + escaped + r'(?=\s|$)').firstMatch(text);
    if (lead != null) {
      return text.replaceRange(lead.start, lead.end, '');
    }
    // ② 标签在文本开头：摘掉标签 + 紧随的分隔。
    final RegExpMatch? tail = RegExp('^$escaped' r'\s+').firstMatch(text);
    if (tail != null) {
      return text.replaceRange(tail.start, tail.end, '');
    }
    // ③ 整个文本就这一个标签。
    return text.replaceFirst(label, '');
  }

  /// 芯片被点：按「组内单选 + 再点取消」的语义改写回填文本。
  ///
  /// [group] 是该组的全部标签（来自 `outcome_composer.dart` 的常量），
  /// [incoming] 是 `ChipRow` 多选态给出的「点完之后」的集合 —— 比当前少一位
  /// 就说明点的是已选项。
  void _applyChipTap(List<String> group, Set<String> incoming) {
    final Set<String> current = _tokens(_note.text);
    final Set<String> added = incoming.difference(current);
    setState(() {
      String text = _note.text;
      // 先清同组其余标签（单选语义；点已选项时这一步正好就是「取消」）。
      for (final String label in group) {
        if (!added.contains(label) && _tokens(text).contains(label)) {
          text = _removeLabel(text, label);
        }
      }
      if (added.isNotEmpty) {
        text = _appendLabel(text, added.first);
      }
      _note.text = text;
    });
  }

  /// 一组内联芯片（组标题 + `ChipRow`）。
  Widget _chipGroup(String title, Key rowKey, List<String> labels) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Set<String> picked = _tokens(_note.text).intersection(
      labels.toSet(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: TextStyle(fontSize: AppFonts.fs10, color: t.meta)),
        const SizedBox(height: SpacingTokens.xs),
        ChipRow(
          key: rowKey,
          // `multi: true` 才能「再点已选 = 取消」；单选由 `_applyChipTap` 兜。
          multi: true,
          options: <ChipOption>[
            for (final String label in labels)
              // `key` 是落库值（选中态与回填文本都按它判），`label` 是显示值。
              ChipOption(
                key: label,
                label: OutcomeComposer.displayLabel(l10n, label),
              ),
          ],
          selected: picked,
          onChanged: (Set<String> next) => _applyChipTap(labels, next),
        ),
      ],
    );
  }

  /// 回填 section 的三组可选项（用户需求 4：直接显示，不再多一跳）。
  Widget _inlinePickers() {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _chipGroup(
          l10n.domainConclusionLabel,
          _kChipOutcome,
          OutcomeComposer.outcomeLabels,
        ),
        const SizedBox(height: SpacingTokens.fine),
        _chipGroup(
          l10n.domainReasonLabel,
          _kChipReason,
          OutcomeComposer.reasonLabels,
        ),
        const SizedBox(height: SpacingTokens.fine),
        _chipGroup(
          l10n.domainNextStepLabel,
          _kChipNextStep,
          OutcomeComposer.nextStepLabels,
        ),
      ],
    );
  }

  /// 「成果 / 进展模板」：打开**既有**回填合成器，把结果串写进回填内容框。
  ///
  /// 只取 `note`、**不碰 status** —— 「完成」仍由 chip 的勾选框负责，
  /// 这里落库的是 `result_note` 一列。
  Future<void> _openTemplate() async {
    // 未来日模板按钮本就是 disabled，这里再拦一道：窗内任何路径都不该往
    // `result_note` 里写字。
    if (_future) {
      return;
    }
    // 第二层开着时收起内联可选项（同一批标签摆两层，点谁都容易落空）。
    setState(() => _composing = true);
    final SlotFillEdit? edit = await showSlotFillDialog(
      context,
      title: widget.item.title,
      initialNote: _note.text,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _composing = false;
      if (edit != null) {
        // 合成器返回的是 `[结论]…` 编码串；它就是这个文本框的值，直接覆盖。
        _note.text = edit.note;
      }
    });
  }

  Future<void> _requestDelete() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool confirmed = await showConfirmDialog(
      context,
      title: l10n.timelineDeletePlanItemTitle,
      message: l10n.timelineDeletePlanItemMessage(widget.item.title),
    );
    if (!mounted || !confirmed) {
      return;
    }
    Navigator.of(context).pop(
      PlanItemDetailResult(
        startMinute: _start,
        endMinute: _end,
        delete: true,
      ),
    );
  }

  void _submit() {
    Navigator.of(context).pop(
      PlanItemDetailResult(
        title: _title.text,
        detail: _content.text,
        // 未来日不落回填：即使控件被别处放开，这里也把值还原成库里的原值。
        resultNote: _future ? widget.item.resultNote : _note.text,
        quadrant: _quadrant,
        startMinute: _start,
        endMinute: _end,
        // 没有开始时刻就没有提醒时刻：`_onStartPicked` 已把勾选归零，这里再兜
        // 一次，杜绝「勾了却被静默丢弃」。
        notifyPc: _start != null && _reminder.notifyPc,
        notifyMobile: _start != null && _reminder.notifyMobile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    // 局部变量才能被流分析提升成非空；`_start` / `_end` 是字段，`if` 里提升不了。
    final int? startMinute = _start;
    final int? endMinute = _end;
    return AlertDialog(
      backgroundColor: t.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      title: Text(
        l10n.timelineTaskDetailTitle,
        style: TextStyle(fontSize: AppFonts.fs16, color: t.ink),
      ),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // ① 标题：可编辑（Task 46 · W2 放开；写 `plan_item.title`）。
            //    未来日同样可改 —— 预排时本来就要能修订标题。
            Text(l10n.commonTitle, style: TextStyle(fontSize: AppFonts.fs10, color: t.meta)),
            const SizedBox(height: SpacingTokens.micro),
            TextField(
              key: const ValueKey<String>('plan-detail-title'),
              controller: _title,
              style: TextStyle(fontSize: AppFonts.fs16, color: t.ink),
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppTokens.gapCard),
            // ② 内容：写 `plan_item.detail`。
            TextField(
              key: const ValueKey<String>('plan-detail-content'),
              controller: _content,
              minLines: 2,
              maxLines: 4,
              style: TextStyle(fontSize: AppFonts.fs13, color: t.ink2),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.timelineContentLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppTokens.gapCard),
            // ③ 级别：复用既有四维标记选择器（两轴各自二选一 + 清除）。
            Text(l10n.timelineLevelLabel, style: TextStyle(fontSize: AppFonts.fs10, color: t.meta)),
            const SizedBox(height: SpacingTokens.xs),
            PriorityMarkPicker(
              value: _quadrant,
              onChanged: (Quadrant? next) {
                setState(() {
                  _quadrant = next;
                });
              },
            ),
            const SizedBox(height: AppTokens.gapCard),
            // ④ 回填内容：写 `plan_item.result_note`，不改 status。
            //    未来日禁用 —— 回填是「做完了」的产物，只允许今天与过去。
            TextField(
              key: const ValueKey<String>('plan-detail-note'),
              controller: _note,
              enabled: !_future,
              minLines: 2,
              maxLines: 4,
              style: TextStyle(fontSize: AppFonts.fs13, color: t.ink2),
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.timelineBackfillContentLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            if (_future)
              Padding(
                padding: const EdgeInsets.only(top: SpacingTokens.xs),
                child: Text(
                  l10n.timelineFutureDayBackfillBlocked,
                  key: const ValueKey<String>('plan-detail-note-locked'),
                  style: TextStyle(fontSize: AppFonts.fs11_5, color: t.meta),
                ),
              ),
            // 用户需求 4：可选项就摆在回填框下面，不要多一跳。
            // 未来日不渲染（回填整体不可用）；模板层开着时收起（同一批标签
            // 摆两层既冗余，也会让 `find.text(...)` 撞车）。
            if (!_future && !_composing) ...<Widget>[
              const SizedBox(height: SpacingTokens.fine),
              _inlinePickers(),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey<String>('plan-detail-template'),
                onPressed: _future ? null : _openTemplate,
                child: Text(l10n.timelineOutcomeTemplateTitle),
              ),
            ),
            // ⑤ 起止时刻（B96 · W2）：开始 / 结束都用共用的「小时 + 分钟」下拉。
            //    「持续时间」区块（标签 + 两个 −/+ 步进行 + 「共 N 分钟」文本）
            //    与「清除时刻」按钮已退场；**清除能力由 `TimeField` 自带的 ⊗
            //    承担**（起止双空 + 两个提醒勾选归零）。
            //    B95：起止皆空 ⇒ 显示「未排时段」空态，**不回落 09:00**。
            Text(l10n.timelineStartLabel, style: TextStyle(fontSize: AppFonts.fs10, color: t.meta)),
            const SizedBox(height: SpacingTokens.xs),
            TimeField(
              key: _kStartTime,
              minuteOfDay: _displayMinute(startMinute),
              onChanged: _onStartPicked,
            ),
            if (startMinute == null)
              Padding(
                padding: const EdgeInsets.only(top: SpacingTokens.xs),
                child: Text(
                  l10n.unscheduledStripTitle,
                  key: const ValueKey<String>('plan-detail-unscheduled'),
                  style: TextStyle(fontSize: AppFonts.fs12_5, color: t.meta),
                ),
              ),
            // 结束时刻：**有开始（或有结束落位）时才渲染** —— 没有开始就没有
            // 「结束」可言；未排时段里先选开始，结束自动补一格，下拉随即出现。
            if (startMinute != null || endMinute != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.snug),
              Text(l10n.timelineEndLabel, style: TextStyle(fontSize: AppFonts.fs10, color: t.meta)),
              const SizedBox(height: SpacingTokens.xs),
              TimeField(
                key: _kEndTime,
                minuteOfDay: _displayMinute(endMinute),
                onChanged: _onEndPicked,
              ),
            ],
            const SizedBox(height: AppTokens.gapCard),
            // ⑥ 提醒（B93 · B4）：复用 B79 的勾选组件，键与文案都不另起一套。
            //    没有开始时刻就没有提醒时刻 ⇒ 禁用 + 说明（B90 口径）。
            ReminderCheckboxes(
              value: _reminder,
              enabled: startMinute != null,
              onChanged: (ReminderSelection next) {
                setState(() => _reminder = next);
              },
            ),
            const SizedBox(height: AppTokens.gapCard),
            // ⑦ 删除：独立入口，二次确认后由调用方软删。
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey<String>('plan-detail-delete'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _requestDelete,
                child: Text(l10n.commonDelete),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('plan-detail-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          key: const ValueKey<String>('plan-detail-save'),
          onPressed: _submit,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}