// =============================================================================
// 项目页（Task 56 / B22 改版 / B23 排版与联动）
// =============================================================================
// 页面纪律：**内容体** —— 不自建 `Scaffold` / `AppBar`（那两样由 `LedgerShell`
// 承担），根是 `mainAxisSize: min` 的 `Column`。
//
// B22 版口径（控制器裁决，见 `docs/b22-projects-plan.md`）：
//   · 甘特图置顶：进页面第一眼看到的是全部项目的排期形状，再看下面的逐条卡片。
//   · 任务有**起止两个日期**（日历盘选区间，不再手打 `YYYY-MM-DD`）。开始日可空
//     = 单日任务；两端都给就必须「开始不晚于结束」（数据层同样校验）。
//   · 项目自己的起止日期**由任务派生**（`ProjectRow.effectiveStartDate` /
//     `effectiveEndDate`），新建表单里没有日期字段 —— 不再让用户手填一个会和
//     任务打架的区间。
//   · 领域面板与增量区块**下线**：它们不参与「排期 ⇒ 待办 ⇒ 主页计划」这条链，
//     留在同一屏只会把甘特图挤到折叠线以下。数据层与 l10n 键原样保留（历史数据
//     与其它入口还在用），只是本页不再渲染。
//
// B23 版口径（见 `docs/b23-projects-timeline-plan.md` §2 / §7）：
//   · D1 骨架定序：标题 → 副标题 → 甘特图 → 错误横幅 → 加载/空态/项目卡 →
//     新建项目表单（页面最底）；卡与卡之间用 1px 分隔线，不再是一条条描边框
//     的浮岛。
//   · D2 任务行改**一行**：勾选框 + 标题(+逾期/已完成徽标) + 固定宽等宽字体的
//     区间列 + 改期入口；区间列右对齐、`tabularFigures`，扫读时不左右跳。
//   · D3.1 「排进今天」下线：排期改由「甘特图 / 任务行」驱动，卡片头部只留
//     「已排 {date}」的事实陈述。
//   · D3.2 任务完成勾选框：写 `achieved_at`，写完失效待办池并重读。
//   · D4 新建任务表单收成一行：标题框 + 日期按钮等高并列，去掉提交按钮，
//     标题与区间都齐了就自动提交。
//   · D5 甘特图联动：点选任务块 ⇄ 高亮任务行；拖块左右把手改起止日期。
//
// 诉求 2（排期 ⇒ 待办 ⇒ 主页计划）：排期写库在 `ProjectStore` 里完成（写了
// `target_date` 就同步落一条 `todo`），待办池页负责「加入主页计划」。
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/project_store.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../providers_p1.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../widgets/gantt_chart.dart';
import '../theme/spacing_tokens.dart';

/// 把异常变成一句给用户看的话（可本地化）。
///
/// 数据层只带**错误码**（[ProjectValidationError]）不带文案 ⇒ 这里按码查
/// l10n 表，英文态下不会露中文。类型化异常（[MissingEntityException]）同样
/// 在这里查表拼句；`{id}` 在这里插值。
///
/// 放在文件顶层（而不是私有 state 里）是为了让测试能直接调它断言「英文态零
/// CJK / 中文态逐字不变」，不必驱动整个页面。
String projectErrorMessage(AppLocalizations t, Object error) {
  if (error is MissingEntityException) {
    final String template =
        error.kind == MissingEntityException.milestoneKind
            ? t.projectsMilestoneMissing
            : t.projectsProjectMissing;
    return template.replaceAll('{id}', error.id);
  }
  if (error is ProjectValidationError) {
    switch (error.code) {
      case ProjectValidationError.nameRequired:
        return t.projectsNameRequired;
      case ProjectValidationError.taskTitleRequired:
        return t.projectsTaskTitleRequired;
      case ProjectValidationError.sourceTypeInvalid:
        return t.projectsSourceTypeInvalid;
      case ProjectValidationError.dateFormatInvalid:
        return t.projectsInvalidDateFormat;
      case ProjectValidationError.dateRangeInvalid:
        return t.projectsDateRangeInvalid;
    }
  }
  if (error is ArgumentError) {
    return '${error.message}';
  }
  if (error is FormatException) {
    return error.message;
  }
  return '$error';
}

/// 项目页：甘特图置顶 + 多项目 / 每项目多任务 / 任务起止双日期。
class ProjectsPage extends ConsumerStatefulWidget {
  /// 创建项目页。
  ///
  /// [onOpenDayLog] 是历史遗留的「查看当天日志」出口：增量区块下线后本页不再
  /// 触发它，但壳层（`shell/ledger_shell.dart`，不在本波次写集）仍在传这个
  /// 参数，所以保留字段不删（删了会连带改壳层）。
  ///
  /// [pickRange] 是日期范围选择器的注入口：默认走 `showDateRangePicker`；
  /// widget test 注入一个假实现，就不必去驱动真实日历盘（它依赖
  /// `MaterialLocalizations`，在测试里既慢又脆）。
  const ProjectsPage({super.key, this.onOpenDayLog, this.pickRange});

  /// 历史遗留：请壳层跳到「那一天的日志」。B22 起本页不再调用。
  final VoidCallback? onOpenDayLog;

  /// 日期范围选择器注入点；`null` = 用 Flutter 原生 `showDateRangePicker`。
  final Future<DateTimeRange?> Function(DateTimeRange? initial)? pickRange;

