// =============================================================================
// l10n part：学习管理页（B32 W3 / B34 W3 / B35 W3）
// =============================================================================
// 形状照 `parts\shell.dart`：
//  1. `LearningL10n` 只声明 getter / 插值方法，不带实现；
//  2. `LearningZhL10n` / `LearningEnL10n` 用 `mixin` 实现接口，`@override` 必须齐全；
//  3. 聚合在 `app_localizations.dart`：zh / en 两个子类各混一个 mixin。
//
// 本 part 只收**学习页自己**的文案，来源五处契约（并集，无重复键）：
//  - `docs\b19-plan.md` §8.3 键草案 30 条（页面/资料/计划弹窗/右轨/分节表单）；
//  - `docs\b19-plan.md` §14.14 补充键里属「文案」的 12 条（其余 `<id>` / `<n>`
//    后缀键是 W4 的 widget / test key，不进 l10n 键表）；
//  - `docs\b32-plan.md` §1 用户当轮新规格的 4 条模块/分类标题与空态；
//  - `docs\b34-plan.md` §5 资料下载 / 收藏 14 条（B34 W3）；
//  - `docs\b35-plan.md` §3.3 双标签页 / 立刻学习 / 分节导航 12 条（B35 W3：
//    11 条 getter + 1 条插值方法）。
//
// 合计 **72 条**：66 条无参 String getter + 6 条插值方法
// （总时长 / 分节数 / 右轨本周进度 / 单节分钟 / 资料已学进度 / 当前节序号）。
//
// 命名口径：kebab 键 `learning-<域>-<语义>` ↔ getter 名去掉首段后的驼峰
// （`learning-material-in-plan` ↔ `learningMaterialInPlan`），与既有
// `byGetter` / `byMethod` 两张表的登记方式一致。
//
// **键名与 getter 名一经落地不得改名** —— W4 UI 直接消费本文件。
// =============================================================================

/// 学习管理页文案。
abstract class LearningL10n {
  // --- 页面骨架 / 模块标题 ---------------------------------------------------

  /// 页面标题（也用作面包屑 / 语义标签）。
  String get learningPageTitle;

  /// 上部模块标题：学习计划。
  String get learningPlanModuleTitle;

  /// 下部模块标题：学习资源。
  String get learningResourcesModuleTitle;

  // --- 资源分类（纵向标签） --------------------------------------------------

  /// 分类标签栏标题。
  String get learningCategoryTabsTitle;

  /// 分类筛选里的「全部」。
  String get learningCategoryAll;

  /// 新建分类。
  String get learningCategoryNew;

  /// 某个分类下没有任何资料时的空态。
  String get learningCategoryEmpty;

  // --- 资料列表 / 详情 -------------------------------------------------------

  /// 一条资料都没有时的空态。
  String get learningMaterialEmpty;

  /// 详情面板还没选中资料时的空态。
  String get learningDetailEmpty;

  /// 新建资料（按钮 / 入口）。
  String get learningMaterialNew;

  /// 资料已在某个学习计划里的标记。
  String get learningMaterialInPlan;

  // --- 资料表单 --------------------------------------------------------------

  /// 新建资料表单标题。
  String get learningMaterialFormNew;

  /// 编辑资料表单标题。
  String get learningMaterialFormEdit;

  /// 表单字段：资料名称。
  String get learningMaterialFieldTitle;

  /// 表单字段：作者 / 出处。
  String get learningMaterialFieldSource;

  /// 表单字段：分类。
  String get learningMaterialFieldCategory;

  /// 表单字段：简介。
  String get learningMaterialFieldSummary;

  // --- 分节 ------------------------------------------------------------------

  /// 添加分节。
  String get learningSectionAdd;

  /// 移除分节。
  String get learningSectionRemove;

  /// 表单字段：节名。
  String get learningSectionFieldTitle;

  /// 表单字段：分节时长（分钟）。
  String get learningSectionFieldMinutes;

  // --- 加入学习计划弹窗 ------------------------------------------------------

  /// 入口按钮：加入学习计划。
  String get learningPlanAdd;

