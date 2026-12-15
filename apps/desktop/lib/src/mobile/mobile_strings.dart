// =============================================================================
// 移动端新增文案（B58 W1）
// =============================================================================
// 为什么放在这里、而不是 `l10n/parts/*.dart`：
//
//  本项目的 l10n 不是 arb / `flutter gen-l10n`，而是「一个抽象类 + zh/en 两个
//  mixin」手写在 `lib/src/l10n/parts/` 的 13 个分片里。B58 W1+W2 的写集
//  （`docs/b58-w12-brief.md` §1）**不含** `l10n/`，所以本轮只能复用已有 key；
//  移动端确实需要的新文案集中在这个文件里，按 `AppLocalizations.language`
//  各给一份中/英字面量。
//
//  这是派工书 §3.4 明确允许的偏离，已在交付报告里登记。后续棒次若把
//  `l10n/parts/mobile.dart` 纳入写集，把这些 getter 原样搬过去即可 —— 名字
//  已经统一用 `mobile` 前缀，搬走时调用点一行不用改。
// =============================================================================

import '../l10n/app_localizations.dart';

/// 移动端（Android / iOS）专用文案。
extension MobileStrings on AppLocalizations {
  bool get _en => language == AppLanguage.en;

  // --- 底部导航 -------------------------------------------------------------

  /// 「今日概览」tab。
  String get mobileNavToday => _en ? 'Today' : '今日';

  /// 「记录」tab。
  String get mobileNavRecords => _en ? 'Records' : '记录';

  /// 「快速记一条」tab。
  String get mobileNavCapture => _en ? 'Add' : '记一条';

  // --- 通用 -----------------------------------------------------------------

  /// 数据目录标题（诊断信息，只在没有数据库容器的降级界面出现）。
  String get mobileDataDirLabel => _en ? 'Data directory' : '数据目录';

  /// 没有数据库容器时的说明。
  String get mobileOfflineNotice =>
      _en ? 'Data is not connected in this preview.' : '当前是预览：数据未连接。';

  /// 加载中。
  String get mobileLoading => _en ? 'Loading…' : '加载中…';

  /// 加载失败（带原因）。
  String mobileLoadFailed(String error) =>
      _en ? 'Failed to load: $error' : '加载失败：$error';

  /// 下拉刷新提示。
  String get mobilePullToRefresh => _en ? 'Pull to refresh' : '下拉刷新';

  // --- 今日概览 -------------------------------------------------------------

  /// 今日概览标题。
  String get mobileTodayTitle => _en ? 'Today at a glance' : '今日概览';

  /// 「今日条目」统计标签。
  String get mobileStatEntries => _en ? 'Entries today' : '今日条目';

  /// 「已完成」统计标签。
  String get mobileStatDone => _en ? 'Completed' : '已完成';

  /// 「习惯打卡」统计标签。
  String get mobileStatHabits => _en ? 'Habit check-ins' : '习惯打卡';

  /// 习惯打卡计数文案。
  String mobileHabitCount(int done, int total) => '$done / $total';

  /// 「最近条目」小节标题。
  String get mobileRecentTitle => _en ? 'Recent entries' : '最近条目';

  /// 今日没有任何条目。
  String get mobileTodayEmpty =>
      _en ? 'Nothing today yet — tap Add to write the first one.' : '今天还没有条目 —— 去「记一条」写第一条。';

  /// 「今日习惯」小节标题。
  String get mobileHabitTitle => _en ? 'Habits' : '今日习惯';

  /// 今日没有排程习惯。
  String get mobileHabitEmpty =>
      _en ? 'No habits scheduled today' : '今天没有排程习惯';

  /// 习惯打卡失败（带原因）。
  String mobileCheckinFailed(String error) =>
      _en ? 'Check-in failed: $error' : '打卡失败：$error';

  /// 习惯已打卡（用于提示）。
  String mobileCheckedIn(String name) => _en ? 'Checked in: $name' : '已打卡：$name';

  // --- 记录 -----------------------------------------------------------------

  /// 记录页标题。
  String get mobileRecordsTitle => _en ? 'Records' : '记录';

  /// 记录页副标题（说明数据窗口）。
  String get mobileRecordsSubtitle =>
      _en ? 'Entries from the last 30 days' : '近 30 天的真实条目';

  /// 记录页空态：窗口内一条都没有。
  String get mobileRecordsEmpty =>
      _en ? 'No entries in the last 30 days' : '近 30 天还没有条目';

  /// 搜索框提示。
  String get mobileRecordsSearchHint =>
      _en ? 'Search title or note' : '搜索标题或备注';

  /// 清除搜索按钮的语义标签。
  String get mobileRecordsSearchClear => _en ? 'Clear search' : '清除搜索';

  /// 记录页搜索框的无障碍标签（B60 T2）。
  ///
  /// 与 [mobileRecordsSearchHint] 刻意分开：hint 是输入提示，语义标签是读屏
  /// 软件报出的控件名；两者文案不同，测试才能分辨「标签真的挂上去了」。
  String get mobileRecordsSearchLabel => _en ? 'Search records' : '搜索记录';

  /// 记录页空态：有记录，但搜索 / 筛选没有匹配。
  ///
  /// 与 [mobileRecordsEmpty] 分开，是因为「本来就没有」和「被条件挡掉了」
  /// 对用户是两种完全不同的处境：前者该去记一条，后者该清条件。
  String get mobileRecordsNoMatch => _en
      ? 'No entries match the current search and filter'
      : '当前搜索 / 筛选没有匹配的记录';

  /// 状态筛选：全部。
  String get mobileFilterAll => _en ? 'All' : '全部';

  /// 状态筛选：待办（`PlanStatus.pending`）。
  String get mobileFilterPending => _en ? 'Pending' : '待办';

  /// 状态筛选：已完成（`PlanStatus.done`）。
  String get mobileFilterDone => _en ? 'Done' : '已完成';

  /// 状态筛选：已取消（`PlanStatus.cancelled`）。
  ///
  /// 文案必须与 [mobileStatusLabel] 的 `cancelled` 分支逐字相同：用户在今日页
  /// 看到「已取消」，到记录页筛选里必须能找到同名选项。
  String get mobileFilterDropped => _en ? 'Cancelled' : '已取消';

  // --- 条目详情 -------------------------------------------------------------

  /// 详情弹层标题。
  String get mobileEntrySheetTitle => _en ? 'Entry details' : '条目详情';

  /// 记录页「新增」入口（复用详情弹层的新增模式）。
  String get mobileEntryNew => _en ? 'New' : '新增';

  /// 新增模式下的弹层标题。
  String get mobileEntryNewTitle => _en ? 'New entry' : '新增条目';

  /// 标题输入框。
  String get mobileEntryTitleLabel => _en ? 'Title' : '标题';

  /// 备注输入框。
  String get mobileEntryDetailLabel => _en ? 'Note' : '备注';

  /// 保存按钮。
  String get mobileEntrySave => _en ? 'Save' : '保存';

  /// 标记完成。
  String get mobileEntryMarkDone => _en ? 'Mark done' : '标记完成';

