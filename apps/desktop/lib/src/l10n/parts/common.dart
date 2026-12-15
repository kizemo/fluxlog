// =============================================================================
// l10n part：跨页共用词（W1 波次拥有本文件）
// =============================================================================
// 只收「同一句在多个页面都要用、且语义完全一样」的短词。一旦某个页面需要
// 不同的措辞，就应该在自己那一页的 part 里另立一条，不要改这里 —— 改这里会
// 悄悄改掉其它页面的显示。
// =============================================================================

/// 跨页共用文案。
abstract class CommonL10n {
  /// 取消。
  String get cancel;

  /// 确认（确定 / OK）。
  String get confirm;

  /// 当前程序路径。
  String get executablePath;

  /// 操作失败（附带原因）。
  String get operationFailed;

  /// 复制（关于页里专指仓库 URL）。
  String get copy;

  /// 已复制。
  String get copied;

  /// 打开。
  String get open;

  /// 标题（表单字段名 / 分组标题）。
  String get commonTitle;

  /// 保存（表单主按钮）。
  String get commonSave;

  /// 删除（破坏性动作按钮）。
  String get commonDelete;

  /// 关闭（关掉浮层 / 对话框的按钮，不是关窗口）。
  String get commonClose;

  // ---------------------------------------------------------------------------
  // 动作 / 优先级轴 / 单位（Task 63 轮二：W3–W7 共用短词）
  //
  // 这几条在 2 个以上波次里同句同义出现，因此集中在 common part，
  // 各波次直接复用，不再自建同形键。
  // ---------------------------------------------------------------------------

  /// 清除（把已分级打回未分级 / 清空选择）。
  String get commonClear;

  /// 清除优先级（完整措辞，用于芯片与提示文案）。
  String get commonClearPriority;

  /// 优先级轴：重要。
  String get commonAxisImportant;

  /// 优先级轴：不重要。
  String get commonAxisNotImportant;

  /// 优先级轴：紧急。
  String get commonAxisUrgent;

  /// 优先级轴：不紧急。
  String get commonAxisNotUrgent;

  /// 次数单位（显示层用；落库值 `次` 不随语言变）。
  String get commonUnitTimes;

  /// 天数单位。
  String get commonUnitDay;

  /// 周数单位。
  String get commonUnitWeek;

  /// B79：提醒通道——电脑（右下角气泡）。
  String get commonReminderPc;

  /// B79：提醒通道——手机（本地通知）。
  String get commonReminderMobile;

  /// B79：没有开始时刻时，提醒勾选框的说明文案。
  String get commonReminderNoStartTime;

  // ---------------------------------------------------------------------------
  // B93 · 时间下拉控件 5 条（W2 独占）
  // ---------------------------------------------------------------------------

  /// 时间控件：小时下拉未选时的提示。
  String get timeFieldSelectHour;

  /// 时间控件：分钟下拉未选时的提示。
  String get timeFieldSelectMinute;

  /// 时间控件：清除按钮的 tooltip。
  String get timeFieldClear;

  /// 时间控件：小时下拉的标签。
  String get timeFieldHourLabel;

  /// 时间控件：分钟下拉的标签。
  String get timeFieldMinuteLabel;

  // ---------------------------------------------------------------------------
  // B93 · 循环任务入口 5 条 + 未排时段 1 条（W2 落键，W3 引用）
  // ---------------------------------------------------------------------------

  /// 待办池里循环任务分组的标题。
  String get todoPoolRecurringTitle;

  /// 新建循环任务对话框的标题。
  String get recurringTaskAddTitle;

  /// 编辑循环任务对话框的标题。
  String get recurringTaskEditTitle;

  /// 循环任务行的「编辑」动作。
  String get recurringTaskEditAction;

  /// 「添加循环任务」动作。
  String get recurringTaskAddAction;

  /// 时间轴右侧未排时段抽屉的标题。
  String get unscheduledStripTitle;
}

