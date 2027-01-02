import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../providers_p1.dart';
import '../theme/spacing_tokens.dart';
import 'section_card.dart';

/// 心态落库内容的可比较快照，用于「无改动不落库」的脏检查。
///
/// 分数表是 `Map`（默认按引用比较、不能直接进 record `==`），故先摊平成
/// 按 `MoodDimension.all` 固定顺序的签名串；`note` / `nextAction` 取 trim
/// 后的值，与 `_persistTo` 真正会写下去的内容对齐。
typedef _MoodSnapshot = ({
  String scores,
  bool failed,
  String note,
  String nextAction,
});

/// 心态区块（需求 6）：豆包 3+2 结构 —— 每日核心 3 项 + 每周补充 2 项。
///
/// 三条容易被写错、这里刻意写对的规则：
/// 1. **未打分的维度不落键**，而不是写 0 —— 否则每条日志都会被判失守。
/// 2. **8 个 legacy 列全部仍被使用**：5 个主存列由打分控件写，3 个佐证列
///    （`mood_2` / `mood_4` / `mood_8`）只读展示并按 `mood_dimensions.dart`
///    的规则参与统计 ⇒ 老数据零丢失。
/// 3. **失守标记由数据层自动派生**（任一维度为 0 ⇒ `mood_failed` 为真），
///    界面不再提供「今日失守」开关行；`_failedRequested` 只剩「今天没打分」
///    这一个手动入口。
class MoodSection extends ConsumerStatefulWidget {
  /// 创建心态区块。
  const MoodSection({super.key});

  @override
  ConsumerState<MoodSection> createState() => _MoodSectionState();
}

class _MoodSectionState extends ConsumerState<MoodSection> {
  /// 8 个 legacy 维度的原始分数（含佐证列）。
  ///
  /// 保持全 8 维而不是只留 5 维：`saveMood` 会把未出现在 map 里的列写成
  /// NULL，只留 5 维会把佐证列的老数据清空。
  final Map<MoodDimension, int> _scores = <MoodDimension, int>{};
  final TextEditingController _note = TextEditingController();
  final TextEditingController _nextAction = TextEditingController();
  bool _failedRequested = false;
  String? _seededLogId;
  Timer? _debounce;

  /// 最近一次「库里的值」快照（[_seed] 时取、写成功后更新）。
  ///
  /// 离开今日页时的 `dispose()` 与 700ms 防抖都会先跟它比较：内容没变就
  /// 不调 `saveMood`，否则只读打开再离开会凭空多出空写 oplog、推进
  /// `day_log.rev` 与 `sync_state.lamport`（`handoff-p3-closeout` §3）。
  _MoodSnapshot? _baseline;

  /// 在途写入的 (logId, 快照)，用于同一份内容不重复落库（防抖刚触发完
  /// 立刻卸载时，`dispose()` 不会再补写第二条）。
  String? _pendingLogId;
  _MoodSnapshot? _pendingSnapshot;
  Future<void>? _pendingWrite;

  /// 仓储实例的缓存。
  ///
  /// `dispose()` 里不能读 `ref` —— widget 卸载时 Riverpod 会抛
  /// `Using "ref" when a widget is about to or has been unmounted is unsafe`。
  /// 所以在还活着的时候把要用的东西抓进字段，卸载时只用字段。
  DayLogRepository? _repo;

  @override
  void dispose() {
    _debounce?.cancel();
    // 心态里没落库的内容在退出前再冲一次，避免「打完字关窗全丢」；
    // 与基线一致（用户没改任何东西）时不写库。
    final logId = _seededLogId;
    final repo = _repo;
    if (logId != null && repo != null && _isDirty) {
      unawaited(_persistTo(repo, logId));
    }
    _note.dispose();
    _nextAction.dispose();
    super.dispose();
  }

  Future<void> _persist(String logId) async {
    if (_seededLogId != logId) {
      return;
    }
    await _persistTo(ref.read(repositoriesProvider).dayLog, logId);
  }

  static String _scoresKey(Map<MoodDimension, int> scores) {
    final StringBuffer buffer = StringBuffer();
    for (final MoodDimension dimension in MoodDimension.all) {
      final int? score = scores[dimension];
      if (score != null) {
        buffer.write('${dimension.column}=$score;');
      }
    }
    return buffer.toString();
  }

  MoodSummary _summaryNow() => MoodRules.summarize(
    scores: _scores,
    requestedFailed: _failedRequested,
    note: _note.text.trim(),
  );