  /// 标记已取消（`PlanStatus.cancelled`）。
  String get mobileEntryMarkDropped => _en ? 'Mark cancelled' : '标记已取消';

  /// 删除按钮。
  String get mobileEntryDelete => _en ? 'Delete' : '删除';

  /// 删除二次确认标题。
  String get mobileEntryDeleteTitle => _en ? 'Delete this entry?' : '删除这条记录？';

  /// 删除二次确认正文。
  String get mobileEntryDeleteBody => _en
      ? 'It will disappear from lists and will not count in stats.'
      : '删除后不会出现在列表里，也不参与统计。';

  /// 二次确认的取消。
  String get mobileEntryCancel => _en ? 'Cancel' : '取消';

  /// 删除成功提示。
  String get mobileEntryDeleted => _en ? 'Deleted' : '已删除';

  /// 标记状态成功提示（`label` 用当前状态文案）。
  String mobileEntryMarked(String label) =>
      _en ? 'Marked as $label' : '已标记为$label';

  /// 保存失败（带原因）。
  String mobileEntrySaveFailed(String error) =>
      _en ? 'Save failed: $error' : '保存失败：$error';

  /// 状态更新失败（带原因）。
  String mobileEntryStatusFailed(String error) =>
      _en ? 'Status update failed: $error' : '状态更新失败：$error';

  /// 删除失败（带原因）。
  String mobileEntryDeleteFailed(String error) =>
      _en ? 'Delete failed: $error' : '删除失败：$error';

  // --- 快速记一条 -----------------------------------------------------------

  /// 快速记录页标题。
  String get mobileCaptureTitle => _en ? 'Write one entry' : '快速记一条';

  /// 快速记录页副标题。
  String get mobileCaptureSubtitle => _en
      ? 'Saved straight to the database, then read back.'
      : '直接写进数据库，写完立刻回读。';

  /// 标题输入框。
  String get mobileCaptureHint => _en ? 'Title' : '标题';

  /// 内容输入框。
  String get mobileCaptureDetailHint => _en ? 'Detail (optional)' : '内容（可选）';

  /// 保存按钮。
  String get mobileCaptureSave => _en ? 'Save' : '记下';

  /// 保存中。
  String get mobileCaptureSaving => _en ? 'Saving…' : '正在写入…';

  /// 保存成功。
  String get mobileCaptureSaved => _en ? 'Saved' : '已记下';

  /// 标题为空。
  String get mobileCaptureEmptyTitle => _en ? 'Title is required' : '标题不能为空';

  /// 写入失败（带原因）。
  String mobileCaptureFailed(String error) =>
      _en ? 'Save failed: $error' : '写入失败：$error';

  /// 回读成功（证明「写进去了、又读回来了」）。
  String mobileCaptureReadBack(String title) =>
      _en ? 'Read back from DB: $title' : '已从数据库回读：$title';

  // --- 习惯管理（B61 T1） ----------------------------------------------------

  /// 今日页习惯小节的「管理习惯」入口。
  ///
  /// 刻意与 [mobileHabitManagerTitle]（弹层标题「习惯管理」）用不同字面量：
  /// 两者同字会让「弹层真的开了」在测试里无法分辨。
  String get mobileHabitManage => _en ? 'Manage' : '管理习惯';

  /// 习惯管理弹层标题。
  String get mobileHabitManagerTitle => _en ? 'Manage habits' : '习惯管理';

  /// 新增习惯按钮。
  String get mobileHabitNew => _en ? 'Add habit' : '新增习惯';

  /// 编辑某条习惯的按钮。
  String get mobileHabitEdit => _en ? 'Edit' : '编辑';

  /// 名称输入框。
  String get mobileHabitNameLabel => _en ? 'Name' : '名称';

  /// 说明输入框。
  String get mobileHabitDescriptionLabel =>
      _en ? 'Note (optional)' : '说明（可选）';

  /// 频率小节标题。
  String get mobileHabitFrequencyLabel => _en ? 'Frequency' : '频率';

  /// 次数输入框。
  String get mobileHabitTimesLabel => _en ? 'Times' : '次数';

  /// 频率单位：每天。
  String get mobileHabitUnitDay => _en ? 'Day' : '每天';

  /// 频率单位：每周。
  String get mobileHabitUnitWeek => _en ? 'Week' : '每周';

  /// 频率单位：每月。
  String get mobileHabitUnitMonth => _en ? 'Month' : '每月';

  /// 保存按钮。
  String get mobileHabitSave => _en ? 'Save' : '保存';

  /// 返回习惯列表。
  String get mobileHabitBack => _en ? 'Back to list' : '返回列表';

  /// 归档按钮。
  String get mobileHabitArchive => _en ? 'Archive' : '归档';

  /// 归档成功提示。
  String mobileHabitArchived(String name) =>
      _en ? 'Archived: $name' : '已归档：$name';

  /// 保存成功提示。
  String mobileHabitSaved(String name) => _en ? 'Saved: $name' : '已保存：$name';

  /// 名称为空：界面必须挡住，不写库。
  String get mobileHabitNameEmpty => _en ? 'Name is required' : '习惯名称不能为空';

  /// 只给频率单位不给次数：仓储的成对校验会拒，界面先挡。
  String get mobileHabitFrequencyIncomplete =>
      _en ? 'Frequency needs a count as well' : '选择了频率就必须填次数';

  /// 次数越界（上限按单位区分：天 24 / 周 7 / 月 31）。
  String mobileHabitTimesInvalid(int max) => _en
      ? 'Times must be an integer between 1 and $max'
      : '次数必须是 1 到 $max 之间的整数';

  /// 只给次数不给单位：同样挡在界面。
  String get mobileHabitUnitRequired =>
      _en ? 'Pick a frequency unit for the count' : '填了次数就必须选频率单位';

  /// 管理列表空态。
  String get mobileHabitManagerEmpty =>
      _en ? 'No habits yet — tap Add habit' : '还没有习惯 —— 点「新增习惯」建第一条';

  /// 保存习惯失败（带原因）。
  String mobileHabitSaveFailed(String error) =>
      _en ? 'Save habit failed: $error' : '保存习惯失败：$error';

  /// 归档失败（带原因）。
  String mobileHabitArchiveFailed(String error) =>
      _en ? 'Archive failed: $error' : '归档失败：$error';

  // --- 记录页自定义区间（B61 T2） --------------------------------------------

  /// 打开区间弹层的按钮。
  String get mobileRecordsRange => _en ? 'Range' : '区间';

  /// 区间弹层标题。
  String get mobileRecordsRangeTitle => _en ? 'Custom range' : '自定义区间';

  /// 开始日期输入框。
  String get mobileRecordsRangeStartLabel =>
      _en ? 'Start (YYYY-MM-DD)' : '开始日期（YYYY-MM-DD）';

  /// 结束日期输入框。
  String get mobileRecordsRangeEndLabel =>
      _en ? 'End (YYYY-MM-DD)' : '结束日期（YYYY-MM-DD）';

  /// 应用区间。
  String get mobileRecordsRangeApply => _en ? 'Apply' : '应用';

  /// 恢复默认近 30 天。
  String get mobileRecordsRangeReset =>
      _en ? 'Reset to last 30 days' : '恢复近 30 天';