  @override
  ConsumerState<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends ConsumerState<ProjectsPage> {
  late final ProjectStore _store;

  /// 已读到的项目（含各自的任务）。
  List<ProjectRow> _projects = const <ProjectRow>[];

  /// 首屏还没读完。
  bool _loading = true;

  /// 页级错误横幅文案；`null` = 无错误。
  String? _error;

  /// 项目 id → 该项目已排出的计划行。
  Map<String, List<ScheduledItem>> _scheduled =
      const <String, List<ScheduledItem>>{};

  /// 当前选中的任务 id（**页面单一持有**：甘特点选 ⇄ 任务行高亮靠它闭环）。
  ///
  /// 只存 id 不存 `MilestoneRow`：重读库后行对象会换新，按 id 反查才不会指向
  /// 已经过期的快照。
  String? _selectedMilestoneId;

  @override
  void initState() {
    super.initState();
    _store = ProjectStore(ref.read(repositoriesProvider));
    unawaited(_reload());
  }

  /// 重新读库（写入后必须能刷新）。
  Future<void> _reload() async {
    try {
      final List<ProjectRow> rows = await _store.listProjects();
      // 项目数在真实使用里是个位数，逐项目补查排期足够；换成一次性批量查询会
      // 把 `listByProject` 的分支逻辑复制一份，得不偿失。
      final Map<String, List<ScheduledItem>> scheduled =
          <String, List<ScheduledItem>>{};
      for (final ProjectRow project in rows) {
        scheduled[project.id] = await _store.listByProject(project.id);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _projects = rows;
        _scheduled = scheduled;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  /// 按 id 反查任务（甘特图只回传 id）。
  MilestoneRow? _milestoneById(String id) {
    for (final ProjectRow project in _projects) {
      for (final MilestoneRow milestone in project.milestones) {
        if (milestone.id == id) {
          return milestone;
        }
      }
    }
    return null;
  }

  /// 点选一个任务：再点同一条 = 取消选中。
  void _selectMilestone(String id) {
    setState(() {
      _selectedMilestoneId = _selectedMilestoneId == id ? null : id;
    });
  }

  /// 新建项目（只有名称：起止日期由任务派生，不再手填）。
  Future<String?> _createProject(String name) async {
    // 先把 l10n 句柄抓住再 await：catch 块跑到时页面可能已卸载，那时
    // `AppLocalizations.of(context)` 会抛 FlutterError（见 `l10n_scope.dart`）。
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.createProject(name: name);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 新建任务（起止两端 ⇒ 同步落一条待办）。
  Future<String?> _addTask(
    ProjectRow project,
    String title,
    DateTimeRange range,
  ) async {
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.createMilestone(
        projectId: project.id,
        title: title,
        startDate: GanttChart.formatDay(range.start),
        targetDate: GanttChart.formatDay(range.end),
      );
      // 排了期就在待办池里落了一条 `todo`（诉求 2 的接线点）。池子是
      // `FutureProvider` ⇒ 写完必须显式失效，否则同会话内「待办池页 / 首页右轨」
      // 一直显示空池，链路的下一环（加入主页计划）根本不会出现在界面上。
      ref.invalidate(todoPoolProvider);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 改一条任务的整体区间（幂等：待办池里不会多出第二条待办）。
  ///
  /// **单一路径**：日历盘（`_MilestoneLine`）与甘特拖把手（D5）都汇到这里，
  /// 只有一处写库、一处失效池子，不会出现两条规则打架。
  ///
  /// [startDate] 为 `null` = 单日任务；[endDate] 为 `null` = 没有结束日，
  /// 没有区间可写，直接返回。
  Future<String?> _setTaskRange(
    MilestoneRow milestone,
    String? startDate,
    String? endDate,
  ) async {
    final String? end = endDate;
    if (end == null) {
      return null;
    }
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.setMilestoneRange(
        milestoneId: milestone.id,
        startDate: startDate,
        targetDate: end,
      );
      // 改区间会改那条待办的 `due_date`（也可能新建一条）⇒ 池子同样要失效，
      // 否则池里那一行显示的仍是旧日期。
      ref.invalidate(todoPoolProvider);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 勾 / 取消勾一条任务的「已完成」。
  Future<String?> _setTaskAchieved(
    MilestoneRow milestone,
    bool achieved,
  ) async {
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.setMilestoneAchieved(
        milestoneId: milestone.id,
        achieved: achieved,
      );
      // 完成态会进待办池的展示口径 ⇒ 池子失效，池里那一行立刻跟着变。
      ref.invalidate(todoPoolProvider);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 就地改项目名（B26 D3）。
  ///
  /// 空名 / 纯空白不在这里判：直接送 `ProjectStore.renameProject`，让数据层的
  /// `ProjectValidationError.nameRequired` 走同一条 `projectErrorMessage` 通道
  /// ⇒ 「不落库 + 提示可见 + 旧标题仍在」只有一个实现，不在这页再写一遍规则。
  Future<String?> _renameProject(ProjectRow project, String name) async {
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.renameProject(projectId: project.id, name: name);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 就地改任务标题（B26 D3）。
  ///
  /// 标题进待办池的展示口径（池里那一行就是任务标题）⇒ 改名后必须失效池子，
  /// 否则同会话内池里还挂着旧标题。
  Future<String?> _renameMilestone(
    MilestoneRow milestone,
    String title,
  ) async {
    final AppLocalizations t = AppLocalizations.of(context);
    try {
      await _store.renameMilestone(milestoneId: milestone.id, title: title);
      ref.invalidate(todoPoolProvider);
      await _reload();
      return null;
    } catch (error) {
      return projectErrorMessage(t, error);
    }
  }

  /// 甘特图拖完把手回调：先选中（让用户看见改的是哪一条），再落库。
  Future<void> _onGanttRangeChanged(
    String id,
    String? startDate,
    String? endDate,
  ) async {
    final MilestoneRow? milestone = _milestoneById(id);
    if (milestone == null) {
      return;
    }
    setState(() => _selectedMilestoneId = id);
    final String? message = await _setTaskRange(milestone, startDate, endDate);
    if (!mounted) {
      return;
    }
    if (message != null) {
      setState(() => _error = message);
    }
  }

  /// 打开日期范围选择器（默认原生日历盘；测试可注入假实现）。
  ///
  /// 日历盘的月份名 / 星期名走 Flutter 自带的 `DefaultMaterialLocalizations`
  /// （英文）—— 本项目**不引入** `flutter_localizations`（不新增依赖是硬约束），
  /// 因此这一处是已知且已接受的限制，工具条上的「选择」仍由本页给中文。
  Future<DateTimeRange?> _pickRange(DateTimeRange? initial) {
    final Future<DateTimeRange?> Function(DateTimeRange?)? injected =
        widget.pickRange;
    if (injected != null) {
      return injected(initial);
    }
    final DateTime anchor =
        GanttChart.parseDay(ref.read(todayProvider)) ?? DateTime.now();
    return showDateRangePicker(
      context: context,
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: initial ??
          DateTimeRange(
            start: anchor,
            end: anchor.add(const Duration(days: 6)),
          ),
    );
  }

  /// 项目 → 甘特图行（区间用派生值：项目起止由任务算出来）。
  List<GanttProject> get _ganttProjects => _projects
      .map(
        (ProjectRow project) => GanttProject(
          id: project.id,
          name: project.name,
          startDate: project.effectiveStartDate,
          endDate: project.effectiveEndDate,
          milestones: project.milestones
              .map(
                (MilestoneRow milestone) => GanttMilestone(
                  id: milestone.id,
                  title: milestone.title,
                  targetDate: milestone.targetDate,
                  startDate: milestone.startDate,
                ),
              )
              .toList(growable: false),
        ),
      )
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = AppLocalizations.of(context);
    final ThemeTokens tokens = context.tokens;
    final String todayIso = ref.watch(todayProvider);
    final String? error = _error;

    // D1 骨架定序：先给整体形状（甘特图），再给逐条卡片，新建入口收到最底。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          t.projectsTitle,
          style: TextStyle(
            fontSize: AppFonts.fs16,
            fontWeight: FontWeight.w500,
            color: tokens.ink,
          ),
        ),
        const SizedBox(height: SpacingTokens.xs),
        Text(
          t.projectsSubtitle,
          style: TextStyle(fontSize: AppFonts.fs12, color: tokens.meta),
        ),
        const SizedBox(height: AppTokens.gapCard),
        // 甘特图置顶：先给整体形状，再给逐条卡片。
        GanttChart(
          projects: _ganttProjects,
          headerLabel: t.projectsTitle,
          emptyLabel: t.projectsEmptyChart,
          unscheduledLabelBuilder: (int count) =>
              t.projectsUnscheduled.replaceAll('{n}', '$count'),
          selectedMilestoneId: _selectedMilestoneId,
          onMilestoneTap: _selectMilestone,
          onMilestoneRangeChanged: (String id, String? start, String? end) {
            unawaited(_onGanttRangeChanged(id, start, end));
          },
          resizeStartHint: t.projectsGanttResizeStartHint,
          resizeEndHint: t.projectsGanttResizeEndHint,
        ),
        const SizedBox(height: AppTokens.gapCard),
        if (error != null) ...<Widget>[
          _ErrorBanner(message: error),
          const SizedBox(height: AppTokens.gapCard),
        ],
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SpacingTokens.xl),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_projects.isEmpty)
          _EmptyHint(text: t.projectsEmpty)
        else
          for (int i = 0; i < _projects.length; i++) ...<Widget>[
            // 卡与卡之间用一条发丝线（不用第二层边框：描边框套卡会显成浮岛）。
            if (i > 0) ...<Widget>[
              const SizedBox(height: AppTokens.gapCard),
              Divider(color: tokens.hairSoft, height: 1),
              const SizedBox(height: AppTokens.gapCard),
            ],
            _ProjectCard(
              localizations: t,
              project: _projects[i],
              todayIso: todayIso,
              scheduled:
                  _scheduled[_projects[i].id] ?? const <ScheduledItem>[],
              pickRange: _pickRange,
              onAddTask: (String title, DateTimeRange range) =>
                  _addTask(_projects[i], title, range),
              onSetRange: _setTaskRange,
              onSetAchieved: _setTaskAchieved,
              onRenameProject: (String name) =>
                  _renameProject(_projects[i], name),
              onRenameMilestone: _renameMilestone,
              selectedMilestoneId: _selectedMilestoneId,
              onSelectMilestone: _selectMilestone,
            ),
          ],
        const SizedBox(height: AppTokens.gapCard),
        _NewProjectForm(
          newProjectAction: t.projectsNewProjectAction,
          nameHint: t.projectsNameHint,
          onSubmit: _createProject,
        ),
      ],
    );
  }
}

/// 新建项目表单：只有名称一个字段。
class _NewProjectForm extends StatefulWidget {
  const _NewProjectForm({
    required this.newProjectAction,
    required this.nameHint,
    required this.onSubmit,
  });

  final String newProjectAction;
  final String nameHint;
  final Future<String?> Function(String name) onSubmit;

  @override
  State<_NewProjectForm> createState() => _NewProjectFormState();
}

class _NewProjectFormState extends State<_NewProjectForm> {
  final TextEditingController _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final String? message = await widget.onSubmit(_name.text);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = message;
      if (message == null) {
        _name.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final String? error = _error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _name,
                style: TextStyle(fontSize: AppFonts.fs13, color: tokens.ink),
                decoration: _fieldDecoration(widget.nameHint),
                onSubmitted: (_) {
                  unawaited(_submit());
                },
              ),
            ),
            const SizedBox(width: 8),
            _GhostButton(
              label: widget.newProjectAction,
              onPressed: _busy
                  ? null
                  : () {
                      unawaited(_submit());
                    },
            ),
          ],
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.fine),
          _ErrorBanner(message: error),
        ],
      ],
    );
  }
}