  /// 弹窗标题。
  String get learningPlanDialogTitle;

  /// 弹窗字段：每周学习日。
  String get learningPlanWeekdayLabel;

  /// 弹窗字段：每天学习时长。
  String get learningPlanDailyMinutes;

  /// 弹窗确认。
  String get learningPlanConfirm;

  /// 弹窗取消。
  String get learningPlanCancel;

  /// 加入成功后的提示。
  String get learningPlanCreated;

  /// 计划进度里的「已完成」。
  String get learningPlanProgressDone;

  // --- 学习计划清单 ----------------------------------------------------------

  /// 计划清单标题。
  String get learningPlanList;

  /// 计划名称输入。
  String get learningPlanName;

  /// 暂停计划。
  String get learningPlanPause;

  /// 恢复（继续）计划。
  String get learningPlanResume;

  /// 结束计划。
  String get learningPlanEnd;

  /// 把计划移出学习计划列表（按钮文案：点击 = 移出计划）。
  String get learningPlanRemove;

  // --- 学习记录 --------------------------------------------------------------

  /// 学习记录列表标题。
  String get learningHistoryList;

  /// 学习记录的时间范围切换。
  String get learningHistoryRange;

  // --- 右轨面板 --------------------------------------------------------------

  /// 右轨面板标题：学习计划。
  String get learningRailTitle;

  /// 右轨：今天。
  String get learningRailToday;

  /// 右轨：今天没有学习安排。
  String get learningRailEmptyToday;

  /// 右轨：拖到其他星期可改期的提示。
  String get learningRailDeferHint;

  // --- 通用 --------------------------------------------------------------

  /// 错误态的重试按钮。
  String get learningErrorRetry;

  // --- 资料下载 / 收藏（B34 W3）-----------------------------------------------

  /// 下载（按钮文案 / 图标语义）。
  String get learningDownload;

  /// 下载按钮的 tooltip：下载到本地。
  String get learningDownloadHint;

  /// 下载进行中。
  String get learningDownloading;

  /// 已下载。
  String get learningDownloaded;

  /// 下载失败。
  String get learningDownloadFailed;

  /// 该资料没有下载源（下载按钮禁用时的 tooltip）。
  String get learningDownloadNoSource;

  /// 右轨面板标题：已下载。
  String get learningDownloadedPanelTitle;

  /// 右轨「已下载」面板的空态。
  String get learningDownloadedPanelEmpty;

  /// 删除下载（文字链接）。
  String get learningRemoveDownload;

  /// 收藏（按钮文案 / 图标 tooltip）。
  String get learningFavorite;

  /// 取消收藏（按钮文案 / 图标 tooltip）。
  String get learningUnfavorite;

  /// 右轨面板标题：收藏。
  String get learningFavoritesPanelTitle;

  /// 右轨「收藏」面板的空态。
  String get learningFavoritesPanelEmpty;

  /// 打开已下载的文件。
  String get learningOpenDownloaded;

  // --- 学习页双标签页 / 分节导航（B35 W3）-------------------------------------

  /// 标签页：学习管理。
  String get learningTabManage;

  /// 标签页：学习。
  String get learningTabStudy;

  /// 右轨计划行的「立刻学习」链接。
  String get learningStartNow;

  /// 「上一节」按钮。
  String get learningPreviousSection;

  /// 「下一节」按钮。
  String get learningNextSection;

  /// 目录（TOC）按钮。
  String get learningTableOfContents;

  /// 目录条目的已学标记。
  String get learningSectionLearned;

  /// 目录条目的未学标记。
  String get learningSectionNotLearned;

  /// 「标记本节已学」按钮。
  String get learningMarkSectionLearned;

  /// 空态：课程还没有分节。
  String get learningStudyEmpty;

  /// 正文图片的替代文本兜底（没有 alt 且解析不出 URL 时显示）。
  String get learningImageAlt;

  /// 空态：没有进行中的学习计划。
  String get learningStudyNoPlan;

  /// 讲义正文：正在读取本机文件。
  String get learningStudyBodyLoading;

  /// 讲义正文：正在按下载地址自动取文。
  String get learningStudyBodyDownloading;