  /// 预设 chip 文案（`days` = 含今天在内的天数）。
  String mobileRecordsRangePreset(int days) =>
      _en ? 'Last $days days' : '近 $days 天';

  /// 自定义区间生效后的副标题。
  String mobileRecordsRangeSubtitle(String start, String end) =>
      _en ? 'Entries from $start to $end' : '$start 至 $end 的条目';

  /// 自定义区间内没有条目。
  String mobileRecordsRangeEmpty(String start, String end) => _en
      ? 'No entries from $start to $end'
      : '$start 至 $end 没有条目';

  /// 起点晚于终点：不写状态、不关弹层。
  String get mobileRecordsRangeInvalidOrder => _en
      ? 'Start date cannot be later than end date'
      : '区间的开始日期不能晚于结束日期';

  /// 日期格式不合法。
  String get mobileRecordsRangeInvalidDate =>
      _en ? 'Dates must be YYYY-MM-DD' : '日期必须是 YYYY-MM-DD 格式';

  // --- 条目状态 -------------------------------------------------------------

  /// 计划条目状态文案（`PlanStatus.name` → 文案）。
  String mobileStatusLabel(String status) => switch (status) {
        'done' => _en ? 'Done' : '已完成',
        'cancelled' => _en ? 'Cancelled' : '已取消',
        'deferred' => _en ? 'Deferred' : '已顺延',
        _ => _en ? 'Pending' : '待办',
      };

  // --- 今日时间轴（B63 W1） --------------------------------------------------

  /// 时间轴小节标题。
  String get mobileTimelineTitle => _en ? 'Day timeline' : '今日时间轴';

  /// 时间轴副标题：手势说明。
  String get mobileTimelineHint => _en
      ? 'Tap a free slot to add · tap an entry for details · long-press to '
          'complete or move'
      : '点空时段新建 · 点条目看详情 · 长按回填完成或改时间';

  /// 新建弹层标题（带时段）。
  String mobileTimelineCreateTitle(String range) =>
      _en ? 'New entry · $range' : '新建条目 · $range';

  /// 过去时段（回填）提示。
  String get mobileTimelineBackfillNote => _en
      ? 'Past slot: written as a backfill and marked done'
      : '过去时段：按回填写入并标记为已完成';

  /// 未来时段（预排）提示。
  String get mobileTimelinePlannedNote => _en
      ? 'Future slot: scheduled only, stays pending until due'
      : '未来时段：仅预排，未到点前保持待办';

  /// 长按操作单：标记完成。
  String get mobileTimelineActionComplete => _en ? 'Mark done' : '标记完成';

  /// 长按操作单：改时间。
  String get mobileTimelineActionMove => _en ? 'Move to…' : '调整时间…';

  /// 长按操作单：打开详情。
  String get mobileTimelineActionDetail => _en ? 'Details' : '打开详情';

  /// 长按操作单：取消。
  String get mobileTimelineActionCancel => _en ? 'Cancel' : '取消';

  /// 标记完成失败（带原因）。
  String mobileTimelineCompleteFailed(String error) =>
      _en ? 'Mark done failed: $error' : '标记完成失败：$error';

  /// 改时间成功（带新起点）。
  String mobileTimelineMoved(String start) =>
      _en ? 'Moved to $start' : '已改到 $start';

  /// 改时间失败（带原因）。
  String mobileTimelineMoveFailed(String error) =>
      _en ? 'Move failed: $error' : '改时间失败：$error';

  // --- 底栏新增项（B63 W2） -------------------------------------------------

  /// 底栏第 4 项：待办池。
  String get mobileNavTodo => _en ? 'To-do' : '待办';

  /// 底栏第 5 项：更多。
  String get mobileNavMore => _en ? 'More' : '更多';

  // --- 待办池（B63 W2 · A） --------------------------------------------------

  /// 待办页标题。
  String get mobileTodoTitle => _en ? 'To-do pool' : '待办池';

  /// 待办页副标题。
  String get mobileTodoSubtitle => _en
      ? 'Collect first, schedule later'
      : '先收集，再安排';

  /// 新建待办按钮。
  String get mobileTodoNew => _en ? 'New to-do' : '新建待办';

  /// 空态。
  String get mobileTodoEmpty =>
      _en ? 'Nothing here yet. Add your first to-do.' : '这里还空着，新建一条待办开始。';

  /// 汇总行（未完成 / 已完成条数）。
  String mobileTodoSummary(int open, int done) =>
      _en ? '$open open · $done done' : '$open 条未完成 · $done 条已完成';

  /// 「显示已完成」开关。
  String get mobileTodoShowDone => _en ? 'Show completed' : '显示已完成';

  /// 新建弹层标题。
  String get mobileTodoCreateTitle => _en ? 'New to-do' : '新建待办';

  /// 详情弹层标题。
  String get mobileTodoDetailTitle => _en ? 'To-do details' : '待办详情';

  /// 标题字段。
  String get mobileTodoFieldTitle => _en ? 'Title' : '标题';

  /// 预估分钟字段。
  String get mobileTodoFieldEstimate =>
      _en ? 'Estimate (minutes)' : '预估时长（分钟）';

  /// 到期日字段。
  String get mobileTodoFieldDue =>
      _en ? 'Due (YYYY-MM-DD)' : '到期日（YYYY-MM-DD）';

  /// 象限字段。
  String get mobileTodoFieldQuadrant => _en ? 'Quadrant' : '四象限';

  /// 「同时捞入今日」开关。
  String get mobileTodoPullToday =>
      _en ? 'Also pull into today' : '同时捞入今日';

  /// 保存按钮。
  String get mobileTodoSave => _en ? 'Save' : '保存';

  /// 取消按钮。
  String get mobileTodoCancel => _en ? 'Cancel' : '取消';

  /// 标题为空。
  String get mobileTodoTitleRequired => _en ? 'Title is required' : '标题不能为空';

  /// 预估时长非法。
  String get mobileTodoEstimateInvalid =>
      _en ? 'Estimate must be 0-1440 minutes' : '预估时长必须是 0-1440 分钟';

  /// 到期日非法。
  String get mobileTodoDueInvalid =>
      _en ? 'Due date must be YYYY-MM-DD' : '到期日必须是 YYYY-MM-DD 格式';

  /// 保存失败（带原因）。
  String mobileTodoSaveFailed(String error) =>
      _en ? 'Save failed: $error' : '保存失败：$error';

  /// 新建成功。
  String get mobileTodoCreated => _en ? 'To-do added' : '已加入待办池';

  /// 四象限文案（`Quadrant.code` → 文案；未知值原样回显）。
  String mobileQuadrantLabel(String code) => switch (code) {
        'Q1' => _en ? 'Q1 Urgent & important' : 'Q1 重要且紧急',
        'Q2' => _en ? 'Q2 Important, not urgent' : 'Q2 重要不紧急',
        'Q3' => _en ? 'Q3 Urgent, not important' : 'Q3 紧急不重要',
        'Q4' => _en ? 'Q4 Neither' : 'Q4 不重要不紧急',
        _ => code,
      };