  _MoodSnapshot _snapshotOf(MoodSummary summary, String nextAction) => (
    scores: _scoresKey(summary.scores),
    failed: summary.failed,
    note: summary.note,
    nextAction: nextAction,
  );

  _MoodSnapshot get _snapshot =>
      _snapshotOf(_summaryNow(), _nextAction.text.trim());

  /// 当前心态草稿与基线（库里的值）是否不同。
  ///
  /// 基线为空说明还没 `_seed`（此时 `_seededLogId` 也为空），按「无改动」处理。
  bool get _isDirty {
    final _MoodSnapshot? baseline = _baseline;
    return baseline != null && baseline != _snapshot;
  }

  /// 真正的落库动作，与「怎么拿到仓储」解耦。
  ///
  /// 「明日改进点」只走 `saveMood` 的可选参数（该列现在归心态侧所有），
  /// 复盘侧的 `saveReview` 已明确不碰 `next_action`。
  ///
  /// 与基线一致时不调仓储（`_isDirty`）；写入用调用时刻的快照，保证
  /// `dispose()` 里控制器被释放前已把值取走。
  Future<void> _persistTo(DayLogRepository repo, String logId) async {
    if (_seededLogId != logId || !_isDirty) {
      return;
    }
    final MoodSummary summary = _summaryNow();
    final String nextAction = _nextAction.text.trim();
    final _MoodSnapshot snapshot = _snapshotOf(summary, nextAction);
    await _writeSnapshot(repo, logId, summary, nextAction, snapshot);
  }

  /// 把 [snapshot] 写进 [logId]，成功后把它记为基线；同一 (logId, 快照)
  /// 在途时不重复落库。
  Future<void> _writeSnapshot(
    DayLogRepository repo,
    String logId,
    MoodSummary summary,
    String nextAction,
    _MoodSnapshot snapshot,
  ) {
    final Future<void>? pending = _pendingWrite;
    if (pending != null &&
        _pendingLogId == logId &&
        _pendingSnapshot == snapshot) {
      return pending;
    }
    final Future<void> future = _doWriteSnapshot(
      repo,
      logId,
      summary,
      nextAction,
      snapshot,
    );
    _pendingLogId = logId;
    _pendingSnapshot = snapshot;
    _pendingWrite = future;
    return future;
  }

