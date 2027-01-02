import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/project_store.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';
import 'section_card.dart';
import '../theme/app_fonts.dart';

/// 复盘五段文本的可比较快照，用于「无改动不落库」的脏检查。
///
/// `controllable` / `uncontrollable` 虽无输入框，仍纳入快照：它们会被
/// `saveReview` 原样写回，必须一起参与比对（见字段注释）。
typedef _ReviewSnapshot = ({
  String learning,
  String good,
  String improve,
  String controllable,
  String uncontrollable,
});

/// 一条复盘的编辑字段。
class _ReviewField {
  const _ReviewField(this.label, this.hint, this.icon);

  final String label;
  final String hint;
  final IconData icon;
}

/// 复盘区块（P1-7）：学到了什么 / 做得好 / 待改进。
///
/// 三段**各自可独立留白** —— 任何一个输入框空着都不影响其余段落落库，
/// 因为 `saveReview` 写的是整份 `ReviewDraft`，空串就是空串。违反这条的只有
/// 「某段为空就整条不保存」的实现，这里刻意不这么写。
///
/// Task 40 需求 4 删掉了「可控的事 / 不可控的事 / 下一步可控动作」三项输入框：
/// 复盘只回答「学到了什么、哪里做得好、哪里要改」，不再要求用户当场做归因。
///
/// B80：新增「保存到当日」—— 立即把草稿冲刷进 `day_log`，**不建**
/// `project_increment`。「记到项目」原样保留，两者各自独立。
class ReviewSection extends ConsumerStatefulWidget {
  /// 创建复盘区块。
  const ReviewSection({super.key});

  @override
  ConsumerState<ReviewSection> createState() => _ReviewSectionState();
}

class _ReviewSectionState extends ConsumerState<ReviewSection> {
  /// 三段字段的条数。
  ///
  /// 输入框控制器、`_draft` 的下标、渲染循环全都按它对齐，与文案无关，
  /// 所以留在 `static const` 上；文案本身见 [_fields]。
  static const int _fieldCount = 3;

  /// 三段字段（标题 / 占位 / 图标）。
  ///
  /// 文案随语言走，故从 `static const` 改成按 `l10n` 现取 —— 原来那三个中文
  /// 字面量已迁到 `parts\today.dart`。
  List<_ReviewField> _fields(AppLocalizations l10n) => <_ReviewField>[
    _ReviewField(
      l10n.todayReviewFieldLearn,
      l10n.todayReviewFieldLearnHint,
      Icons.lightbulb_outline,
    ),
    _ReviewField(
      l10n.todayReviewFieldGood,
      l10n.todayReviewFieldGoodHint,
      Icons.thumb_up_outlined,
    ),
    _ReviewField(
      l10n.todayReviewFieldImprove,
      l10n.todayReviewFieldImproveHint,
      Icons.build_outlined,
    ),
  ];

  /// 已删掉输入框的两列，**原值读进来、原样传回去**。
  ///
  /// 为什么不能直接传空串：`saveReview` 仍然写 `controllable` /
  /// `uncontrollable` 两列（`packages/core_data/lib/src/repositories.dart:164`）。
  /// 界面不再编辑它们，但老库里已经填过的内容必须原封不动 —— 否则用户只是
  /// 在「学到了什么」里改一个字，就会把这两段历史静默清空。删 UI 不等于删数据。
  ///
  /// `next_action` 不在本区块持有：`saveReview` 刻意不写它，该列归心态侧
  /// `saveMood` 的可选参数所有（见 `repositories.dart:187`）。
  String _controllable = '';
  String _uncontrollable = '';

  late final List<TextEditingController> _controllers = [
    for (var index = 0; index < _fieldCount; index++) TextEditingController(),
  ];

  Timer? _debounce;
  String? _seededLogId;

  /// 最近一次「库里的值」快照（[_seed] 时取、写成功后更新）。
  ///
  /// 离开今日页时的 `dispose()` 与 700ms 防抖都会先跟它比较：内容没变就
  /// 不调 `saveReview`，否则只读打开再离开会凭空多出空写 oplog、推进
  /// `day_log.rev` 与 `sync_state.lamport`（`handoff-p3-closeout` §3）。
  _ReviewSnapshot? _baseline;

  /// 在途写入的 (logId, 快照)，用于同一份内容不重复落库（防抖刚触发完
  /// 立刻卸载时，`dispose()` 不会再补写第二条）。
  String? _pendingLogId;
  _ReviewSnapshot? _pendingSnapshot;
  Future<void>? _pendingWrite;

  /// 仓储实例的缓存。
  ///
  /// `dispose()` 里不能读 `ref` —— widget 卸载时 Riverpod 会抛
  /// `Using "ref" when a widget is about to or has been unmounted is unsafe`。
  /// 所以在还活着的时候把要用的东西抓进字段，卸载时只用字段。
  DayLogRepository? _repo;