  /// 待办状态文案（`TodoStatus.code` → 文案）。
  String mobileTodoStatusLabel(String status) => switch (status) {
        'done' => _en ? 'Done' : '已完成',
        'cancelled' => _en ? 'Cancelled' : '已取消',
        'archived' => _en ? 'Archived' : '已归档',
        _ => _en ? 'Open' : '待办',
      };

  /// 详情行标签：状态。
  String get mobileTodoLabelStatus => _en ? 'Status' : '状态';

  /// 详情行标签：创建时间。
  String get mobileTodoLabelCreated => _en ? 'Created' : '创建于';

  /// 详情行标签：到期日。
  String get mobileTodoLabelDue => _en ? 'Due' : '到期';

  /// 详情行标签：预估时长。
  String get mobileTodoLabelEstimate => _en ? 'Estimate' : '预估';

  /// 详情行标签：四象限。
  String get mobileTodoLabelQuadrant => _en ? 'Quadrant' : '四象限';

  /// 未填占位。
  String get mobileTodoNotSet => _en ? 'Not set' : '未设置';

  /// 分钟数展示。
  String mobileTodoMinutes(int minutes) =>
      _en ? '$minutes min' : '$minutes 分钟';

  /// 操作：标记完成。
  String get mobileTodoActionDone => _en ? 'Mark done' : '标记完成';

  /// 操作：撤销完成。
  String get mobileTodoActionUndone => _en ? 'Mark not done' : '撤销完成';

  /// 操作：捞入今日。
  String get mobileTodoActionPlan => _en ? 'Pull into today' : '捞入今日';

  /// 操作：删除。
  String get mobileTodoActionDelete => _en ? 'Delete' : '删除';

  /// 操作：打开详情。
  String get mobileTodoActionDetail => _en ? 'Details' : '打开详情';

  /// 删除确认标题。
  String get mobileTodoDeleteTitle =>
      _en ? 'Delete this to-do?' : '删除这条待办？';

  /// 删除确认正文（带标题）。
  String mobileTodoDeleteBody(String title) => _en
      ? '"$title" will be removed from the pool (soft delete).'
      : '「$title」将从待办池移除（软删除，可同步恢复）。';

  /// 删除确认按钮。
  String get mobileTodoDeleteConfirm => _en ? 'Delete' : '删除';

  /// 勾选 / 撤销完成失败（带原因）。
  String mobileTodoToggleFailed(String error) =>
      _en ? 'Update failed: $error' : '更新失败：$error';

  /// 捞入今日成功（带日期）。
  String mobileTodoPlanned(String date) =>
      _en ? 'Pulled into $date' : '已捞入 $date';

  /// 捞入今日失败（带原因）。
  String mobileTodoPlanFailed(String error) =>
      _en ? 'Pull failed: $error' : '捞入失败：$error';

  /// 删除成功。
  String get mobileTodoDeleted => _en ? 'Deleted' : '已删除';

  /// 删除失败（带原因）。
  String mobileTodoDeleteFailed(String error) =>
      _en ? 'Delete failed: $error' : '删除失败：$error';

  // --- 循环任务 / 更多页（B63 W2 · B） ---------------------------------------

  /// 更多页标题。
  String get mobileMoreTitle => _en ? 'More' : '更多';

  /// 更多页副标题。
  String get mobileMoreSubtitle => _en
      ? 'Recurring plans and secondary screens'
      : '循环计划与其他次要入口';

  /// 循环任务小节标题。
  String get mobileRecurringTitle => _en ? 'Recurring plans' : '循环任务';

  /// 循环任务小节副标题。
  String get mobileRecurringSubtitle => _en
      ? 'Rules materialize into the day plan automatically'
      : '规则会按星期自动物化到当天计划';

  /// 新建循环规则按钮。
  String get mobileRecurringNew => _en ? 'New rule' : '新建循环规则';

  /// 空态。
  String get mobileRecurringEmpty =>
      _en ? 'No recurring rules yet.' : '还没有循环规则。';

  /// 新建弹层标题。
  String get mobileRecurringCreateTitle =>
      _en ? 'New recurring rule' : '新建循环规则';

  /// 标题字段。
  String get mobileRecurringFieldTitle => _en ? 'Title' : '标题';

  /// 备注字段。
  String get mobileRecurringFieldNote =>
      _en ? 'Note (optional)' : '备注（可选）';

  /// 起始时刻字段。
  String get mobileRecurringFieldStart =>
      _en ? 'Start (HH:mm)' : '起始时刻（HH:mm）';

  /// 时长字段。
  String get mobileRecurringFieldDuration =>
      _en ? 'Duration (minutes)' : '时长（分钟）';

  /// 重复星期字段。
  String get mobileRecurringFieldWeekdays => _en ? 'Repeat on' : '重复星期';

  /// 保存规则按钮。
  String get mobileRecurringSave => _en ? 'Save rule' : '保存规则';

  /// 取消按钮。
  String get mobileRecurringCancel => _en ? 'Cancel' : '取消';

  /// 标题为空。
  String get mobileRecurringTitleRequired =>
      _en ? 'Title is required' : '标题不能为空';

  /// 起始时刻非法。
  String get mobileRecurringStartInvalid => _en
      ? 'Start must be HH:mm (00:00-23:59)'
      : '起始时刻必须是 HH:mm（00:00-23:59）';

  /// 时长非法。
  String get mobileRecurringDurationInvalid =>
      _en ? 'Duration must be 1-1440 minutes' : '时长必须是 1-1440 分钟';

  /// 一个星期都没选。
  String get mobileRecurringWeekdaysRequired =>
      _en ? 'Pick at least one weekday' : '至少要选一个星期';

  /// 保存失败（带原因）。
  String mobileRecurringSaveFailed(String error) =>
      _en ? 'Save failed: $error' : '保存失败：$error';

  /// 保存成功。
  String get mobileRecurringCreated => _en ? 'Rule saved' : '规则已保存';

  /// 自动并入创建日星期（带星期名）。
  String mobileRecurringMergedWeekday(String weekday) => _en
      ? 'Added $weekday so the rule starts today'
      : '已自动并入$weekday，保证今天就能生效';

  /// 起始时刻被夹到最早可排时刻（带时刻）。
  String mobileRecurringTimeClamped(String time) =>
      _en ? 'Start clamped to $time' : '起始时刻已夹到 $time';

  /// 规则启用中。
  String get mobileRecurringActive => _en ? 'Active' : '启用中';

  /// 规则已停用。
  String get mobileRecurringPaused => _en ? 'Paused' : '已停用';

  /// 启停失败（带原因）。
  String mobileRecurringToggleFailed(String error) =>
      _en ? 'Update failed: $error' : '更新失败：$error';

  /// 每天。
  String get mobileRecurringEveryday => _en ? 'Every day' : '每天';

  /// 工作日。
  String get mobileRecurringWorkdays => _en ? 'Weekdays' : '工作日';

  /// 周末。
  String get mobileRecurringWeekend => _en ? 'Weekends' : '周末';

  /// 分钟数展示（循环规则时长）。
  String mobileRecurringDurationSummary(int minutes) =>
      _en ? '$minutes min' : '$minutes 分钟';