/// 跨页共用文案：简体中文。
mixin CommonZhL10n implements CommonL10n {
  @override
  String get cancel => '取消';

  @override
  String get confirm => '确定';

  @override
  String get executablePath => '当前程序路径';

  @override
  String get operationFailed => '操作失败';

  @override
  String get copy => '复制地址';

  @override
  String get copied => '已复制';

  @override
  String get open => '打开';

  @override
  String get commonTitle => '标题';

  @override
  String get commonSave => '保存';

  @override
  String get commonDelete => '删除';

  @override
  String get commonClose => '关闭';

  @override
  String get commonClear => '清除';

  @override
  String get commonClearPriority => '清除优先级';

  @override
  String get commonAxisImportant => '重要';

  @override
  String get commonAxisNotImportant => '不重要';

  @override
  String get commonAxisUrgent => '紧急';

  @override
  String get commonAxisNotUrgent => '不紧急';

  @override
  String get commonUnitTimes => '次';

  @override
  String get commonUnitDay => '天';

  @override
  String get commonUnitWeek => '周';

  @override
  String get commonReminderPc => '电脑提醒';

  @override
  String get commonReminderMobile => '手机提醒';

  @override
  String get commonReminderNoStartTime => '未设置开始时刻，无法设置提醒';

  @override
  String get timeFieldSelectHour => '选择小时';

  @override
  String get timeFieldSelectMinute => '选择分钟';

  @override
  String get timeFieldClear => '清除时间';

  @override
  String get timeFieldHourLabel => '小时';

  @override
  String get timeFieldMinuteLabel => '分钟';

  @override
  String get todoPoolRecurringTitle => '循环任务';

  @override
  String get recurringTaskAddTitle => '新建循环任务';

  @override
  String get recurringTaskEditTitle => '编辑循环任务';

  @override
  String get recurringTaskEditAction => '编辑';

  @override
  String get recurringTaskAddAction => '添加循环任务';

  @override
  String get unscheduledStripTitle => '未排时段';
}

/// 跨页共用文案：English。
mixin CommonEnL10n implements CommonL10n {
  @override
  String get cancel => 'Cancel';

  @override
  String get confirm => 'OK';

  @override
  String get executablePath => 'Executable path';

  @override
  String get operationFailed => 'Operation failed';

  @override
  String get copy => 'Copy URL';

  @override
  String get copied => 'Copied';

  @override
  String get open => 'Open';

  @override
  String get commonTitle => 'Title';

  @override
  String get commonSave => 'Save';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonClose => 'Close';

  @override
  String get commonClear => 'Clear';

  @override
  String get commonClearPriority => 'Clear priority';

  @override
  String get commonAxisImportant => 'Important';

  @override
  String get commonAxisNotImportant => 'Not important';

  @override
  String get commonAxisUrgent => 'Urgent';

  @override
  String get commonAxisNotUrgent => 'Not urgent';

  @override
  String get commonUnitTimes => 'times';

  @override
  String get commonUnitDay => 'days';

  @override
  String get commonUnitWeek => 'weeks';

  @override
  String get commonReminderPc => 'Desktop reminder';

  @override
  String get commonReminderMobile => 'Phone reminder';

  @override
  String get commonReminderNoStartTime =>
      'Set a start time first to add a reminder';

  @override
  String get timeFieldSelectHour => 'Select hour';

  @override
  String get timeFieldSelectMinute => 'Select minute';

  @override
  String get timeFieldClear => 'Clear time';

  @override
  String get timeFieldHourLabel => 'Hour';

  @override
  String get timeFieldMinuteLabel => 'Minute';

  @override
  String get todoPoolRecurringTitle => 'Recurring tasks';

  @override
  String get recurringTaskAddTitle => 'New recurring task';

  @override
  String get recurringTaskEditTitle => 'Edit recurring task';

  @override
  String get recurringTaskEditAction => 'Edit';

  @override
  String get recurringTaskAddAction => 'Add recurring task';

  @override
  String get unscheduledStripTitle => 'Unscheduled';
}