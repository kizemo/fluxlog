// =============================================================================
// l10n part：应用外壳（导航 / 快捷键 / 右轨面板，Task 61）
// =============================================================================
// 一个 part = 一个模块的「接口 + 中英两态实现」。形状照 `parts\settings.dart`：
//  1. `ShellL10n` 只声明 getter，不带任何实现；
//  2. `ShellZhL10n` / `ShellEnL10n` 用 `mixin` 实现接口，`@override` 必须齐全；
//  3. 聚合在 `app_localizations.dart`：zh / en 两个子类各混一个 mixin。
//
// 本 part 只收**外壳自己**的文案：左导航 6 项、导航底注「页面切换」、快捷键面板
// 标题与 10 条快捷键说明、右轨 4 个面板的 7 条标题/按钮文案。
//
// 品牌标题（FluxLog / fluxlog）**不新增 getter** —— 复用 `parts\about.dart` 里
// 既有的 `appName`（zh `FluxLog` / en `fluxlog`）。
//
// 中文取值与迁入前的 UI 字面量**逐字一致**（含全角 `＋` 与斜杠两侧的空格），
// 所以中文界面的渲染结果不变。
// =============================================================================

/// 应用外壳文案。
abstract class ShellL10n {
  // --- 左导航 6 项 -----------------------------------------------------------

  /// 左导航：日志。
  String get shellNavToday;

  /// 左导航：待办（B42 / C7 起由「待办池」改名，Key 名不动）。
  String get shellNavInbox;

  /// 左导航：习惯。
  String get shellNavHabits;

  /// 左导航：项目。
  String get shellNavProjects;

  /// 左导航：日历。
  String get shellNavCalendar;

  /// 左导航：设置。
  String get shellNavSettings;

  /// 左导航：目标。
  ///
  /// Task 64 起「设置」沉底成齿轮（左栏项数仍是 6），第 6 项换成「目标」。
  String get shellNavGoals;

  /// 左导航：蓝图。
  ///
  /// Task 72（裁决 D-72-b）：蓝图从目标页第 4 个页签升级为第 7 个导航项。
  String get shellNavBlueprint;

  /// 左导航：学习。
  ///
  /// B16：新增占位项，排在「项目」之后、「日历」之前（序位 07）。
  /// B42 / C7：显示文案由「学习管理」改名为「学习」（Key 名不动）。
  String get shellNavLearning;

  /// 左导航：心态。
  ///
  /// B42 / C7：新增第 9 项，排在「日历」之后、底部「设置」行之前；
  /// 本轮只落地占位页（`pages\mood_page.dart`），页面设计下一轮做。
  String get shellNavMood;

  /// 心态占位页的正文说明（一句，占位用）。
  String get moodPlaceholder;

  /// 左导航：蓝图（快捷键说明口径，`Ctrl+7`）。
  String get shellNavBlueprintDesc;

  // --- 面板标题 / 导航底注 ---------------------------------------------------

  /// 右轨「快捷键」面板标题。
  String get shellShortcutsTitle;

  /// 导航底注：页面切换。
  String get shellPageSwitch;

  // --- 快捷键说明 10 条 ------------------------------------------------------

  /// 快捷键：＋ 手写一条。
  String get shellKeyAddEntry;

  /// 快捷键：打卡第一条未打习惯。
  String get shellKeyCheckFirstHabit;

  /// 快捷键：切日期。
  String get shellKeySwitchDate;

  /// 快捷键：勾选 / 取消勾选。
  String get shellKeyToggleCheck;

  /// 快捷键：展开回填。
  String get shellKeyExpandBackfill;

  /// 快捷键：关闭弹层。
  String get shellKeyClosePopup;

  /// 快捷键：切页。
  String get shellKeySwitchTab;

  /// 快捷键：切到项目。
  String get shellKeyGoProjects;

  /// 快捷键：切到目标。
  String get shellKeyGoGoals;

  /// 快捷键：切到蓝图。
  String get shellKeyGoBlueprint;

  // --- B120 全局检索 ---------------------------------------------------------

  /// 快捷键与弹层标题：全局检索。
  String get shellKeySearch;

  /// 检索输入框提示。
  String get shellSearchHint;

  /// 空查询提示。
  String get shellSearchEmptyQuery;

  /// 无结果提示。
  String get shellSearchNoResults;

  /// 检索加载态。
  String get shellSearchLoading;

  /// 检索分组：日志。
  String get shellSearchGroupLog;

  /// 检索分组：待办 / 计划条目。
  String get shellSearchGroupPlan;

  /// 检索分组：待办池（B121）。
  String get shellSearchGroupTodo;

  /// 检索分组：目标（B121）。
  String get shellSearchGroupGoal;

  /// 检索分组：项目。
  String get shellSearchGroupProject;