  /// 项目列表（`Future` 只建一次 —— 每次 build 都重建会把 FutureBuilder 打回
  /// waiting 态，按钮跟着闪）。
  Future<List<ProjectRow>>? _projects;

  /// 「记到项目」/「保存到当日」正在写库。
  bool _busy = false;

  /// 行内弱化提示（成功 / 失败都走这里，不弹 SnackBar）。
  String? _notice;

  /// 提示语义：`true` 成功、`false` 失败、`null` 中性说明。
  ///
  /// 单独一个字段而不是渲染时比字符串 —— 文案随语言变，拿字符串当状态机
  /// 一定会在切英文后失效；图标与颜色因此走这个字段判断（双通道）。
  bool? _noticeOk;

  @override
  void dispose() {
    _debounce?.cancel();
    // 输入框里没落库的内容在退出前再冲一次，避免「打完字关窗全丢」；
    // 与基线一致（用户没改任何字）时不写库。
    final logId = _seededLogId;
    final repo = _repo;
    if (logId != null && repo != null && _isDirty) {
      unawaited(_persistTo(repo, logId));
    }
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  _ReviewSnapshot get _snapshot => (
    learning: _controllers[0].text,
    good: _controllers[1].text,
    improve: _controllers[2].text,
    controllable: _controllable,
    uncontrollable: _uncontrollable,
  );

  /// 当前草稿与基线（库里的值）是否不同。
  ///
  /// 基线为空说明还没 `_seed`（此时 `_seededLogId` 也为空），按「无改动」处理。
  bool get _isDirty {
    final _ReviewSnapshot? baseline = _baseline;
    return baseline != null && baseline != _snapshot;
  }

  ReviewDraft _draftOf(_ReviewSnapshot snapshot) => ReviewDraft(
    learning: snapshot.learning,
    good: snapshot.good,
    improve: snapshot.improve,
    controllable: snapshot.controllable,
    uncontrollable: snapshot.uncontrollable,
  );

  Future<void> _persist(String logId) async {
    if (_seededLogId != logId) {
      return;
    }
    await _persistTo(ref.read(repositoriesProvider).dayLog, logId);
  }

  /// 真正的落库动作，与「怎么拿到仓储」解耦。
  ///
  /// [force] 只给「保存到当日」按钮用：那是用户的显式落库动作，即使内容
  /// 与库里一致也要走一次仓储（失败时才能把错误原因显示出来）；`dispose()`
  /// 与防抖回调走 [force] = false，内容没变就一次仓储都不调。
  Future<void> _persistTo(
    DayLogRepository repo,
    String logId, {
    bool force = false,
  }) async {
    if (_seededLogId != logId) {
      return;
    }
    if (!force && !_isDirty) {
      return;
    }
    await _writeSnapshot(repo, logId, _snapshot);
  }

  /// 把 [snapshot] 写进 [logId]，成功后把它记为基线；同一 (logId, 快照)
  /// 在途时不重复落库。
  Future<void> _writeSnapshot(
    DayLogRepository repo,
    String logId,
    _ReviewSnapshot snapshot,
  ) {
    final Future<void>? pending = _pendingWrite;
    if (pending != null &&
        _pendingLogId == logId &&
        _pendingSnapshot == snapshot) {
      return pending;
    }
    final Future<void> future = _doWriteSnapshot(repo, logId, snapshot);
    _pendingLogId = logId;
    _pendingSnapshot = snapshot;
    _pendingWrite = future;
    return future;
  }

  Future<void> _doWriteSnapshot(
    DayLogRepository repo,
    String logId,
    _ReviewSnapshot snapshot,
  ) async {
    try {
      await repo.saveReview(logId, _draftOf(snapshot));
      // 切换日志后旧日志的补写不能把新日志的基线改掉。
      if (_seededLogId == logId) {
        _baseline = snapshot;
      }
    } finally {
      if (_pendingLogId == logId && _pendingSnapshot == snapshot) {
        _pendingLogId = null;
        _pendingSnapshot = null;
        _pendingWrite = null;
      }
    }
  }

  void _scheduleSave(String logId) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      unawaited(_persist(logId));
    });
  }

  /// 「保存到当日」：立即把草稿冲刷进 `day_log`，不建任何项目增量。
  ///
  /// `day_log` 表没有 `project_id` 列 ⇒ 这条记录天然没有项目归属，
  /// 正是「只写今天的日志」的口径，无需新表、无需迁移。
  ///
  /// 先取消防抖任务：不取消的话 700ms 后那次 `_persist` 还会再写一遍，
  /// 用户会看到提示后又被一次慢写覆盖（虽然内容相同，但没有意义）。
  Future<void> _saveToDay(DayLogData log, AppLocalizations l10n) async {
    if (_busy) {
      return;
    }
    _debounce?.cancel();
    setState(() {
      _busy = true;
      _notice = null;
      _noticeOk = null;
    });
    try {
      await _persistTo(
        ref.read(repositoriesProvider).dayLog,
        log.id,
        force: true,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _notice = l10n.todayReviewSavedToDay;
        _noticeOk = true;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _notice = '$error';
        _noticeOk = false;
      });
    }
  }

  /// 把库里的值灌进输入框；只在日志 id 变化时调用一次。
  ///
  /// 不能每次 build 都灌：用户正在打字时 `dayLogProvider` 会因为防抖落库而
  /// 刷新，无条件回灌会把刚敲的字抹掉。
  ///
  /// 切到另一条日志时先把旧日志里没落库的改动按旧日志 id 冲掉（快照在覆盖
  /// 输入框之前取），再重置基线为新日志的内容 —— 既不丢字，也不会把旧值
  /// 写进新日志。
  void _seed(DayLogData log) {
    final String? previousLogId = _seededLogId;
    final DayLogRepository? repo = _repo;
    if (previousLogId != null && previousLogId != log.id) {
      _debounce?.cancel();
      final _ReviewSnapshot previousSnapshot = _snapshot;
      final _ReviewSnapshot? baseline = _baseline;
      if (repo != null && baseline != null && baseline != previousSnapshot) {
        unawaited(_writeSnapshot(repo, previousLogId, previousSnapshot));
      }
    }
    _seededLogId = log.id;
    // 这两列没有输入框了，但落库时仍要原样带回（见字段注释）。
    _controllable = log.controllable;
    _uncontrollable = log.uncontrollable;
    final List<String> values = <String>[
      log.learning,
      log.good,
      log.improve,
    ];
    for (var index = 0; index < _controllers.length; index++) {
      _controllers[index].text = values[index];
    }
    _baseline = _snapshot;
  }

  /// 取第一句并截断到 40 字。
  ///
  /// 增量的 `progress` 是流水里的一行，不该把整段复盘原封搬进去；用户真要把
  /// 原文留全，复制粘贴就行，但默认不该是他「点一下」就产生的结果。
  static String _excerpt(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) {
      return '';
    }
    final RegExpMatch? match = RegExp(r'[。！？!?；;\n]').firstMatch(text);
    final String head = (match == null ? text : text.substring(0, match.start))
        .trim();
    return head.length <= 40 ? head : '${head.substring(0, 40)}…';
  }

  /// 把这次复盘追加成一条增量（`project_increment`，只 INSERT）。
  ///
  /// 字段映射（源码只有三列，见 `_fields`）：
  ///  - `progress` = 「做得好」+「学到了什么」，以「；」连接（哪段空就只留另一段）
  ///  - `next_step` = 「待改进」
  ///  - `blockers` = `''` —— 源码里没有「卡在哪」这一栏，不替用户编造
  ///  - `date` = 当日日志的日期；`plan_item_id` 由仓储自动派生
  Future<void> _toProject(
    List<ProjectRow> active,
    DayLogData log,
    AppLocalizations l10n,
  ) async {
    if (_busy) {
      return;
    }
    final List<String> segments = <String>[
      _excerpt(_controllers[1].text),
      _excerpt(_controllers[0].text),
    ].where((String part) => part.isNotEmpty).toList(growable: false);
    final String progress = l10n.todayReviewJoinSegments(segments);
    final String nextStep = _excerpt(_controllers[2].text);
    if (progress.isEmpty && nextStep.isEmpty) {
      setState(() {
        _notice = l10n.todayReviewEmptyNotice;
        _noticeOk = null;
      });
      return;
    }

    ProjectRow? target;
    if (active.length == 1) {
      target = active.first;
    } else {
      target = await _pickProject(active, l10n);
    }
    if (target == null || !mounted) {
      return;
    }
    final ProjectRow chosen = target;

    setState(() {
      _busy = true;
      _notice = null;
      _noticeOk = null;
    });
    try {
      await ProjectStore(ref.read(repositoriesProvider)).appendIncrement(
        projectId: chosen.id,
        date: log.date,
        progress: progress,
        nextStep: nextStep,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _notice = l10n.todayReviewFiledTo(chosen.name);
        _noticeOk = true;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _notice = '$error';
        _noticeOk = false;
      });
    }
  }

  /// 项目多于一个时让用户挑；取消返回 `null`。
  Future<ProjectRow?> _pickProject(
    List<ProjectRow> active,
    AppLocalizations l10n,
  ) async {
    final String? id = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(l10n.todayReviewPickProject),
        children: <Widget>[
          for (final ProjectRow project in active)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(project.id),
              child: Text(project.name),
            ),
        ],
      ),
    );
    if (id == null) {
      return null;
    }
    for (final ProjectRow project in active) {
      if (project.id == id) {
        return project;
      }
    }
    return null;
  }

  /// 「保存到当日」：**不依赖项目是否存在**，所以放在 `_buildToProject`
  /// 的 `FutureBuilder` 外面，没有项目时按钮照样在。
  Widget _buildSaveToDay(
    BuildContext context,
    DayLogData log,
    AppLocalizations l10n,
  ) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: SpacingTokens.micro),
      child: Wrap(
        spacing: SpacingTokens.snug,
        runSpacing: SpacingTokens.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          TextButton(
            key: const ValueKey<String>('review-save-to-day'),
            onPressed: _busy ? null : () => _saveToDay(log, l10n),
            child: Text(l10n.todayReviewSaveToDay),
          ),
          Text(
            l10n.todayReviewSaveToDayHint,
            style: TextStyle(fontSize: AppFonts.fs12, color: t.faint),
          ),
        ],
      ),
    );
  }

  /// 行内提示：图标 + 颜色双通道，不只靠文案区分成败。
  Widget _buildNotice(BuildContext context) {
    final String? notice = _notice;
    if (notice == null) {
      return const SizedBox.shrink();
    }
    final t = context.tokens;
    final bool? ok = _noticeOk;
    final IconData icon = ok == null
        ? Icons.info_outline
        : (ok ? Icons.check_circle_outline : Icons.error_outline);
    final Color color = ok == false
        ? Theme.of(context).colorScheme.error
        : t.meta;
    return Padding(
      padding: const EdgeInsets.only(top: SpacingTokens.micro),
      child: Row(
        key: const ValueKey<String>('review-notice'),
        children: <Widget>[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(notice, style: TextStyle(fontSize: AppFonts.fs12, color: color)),
          ),
        ],
      ),
    );
  }

  /// 「→ 记到项目」：**只有存在 active 项目时才出现**，没有项目就整块不渲染。
  Widget _buildToProject(
    BuildContext context,
    DayLogData log,
    AppLocalizations l10n,
  ) {
    final Future<List<ProjectRow>> future =
        _projects ??= ProjectStore(ref.read(repositoriesProvider))
            .listProjects();
    return FutureBuilder<List<ProjectRow>>(
      future: future,
      builder: (BuildContext context, AsyncSnapshot<List<ProjectRow>> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final List<ProjectRow> active = (snapshot.data ?? const <ProjectRow>[])
            .where((ProjectRow project) => project.status == 'active')
            .toList(growable: false);
        if (active.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: SpacingTokens.micro),
          child: Wrap(
            spacing: SpacingTokens.snug,
            runSpacing: SpacingTokens.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              TextButton(
                key: const ValueKey<String>('review-increment-to-project'),
                onPressed: _busy ? null : () => _toProject(active, log, l10n),
                child: Text(l10n.todayReviewFileToProject),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = ref.watch(appLocalizationsProvider);
    final dayLog = ref.watch(dayLogProvider);
    // 还活着的时候把仓储抓进字段，供 dispose() 使用（见 _repo 的注释）。
    _repo ??= ref.read(repositoriesProvider).dayLog;

    return SectionCard(
      icon: Icons.rate_review_outlined,
      title: l10n.domainReviewLabel,
      subtitle: l10n.todayReviewSubtitle,
      child: dayLog.when(
        loading: () => const LinearProgressIndicator(),
        error: (error, stack) => Text(
          '$error',
          style: TextStyle(color: theme.colorScheme.error),
        ),
        data: (log) {
          if (log == null) {
            return Text(l10n.domainDayLogNotStarted);
          }
          if (_seededLogId != log.id) {
            _seed(log);
          }
          final List<_ReviewField> fields = _fields(l10n);
          return Column(
            children: [
              for (var index = 0; index < fields.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: SpacingTokens.sm),
                  child: TextField(
                    controller: _controllers[index],
                    minLines: 1,
                    maxLines: 3,
                    onChanged: (_) => _scheduleSave(log.id),
                    decoration: InputDecoration(
                      labelText: fields[index].label,
                      hintText: fields[index].hint,
                      prefixIcon: Icon(fields[index].icon, size: 18),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              // 两个动作都放在 `_buildToProject` 的 FutureBuilder 之外：
              // 没有 active 项目时，「保存到当日」与提示仍必须可见。
              _buildSaveToDay(context, log, l10n),
              _buildNotice(context),
              _buildToProject(context, log, l10n),
            ],
          );
        },
      ),
    );
  }
}