/// 就地改名的标题位（B26 D3）：平时是 [Text]，单击就地变成同位置的 [TextField]。
///
/// 为什么收成一个控件：项目标题与任务行标题的四条纪律（单击进编辑 + 全选聚焦、
/// 回车或失焦提交、Esc 回退零写库、失败回退旧值）必须逐字一致，复制两份必然
/// 漂移。控件只管**输入态**；落库、错误文案、待办池失效仍由父级一条路径包办
/// （`_ProjectCard` → 页面 state → `ProjectStore`），这里不碰数据库。
class _InlineTitle extends StatefulWidget {
  const _InlineTitle({
    required this.id,
    required this.text,
    required this.keyPrefix,
    required this.style,
    required this.onSubmit,
  });

  /// 实体 id：只用来拼稳定 key（测试按 id 定位，不按第几个）。
  final String id;

  /// 当前值（父级持有；落库成功后父级重读会换成新值）。
  final String text;

  /// key 前缀：`project-title` / `project-milestone-title`。
  final String keyPrefix;

  final TextStyle style;

  /// 提交一次改名：`null` = 成功；非空 = 给用户看的错误文案（父级同时把它挂到
  /// 卡片错误横幅上，这里只用来确认这次输入已经处理完）。
  final Future<String?> Function(String value) onSubmit;