  /// 星期名（ISO 1..7）。
  String mobileWeekdayName(int isoWeekday) => switch (isoWeekday) {
        1 => _en ? 'Monday' : '周一',
        2 => _en ? 'Tuesday' : '周二',
        3 => _en ? 'Wednesday' : '周三',
        4 => _en ? 'Thursday' : '周四',
        5 => _en ? 'Friday' : '周五',
        6 => _en ? 'Saturday' : '周六',
        _ => _en ? 'Sunday' : '周日',
      };

  /// 星期短名（星期 chip 用，ISO 1..7）。
  String mobileWeekdayShort(int isoWeekday) => switch (isoWeekday) {
        1 => _en ? 'M' : '一',
        2 => _en ? 'T' : '二',
        3 => _en ? 'W' : '三',
        4 => _en ? 'Th' : '四',
        5 => _en ? 'F' : '五',
        6 => _en ? 'Sa' : '六',
        _ => _en ? 'Su' : '日',
      };

  // --- 习惯页 / 学习页（B63 W3 · 底栏改版） ---------------------------------

  /// 底栏：习惯。
  String get mobileNavHabits => _en ? 'Habits' : '习惯';

  /// 底栏：学习。
  String get mobileNavLearning => _en ? 'Learning' : '学习';

  /// 习惯页标题（刻意与今日页的「今日习惯」区分开，避免两页在
  /// `IndexedStack` 里同时挂着时文案撞车）。
  String get mobileHabitsTitle => _en ? 'Habit check-ins' : '习惯打卡';

  /// 习惯页副标题。
  String get mobileHabitsSubtitle =>
      _en ? 'Tick a habit to write today\'s check-in' : '勾选即写入今天的打卡';

  /// 习惯页统计（已打卡 / 今日排程）。
  String mobileHabitsSummary(int done, int total) =>
      _en ? '$done of $total checked in' : '已打卡 $done / $total';

  /// 习惯行：计数型进度（当前 / 目标 + 单位）。
  String mobileHabitsCountValue(String current, String target, String unit) =>
      '$current/$target $unit';

  /// 习惯行：今天已打卡。
  String get mobileHabitsChecked => _en ? 'Checked in' : '已打卡';

  /// 习惯行：今天未打卡。
  String get mobileHabitsUnchecked => _en ? 'Not yet' : '未打卡';

  /// 学习页标题。
  String get mobileLearningTitle => _en ? 'Learning' : '学习';

  /// 学习页副标题（v1 只读概览）。
  String get mobileLearningSubtitle => _en
      ? 'Read-only overview of active plans and this week'
      : '生效中的计划与本周概览（只读）';

  /// 学习页统计：本周学习。
  String get mobileLearningWeekLabel => _en ? 'This week' : '本周学习';

  /// 学习页统计：今日安排。
  String get mobileLearningTodayLabel => _en ? 'Today' : '今日安排';

  /// 分钟数值。
  String mobileLearningMinutesValue(int minutes) =>
      _en ? '$minutes min' : '$minutes 分钟';

  /// 条数数值。
  String mobileLearningCountValue(int count) => _en ? '$count' : '$count 条';

  /// 学习计划小节标题。
  String get mobileLearningPlansTitle => _en ? 'Active plans' : '学习计划';

  /// 空态。
  String get mobileLearningEmpty =>
      _en ? 'No active learning plans yet.' : '还没有生效中的学习计划。';

  /// 计划卡：材料份数。
  String mobileLearningMaterialCount(int count) =>
      _en ? '$count material(s)' : '材料 $count 份';

  /// 计划卡：分节进度。
  String mobileLearningProgress(int done, int total) =>
      _en ? '$done/$total sections' : '已学 $done/$total 节';

  /// 计划卡：本周学过。
  String get mobileLearningDoneThisWeek =>
      _en ? 'Studied this week' : '本周已学';

  /// 计划卡：本周没学。
  String get mobileLearningNotDoneThisWeek =>
      _en ? 'Not studied this week' : '本周未学';

  /// 明细弹层：小节标题。
  String get mobileLearningSectionsTitle => _en ? 'Sections' : '分节进度';

  /// 明细弹层：没有分节。
  String get mobileLearningNoSections =>
      _en ? 'This material has no sections yet.' : '这份材料还没有分节。';

  /// 分节：已学。
  String get mobileLearningSectionDone => _en ? 'Done' : '已学';

  /// 分节：未学。
  String get mobileLearningSectionTodo => _en ? 'To learn' : '未学';

  /// 关闭按钮。
  String get mobileLearningClose => _en ? 'Close' : '关闭';

  // --- 学习页交互（W4 · A 段六项） -------------------------------------------

  /// 学习页：新建资料入口。
  String get mobileLearningNewMaterial => _en ? 'New material' : '新建资料';

  /// 学习页：收藏小节标题。
  String get mobileLearningFavoritesTitle => _en ? 'Favorites' : '收藏';

  /// 学习页：已下载小节标题。
  String get mobileLearningDownloadedTitle => _en ? 'Downloaded' : '已下载';

  /// 学习页：收藏为空。
  String get mobileLearningFavoritesEmpty =>
      _en ? 'No favorites yet.' : '还没有收藏的资料。';

  /// 学习页：已下载为空。
  String get mobileLearningDownloadedEmpty =>
      _en ? 'Nothing downloaded yet.' : '还没有下载的资料。';

  /// 收藏按钮。
  String get mobileLearningFavoriteAction => _en ? 'Favorite' : '收藏';

  /// 取消收藏按钮。
  String get mobileLearningUnfavoriteAction => _en ? 'Unfavorite' : '取消收藏';

  /// 下载按钮。
  String get mobileLearningDownloadAction => _en ? 'Download' : '下载';

  /// 删除下载按钮。
  String get mobileLearningDeleteDownloadAction =>
      _en ? 'Delete download' : '删除下载';

  /// 回填按钮。
  String get mobileLearningBackfillAction => _en ? 'Backfill' : '回填';

  /// 开始学习按钮。
  String get mobileLearningStartAction => _en ? 'Start' : '开始学习';

  /// 停止并记录按钮。
  String get mobileLearningStopAction => _en ? 'Stop and save' : '停止并记录';

  /// 阅读按钮。
  String get mobileLearningReadAction => _en ? 'Read' : '读正文';

  /// 阅读器标题。
  String get mobileLearningReaderTitle => _en ? 'Reader' : '正文';

  /// 阅读器：这份资料没有正文来源。
  String get mobileLearningReaderNoBody =>
      _en ? 'This material has no local text file yet.'
          : '这份资料还没有本地正文文件。';

  /// 阅读器：提示可以下载。
  String get mobileLearningReaderDownloadHint =>
      _en ? 'Download the material to read its text here.'
          : '下载该资料后即可在此阅读正文。';

  /// 阅读器：摘要标签。
  String get mobileLearningReaderSummaryLabel => _en ? 'Summary' : '摘要';

  /// 阅读器：来源标签。
  String get mobileLearningReaderSourceLabel => _en ? 'Source' : '来源';

  /// 阅读器：本节标题未在正文里找到。
  String get mobileLearningReaderSectionMissing =>
      _en ? 'Section title not found in the text; the whole document is shown below.'
          : '正文里没有找到本节标题，下面显示全文。';

