// =============================================================================
// 移动端 · 学习交互弹层（B63 W4 · A1 开始学习 / A2 回填）
// =============================================================================
// 一个弹层两种形态：
//   * [MobileLearningSessionMode.study] —— 「开始学习」：开始 → 停止 ⇒ **时长真实
//     写库**（先回填 `plan_item`（今日页可见），再 `markSectionDone`
//     （学习页本周统计可见））。顺序与桌面 `learning_study_view.dart` 一致：
//     **先回填、后标记**，反过来会留下「标记了但时间轴上没有」的记录。
//   * [MobileLearningSessionMode.backfill] —— 「回填」：为**指定日期 / 分节**
//     补记时长 ⇒ 落库同一处（`plan_item.createLearningBackfill` +
//     `markSectionDone(day: …)`），学习页/今日页读得到，不是界面假数字。
//
// 域规则：**未来日不开放回填/打卡** ⇒ 日期选择器的上界是今天。
//
// 纪律：不 import 桌面插件；写路径只走 `core_data` 的既有仓储方法
// （`learningBackfillWriterProvider` / `repositoriesProvider.planItem` /
// `LearningRepository`）；不写死高度（内容用 `SingleChildScrollView` 兜底，
// 200% 字号不 overflow）。
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learning_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_strings.dart';

/// 弹层形态。
enum MobileLearningSessionMode {
  /// 开始学习（计时 → 停止写库）。
  study,

  /// 回填（指定日期 / 分节补记时长）。
  backfill,
}

/// 学习交互弹层。
class MobileLearningSessionSheet extends ConsumerStatefulWidget {
  /// 创建弹层。
  const MobileLearningSessionSheet({
    super.key,
    required this.mode,
    required this.materialId,
    required this.materialTitle,
    this.planId,
    this.section,
    this.sections = const <LearningSectionData>[],
  });

  /// 形态。
  final MobileLearningSessionMode mode;

  /// 资料 id。
  final String materialId;

  /// 资料标题（回填行的标题只能是学习内容标题）。
  final String materialTitle;

  /// 计划 id（`markSectionDone` 需要；null ⇒ 该资料没有生效中的计划）。
  final String? planId;

  /// 当前分节（study 形态必填）。
  final LearningSectionData? section;

  /// 可选分节（backfill 形态用）。
  final List<LearningSectionData> sections;

  @override
  ConsumerState<MobileLearningSessionSheet> createState() =>
      _MobileLearningSessionSheetState();
}