  @override
  State<_InlineTitle> createState() => _InlineTitleState();
}

class _InlineTitleState extends State<_InlineTitle> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  bool _editing = false;

  /// 一次提交正在飞：挡住「回车提交 → 退出编辑态 → 失焦再触发一次」的二连击
  /// （那会写两条 oplog，判据 7 的「恰好 1 条」就会红）。
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.text);
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _InlineTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父级重读出**新值**时回灌；编辑中 / 提交中不回灌，否则正在打的字会被冲掉。
    if (!_editing && !_closing && _controller.text != widget.text) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) {
      unawaited(_commit());
    }
  }

  void _beginEdit() {
    if (_editing) {
      return;
    }
    setState(() {
      _editing = true;
      _controller.text = widget.text;
    });
    // 全选 + 聚焦放到下一帧：本帧 `TextField` 还没进树，`requestFocus` 会被丢掉。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing) {
        return;
      }
      _focus.requestFocus();
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  /// Esc：放弃这次输入，零写库（C15）。
  void _cancel() {
    if (!_editing) {
      return;
    }
    _stopEditing();
  }

  /// 提交：值没变就早退（C14 零写库），变了才落库。
  Future<void> _commit() async {
    if (!_editing || _closing) {
      return;
    }
    _closing = true;
    final String value = _controller.text;
    if (value.trim() == widget.text.trim()) {
      _stopEditing();
      return;
    }
    // 先置 `_closing` 再 await：`TextField` 拿 `done` 后自己会 unfocus，那会再
    // 触发一次 `_onFocusChanged`，没有这道闸就是两次落库、两条 oplog。
    await widget.onSubmit(value);
    if (!mounted) {
      return;
    }
    // 无论成功失败都退回文本态：失败时 `widget.text` 还是旧值（父级没重读），
    // 于是「旧标题仍在」自然成立（C17）。
    _stopEditing();
  }

  void _stopEditing() {
    _closing = false;
    if (!mounted) {
      return;
    }
    setState(() => _editing = false);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _beginEdit,
        child: Text(
          widget.text,
          key: ValueKey<String>('${widget.keyPrefix}-text-${widget.id}'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: widget.style,
        ),
      );
    }
    return Focus(
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        key: ValueKey<String>('${widget.keyPrefix}-field-${widget.id}'),
        controller: _controller,
        focusNode: _focus,
        style: widget.style,
        maxLines: 1,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        onSubmitted: (_) {
          unawaited(_commit());
        },
      ),
    );
  }
}

/// 一个项目的卡片：派生区间 + 「已排」事实 + 任务列表 + 内联加任务。
class _ProjectCard extends StatefulWidget {
  const _ProjectCard({
    required this.localizations,
    required this.project,
    required this.todayIso,
    required this.scheduled,
    required this.pickRange,
    required this.onAddTask,
    required this.onSetRange,
    required this.onSetAchieved,
    required this.onRenameProject,
    required this.onRenameMilestone,
    required this.selectedMilestoneId,
    required this.onSelectMilestone,
  });

  final AppLocalizations localizations;
  final ProjectRow project;
  final String todayIso;
  final List<ScheduledItem> scheduled;
  final Future<DateTimeRange?> Function(DateTimeRange? initial) pickRange;
  final Future<String?> Function(String title, DateTimeRange range) onAddTask;

  /// 改任务区间：两端都用 `YYYY-MM-DD`（`null` = 该端为空）。
  final Future<String?> Function(
    MilestoneRow milestone,
    String? startDate,
    String? endDate,
  ) onSetRange;

  /// 勾 / 取消勾「已完成」。
  final Future<String?> Function(MilestoneRow milestone, bool achieved)
      onSetAchieved;

  /// 就地改项目名：返回 `null` = 成功，否则是给用户看的错误文案。
  final Future<String?> Function(String name) onRenameProject;

  /// 就地改任务标题（同一口径）。
  final Future<String?> Function(MilestoneRow milestone, String title)
      onRenameMilestone;