  /// 讲义正文：资料既没有本机文件也没有下载地址。
  String get learningStudyBodyNoSource;

  /// 讲义正文：资料声称有本机文件，但文件读不到。
  String get learningStudyBodyFileMissing;

  /// 讲义正文：自动下载失败。
  String get learningStudyBodyDownloadFailed;

  /// 讲义正文：讲义里找不到这一节的标题。
  String get learningStudyBodyNoMatch;

  /// 讲义正文：标题找到了但那一节没有正文。
  String get learningStudyBodyEmptySection;

  // --- 插值方法 --------------------------------------------------------------

  /// 资料总时长：`总时长 {n} 分钟` / `{n} min total`。
  String learningMaterialTotalMinutes(int minutes);

  /// 资料分节数：`共 {n} 节` / `{n} sections`。
  String learningMaterialSectionCount(int count);

  /// 右轨本周进度：`本周 {done}/{total} 节` / `{done}/{total} this week`。
  String learningRailProgress(int done, int total);

  /// 单节时长：`{n} 分钟` / `{n} min`。
  String learningSectionMinutes(int minutes);

  /// 资料已学进度：`已学 {done}/{total} 节` / `{done}/{total} sections learned`。
  String learningMaterialProgress(int done, int total);

  /// 当前节序号：`第 {index} 节` / `Section {index}`。
  String learningSectionIndex(int index);
}

