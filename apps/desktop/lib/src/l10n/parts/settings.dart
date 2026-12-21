// =============================================================================
// l10n part：设置页（W1 波次拥有本文件）
// =============================================================================
// 一个 part = 一个模块的「接口 + 中英两态实现」。这样某一波次改文案时只碰
// 自己那一个文件，八波并行也不会在同一处 `app_localizations.dart` 里撞车。
//
// 三件套的约束：
//  1. `SettingsL10n` 只声明 getter，不带任何实现；
//  2. `SettingsZhL10n` / `SettingsEnL10n` 用 `mixin` 实现接口，`@override` 必须
//     齐全 —— 少一条就是编译期错误（这正是当初不用 `Map<String, String>` 的理由）；
//  3. 聚合在 `app_localizations.dart`：`_AppLocalizationsZh` 用 `with` 把 9 个
//     zh mixin 拼起来，`_AppLocalizationsEn` 拼 9 个 en mixin。
// =============================================================================

/// 设置页文案。
abstract class SettingsL10n {
  /// 设置页标题。
  String get settingsTitle;

  /// 设置页副标题（说明保存时机）。
  String get settingsSubtitle;

  /// 分组：外观。
  String get sectionAppearance;

  /// 主题：跟随系统。
  String get themeSystem;

  /// 主题：浅色。
  String get themeLight;

  /// 主题：深色。
  String get themeDark;

  /// 分组：配色（B14 第 4 条）。
  String get settingsAccentLabel;

  /// 配色：墨绿（默认，存量观感）。
  String get settingsAccentInk;

  /// 配色：浅绿。
  String get settingsAccentGreen;

  /// 配色：浅蓝。
  String get settingsAccentBlue;

  /// 分组：语言。
  String get sectionLanguage;

  /// 语言：简体中文。
  String get languageChinese;

  /// 语言：English。
  String get languageEnglish;

  /// 分组：系统集成。
  String get sectionSystem;

  /// 开机启动。
  String get launchOnBoot;

  /// 开机启动说明。
  String get launchOnBootHint;

  /// 创建桌面快捷方式。
  String get desktopShortcut;

  /// 创建桌面快捷方式说明。
  String get desktopShortcutHint;

  /// 快捷方式创建成功。
  String get shortcutCreated;

  /// 分组：每天计划起止时间。
  String get sectionPlanWindow;

  /// 起点。
  String get planStart;

  /// 终点。
  String get planEnd;

  /// 起止时间说明。
  String get planWindowHint;

  /// 分组：其它。
  String get sectionOther;

  /// 界面密度。
  String get density;

  /// 密度：紧凑。
  String get densityCompact;

  /// 密度：舒适。
  String get densityComfortable;

  /// 密度：宽松。
  String get densityRoomy;

  /// 今日面板的优先级显示口径。
  String get priorityDisplayMode;

  /// 优先级显示：四象限。
  String get priorityQuadrant;

  /// 优先级显示：ABC 分级。
  String get priorityAbc;

  /// 恢复默认设置。
  String get resetPreferences;

  /// 恢复默认设置的确认问句。
  String get resetPreferencesConfirm;

  /// 恢复默认设置说明。
  String get resetPreferencesHint;

  /// 已恢复默认。
  String get resetDone;

  /// 分组：快捷键提示（设置页底部说明）。
  String get settingsFootnote;

  /// 分组：数据快照（B72）。
  String get sectionSnapshots;

  /// 立即备份。
  String get snapshotBackupNow;

  /// 立即备份说明。
  String get snapshotBackupHint;

  /// 备份完成。
  String get snapshotBackupDone;

  /// 刷新列表。
  String get snapshotRefresh;

  /// 已有备份（列表标题）。
  String get snapshotListLabel;

  /// 列表说明。
  String get snapshotListHint;

  /// 列表尚未读取。
  String get snapshotNotLoaded;

  /// 空态：还没有备份。
  String get snapshotEmpty;

  /// 取不到数据目录。
  String get snapshotNoDataDir;

  /// 校验。
  String get snapshotVerify;

  /// 恢复。
  String get snapshotRestore;

  /// 打开目录。
  String get snapshotOpenDir;

  /// 校验通过。
  String get snapshotIntegrityOk;

  /// 校验失败。
  String get snapshotIntegrityBad;

  /// 列表里的「完整」短标注。
  String get snapshotIntegrityOkShort;