  /// 检索分组：学习资料。
  String get shellSearchGroupLearning;

  /// 检索分组：习惯（B121）。
  String get shellSearchGroupHabit;

  /// 检索分组：循环任务（B123）。
  String get shellSearchGroupRecurring;

  /// 检索分组：联系人纪念日（B124）。
  String get shellSearchGroupContact;

  /// 检索分组展开按钮：查看全部（B122）。
  String get shellSearchShowAll;

  /// 检索分组收起按钮：收起（B122）。
  String get shellSearchCollapse;

  // --- 右轨 4 个面板的 7 条文案 ----------------------------------------------

  /// 右轨面板：待办列表。
  String get shellPanelTodoList;

  /// 右轨面板：添加待办。
  String get shellPanelAddTodo;

  /// 右轨面板：习惯速览。
  String get shellPanelHabitOverview;

  /// 右轨面板：添加习惯。
  String get shellPanelAddHabit;

  /// 右轨面板：循环任务。
  String get shellPanelRecurringTasks;

  /// 右轨面板：添加循环任务。
  String get shellPanelAddRecurringTask;

  /// 右轨面板：闭环提示。
  String get shellPanelLoopHint;

  // --- 同步页 61 条（B69 W3-C1） ---------------------------------------------

  /// 左导航：同步。
  String get shellNavSync;
  String get syncTitle;
  String get syncSubtitle;
  String get syncSectionIdentity;
  String get syncDeviceIdLabel;
  String get syncMachineCodeLabel;
  String get syncMachineCodeUnset;
  String get syncDisplayNameLabel;
  String get syncSave;
  String get syncSaved;
  String get syncSectionPassword;
  String get syncPasswordLabel;
  String get syncPasswordHint;
  String get syncPasswordSet;
  String get syncPasswordUpdate;
  String get syncPasswordNote;
  String get syncPasswordEmpty;
  String get syncPasswordDone;
  String get syncSectionDiscover;
  String get syncScan;
  String get syncScanning;
  String get syncScanEmpty;
  String get syncScanTimeout;
  String get syncScanFailed;

  /// 发现端口绑不上（`DiscoveryFailureKind.bindFailed`）。
  String get syncScanPortInUse;

  /// 广播被系统 / 驱动 / 网卡拒绝（`DiscoveryFailureKind.broadcastDisabled`）。
  String get syncScanBroadcastBlocked;

  /// 探测包根本发不出去（`DiscoveryFailureKind.sendFailed`）。
  String get syncScanSendFailed;

  String get syncDiscoveryOnly;
  String get syncDiscoveryUnavailable;
  String get syncAddressLabel;
  String get syncPairAction;
  String get syncPairTitle;
  String get syncPairMachineCode;
  String get syncPairPassword;
  String get syncPairConfirm;
  String get syncCancel;
  String get syncPairBadMachineCode;
  String get syncPairBadPassword;
  String get syncPairUnreachable;
  String get syncPairFailed;
  String get syncPairSuccess;
  String get syncSectionPeers;
  String get syncPeersEmpty;
  String get syncNeverSynced;
  String get syncSyncNow;
  String get syncSyncing;
  String get syncSyncOk;
  String get syncAppliedLabel;
  String get syncConflictsLabel;
  String get syncRemove;
  String get syncRemoveConfirm;
  String get syncSectionServer;
  String get syncServerOn;
  String get syncServerOff;
  String get syncServerRunning;
  String get syncServerStopped;
  String get syncServerPort;
  String get syncServerPortInUse;
  String get syncServerNeedPassword;
  String get syncSectionConflicts;
  String get syncConflictEmpty;
  String get syncConflictTable;
  String get syncConflictField;
  String get syncConflictLocal;
  String get syncConflictRemote;
  String get syncLoadFailed;

  /// 同步页顶部概览条：五个标签。
  String get syncOverviewDevice;
  String get syncOverviewCredential;
  String get syncOverviewServer;
  String get syncOverviewPeers;
  String get syncOverviewConflicts;

  /// 概览条取值：已设置 / 未设置。
  String get syncOverviewReady;
  String get syncOverviewNotSet;

  /// 概览条加载态。
  String get syncOverviewLoading;

  // --- B82-Q 手机扫码配对 ---------------------------------------------------

  /// 出码按钮文案（桌面端）。
  String get syncQrAction;

  /// 二维码弹窗标题。
  String get syncQrTitle;

  /// 扫码提示（手机端）。
  String get syncQrHint;

  /// 二维码泄露警告：码等同于配对权限。
  String get syncQrWarning;

  /// 没有可用局域网地址。
  String get syncQrNoLan;

  /// 多网卡时的下拉标签。
  String get syncQrLanLabel;

  /// 二维码有效期说明。
  String get syncQrExpires;

  /// 服务端未启动 / 没有口令时不能出码。
  String get syncQrNeedServer;

