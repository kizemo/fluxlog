// =============================================================================
// l10n 测试装置：中英双态 pump + 「键 → 取值」访问器表
// =============================================================================
// 为什么这些放在 test\ 而不是 lib\：它只为测试服务，进 lib 就是又造一层生产代码
// 里的转发（本项目明令不要 `AppStrings.xxx => t.xxx` 那种壳）。
//
// `l10nAccessors` 是**测试数据**：把 858 条 getter 一条一条列成「键 → 取值闭包」
// （列表型 6 条在 `l10nListAccessors`）。
// 有了它，测试才能不看 getter 名地遍历全部文案（校验非空、校验中英不同、校验
// 键数与条数一致）。新增 getter 时两侧都要加一行 —— 少了就会在
// `l10n_base_test.dart` 的「条数一致」用例上红。
//
// 用法（W1…W8 通用）：
//   await pumpL10n(tester, const SettingsPage());            // 中文态
//   await pumpL10n(tester, const SettingsPage(), language: AppLanguage.en);
//   expect(find.text(AppLocalizations.en.settingsTitle), findsOneWidget);
// 页面自己已经带 MaterialApp / ProviderScope 时，只用 `l10nScope(...)` 包一层，
// 不要用 `l10nWrap`（会套出两个 MaterialApp）。
// =============================================================================