  /// 下载中。
  String get mobileLearningDownloading => _en ? 'Downloading...' : '下载中…';

  /// 下载结果（含本地路径与字节数）。
  String mobileLearningDownloadedInfo(String path, int bytes) =>
      _en ? '$path ($bytes bytes)' : '$path（$bytes 字节）';

  /// 下载失败。
  String mobileLearningDownloadFailed(String reason) =>
      _en ? 'Download failed: $reason' : '下载失败：$reason';

  /// 新建资料：标题标签。
  String get mobileLearningMaterialTitleLabel => _en ? 'Title' : '资料标题';

  /// 新建资料：分类标签。
  String get mobileLearningCategoryLabel => _en ? 'Category' : '分类';

  /// 新建资料：来源 URL 标签。
  String get mobileLearningSourceUrlLabel => _en ? 'Source URL' : '来源 URL';

  /// 新建资料：分节标签。
  String get mobileLearningSectionsLabel => _en ? 'Sections' : '分节';

  /// 新建资料：分节标题标签。
  String get mobileLearningSectionTitleLabel => _en ? 'Section title' : '分节标题';

  /// 新建资料：分钟标签。
  String get mobileLearningMinutesLabel => _en ? 'Minutes' : '分钟';

  /// 新建资料：加一节。
  String get mobileLearningAddSectionAction => _en ? 'Add section' : '加一节';

  /// 新建资料：删掉这节。
  String get mobileLearningRemoveSectionAction => _en ? 'Remove' : '删掉这节';

  /// 新建资料：每天分钟。
  String get mobileLearningDailyMinutesLabel =>
      _en ? 'Minutes per day' : '每天学习分钟';

  /// 新建资料：学习日。
  String get mobileLearningWeekdaysLabel => _en ? 'Study days' : '学习日';

  /// 新建资料：开始日期。
  String get mobileLearningStartDateLabel => _en ? 'Start date' : '开始日期';

  /// 保存按钮。
  String get mobileLearningSaveAction => _en ? 'Save' : '保存';

  /// 取消按钮。
  String get mobileLearningCancelAction => _en ? 'Cancel' : '取消';

  /// 新建资料成功。
  String mobileLearningMaterialSaved(String title) =>
      _en ? 'Saved: $title' : '已保存：$title';

  /// 回填：日期标签。
  String get mobileLearningDateLabel => _en ? 'Date' : '日期';

  /// 回填：分节标签。
  String get mobileLearningPickSectionLabel => _en ? 'Section' : '分节';

  /// 回填完成。
  String mobileLearningBackfillDone(String text) =>
      _en ? 'Backfilled $text' : '已回填 $text';

  /// 学习记录完成。
  String mobileLearningStudySaved(String text) =>
      _en ? 'Recorded $text' : '已记录 $text';

  /// 已学秒数。
  String mobileLearningElapsed(int seconds) =>
      _en ? '$seconds s elapsed' : '已学 $seconds 秒';

  /// 必填提示。
  String get mobileLearningRequiredField => _en ? 'Required' : '必填';

  /// 分钟非法提示。
  String get mobileLearningInvalidMinutes =>
      _en ? 'Minutes must be greater than 0' : '分钟必须大于 0';

  /// URL 非法提示。
  String get mobileLearningInvalidUrl =>
      _en ? 'Source URL must be an http(s) link' : '来源 URL 必须是 http(s) 链接';

  /// 没有生效中的计划。
  String get mobileLearningNoPlan =>
      _en ? 'This material has no active plan.'
          : '这份材料还没有生效中的计划。';

  // --- 复盘（B63 W5） --------------------------------------------------------

  /// 「更多」tab 里的复盘入口按钮。
  ///
  /// 刻意与弹层标题 [mobileReviewSheetTitle] 用不同字面量：两者同字会让
  /// 「弹层真的开了」在设备判据里无法分辨（弹层背后的「更多」页也在树里）。
  String get mobileReviewOpen => _en ? 'Open review' : '打开复盘';

  /// 复盘弹层标题（晨定计划 + 晚复盘两段）。
  String get mobileReviewSheetTitle =>
      _en ? 'Standup plan · Evening review' : '晨定计划 · 晚复盘';

  /// 「更多」tab 里复盘入口的副标题（说明这段是只读 + 可写两段）。
  String get mobileReviewEntrySubtitle => _en
      ? 'Morning standup plan (read-only) and evening review (writable)'
      : '晨定计划（只读）与晚复盘（可写）';
}

// =============================================================================
// 同步（B69 W3-C2）
// =============================================================================
// 单独一个扩展：B69 只允许新增成员，不得改动既有 `MobileStrings` 的任何一行。
// 自带一份 `_en`，不依赖 `MobileStrings` 的私有成员（跨扩展的私有成员不可见）。
// =============================================================================

/// 移动端「同步」tab 的中英文案。
extension MobileSyncStrings on AppLocalizations {
  bool get _en => language == AppLanguage.en;

  /// 底栏 tab 名。
  String get mobileNavSync => _en ? 'Sync' : '同步';

  /// 页面标题。
  String get mobileSyncTitle => _en ? 'Sync with desktop' : '与电脑同步';

  /// 页面副标题。
  String get mobileSyncSubtitle => _en
      ? 'Find a desktop on the same Wi-Fi, then pair with its machine code.'
      : '在同一 Wi-Fi 下扫描电脑，再用机器码配对。';

  /// 扫描按钮。
  String get mobileSyncScan => _en ? 'Scan' : '扫描';

  /// 扫描中。
  String get mobileSyncScanning => _en ? 'Scanning…' : '扫描中…';

  /// 扫描失败。
  String get mobileSyncScanFailed => _en
      ? 'Scan failed. Check that Wi-Fi is on and try again.'
      : '扫描失败。请确认 Wi-Fi 已打开后再试。';

  /// 扫描失败：本机发现端口被占用（B82-L1b）。
  String get mobileSyncScanPortInUse => _en
      ? 'The discovery port is in use, so the scan cannot start.'
      : '发现端口被占用，无法开始扫描。';

  /// 扫描失败：广播被系统拦下（B82-L1b）。
  String get mobileSyncScanBroadcastBlocked => _en
      ? 'The system blocked broadcast sending; check the network and firewall.'
      : '系统阻止了广播发送，请检查网络与防火墙。';

  /// 扫描失败：探测包没发出去（B82-L1b）。
  String get mobileSyncScanSendFailed => _en
      ? 'The probe could not be sent; check the network connection.'
      : '探测包没有发出去，请检查网络连接。';

  /// 扫描结果为空。
  String get mobileSyncScanEmpty => _en
      ? 'No desktop found. Make sure it is running and on the same Wi-Fi.'
      : '没有发现电脑。请确认电脑端已启动并在同一 Wi-Fi 下。';

  /// 扫描结果带 `httpPort == 0` 的设备（只可被发现，不提供直连）。
  String get mobileSyncDiscoveryOnly => _en
      ? 'Discoverable only; direct pairing is not supported.'
      : '该设备仅可被发现，不支持直连配对。';