  /// 同步通道分段：局域网。
  String get syncChannelLan;

  /// 同步通道分段：WebDAV。
  String get syncChannelWebDav;

  /// WebDAV 服务器配置卡标题。
  String get syncSectionWebDavServer;

  /// WebDAV 配置区的「帮助」按钮（B84）。
  String get syncWebDavHelp;

  /// 帮助对话框标题。
  String get syncWebDavHelpTitle;

  /// 帮助对话框导语（三栏填完先保存再测试）。
  String get syncWebDavHelpIntro;

  /// 帮助：服务器地址一栏怎么填。
  String get syncWebDavHelpEndpoint;

  /// 帮助：账号一栏怎么填。
  String get syncWebDavHelpUser;

  /// 帮助：密码一栏怎么填（应用密码，不是登录密码）。
  String get syncWebDavHelpPassword;

  /// 帮助：坚果云入口的引导句。
  String get syncWebDavHelpJianguoyun;

  /// 帮助：可点击的坚果云官网链接文案。
  String get syncWebDavHelpLink;

  /// 帮助：附图的说明（坚果云取应用密码的路径）。
  String get syncWebDavHelpImageCaption;

  /// WebDAV 根地址字段标签。
  String get syncWebDavEndpointLabel;

  /// WebDAV 用户名字段标签。
  String get syncWebDavUserLabel;

  /// WebDAV 口令字段标签。
  String get syncWebDavPasswordLabel;

  /// 口令不落盘说明。
  String get syncWebDavPasswordNote;

  /// 保存配置按钮。
  String get syncWebDavSave;

  /// 配置已保存。
  String get syncWebDavSaved;

  /// 配置保存失败。
  String get syncWebDavSaveFailed;

  /// 根地址格式不合法。
  String get syncWebDavBadEndpoint;

  /// 测试连接按钮。
  String get syncWebDavTest;

  /// 正在测试连接。
  String get syncWebDavTesting;

  /// 测试连接成功。
  String get syncWebDavTestOk;

  /// WebDAV 设备卡标题。
  String get syncSectionWebDavDevices;

  /// 扫描服务器按钮。
  String get syncWebDavScanServer;

  /// 手动输入机器码按钮。
  String get syncWebDavManualEntry;

  /// 扫描结果为空。
  String get syncWebDavScanEmpty;

  /// 机器码字段标签。
  String get syncWebDavPeerCodeLabel;

  /// 缺少机器码。
  String get syncWebDavNeedMachineCode;

  /// 选用扫描到的设备。
  String get syncWebDavUsePeer;

  /// 401 未授权。
  String get syncWebDavUnauthorized;

  /// 403 禁止访问。
  String get syncWebDavForbidden;

  /// 404 路径不存在。
  String get syncWebDavNotFound;

  /// 507 空间不足。
  String get syncWebDavInsufficientStorage;

  /// 请求超时。
  String get syncWebDavTimeout;

  /// 无法连接。
  String get syncWebDavUnreachable;

  /// 协议错误。
  String get syncWebDavProtocol;

  /// 配对口令字段标签。
  String get syncWebDavPairPasswordLabel;

  /// 配对口令不落盘说明。
  String get syncWebDavPairPasswordNote;

  /// 发起配对按钮。
  String get syncWebDavPair;

  /// 正在配对。
  String get syncWebDavPairing;

  /// 配对成功、可以同步了。
  String get syncWebDavPaired;

  /// 缺少配对口令。
  String get syncWebDavPairPasswordMissing;
}