  /// 列表里的「损坏」短标注。
  String get snapshotIntegrityBadShort;

  /// 恢复的确认问句。
  String get snapshotRestoreConfirm;

  /// 恢复完成（提示重启）。
  String get snapshotRestoreDone;

  /// 快照操作失败（统一前缀）。
  String get snapshotFailed;

  /// 有文件读不成快照。
  String get snapshotSkipped;

  // ---------------------------------------------------------------------------
  // B94：节日设置 tab / 联系人纪念日 tab（两个面板标题复用 tab 名，不另开键）。
  // ---------------------------------------------------------------------------

  /// 设置页 tab：节日设置。
  String get settingsTabFestival;

  /// 设置页 tab：联系人纪念日。
  String get settingsTabContacts;

  /// 节日设置顶部说明。
  String get settingsFestivalHint;

  /// 节日设置：全选。
  String get settingsFestivalSelectAll;

  /// 节日设置：全不选。
  String get settingsFestivalSelectNone;

  /// 节日设置：「下次」前缀（后面接日期或占位符）。
  String get settingsFestivalNextLabel;

  /// 节日设置：算不出下次出现时的占位符。
  String get settingsFestivalNextNone;

  /// 联系人纪念日：PC 端「请在手机端导入」提示。
  String get settingsContactsImportHint;

  /// 联系人纪念日：空列表提示。
  String get settingsContactsEmpty;

  /// 联系人纪念日：PC 端提醒开关名。
  String get settingsContactsRemindPc;

  /// 联系人纪念日：手机端提醒开关名。
  String get settingsContactsRemindMobile;

  /// 联系人纪念日：提醒时刻标签。
  String get settingsContactsRemindAt;

  /// 联系人纪念日：提醒时刻置空（不提醒）。
  String get settingsContactsRemindOff;

  /// 联系人纪念日：非法提醒时刻（超出 0..1439）。
  String get settingsContactsRemindInvalid;

  // ---------------------------------------------------------------------------
  // B104：导出记录为文档 / 启用日期（24 条）
  // ---------------------------------------------------------------------------

  /// 设置页「导出记录为文档…」入口。
  String get exportRecordsAction;

  /// 导出入口说明。
  String get exportRecordsHint;

  /// 导出对话框标题。
  String get exportDialogTitle;

  /// 导出对话框：内容类别分组标题。
  String get exportContentCategories;

  /// 导出类别：日志。
  String get exportCategoryJournal;

  /// 导出类别：计划项。
  String get exportCategoryPlan;

  /// 导出类别：习惯打卡。
  String get exportCategoryHabit;

  /// 导出类别：待办。
  String get exportCategoryTodo;

  /// 导出类别：项目。
  String get exportCategoryProject;

  /// 导出类别：目标。
  String get exportCategoryGoal;

  /// 导出对话框：时间范围分组标题。
  String get exportDateRange;

  /// 导出对话框：起始日期。
  String get exportStartDate;

  /// 导出对话框：结束日期。
  String get exportEndDate;

  /// 导出对话框：格式分组标题。
  String get exportFormat;

  /// 导出格式：Markdown。
  String get exportFormatMarkdown;

  /// 导出格式：Word。
  String get exportFormatWord;

  /// 导出格式：PDF。
  String get exportFormatPdf;

  /// 导出对话框：执行按钮。
  String get exportRun;

  /// 导出：一个类别都没选。
  String get exportNoCategory;

  /// 导出完成。
  String get exportDone;

  /// 导出失败。
  String get exportFailed;

  /// 导出落盘路径前缀（后接路径）。
  String get exportSavedTo;

  /// 设置页「启用日期」行标题。
  String get enableDate;

  /// 设置页「启用日期」说明。
  String get enableDateHint;

  /// 启用日期已更新。
  String get enableDateChanged;

  /// 启用日期：选择日期按钮。
  String get enableDatePick;

  // ---------------------------------------------------------------------------
  // B104：导出正文用的状态 / 字段标签（11 条）
  // ---------------------------------------------------------------------------

  /// 导出状态：未开始。
  String get exportStatusPending;

  /// 导出状态：已完成。
  String get exportStatusDone;

  /// 导出状态：已取消。
  String get exportStatusCancelled;

  /// 导出状态：已推迟。
  String get exportStatusDeferred;

  /// 导出状态：已跳过。
  String get exportStatusSkipped;