import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_keys.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 858 条 String getter 的访问器表：键 → 在当前语言下取该条文案。
final Map<String, String Function(AppLocalizations)>
l10nAccessors = <String, String Function(AppLocalizations)>{
  // 设置页 53 条
  L10nKeys.settingsTitle: (AppLocalizations t) => t.settingsTitle,
  L10nKeys.settingsSubtitle: (AppLocalizations t) => t.settingsSubtitle,
  L10nKeys.settingsSectionAppearance: (AppLocalizations t) =>
      t.sectionAppearance,
  L10nKeys.settingsThemeSystem: (AppLocalizations t) => t.themeSystem,
  L10nKeys.settingsThemeLight: (AppLocalizations t) => t.themeLight,
  L10nKeys.settingsThemeDark: (AppLocalizations t) => t.themeDark,
  L10nKeys.settingsAccentLabel: (AppLocalizations t) => t.settingsAccentLabel,
  L10nKeys.settingsAccentInk: (AppLocalizations t) => t.settingsAccentInk,
  L10nKeys.settingsAccentGreen: (AppLocalizations t) => t.settingsAccentGreen,
  L10nKeys.settingsAccentBlue: (AppLocalizations t) => t.settingsAccentBlue,
  L10nKeys.settingsSectionLanguage: (AppLocalizations t) => t.sectionLanguage,
  L10nKeys.settingsLanguageZh: (AppLocalizations t) => t.languageChinese,
  L10nKeys.settingsLanguageEn: (AppLocalizations t) => t.languageEnglish,
  L10nKeys.settingsSectionSystem: (AppLocalizations t) => t.sectionSystem,
  L10nKeys.settingsLaunchOnBoot: (AppLocalizations t) => t.launchOnBoot,
  L10nKeys.settingsLaunchOnBootHint: (AppLocalizations t) => t.launchOnBootHint,
  L10nKeys.settingsDesktopShortcut: (AppLocalizations t) => t.desktopShortcut,
  L10nKeys.settingsDesktopShortcutHint: (AppLocalizations t) =>
      t.desktopShortcutHint,
  L10nKeys.settingsShortcutCreated: (AppLocalizations t) => t.shortcutCreated,
  L10nKeys.settingsSectionPlanWindow: (AppLocalizations t) =>
      t.sectionPlanWindow,
  L10nKeys.settingsPlanStart: (AppLocalizations t) => t.planStart,
  L10nKeys.settingsPlanEnd: (AppLocalizations t) => t.planEnd,
  L10nKeys.settingsPlanWindowHint: (AppLocalizations t) => t.planWindowHint,
  L10nKeys.settingsSectionOther: (AppLocalizations t) => t.sectionOther,
  L10nKeys.settingsDensity: (AppLocalizations t) => t.density,
  L10nKeys.settingsDensityCompact: (AppLocalizations t) => t.densityCompact,
  L10nKeys.settingsDensityComfortable: (AppLocalizations t) =>
      t.densityComfortable,
  L10nKeys.settingsDensityRoomy: (AppLocalizations t) => t.densityRoomy,
  L10nKeys.settingsPriorityDisplayMode: (AppLocalizations t) =>
      t.priorityDisplayMode,
  L10nKeys.settingsPriorityQuadrant: (AppLocalizations t) => t.priorityQuadrant,
  L10nKeys.settingsPriorityAbc: (AppLocalizations t) => t.priorityAbc,
  L10nKeys.settingsReset: (AppLocalizations t) => t.resetPreferences,
  L10nKeys.settingsResetConfirm: (AppLocalizations t) =>
      t.resetPreferencesConfirm,
  L10nKeys.settingsResetHint: (AppLocalizations t) => t.resetPreferencesHint,
  L10nKeys.settingsResetDone: (AppLocalizations t) => t.resetDone,
  L10nKeys.settingsFootnote: (AppLocalizations t) => t.settingsFootnote,
  // B104：导出记录为文档 / 启用日期 24 条
  L10nKeys.settingsExportRecordsAction: (AppLocalizations t) =>
      t.exportRecordsAction,
  L10nKeys.settingsExportRecordsHint: (AppLocalizations t) =>
      t.exportRecordsHint,
  L10nKeys.settingsExportDialogTitle: (AppLocalizations t) =>
      t.exportDialogTitle,
  L10nKeys.settingsExportContentCategories: (AppLocalizations t) =>
      t.exportContentCategories,
  L10nKeys.settingsExportCategoryJournal: (AppLocalizations t) =>
      t.exportCategoryJournal,
  L10nKeys.settingsExportCategoryPlan: (AppLocalizations t) =>
      t.exportCategoryPlan,
  L10nKeys.settingsExportCategoryHabit: (AppLocalizations t) =>
      t.exportCategoryHabit,
  L10nKeys.settingsExportCategoryTodo: (AppLocalizations t) =>
      t.exportCategoryTodo,
  L10nKeys.settingsExportCategoryProject: (AppLocalizations t) =>
      t.exportCategoryProject,
  L10nKeys.settingsExportCategoryGoal: (AppLocalizations t) =>
      t.exportCategoryGoal,
  L10nKeys.settingsExportDateRange: (AppLocalizations t) => t.exportDateRange,
  L10nKeys.settingsExportStartDate: (AppLocalizations t) => t.exportStartDate,
  L10nKeys.settingsExportEndDate: (AppLocalizations t) => t.exportEndDate,
  L10nKeys.settingsExportFormat: (AppLocalizations t) => t.exportFormat,
  L10nKeys.settingsExportFormatMarkdown: (AppLocalizations t) =>
      t.exportFormatMarkdown,
  L10nKeys.settingsExportFormatWord: (AppLocalizations t) => t.exportFormatWord,
  L10nKeys.settingsExportFormatPdf: (AppLocalizations t) => t.exportFormatPdf,
  L10nKeys.settingsExportRun: (AppLocalizations t) => t.exportRun,
  L10nKeys.settingsExportNoCategory: (AppLocalizations t) => t.exportNoCategory,
  L10nKeys.settingsExportDone: (AppLocalizations t) => t.exportDone,
  L10nKeys.settingsExportFailed: (AppLocalizations t) => t.exportFailed,
  L10nKeys.settingsExportSavedTo: (AppLocalizations t) => t.exportSavedTo,
  L10nKeys.settingsEnableDate: (AppLocalizations t) => t.enableDate,
  L10nKeys.settingsEnableDateHint: (AppLocalizations t) => t.enableDateHint,
  L10nKeys.settingsEnableDateChanged: (AppLocalizations t) =>
      t.enableDateChanged,
  L10nKeys.settingsEnableDatePick: (AppLocalizations t) => t.enableDatePick,
  // B104：导出正文用的状态 / 字段标签 11 条
  L10nKeys.settingsExportStatusPending: (AppLocalizations t) =>
      t.exportStatusPending,
  L10nKeys.settingsExportStatusDone: (AppLocalizations t) => t.exportStatusDone,
  L10nKeys.settingsExportStatusCancelled: (AppLocalizations t) =>
      t.exportStatusCancelled,
  L10nKeys.settingsExportStatusDeferred: (AppLocalizations t) =>
      t.exportStatusDeferred,
  L10nKeys.settingsExportStatusSkipped: (AppLocalizations t) =>
      t.exportStatusSkipped,
  L10nKeys.settingsExportStatusFailed: (AppLocalizations t) =>
      t.exportStatusFailed,
  L10nKeys.settingsExportFieldDetail: (AppLocalizations t) =>
      t.exportFieldDetail,
  L10nKeys.settingsExportFieldResult: (AppLocalizations t) => t.exportFieldResult,
  L10nKeys.settingsExportFieldNote: (AppLocalizations t) => t.exportFieldNote,
  L10nKeys.settingsExportFieldStatus: (AppLocalizations t) => t.exportFieldStatus,
  L10nKeys.settingsExportFieldValue: (AppLocalizations t) => t.exportFieldValue,
  // B104：补齐待办状态 + 日志可控项字段 5 条
  L10nKeys.settingsExportStatusOpen: (AppLocalizations t) => t.exportStatusOpen,
  L10nKeys.settingsExportStatusArchived: (AppLocalizations t) =>
      t.exportStatusArchived,
  L10nKeys.settingsExportFieldControllable: (AppLocalizations t) =>
      t.exportFieldControllable,
  L10nKeys.settingsExportFieldUncontrollable: (AppLocalizations t) =>
      t.exportFieldUncontrollable,
  L10nKeys.settingsExportFieldNextAction: (AppLocalizations t) =>
      t.exportFieldNextAction,
  // B111：项目 / 目标状态 + 任务摘要标点 7 条
  L10nKeys.settingsExportStatusActive: (AppLocalizations t) =>
      t.exportStatusActive,
  L10nKeys.settingsExportStatusPaused: (AppLocalizations t) =>
      t.exportStatusPaused,
  L10nKeys.settingsExportStatusDraft: (AppLocalizations t) =>
      t.exportStatusDraft,
  L10nKeys.settingsExportMilestoneUnscheduled: (AppLocalizations t) =>
      t.exportMilestoneUnscheduled,
  L10nKeys.settingsExportMilestoneOpenParen: (AppLocalizations t) =>
      t.exportMilestoneOpenParen,
  L10nKeys.settingsExportMilestoneCloseParen: (AppLocalizations t) =>
      t.exportMilestoneCloseParen,
  L10nKeys.settingsExportMilestoneSeparator: (AppLocalizations t) =>
      t.exportMilestoneSeparator,
  // B72 数据快照 21 条
  L10nKeys.settingsSectionSnapshots: (AppLocalizations t) => t.sectionSnapshots,
  L10nKeys.settingsSnapshotBackupNow: (AppLocalizations t) =>
      t.snapshotBackupNow,
  L10nKeys.settingsSnapshotBackupHint: (AppLocalizations t) =>
      t.snapshotBackupHint,
  L10nKeys.settingsSnapshotBackupDone: (AppLocalizations t) =>
      t.snapshotBackupDone,
  L10nKeys.settingsSnapshotRefresh: (AppLocalizations t) => t.snapshotRefresh,
  L10nKeys.settingsSnapshotListLabel: (AppLocalizations t) =>
      t.snapshotListLabel,
  L10nKeys.settingsSnapshotListHint: (AppLocalizations t) =>
      t.snapshotListHint,
  L10nKeys.settingsSnapshotNotLoaded: (AppLocalizations t) =>
      t.snapshotNotLoaded,
  L10nKeys.settingsSnapshotEmpty: (AppLocalizations t) => t.snapshotEmpty,
  L10nKeys.settingsSnapshotNoDataDir: (AppLocalizations t) =>
      t.snapshotNoDataDir,
  L10nKeys.settingsSnapshotVerify: (AppLocalizations t) => t.snapshotVerify,
  L10nKeys.settingsSnapshotRestore: (AppLocalizations t) => t.snapshotRestore,
  L10nKeys.settingsSnapshotOpenDir: (AppLocalizations t) => t.snapshotOpenDir,
  L10nKeys.settingsSnapshotIntegrityOk: (AppLocalizations t) =>
      t.snapshotIntegrityOk,
  L10nKeys.settingsSnapshotIntegrityBad: (AppLocalizations t) =>
      t.snapshotIntegrityBad,
  L10nKeys.settingsSnapshotIntegrityOkShort: (AppLocalizations t) =>
      t.snapshotIntegrityOkShort,
  L10nKeys.settingsSnapshotIntegrityBadShort: (AppLocalizations t) =>
      t.snapshotIntegrityBadShort,
  L10nKeys.settingsSnapshotRestoreConfirm: (AppLocalizations t) =>
      t.snapshotRestoreConfirm,
  L10nKeys.settingsSnapshotRestoreDone: (AppLocalizations t) =>
      t.snapshotRestoreDone,
  L10nKeys.settingsSnapshotFailed: (AppLocalizations t) => t.snapshotFailed,
  L10nKeys.settingsSnapshotSkipped: (AppLocalizations t) => t.snapshotSkipped,
  // 关于页 19 条
  L10nKeys.aboutTitle: (AppLocalizations t) => t.aboutTitle,
  L10nKeys.aboutIntro: (AppLocalizations t) => t.aboutIntro,
  L10nKeys.aboutSectionVersion: (AppLocalizations t) => t.sectionVersion,
  L10nKeys.aboutVersionLabel: (AppLocalizations t) => t.versionLabel,
  L10nKeys.aboutCheckUpdate: (AppLocalizations t) => t.checkUpdate,
  L10nKeys.aboutChecking: (AppLocalizations t) => t.checking,
  L10nKeys.aboutNoRelease: (AppLocalizations t) => t.noRelease,
  L10nKeys.aboutNetworkError: (AppLocalizations t) => t.networkError,
  L10nKeys.aboutUpToDate: (AppLocalizations t) => t.upToDate,
  L10nKeys.aboutNewVersion: (AppLocalizations t) => t.newVersionAvailable,
  L10nKeys.aboutOnlineUpgrade: (AppLocalizations t) => t.onlineUpgrade,
  L10nKeys.aboutOnlineUpgradeDisabled: (AppLocalizations t) =>
      t.onlineUpgradeDisabled,
  L10nKeys.aboutSectionRepository: (AppLocalizations t) => t.sectionRepository,
  L10nKeys.aboutSectionDeveloper: (AppLocalizations t) => t.sectionDeveloper,
  L10nKeys.aboutDeveloperIntro: (AppLocalizations t) => t.developerIntro,
  L10nKeys.aboutSectionOtherSoftware: (AppLocalizations t) =>
      t.sectionOtherSoftware,
  L10nKeys.aboutAlphaFileManager: (AppLocalizations t) =>
      t.alphaFileManagerIntro,
  L10nKeys.aboutPageWeaver: (AppLocalizations t) => t.pageWeaverIntro,
  L10nKeys.aboutUnverifiedLink: (AppLocalizations t) => t.unverifiedLink,
  // 关于页正文 7 条（W1 新增；列表型 2 条见 l10nListAccessors）
  L10nKeys.aboutChangelogTitle: (AppLocalizations t) => t.aboutChangelogTitle,
  L10nKeys.aboutPrivacyTitle: (AppLocalizations t) => t.aboutPrivacyTitle,
  L10nKeys.aboutPrivacy: (AppLocalizations t) => t.aboutPrivacy,
  L10nKeys.aboutLicensesTitle: (AppLocalizations t) => t.aboutLicensesTitle,
  L10nKeys.aboutLicenses: (AppLocalizations t) => t.aboutLicenses,
  L10nKeys.aboutCopyResult: (AppLocalizations t) => t.aboutCopyResult,
  L10nKeys.aboutReleases: (AppLocalizations t) => t.aboutReleases,
  // 外壳 9 条（W1 新增）
  L10nKeys.shellAppTitle: (AppLocalizations t) => t.appTitle,
  L10nKeys.shellAppName: (AppLocalizations t) => t.appName,
  L10nKeys.shellWindowMinimize: (AppLocalizations t) => t.windowMinimize,
  L10nKeys.shellWindowMaximize: (AppLocalizations t) => t.windowMaximize,
  L10nKeys.shellWindowRestore: (AppLocalizations t) => t.windowRestore,
  L10nKeys.shellWindowClose: (AppLocalizations t) => t.windowClose,
  L10nKeys.shellTrayShow: (AppLocalizations t) => t.trayShow,
  L10nKeys.shellTrayHide: (AppLocalizations t) => t.trayHide,
  L10nKeys.shellTrayQuit: (AppLocalizations t) => t.trayQuit,
  // 同步页 61 条（B69 W3-C1）
  L10nKeys.shellNavSync: (AppLocalizations t) => t.shellNavSync,
  L10nKeys.syncTitle: (AppLocalizations t) => t.syncTitle,
  L10nKeys.syncSubtitle: (AppLocalizations t) => t.syncSubtitle,
  L10nKeys.syncSectionIdentity: (AppLocalizations t) => t.syncSectionIdentity,
  L10nKeys.syncDeviceIdLabel: (AppLocalizations t) => t.syncDeviceIdLabel,
  L10nKeys.syncMachineCodeLabel: (AppLocalizations t) => t.syncMachineCodeLabel,
  L10nKeys.syncMachineCodeUnset: (AppLocalizations t) => t.syncMachineCodeUnset,
  L10nKeys.syncDisplayNameLabel: (AppLocalizations t) =>
      t.syncDisplayNameLabel,
  L10nKeys.syncSave: (AppLocalizations t) => t.syncSave,
  L10nKeys.syncSaved: (AppLocalizations t) => t.syncSaved,
  L10nKeys.syncSectionPassword: (AppLocalizations t) => t.syncSectionPassword,
  L10nKeys.syncPasswordLabel: (AppLocalizations t) => t.syncPasswordLabel,
  L10nKeys.syncPasswordHint: (AppLocalizations t) => t.syncPasswordHint,
  L10nKeys.syncPasswordSet: (AppLocalizations t) => t.syncPasswordSet,
  L10nKeys.syncPasswordUpdate: (AppLocalizations t) => t.syncPasswordUpdate,
  L10nKeys.syncPasswordNote: (AppLocalizations t) => t.syncPasswordNote,
  L10nKeys.syncPasswordEmpty: (AppLocalizations t) => t.syncPasswordEmpty,
  L10nKeys.syncPasswordDone: (AppLocalizations t) => t.syncPasswordDone,
  L10nKeys.syncSectionDiscover: (AppLocalizations t) => t.syncSectionDiscover,
  L10nKeys.syncScan: (AppLocalizations t) => t.syncScan,
  L10nKeys.syncScanning: (AppLocalizations t) => t.syncScanning,
  L10nKeys.syncScanEmpty: (AppLocalizations t) => t.syncScanEmpty,
  L10nKeys.syncScanTimeout: (AppLocalizations t) => t.syncScanTimeout,
  L10nKeys.syncScanFailed: (AppLocalizations t) => t.syncScanFailed,
  L10nKeys.syncScanPortInUse: (AppLocalizations t) => t.syncScanPortInUse,
  L10nKeys.syncScanBroadcastBlocked: (AppLocalizations t) =>
      t.syncScanBroadcastBlocked,
  L10nKeys.syncScanSendFailed: (AppLocalizations t) => t.syncScanSendFailed,
  L10nKeys.syncDiscoveryOnly: (AppLocalizations t) => t.syncDiscoveryOnly,
  L10nKeys.syncDiscoveryUnavailable: (AppLocalizations t) =>
      t.syncDiscoveryUnavailable,
  L10nKeys.syncAddressLabel: (AppLocalizations t) => t.syncAddressLabel,
  L10nKeys.syncPairAction: (AppLocalizations t) => t.syncPairAction,
  L10nKeys.syncPairTitle: (AppLocalizations t) => t.syncPairTitle,
  L10nKeys.syncPairMachineCode: (AppLocalizations t) => t.syncPairMachineCode,
  L10nKeys.syncPairPassword: (AppLocalizations t) => t.syncPairPassword,
  L10nKeys.syncPairConfirm: (AppLocalizations t) => t.syncPairConfirm,
  L10nKeys.syncCancel: (AppLocalizations t) => t.syncCancel,
  L10nKeys.syncPairBadMachineCode: (AppLocalizations t) =>
      t.syncPairBadMachineCode,
  L10nKeys.syncPairBadPassword: (AppLocalizations t) => t.syncPairBadPassword,
  L10nKeys.syncPairUnreachable: (AppLocalizations t) => t.syncPairUnreachable,
  L10nKeys.syncPairFailed: (AppLocalizations t) => t.syncPairFailed,
  L10nKeys.syncPairSuccess: (AppLocalizations t) => t.syncPairSuccess,
  L10nKeys.syncSectionPeers: (AppLocalizations t) => t.syncSectionPeers,
  L10nKeys.syncPeersEmpty: (AppLocalizations t) => t.syncPeersEmpty,
  L10nKeys.syncNeverSynced: (AppLocalizations t) => t.syncNeverSynced,
  L10nKeys.syncSyncNow: (AppLocalizations t) => t.syncSyncNow,
  L10nKeys.syncSyncing: (AppLocalizations t) => t.syncSyncing,
  L10nKeys.syncSyncOk: (AppLocalizations t) => t.syncSyncOk,
  L10nKeys.syncAppliedLabel: (AppLocalizations t) => t.syncAppliedLabel,
  L10nKeys.syncConflictsLabel: (AppLocalizations t) => t.syncConflictsLabel,
  L10nKeys.syncRemove: (AppLocalizations t) => t.syncRemove,
  L10nKeys.syncRemoveConfirm: (AppLocalizations t) => t.syncRemoveConfirm,
  L10nKeys.syncSectionServer: (AppLocalizations t) => t.syncSectionServer,
  L10nKeys.syncServerOn: (AppLocalizations t) => t.syncServerOn,
  L10nKeys.syncServerOff: (AppLocalizations t) => t.syncServerOff,
  L10nKeys.syncServerRunning: (AppLocalizations t) => t.syncServerRunning,
  L10nKeys.syncServerStopped: (AppLocalizations t) => t.syncServerStopped,
  L10nKeys.syncServerPort: (AppLocalizations t) => t.syncServerPort,
  L10nKeys.syncServerPortInUse: (AppLocalizations t) => t.syncServerPortInUse,
  L10nKeys.syncServerNeedPassword: (AppLocalizations t) =>
      t.syncServerNeedPassword,
  L10nKeys.syncSectionConflicts: (AppLocalizations t) =>
      t.syncSectionConflicts,
  L10nKeys.syncConflictEmpty: (AppLocalizations t) => t.syncConflictEmpty,
  L10nKeys.syncConflictTable: (AppLocalizations t) => t.syncConflictTable,
  L10nKeys.syncConflictField: (AppLocalizations t) => t.syncConflictField,
  L10nKeys.syncConflictLocal: (AppLocalizations t) => t.syncConflictLocal,
  L10nKeys.syncConflictRemote: (AppLocalizations t) => t.syncConflictRemote,
  L10nKeys.syncLoadFailed: (AppLocalizations t) => t.syncLoadFailed,
  // B80 · 同步页概览条 8 条
  L10nKeys.syncOverviewDevice: (AppLocalizations t) => t.syncOverviewDevice,
  L10nKeys.syncOverviewCredential: (AppLocalizations t) =>
      t.syncOverviewCredential,
  L10nKeys.syncOverviewServer: (AppLocalizations t) => t.syncOverviewServer,
  L10nKeys.syncOverviewPeers: (AppLocalizations t) => t.syncOverviewPeers,
  L10nKeys.syncOverviewConflicts: (AppLocalizations t) =>
      t.syncOverviewConflicts,
  L10nKeys.syncOverviewReady: (AppLocalizations t) => t.syncOverviewReady,
  L10nKeys.syncOverviewNotSet: (AppLocalizations t) => t.syncOverviewNotSet,
  L10nKeys.syncOverviewLoading: (AppLocalizations t) => t.syncOverviewLoading,
  // B82-Q 手机扫码配对 8 条
  L10nKeys.syncQrAction: (AppLocalizations t) => t.syncQrAction,
  L10nKeys.syncQrTitle: (AppLocalizations t) => t.syncQrTitle,
  L10nKeys.syncQrHint: (AppLocalizations t) => t.syncQrHint,
  L10nKeys.syncQrWarning: (AppLocalizations t) => t.syncQrWarning,
  L10nKeys.syncQrNoLan: (AppLocalizations t) => t.syncQrNoLan,
  L10nKeys.syncQrLanLabel: (AppLocalizations t) => t.syncQrLanLabel,
  L10nKeys.syncQrExpires: (AppLocalizations t) => t.syncQrExpires,
  L10nKeys.syncQrNeedServer: (AppLocalizations t) => t.syncQrNeedServer,
  // B81 WebDAV 通道 28 条
  L10nKeys.syncChannelLan: (AppLocalizations t) => t.syncChannelLan,
  L10nKeys.syncChannelWebDav: (AppLocalizations t) => t.syncChannelWebDav,
  L10nKeys.syncSectionWebDavServer: (AppLocalizations t) =>
      t.syncSectionWebDavServer,
  L10nKeys.syncWebDavHelp: (AppLocalizations t) => t.syncWebDavHelp,
  L10nKeys.syncWebDavHelpTitle: (AppLocalizations t) => t.syncWebDavHelpTitle,
  L10nKeys.syncWebDavHelpIntro: (AppLocalizations t) => t.syncWebDavHelpIntro,
  L10nKeys.syncWebDavHelpEndpoint: (AppLocalizations t) =>
      t.syncWebDavHelpEndpoint,
  L10nKeys.syncWebDavHelpUser: (AppLocalizations t) => t.syncWebDavHelpUser,
  L10nKeys.syncWebDavHelpPassword: (AppLocalizations t) =>
      t.syncWebDavHelpPassword,
  L10nKeys.syncWebDavHelpJianguoyun: (AppLocalizations t) =>
      t.syncWebDavHelpJianguoyun,
  L10nKeys.syncWebDavHelpLink: (AppLocalizations t) => t.syncWebDavHelpLink,
  L10nKeys.syncWebDavHelpImageCaption: (AppLocalizations t) =>
      t.syncWebDavHelpImageCaption,
  L10nKeys.syncWebDavEndpointLabel: (AppLocalizations t) =>
      t.syncWebDavEndpointLabel,
  L10nKeys.syncWebDavUserLabel: (AppLocalizations t) => t.syncWebDavUserLabel,
  L10nKeys.syncWebDavPasswordLabel: (AppLocalizations t) =>
      t.syncWebDavPasswordLabel,
  L10nKeys.syncWebDavPasswordNote: (AppLocalizations t) =>
      t.syncWebDavPasswordNote,
  L10nKeys.syncWebDavSave: (AppLocalizations t) => t.syncWebDavSave,
  L10nKeys.syncWebDavSaved: (AppLocalizations t) => t.syncWebDavSaved,
  L10nKeys.syncWebDavSaveFailed: (AppLocalizations t) => t.syncWebDavSaveFailed,
  L10nKeys.syncWebDavBadEndpoint: (AppLocalizations t) =>
      t.syncWebDavBadEndpoint,
  L10nKeys.syncWebDavTest: (AppLocalizations t) => t.syncWebDavTest,
  L10nKeys.syncWebDavTesting: (AppLocalizations t) => t.syncWebDavTesting,
  L10nKeys.syncWebDavTestOk: (AppLocalizations t) => t.syncWebDavTestOk,
  L10nKeys.syncSectionWebDavDevices: (AppLocalizations t) =>
      t.syncSectionWebDavDevices,
  L10nKeys.syncWebDavScanServer: (AppLocalizations t) => t.syncWebDavScanServer,
  L10nKeys.syncWebDavManualEntry: (AppLocalizations t) =>
      t.syncWebDavManualEntry,
  L10nKeys.syncWebDavScanEmpty: (AppLocalizations t) => t.syncWebDavScanEmpty,
  L10nKeys.syncWebDavPeerCodeLabel: (AppLocalizations t) =>
      t.syncWebDavPeerCodeLabel,
  L10nKeys.syncWebDavNeedMachineCode: (AppLocalizations t) =>
      t.syncWebDavNeedMachineCode,
  L10nKeys.syncWebDavUsePeer: (AppLocalizations t) => t.syncWebDavUsePeer,
  L10nKeys.syncWebDavUnauthorized: (AppLocalizations t) =>
      t.syncWebDavUnauthorized,
  L10nKeys.syncWebDavForbidden: (AppLocalizations t) => t.syncWebDavForbidden,
  L10nKeys.syncWebDavNotFound: (AppLocalizations t) => t.syncWebDavNotFound,
  L10nKeys.syncWebDavInsufficientStorage: (AppLocalizations t) =>
      t.syncWebDavInsufficientStorage,
  L10nKeys.syncWebDavTimeout: (AppLocalizations t) => t.syncWebDavTimeout,
  L10nKeys.syncWebDavUnreachable: (AppLocalizations t) =>
      t.syncWebDavUnreachable,
  L10nKeys.syncWebDavProtocol: (AppLocalizations t) => t.syncWebDavProtocol,
  L10nKeys.syncWebDavPairPasswordLabel: (AppLocalizations t) =>
      t.syncWebDavPairPasswordLabel,
  L10nKeys.syncWebDavPairPasswordNote: (AppLocalizations t) =>
      t.syncWebDavPairPasswordNote,
  L10nKeys.syncWebDavPair: (AppLocalizations t) => t.syncWebDavPair,
  L10nKeys.syncWebDavPairing: (AppLocalizations t) => t.syncWebDavPairing,
  L10nKeys.syncWebDavPaired: (AppLocalizations t) => t.syncWebDavPaired,
  L10nKeys.syncWebDavPairPasswordMissing: (AppLocalizations t) =>
      t.syncWebDavPairPasswordMissing,
  // 目标页 25 条（Task 65 UI 半批 B1：页壳 / 周视图 / 草稿滚动区）
  L10nKeys.goalsTitle: (AppLocalizations t) => t.goalsTitle,
  L10nKeys.goalsTabWeek: (AppLocalizations t) => t.goalsTabWeek,
  L10nKeys.goalsTabMonth: (AppLocalizations t) => t.goalsTabMonth,
  L10nKeys.goalsTabYear: (AppLocalizations t) => t.goalsTabYear,
  L10nKeys.goalsTabBlueprint: (AppLocalizations t) => t.goalsTabBlueprint,
  // 未完成目标上游面板 6 条（Batch 7 · D-72-c）
  L10nKeys.goalsUpstreamYearTitle: (AppLocalizations t) =>
      t.goalsUpstreamYearTitle,
  L10nKeys.goalsUpstreamMonthTitle: (AppLocalizations t) =>
      t.goalsUpstreamMonthTitle,
  L10nKeys.goalsUpstreamWeekTitle: (AppLocalizations t) =>
      t.goalsUpstreamWeekTitle,
  L10nKeys.goalsUpstreamAddHint: (AppLocalizations t) => t.goalsUpstreamAddHint,
  L10nKeys.goalsUpstreamEmpty: (AppLocalizations t) => t.goalsUpstreamEmpty,

  L10nKeys.goalsWeekSection: (AppLocalizations t) => t.goalsWeekSection,
  L10nKeys.goalsWeekEmpty: (AppLocalizations t) => t.goalsWeekEmpty,
  L10nKeys.goalsColumnOrder: (AppLocalizations t) => t.goalsColumnOrder,
  L10nKeys.goalsColumnGoal: (AppLocalizations t) => t.goalsColumnGoal,
  L10nKeys.goalsColumnQuadrant: (AppLocalizations t) => t.goalsColumnQuadrant,
  L10nKeys.goalsColumnDue: (AppLocalizations t) => t.goalsColumnDue,
  L10nKeys.goalsColumnDone: (AppLocalizations t) => t.goalsColumnDone,
  L10nKeys.goalsColumnServes: (AppLocalizations t) => t.goalsColumnServes,
  L10nKeys.goalsCompletion: (AppLocalizations t) => t.goalsCompletion,
  L10nKeys.goalsPlanItems: (AppLocalizations t) => t.goalsPlanItems,
  L10nKeys.goalsUnplaced: (AppLocalizations t) => t.goalsUnplaced,
  L10nKeys.goalsDraftSection: (AppLocalizations t) => t.goalsDraftSection,
  L10nKeys.goalsDraftEmpty: (AppLocalizations t) => t.goalsDraftEmpty,
  L10nKeys.goalsDraftConfirm: (AppLocalizations t) => t.goalsDraftConfirm,
  L10nKeys.goalsDraftSaved: (AppLocalizations t) => t.goalsDraftSaved,
  L10nKeys.goalsDraftCarryOver: (AppLocalizations t) => t.goalsDraftCarryOver,
  L10nKeys.goalsDraftFromMonthly: (AppLocalizations t) =>
      t.goalsDraftFromMonthly,
  L10nKeys.goalsPlaceholderMonth: (AppLocalizations t) =>
      t.goalsPlaceholderMonth,
  L10nKeys.goalsPlaceholderYear: (AppLocalizations t) => t.goalsPlaceholderYear,
  L10nKeys.goalsPlaceholderBlueprint: (AppLocalizations t) =>
      t.goalsPlaceholderBlueprint,
  // 目标页 58 条（Task 66 UI 半批 B2：状态 4 + 共用 2 + 月 17 + 年 17 + 蓝图 18）
  L10nKeys.goalStatusDraft: (AppLocalizations t) => t.goalStatusDraft,
  L10nKeys.goalStatusActive: (AppLocalizations t) => t.goalStatusActive,
  L10nKeys.goalStatusDone: (AppLocalizations t) => t.goalStatusDone,
  L10nKeys.goalStatusCancelled: (AppLocalizations t) => t.goalStatusCancelled,
  L10nKeys.goalSelfScore: (AppLocalizations t) => t.goalSelfScore,
  L10nKeys.goalDraftPending: (AppLocalizations t) => t.goalDraftPending,
  L10nKeys.goalMonthYearBar: (AppLocalizations t) => t.goalMonthYearBar,
  L10nKeys.goalMonthReviewSection: (AppLocalizations t) =>
      t.goalMonthReviewSection,
  L10nKeys.goalMonthReviewEmpty: (AppLocalizations t) => t.goalMonthReviewEmpty,
  L10nKeys.goalMonthReviewReason: (AppLocalizations t) =>
      t.goalMonthReviewReason,
  L10nKeys.goalMonthReviewReasonMissing: (AppLocalizations t) =>
      t.goalMonthReviewReasonMissing,
  L10nKeys.goalMonthImprove: (AppLocalizations t) => t.goalMonthImprove,
  L10nKeys.goalMonthImproveEmpty: (AppLocalizations t) =>
      t.goalMonthImproveEmpty,
  L10nKeys.goalMonthConvertDraft: (AppLocalizations t) =>
      t.goalMonthConvertDraft,
  L10nKeys.goalMonthGoalsSection: (AppLocalizations t) =>
      t.goalMonthGoalsSection,
  L10nKeys.goalMonthGoalsEmpty: (AppLocalizations t) => t.goalMonthGoalsEmpty,
  L10nKeys.goalMonthColumnCategory: (AppLocalizations t) =>
      t.goalMonthColumnCategory,
  L10nKeys.goalMonthColumnIndex: (AppLocalizations t) => t.goalMonthColumnIndex,
  L10nKeys.goalMonthColumnMethods: (AppLocalizations t) =>
      t.goalMonthColumnMethods,
  L10nKeys.goalMonthColumnDone: (AppLocalizations t) => t.goalMonthColumnDone,
  L10nKeys.goalMonthAdHoc: (AppLocalizations t) => t.goalMonthAdHoc,
  L10nKeys.goalMonthServesYearly: (AppLocalizations t) =>
      t.goalMonthServesYearly,
  L10nKeys.goalMonthDraftEmpty: (AppLocalizations t) => t.goalMonthDraftEmpty,
  L10nKeys.goalMonthPendingEmpty: (AppLocalizations t) =>
      t.goalMonthPendingEmpty,
  L10nKeys.goalYearGoalsSection: (AppLocalizations t) => t.goalYearGoalsSection,
  L10nKeys.goalYearGoalsEmpty: (AppLocalizations t) => t.goalYearGoalsEmpty,
  L10nKeys.goalYearColumnPeriod: (AppLocalizations t) => t.goalYearColumnPeriod,
  L10nKeys.goalYearMonthsSection: (AppLocalizations t) =>
      t.goalYearMonthsSection,
  L10nKeys.goalYearMonthColumn: (AppLocalizations t) => t.goalYearMonthColumn,
  L10nKeys.goalYearCellEmpty: (AppLocalizations t) => t.goalYearCellEmpty,
  L10nKeys.goalYearCellInputHint: (AppLocalizations t) =>
      t.goalYearCellInputHint,
  L10nKeys.goalYearCellAddDraft: (AppLocalizations t) => t.goalYearCellAddDraft,
  L10nKeys.goalYearReviewSection: (AppLocalizations t) =>
      t.goalYearReviewSection,
  L10nKeys.goalYearReviewDone: (AppLocalizations t) => t.goalYearReviewDone,
  L10nKeys.goalYearReviewScoreTotal: (AppLocalizations t) =>
      t.goalYearReviewScoreTotal,
  L10nKeys.goalYearReviewScoreAverage: (AppLocalizations t) =>
      t.goalYearReviewScoreAverage,
  L10nKeys.goalYearReviewSelfNote: (AppLocalizations t) =>
      t.goalYearReviewSelfNote,
  L10nKeys.goalYear8020Section: (AppLocalizations t) => t.goalYear8020Section,
  L10nKeys.goalYear8020Empty: (AppLocalizations t) => t.goalYear8020Empty,
  L10nKeys.goalYear8020Tracks: (AppLocalizations t) => t.goalYear8020Tracks,
  L10nKeys.goalYearDraftEmpty: (AppLocalizations t) => t.goalYearDraftEmpty,
  L10nKeys.goalBlueprintColumnGoal: (AppLocalizations t) =>
      t.goalBlueprintColumnGoal,
  L10nKeys.goalBlueprintHorizonUltimate: (AppLocalizations t) =>
      t.goalBlueprintHorizonUltimate,
  L10nKeys.goalBlueprintHorizonLong: (AppLocalizations t) =>
      t.goalBlueprintHorizonLong,
  L10nKeys.goalBlueprintHorizonMid: (AppLocalizations t) =>
      t.goalBlueprintHorizonMid,
  L10nKeys.goalBlueprintHorizonShort: (AppLocalizations t) =>
      t.goalBlueprintHorizonShort,
  L10nKeys.goalBlueprintHorizonNear: (AppLocalizations t) =>
      t.goalBlueprintHorizonNear,
  L10nKeys.goalBlueprintHorizonUltimateSpan: (AppLocalizations t) =>
      t.goalBlueprintHorizonUltimateSpan,
  L10nKeys.goalBlueprintHorizonLongSpan: (AppLocalizations t) =>
      t.goalBlueprintHorizonLongSpan,
  L10nKeys.goalBlueprintHorizonMidSpan: (AppLocalizations t) =>
      t.goalBlueprintHorizonMidSpan,
  L10nKeys.goalBlueprintHorizonShortSpan: (AppLocalizations t) =>
      t.goalBlueprintHorizonShortSpan,
  L10nKeys.goalBlueprintDonePrefix: (AppLocalizations t) =>
      t.goalBlueprintDonePrefix,
  L10nKeys.goalBlueprintPeriodTitle: (AppLocalizations t) =>
      t.goalBlueprintPeriodTitle,
  L10nKeys.goalBlueprintPeriodStart: (AppLocalizations t) =>
      t.goalBlueprintPeriodStart,
  L10nKeys.goalBlueprintPeriodEnd: (AppLocalizations t) =>
      t.goalBlueprintPeriodEnd,
  L10nKeys.goalBlueprintBlankRowHint: (AppLocalizations t) =>
      t.goalBlueprintBlankRowHint,
  L10nKeys.goalBlueprintActionsCount: (AppLocalizations t) =>
      t.goalBlueprintActionsCount,
  L10nKeys.goalBlueprintWeeklyTarget: (AppLocalizations t) =>
      t.goalBlueprintWeeklyTarget,
  L10nKeys.goalSplitDialogTitle: (AppLocalizations t) => t.goalSplitDialogTitle,
  L10nKeys.goalSplitDialogHint: (AppLocalizations t) => t.goalSplitDialogHint,
  L10nKeys.goalSplitDialogTargetLabel: (AppLocalizations t) =>
      t.goalSplitDialogTargetLabel,
  L10nKeys.goalSplitDialogAddRow: (AppLocalizations t) =>
      t.goalSplitDialogAddRow,
  L10nKeys.goalSplitDialogRemoveRow: (AppLocalizations t) =>
      t.goalSplitDialogRemoveRow,
  L10nKeys.goalSplitDialogConfirm: (AppLocalizations t) =>
      t.goalSplitDialogConfirm,
  L10nKeys.goalSplitDialogEmptyRow: (AppLocalizations t) =>
      t.goalSplitDialogEmptyRow,
  L10nKeys.goalSplitDialogSaved: (AppLocalizations t) => t.goalSplitDialogSaved,
  L10nKeys.goalSplitDialogFailed: (AppLocalizations t) =>
      t.goalSplitDialogFailed,
  L10nKeys.goalSplitTargetYearly: (AppLocalizations t) =>
      t.goalSplitTargetYearly,
  L10nKeys.goalSplitTargetTodo: (AppLocalizations t) => t.goalSplitTargetTodo,
  L10nKeys.goalSplitDialogNote: (AppLocalizations t) => t.goalSplitDialogNote,
  L10nKeys.goalBlueprintBalanceSection: (AppLocalizations t) =>
      t.goalBlueprintBalanceSection,
  L10nKeys.goalBlueprintBalanceEmpty: (AppLocalizations t) =>
      t.goalBlueprintBalanceEmpty,
  L10nKeys.goalBlueprintBalanceHabit: (AppLocalizations t) =>
      t.goalBlueprintBalanceHabit,
  // 蓝图页目标编辑 12 条（B8-W1）
  L10nKeys.goalBlueprintAddGoal: (AppLocalizations t) => t.goalBlueprintAddGoal,
  L10nKeys.goalBlueprintAddSymbol: (AppLocalizations t) =>
      t.goalBlueprintAddSymbol,
  L10nKeys.goalBlueprintSplit: (AppLocalizations t) => t.goalBlueprintSplit,
  L10nKeys.goalBlueprintShortTabNote: (AppLocalizations t) =>
      t.goalBlueprintShortTabNote,
  L10nKeys.goalBlueprintEditGoal: (AppLocalizations t) =>
      t.goalBlueprintEditGoal,
  L10nKeys.goalBlueprintDeleteGoal: (AppLocalizations t) =>
      t.goalBlueprintDeleteGoal,
  L10nKeys.goalBlueprintGoalSaved: (AppLocalizations t) =>
      t.goalBlueprintGoalSaved,
  L10nKeys.goalBlueprintGoalDeleted: (AppLocalizations t) =>
      t.goalBlueprintGoalDeleted,
  L10nKeys.goalBlueprintFieldDomain: (AppLocalizations t) =>
      t.goalBlueprintFieldDomain,
  L10nKeys.goalBlueprintFieldHorizon: (AppLocalizations t) =>
      t.goalBlueprintFieldHorizon,
  L10nKeys.goalBlueprintFieldNote: (AppLocalizations t) =>
      t.goalBlueprintFieldNote,
  L10nKeys.goalBlueprintFieldKeywords: (AppLocalizations t) =>
      t.goalBlueprintFieldKeywords,
  L10nKeys.goalBlueprintFieldDue: (AppLocalizations t) =>
      t.goalBlueprintFieldDue,
  L10nKeys.goalBlueprintFieldUnset: (AppLocalizations t) =>
      t.goalBlueprintFieldUnset,
  L10nKeys.goalBlueprintFieldDueInvalid: (AppLocalizations t) =>
      t.goalBlueprintFieldDueInvalid,
  // 个人品牌管理 54 条（B9 W1）
  L10nKeys.goalBrandSection: (AppLocalizations t) => t.goalBrandSection,
  L10nKeys.goalBrandSave: (AppLocalizations t) => t.goalBrandSave,
  L10nKeys.goalBrandSaved: (AppLocalizations t) => t.goalBrandSaved,
  L10nKeys.goalBrandSaveFailed: (AppLocalizations t) => t.goalBrandSaveFailed,
  L10nKeys.goalBrandEmpty: (AppLocalizations t) => t.goalBrandEmpty,
  L10nKeys.goalBrandTitleLabel: (AppLocalizations t) => t.goalBrandTitleLabel,
  L10nKeys.goalBrandNoteLabel: (AppLocalizations t) => t.goalBrandNoteLabel,
  L10nKeys.goalBrandFacetNavLabel: (AppLocalizations t) =>
      t.goalBrandFacetNavLabel,
  L10nKeys.goalBlueprintBandKicker: (AppLocalizations t) =>
      t.goalBlueprintBandKicker,
  L10nKeys.goalBlueprintBandSubtitle: (AppLocalizations t) =>
      t.goalBlueprintBandSubtitle,
  L10nKeys.goalBlueprintBandBrand: (AppLocalizations t) =>
      t.goalBlueprintBandBrand,
  L10nKeys.goalBrandGuideTitle: (AppLocalizations t) => t.goalBrandGuideTitle,
  L10nKeys.goalBrandGuideFormula: (AppLocalizations t) =>
      t.goalBrandGuideFormula,
  L10nKeys.goalBrandGuideLayers: (AppLocalizations t) => t.goalBrandGuideLayers,
  L10nKeys.goalBrandGuideMethod: (AppLocalizations t) => t.goalBrandGuideMethod,
  L10nKeys.goalBrandGuidePbe: (AppLocalizations t) => t.goalBrandGuidePbe,
  L10nKeys.goalBrandGuideToggle: (AppLocalizations t) => t.goalBrandGuideToggle,
  L10nKeys.goalBrandFacetStatement: (AppLocalizations t) =>
      t.goalBrandFacetStatement,
  L10nKeys.goalBrandFacetStatementHint: (AppLocalizations t) =>
      t.goalBrandFacetStatementHint,
  L10nKeys.goalBrandFacetStatementExample: (AppLocalizations t) =>
      t.goalBrandFacetStatementExample,
  L10nKeys.goalBrandFacetStatementCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetStatementCounterExample,
  L10nKeys.goalBrandFacetWord: (AppLocalizations t) => t.goalBrandFacetWord,
  L10nKeys.goalBrandFacetWordHint: (AppLocalizations t) =>
      t.goalBrandFacetWordHint,
  L10nKeys.goalBrandFacetWordExample: (AppLocalizations t) =>
      t.goalBrandFacetWordExample,
  L10nKeys.goalBrandFacetWordCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetWordCounterExample,
  L10nKeys.goalBrandFacetAudience: (AppLocalizations t) =>
      t.goalBrandFacetAudience,
  L10nKeys.goalBrandFacetAudienceHint: (AppLocalizations t) =>
      t.goalBrandFacetAudienceHint,
  L10nKeys.goalBrandFacetAudienceExample: (AppLocalizations t) =>
      t.goalBrandFacetAudienceExample,
  L10nKeys.goalBrandFacetAudienceCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetAudienceCounterExample,
  L10nKeys.goalBrandFacetPromise: (AppLocalizations t) =>
      t.goalBrandFacetPromise,
  L10nKeys.goalBrandFacetPromiseHint: (AppLocalizations t) =>
      t.goalBrandFacetPromiseHint,
  L10nKeys.goalBrandFacetPromiseExample: (AppLocalizations t) =>
      t.goalBrandFacetPromiseExample,
  L10nKeys.goalBrandFacetPromiseCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetPromiseCounterExample,
  L10nKeys.goalBrandFacetCost: (AppLocalizations t) => t.goalBrandFacetCost,
  L10nKeys.goalBrandFacetCostHint: (AppLocalizations t) =>
      t.goalBrandFacetCostHint,
  L10nKeys.goalBrandFacetCostExample: (AppLocalizations t) =>
      t.goalBrandFacetCostExample,
  L10nKeys.goalBrandFacetCostCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetCostCounterExample,
  L10nKeys.goalBrandFacetEvidence: (AppLocalizations t) =>
      t.goalBrandFacetEvidence,
  L10nKeys.goalBrandFacetEvidenceHint: (AppLocalizations t) =>
      t.goalBrandFacetEvidenceHint,
  L10nKeys.goalBrandFacetEvidenceExample: (AppLocalizations t) =>
      t.goalBrandFacetEvidenceExample,
  L10nKeys.goalBrandFacetEvidenceCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetEvidenceCounterExample,
  L10nKeys.goalBrandFacetContrast: (AppLocalizations t) =>
      t.goalBrandFacetContrast,
  L10nKeys.goalBrandFacetContrastHint: (AppLocalizations t) =>
      t.goalBrandFacetContrastHint,
  L10nKeys.goalBrandFacetContrastExample: (AppLocalizations t) =>
      t.goalBrandFacetContrastExample,
  L10nKeys.goalBrandFacetContrastCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetContrastCounterExample,
  L10nKeys.goalBrandFacetStrength: (AppLocalizations t) =>
      t.goalBrandFacetStrength,
  L10nKeys.goalBrandFacetStrengthHint: (AppLocalizations t) =>
      t.goalBrandFacetStrengthHint,
  L10nKeys.goalBrandFacetStrengthExample: (AppLocalizations t) =>
      t.goalBrandFacetStrengthExample,
  L10nKeys.goalBrandFacetStrengthCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetStrengthCounterExample,
  L10nKeys.goalBrandFacetErrc: (AppLocalizations t) => t.goalBrandFacetErrc,
  L10nKeys.goalBrandFacetErrcHint: (AppLocalizations t) =>
      t.goalBrandFacetErrcHint,
  L10nKeys.goalBrandFacetErrcExample: (AppLocalizations t) =>
      t.goalBrandFacetErrcExample,
  L10nKeys.goalBrandFacetErrcCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetErrcCounterExample,
  L10nKeys.goalBrandFacetIdentity: (AppLocalizations t) =>
      t.goalBrandFacetIdentity,
  L10nKeys.goalBrandFacetIdentityHint: (AppLocalizations t) =>
      t.goalBrandFacetIdentityHint,
  L10nKeys.goalBrandFacetIdentityExample: (AppLocalizations t) =>
      t.goalBrandFacetIdentityExample,
  L10nKeys.goalBrandFacetIdentityCounterExample: (AppLocalizations t) =>
      t.goalBrandFacetIdentityCounterExample,
  // B10-D1 个人定位 10 条
  L10nKeys.goalPositionSection: (AppLocalizations t) => t.goalPositionSection,
  L10nKeys.goalPositionValuesTitle: (AppLocalizations t) =>
      t.goalPositionValuesTitle,
  L10nKeys.goalPositionValuesHint: (AppLocalizations t) =>
      t.goalPositionValuesHint,
  L10nKeys.goalPositionStrengthsTitle: (AppLocalizations t) =>
      t.goalPositionStrengthsTitle,
  L10nKeys.goalPositionStrengthsHint: (AppLocalizations t) =>
      t.goalPositionStrengthsHint,
  L10nKeys.goalPositionValueTitle: (AppLocalizations t) =>
      t.goalPositionValueTitle,
  L10nKeys.goalPositionValueHint: (AppLocalizations t) =>
      t.goalPositionValueHint,
  L10nKeys.goalPositionProofTitle: (AppLocalizations t) =>
      t.goalPositionProofTitle,
  L10nKeys.goalPositionProofHint: (AppLocalizations t) =>
      t.goalPositionProofHint,
  L10nKeys.goalPositionTagsTitle: (AppLocalizations t) =>
      t.goalPositionTagsTitle,
  L10nKeys.goalPositionTagsToggle: (AppLocalizations t) =>
      t.goalPositionTagsToggle,
  // 应用外壳 29 条（Task 61 的 23 条 + Task 64 的 2 条 + Task 72 的 3 条
  // + B16 的 1 条「学习」）
  L10nKeys.shellNavToday: (AppLocalizations t) => t.shellNavToday,
  L10nKeys.shellNavInbox: (AppLocalizations t) => t.shellNavInbox,
  L10nKeys.shellNavHabits: (AppLocalizations t) => t.shellNavHabits,
  // 习惯管理页 16 条（B41 / B2）
  L10nKeys.habitManagerTitle: (AppLocalizations t) => t.habitManagerTitle,
  L10nKeys.habitManagerAdd: (AppLocalizations t) => t.habitManagerAdd,
  L10nKeys.habitManagerEditTitle: (AppLocalizations t) => t.habitManagerEditTitle,
  L10nKeys.habitManagerEmpty: (AppLocalizations t) => t.habitManagerEmpty,
  L10nKeys.habitManagerCancel: (AppLocalizations t) => t.habitManagerCancel,
  L10nKeys.habitManagerNameLabel: (AppLocalizations t) => t.habitManagerNameLabel,
  L10nKeys.habitManagerNameRequired: (AppLocalizations t) =>
      t.habitManagerNameRequired,
  L10nKeys.habitManagerDescriptionLabel: (AppLocalizations t) =>
      t.habitManagerDescriptionLabel,
  L10nKeys.habitManagerFrequencyLabel: (AppLocalizations t) =>
      t.habitManagerFrequencyLabel,
  L10nKeys.habitManagerFrequencyNone: (AppLocalizations t) =>
      t.habitManagerFrequencyNone,
  L10nKeys.habitManagerFrequencyDay: (AppLocalizations t) =>
      t.habitManagerFrequencyDay,
  L10nKeys.habitManagerFrequencyWeek: (AppLocalizations t) =>
      t.habitManagerFrequencyWeek,
  L10nKeys.habitManagerFrequencyMonth: (AppLocalizations t) =>
      t.habitManagerFrequencyMonth,
  L10nKeys.habitManagerCheckinToday: (AppLocalizations t) =>
      t.habitManagerCheckinToday,
  L10nKeys.habitManagerChartTitle: (AppLocalizations t) =>
      t.habitManagerChartTitle,
  L10nKeys.habitManagerChartEmpty: (AppLocalizations t) =>
      t.habitManagerChartEmpty,
  // B42 / B2：习惯打卡与图表图例 6 条 getter
  L10nKeys.habitManagerCheckin: (AppLocalizations t) => t.habitManagerCheckin,
  L10nKeys.habitManagerCheckinUndo: (AppLocalizations t) =>
      t.habitManagerCheckinUndo,
  L10nKeys.habitManagerChartUnitDay: (AppLocalizations t) =>
      t.habitManagerChartUnitDay,
  L10nKeys.habitManagerChartUnitWeek: (AppLocalizations t) =>
      t.habitManagerChartUnitWeek,
  L10nKeys.habitManagerChartMet: (AppLocalizations t) =>
      t.habitManagerChartMet,
  L10nKeys.habitManagerChartUnmet: (AppLocalizations t) =>
      t.habitManagerChartUnmet,
  L10nKeys.shellNavProjects: (AppLocalizations t) => t.shellNavProjects,
  L10nKeys.shellNavCalendar: (AppLocalizations t) => t.shellNavCalendar,
  L10nKeys.shellNavSettings: (AppLocalizations t) => t.shellNavSettings,
  L10nKeys.shellNavGoals: (AppLocalizations t) => t.shellNavGoals,
  // 左栏第 7 项「蓝图」2 条（Batch 7 · D-72-a / D-72-b）
  L10nKeys.shellNavBlueprint: (AppLocalizations t) => t.shellNavBlueprint,
  L10nKeys.shellNavLearning: (AppLocalizations t) => t.shellNavLearning,
  // 左栏第 9 项「心态」与占位页正文（B42 / B1）
  L10nKeys.shellNavMood: (AppLocalizations t) => t.shellNavMood,
  L10nKeys.moodPlaceholder: (AppLocalizations t) => t.moodPlaceholder,
  L10nKeys.shellNavBlueprintDesc: (AppLocalizations t) =>
      t.shellNavBlueprintDesc,
  L10nKeys.shellShortcutsTitle: (AppLocalizations t) => t.shellShortcutsTitle,
  L10nKeys.shellPageSwitch: (AppLocalizations t) => t.shellPageSwitch,
  L10nKeys.shellKeyAddEntry: (AppLocalizations t) => t.shellKeyAddEntry,
  L10nKeys.shellKeyCheckFirstHabit: (AppLocalizations t) =>
      t.shellKeyCheckFirstHabit,
  L10nKeys.shellKeySwitchDate: (AppLocalizations t) => t.shellKeySwitchDate,
  L10nKeys.shellKeyToggleCheck: (AppLocalizations t) => t.shellKeyToggleCheck,
  L10nKeys.shellKeyExpandBackfill: (AppLocalizations t) =>
      t.shellKeyExpandBackfill,
  L10nKeys.shellKeyClosePopup: (AppLocalizations t) => t.shellKeyClosePopup,
  L10nKeys.shellKeySwitchTab: (AppLocalizations t) => t.shellKeySwitchTab,
  L10nKeys.shellKeyGoProjects: (AppLocalizations t) => t.shellKeyGoProjects,
  L10nKeys.shellKeyGoGoals: (AppLocalizations t) => t.shellKeyGoGoals,
  L10nKeys.shellKeyGoBlueprint: (AppLocalizations t) => t.shellKeyGoBlueprint,
  // B120 全局检索 9 条
  L10nKeys.shellKeySearch: (AppLocalizations t) => t.shellKeySearch,
  L10nKeys.shellSearchHint: (AppLocalizations t) => t.shellSearchHint,
  L10nKeys.shellSearchEmptyQuery: (AppLocalizations t) =>
      t.shellSearchEmptyQuery,
  L10nKeys.shellSearchNoResults: (AppLocalizations t) =>
      t.shellSearchNoResults,
  L10nKeys.shellSearchLoading: (AppLocalizations t) => t.shellSearchLoading,
  L10nKeys.shellSearchGroupLog: (AppLocalizations t) => t.shellSearchGroupLog,
  L10nKeys.shellSearchGroupPlan: (AppLocalizations t) => t.shellSearchGroupPlan,
  L10nKeys.shellSearchGroupTodo: (AppLocalizations t) => t.shellSearchGroupTodo,
  L10nKeys.shellSearchGroupGoal: (AppLocalizations t) => t.shellSearchGroupGoal,
  L10nKeys.shellSearchGroupProject: (AppLocalizations t) =>
      t.shellSearchGroupProject,
  L10nKeys.shellSearchGroupLearning: (AppLocalizations t) =>
      t.shellSearchGroupLearning,
  L10nKeys.shellSearchGroupHabit: (AppLocalizations t) =>
      t.shellSearchGroupHabit,
  L10nKeys.shellSearchGroupRecurring: (AppLocalizations t) =>
      t.shellSearchGroupRecurring,
  // B124 全局检索 v5 联系人纪念日分组标签 1 条
  L10nKeys.shellSearchGroupContact: (AppLocalizations t) =>
      t.shellSearchGroupContact,
  // B122 全局检索分组展开/收起 2 条
  L10nKeys.shellSearchShowAll: (AppLocalizations t) => t.shellSearchShowAll,
  L10nKeys.shellSearchCollapse: (AppLocalizations t) => t.shellSearchCollapse,
  L10nKeys.shellPanelTodoList: (AppLocalizations t) => t.shellPanelTodoList,
  L10nKeys.shellPanelAddTodo: (AppLocalizations t) => t.shellPanelAddTodo,
  L10nKeys.shellPanelHabitOverview: (AppLocalizations t) =>
      t.shellPanelHabitOverview,
  L10nKeys.shellPanelAddHabit: (AppLocalizations t) => t.shellPanelAddHabit,
  L10nKeys.shellPanelRecurringTasks: (AppLocalizations t) =>
      t.shellPanelRecurringTasks,
  L10nKeys.shellPanelAddRecurringTask: (AppLocalizations t) =>
      t.shellPanelAddRecurringTask,
  L10nKeys.shellPanelLoopHint: (AppLocalizations t) => t.shellPanelLoopHint,
  // 跨页共用 7 条
  L10nKeys.commonCancel: (AppLocalizations t) => t.cancel,
  L10nKeys.commonConfirm: (AppLocalizations t) => t.confirm,
  L10nKeys.commonExecutablePath: (AppLocalizations t) => t.executablePath,
  L10nKeys.commonOperationFailed: (AppLocalizations t) => t.operationFailed,
  L10nKeys.commonCopy: (AppLocalizations t) => t.copy,
  L10nKeys.commonCopied: (AppLocalizations t) => t.copied,
  L10nKeys.commonOpen: (AppLocalizations t) => t.open,
  // 域层文案 12 条（四象限 label/shortLabel + ABC label + 未分级）
  L10nKeys.domainQuadrantQ1Label: (AppLocalizations t) => t.quadrantQ1Label,
  L10nKeys.domainQuadrantQ1ShortLabel: (AppLocalizations t) =>
      t.quadrantQ1ShortLabel,
  L10nKeys.domainQuadrantQ2Label: (AppLocalizations t) => t.quadrantQ2Label,
  L10nKeys.domainQuadrantQ2ShortLabel: (AppLocalizations t) =>
      t.quadrantQ2ShortLabel,
  L10nKeys.domainQuadrantQ3Label: (AppLocalizations t) => t.quadrantQ3Label,
  L10nKeys.domainQuadrantQ3ShortLabel: (AppLocalizations t) =>
      t.quadrantQ3ShortLabel,
  L10nKeys.domainQuadrantQ4Label: (AppLocalizations t) => t.quadrantQ4Label,
  L10nKeys.domainQuadrantQ4ShortLabel: (AppLocalizations t) =>
      t.quadrantQ4ShortLabel,
  L10nKeys.domainAbcALabel: (AppLocalizations t) => t.abcALabel,
  L10nKeys.domainAbcBLabel: (AppLocalizations t) => t.abcBLabel,
  L10nKeys.domainAbcCLabel: (AppLocalizations t) => t.abcCLabel,
  L10nKeys.domainPriorityUnsetLabel: (AppLocalizations t) =>
      t.priorityUnsetLabel,
  // 项目页 48 条（Task 56 新增 17 条 + Task 57 新增 11 条 + 补轮 3 条 +
  // Task 59 新增 11 条 + Stage 4 新增 7 条）
  L10nKeys.projectsTitle: (AppLocalizations t) => t.projectsTitle,
  L10nKeys.projectsSubtitle: (AppLocalizations t) => t.projectsSubtitle,
  L10nKeys.projectsEmpty: (AppLocalizations t) => t.projectsEmpty,
  L10nKeys.projectsNewProjectAction: (AppLocalizations t) =>
      t.projectsNewProjectAction,
  L10nKeys.projectsNameHint: (AppLocalizations t) => t.projectsNameHint,
  L10nKeys.projectsGoalHint: (AppLocalizations t) => t.projectsGoalHint,
  L10nKeys.projectsStartHint: (AppLocalizations t) => t.projectsStartHint,
  L10nKeys.projectsEndHint: (AppLocalizations t) => t.projectsEndHint,
  L10nKeys.projectsTaskTitleHint: (AppLocalizations t) =>
      t.projectsTaskTitleHint,
  L10nKeys.projectsTargetDateHint: (AppLocalizations t) =>
      t.projectsTargetDateHint,
  // B22 新增 3 条：任务起止双日期
  L10nKeys.projectsTaskRangePlaceholder: (AppLocalizations t) =>
      t.projectsTaskRangePlaceholder,
  L10nKeys.projectsTaskRangeRequired: (AppLocalizations t) =>
      t.projectsTaskRangeRequired,
  L10nKeys.projectsDateRangeInvalid: (AppLocalizations t) =>
      t.projectsDateRangeInvalid,
  L10nKeys.projectsAddTaskAction: (AppLocalizations t) =>
      t.projectsAddTaskAction,
  L10nKeys.projectsRescheduleAction: (AppLocalizations t) =>
      t.projectsRescheduleAction,
  L10nKeys.projectsUnscheduled: (AppLocalizations t) => t.projectsUnscheduled,
  L10nKeys.projectsNoTask: (AppLocalizations t) => t.projectsNoTask,
  L10nKeys.projectsNoDateRange: (AppLocalizations t) => t.projectsNoDateRange,
  L10nKeys.projectsEmptyChart: (AppLocalizations t) => t.projectsEmptyChart,
  L10nKeys.projectsScheduleTodayAction: (AppLocalizations t) =>
      t.projectsScheduleTodayAction,
  L10nKeys.projectsScheduledOn: (AppLocalizations t) => t.projectsScheduledOn,
  L10nKeys.projectsIncrementTitle: (AppLocalizations t) =>
      t.projectsIncrementTitle,
  L10nKeys.projectsIncrementEmptyAction: (AppLocalizations t) =>
      t.projectsIncrementEmptyAction,
  L10nKeys.projectsIncrementProgressHint: (AppLocalizations t) =>
      t.projectsIncrementProgressHint,
  L10nKeys.projectsIncrementBlockersHint: (AppLocalizations t) =>
      t.projectsIncrementBlockersHint,
  L10nKeys.projectsIncrementNextStepHint: (AppLocalizations t) =>
      t.projectsIncrementNextStepHint,
  L10nKeys.projectsIncrementAddAction: (AppLocalizations t) =>
      t.projectsIncrementAddAction,
  L10nKeys.projectsIncrementToTodayAction: (AppLocalizations t) =>
      t.projectsIncrementToTodayAction,
  L10nKeys.projectsIncrementAppendOnly: (AppLocalizations t) =>
      t.projectsIncrementAppendOnly,
  L10nKeys.projectsMilestoneOverdue: (AppLocalizations t) =>
      t.projectsMilestoneOverdue,
  // Task 57 补轮 3 条：摘录标注 + 回原文入口
  L10nKeys.projectsIncrementExcerptTag: (AppLocalizations t) =>
      t.projectsIncrementExcerptTag,
  L10nKeys.projectsIncrementExcerptHint: (AppLocalizations t) =>
      t.projectsIncrementExcerptHint,
  L10nKeys.projectsIncrementOpenOriginalAction: (AppLocalizations t) =>
      t.projectsIncrementOpenOriginalAction,
  // Task 59 共 11 条：领域分布面板 + 所属领域字段
  L10nKeys.projectsDomainStatsTitle: (AppLocalizations t) =>
      t.projectsDomainStatsTitle,
  L10nKeys.projectsDomainStatsUncategorized: (AppLocalizations t) =>
      t.projectsDomainStatsUncategorized,
  L10nKeys.projectsDomainStatsCount: (AppLocalizations t) =>
      t.projectsDomainStatsCount,
  L10nKeys.projectsDomainFieldLabel: (AppLocalizations t) =>
      t.projectsDomainFieldLabel,
  L10nKeys.projectsDomainUnset: (AppLocalizations t) => t.projectsDomainUnset,
  L10nKeys.projectsDomainCareer: (AppLocalizations t) => t.projectsDomainCareer,
  L10nKeys.projectsDomainWealth: (AppLocalizations t) => t.projectsDomainWealth,
  L10nKeys.projectsDomainFamily: (AppLocalizations t) => t.projectsDomainFamily,
  L10nKeys.projectsDomainLearning: (AppLocalizations t) =>
      t.projectsDomainLearning,
  L10nKeys.projectsDomainSocial: (AppLocalizations t) => t.projectsDomainSocial,
  L10nKeys.projectsDomainHealth: (AppLocalizations t) => t.projectsDomainHealth,
  // 校验失败 / 实体缺失 7 条（Stage 4：英文态可见中文收口）
  L10nKeys.projectsInvalidDateFormat: (AppLocalizations t) =>
      t.projectsInvalidDateFormat,
  L10nKeys.projectsDateNotExist: (AppLocalizations t) => t.projectsDateNotExist,
  L10nKeys.projectsNameRequired: (AppLocalizations t) => t.projectsNameRequired,
  L10nKeys.projectsTaskTitleRequired: (AppLocalizations t) =>
      t.projectsTaskTitleRequired,
  L10nKeys.projectsProgressRequired: (AppLocalizations t) =>
      t.projectsProgressRequired,
  L10nKeys.projectsMilestoneMissing: (AppLocalizations t) =>
      t.projectsMilestoneMissing,
  L10nKeys.projectsProjectMissing: (AppLocalizations t) =>
      t.projectsProjectMissing,
  L10nKeys.projectsSourceTypeInvalid: (AppLocalizations t) =>
      t.projectsSourceTypeInvalid,
  L10nKeys.projectsTaskDoneAction: (AppLocalizations t) =>
      t.projectsTaskDoneAction,
  L10nKeys.projectsTaskUndoneAction: (AppLocalizations t) =>
      t.projectsTaskUndoneAction,
  L10nKeys.projectsTaskAchievedBadge: (AppLocalizations t) =>
      t.projectsTaskAchievedBadge,
  L10nKeys.projectsTaskDoneFailed: (AppLocalizations t) =>
      t.projectsTaskDoneFailed,
  L10nKeys.projectsGanttResizeStartHint: (AppLocalizations t) =>
      t.projectsGanttResizeStartHint,
  L10nKeys.projectsGanttResizeEndHint: (AppLocalizations t) =>
      t.projectsGanttResizeEndHint,
  // 日历与日期 16 条（Task 61：日历页 / 月视图 / 日期条 / 日期选择弹层）
  L10nKeys.calendarPageTitle: (AppLocalizations t) => t.calendarPageTitle,
  L10nKeys.calendarPrevMonth: (AppLocalizations t) => t.calendarPrevMonth,
  L10nKeys.calendarNextMonth: (AppLocalizations t) => t.calendarNextMonth,
  L10nKeys.calendarTodayBadge: (AppLocalizations t) => t.calendarTodayBadge,
  L10nKeys.calendarPrevDay: (AppLocalizations t) => t.calendarPrevDay,
  L10nKeys.calendarNextDay: (AppLocalizations t) => t.calendarNextDay,
  L10nKeys.calendarBackfillMode: (AppLocalizations t) => t.calendarBackfillMode,
  L10nKeys.calendarPrePlanMode: (AppLocalizations t) => t.calendarPrePlanMode,
  L10nKeys.calendarPickerPrevMonth: (AppLocalizations t) =>
      t.calendarPickerPrevMonth,
  L10nKeys.calendarPickerNextMonth: (AppLocalizations t) =>
      t.calendarPickerNextMonth,
  L10nKeys.calendarToday: (AppLocalizations t) => t.calendarToday,
  L10nKeys.calendarYesterday: (AppLocalizations t) => t.calendarYesterday,
  L10nKeys.calendarDayBeforeYesterday: (AppLocalizations t) =>
      t.calendarDayBeforeYesterday,
  L10nKeys.calendarTomorrow: (AppLocalizations t) => t.calendarTomorrow,
  L10nKeys.calendarThisWeek: (AppLocalizations t) => t.calendarThisWeek,
  L10nKeys.calendarNoDeadline: (AppLocalizations t) => t.calendarNoDeadline,
  // 月视图小结行 / 图例 / 格子状态词 5 条（方案 A 脊线格补齐）
  L10nKeys.calendarStateSealed: (AppLocalizations t) => t.calendarStateSealed,
  L10nKeys.calendarStateGap: (AppLocalizations t) => t.calendarStateGap,
  L10nKeys.calendarStateUnrecorded: (AppLocalizations t) =>
      t.calendarStateUnrecorded,
  L10nKeys.calendarStateFuture: (AppLocalizations t) => t.calendarStateFuture,
  L10nKeys.calendarStateOtherMonth: (AppLocalizations t) =>
      t.calendarStateOtherMonth,
  // 月视图抬头「格律」稿 5 条（B101）
  L10nKeys.calendarStatElapsed: (AppLocalizations t) => t.calendarStatElapsed,
  L10nKeys.calendarStatSealed: (AppLocalizations t) => t.calendarStatSealed,
  L10nKeys.calendarStatGaps: (AppLocalizations t) => t.calendarStatGaps,
  L10nKeys.calendarStatUnrecorded: (AppLocalizations t) =>
      t.calendarStatUnrecorded,
  L10nKeys.calendarLegendUnrecorded: (AppLocalizations t) =>
      t.calendarLegendUnrecorded,
  // 日历页右栏 16 条（B87 第三批）
  L10nKeys.calendarRailTitleMonth: (AppLocalizations t) =>
      t.calendarRailTitleMonth,
  L10nKeys.calendarRailTitleTodo: (AppLocalizations t) =>
      t.calendarRailTitleTodo,
  L10nKeys.calendarRailTitleLegend: (AppLocalizations t) =>
      t.calendarRailTitleLegend,
  L10nKeys.calendarRailLabelGap: (AppLocalizations t) =>
      t.calendarRailLabelGap,
  L10nKeys.calendarRailLabelStreak: (AppLocalizations t) =>
      t.calendarRailLabelStreak,
  L10nKeys.calendarRailRateUnit: (AppLocalizations t) =>
      t.calendarRailRateUnit,
  L10nKeys.calendarRailReasonNothing: (AppLocalizations t) =>
      t.calendarRailReasonNothing,
  L10nKeys.calendarRailShapeFilled: (AppLocalizations t) =>
      t.calendarRailShapeFilled,
  L10nKeys.calendarRailShapeEmpty: (AppLocalizations t) =>
      t.calendarRailShapeEmpty,
  L10nKeys.calendarRailShapeGapLine: (AppLocalizations t) =>
      t.calendarRailShapeGapLine,
  L10nKeys.calendarRailShapeToday: (AppLocalizations t) =>
      t.calendarRailShapeToday,
  L10nKeys.calendarRailMeaningFilled: (AppLocalizations t) =>
      t.calendarRailMeaningFilled,
  L10nKeys.calendarRailMeaningEmpty: (AppLocalizations t) =>
      t.calendarRailMeaningEmpty,
  L10nKeys.calendarRailActionFill: (AppLocalizations t) =>
      t.calendarRailActionFill,
  L10nKeys.calendarRailActionReview: (AppLocalizations t) =>
      t.calendarRailActionReview,
  L10nKeys.calendarRailNoGaps: (AppLocalizations t) => t.calendarRailNoGaps,
  // 日历页当日计划列表 12 条（B90 需求 3）
  L10nKeys.calendarDayPlanEmpty: (AppLocalizations t) => t.calendarDayPlanEmpty,
  L10nKeys.calendarDayPlanNoTime: (AppLocalizations t) =>
      t.calendarDayPlanNoTime,
  L10nKeys.calendarDayPlanSourceManual: (AppLocalizations t) =>
      t.calendarDayPlanSourceManual,
  L10nKeys.calendarDayPlanSourceTodo: (AppLocalizations t) =>
      t.calendarDayPlanSourceTodo,
  L10nKeys.calendarDayPlanSourceHabit: (AppLocalizations t) =>
      t.calendarDayPlanSourceHabit,
  L10nKeys.calendarDayPlanSourceLearning: (AppLocalizations t) =>
      t.calendarDayPlanSourceLearning,
  L10nKeys.calendarDayPlanSourceRecurring: (AppLocalizations t) =>
      t.calendarDayPlanSourceRecurring,
  L10nKeys.calendarDayPlanSourceProject: (AppLocalizations t) =>
      t.calendarDayPlanSourceProject,
  L10nKeys.calendarDayPlanSourceIncrement: (AppLocalizations t) =>
      t.calendarDayPlanSourceIncrement,
  L10nKeys.calendarDayPlanStatusDone: (AppLocalizations t) =>
      t.calendarDayPlanStatusDone,
  L10nKeys.calendarDayPlanStatusCancelled: (AppLocalizations t) =>
      t.calendarDayPlanStatusCancelled,
  L10nKeys.calendarDayPlanStatusDeferred: (AppLocalizations t) =>
      t.calendarDayPlanStatusDeferred,
  L10nKeys.calendarDayPlanOpenToday: (AppLocalizations t) =>
      t.calendarDayPlanOpenToday,
  // common 13 条（Task 63 轮二）
  L10nKeys.commonTitle: (AppLocalizations t) => t.commonTitle,
  L10nKeys.commonSave: (AppLocalizations t) => t.commonSave,
  L10nKeys.commonDelete: (AppLocalizations t) => t.commonDelete,
  L10nKeys.commonClose: (AppLocalizations t) => t.commonClose,
  L10nKeys.commonClear: (AppLocalizations t) => t.commonClear,
  L10nKeys.commonClearPriority: (AppLocalizations t) => t.commonClearPriority,
  L10nKeys.commonAxisImportant: (AppLocalizations t) => t.commonAxisImportant,
  L10nKeys.commonAxisNotImportant: (AppLocalizations t) =>
      t.commonAxisNotImportant,
  L10nKeys.commonAxisUrgent: (AppLocalizations t) => t.commonAxisUrgent,
  L10nKeys.commonAxisNotUrgent: (AppLocalizations t) => t.commonAxisNotUrgent,
  L10nKeys.commonUnitTimes: (AppLocalizations t) => t.commonUnitTimes,
  L10nKeys.commonUnitDay: (AppLocalizations t) => t.commonUnitDay,
  L10nKeys.commonUnitWeek: (AppLocalizations t) => t.commonUnitWeek,
  // B79 · 提醒勾选 3 条
  L10nKeys.commonReminderPc: (AppLocalizations t) => t.commonReminderPc,
  L10nKeys.commonReminderMobile: (AppLocalizations t) => t.commonReminderMobile,
  L10nKeys.commonReminderNoStartTime: (AppLocalizations t) =>
      t.commonReminderNoStartTime,
  // domain 9 条（Task 63 轮二）
  L10nKeys.domainConclusionLabel: (AppLocalizations t) =>
      t.domainConclusionLabel,
  L10nKeys.domainReasonLabel: (AppLocalizations t) => t.domainReasonLabel,
  L10nKeys.domainNextStepLabel: (AppLocalizations t) => t.domainNextStepLabel,
  L10nKeys.domainPlanLabel: (AppLocalizations t) => t.domainPlanLabel,
  L10nKeys.domainBackfillLabel: (AppLocalizations t) => t.domainBackfillLabel,
  L10nKeys.domainReviewLabel: (AppLocalizations t) => t.domainReviewLabel,
  L10nKeys.domainMoodLabel: (AppLocalizations t) => t.domainMoodLabel,
  L10nKeys.domainDayLogNotStarted: (AppLocalizations t) =>
      t.domainDayLogNotStarted,
  L10nKeys.domainNoHabitsDueToday: (AppLocalizations t) =>
      t.domainNoHabitsDueToday,
  // domain 11 条（Task 68 W9）
  L10nKeys.domainWeekdayMon: (AppLocalizations t) => t.mon,
  L10nKeys.domainWeekdayTue: (AppLocalizations t) => t.tue,
  L10nKeys.domainWeekdayWed: (AppLocalizations t) => t.wed,
  L10nKeys.domainWeekdayThu: (AppLocalizations t) => t.thu,
  L10nKeys.domainWeekdayFri: (AppLocalizations t) => t.fri,
  L10nKeys.domainWeekdaySat: (AppLocalizations t) => t.sat,
  L10nKeys.domainWeekdaySun: (AppLocalizations t) => t.sun,
  L10nKeys.domainRecurringEvery: (AppLocalizations t) => t.every,
  L10nKeys.domainRecurringWorkdays: (AppLocalizations t) => t.workdays,
  L10nKeys.domainRecurringWeekend: (AppLocalizations t) => t.weekend,
  L10nKeys.domainRecurringNone: (AppLocalizations t) => t.none,
  // timeline 30 条（Task 63 轮二）
  L10nKeys.timelineEmptyGridHint: (AppLocalizations t) =>
      t.timelineEmptyGridHint,
  L10nKeys.timelineHabitBackfill: (AppLocalizations t) =>
      t.timelineHabitBackfill,
  L10nKeys.timelinePlanTitleHint: (AppLocalizations t) =>
      t.timelinePlanTitleHint,
  L10nKeys.timelineScheduleAction: (AppLocalizations t) =>
      t.timelineScheduleAction,
  L10nKeys.timelineManualGroup: (AppLocalizations t) => t.timelineManualGroup,
  L10nKeys.timelineManualEntry: (AppLocalizations t) => t.timelineManualEntry,
  L10nKeys.timelineTodoGroup: (AppLocalizations t) => t.timelineTodoGroup,
  L10nKeys.timelineTodoPoolEmpty: (AppLocalizations t) =>
      t.timelineTodoPoolEmpty,
  L10nKeys.timelineHabitGroup: (AppLocalizations t) => t.timelineHabitGroup,
  L10nKeys.timelineHabitEmpty: (AppLocalizations t) => t.timelineHabitEmpty,
  L10nKeys.timelineConfirmAction: (AppLocalizations t) =>
      t.timelineConfirmAction,
  L10nKeys.timelineStartLabel: (AppLocalizations t) => t.timelineStartLabel,
  L10nKeys.timelineEndLabel: (AppLocalizations t) => t.timelineEndLabel,
  L10nKeys.timelineDurationLabel: (AppLocalizations t) =>
      t.timelineDurationLabel,
  L10nKeys.timelineSlotFillTitle: (AppLocalizations t) =>
      t.timelineSlotFillTitle,
  L10nKeys.timelineOutcomeTemplateTitle: (AppLocalizations t) =>
      t.timelineOutcomeTemplateTitle,
  L10nKeys.timelineTaskDetailTitle: (AppLocalizations t) =>
      t.timelineTaskDetailTitle,
  L10nKeys.timelineContentLabel: (AppLocalizations t) => t.timelineContentLabel,
  L10nKeys.timelineLevelLabel: (AppLocalizations t) => t.timelineLevelLabel,
  L10nKeys.timelineBackfillContentLabel: (AppLocalizations t) =>
      t.timelineBackfillContentLabel,
  L10nKeys.timelineFutureDayBackfillBlocked: (AppLocalizations t) =>
      t.timelineFutureDayBackfillBlocked,
  L10nKeys.timelineDeletePlanItemTitle: (AppLocalizations t) =>
      t.timelineDeletePlanItemTitle,
  L10nKeys.timelineKindHabitLabel: (AppLocalizations t) =>
      t.timelineKindHabitLabel,
  L10nKeys.timelineKindDoneLabel: (AppLocalizations t) =>
      t.timelineKindDoneLabel,
  L10nKeys.timelineTodoLoadFailed: (AppLocalizations t) =>
      t.timelineTodoLoadFailed,
  L10nKeys.timelineTodoLoading: (AppLocalizations t) => t.timelineTodoLoading,
  L10nKeys.timelineTodoEmpty: (AppLocalizations t) => t.timelineTodoEmpty,
  L10nKeys.timelineTodoSlotted: (AppLocalizations t) => t.timelineTodoSlotted,
  L10nKeys.timelineNodeGap: (AppLocalizations t) => t.timelineNodeGap,
  L10nKeys.timelineNodeClosed: (AppLocalizations t) => t.timelineNodeClosed,
  L10nKeys.timelineTodoDueLabel: (AppLocalizations t) => t.timelineTodoDueLabel,
  L10nKeys.timelineTodoDoneAction: (AppLocalizations t) =>
      t.timelineTodoDoneAction,
  L10nKeys.timelineSlotResizeStartHint: (AppLocalizations t) =>
      t.timelineSlotResizeStartHint,
  L10nKeys.timelineSlotResizeEndHint: (AppLocalizations t) =>
      t.timelineSlotResizeEndHint,
  // B80 · 手填弹窗选时选分 2 条
  L10nKeys.timelinePickHour: (AppLocalizations t) => t.timelinePickHour,
  L10nKeys.timelinePickMinute: (AppLocalizations t) => t.timelinePickMinute,
  // today 44 条（Task 63 轮二）
  L10nKeys.todayReviewFutureTitle: (AppLocalizations t) =>
      t.todayReviewFutureTitle,
  L10nKeys.todayReviewFutureDetail: (AppLocalizations t) =>
      t.todayReviewFutureDetail,
  L10nKeys.todayFuturePlanOnly: (AppLocalizations t) => t.todayFuturePlanOnly,
  L10nKeys.todayFuturePlanning: (AppLocalizations t) => t.todayFuturePlanning,
  L10nKeys.todayChangeDate: (AppLocalizations t) => t.todayChangeDate,
  L10nKeys.todayChangeTime: (AppLocalizations t) => t.todayChangeTime,
  L10nKeys.todayClearTime: (AppLocalizations t) => t.todayClearTime,
  L10nKeys.todayTimeUnset: (AppLocalizations t) => t.todayTimeUnset,
  L10nKeys.todayPickStartTime: (AppLocalizations t) => t.todayPickStartTime,
  L10nKeys.todayAddPlanHint: (AppLocalizations t) => t.todayAddPlanHint,
  L10nKeys.todayAddManual: (AppLocalizations t) => t.todayAddManual,
  L10nKeys.todayHabitLoadFailed: (AppLocalizations t) => t.todayHabitLoadFailed,
  L10nKeys.todayHabitLoading: (AppLocalizations t) => t.todayHabitLoading,
  L10nKeys.todayHabitEmpty: (AppLocalizations t) => t.todayHabitEmpty,
  L10nKeys.todayStatPlanGap: (AppLocalizations t) => t.todayStatPlanGap,
  L10nKeys.todayStatFillGap: (AppLocalizations t) => t.todayStatFillGap,
  L10nKeys.todayStatWritten: (AppLocalizations t) => t.todayStatWritten,
  L10nKeys.todayStatUnwritten: (AppLocalizations t) => t.todayStatUnwritten,
  L10nKeys.todayStatRecorded: (AppLocalizations t) => t.todayStatRecorded,
  L10nKeys.todayStatUnrecorded: (AppLocalizations t) => t.todayStatUnrecorded,
  L10nKeys.todayStallDismiss: (AppLocalizations t) => t.todayStallDismiss,
  L10nKeys.todayNoticeFutureCheckin: (AppLocalizations t) =>
      t.todayNoticeFutureCheckin,
  L10nKeys.todayGotIt: (AppLocalizations t) => t.todayGotIt,
  L10nKeys.todayReviewFieldLearn: (AppLocalizations t) =>
      t.todayReviewFieldLearn,
  L10nKeys.todayReviewFieldLearnHint: (AppLocalizations t) =>
      t.todayReviewFieldLearnHint,
  L10nKeys.todayReviewFieldGood: (AppLocalizations t) => t.todayReviewFieldGood,
  L10nKeys.todayReviewFieldGoodHint: (AppLocalizations t) =>
      t.todayReviewFieldGoodHint,
  L10nKeys.todayReviewFieldImprove: (AppLocalizations t) =>
      t.todayReviewFieldImprove,
  L10nKeys.todayReviewFieldImproveHint: (AppLocalizations t) =>
      t.todayReviewFieldImproveHint,
  L10nKeys.todayReviewSubtitle: (AppLocalizations t) => t.todayReviewSubtitle,
  L10nKeys.todayReviewEmptyNotice: (AppLocalizations t) =>
      t.todayReviewEmptyNotice,
  L10nKeys.todayReviewPickProject: (AppLocalizations t) =>
      t.todayReviewPickProject,
  L10nKeys.todayReviewFileToProject: (AppLocalizations t) =>
      t.todayReviewFileToProject,
  L10nKeys.todayLoopRingA11y: (AppLocalizations t) => t.todayLoopRingA11y,
  L10nKeys.todayLoopRingScale: (AppLocalizations t) => t.todayLoopRingScale,
  L10nKeys.todayStandupTitle: (AppLocalizations t) => t.todayStandupTitle,
  L10nKeys.todayStandupSubtitle: (AppLocalizations t) => t.todayStandupSubtitle,
  L10nKeys.todayStandupEmpty: (AppLocalizations t) => t.todayStandupEmpty,
  L10nKeys.todayStandupYesterday: (AppLocalizations t) =>
      t.todayStandupYesterday,
  L10nKeys.todayStandupYesterdayEmpty: (AppLocalizations t) =>
      t.todayStandupYesterdayEmpty,
  L10nKeys.todayStandupToday: (AppLocalizations t) => t.todayStandupToday,
  L10nKeys.todayStandupTodayEmpty: (AppLocalizations t) =>
      t.todayStandupTodayEmpty,
  L10nKeys.todayStandupBlockers: (AppLocalizations t) => t.todayStandupBlockers,
  L10nKeys.todayStandupBlockersEmpty: (AppLocalizations t) =>
      t.todayStandupBlockersEmpty,
  // B80 · 复盘保存到当日 3 条
  L10nKeys.todayReviewSaveToDay: (AppLocalizations t) =>
      t.todayReviewSaveToDay,
  L10nKeys.todayReviewSavedToDay: (AppLocalizations t) =>
      t.todayReviewSavedToDay,
  L10nKeys.todayReviewSaveToDayHint: (AppLocalizations t) =>
      t.todayReviewSaveToDayHint,
  // habit 44 条（Task 63 轮二）
  L10nKeys.moodGroupDayTitle: (AppLocalizations t) => t.moodGroupDayTitle,
  L10nKeys.moodGroupWeekTitle: (AppLocalizations t) => t.moodGroupWeekTitle,
  L10nKeys.moodSectionSubtitle: (AppLocalizations t) => t.moodSectionSubtitle,
  L10nKeys.moodClearAll: (AppLocalizations t) => t.moodClearAll,
  L10nKeys.moodMarkFailed: (AppLocalizations t) => t.moodMarkFailed,
  L10nKeys.moodNextActionLabel: (AppLocalizations t) => t.moodNextActionLabel,
  L10nKeys.moodNextActionHint: (AppLocalizations t) => t.moodNextActionHint,
  L10nKeys.moodNoteLabel: (AppLocalizations t) => t.moodNoteLabel,
  L10nKeys.moodNoteHint: (AppLocalizations t) => t.moodNoteHint,
  L10nKeys.moodUnrated: (AppLocalizations t) => t.moodUnrated,
  L10nKeys.moodClearDimension: (AppLocalizations t) => t.moodClearDimension,
  L10nKeys.moodDimFulfillmentLabel: (AppLocalizations t) =>
      t.moodDimFulfillmentLabel,
  L10nKeys.moodDimFulfillmentDesc: (AppLocalizations t) =>
      t.moodDimFulfillmentDesc,
  L10nKeys.moodDimEfficiencyLabel: (AppLocalizations t) =>
      t.moodDimEfficiencyLabel,
  L10nKeys.moodDimEfficiencyDesc: (AppLocalizations t) =>
      t.moodDimEfficiencyDesc,
  L10nKeys.moodDimPositiveMindLabel: (AppLocalizations t) =>
      t.moodDimPositiveMindLabel,
  L10nKeys.moodDimPositiveMindDesc: (AppLocalizations t) =>
      t.moodDimPositiveMindDesc,
  L10nKeys.moodDimSelfEfficacyLabel: (AppLocalizations t) =>
      t.moodDimSelfEfficacyLabel,
  L10nKeys.moodDimSelfEfficacyDesc: (AppLocalizations t) =>
      t.moodDimSelfEfficacyDesc,
  L10nKeys.moodDimContributionLabel: (AppLocalizations t) =>
      t.moodDimContributionLabel,
  L10nKeys.moodDimContributionDesc: (AppLocalizations t) =>
      t.moodDimContributionDesc,
  L10nKeys.moodLegacyDiligent: (AppLocalizations t) => t.moodLegacyDiligent,
  L10nKeys.moodLegacyFast: (AppLocalizations t) => t.moodLegacyFast,
  L10nKeys.moodLegacyKeepPromise: (AppLocalizations t) =>
      t.moodLegacyKeepPromise,
  L10nKeys.moodLegacyFinishTask: (AppLocalizations t) => t.moodLegacyFinishTask,
  L10nKeys.moodLegacyOptimistic: (AppLocalizations t) => t.moodLegacyOptimistic,
  L10nKeys.moodLegacyConfident: (AppLocalizations t) => t.moodLegacyConfident,
  L10nKeys.moodLegacyLoveAndDedication: (AppLocalizations t) =>
      t.moodLegacyLoveAndDedication,
  L10nKeys.moodLegacyNoExcuses: (AppLocalizations t) => t.moodLegacyNoExcuses,
  L10nKeys.habitSectionTitle: (AppLocalizations t) => t.habitSectionTitle,
  L10nKeys.habitSectionSubtitle: (AppLocalizations t) => t.habitSectionSubtitle,
  L10nKeys.habitSectionEmpty: (AppLocalizations t) => t.habitSectionEmpty,
  L10nKeys.habitCheckinLoading: (AppLocalizations t) => t.habitCheckinLoading,
  L10nKeys.habitCheckinError: (AppLocalizations t) => t.habitCheckinError,
  L10nKeys.habitCheckinHeadTitle: (AppLocalizations t) =>
      t.habitCheckinHeadTitle,
  L10nKeys.habitCheckinHeadHint: (AppLocalizations t) => t.habitCheckinHeadHint,
  L10nKeys.habitPageTitle: (AppLocalizations t) => t.habitPageTitle,
  L10nKeys.habitPageFutureHint: (AppLocalizations t) => t.habitPageFutureHint,
  L10nKeys.habitPageEmpty: (AppLocalizations t) => t.habitPageEmpty,
  L10nKeys.priorityPickQuadrant: (AppLocalizations t) => t.priorityPickQuadrant,
  L10nKeys.priorityPickAbc: (AppLocalizations t) => t.priorityPickAbc,
  L10nKeys.priorityBubbleCurrent: (AppLocalizations t) =>
      t.priorityBubbleCurrent,
  L10nKeys.priorityBubbleReadonly: (AppLocalizations t) =>
      t.priorityBubbleReadonly,
  L10nKeys.priorityBubbleEditable: (AppLocalizations t) =>
      t.priorityBubbleEditable,
  // dialog 93 条（Task 63 轮二 73 条 + Stage 4 新增 20 条）
  L10nKeys.dialogEstUnitMinute: (AppLocalizations t) => t.dialogEstUnitMinute,
  L10nKeys.dialogEstUnitHour: (AppLocalizations t) => t.dialogEstUnitHour,
  L10nKeys.dialogEstUnitDay: (AppLocalizations t) => t.dialogEstUnitDay,
  L10nKeys.dialogEstUnitWeek: (AppLocalizations t) => t.dialogEstUnitWeek,
  L10nKeys.dialogEstUnitMonth: (AppLocalizations t) => t.dialogEstUnitMonth,
  L10nKeys.dialogHabitNameRequired: (AppLocalizations t) =>
      t.dialogHabitNameRequired,
  L10nKeys.dialogHabitWeekdayRequired: (AppLocalizations t) =>
      t.dialogHabitWeekdayRequired,
  L10nKeys.dialogHabitNameLabel: (AppLocalizations t) => t.dialogHabitNameLabel,
  L10nKeys.dialogHabitNoteLabel: (AppLocalizations t) => t.dialogHabitNoteLabel,
  L10nKeys.dialogHabitSchedule: (AppLocalizations t) => t.dialogHabitSchedule,
  L10nKeys.dialogHabitDaily: (AppLocalizations t) => t.dialogHabitDaily,
  L10nKeys.dialogHabitEveryDays: (AppLocalizations t) => t.dialogHabitEveryDays,
  L10nKeys.dialogHabitEveryWeeks: (AppLocalizations t) =>
      t.dialogHabitEveryWeeks,
  L10nKeys.dialogHabitWeeklyPick: (AppLocalizations t) =>
      t.dialogHabitWeeklyPick,
  L10nKeys.dialogHabitEvery: (AppLocalizations t) => t.dialogHabitEvery,
  L10nKeys.dialogHabitWeekday: (AppLocalizations t) => t.dialogHabitWeekday,
  L10nKeys.dialogHabitStartDate: (AppLocalizations t) => t.dialogHabitStartDate,
  L10nKeys.dialogHabitDailyMin: (AppLocalizations t) => t.dialogHabitDailyMin,
  L10nKeys.dialogHabitCreate: (AppLocalizations t) => t.dialogHabitCreate,
  L10nKeys.dialogHabitCreateSubtitle: (AppLocalizations t) =>
      t.dialogHabitCreateSubtitle,
  L10nKeys.dialogTodoTitleRequired: (AppLocalizations t) =>
      t.dialogTodoTitleRequired,
  L10nKeys.dialogTodoEstInvalid: (AppLocalizations t) => t.dialogTodoEstInvalid,
  L10nKeys.dialogTodoCreateTitle: (AppLocalizations t) =>
      t.dialogTodoCreateTitle,
  L10nKeys.dialogTodoTitleHint: (AppLocalizations t) => t.dialogTodoTitleHint,
  L10nKeys.dialogTodoEstLabel: (AppLocalizations t) => t.dialogTodoEstLabel,
  L10nKeys.dialogTodoEstHint: (AppLocalizations t) => t.dialogTodoEstHint,
  L10nKeys.dialogTodoPriorityLabel: (AppLocalizations t) =>
      t.dialogTodoPriorityLabel,
  L10nKeys.dialogTodoPullToday: (AppLocalizations t) => t.dialogTodoPullToday,
  L10nKeys.dialogTodoSaving: (AppLocalizations t) => t.dialogTodoSaving,
  L10nKeys.dialogTodoPullTitle: (AppLocalizations t) => t.dialogTodoPullTitle,
  L10nKeys.dialogTodoPoolEmpty: (AppLocalizations t) => t.dialogTodoPoolEmpty,
  L10nKeys.dialogTodoPulling: (AppLocalizations t) => t.dialogTodoPulling,
  L10nKeys.dialogTodoPull: (AppLocalizations t) => t.dialogTodoPull,
  L10nKeys.dialogRecurringEndDate: (AppLocalizations t) => t.dialogRecurringEndDate,
  L10nKeys.dialogRecurringNoEndDate: (AppLocalizations t) =>
      t.dialogRecurringNoEndDate,
  L10nKeys.dialogTodoPlanTitle: (AppLocalizations t) => t.dialogTodoPlanTitle,
  L10nKeys.dialogTodoPlanDate: (AppLocalizations t) => t.dialogTodoPlanDate,
  L10nKeys.dialogTodoPlanTime: (AppLocalizations t) => t.dialogTodoPlanTime,
  L10nKeys.dialogLearningReminderAt: (AppLocalizations t) =>
      t.dialogLearningReminderAt,
  L10nKeys.dialogRecurringWeekdayRequired: (AppLocalizations t) =>
      t.dialogRecurringWeekdayRequired,
  L10nKeys.dialogRecurringTimeInvalid: (AppLocalizations t) =>
      t.dialogRecurringTimeInvalid,
  L10nKeys.dialogRecurringDurationInvalid: (AppLocalizations t) =>
      t.dialogRecurringDurationInvalid,
  L10nKeys.dialogRecurringEndBeforeEffectiveStart: (AppLocalizations t) =>
      t.dialogRecurringEndBeforeEffectiveStart,
  L10nKeys.dialogRecurringEndBeforeStart: (AppLocalizations t) =>
      t.dialogRecurringEndBeforeStart,
  L10nKeys.dialogRecurringTitleLabel: (AppLocalizations t) =>
      t.dialogRecurringTitleLabel,
  L10nKeys.dialogRecurringStartLabel: (AppLocalizations t) =>
      t.dialogRecurringStartLabel,
  L10nKeys.dialogRecurringDurationLabel: (AppLocalizations t) =>
      t.dialogRecurringDurationLabel,
  L10nKeys.dialogRecurringNoteLabel: (AppLocalizations t) =>
      t.dialogRecurringNoteLabel,
  L10nKeys.dialogRecurringSaveConfirm: (AppLocalizations t) =>
      t.dialogRecurringSaveConfirm,
  L10nKeys.dialogRecurringCreateTitle: (AppLocalizations t) =>
      t.dialogRecurringCreateTitle,
  L10nKeys.dialogRecurringCreateSubtitle: (AppLocalizations t) =>
      t.dialogRecurringCreateSubtitle,
  L10nKeys.dialogRecurringDeleteTitle: (AppLocalizations t) =>
      t.dialogRecurringDeleteTitle,
  L10nKeys.dialogRecurringSection: (AppLocalizations t) =>
      t.dialogRecurringSection,
  L10nKeys.dialogRecurringLoading: (AppLocalizations t) =>
      t.dialogRecurringLoading,
  L10nKeys.dialogRecurringNone: (AppLocalizations t) => t.dialogRecurringNone,
  L10nKeys.dialogRecurringNoneHint: (AppLocalizations t) =>
      t.dialogRecurringNoneHint,
  L10nKeys.dialogRecurringDaily: (AppLocalizations t) => t.dialogRecurringDaily,
  L10nKeys.dialogRuleActiveOn: (AppLocalizations t) => t.dialogRuleActiveOn,
  L10nKeys.dialogRuleActiveOff: (AppLocalizations t) => t.dialogRuleActiveOff,
  L10nKeys.dialogRuleDisable: (AppLocalizations t) => t.dialogRuleDisable,
  L10nKeys.dialogRuleEnable: (AppLocalizations t) => t.dialogRuleEnable,
  L10nKeys.dialogDurationCustom: (AppLocalizations t) => t.dialogDurationCustom,
  L10nKeys.dialogDurationCustomHint: (AppLocalizations t) =>
      t.dialogDurationCustomHint,
  L10nKeys.dialogNoteRestructure: (AppLocalizations t) =>
      t.dialogNoteRestructure,
  L10nKeys.dialogNoteNextStepLabel: (AppLocalizations t) =>
      t.dialogNoteNextStepLabel,
  L10nKeys.dialogNoteSaveProgressOnly: (AppLocalizations t) =>
      t.dialogNoteSaveProgressOnly,
  L10nKeys.dialogNoteDone: (AppLocalizations t) => t.dialogNoteDone,
  // B80 · 待办池行内就地编辑 4 条
  L10nKeys.dialogPoolEditTitleHint: (AppLocalizations t) =>
      t.dialogPoolEditTitleHint,
  L10nKeys.dialogPoolPickDue: (AppLocalizations t) => t.dialogPoolPickDue,
  L10nKeys.dialogPoolChangeImportant: (AppLocalizations t) =>
      t.dialogPoolChangeImportant,
  L10nKeys.dialogPoolChangeUrgent: (AppLocalizations t) =>
      t.dialogPoolChangeUrgent,
  // 结果撰写的三段短语 20 条（显示层；落库值本身在 outcome_composer.dart）
  L10nKeys.dialogOutcomeOnTime: (AppLocalizations t) => t.dialogOutcomeOnTime,
  L10nKeys.dialogOutcomeLate: (AppLocalizations t) => t.dialogOutcomeLate,
  L10nKeys.dialogOutcomeEarly: (AppLocalizations t) => t.dialogOutcomeEarly,
  L10nKeys.dialogOutcomePartial: (AppLocalizations t) => t.dialogOutcomePartial,
  L10nKeys.dialogOutcomeBlocked: (AppLocalizations t) => t.dialogOutcomeBlocked,
  L10nKeys.dialogOutcomeDeferredTomorrow: (AppLocalizations t) =>
      t.dialogOutcomeDeferredTomorrow,
  L10nKeys.dialogReasonUnderestimated: (AppLocalizations t) =>
      t.dialogReasonUnderestimated,
  L10nKeys.dialogReasonInterrupted: (AppLocalizations t) =>
      t.dialogReasonInterrupted,
  L10nKeys.dialogReasonExternal: (AppLocalizations t) => t.dialogReasonExternal,
  L10nKeys.dialogReasonPriorityChanged: (AppLocalizations t) =>
      t.dialogReasonPriorityChanged,
  L10nKeys.dialogReasonPoorState: (AppLocalizations t) =>
      t.dialogReasonPoorState,
  L10nKeys.dialogReasonNoTime: (AppLocalizations t) => t.dialogReasonNoTime,
  L10nKeys.dialogReasonUnclear: (AppLocalizations t) => t.dialogReasonUnclear,
  L10nKeys.dialogReasonOther: (AppLocalizations t) => t.dialogReasonOther,
  L10nKeys.dialogNextStepContinueTomorrow: (AppLocalizations t) =>
      t.dialogNextStepContinueTomorrow,
  L10nKeys.dialogNextStepToTodo: (AppLocalizations t) => t.dialogNextStepToTodo,
  L10nKeys.dialogNextStepHandOff: (AppLocalizations t) =>
      t.dialogNextStepHandOff,
  L10nKeys.dialogNextStepNarrowScope: (AppLocalizations t) =>
      t.dialogNextStepNarrowScope,
  L10nKeys.dialogNextStepReviewLater: (AppLocalizations t) =>
      t.dialogNextStepReviewLater,
  L10nKeys.dialogNextStepStopHere: (AppLocalizations t) =>
      t.dialogNextStepStopHere,
  L10nKeys.dialogPoolLoading: (AppLocalizations t) => t.dialogPoolLoading,
  L10nKeys.dialogPoolTitle: (AppLocalizations t) => t.dialogPoolTitle,
  L10nKeys.dialogPoolTitleHint: (AppLocalizations t) => t.dialogPoolTitleHint,
  L10nKeys.dialogPoolStartHint: (AppLocalizations t) => t.dialogPoolStartHint,
  L10nKeys.dialogPoolDueHint: (AppLocalizations t) => t.dialogPoolDueHint,
  L10nKeys.dialogPoolNew: (AppLocalizations t) => t.dialogPoolNew,
  L10nKeys.dialogPoolColPriority: (AppLocalizations t) =>
      t.dialogPoolColPriority,
  L10nKeys.dialogPoolColEst: (AppLocalizations t) => t.dialogPoolColEst,
  L10nKeys.dialogPoolColQuadrant: (AppLocalizations t) =>
      t.dialogPoolColQuadrant,
  L10nKeys.dialogPoolColImportant: (AppLocalizations t) =>
      t.dialogPoolColImportant,
  L10nKeys.dialogPoolColUrgent: (AppLocalizations t) => t.dialogPoolColUrgent,
  L10nKeys.dialogPoolColDue: (AppLocalizations t) => t.dialogPoolColDue,
  L10nKeys.dialogPoolColAction: (AppLocalizations t) => t.dialogPoolColAction,
  L10nKeys.dialogPoolStartInvalid: (AppLocalizations t) =>
      t.dialogPoolStartInvalid,
  L10nKeys.dialogPoolAddToToday: (AppLocalizations t) => t.dialogPoolAddToToday,
  L10nKeys.dialogPoolEmptyLong: (AppLocalizations t) => t.dialogPoolEmptyLong,
  // B17 目标类别 / 表单字段 / 行控件 12 条
  L10nKeys.goalCategoryWealth: (AppLocalizations t) => t.goalCategoryWealth,
  L10nKeys.goalCategoryFamily: (AppLocalizations t) => t.goalCategoryFamily,
  L10nKeys.goalCategoryLearning: (AppLocalizations t) => t.goalCategoryLearning,
  L10nKeys.goalCategorySocial: (AppLocalizations t) => t.goalCategorySocial,
  L10nKeys.goalCategoryHealth: (AppLocalizations t) => t.goalCategoryHealth,
  L10nKeys.goalCategoryCustom: (AppLocalizations t) => t.goalCategoryCustom,
  L10nKeys.goalCategoryUncategorized: (AppLocalizations t) =>
      t.goalCategoryUncategorized,
  L10nKeys.goalFormCategoryLabel: (AppLocalizations t) =>
      t.goalFormCategoryLabel,
  L10nKeys.goalFormCustomCategoryHint: (AppLocalizations t) =>
      t.goalFormCustomCategoryHint,
  L10nKeys.goalFormDateRange: (AppLocalizations t) => t.goalFormDateRange,
  L10nKeys.goalRowDoneTooltip: (AppLocalizations t) => t.goalRowDoneTooltip,
  L10nKeys.goalPeriodUnset: (AppLocalizations t) => t.goalPeriodUnset,
  // 学习管理页 55 条（B32 W3 41 条 + B34 W3 14 条）
  L10nKeys.learningPageTitle: (AppLocalizations t) => t.learningPageTitle,
  L10nKeys.learningPlanModuleTitle: (AppLocalizations t) =>
      t.learningPlanModuleTitle,
  L10nKeys.learningResourcesModuleTitle: (AppLocalizations t) =>
      t.learningResourcesModuleTitle,
  L10nKeys.learningCategoryTabsTitle: (AppLocalizations t) =>
      t.learningCategoryTabsTitle,
  L10nKeys.learningCategoryAll: (AppLocalizations t) => t.learningCategoryAll,
  L10nKeys.learningCategoryNew: (AppLocalizations t) => t.learningCategoryNew,
  L10nKeys.learningCategoryEmpty: (AppLocalizations t) =>
      t.learningCategoryEmpty,
  L10nKeys.learningMaterialEmpty: (AppLocalizations t) =>
      t.learningMaterialEmpty,
  L10nKeys.learningDetailEmpty: (AppLocalizations t) => t.learningDetailEmpty,
  L10nKeys.learningMaterialNew: (AppLocalizations t) => t.learningMaterialNew,
  L10nKeys.learningMaterialInPlan: (AppLocalizations t) =>
      t.learningMaterialInPlan,
  L10nKeys.learningMaterialFormNew: (AppLocalizations t) =>
      t.learningMaterialFormNew,
  L10nKeys.learningMaterialFormEdit: (AppLocalizations t) =>
      t.learningMaterialFormEdit,
  L10nKeys.learningMaterialFieldTitle: (AppLocalizations t) =>
      t.learningMaterialFieldTitle,
  L10nKeys.learningMaterialFieldSource: (AppLocalizations t) =>
      t.learningMaterialFieldSource,
  L10nKeys.learningMaterialFieldCategory: (AppLocalizations t) =>
      t.learningMaterialFieldCategory,
  L10nKeys.learningMaterialFieldSummary: (AppLocalizations t) =>
      t.learningMaterialFieldSummary,
  L10nKeys.learningSectionAdd: (AppLocalizations t) => t.learningSectionAdd,
  L10nKeys.learningSectionRemove: (AppLocalizations t) =>
      t.learningSectionRemove,
  L10nKeys.learningSectionFieldTitle: (AppLocalizations t) =>
      t.learningSectionFieldTitle,
  L10nKeys.learningSectionFieldMinutes: (AppLocalizations t) =>
      t.learningSectionFieldMinutes,
  L10nKeys.learningPlanAdd: (AppLocalizations t) => t.learningPlanAdd,
  L10nKeys.learningPlanDialogTitle: (AppLocalizations t) =>
      t.learningPlanDialogTitle,
  L10nKeys.learningPlanWeekdayLabel: (AppLocalizations t) =>
      t.learningPlanWeekdayLabel,
  L10nKeys.learningPlanDailyMinutes: (AppLocalizations t) =>
      t.learningPlanDailyMinutes,
  L10nKeys.learningPlanConfirm: (AppLocalizations t) => t.learningPlanConfirm,
  L10nKeys.learningPlanCancel: (AppLocalizations t) => t.learningPlanCancel,
  L10nKeys.learningPlanCreated: (AppLocalizations t) => t.learningPlanCreated,
  L10nKeys.learningPlanProgressDone: (AppLocalizations t) =>
      t.learningPlanProgressDone,
  L10nKeys.learningPlanList: (AppLocalizations t) => t.learningPlanList,
  L10nKeys.learningPlanName: (AppLocalizations t) => t.learningPlanName,
  L10nKeys.learningPlanPause: (AppLocalizations t) => t.learningPlanPause,
  L10nKeys.learningPlanResume: (AppLocalizations t) => t.learningPlanResume,
  L10nKeys.learningPlanEnd: (AppLocalizations t) => t.learningPlanEnd,
  L10nKeys.learningPlanRemove: (AppLocalizations t) => t.learningPlanRemove,
  L10nKeys.learningHistoryList: (AppLocalizations t) => t.learningHistoryList,
  L10nKeys.learningHistoryRange: (AppLocalizations t) => t.learningHistoryRange,
  L10nKeys.learningRailTitle: (AppLocalizations t) => t.learningRailTitle,
  L10nKeys.learningRailToday: (AppLocalizations t) => t.learningRailToday,
  L10nKeys.learningRailEmptyToday: (AppLocalizations t) =>
      t.learningRailEmptyToday,
  L10nKeys.learningRailDeferHint: (AppLocalizations t) =>
      t.learningRailDeferHint,
  L10nKeys.learningErrorRetry: (AppLocalizations t) => t.learningErrorRetry,
  // 学习管理页 14 条下载 / 收藏（B34 W3）
  L10nKeys.learningDownload: (AppLocalizations t) => t.learningDownload,
  L10nKeys.learningDownloadHint: (AppLocalizations t) => t.learningDownloadHint,
  L10nKeys.learningDownloading: (AppLocalizations t) => t.learningDownloading,
  L10nKeys.learningDownloaded: (AppLocalizations t) => t.learningDownloaded,
  L10nKeys.learningDownloadFailed: (AppLocalizations t) =>
      t.learningDownloadFailed,
  L10nKeys.learningDownloadNoSource: (AppLocalizations t) =>
      t.learningDownloadNoSource,
  L10nKeys.learningDownloadedPanelTitle: (AppLocalizations t) =>
      t.learningDownloadedPanelTitle,
  L10nKeys.learningDownloadedPanelEmpty: (AppLocalizations t) =>
      t.learningDownloadedPanelEmpty,
  L10nKeys.learningRemoveDownload: (AppLocalizations t) => t.learningRemoveDownload,
  L10nKeys.learningFavorite: (AppLocalizations t) => t.learningFavorite,
  L10nKeys.learningUnfavorite: (AppLocalizations t) => t.learningUnfavorite,
  L10nKeys.learningFavoritesPanelTitle: (AppLocalizations t) =>
      t.learningFavoritesPanelTitle,
  L10nKeys.learningFavoritesPanelEmpty: (AppLocalizations t) =>
      t.learningFavoritesPanelEmpty,
  L10nKeys.learningOpenDownloaded: (AppLocalizations t) => t.learningOpenDownloaded,
  // 学习管理页 11 条双标签页 / 分节导航（B35 W3）
  L10nKeys.learningTabManage: (AppLocalizations t) => t.learningTabManage,
  L10nKeys.learningTabStudy: (AppLocalizations t) => t.learningTabStudy,
  L10nKeys.learningStartNow: (AppLocalizations t) => t.learningStartNow,
  L10nKeys.learningPreviousSection: (AppLocalizations t) =>
      t.learningPreviousSection,
  L10nKeys.learningNextSection: (AppLocalizations t) => t.learningNextSection,
  L10nKeys.learningTableOfContents: (AppLocalizations t) =>
      t.learningTableOfContents,
  L10nKeys.learningSectionLearned: (AppLocalizations t) =>
      t.learningSectionLearned,
  L10nKeys.learningSectionNotLearned: (AppLocalizations t) =>
      t.learningSectionNotLearned,
  L10nKeys.learningMarkSectionLearned: (AppLocalizations t) =>
      t.learningMarkSectionLearned,
  L10nKeys.learningStudyEmpty: (AppLocalizations t) => t.learningStudyEmpty,
  L10nKeys.learningStudyNoPlan: (AppLocalizations t) => t.learningStudyNoPlan,
  L10nKeys.learningStudyBodyLoading: (AppLocalizations t) =>
      t.learningStudyBodyLoading,
  L10nKeys.learningStudyBodyDownloading: (AppLocalizations t) =>
      t.learningStudyBodyDownloading,
  L10nKeys.learningStudyBodyNoSource: (AppLocalizations t) =>
      t.learningStudyBodyNoSource,
  L10nKeys.learningStudyBodyFileMissing: (AppLocalizations t) =>
      t.learningStudyBodyFileMissing,
  L10nKeys.learningStudyBodyDownloadFailed: (AppLocalizations t) =>
      t.learningStudyBodyDownloadFailed,
  L10nKeys.learningStudyBodyNoMatch: (AppLocalizations t) =>
      t.learningStudyBodyNoMatch,
  L10nKeys.learningStudyBodyEmptySection: (AppLocalizations t) =>
      t.learningStudyBodyEmptySection,

  // B43：日志主页面入口 / 心态页 / 右栏已完成 / 拖出删除
  L10nKeys.todayAddHabit: (AppLocalizations t) => t.todayAddHabit,
  L10nKeys.todayAddTodo: (AppLocalizations t) => t.todayAddTodo,
  L10nKeys.moodPageTitle: (AppLocalizations t) => t.moodPageTitle,
  L10nKeys.moodPageDailyGroup: (AppLocalizations t) => t.moodPageDailyGroup,
  L10nKeys.moodPageWeeklyGroup: (AppLocalizations t) => t.moodPageWeeklyGroup,
  L10nKeys.moodPageRatedCount: (AppLocalizations t) => t.moodPageRatedCount,
  L10nKeys.moodPageAverage: (AppLocalizations t) => t.moodPageAverage,
  L10nKeys.moodPageNote: (AppLocalizations t) => t.moodPageNote,
  L10nKeys.moodPageRecent30: (AppLocalizations t) => t.moodPageRecent30,
  L10nKeys.moodPageCurveEmpty: (AppLocalizations t) => t.moodPageCurveEmpty,
  L10nKeys.moodPageCurveDailyTitle: (AppLocalizations t) =>
      t.moodPageCurveDailyTitle,
  L10nKeys.moodPageCurveWeeklyTitle: (AppLocalizations t) =>
      t.moodPageCurveWeeklyTitle,
  L10nKeys.todayStandupNotClosed: (AppLocalizations t) =>
      t.todayStandupNotClosed,
  L10nKeys.learningImageAlt: (AppLocalizations t) => t.learningImageAlt,
  L10nKeys.todoRailGroupDone: (AppLocalizations t) => t.todoRailGroupDone,
  L10nKeys.planItemDeletedNotice: (AppLocalizations t) =>
      t.planItemDeletedNotice,
  // B93-W2：时间下拉 5 条 + 循环/未排标题 4 条 + 循环窗动作 2 条。
  L10nKeys.timeFieldSelectHour: (AppLocalizations t) => t.timeFieldSelectHour,
  L10nKeys.timeFieldSelectMinute: (AppLocalizations t) =>
      t.timeFieldSelectMinute,
  L10nKeys.timeFieldClear: (AppLocalizations t) => t.timeFieldClear,
  L10nKeys.timeFieldHourLabel: (AppLocalizations t) => t.timeFieldHourLabel,
  L10nKeys.timeFieldMinuteLabel: (AppLocalizations t) => t.timeFieldMinuteLabel,
  L10nKeys.todoPoolRecurringTitle: (AppLocalizations t) =>
      t.todoPoolRecurringTitle,
  L10nKeys.recurringTaskAddTitle: (AppLocalizations t) =>
      t.recurringTaskAddTitle,
  L10nKeys.recurringTaskEditTitle: (AppLocalizations t) =>
      t.recurringTaskEditTitle,
  L10nKeys.recurringTaskEditAction: (AppLocalizations t) =>
      t.recurringTaskEditAction,
  L10nKeys.recurringTaskAddAction: (AppLocalizations t) =>
      t.recurringTaskAddAction,
  L10nKeys.unscheduledStripTitle: (AppLocalizations t) =>
      t.unscheduledStripTitle,
  // B94：节日名 25 条 + 联系人事件类型 2 条 + 设置页新 tab/面板 14 条。
  L10nKeys.calendarFestivalNewYear: (AppLocalizations t) =>
      t.calendarFestivalNewYear,
  L10nKeys.calendarFestivalValentinesDay: (AppLocalizations t) =>
      t.calendarFestivalValentinesDay,
  L10nKeys.calendarFestivalWomensDay: (AppLocalizations t) =>
      t.calendarFestivalWomensDay,
  L10nKeys.calendarFestivalTreePlantingDay: (AppLocalizations t) =>
      t.calendarFestivalTreePlantingDay,
  L10nKeys.calendarFestivalAprilFoolsDay: (AppLocalizations t) =>
      t.calendarFestivalAprilFoolsDay,
  L10nKeys.calendarFestivalLabourDay: (AppLocalizations t) =>
      t.calendarFestivalLabourDay,
  L10nKeys.calendarFestivalYouthDay: (AppLocalizations t) =>
      t.calendarFestivalYouthDay,
  L10nKeys.calendarFestivalChildrensDay: (AppLocalizations t) =>
      t.calendarFestivalChildrensDay,
  L10nKeys.calendarFestivalTeachersDay: (AppLocalizations t) =>
      t.calendarFestivalTeachersDay,
  L10nKeys.calendarFestivalNationalDay: (AppLocalizations t) =>
      t.calendarFestivalNationalDay,
  L10nKeys.calendarFestivalChristmasEve: (AppLocalizations t) =>
      t.calendarFestivalChristmasEve,
  L10nKeys.calendarFestivalChristmasDay: (AppLocalizations t) =>
      t.calendarFestivalChristmasDay,
  L10nKeys.calendarFestivalSpringFestival: (AppLocalizations t) =>
      t.calendarFestivalSpringFestival,
  L10nKeys.calendarFestivalLanternFestival: (AppLocalizations t) =>
      t.calendarFestivalLanternFestival,
  L10nKeys.calendarFestivalDragonHeadDay: (AppLocalizations t) =>
      t.calendarFestivalDragonHeadDay,
  L10nKeys.calendarFestivalDragonBoatFestival: (AppLocalizations t) =>
      t.calendarFestivalDragonBoatFestival,
  L10nKeys.calendarFestivalQixiFestival: (AppLocalizations t) =>
      t.calendarFestivalQixiFestival,
  L10nKeys.calendarFestivalGhostFestival: (AppLocalizations t) =>
      t.calendarFestivalGhostFestival,
  L10nKeys.calendarFestivalMidAutumnFestival: (AppLocalizations t) =>
      t.calendarFestivalMidAutumnFestival,
  L10nKeys.calendarFestivalDoubleNinthFestival: (AppLocalizations t) =>
      t.calendarFestivalDoubleNinthFestival,
  L10nKeys.calendarFestivalLabaFestival: (AppLocalizations t) =>
      t.calendarFestivalLabaFestival,
  L10nKeys.calendarFestivalXiaonian: (AppLocalizations t) =>
      t.calendarFestivalXiaonian,
  L10nKeys.calendarFestivalChuxi: (AppLocalizations t) =>
      t.calendarFestivalChuxi,
  L10nKeys.calendarFestivalQingmingFestival: (AppLocalizations t) =>
      t.calendarFestivalQingmingFestival,
  L10nKeys.calendarFestivalWinterSolstice: (AppLocalizations t) =>
      t.calendarFestivalWinterSolstice,
  L10nKeys.calendarContactEventBirthday: (AppLocalizations t) =>
      t.calendarContactEventBirthday,
  L10nKeys.calendarContactEventAnniversary: (AppLocalizations t) =>
      t.calendarContactEventAnniversary,
  L10nKeys.settingsTabFestival: (AppLocalizations t) => t.settingsTabFestival,
  L10nKeys.settingsTabContacts: (AppLocalizations t) => t.settingsTabContacts,
  L10nKeys.settingsFestivalHint: (AppLocalizations t) =>
      t.settingsFestivalHint,
  L10nKeys.settingsFestivalSelectAll: (AppLocalizations t) =>
      t.settingsFestivalSelectAll,
  L10nKeys.settingsFestivalSelectNone: (AppLocalizations t) =>
      t.settingsFestivalSelectNone,
  L10nKeys.settingsFestivalNextLabel: (AppLocalizations t) =>
      t.settingsFestivalNextLabel,
  L10nKeys.settingsFestivalNextNone: (AppLocalizations t) =>
      t.settingsFestivalNextNone,
  L10nKeys.settingsContactsImportHint: (AppLocalizations t) =>
      t.settingsContactsImportHint,
  L10nKeys.settingsContactsEmpty: (AppLocalizations t) =>
      t.settingsContactsEmpty,
  L10nKeys.settingsContactsRemindPc: (AppLocalizations t) =>
      t.settingsContactsRemindPc,
  L10nKeys.settingsContactsRemindMobile: (AppLocalizations t) =>
      t.settingsContactsRemindMobile,
  L10nKeys.settingsContactsRemindAt: (AppLocalizations t) =>
      t.settingsContactsRemindAt,
  L10nKeys.settingsContactsRemindOff: (AppLocalizations t) =>
      t.settingsContactsRemindOff,
  L10nKeys.settingsContactsRemindInvalid: (AppLocalizations t) =>
      t.settingsContactsRemindInvalid,
};