  /// 页面持有的选中任务 id（甘特图点选后本卡片对应行高亮）。
  final String? selectedMilestoneId;

  /// 点本卡某一任务行 ⇒ 通知页面选中它。
  final void Function(String id) onSelectMilestone;

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  bool _adding = false;
  String? _error;

  /// 项目区间文案：两端都没有 ⇒ 「未设定起止日期」。
  String get _rangeText {
    final AppLocalizations t = widget.localizations;
    final String? start = widget.project.effectiveStartDate;
    final String? end = widget.project.effectiveEndDate;
    if (start == null && end == null) {
      return t.projectsNoDateRange;
    }
    return '${start ?? end} → ${end ?? start}';
  }

  Future<String?> _add(String title, DateTimeRange range) async {
    final String? message = await widget.onAddTask(title, range);
    if (mounted) {
      setState(() => _error = message);
    }
    return message;
  }

  Future<void> _setRange(
    MilestoneRow milestone,
    String? startDate,
    String? endDate,
  ) async {
    final String? message =
        await widget.onSetRange(milestone, startDate, endDate);
    if (!mounted) {
      return;
    }
    setState(() => _error = message);
  }

  Future<void> _setAchieved(MilestoneRow milestone, bool achieved) async {
    final String? message = await widget.onSetAchieved(milestone, achieved);
    if (!mounted) {
      return;
    }
    setState(() => _error = message);
  }

  /// 就地改项目名：错误文案挂到本卡的横幅上，并把同一个值回给标题控件
  /// （它只需知道「有没有失败」，回退逻辑在控件内）。
  Future<String?> _renameProject(String name) async {
    final String? message = await widget.onRenameProject(name);
    if (mounted) {
      setState(() => _error = message);
    }
    return message;
  }

  Future<String?> _renameMilestone(MilestoneRow milestone, String title) async {
    final String? message = await widget.onRenameMilestone(milestone, title);
    if (mounted) {
      setState(() => _error = message);
    }
    return message;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = widget.localizations;
    final ThemeTokens tokens = context.tokens;
    final ProjectRow project = widget.project;
    final String? error = _error;
    // 「已排 {date}」按日期去重（同一天排过项目本身与多枚任务时只写一次）。
    final Set<String> scheduledDates = <String>{
      for (final ScheduledItem item in widget.scheduled) item.date,
    };

    // D6：卡与卡之间靠 1px 发丝线 + 间距区分，卡身**不再描边**；改用
    // `tokens.card` 底色（浅色档比页面 `paper` 略亮、深色档比 `paper` 略浅）
    // 保证卡片与页面背景可辨，但不靠边框。
    return Container(
      padding: const EdgeInsets.all(SpacingTokens.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        color: tokens.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // D3.1：卡片头部只留项目名（「排进今天」已下线，排期改由甘特图 /
          // 任务行驱动）；「已排 {date}」仍作为事实陈述保留在下面。
          Row(
            children: <Widget>[
              Expanded(
                child: _InlineTitle(
                  id: project.id,
                  text: project.name,
                  keyPrefix: 'project-title',
                  style: TextStyle(
                    fontSize: AppFonts.fs14,
                    fontWeight: FontWeight.w500,
                    color: tokens.ink,
                  ),
                  onSubmit: _renameProject,
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.micro),
          Text(
            _rangeText,
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              fontSize: AppFonts.fs11_5,
              color: tokens.meta,
            ),
          ),
          if (scheduledDates.isNotEmpty) ...<Widget>[
            const SizedBox(height: SpacingTokens.xs),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.micro,
              children: <Widget>[
                for (final String date in scheduledDates)
                  Text(
                    t.projectsScheduledOn.replaceAll('{date}', date),
                    style: TextStyle(fontSize: AppFonts.fs11, color: tokens.faint),
                  ),
              ],
            ),
          ],
          const SizedBox(height: SpacingTokens.sm),
          if (project.milestones.isEmpty)
            Text(
              t.projectsNoTask,
              style: TextStyle(fontSize: AppFonts.fs12, color: tokens.faint),
            )
          else
            for (final MilestoneRow milestone in project.milestones)
              _MilestoneLine(
                key: ValueKey<String>('project-milestone-${milestone.id}'),
                localizations: t,
                milestone: milestone,
                todayIso: widget.todayIso,
                pickRange: widget.pickRange,
                selected: widget.selectedMilestoneId == milestone.id,
                onSelect: () => widget.onSelectMilestone(milestone.id),
                onSetRange: _setRange,
                onSetAchieved: _setAchieved,
                onRename: _renameMilestone,
              ),
          const SizedBox(height: SpacingTokens.xs),
          Row(
            children: <Widget>[
              // 契约 D3：入口就是「＋」（符号不是文案，不进 l10n 表）；悬停与读屏
              // 仍报「添加任务」，否则光看一个加号不知道要加什么。
              Tooltip(
                message: t.projectsAddTaskAction,
                child: _GhostButton(
                  label: '＋',
                  key: ValueKey<String>('project-add-task-${project.id}'),
                  onPressed: () => setState(() => _adding = !_adding),
                ),
              ),
            ],
          ),
          if (_adding) ...<Widget>[
            const SizedBox(height: SpacingTokens.fine),
            _TaskForm(
              key: ValueKey<String>('project-task-form-${project.id}'),
              localizations: t,
              pickRange: () => widget.pickRange(null),
              onSubmit: _add,
              onDone: () => setState(() => _adding = false),
            ),
          ],
          if (error != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.fine),
            _ErrorBanner(message: error),
          ],
        ],
      ),
    );
  }
}