  /// 本机发现应答端没起来（UDP 41337 被占 / 多播被系统挡掉）。
  ///
  /// 与 [mobileSyncScanFailed] 分开：扫描失败说的是「找不到电脑」，
  /// 这条说的是「别人也找不到我」，两者能采取的动作不同。
  String get mobileSyncDiscoveryUnavailable => _en
      ? 'LAN discovery is unavailable; other devices cannot see this one.'
      : '局域网发现不可用，其它设备看不到本机。';

  /// 设备行：机器码 + 地址。
  String mobileSyncDeviceLine(String code, String address) =>
      _en ? '$code · $address' : '$code · $address';

  /// 配对区标题。
  String get mobileSyncPairTitle => _en ? 'Pair' : '配对';

  /// 机器码输入框标签。
  String get mobileSyncMachineCodeLabel =>
      _en ? 'Machine code' : '机器码';

  /// 口令输入框标签。
  String get mobileSyncPasswordLabel => _en ? 'Password' : '口令';

  /// 配对按钮。
  String get mobileSyncPair => _en ? 'Pair' : '配对';

  /// 配对中。
  String get mobileSyncPairing => _en ? 'Pairing…' : '配对中…';

  /// 还没选设备。
  String get mobileSyncPickDevice =>
      _en ? 'Pick a desktop from the scan result first.' : '请先从扫描结果里选一台电脑。';

  /// 机器码格式非法（本地校验）。
  String get mobileSyncBadMachineCode => _en
      ? 'Machine code must be 16 letters/digits.'
      : '机器码应为 16 位字母或数字。';

  /// 对端说机器码不对。
  String get mobileSyncPairBadMachineCode =>
      _en ? 'That machine code is not accepted.' : '这台电脑不认这个机器码。';

  /// 对端说口令不对。
  String get mobileSyncPairBadPassword =>
      _en ? 'Wrong password.' : '口令不正确。';

  /// 版本不兼容。
  String get mobileSyncPairBadVersion => _en
      ? 'Versions are not compatible. Update both ends.'
      : '两端版本不兼容，请都升级后再试。';

  /// 连不上对端。
  String get mobileSyncPairOffline => _en
      ? 'Cannot reach the desktop. Check the Wi-Fi and try again.'
      : '连不上电脑，请检查 Wi-Fi 后再试。';

  /// 其它配对失败。
  String get mobileSyncPairFailed =>
      _en ? 'Pairing failed. Try again.' : '配对失败，请重试。';

  /// WebDAV 通道区标题（B81-W7：跨网络同步）。
  String get mobileSyncWebDavTitle =>
      _en ? 'WebDAV (other networks)' : 'WebDAV 通道（跨网络）';

  /// WebDAV 通道说明：说清哪些落库、哪些只在内存。
  String get mobileSyncWebDavHint => _en
      ? 'For pairing when both devices are not on the same network: the server '
          'URL and account name are saved, both passwords stay in memory only '
          'and are asked again after a restart. The peer machine code comes '
          'from the field above.'
      : '两台设备不在同一网络时用这条通道：服务器地址与账号名会保存，'
          '两个口令只留在内存、重启后需要重新输入；对端机器码就是上面那一栏。';

  String get mobileSyncWebDavEndpointLabel =>
      _en ? 'WebDAV server URL' : 'WebDAV 服务器地址';

  String get mobileSyncWebDavUserLabel => _en ? 'Account' : '账号名';

  String get mobileSyncWebDavPasswordLabel =>
      _en ? 'Account password (not saved)' : '账号口令（不落库）';

  String get mobileSyncWebDavPairPasswordLabel =>
      _en ? 'Pairing password' : '配对口令';

  String get mobileSyncWebDavPair => _en ? 'Pair over WebDAV' : '用 WebDAV 配对';

  String get mobileSyncWebDavPairing =>
      _en ? 'Pairing…' : '正在配对…';

  String get mobileSyncWebDavPaired => _en
      ? 'Paired — pick the device below and sync.'
      : '配对成功，选中下面的设备就能同步了。';

  String get mobileSyncWebDavPairPasswordMissing => _en
      ? 'Enter the pairing password set on the other device.'
      : '请填写对方设备上设置的配对口令。';

  String get mobileSyncWebDavBadEndpoint => _en
      ? 'The server URL must start with http:// or https://.'
      : '服务器地址要以 http:// 或 https:// 开头。';

  String get mobileSyncWebDavPairFailed => _en
      ? 'Pairing failed. Check the server URL, account and passwords.'
      : '配对失败，请检查服务器地址、账号与口令。';

  /// 已配对设备区标题。
  String get mobileSyncPeersTitle =>
      _en ? 'Paired desktops' : '已配对的电脑';

  /// 还没有已配对设备。
  String get mobileSyncPeersEmpty => _en
      ? 'No paired desktop yet. Scan and pair one above.'
      : '还没有已配对的电脑，先在上面扫描并配对。';

  /// 对端没起名字。
  String get mobileSyncUnnamedPeer =>
      _en ? 'Unnamed desktop' : '未命名的电脑';

  /// 设备行：名称 + 机器码。
  String mobileSyncPeerLine(String name, String code) => '$name · $code';

  /// 上次同步时间。
  String mobileSyncLastSync(String clock) =>
      _en ? 'Last sync $clock' : '上次同步 $clock';

  /// 从未同步过。
  String get mobileSyncNeverSynced =>
      _en ? 'Never synced' : '还没有同步过';

  /// 立即同步按钮。
  String get mobileSyncSyncNow => _en ? 'Sync now' : '立即同步';

  /// 同步中。
  String get mobileSyncSyncing => _en ? 'Syncing…' : '同步中…';

  /// 本次应用条数。
  String mobileSyncApplied(int applied) =>
      _en ? '$applied records applied' : '本次应用 $applied 条';

  /// 同步失败。
  String get mobileSyncSyncFailed => _en
      ? 'Sync failed. The desktop may be offline; try again later.'
      : '同步失败。电脑可能已离线，请稍后再试。';

  // --- B82-Q 手机扫码配对 ---------------------------------------------------

  /// 扫码确认框标题。
  String get mobileSyncQrTitle => _en ? 'Pair by QR code' : '扫码配对';

  /// 配对区的扫码引导（手机端自己看不到码，所以指路到电脑端）。
  String get mobileSyncQrScanHint => _en
      ? 'Tap "Show pairing QR code" on the desktop, then scan it with your '
          'phone camera to pair without a passphrase.'
      : '在电脑的「同步」页点「生成配对二维码」，用手机相机扫码即可免口令配对。';

  /// 扫码确认框正文（不带插值，避免往 `byMethod` 里加条目）。
  String get mobileSyncQrConfirmBody => _en
      ? 'This code will pair the desktop without a passphrase and start '
          'syncing immediately.'
      : '确认后将免口令配对该电脑，并立即开始一次同步。';

  /// 扫码确认框 · 确认。
  String get mobileSyncQrConfirmOk => _en ? 'Pair now' : '立即配对';

  /// 扫码确认框 · 取消。
  String get mobileSyncQrCancel => _en ? 'Cancel' : '取消';