  Future<void> _doWriteSnapshot(
    DayLogRepository repo,
    String logId,
    MoodSummary summary,
    String nextAction,
    _MoodSnapshot snapshot,
  ) async {
    try {
      await repo.saveMood(logId, summary, nextAction: nextAction);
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

  /// 把库里的值灌进表单；只在日志 id 变化时调用一次。
  ///
  /// 切到另一条日志时先把旧日志里没落库的改动按旧日志 id 冲掉（快照在覆盖
  /// 表单之前取），再重置基线为新日志的内容 —— 既不丢字，也不会把旧值
  /// 写进新日志。
  void _seed(DayLogData log, MoodSummary summary) {
    final String? previousLogId = _seededLogId;
    final DayLogRepository? repo = _repo;
    if (previousLogId != null && previousLogId != log.id) {
      _debounce?.cancel();
      final MoodSummary previousSummary = _summaryNow();
      final String previousNextAction = _nextAction.text.trim();
      final _MoodSnapshot previousSnapshot = _snapshotOf(
        previousSummary,
        previousNextAction,
      );
      final _MoodSnapshot? baseline = _baseline;
      if (repo != null && baseline != null && baseline != previousSnapshot) {
        unawaited(
          _writeSnapshot(
            repo,
            previousLogId,
            previousSummary,
            previousNextAction,
            previousSnapshot,
          ),
        );
      }
    }
    _seededLogId = log.id;
    _scores
      ..clear()
      ..addAll(summary.scores);
    _failedRequested = summary.failed;
    _note.text = summary.note;
    _nextAction.text = log.nextAction;
    _baseline = _snapshot;
  }

  /// 8 个 legacy 列名 → 当前分数（未评为 null），供统计函数复用。
  Map<String, int?> _columns() {
    return <String, int?>{
      for (final dimension in MoodDimension.all)
        dimension.column: _scores[dimension],
    };
  }

  static String _groupTitle(AppLocalizations t, MoodPeriod period) {
    return period == MoodPeriod.day
        ? t.moodGroupDayTitle
        : t.moodGroupWeekTitle;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = ref.watch(appLocalizationsProvider);
    final dayLog = ref.watch(dayLogProvider);
    // 还活着的时候把仓储抓进字段，供 dispose() 使用（见 _repo 的注释）。
    _repo ??= ref.read(repositoriesProvider).dayLog;

    return SectionCard(
      icon: Icons.self_improvement,
      title: t.domainMoodLabel,
      subtitle: t.moodSectionSubtitle,
      child: dayLog.when(
        loading: () => const LinearProgressIndicator(),
        error: (error, stack) => Text(
          '$error',
          style: TextStyle(color: theme.colorScheme.error),
        ),
        data: (log) {
          if (log == null) {
            return Text(t.domainDayLogNotStarted);
          }
          final summary = ref.watch(moodProvider(log));
          if (_seededLogId != log.id) {
            _seed(log, summary);
          }
          // 统计口径是**新 5 维**：主存列缺失时按佐证列均值回退，
          // 与 `mood_dimensions.dart` 的规则保持同一处实现。
          final dimensionScores = scoreMoodDimensions(_columns());
          final rated = ratedMoodDimensionCount(dimensionScores);
          final average = meanMoodScore(dimensionScores);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: SpacingTokens.md,
                runSpacing: SpacingTokens.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    t.moodRatedCount(rated, moodDimensionDefs.length),
                    key: const ValueKey<String>('mood-rated-count'),
                    style: theme.textTheme.labelSmall,
                  ),
                  Text(
                    t.moodAverage(
                      average == null ? '—' : average.toStringAsFixed(1),
                    ),
                    key: const ValueKey<String>('mood-average'),
                    style: theme.textTheme.labelSmall,
                  ),
                  if (_scores.isNotEmpty)
                    TextButton(
                      key: const ValueKey<String>('mood-clear-all'),
                      onPressed: () {
                        setState(_scores.clear);
                        _scheduleSave(log.id);
                      },
                      child: Text(t.moodClearAll),
                    ),
                  TextButton(
                    key: const ValueKey<String>('mood-mark-failed'),
                    onPressed: () {
                      setState(() => _failedRequested = true);
                      _scheduleSave(log.id);
                    },
                    child: Text(t.moodMarkFailed),
                  ),
                ],
              ),
              // 每期（日 / 周）是一个带 key 的整体：标题与它名下的维度行同属
              // 一个子树，外部（含测试）可以按分组判别归属，而不必数行序。
              for (final period in MoodPeriod.values)
                Padding(
                  key: ValueKey<String>('mood-group-${period.name}'),
                  padding: const EdgeInsets.only(top: SpacingTokens.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _MoodGroupHeader(
                        t: t,
                        title: _groupTitle(t, period),
                        period: period,
                        rated: ratedMoodDimensionCount(
                          dimensionScores,
                          period: period,
                        ),
                        total: moodDimensionDefs
                            .where((definition) => definition.period == period)
                            .length,
                      ),
                      for (final definition in moodDimensionDefs)
                        if (definition.period == period)
                          _MoodDimensionRow(
                            t: t,
                            key: ValueKey<String>(
                              'mood-dim-${definition.key}',
                            ),
                            definition: definition,
                            score: _scores[definition.primary],
                            rawScores: _scores,
                            onChanged: (value) {
                              setState(
                                () => _scores[definition.primary] = value,
                              );
                              _scheduleSave(log.id);
                            },
                            onClear: () {
                              setState(() => _scores.remove(definition.primary));
                              _scheduleSave(log.id);
                            },
                          ),
                    ],
                  ),
                ),
              const Divider(height: 20),
              TextField(
                key: const ValueKey<String>('mood-next-action'),
                controller: _nextAction,
                minLines: 1,
                maxLines: 2,
                onChanged: (_) => _scheduleSave(log.id),
                decoration: InputDecoration(
                  labelText: t.moodNextActionLabel,
                  hintText: t.moodNextActionHint,
                  prefixIcon: const Icon(Icons.flag_outlined, size: 18),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: SpacingTokens.sm),
              TextField(
                key: const ValueKey<String>('mood-note'),
                controller: _note,
                minLines: 1,
                maxLines: 3,
                onChanged: (_) => _scheduleSave(log.id),
                decoration: InputDecoration(
                  labelText: t.moodNoteLabel,
                  hintText: t.moodNoteHint,
                  prefixIcon: const Icon(Icons.notes, size: 18),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 「每日核心 / 每周补充」分组头。
class _MoodGroupHeader extends StatelessWidget {
  const _MoodGroupHeader({
    required this.t,
    required this.title,
    required this.period,
    required this.rated,
    required this.total,
  });

  /// 当前语言的文案表（由 `_MoodSectionState` 传下来）。
  final AppLocalizations t;
  final String title;
  final MoodPeriod period;
  final int rated;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: SpacingTokens.snug, bottom: SpacingTokens.micro),
      child: Wrap(
        spacing: SpacingTokens.sm,
        runSpacing: SpacingTokens.micro,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            t.moodGroupHeader(title, period == MoodPeriod.day),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            t.moodGroupProgress(total, rated),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个心态维度：一个主存列的 0–10 打分控件 + 文案 + 佐证只读行。
class _MoodDimensionRow extends StatelessWidget {
  const _MoodDimensionRow({
    required this.t,
    required this.definition,
    required this.score,
    required this.rawScores,
    required this.onChanged,
    required this.onClear,
    super.key,
  });

  /// 当前语言的文案表（由 `_MoodSectionState` 传下来）。
  final AppLocalizations t;
  final MoodDimensionDef definition;
  final int? score;
  final Map<MoodDimension, int> rawScores;
  final ValueChanged<int> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rated = score != null;
    final evidence = <String>[
      for (final dimension in definition.supporting)
        '${moodLegacyLabel(dimension, t)} ${rawScores[dimension] ?? t.moodUnrated}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.fine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 92,
                child: Text(
                  moodDimensionLabel(definition, t),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: rated ? null : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Wrap(
                  spacing: SpacingTokens.xs,
                  runSpacing: SpacingTokens.xs,
                  children: <Widget>[
                    for (int value = moodScoreMin; value <= moodScoreMax; value++)
                      ChoiceChip(
                        key: ValueKey<String>(
                          'mood-dim-${definition.key}-score-$value',
                        ),
                        label: Text('$value'),
                        selected: score == value,
                        onSelected: (_) => onChanged(value),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  rated ? '$score' : '—',
                  key: ValueKey<String>('mood-dim-${definition.key}-value'),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: rated ? FontWeight.w700 : FontWeight.w400,
                    color: rated && score == 0 ? theme.colorScheme.error : null,
                  ),
                ),
              ),
              SizedBox(
                width: 30,
                child: rated
                    ? IconButton(
                        tooltip: t.moodClearDimension,
                        icon: const Icon(Icons.close, size: 14),
                        visualDensity: VisualDensity.compact,
                        onPressed: onClear,
                      )
                    : null,
              ),
            ],
          ),
          Text(
            moodDimensionDesc(definition, t),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (evidence.isNotEmpty)
            Text(
              t.moodEvidence(evidence.join(' · ')),
              key: ValueKey<String>('mood-supporting-${definition.key}'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// 5 个新维度的显示名（按落库 `key` 取，不按中文 label 匹配）。
String moodDimensionLabel(MoodDimensionDef definition, AppLocalizations t) {
  switch (definition.key) {
    case 'fulfillment':
      return t.moodDimFulfillmentLabel;
    case 'efficiency':
      return t.moodDimEfficiencyLabel;
    case 'positiveMind':
      return t.moodDimPositiveMindLabel;
    case 'selfEfficacy':
      return t.moodDimSelfEfficacyLabel;
    case 'contribution':
      return t.moodDimContributionLabel;
    default:
      return definition.label;
  }
}

/// 5 个新维度的说明文案（同上，按 `key` 取）。
String moodDimensionDesc(MoodDimensionDef definition, AppLocalizations t) {
  switch (definition.key) {
    case 'fulfillment':
      return t.moodDimFulfillmentDesc;
    case 'efficiency':
      return t.moodDimEfficiencyDesc;
    case 'positiveMind':
      return t.moodDimPositiveMindDesc;
    case 'selfEfficacy':
      return t.moodDimSelfEfficacyDesc;
    case 'contribution':
      return t.moodDimContributionDesc;
    default:
      return definition.description;
  }
}

/// 8 个 legacy 维度的显示名（佐证行用；枚举名稳定，不受文案变动影响）。
String moodLegacyLabel(MoodDimension dimension, AppLocalizations t) {
  switch (dimension) {
    case MoodDimension.diligent:
      return t.moodLegacyDiligent;
    case MoodDimension.fast:
      return t.moodLegacyFast;
    case MoodDimension.keepPromise:
      return t.moodLegacyKeepPromise;
    case MoodDimension.finishTask:
      return t.moodLegacyFinishTask;
    case MoodDimension.optimistic:
      return t.moodLegacyOptimistic;
    case MoodDimension.confident:
      return t.moodLegacyConfident;
    case MoodDimension.loveAndDedication:
      return t.moodLegacyLoveAndDedication;
    case MoodDimension.noExcuses:
      return t.moodLegacyNoExcuses;
  }
}