/// 学习管理页文案：简体中文。
mixin LearningZhL10n implements LearningL10n {
  @override
  String get learningPageTitle => '学习管理';

  @override
  String get learningPlanModuleTitle => '学习计划';

  @override
  String get learningResourcesModuleTitle => '学习资源';

  @override
  String get learningCategoryTabsTitle => '资源分类';

  @override
  String get learningCategoryAll => '全部';

  @override
  String get learningCategoryNew => '新建分类';

  @override
  String get learningCategoryEmpty => '该分类下还没有资料';

  @override
  String get learningMaterialEmpty => '还没有学习资料';

  @override
  String get learningDetailEmpty => '还没有选中资料';

  @override
  String get learningMaterialNew => '新建资料';

  @override
  String get learningMaterialInPlan => '已加入计划';

  @override
  String get learningMaterialFormNew => '新建学习资料';

  @override
  String get learningMaterialFormEdit => '编辑学习资料';

  @override
  String get learningMaterialFieldTitle => '资料名称';

  @override
  String get learningMaterialFieldSource => '作者 / 出处';

  @override
  String get learningMaterialFieldCategory => '分类';

  @override
  String get learningMaterialFieldSummary => '简介';

  @override
  String get learningSectionAdd => '添加分节';

  @override
  String get learningSectionRemove => '移除分节';

  @override
  String get learningSectionFieldTitle => '节名';

  @override
  String get learningSectionFieldMinutes => '分节时长（分钟）';

  @override
  String get learningPlanAdd => '加入学习计划';

  @override
  String get learningPlanDialogTitle => '加入学习计划';

  @override
  String get learningPlanWeekdayLabel => '每周学习日';

  @override
  String get learningPlanDailyMinutes => '每天学习时长';

  @override
  String get learningPlanConfirm => '确定';

  @override
  String get learningPlanCancel => '取消';

  @override
  String get learningPlanCreated => '已加入学习计划';

  @override
  String get learningPlanProgressDone => '已完成';

  @override
  String get learningPlanList => '学习计划清单';

  @override
  String get learningPlanName => '计划名称';

  @override
  String get learningPlanPause => '暂停';

  @override
  String get learningPlanResume => '恢复';

  @override
  String get learningPlanEnd => '结束';

  @override
  String get learningPlanRemove => '移出计划';

  @override
  String get learningHistoryList => '学习记录';

  @override
  String get learningHistoryRange => '时间范围';

  @override
  String get learningRailTitle => '学习计划';

  @override
  String get learningRailToday => '今天';

  @override
  String get learningRailEmptyToday => '今天没有学习安排';

  @override
  String get learningRailDeferHint => '拖到其他星期可改期';

  @override
  String get learningErrorRetry => '重试';

  @override
  String get learningDownload => '下载';

  @override
  String get learningDownloadHint => '下载到本地';

  @override
  String get learningDownloading => '下载中…';

  @override
  String get learningDownloaded => '已下载';

  @override
  String get learningDownloadFailed => '下载失败';

  @override
  String get learningDownloadNoSource => '该资料没有下载源';

  @override
  String get learningDownloadedPanelTitle => '已下载';

  @override
  String get learningDownloadedPanelEmpty => '还没有下载过的资料';

  @override
  String get learningRemoveDownload => '删除下载';

  @override
  String get learningFavorite => '收藏';

  @override
  String get learningUnfavorite => '取消收藏';

  @override
  String get learningFavoritesPanelTitle => '收藏';

  @override
  String get learningFavoritesPanelEmpty => '还没有收藏的资料';

  @override
  String get learningOpenDownloaded => '打开';

  @override
  String get learningTabManage => '学习管理';

  @override
  String get learningTabStudy => '学习';

  @override
  String get learningStartNow => '立刻学习';

  @override
  String get learningPreviousSection => '上一节';

  @override
  String get learningNextSection => '下一节';

  @override
  String get learningTableOfContents => '目录';

  @override
  String get learningSectionLearned => '已学';

  @override
  String get learningSectionNotLearned => '未学';

  @override
  String get learningMarkSectionLearned => '标记本节已学';

  @override
  String get learningStudyEmpty => '这门课还没有分节';

  @override
  String get learningImageAlt => '图片';

  @override
  String get learningStudyNoPlan => '还没有进行中的学习计划';

  @override
  String get learningStudyBodyLoading => '正在读取讲义…';

  @override
  String get learningStudyBodyDownloading => '正在下载讲义…';

  @override
  String get learningStudyBodyNoSource => '这条资料还没有讲义文件';

  @override
  String get learningStudyBodyFileMissing => '本机找不到讲义文件，请先下载';

  @override
  String get learningStudyBodyDownloadFailed => '讲义下载失败';

  @override
  String get learningStudyBodyNoMatch => '讲义里找不到这一节';

  @override
  String get learningStudyBodyEmptySection => '这一节还没有正文';

  @override
  String learningMaterialTotalMinutes(int minutes) => '总时长 $minutes 分钟';

  @override
  String learningMaterialSectionCount(int count) => '共 $count 节';

  @override
  String learningRailProgress(int done, int total) => '本周 $done/$total 节';

  @override
  String learningSectionMinutes(int minutes) => '$minutes 分钟';

  @override
  String learningMaterialProgress(int done, int total) => '已学 $done/$total 节';

  @override
  String learningSectionIndex(int index) => '第 $index 节';
}