  /// 二维码内容非法或已过期。
  String get mobileSyncQrInvalid => _en
      ? 'That QR code is invalid or expired. Generate a new one on the desktop.'
      : '二维码内容无效或已过期，请在电脑上重新生成。';

  /// 扫码配对落库失败。
  String get mobileSyncQrFailed => _en
      ? 'Pairing from the QR code failed. Try again or use machine code + '
          'passphrase.'
      : '扫码配对失败，请稍后再试，或改用机器码 + 口令。';
}

// =============================================================================
// B88 W2 · 安卓在线升级文案
// =============================================================================
// 单独一个扩展而不是往 `MobileStrings` / `MobileSyncStrings` 里塞：那两个已经
// 很胖，且本组文案只服务「更多 → 检查更新」这一条链路。私有成员不跨扩展可见，
// 所以这里自带一份 `_updateEn`。
// =============================================================================

extension MobileUpdateStrings on AppLocalizations {
  bool get _updateEn => language == AppLanguage.en;

  /// 「更多」页版本更新分区标题。
  String get updateSectionTitle => _updateEn ? 'Updates' : '版本更新';

  /// 当前版本（带版本号）。
  String updateCurrentVersion(String version) =>
      _updateEn ? 'Current version $version' : '当前版本 $version';

  /// 检查更新按钮。
  String get updateCheck => _updateEn ? 'Check for updates' : '检查更新';

  /// 检查中（按钮忙碌态）。
  String get updateChecking => _updateEn ? 'Checking…' : '正在检查更新…';

  /// 已是最新版本。
  String get updateUpToDate =>
      _updateEn ? 'You are on the latest version' : '已是最新版本';

  /// 发现新版本（带版本号）。
  String updateNewVersion(String version) =>
      _updateEn ? 'New version $version' : '发现新版本 $version';

  /// 下载并安装按钮。
  String get updateDownload => _updateEn ? 'Download and install' : '下载并安装';

  /// 下载中。
  String get updateDownloading => _updateEn ? 'Downloading…' : '正在下载…';

  /// 下载进度（百分比）。
  String updateProgress(int percent) =>
      _updateEn ? '$percent% downloaded' : '已下载 $percent%';

  /// 正在拉起系统安装界面。
  String get updateInstalling =>
      _updateEn ? 'Opening the installer…' : '正在打开安装界面…';

  /// 下载失败。
  String get updateDownloadFailed =>
      _updateEn ? 'Download failed. Please try again later.' : '下载失败，请稍后重试';

  /// 无法拉起安装界面。
  String get updateInstallFailed => _updateEn
      ? 'Could not open the installer. Install the package manually.'
      : '无法打开安装界面，请手动安装';

  /// 稍后。
  String get updateLater => _updateEn ? 'Later' : '稍后';
}

// =============================================================================
// B94 · 联系人纪念日 / 节日设置（移动端两页）
// =============================================================================
// 与 B69 同口径：单独一个扩展，不改既有 `MobileStrings` 的任何一行；
// 自带 `_en`，不依赖其它扩展的私有成员。
// 移动端文案按要求**不新增 l10n 键**（B3 末条）。
// =============================================================================

/// 移动端「联系人纪念日」与「节日设置」两页的文案。
extension MobileContactsStrings on AppLocalizations {
  bool get _en => language == AppLanguage.en;

  /// 联系人纪念日页标题。
  String get mobileContactsTitle => _en ? 'Anniversaries' : '联系人纪念日';

  /// 联系人纪念日页副标题。
  String get mobileContactsSubtitle => _en
      ? 'Birthdays and anniversaries imported from your phone contacts. '
          'Changes sync back to the desktop.'
      : '从手机通讯录导入的生日与纪念日，改动会同步回电脑。';

  /// 导入按钮。
  String get mobileContactsImport => _en ? 'Import from contacts' : '从通讯录导入';

  /// 导入中（按钮忙碌态）。
  String get mobileContactsImporting => _en ? 'Importing…' : '正在导入…';

  /// 导入结果（带条数）。
  String mobileContactsImported(int count) =>
      _en ? 'Imported $count entries' : '已导入 $count 条';

  /// 当前平台不支持导入（桌面端 / 缺少插件）。
  String get mobileContactsUnsupported =>
      _en ? 'Import is not supported on this platform' : '当前平台不支持导入';

  /// 未授予通讯录权限。
  String get mobileContactsPermissionDenied =>
      _en ? 'Contacts permission was not granted' : '未授予通讯录权限';

  /// 读取通讯录失败。
  String get mobileContactsReadFailed =>
      _en ? 'Could not read contacts. Please try again.' : '读取通讯录失败，请重试';

  /// 列表为空。
  String get mobileContactsEmpty => _en
      ? 'No anniversaries yet. Import them from your phone contacts.'
      : '还没有联系人纪念日，先从通讯录导入。';

  /// 电脑端提醒开关名。
  String get mobileContactsRemindPc => _en ? 'Desktop' : '电脑提醒';

  /// 手机端提醒开关名。
  String get mobileContactsRemindMobile => _en ? 'Phone' : '手机提醒';

  /// 提醒时刻标签。
  String get mobileContactsRemindAt => _en ? 'Remind at' : '提醒时刻';

  /// 「不提醒」按钮。
  String get mobileContactsRemindOff => _en ? 'No reminder' : '不提醒';

  /// 时刻格式错误。
  String get mobileContactsRemindInvalid =>
      _en ? 'Use HH:mm, e.g. 09:30' : '时间格式应为 HH:mm，例如 09:30';

  /// 一行摘要：姓名 · 事件类型 · 月日。
  String mobileContactsEventLine(String name, String type, int month, int day) {
    final String md = _en ? '$month/$day' : '$month月$day日';
    return '$name · $type · $md';
  }

  /// 节日设置页标题。
  String get mobileFestivalTitle => _en ? 'Festival settings' : '节日设置';

  /// 节日设置页副标题。
  String get mobileFestivalSubtitle => _en
      ? 'Pick the festivals shown under each day on the calendar.'
      : '选择要显示在日历格日期下方的节日。';

  /// 全选。
  String get mobileFestivalSelectAll => _en ? 'Select all' : '全选';

  /// 全不选。
  String get mobileFestivalSelectNone => _en ? 'Select none' : '全不选';

  /// 下次出现日期。
  String mobileFestivalNext(String date) =>
      _en ? 'Next: $date' : '下次：$date';

  /// 「更多」tab 里联系人纪念日入口的标题。
  String get mobileMoreContactsTitle => _en ? 'Anniversaries' : '联系人纪念日';

  /// 「更多」tab 里联系人纪念日入口的说明。
  String get mobileMoreContactsSubtitle => _en
      ? 'Birthdays and anniversaries from your contacts'
      : '通讯录里的生日与纪念日';

  /// 「更多」tab 里节日设置入口的标题。
  String get mobileMoreFestivalTitle =>
      _en ? 'Festival settings' : '节日设置';

  /// 「更多」tab 里节日设置入口的说明。
  String get mobileMoreFestivalSubtitle => _en
      ? 'Choose which festivals the calendar shows'
      : '选择日历上显示的节日';

  /// 入口按钮文案。
  String get mobileMoreOpen => _en ? 'Open' : '打开';
}