/// 列表型 getter（`List<String>`）的访问器表（6 条）。
///
/// 与 `l10nAccessors` 同一套键空间，只是取值返回 `List<String>`，所以单列一张
/// 表，避免把 `Map<String, String Function(...)>` 撑成动态类型。
final Map<String, List<String> Function(AppLocalizations)> l10nListAccessors =
    <String, List<String> Function(AppLocalizations)>{
      L10nKeys.aboutToc: (AppLocalizations t) => t.aboutToc,
      L10nKeys.aboutChangelog: (AppLocalizations t) => t.aboutChangelog,
      L10nKeys.calendarWeekdaysShort: (AppLocalizations t) =>
          t.calendarWeekdaysShort,
      L10nKeys.domainWeekdayFull: (AppLocalizations t) => t.domainWeekdayFull,
      L10nKeys.goalPositionValueTags: (AppLocalizations t) =>
          t.goalPositionValueTags,
      L10nKeys.goalPositionStrengthTags: (AppLocalizations t) =>
          t.goalPositionStrengthTags,
    };

/// 允许中英同值的键（白名单）。
///
/// 只有两条，理由都是**产品事实**而非省事：
///  - `settings-language-zh`：语言选项要显示目标语言自己的写法，英文界面里
///    「简体中文」依然是「简体中文」；
///  - `settings-language-en`：「English」在中文界面里也写作「English」。
///
/// 白名单必须保持最小：往里加一条，就等于放弃了「这个 key 到底翻了没有」的
/// 自动检查。
const Set<String> sameValueWhitelist = <String>{
  L10nKeys.settingsLanguageZh,
  L10nKeys.settingsLanguageEn,
};

/// 只包一层 [L10nScope]，不加 MaterialApp —— 给「页面自己已经有 MaterialApp /
/// ProviderScope」的测试用。
Widget l10nScope(Widget child, {AppLanguage language = AppLanguage.zh}) =>
    L10nScope(
      localizations: AppLocalizations.forLanguage(language),
      child: child,
    );

/// 包 [L10nScope] + `MaterialApp` —— 给只测一段控件的测试用。
Widget l10nWrap(Widget child, {AppLanguage language = AppLanguage.zh}) =>
    l10nScope(MaterialApp(home: child), language: language);

/// 以指定语言 pump 被测 widget（默认中文态）。
Future<void> pumpL10n(
  WidgetTester tester,
  Widget child, {
  AppLanguage language = AppLanguage.zh,
}) async {
  await tester.pumpWidget(l10nWrap(child, language: language));
}