/// 学习管理页文案：English。
mixin LearningEnL10n implements LearningL10n {
  @override
  String get learningPageTitle => 'Learning';

  @override
  String get learningPlanModuleTitle => 'Learning Plan';

  @override
  String get learningResourcesModuleTitle => 'Learning Resources';

  @override
  String get learningCategoryTabsTitle => 'Resource categories';

  @override
  String get learningCategoryAll => 'All';

  @override
  String get learningCategoryNew => 'New category';

  @override
  String get learningCategoryEmpty => 'No materials in this category';

  @override
  String get learningMaterialEmpty => 'No study materials yet';

  @override
  String get learningDetailEmpty => 'Nothing selected';

  @override
  String get learningMaterialNew => 'New material';

  @override
  String get learningMaterialInPlan => 'In a plan';

  @override
  String get learningMaterialFormNew => 'New study material';

  @override
  String get learningMaterialFormEdit => 'Edit study material';

  @override
  String get learningMaterialFieldTitle => 'Title';

  @override
  String get learningMaterialFieldSource => 'Author or source';

  @override
  String get learningMaterialFieldCategory => 'Category';

  @override
  String get learningMaterialFieldSummary => 'Summary';

  @override
  String get learningSectionAdd => 'Add section';

  @override
  String get learningSectionRemove => 'Remove section';

  @override
  String get learningSectionFieldTitle => 'Section title';

  @override
  String get learningSectionFieldMinutes => 'Section length (min)';

  @override
  String get learningPlanAdd => 'Add to plan';

  @override
  String get learningPlanDialogTitle => 'Add to study plan';

  @override
  String get learningPlanWeekdayLabel => 'Study days';

  @override
  String get learningPlanDailyMinutes => 'Daily minutes';

  @override
  String get learningPlanConfirm => 'Confirm';

  @override
  String get learningPlanCancel => 'Cancel';

  @override
  String get learningPlanCreated => 'Added to study plan';

  @override
  String get learningPlanProgressDone => 'Done';

  @override
  String get learningPlanList => 'Study plans';

  @override
  String get learningPlanName => 'Plan name';

  @override
  String get learningPlanPause => 'Pause';

  @override
  String get learningPlanResume => 'Resume';

  @override
  String get learningPlanEnd => 'End';

  @override
  String get learningPlanRemove => 'Remove from plan';

  @override
  String get learningHistoryList => 'Study history';

  @override
  String get learningHistoryRange => 'Range';

  @override
  String get learningRailTitle => 'Study plan';

  @override
  String get learningRailToday => 'Today';

  @override
  String get learningRailEmptyToday => 'Nothing scheduled today';

  @override
  String get learningRailDeferHint => 'Drag to another weekday to reschedule';

  @override
  String get learningErrorRetry => 'Retry';

  @override
  String get learningDownload => 'Download';

  @override
  String get learningDownloadHint => 'Download to local';

  @override
  String get learningDownloading => 'Downloading…';

  @override
  String get learningDownloaded => 'Downloaded';

  @override
  String get learningDownloadFailed => 'Download failed';

  @override
  String get learningDownloadNoSource => 'No download source';

  @override
  String get learningDownloadedPanelTitle => 'Downloaded';

  @override
  String get learningDownloadedPanelEmpty => 'Nothing downloaded yet';

  @override
  String get learningRemoveDownload => 'Remove download';

  @override
  String get learningFavorite => 'Favorite';

  @override
  String get learningUnfavorite => 'Remove favorite';

  @override
  String get learningFavoritesPanelTitle => 'Favorites';

  @override
  String get learningFavoritesPanelEmpty => 'No favorites yet';

  @override
  String get learningOpenDownloaded => 'Open';

  @override
  String get learningTabManage => 'Manage';

  @override
  String get learningTabStudy => 'Study';

  @override
  String get learningStartNow => 'Study now';

  @override
  String get learningPreviousSection => 'Previous section';

  @override
  String get learningNextSection => 'Next section';

  @override
  String get learningTableOfContents => 'Contents';

  @override
  String get learningSectionLearned => 'Learned';

  @override
  String get learningSectionNotLearned => 'Not learned';

  @override
  String get learningMarkSectionLearned => 'Mark section learned';

  @override
  String get learningStudyEmpty => 'This course has no sections yet';

  @override
  String get learningImageAlt => 'Image';

  @override
  String get learningStudyNoPlan => 'No active study plan';

  @override
  String get learningStudyBodyLoading => 'Loading handout…';

  @override
  String get learningStudyBodyDownloading => 'Downloading handout…';

  @override
  String get learningStudyBodyNoSource => 'This material has no handout file';

  @override
  String get learningStudyBodyFileMissing =>
      'Handout file not found; download it first';

  @override
  String get learningStudyBodyDownloadFailed =>
      'Failed to download the handout';

  @override
  String get learningStudyBodyNoMatch => 'This section is not in the handout';

  @override
  String get learningStudyBodyEmptySection => 'This section has no text yet';

  @override
  String learningMaterialTotalMinutes(int minutes) => '$minutes min total';

  @override
  String learningMaterialSectionCount(int count) => '$count sections';

  @override
  String learningRailProgress(int done, int total) => '$done/$total this week';

  @override
  String learningSectionMinutes(int minutes) => '$minutes min';

  @override
  String learningMaterialProgress(int done, int total) =>
      '$done/$total sections learned';

  @override
  String learningSectionIndex(int index) => 'Section $index';
}