/// 应用外壳文案：简体中文。
mixin ShellZhL10n implements ShellL10n {
  @override
  String get shellNavToday => '日志';

  @override
  String get shellNavInbox => '待办';

  @override
  String get shellNavHabits => '习惯';

  @override
  String get shellNavProjects => '项目';

  @override
  String get shellNavCalendar => '日历';

  @override
  String get shellNavSettings => '设置';

  @override
  String get shellNavGoals => '目标';

  @override
  String get shellNavBlueprint => '蓝图';

  @override
  String get shellNavLearning => '学习';

  @override
  String get shellNavMood => '心态';

  @override
  String get moodPlaceholder => '心态页面将在下一轮完成设计。';

  @override
  String get shellNavBlueprintDesc => '切到蓝图';

  @override
  String get shellShortcutsTitle => '快捷键';

  @override
  String get shellPageSwitch => '页面切换';

  @override
  String get shellKeyAddEntry => '＋ 手写一条';

  @override
  String get shellKeyCheckFirstHabit => '打卡第一条未打习惯';

  @override
  String get shellKeySwitchDate => '切日期';

  @override
  String get shellKeyToggleCheck => '勾选 / 取消勾选';

  @override
  String get shellKeyExpandBackfill => '展开回填';

  @override
  String get shellKeyClosePopup => '关闭弹层';

  @override
  String get shellKeySwitchTab => '切页';

  @override
  String get shellKeyGoProjects => '切到项目';

  @override
  String get shellKeyGoGoals => '切到目标';

  @override
  String get shellKeyGoBlueprint => '切到蓝图';

  @override
  String get shellKeySearch => '全局检索';

  @override
  String get shellSearchHint => '搜索日志、待办、项目与学习资料…';

  @override
  String get shellSearchEmptyQuery => '输入关键词开始检索';

  @override
  String get shellSearchNoResults => '没有匹配的结果';

  @override
  String get shellSearchLoading => '正在检索…';

  @override
  String get shellSearchGroupLog => '日志';

  @override
  String get shellSearchGroupPlan => '待办';

  @override
  String get shellSearchGroupTodo => '待办池';

  @override
  String get shellSearchGroupGoal => '目标';

  @override
  String get shellSearchGroupProject => '项目';

  @override
  String get shellSearchGroupLearning => '学习资料';

  @override
  String get shellSearchGroupHabit => '习惯';

  @override
  String get shellSearchGroupRecurring => '循环任务';

  @override
  String get shellSearchGroupContact => '联系人纪念日';

  @override
  String get shellSearchShowAll => '查看全部';

  @override
  String get shellSearchCollapse => '收起';

  @override
  String get shellPanelTodoList => '待办列表';

  @override
  String get shellPanelAddTodo => '添加待办';

  @override
  String get shellPanelHabitOverview => '习惯速览';

  @override
  String get shellPanelAddHabit => '添加习惯';

  @override
  String get shellPanelRecurringTasks => '循环任务';

  @override
  String get shellPanelAddRecurringTask => '添加循环任务';

  @override
  String get shellPanelLoopHint => '闭环提示';

  @override
  String get shellNavSync => '同步';
  @override
  String get syncTitle => '同步';
  @override
  String get syncSubtitle => '在本机与手机端之间通过局域网同步数据';
  @override
  String get syncSectionIdentity => '本机身份';
  @override
  String get syncDeviceIdLabel => '设备 ID';
  @override
  String get syncMachineCodeLabel => '机器码';
  @override
  String get syncMachineCodeUnset => '设置口令后生成机器码';
  @override
  String get syncDisplayNameLabel => '设备名称';
  @override
  String get syncSave => '保存';
  @override
  String get syncSaved => '已保存';
  @override
  String get syncSectionPassword => '本机口令';
  @override
  String get syncPasswordLabel => '口令';
  @override
  String get syncPasswordHint => '至少 6 位';
  @override
  String get syncPasswordSet => '设置口令';
  @override
  String get syncPasswordUpdate => '修改口令';
  @override
  String get syncPasswordNote => '口令只用于派生密钥，明文不会写入磁盘或日志';
  @override
  String get syncPasswordEmpty => '口令不能为空';
  @override
  String get syncPasswordDone => '口令已设置';
  @override
  String get syncSectionDiscover => '发现设备';
  @override
  String get syncScan => '扫描局域网';
  @override
  String get syncScanning => '扫描中…';
  @override
  String get syncScanEmpty => '未发现设备';
  @override
  String get syncScanTimeout => '扫描超时，请重试';
  @override
  String get syncScanFailed => '扫描失败';
  @override
  String get syncScanPortInUse => '发现端口被占用，无法开始局域网发现';
  @override
  String get syncScanBroadcastBlocked => '系统阻止了广播发送，请检查网络与防火墙设置';
  @override
  String get syncScanSendFailed => '探测包发送失败，请检查网络连接';
  @override
  String get syncDiscoveryOnly => '该设备仅支持被发现，请用 WebDAV 同步';
  @override
  String get syncDiscoveryUnavailable => '局域网发现不可用';
  @override
  String get syncAddressLabel => '地址';
  @override
  String get syncPairAction => '配对';
  @override
  String get syncPairTitle => '配对设备';
  @override
  String get syncPairMachineCode => '对方机器码';
  @override
  String get syncPairPassword => '对方口令';
  @override
  String get syncPairConfirm => '配对';
  @override
  String get syncCancel => '取消';
  @override
  String get syncPairBadMachineCode => '机器码格式不对，应形如 ABCD-EFGH-IJKL-MNOP';
  @override
  String get syncPairBadPassword => '口令不正确';
  @override
  String get syncPairUnreachable => '连不上对方设备';
  @override
  String get syncPairFailed => '配对失败';
  @override
  String get syncPairSuccess => '配对成功';
  @override
  String get syncSectionPeers => '已配对设备';
  @override
  String get syncPeersEmpty => '还没有配对设备';
  @override
  String get syncNeverSynced => '从未同步';
  @override
  String get syncSyncNow => '立即同步';
  @override
  String get syncSyncing => '同步中…';
  @override
  String get syncSyncOk => '同步完成';
  @override
  String get syncAppliedLabel => '应用';
  @override
  String get syncConflictsLabel => '冲突';
  @override
  String get syncRemove => '移除';
  @override
  String get syncRemoveConfirm => '移除后需要重新配对才能再同步';
  @override
  String get syncSectionServer => '本机服务';
  @override
  String get syncServerOn => '启动服务';
  @override
  String get syncServerOff => '停止服务';
  @override
  String get syncServerRunning => '服务运行中';
  @override
  String get syncServerStopped => '服务已停止';
  @override
  String get syncServerPort => '端口';
  @override
  String get syncServerPortInUse => '端口被占用，请换一个端口';
  @override
  String get syncServerNeedPassword => '先设置口令再启动服务';
  @override
  String get syncSectionConflicts => '冲突箱';
  @override
  String get syncConflictEmpty => '无冲突';
  @override
  String get syncConflictTable => '表';
  @override
  String get syncConflictField => '字段';
  @override
  String get syncConflictLocal => '本地';
  @override
  String get syncConflictRemote => '远端';
  @override
  String get syncLoadFailed => '加载失败';

  @override
  String get syncOverviewDevice => '设备';

  @override
  String get syncOverviewCredential => '口令';

  @override
  String get syncOverviewServer => '服务端';

  @override
  String get syncOverviewPeers => '对端';

  @override
  String get syncOverviewConflicts => '冲突';

  @override
  String get syncOverviewReady => '已设置';

  @override
  String get syncOverviewNotSet => '未设置';

  @override
  String get syncOverviewLoading => '正在读取同步状态…';

  @override
  String get syncQrAction => '生成配对二维码';

  @override
  String get syncQrTitle => '手机扫码配对';

  @override
  String get syncQrHint => '用手机相机扫这个码，确认后即可免口令配对并立即同步。';

  @override
  String get syncQrWarning => '二维码等同于把配对权限交给对方，请勿截图外传。';

  @override
  String get syncQrNoLan => '未找到局域网 IP，请检查网络连接。';

  @override
  String get syncQrLanLabel => '出码地址';

  @override
  String get syncQrExpires => '二维码 10 分钟内有效，过期请重新生成。';

  @override
  String get syncQrNeedServer => '请先启动本机服务端并设置口令。';

  @override
  String get syncChannelLan => '局域网';

  @override
  String get syncChannelWebDav => 'WebDAV 云盘';

  @override
  String get syncSectionWebDavServer => 'WebDAV 服务器';

  @override
  String get syncWebDavHelp => '帮助';

  @override
  String get syncWebDavHelpTitle => 'WebDAV 怎么填';

  @override
  String get syncWebDavHelpIntro => '任一款支持 WebDAV 的网盘都能做中转：三栏填完点「保存」，再点「测试连接」。';

  @override
  String get syncWebDavHelpEndpoint =>
      '服务器地址：网盘给你的 WebDAV 目录地址，要写到远端目录这一级，例如 https://dav.jianguoyun.com/dav/FluxLog/';

  @override
  String get syncWebDavHelpUser => '账号：网盘的登录邮箱（坚果云就是注册邮箱）。';

  @override
  String get syncWebDavHelpPassword =>
      '密码：网盘生成的「应用密码」，不是登录密码 —— 登录密码永远不会通过。';

  @override
  String get syncWebDavHelpJianguoyun => '还没有网盘？坚果云免费版就够用（每月 1 GB 上传）：';

  @override
  String get syncWebDavHelpLink => '打开坚果云官网 https://www.jianguoyun.com/';

  @override
  String get syncWebDavHelpImageCaption => '坚果云：账户信息 → 安全选项 → 添加应用密码';

  @override
  String get syncWebDavEndpointLabel => '根地址';

  @override
  String get syncWebDavUserLabel => '用户名';

  @override
  String get syncWebDavPasswordLabel => '口令';

  @override
  String get syncWebDavPasswordNote =>
      '口令只留在内存，不会写入本地数据库；重启后需要重新输入。';

  @override
  String get syncWebDavSave => '保存配置';

  @override
  String get syncWebDavSaved => '配置已保存，但还没和对方配对，现在还不能同步。';

  @override
  String get syncWebDavSaveFailed => '配置保存失败，请重试。';

  @override
  String get syncWebDavBadEndpoint => '根地址需要以 http 或 https 开头，且不能包含账号密码。';

  @override
  String get syncWebDavTest => '测试连接';

  @override
  String get syncWebDavTesting => '正在测试连接…';

  @override
  String get syncWebDavTestOk => '连接成功，服务器可读写。';

  @override
  String get syncSectionWebDavDevices => 'WebDAV 设备';

  @override
  String get syncWebDavScanServer => '扫描服务器';

  @override
  String get syncWebDavManualEntry => '手动输入机器码';

  @override
  String get syncWebDavScanEmpty => '服务器上还没有别的设备。';

  @override
  String get syncWebDavPeerCodeLabel => '对方机器码';

  @override
  String get syncWebDavNeedMachineCode => '请填写对方机器码，或先扫描服务器。';

  @override
  String get syncWebDavUsePeer => '选用';

  @override
  String get syncWebDavUnauthorized => '服务器拒绝了这个用户名或口令（401）。';

  @override
  String get syncWebDavForbidden => '账号没有访问该目录的权限（403）。';

  @override
  String get syncWebDavNotFound => '服务器上没有这个目录（404）。';

  @override
  String get syncWebDavInsufficientStorage => '服务器剩余空间不足（507）。';

  @override
  String get syncWebDavTimeout => '连接服务器超时，请检查网络。';

  @override
  String get syncWebDavUnreachable => '连不上服务器，请检查地址与网络。';

  @override
  String get syncWebDavProtocol => '服务器返回的内容不符合 WebDAV 协议。';

  @override
  String get syncWebDavPairPasswordLabel => '配对口令';

  @override
  String get syncWebDavPairPasswordNote => '配对口令只用于这一次握手，不会写入本地数据库。';

  @override
  String get syncWebDavPair => '与该设备配对';

  @override
  String get syncWebDavPairing => '正在配对…';

  @override
  String get syncWebDavPaired => '配对成功，可以开始同步了。';

  @override
  String get syncWebDavPairPasswordMissing => '请填写这台设备上设置的配对口令。';
}