  /// 导出状态：未完成。
  String get exportStatusFailed;

  /// 导出字段名：详情。
  String get exportFieldDetail;

  /// 导出字段名：结果。
  String get exportFieldResult;

  /// 导出字段名：备注。
  String get exportFieldNote;

  /// 导出字段名：状态。
  String get exportFieldStatus;

  /// 导出字段名：数量。
  String get exportFieldValue;

  /// 导出状态：待处理（待办 `open`）。
  String get exportStatusOpen;

  /// 导出状态：已归档（待办 `archived`）。
  String get exportStatusArchived;

  /// 导出字段名：可控的事。
  String get exportFieldControllable;

  /// 导出字段名：不可控的事。
  String get exportFieldUncontrollable;

  /// 导出字段名：下一步可控动作。
  String get exportFieldNextAction;

  // ---------------------------------------------------------------------------
  // B111：项目 / 目标状态 + 任务摘要标点（7 条）
  // ---------------------------------------------------------------------------

  /// 导出状态：进行中（项目 / 目标 `active`）。
  String get exportStatusActive;

  /// 导出状态：已暂停（项目 `paused`）。
  String get exportStatusPaused;

  /// 导出状态：草稿（目标 `draft`）。
  String get exportStatusDraft;

  /// 导出任务摘要：未排期（无开始日与目标日）。
  String get exportMilestoneUnscheduled;

  /// 导出任务摘要：左括号。
  String get exportMilestoneOpenParen;

  /// 导出任务摘要：右括号。
  String get exportMilestoneCloseParen;

  /// 导出任务摘要：多条之间的分隔符。
  String get exportMilestoneSeparator;
}