/// 一条任务（B23 D2 起是**一行**）：选中标记 + 完成勾选 + 标题(+逾期/已完成)
/// + 固定宽区间列 + 改期入口。
class _MilestoneLine extends StatelessWidget {
  const _MilestoneLine({
    required this.localizations,
    required this.milestone,
    required this.todayIso,
    required this.pickRange,
    required this.selected,
    required this.onSelect,
    required this.onSetRange,
    required this.onSetAchieved,
    required this.onRename,
    super.key,
  });

  final AppLocalizations localizations;
  final MilestoneRow milestone;
  final String todayIso;
  final Future<DateTimeRange?> Function(DateTimeRange? initial) pickRange;

  /// 是否被选中（页面单一持有）。
  final bool selected;

  /// 点整行 ⇒ 选中它（与甘特图双向联动）。
  final VoidCallback onSelect;

  final Future<void> Function(
    MilestoneRow milestone,
    String? startDate,
    String? endDate,
  ) onSetRange;

  final Future<void> Function(MilestoneRow milestone, bool achieved)
      onSetAchieved;

  /// 就地改本行标题（B26 D3）：返回 `null` = 成功。
  final Future<String?> Function(MilestoneRow milestone, String title) onRename;

  /// 把 `milestone` 的既有区间翻成 picker 的初始值。
  DateTimeRange? get _initialRange {
    final DateTime? end = GanttChart.parseDay(milestone.targetDate);
    final DateTime? start =
        GanttChart.parseDay(milestone.startDate) ?? end;
    final DateTime? last = end ?? start;
    if (start == null || last == null) {
      return null;
    }
    return DateTimeRange(start: start, end: last);
  }