/// 应用外壳文案：English。
mixin ShellEnL10n implements ShellL10n {
  @override
  String get shellNavToday => 'Journal';

  @override
  String get shellNavInbox => 'To-do';

  @override
  String get shellNavHabits => 'Habits';

  @override
  String get shellNavProjects => 'Projects';

  @override
  String get shellNavCalendar => 'Calendar';

  @override
  String get shellNavSettings => 'Settings';

  @override
  String get shellNavGoals => 'Goals';

  @override
  String get shellNavBlueprint => 'Blueprint';

  @override
  String get shellNavLearning => 'Learning';

  @override
  String get shellNavMood => 'Mood';

  @override
  String get moodPlaceholder => 'The mood page design is coming next round.';

  @override
  String get shellNavBlueprintDesc => 'Go to blueprint';

  @override
  String get shellShortcutsTitle => 'Shortcuts';

  @override
  String get shellPageSwitch => 'Page switch';

  @override
  String get shellKeyAddEntry => '+ Add an entry';

  @override
  String get shellKeyCheckFirstHabit => 'Check the first unchecked habit';

  @override
  String get shellKeySwitchDate => 'Switch date';

  @override
  String get shellKeyToggleCheck => 'Check / uncheck';

  @override
  String get shellKeyExpandBackfill => 'Expand backfill';

  @override
  String get shellKeyClosePopup => 'Close popup';

  @override
  String get shellKeySwitchTab => 'Switch tab';

  @override
  String get shellKeyGoProjects => 'Go to Projects';

  @override
  String get shellKeyGoGoals => 'Go to Goals';

  @override
  String get shellKeyGoBlueprint => 'Go to Blueprint';

  @override
  String get shellKeySearch => 'Search';

  @override
  String get shellSearchHint =>
      'Search logs, todos, projects and learning materials…';

  @override
  String get shellSearchEmptyQuery => 'Type a keyword to start searching';

  @override
  String get shellSearchNoResults => 'No matching results';

  @override
  String get shellSearchLoading => 'Searching…';

  @override
  String get shellSearchGroupLog => 'Logs';

  @override
  String get shellSearchGroupPlan => 'Todos';

  @override
  String get shellSearchGroupTodo => 'Todo pool';

  @override
  String get shellSearchGroupGoal => 'Goals';

  @override
  String get shellSearchGroupProject => 'Projects';

  @override
  String get shellSearchGroupLearning => 'Learning materials';

  @override
  String get shellSearchGroupHabit => 'Habits';

  @override
  String get shellSearchGroupRecurring => 'Recurring tasks';

  @override
  String get shellSearchGroupContact => 'Contact events';

  @override
  String get shellSearchShowAll => 'Show all';

  @override
  String get shellSearchCollapse => 'Show less';

  @override
  String get shellPanelTodoList => 'To-do list';

  @override
  String get shellPanelAddTodo => 'Add to-do';

  @override
  String get shellPanelHabitOverview => 'Habit overview';

  @override
  String get shellPanelAddHabit => 'Add habit';

  @override
  String get shellPanelRecurringTasks => 'Recurring tasks';

  @override
  String get shellPanelAddRecurringTask => 'Add recurring task';

  @override
  String get shellPanelLoopHint => 'Loop hint';

  @override
  String get shellNavSync => 'Sync';
  @override
  String get syncTitle => 'Sync';
  @override
  String get syncSubtitle => 'Sync data between this device and your phone over LAN';
  @override
  String get syncSectionIdentity => 'This device';
  @override
  String get syncDeviceIdLabel => 'Device ID';
  @override
  String get syncMachineCodeLabel => 'Machine code';
  @override
  String get syncMachineCodeUnset => 'Set a password to generate the machine code';
  @override
  String get syncDisplayNameLabel => 'Device name';
  @override
  String get syncSave => 'Save';
  @override
  String get syncSaved => 'Saved';
  @override
  String get syncSectionPassword => 'Device password';
  @override
  String get syncPasswordLabel => 'Password';
  @override
  String get syncPasswordHint => 'At least 6 characters';
  @override
  String get syncPasswordSet => 'Set password';
  @override
  String get syncPasswordUpdate => 'Change password';
  @override
  String get syncPasswordNote =>
      'The password only derives a key; the plain text is never written to disk or logs';
  @override
  String get syncPasswordEmpty => 'Password cannot be empty';
  @override
  String get syncPasswordDone => 'Password set';
  @override
  String get syncSectionDiscover => 'Discover devices';
  @override
  String get syncScan => 'Scan local network';
  @override
  String get syncScanning => 'Scanning…';
  @override
  String get syncScanEmpty => 'No devices found';
  @override
  String get syncScanTimeout => 'Scan timed out, please retry';
  @override
  String get syncScanFailed => 'Scan failed';
  @override
  String get syncScanPortInUse =>
      'The discovery port is in use, so LAN discovery cannot start';
  @override
  String get syncScanBroadcastBlocked =>
      'The system blocked broadcast sending; check the network and firewall';
  @override
  String get syncScanSendFailed =>
      'The discovery probe could not be sent; check the network connection';
  @override
  String get syncDiscoveryOnly =>
      'This device can only be discovered; sync via WebDAV';
  @override
  String get syncDiscoveryUnavailable => 'LAN discovery is unavailable';
  @override
  String get syncAddressLabel => 'Address';
  @override
  String get syncPairAction => 'Pair';
  @override
  String get syncPairTitle => 'Pair a device';
  @override
  String get syncPairMachineCode => 'Peer machine code';
  @override
  String get syncPairPassword => 'Peer password';
  @override
  String get syncPairConfirm => 'Pair';
  @override
  String get syncCancel => 'Cancel';
  @override
  String get syncPairBadMachineCode =>
      'Machine code format is invalid, expected ABCD-EFGH-IJKL-MNOP';
  @override
  String get syncPairBadPassword => 'Incorrect password';
  @override
  String get syncPairUnreachable => 'Cannot reach the peer device';
  @override
  String get syncPairFailed => 'Pairing failed';
  @override
  String get syncPairSuccess => 'Paired';
  @override
  String get syncSectionPeers => 'Paired devices';
  @override
  String get syncPeersEmpty => 'No paired devices yet';
  @override
  String get syncNeverSynced => 'Never synced';
  @override
  String get syncSyncNow => 'Sync now';
  @override
  String get syncSyncing => 'Syncing…';
  @override
  String get syncSyncOk => 'Sync finished';
  @override
  String get syncAppliedLabel => 'Applied';
  @override
  String get syncConflictsLabel => 'Conflicts';
  @override
  String get syncRemove => 'Remove';
  @override
  String get syncRemoveConfirm => 'You will need to pair again before syncing';
  @override
  String get syncSectionServer => 'Local server';
  @override
  String get syncServerOn => 'Start server';
  @override
  String get syncServerOff => 'Stop server';
  @override
  String get syncServerRunning => 'Server running';
  @override
  String get syncServerStopped => 'Server stopped';
  @override
  String get syncServerPort => 'Port';
  @override
  String get syncServerPortInUse => 'Port is in use, please pick another one';
  @override
  String get syncServerNeedPassword => 'Set a password before starting the server';
  @override
  String get syncSectionConflicts => 'Conflicts';
  @override
  String get syncConflictEmpty => 'No conflicts';
  @override
  String get syncConflictTable => 'Table';
  @override
  String get syncConflictField => 'Field';
  @override
  String get syncConflictLocal => 'Local';
  @override
  String get syncConflictRemote => 'Remote';
  @override
  String get syncLoadFailed => 'Failed to load';

  @override
  String get syncOverviewDevice => 'Device';

  @override
  String get syncOverviewCredential => 'Passphrase';

  @override
  String get syncOverviewServer => 'Server';

  @override
  String get syncOverviewPeers => 'Peers';

  @override
  String get syncOverviewConflicts => 'Conflicts';

  @override
  String get syncOverviewReady => 'Set';

  @override
  String get syncOverviewNotSet => 'Not set';

  @override
  String get syncOverviewLoading => 'Reading sync status…';

  @override
  String get syncQrAction => 'Show pairing QR code';

  @override
  String get syncQrTitle => 'Pair by QR code';

  @override
  String get syncQrHint =>
      'Scan this code with your phone camera to pair without a passphrase '
      'and sync right away.';

  @override
  String get syncQrWarning =>
      'This QR code grants pairing access — do not screenshot or share it.';

  @override
  String get syncQrNoLan =>
      'No LAN address found — check your network connection.';

  @override
  String get syncQrLanLabel => 'QR address';

  @override
  String get syncQrExpires => 'Valid for 10 minutes. Generate a new code after.';

  @override
  String get syncQrNeedServer =>
      'Start the local server and set a passphrase first.';

  @override
  String get syncChannelLan => 'Local network';

  @override
  String get syncChannelWebDav => 'WebDAV';

  @override
  String get syncSectionWebDavServer => 'WebDAV server';

  @override
  String get syncWebDavHelp => 'Help';

  @override
  String get syncWebDavHelpTitle => 'How to fill in WebDAV';

  @override
  String get syncWebDavHelpIntro =>
      'Any WebDAV-capable cloud drive works as the relay: fill the three fields, tap Save, then tap Test connection.';

  @override
  String get syncWebDavHelpEndpoint =>
      'Server URL: the WebDAV address your provider gives you, ending at the remote folder, e.g. https://dav.jianguoyun.com/dav/FluxLog/';

  @override
  String get syncWebDavHelpUser =>
      'Account: the email you sign in with (for Jianguoyun, your registered email).';

  @override
  String get syncWebDavHelpPassword =>
      'Password: the app password your provider generates, not your login password.';

  @override
  String get syncWebDavHelpJianguoyun =>
      'No cloud drive yet? The free Jianguoyun plan is enough (1 GB uploads per month):';

  @override
  String get syncWebDavHelpLink => 'Open Jianguoyun https://www.jianguoyun.com/';

  @override
  String get syncWebDavHelpImageCaption =>
      'Jianguoyun: Account info → Security → Add app password';

  @override
  String get syncWebDavEndpointLabel => 'Root URL';

  @override
  String get syncWebDavUserLabel => 'User name';

  @override
  String get syncWebDavPasswordLabel => 'Password';

  @override
  String get syncWebDavPasswordNote =>
      'The password stays in memory and is never written to the local database; you will need to enter it again after a restart.';

  @override
  String get syncWebDavSave => 'Save settings';

  @override
  String get syncWebDavSaved =>
      'Settings saved — but this device is not paired yet, so syncing is not available.';

  @override
  String get syncWebDavSaveFailed => 'Could not save the settings — try again.';

  @override
  String get syncWebDavBadEndpoint =>
      'The root URL must start with http or https and contain no credentials.';

  @override
  String get syncWebDavTest => 'Test connection';

  @override
  String get syncWebDavTesting => 'Testing the connection…';

  @override
  String get syncWebDavTestOk => 'Connected — the server is readable and writable.';

  @override
  String get syncSectionWebDavDevices => 'WebDAV devices';

  @override
  String get syncWebDavScanServer => 'Scan server';

  @override
  String get syncWebDavManualEntry => 'Enter machine code';

  @override
  String get syncWebDavScanEmpty => 'No other devices on this server yet.';

  @override
  String get syncWebDavPeerCodeLabel => 'Peer machine code';

  @override
  String get syncWebDavNeedMachineCode =>
      'Enter the peer machine code, or scan the server first.';

  @override
  String get syncWebDavUsePeer => 'Use';

  @override
  String get syncWebDavUnauthorized =>
      'The server rejected this user name or password (401).';

  @override
  String get syncWebDavForbidden => 'This account may not open that folder (403).';

  @override
  String get syncWebDavNotFound =>
      'That folder does not exist on the server (404).';

  @override
  String get syncWebDavInsufficientStorage =>
      'The server is out of storage space (507).';

  @override
  String get syncWebDavTimeout => 'The connection timed out — check your network.';

  @override
  String get syncWebDavUnreachable =>
      'Cannot reach the server — check the address and network.';

  @override
  String get syncWebDavProtocol =>
      'The server returned something that is not valid WebDAV.';

  @override
  String get syncWebDavPairPasswordLabel => 'Pairing password';

  @override
  String get syncWebDavPairPasswordNote =>
      'The pairing password is only used for this handshake and is never written to the local database.';

  @override
  String get syncWebDavPair => 'Pair with this device';

  @override
  String get syncWebDavPairing => 'Pairing…';

  @override
  String get syncWebDavPaired => 'Paired — you can sync now.';

  @override
  String get syncWebDavPairPasswordMissing =>
      'Enter the pairing password set on that device.';
}