/// 设置页文案：简体中文。
mixin SettingsZhL10n implements SettingsL10n {
  @override
  String get settingsTitle => '设置';

  @override
  String get settingsSubtitle => '改动即时保存，无需点确认。';

  @override
  String get sectionAppearance => '外观';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get settingsAccentLabel => '配色';

  @override
  String get settingsAccentInk => '墨绿（默认）';

  @override
  String get settingsAccentGreen => '浅绿';

  @override
  String get settingsAccentBlue => '浅蓝';

  @override
  String get sectionLanguage => '语言';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get sectionSystem => '系统集成';

  @override
  String get launchOnBoot => '开机启动';

  @override
  String get launchOnBootHint =>
      r'写入 HKCU\Software\Microsoft\Windows\CurrentVersion\Run 的 FluxLog 值';

  @override
  String get desktopShortcut => '创建桌面快捷方式';

  @override
  String get desktopShortcutHint => '在桌面生成 fluxlog.lnk，指向当前程序';

  @override
  String get shortcutCreated => '已在桌面创建 fluxlog.lnk';

  @override
  String get sectionPlanWindow => '每天计划起止时间';

  @override
  String get planStart => '起点';

  @override
  String get planEnd => '终点';

  @override
  String get planWindowHint => '方格时间轴按这个区间裁剪，默认 06:00–24:00';

  @override
  String get sectionOther => '其它';

  @override
  String get density => '界面密度';

  @override
  String get densityCompact => '紧凑';

  @override
  String get densityComfortable => '舒适';

  @override
  String get densityRoomy => '宽松';

  @override
  String get priorityDisplayMode => '优先级显示方式';

  @override
  String get priorityQuadrant => '四象限';

  @override
  String get priorityAbc => 'ABC 分级';

  @override
  String get resetPreferences => '恢复默认设置';

  @override
  String get resetPreferencesConfirm => '把主题、语言、起止时间、密度等偏好写回默认值？（不动你的待办与计划数据）';

  @override
  String get resetPreferencesHint => '只清偏好，不动数据';

  @override
  String get resetDone => '已恢复默认设置';

  @override
  String get settingsFootnote => '偏好存于本机数据库的 settings 表，随数据目录一起迁移。';

  @override
  String get sectionSnapshots => '数据快照';

  @override
  String get snapshotBackupNow => '立即备份';

  @override
  String get snapshotBackupHint => '把当前库复制一份到 snapshots 目录，原库不动';

  @override
  String get snapshotBackupDone => '已备份';

  @override
  String get snapshotRefresh => '刷新列表';

  @override
  String get snapshotListLabel => '已有备份';

  @override
  String get snapshotListHint => '点「刷新列表」读取 snapshots 目录；选中一项后可校验或恢复';

  @override
  String get snapshotNotLoaded => '还没读过列表';

  @override
  String get snapshotEmpty => '还没有备份';

  @override
  String get snapshotNoDataDir => '取不到数据目录，快照功能不可用';

  @override
  String get snapshotVerify => '校验';

  @override
  String get snapshotRestore => '恢复';

  @override
  String get snapshotOpenDir => '打开目录';

  @override
  String get snapshotIntegrityOk => '快照完整，可以恢复';

  @override
  String get snapshotIntegrityBad => '快照已损坏，不能恢复';

  @override
  String get snapshotIntegrityOkShort => '完整';

  @override
  String get snapshotIntegrityBadShort => '损坏';

  @override
  String get snapshotRestoreConfirm =>
      '用这份快照覆盖当前数据库？当前库会先备份成 .pre-restore-*.bak，然后应用退出。';

  @override
  String get snapshotRestoreDone => '已恢复，应用即将退出，请重新启动';

  @override
  String get snapshotFailed => '快照操作失败';

  @override
  String get snapshotSkipped => '有文件读不成快照：';

  @override
  String get settingsTabFestival => '节日';

  @override
  String get settingsTabContacts => '纪念日';

  @override
  String get settingsFestivalHint => '勾选的节日会显示在日历格下方；取消勾选即从日历隐藏。';

  @override
  String get settingsFestivalSelectAll => '全选';

  @override
  String get settingsFestivalSelectNone => '全不选';

  @override
  String get settingsFestivalNextLabel => '下次';

  @override
  String get settingsFestivalNextNone => '暂无';

  @override
  String get settingsContactsImportHint => '请在手机端导入通讯录生日与纪念日，导入后会同步回本机。';

  @override
  String get settingsContactsEmpty => '本机还没有联系人纪念日。';

  @override
  String get settingsContactsRemindPc => '电脑提醒';

  @override
  String get settingsContactsRemindMobile => '手机提醒';

  @override
  String get settingsContactsRemindAt => '提醒时刻';

  @override
  String get settingsContactsRemindOff => '不提醒';

  @override
  String get settingsContactsRemindInvalid => '时刻格式应为 HH:mm（00:00–23:59）';

  @override
  String get exportRecordsAction => '导出记录为文档…';

  @override
  String get exportRecordsHint => '选内容类别、时间范围与格式，导出为 md / word / pdf';

  @override
  String get exportDialogTitle => '导出记录为文档';

  @override
  String get exportContentCategories => '内容类别';

  @override
  String get exportCategoryJournal => '日志';

  @override
  String get exportCategoryPlan => '计划项';

  @override
  String get exportCategoryHabit => '习惯打卡';

  @override
  String get exportCategoryTodo => '待办';

  @override
  String get exportCategoryProject => '项目';

  @override
  String get exportCategoryGoal => '目标';

  @override
  String get exportDateRange => '时间范围';

  @override
  String get exportStartDate => '起始日期';

  @override
  String get exportEndDate => '结束日期';

  @override
  String get exportFormat => '格式';

  @override
  String get exportFormatMarkdown => 'Markdown（.md）';

  @override
  String get exportFormatWord => 'Word（.docx）';

  @override
  String get exportFormatPdf => 'PDF（.pdf）';

  @override
  String get exportRun => '开始导出';

  @override
  String get exportNoCategory => '请至少选择一个内容类别';

  @override
  String get exportDone => '导出完成';

  @override
  String get exportFailed => '导出失败';

  @override
  String get exportSavedTo => '已导出到：';

  @override
  String get enableDate => '启用日期';

  @override
  String get enableDateHint => '统计与导出的默认起点；默认取第一次填写内容的日期';

  @override
  String get enableDateChanged => '启用日期已更新';

  @override
  String get enableDatePick => '选择日期';

  @override
  String get exportStatusPending => '未开始';

  @override
  String get exportStatusDone => '已完成';

  @override
  String get exportStatusCancelled => '已取消';

  @override
  String get exportStatusDeferred => '已推迟';

  @override
  String get exportStatusSkipped => '已跳过';

  @override
  String get exportStatusFailed => '未完成';

  @override
  String get exportFieldDetail => '详情';

  @override
  String get exportFieldResult => '结果';

  @override
  String get exportFieldNote => '备注';

  @override
  String get exportFieldStatus => '状态';

  @override
  String get exportFieldValue => '数量';

  @override
  String get exportStatusOpen => '待处理';

  @override
  String get exportStatusArchived => '已归档';

  @override
  String get exportFieldControllable => '可控的事';

  @override
  String get exportFieldUncontrollable => '不可控的事';

  @override
  String get exportFieldNextAction => '下一步可控动作';

  @override
  String get exportStatusActive => '进行中';

  @override
  String get exportStatusPaused => '已暂停';

  @override
  String get exportStatusDraft => '草稿';

  @override
  String get exportMilestoneUnscheduled => '未排期';

  @override
  String get exportMilestoneOpenParen => '（';

  @override
  String get exportMilestoneCloseParen => '）';

  @override
  String get exportMilestoneSeparator => '；';
}