class _MobileLearningSessionSheetState
    extends ConsumerState<MobileLearningSessionSheet> {
  final TextEditingController _minutesController =
      TextEditingController(text: '15');
  Timer? _ticker;
  DateTime? _startedAt;
  String? _sectionId;
  String _date = '';
  String? _result;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sectionId = widget.section?.id ?? (widget.sections.isEmpty ? null : widget.sections.first.id);
    _date = ref.read(todayProvider);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _minutesController.dispose();
    super.dispose();
  }

  DateTime _now() => ref.read(learningStudyClockProvider)();

  int _elapsedSeconds() {
    final DateTime? startedAt = _startedAt;
    if (startedAt == null) {
      return 0;
    }
    final int seconds = _now().difference(startedAt).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  // ---------------------------------------------------------------------------
  // A1：开始学习
  // ---------------------------------------------------------------------------

  void _start() {
    final DateTime now = _now();
    setState(() {
      _startedAt = now;
      _result = null;
      _error = null;
    });
    final LearningSectionData? section = widget.section;
    final String? planId = widget.planId;
    if (section != null && planId != null) {
      ref.read(learningStudyTimerProvider).start(
            planId: planId,
            materialId: widget.materialId,
            sectionId: section.id,
            at: now,
          );
    }
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  Future<void> _stop() async {
    final DateTime? startedAt = _startedAt;
    final LearningSectionData? section = widget.section;
    final String? planId = widget.planId;
    if (startedAt == null || section == null) {
      return;
    }
    _ticker?.cancel();
    _ticker = null;
    setState(() => _busy = true);
    try {
      final DateTime at = _now();
      final int elapsedMinutes = at.difference(startedAt).inMinutes;
      final int floorMinutes = section.minutes > 0 ? section.minutes : 15;
      // 时长真实写库：先回填 `plan_item`（今日页可见），再标记分节已学
      // （学习页本周统计可见）。顺序不能反。
      await ref.read(learningBackfillWriterProvider).write(
            startedAt: startedAt,
            at: at,
            materialId: widget.materialId,
            sectionId: section.id,
            title: widget.materialTitle,
            sectionMinutes: section.minutes,
          );
      if (planId != null) {
        await ref.read(learningRepositoryProvider).markSectionDone(
              planId: planId,
              sectionId: section.id,
              day: ref.read(todayProvider),
            );
      }
      ref.read(learningStudyTimerProvider).forget(
            planId: planId ?? '',
            materialId: widget.materialId,
            sectionId: section.id,
          );
      final int written = math.max(elapsedMinutes, floorMinutes);
      if (mounted) {
        setState(() {
          _startedAt = null;
          _result = widget.materialTitle;
          _error = null;
        });
      }
      // 结果文本在 `_result` 里只放标题，分钟数单独显示（见 build）。
      _writtenMinutes = written;
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  int _writtenMinutes = 0;

  // ---------------------------------------------------------------------------
  // A2：回填
  // ---------------------------------------------------------------------------

  Future<void> _pickDate() async {
    final String today = ref.read(todayProvider);
    final DateTime todayDate = DateTime.parse(today);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      // 未来日不开放回填 ⇒ 上界就是今天。
      lastDate: todayDate,
      firstDate: todayDate.subtract(const Duration(days: 365)),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() => _date = learningIsoDate(picked));
  }

  Future<void> _saveBackfill() async {
    final String? sectionId = _sectionId;
    final String? planId = widget.planId;
    if (sectionId == null) {
      setState(() => _error = 'section');
      return;
    }
    final int minutes = int.tryParse(_minutesController.text.trim()) ?? 0;
    if (minutes <= 0) {
      setState(() => _error = 'minutes');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String date = _date;
      final DateTime now = _now();
      final int nowMinute = now.hour * 60 + now.minute;
      final int startMinute = date == ref.read(todayProvider)
          ? math.min(nowMinute, 1439 - minutes)
          : math.min(540, 1439 - minutes);
      final int endMinute = startMinute + minutes;
      await ref.read(repositoriesProvider).planItem.createLearningBackfill(
            date: date,
            materialId: widget.materialId,
            sectionId: sectionId,
            title: widget.materialTitle,
            plannedStart: startMinute,
            plannedEnd: endMinute,
          );
      if (planId != null) {
        await ref.read(learningRepositoryProvider).markSectionDone(
              planId: planId,
              sectionId: sectionId,
              day: date,
            );
      }
      _writtenMinutes = minutes;
      if (mounted) {
        setState(() => _result = widget.materialTitle);
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final bool isStudy = widget.mode == MobileLearningSessionMode.study;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: SpacingTokens.lg,
          right: SpacingTokens.lg,
          top: SpacingTokens.lg,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                isStudy ? t.mobileLearningStartAction : t.mobileLearningBackfillAction,
                style: theme.textTheme.titleMedium,
                key: const ValueKey<String>('mobile-learning-session-title'),
              ),
              const SizedBox(height: SpacingTokens.xs),
              Text(
                widget.materialTitle,
                style: theme.textTheme.bodySmall,
                key: const ValueKey<String>('mobile-learning-session-material'),
              ),
              const SizedBox(height: SpacingTokens.md),
              if (isStudy) ...<Widget>[
                if (widget.section != null)
                  Text(
                    '${widget.section!.title} · '
                    '${t.mobileLearningMinutesValue(widget.section!.minutes)}',
                    style: theme.textTheme.bodyMedium,
                    key: const ValueKey<String>('mobile-learning-session-section'),
                  ),
                const SizedBox(height: SpacingTokens.sm),
                Text(
                  t.mobileLearningElapsed(_elapsedSeconds()),
                  key: const ValueKey<String>('mobile-learning-session-elapsed'),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: SpacingTokens.sm),
                if (_startedAt == null)
                  ElevatedButton(
                    key: const ValueKey<String>('mobile-learning-study-start'),
                    onPressed: _busy ? null : _start,
                    child: Text(t.mobileLearningStartAction),
                  )
                else
                  ElevatedButton(
                    key: const ValueKey<String>('mobile-learning-study-stop'),
                    onPressed: _busy ? null : _stop,
                    child: Text(t.mobileLearningStopAction),
                  ),
              ] else ...<Widget>[
                Text(
                  t.mobileLearningPickSectionLabel,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: SpacingTokens.xs),
                Wrap(
                  spacing: SpacingTokens.sm,
                  runSpacing: SpacingTokens.sm,
                  children: <Widget>[
                    for (final LearningSectionData section in widget.sections)
                      ChoiceChip(
                        key: ValueKey<String>(
                          'mobile-learning-backfill-section-${section.id}',
                        ),
                        label: Text(section.title),
                        selected: _sectionId == section.id,
                        onSelected: (_) => setState(() => _sectionId = section.id),
                      ),
                  ],
                ),
                const SizedBox(height: SpacingTokens.md),
                Text(t.mobileLearningDateLabel, style: theme.textTheme.bodySmall),
                const SizedBox(height: SpacingTokens.xs),
                OutlinedButton(
                  key: const ValueKey<String>('mobile-learning-backfill-date'),
                  onPressed: _busy ? null : _pickDate,
                  child: Text(_date),
                ),
                const SizedBox(height: SpacingTokens.md),
                Text(
                  t.mobileLearningMinutesLabel,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: SpacingTokens.xs),
                TextField(
                  key: const ValueKey<String>('mobile-learning-backfill-minutes'),
                  controller: _minutesController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: SpacingTokens.md),
                ElevatedButton(
                  key: const ValueKey<String>('mobile-learning-backfill-save'),
                  onPressed: _busy ? null : _saveBackfill,
                  child: Text(t.mobileLearningSaveAction),
                ),
              ],
              const SizedBox(height: SpacingTokens.md),
              if (_error != null)
                Text(
                  _error == 'minutes'
                      ? t.mobileLearningInvalidMinutes
                      : _error == 'section'
                          ? t.mobileLearningNoSections
                          : t.mobileLearningDownloadFailed(_error!),
                  key: const ValueKey<String>('mobile-learning-session-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              if (_result != null)
                Text(
                  isStudy
                      ? t.mobileLearningStudySaved(
                          t.mobileLearningMinutesValue(_writtenMinutes),
                        )
                      : t.mobileLearningBackfillDone(
                          t.mobileLearningMinutesValue(_writtenMinutes),
                        ),
                  key: const ValueKey<String>('mobile-learning-session-result'),
                  style: theme.textTheme.bodyMedium,
                ),
              if (widget.planId == null)
                Text(
                  t.mobileLearningNoPlan,
                  key: const ValueKey<String>('mobile-learning-session-noplan'),
                  style: theme.textTheme.bodySmall,
                ),
              const SizedBox(height: SpacingTokens.sm),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey<String>('mobile-learning-session-close'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: Text(t.mobileLearningClose),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