  Future<void> _reschedule() async {
    final DateTimeRange? picked = await pickRange(_initialRange);
    if (picked == null) {
      return;
    }
    await onSetRange(
      milestone,
      GanttChart.formatDay(picked.start),
      GanttChart.formatDay(picked.end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    final String? start = milestone.startDate;
    final String? end = milestone.targetDate;
    final String rangeText = start == null
        ? (end ?? '')
        : '$start → ${end ?? start}';
    final bool done = milestone.achievedAt != null;
    final bool overdue = !done && end != null && end.compareTo(todayIso) < 0;
    // 区间列固定宽（随文字缩放的 168 逻辑像素）：等宽字体 + `tabularFigures`
    // ⇒ 多行之间数字位对齐，扫读不左右跳。
    final double rangeWidth = MediaQuery.textScalerOf(context).scale(168);
    // 动作列定宽（D5）：宽度按当前语言的「改期」标签实测 ⇒ 同一渲染轮内
    // 所有任务行等宽；没有「改期」按钮的行塞**无文本**空盒占位 ⇒ 任意两行
    // 的区间文本右边缘 x 一致，且不会让 `find.text(改期)` 计数翻倍。
    final double actionWidth = _actionColumnWidth(
      context,
      localizations.projectsRescheduleAction,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSelect,
      child: Container(
        color: selected ? tokens.accentWash : null,
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.microTight),
        child: Row(
          children: <Widget>[
            // 选中竖条常驻占位（3px）：选中才上色，避免行内容左右抖动。
            SizedBox(
              width: 3,
              height: 16,
              child: selected
                  ? DecoratedBox(
                      key: ValueKey<String>(
                        'project-milestone-selected-${milestone.id}',
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 5),
            Tooltip(
              message: done
                  ? localizations.projectsTaskUndoneAction
                  : localizations.projectsTaskDoneAction,
              child: Checkbox(
                key: ValueKey<String>(
                  'project-milestone-done-${milestone.id}',
                ),
                value: done,
                activeColor: tokens.accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                onChanged: (bool? value) {
                  if (value == null) {
                    return;
                  }
                  unawaited(onSetAchieved(milestone, value));
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: _InlineTitle(
                      id: milestone.id,
                      text: milestone.title,
                      keyPrefix: 'project-milestone-title',
                      style: TextStyle(fontSize: AppFonts.fs12_5, color: tokens.ink),
                      onSubmit: (String value) => onRename(milestone, value),
                    ),
                  ),
                  if (overdue) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      localizations.projectsMilestoneOverdue,
                      style: TextStyle(
                        fontSize: AppFonts.fs11,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (done) ...<Widget>[
                    const SizedBox(width: 6),
                    Text(
                      localizations.projectsTaskAchievedBadge,
                      style: TextStyle(fontSize: AppFonts.fs11, color: tokens.accentInk),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: rangeWidth,
              child: Text(
                rangeText,
                key: ValueKey<String>(
                  'project-milestone-range-${milestone.id}',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontFamilyFallback: AppFonts.monoFallback,
                  fontSize: AppFonts.fs11_5,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                  color: tokens.meta,
                ),
              ),
            ),
            // 动作列定宽：有「改期」就放按钮，没有就留等宽空位（占位无文本）。
            SizedBox(
              width: actionWidth,
              child: Align(
                alignment: Alignment.centerRight,
                child: end == null
                    ? const SizedBox.shrink()
                    : _GhostButton(
                        label: localizations.projectsRescheduleAction,
                        onPressed: () {
                          unawaited(_reschedule());
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 任务行动作列宽度（D5）：按「改期」标签实测 + 按钮左右内距 + 余量。
///
/// 写死像素会在中文态留空洞、在英文态截断 `Reschedule`；实测值只依赖标签
/// 本身，同一渲染轮内所有任务行拿到同一个宽度 ⇒ 定宽 + 等宽占位成立。
double _actionColumnWidth(BuildContext context, String label) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: label, style: const TextStyle(fontSize: AppFonts.fs12)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  // `_GhostButton` 左右各 8 内距 + 6 余量（按钮默认 letterSpacing 也吃在这里）。
  final double width = painter.width + 22;
  painter.dispose();
  return width;
}

/// 内联新建任务表单（B23 D4）：**一行** = 标题框 + 日期按钮（等高），
/// 两端都齐了自动提交，不再有单独的提交按钮。
class _TaskForm extends StatefulWidget {
  const _TaskForm({
    required this.localizations,
    required this.pickRange,
    required this.onSubmit,
    required this.onDone,
    super.key,
  });

  final AppLocalizations localizations;
  final Future<DateTimeRange?> Function()? pickRange;
  final Future<String?> Function(String title, DateTimeRange range) onSubmit;

  /// 提交成功后请外层收起表单（由 `_ProjectCardState._adding` 驱动）。
  final VoidCallback onDone;

  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  /// 标题「停止输入」多久后自动提交（D2）。
  static const Duration _autoSubmitDelay = Duration(milliseconds: 700);

  /// 标题文字所在行盒相对默认内距需要**下移**的量（逻辑像素，B25 · F1 / D11）。
  ///
  /// 依据（实测，`AppTheme.light(DensityProfile.comfortable)`，`fieldHeight` = 37）：
  /// 本行装饰走 `OutlineInputBorder` + `isDense`，而 `TextAlignVertical.center` 在该
  /// 分支下**完全忽略 `contentPadding`**（`input_decorator.dart:1163-1186`）：13 高的
  /// 文字行盒被顶到「内容区顶部 + 10」，行盒中心比 37 高的行中心高 2.0px，右侧日期
  /// 按钮的 16 高行盒却正好居中 ⇒ 两处**墨迹**中心差 1.50px，肉眼即「标题偏上」。
  ///
  /// 同帧四组对照（`center`/`bottom` × `10/10`/`12/8`）证实：`center` 下换内距结果
  /// **逐位相同**（内距被忽略，这也就是「只改 `contentPadding` 无效」的原因），只有
  /// 配 `textAlignVertical: TextAlignVertical.bottom` 后内距才真的改变行盒位置 ——
  /// 行盒顶部跟着 `contentPadding.top` 线性移动（`input_decorator.dart:1184-1186`）。
  ///
  /// 因此两条必须成对：`bottom` + 上下内距 `10 + k` / `10 - k`（和仍 20 ⇒ 内容区仍 33、
  /// 行高仍 37）⇒ 行盒整体下移 k。取 k = 2（内距 12/8）时行盒落在 255.5..268.5
  /// （行 243..280），中心距行中心 0.5px；实测两态墨迹中心差 **0.50px**（占位文案态）/
  /// **0.03px**（等宽日期态），都在容差 1px 的一半以内
  /// （锁在 `test/b25_projects_task_row_vertical_test.dart`）。
  ///
  /// 注：`devicePixelRatio = 1` 下文字栅格落在整像素上，k = 2 / 2.5 / 3 的墨迹读数
  /// 在噪声内不可分，故 k 按「行盒中心最贴行中心 + 两态墨迹差最小」取 2，不拟合像素。
  static const double _kTitleTextDrop = 2;

  final TextEditingController _title = TextEditingController();
  DateTimeRange? _range;
  String? _error;
  bool _busy = false;

  /// 「停止输入」计时器（D2）：每次 `onChanged` 重置，到点才尝试提交。
  Timer? _autoSubmitTimer;

  /// 已经触发过一次自动提交（防重：一次填写只提交一次，失败才允许重试）。
  bool _submitted = false;

  @override
  void dispose() {
    // 必须显式释放：计时器到点会走 `_submit()` → `setState`，dispose 后再触发
    // 就是「在已卸载的 State 上 setState」。
    _autoSubmitTimer?.cancel();
    _autoSubmitTimer = null;
    _title.dispose();
    super.dispose();
  }

  /// 撤销「停止输入」计时器（幂等）。
  void _cancelAutoSubmit() {
    _autoSubmitTimer?.cancel();
    _autoSubmitTimer = null;
  }

  /// 标题每次变化都重排计时器（D2）：停顿满 [_autoSubmitDelay] 才真正尝试提交。
  ///
  /// `onChanged` **只**排程 / 撤销，不直接提交——逐字输入期间计时器被反复重置，
  /// 不会出现「首个字符就提交、余下字符被 `onDone()` 收起丢掉」的情况。
  void _scheduleAutoSubmit() {
    _cancelAutoSubmit();
    if (_submitted || _busy) {
      return;
    }
    // 两端缺一不排程：区间没选 / 标题空白都不该起表。
    if (_range == null || _title.text.trim().isEmpty) {
      return;
    }
    _autoSubmitTimer = Timer(_autoSubmitDelay, () {
      _autoSubmitTimer = null;
      _maybeAutoSubmit();
    });
  }

  /// 区间已选定 + 标题非空 ⇒ 自动提交（D2 / D4）。
  ///
  /// 两个入口：① 区间选定回调（[_pick]）；② 标题停止输入 700ms
  /// （[_scheduleAutoSubmit] 的计时器）。两条都只做「两端凑齐了没有」的判定，
  /// 真正提交仍走 [_submit] 的两条校验（标题必填 / 区间必填）。
  void _maybeAutoSubmit() {
    _cancelAutoSubmit();
    if (_submitted || _busy) {
      return;
    }
    if (_title.text.trim().isEmpty || _range == null) {
      return;
    }
    _submitted = true;
    unawaited(_submit());
  }

  Future<void> _pick() async {
    // 用户正在挑区间：先撤掉旧倒计时，避免挑选过程中被上一次「标题已停」抢先提交。
    _cancelAutoSubmit();
    final DateTimeRange? picked = await widget.pickRange?.call();
    if (!mounted) {
      return;
    }
    if (picked == null) {
      // 取消了日历盘：重新起表，别把「标题已经停下来了」这个状态丢掉。
      _scheduleAutoSubmit();
      return;
    }
    setState(() {
      _range = picked;
      _error = null;
    });
    // 先选日期再打字时，这里可能已经凑齐两端 ⇒ 立刻提交。
    _maybeAutoSubmit();
  }

  Future<void> _submit() async {
    // 任何一次提交都先撤表：回车 / 计时器 / 区间回调共用这一条路径。
    _cancelAutoSubmit();
    final AppLocalizations t = widget.localizations;
    final String title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = t.projectsTaskTitleRequired);
      return;
    }
    final DateTimeRange? range = _range;
    if (range == null) {
      setState(() => _error = t.projectsTaskRangeRequired);
      return;
    }
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final String? message = await widget.onSubmit(title, range);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _error = message;
      if (message == null) {
        _title.clear();
        _range = null;
      }
      // 失败 ⇒ 放开防重，改一下再试；成功 ⇒ 表单马上收起，置回初值。
      _submitted = message == null;
    });
    if (message == null) {
      _cancelAutoSubmit();
      widget.onDone();
    }
  }

  /// 本行标题框的装饰：在共用 [`_fieldDecoration`] 上**只改这一处**的垂直内距。
  ///
  /// `_fieldDecoration` 还被新建项目表单共用（同文件另一调用点），所以偏移必须落在
  /// 本行，不能写回共用函数（B25 派工书 §4 第 5 条）。
  ///
  /// **必须与 `textAlignVertical: TextAlignVertical.bottom` 成对使用**：居中分支
  /// 忽略内距（见 [_kTitleTextDrop]），单独改这里零位移。
  InputDecoration _titleDecoration(String hint) {
    final InputDecoration base = _fieldDecoration(hint);
    final EdgeInsets pad = base.contentPadding! as EdgeInsets;
    return base.copyWith(
      contentPadding: EdgeInsets.only(
        left: pad.left,
        right: pad.right,
        top: pad.top + _kTitleTextDrop,
        bottom: pad.bottom - _kTitleTextDrop,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = widget.localizations;
    final ThemeTokens tokens = context.tokens;
    final DateTimeRange? range = _range;
    final String? error = _error;
    final String rangeLabel = range == null
        ? t.projectsTaskRangePlaceholder
        : '${GanttChart.formatDay(range.start)} → '
            '${GanttChart.formatDay(range.end)}';

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // 一行等高：输入框的高度就是这一行的高度（随文字缩放），按钮跟它对齐。
        final double fieldHeight =
            MediaQuery.textScalerOf(context).scale(13) + 24;
        // 按钮按内容宽，但**不小于**同行标题框的 1/3；上限给一半，长区间文案
        // 走省略号，避免把标题框挤没。
        final double minButtonWidth = (constraints.maxWidth - 8) / 3;
        final double maxButtonWidth = constraints.maxWidth / 2;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: fieldHeight,
                    child: TextField(
                      controller: _title,
                      style: TextStyle(
                        fontSize: AppFonts.fs13,
                        height: 1,
                        color: tokens.ink,
                      ),
                      // 必须配 [_titleDecoration] 的非对称内距：`bottom` 让
                      // `contentPadding.top` 生效，`center` 会忽略内距（见 [_kTitleTextDrop]）。
                      textAlignVertical: TextAlignVertical.bottom,
                      decoration: _titleDecoration(t.projectsTaskTitleHint),
                      // 逐字 `onChanged` **不**直接提交，只重置「停止输入」计时器（D2）。
                      // 完成信号有三个：① 区间选定回调（[_pick]）；② 这里的回车；
                      // ③ 标题停止输入 700ms。后两者仍走两条校验（标题必填 /
                      // 区间必填）。
                      onChanged: (_) {
                        _scheduleAutoSubmit();
                      },
                      onSubmitted: (_) {
                        unawaited(_submit());
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey<String>('project-task-range-picker'),
                  onPressed: () {
                    unawaited(_pick());
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug),
                    minimumSize: Size(minButtonWidth, fieldHeight),
                    maximumSize: Size(maxButtonWidth, fieldHeight),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    alignment: Alignment.centerLeft,
                  ),
                  child: Text(
                    rangeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: range == null ? null : AppFonts.mono,
                      fontFamilyFallback:
                          range == null ? null : AppFonts.monoFallback,
                      fontSize: AppFonts.fs12,
                      color: range == null ? tokens.faint : tokens.ink,
                    ),
                  ),
                ),
              ],
            ),
            if (error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.fine),
              _ErrorBanner(message: error),
            ],
          ],
        );
      },
    );
  }
}

/// 一个轻量文字按钮（无背景、紧凑内边距）。
class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.xs),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: tokens.accentInk,
      ),
      child: Text(label, style: const TextStyle(fontSize: AppFonts.fs12)),
    );
  }
}

/// 页级 / 卡片级错误横幅（红字红框，不弹窗）。
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final Color errorColor = Theme.of(context).colorScheme.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: errorColor, width: 1),
      ),
      child: Text(message, style: TextStyle(fontSize: AppFonts.fs12, color: errorColor)),
    );
  }
}

/// 空态一句提示。
class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: AppFonts.fs12, color: context.tokens.faint),
      ),
    );
  }
}

/// 输入框统一装饰（紧凑、去浮标）。
InputDecoration _fieldDecoration(String hint) {
  return InputDecoration(
    hintText: hint,
    isDense: true,
    hintStyle: const TextStyle(fontSize: AppFonts.fs12_5),
    contentPadding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.snug),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.radius)),
  );
}