/// 设置页文案：English。
mixin SettingsEnL10n implements SettingsL10n {
  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSubtitle => 'Changes are saved immediately.';

  @override
  String get sectionAppearance => 'Appearance';

  @override
  String get themeSystem => 'Follow system';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get settingsAccentLabel => 'Accent';

  @override
  String get settingsAccentInk => 'Ink (default)';

  @override
  String get settingsAccentGreen => 'Green';

  @override
  String get settingsAccentBlue => 'Blue';

  @override
  String get sectionLanguage => 'Language';

  @override
  String get languageChinese => '简体中文';

  @override
  String get languageEnglish => 'English';

  @override
  String get sectionSystem => 'System integration';

  @override
  String get launchOnBoot => 'Launch at startup';

  @override
  String get launchOnBootHint =>
      r'Writes the FluxLog value under HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  @override
  String get desktopShortcut => 'Create desktop shortcut';

  @override
  String get desktopShortcutHint =>
      'Creates fluxlog.lnk on your desktop pointing at this executable';

  @override
  String get shortcutCreated => 'Created fluxlog.lnk on your desktop';

  @override
  String get sectionPlanWindow => 'Daily plan hours';

  @override
  String get planStart => 'Start';

  @override
  String get planEnd => 'End';

  @override
  String get planWindowHint =>
      'The day grid is cropped to this range; default 06:00-24:00';

  @override
  String get sectionOther => 'Other';

  @override
  String get density => 'Density';

  @override
  String get densityCompact => 'Compact';

  @override
  String get densityComfortable => 'Comfortable';

  @override
  String get densityRoomy => 'Roomy';

  @override
  String get priorityDisplayMode => 'Priority display';

  @override
  String get priorityQuadrant => 'Quadrants';

  @override
  String get priorityAbc => 'ABC grading';

  @override
  String get resetPreferences => 'Reset preferences';

  @override
  String get resetPreferencesConfirm =>
      'Write theme, language, plan hours and density back to defaults? '
      'Your tasks and plans are not touched.';

  @override
  String get resetPreferencesHint => 'Preferences only, data untouched';

  @override
  String get resetDone => 'Preferences reset to defaults';

  @override
  String get settingsFootnote =>
      'Preferences live in the local settings table and travel with your data '
      'folder.';

  @override
  String get sectionSnapshots => 'Data snapshots';

  @override
  String get snapshotBackupNow => 'Back up now';

  @override
  String get snapshotBackupHint =>
      'Copy the live database into the snapshots folder; the original stays '
      'untouched';

  @override
  String get snapshotBackupDone => 'Backup created';

  @override
  String get snapshotRefresh => 'Refresh list';

  @override
  String get snapshotListLabel => 'Existing backups';

  @override
  String get snapshotListHint =>
      'Tap refresh to read the snapshots folder, then select one to verify '
      'or restore';

  @override
  String get snapshotNotLoaded => 'List not loaded yet';

  @override
  String get snapshotEmpty => 'No backups yet';

  @override
  String get snapshotNoDataDir =>
      'Data folder unavailable; snapshots are disabled';

  @override
  String get snapshotVerify => 'Verify';

  @override
  String get snapshotRestore => 'Restore';

  @override
  String get snapshotOpenDir => 'Open folder';

  @override
  String get snapshotIntegrityOk => 'Snapshot is intact and can be restored';

  @override
  String get snapshotIntegrityBad =>
      'Snapshot is corrupt and cannot be restored';

  @override
  String get snapshotIntegrityOkShort => 'intact';

  @override
  String get snapshotIntegrityBadShort => 'corrupt';

  @override
  String get snapshotRestoreConfirm =>
      'Overwrite the live database with this snapshot? The current database '
      'is first copied to .pre-restore-*.bak, then the app quits.';

  @override
  String get snapshotRestoreDone =>
      'Restored. The app will quit now — start it again.';

  @override
  String get snapshotFailed => 'Snapshot operation failed';

  @override
  String get snapshotSkipped => 'Unreadable files:';

  @override
  String get settingsTabFestival => 'Festivals';

  @override
  String get settingsTabContacts => 'Dates';

  @override
  String get settingsFestivalHint =>
      'Checked festivals appear under the day number; uncheck to hide them.';

  @override
  String get settingsFestivalSelectAll => 'All';

  @override
  String get settingsFestivalSelectNone => 'None';

  @override
  String get settingsFestivalNextLabel => 'Next';

  @override
  String get settingsFestivalNextNone => 'None yet';

  @override
  String get settingsContactsImportHint =>
      'Import birthdays and anniversaries on your phone — they sync back here.';

  @override
  String get settingsContactsEmpty => 'No contact dates on this device yet.';

  @override
  String get settingsContactsRemindPc => 'Desktop alert';

  @override
  String get settingsContactsRemindMobile => 'Phone alert';

  @override
  String get settingsContactsRemindAt => 'Alert time';

  @override
  String get settingsContactsRemindOff => 'No alert';

  @override
  String get settingsContactsRemindInvalid => 'Use HH:mm (00:00–23:59)';

  @override
  String get exportRecordsAction => 'Export records as document…';

  @override
  String get exportRecordsHint =>
      'Pick categories, date range and format; export as md / word / pdf';

  @override
  String get exportDialogTitle => 'Export records as document';

  @override
  String get exportContentCategories => 'Content categories';

  @override
  String get exportCategoryJournal => 'Journal';

  @override
  String get exportCategoryPlan => 'Plan items';

  @override
  String get exportCategoryHabit => 'Habit check-ins';

  @override
  String get exportCategoryTodo => 'Todos';

  @override
  String get exportCategoryProject => 'Projects';

  @override
  String get exportCategoryGoal => 'Goals';

  @override
  String get exportDateRange => 'Date range';

  @override
  String get exportStartDate => 'Start date';

  @override
  String get exportEndDate => 'End date';

  @override
  String get exportFormat => 'Format';

  @override
  String get exportFormatMarkdown => 'Markdown (.md)';

  @override
  String get exportFormatWord => 'Word (.docx)';

  @override
  String get exportFormatPdf => 'PDF (.pdf)';

  @override
  String get exportRun => 'Export';

  @override
  String get exportNoCategory => 'Pick at least one content category';

  @override
  String get exportDone => 'Export complete';

  @override
  String get exportFailed => 'Export failed';

  @override
  String get exportSavedTo => 'Saved to: ';

  @override
  String get enableDate => 'Enable date';

  @override
  String get enableDateHint =>
      'Default start for statistics and exports; defaults to the first date '
      'you filled in';

  @override
  String get enableDateChanged => 'Enable date updated';

  @override
  String get enableDatePick => 'Pick a date';

  @override
  String get exportStatusPending => 'Not started';

  @override
  String get exportStatusDone => 'Done';

  @override
  String get exportStatusCancelled => 'Cancelled';

  @override
  String get exportStatusDeferred => 'Deferred';

  @override
  String get exportStatusSkipped => 'Skipped';

  @override
  String get exportStatusFailed => 'Failed';

  @override
  String get exportFieldDetail => 'Detail';

  @override
  String get exportFieldResult => 'Result';

  @override
  String get exportFieldNote => 'Note';

  @override
  String get exportFieldStatus => 'Status';

  @override
  String get exportFieldValue => 'Count';

  @override
  String get exportStatusOpen => 'Open';

  @override
  String get exportStatusArchived => 'Archived';

  @override
  String get exportFieldControllable => 'Controllable';

  @override
  String get exportFieldUncontrollable => 'Uncontrollable';

  @override
  String get exportFieldNextAction => 'Next actionable step';

  @override
  String get exportStatusActive => 'Active';

  @override
  String get exportStatusPaused => 'Paused';

  @override
  String get exportStatusDraft => 'Draft';

  @override
  String get exportMilestoneUnscheduled => 'Unscheduled';

  @override
  String get exportMilestoneOpenParen => '(';

  @override
  String get exportMilestoneCloseParen => ')';

  @override
  String get exportMilestoneSeparator => '; ';
}
