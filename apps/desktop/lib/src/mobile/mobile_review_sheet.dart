// =============================================================================
// 移动端 · 复盘弹层（B63 W5 · A）
// =============================================================================
// 一个底部弹层承载两段（与桌面「今日」页的两块一一对应）：
//
//   ① 晨定计划（站会三段 · **只读**）：昨日亮点 / 今日优先 / 阻塞项。
//      三段内容与取舍**全部**来自 `core_data` 的 `StandupBuilder`
//      （经 `mobileStandupBriefProvider`）—— 本文件**不复刻**任何
//      「哪条算亮点 / 优先 / 阻塞」的判断，只负责渲染。
//
//   ② 晚复盘（**可写**）：学到了什么 / 做得好 / 待改进 三段，各自可独立留白，
//      落库只走 `DayLogRepository.saveReview`。
//
// 保存策略对齐桌面 `widgets/review_section.dart`：输入防抖 700 ms 自动存
// ＋ 关闭弹层时再冲一次（防止「打完字关掉全丢」）。
//
// ⚠ `controllable` / `uncontrollable` 两列的输入框在桌面上已经删掉了，但
//   `saveReview` 仍然写它们（`packages/core_data/lib/src/repositories.dart`）。
//   老库里可能填过内容 ⇒ 保存时**必须原样带回当日行的原值**，传空串会把
//   用户的历史内容静默清空。**删 UI 不等于删数据。**
//
// 纪律：不 import 桌面插件；不写死高度（`SingleChildScrollView` 兜底，
// 200% 字号不 overflow）；文案全走 l10n（桌面已有 key 优先复用，0 处硬编码
// 中文）；不写 `print(`。
// =============================================================================

import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/app_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 一条复盘的编辑字段（标题 / 占位 / 图标）。
class _ReviewField {
  const _ReviewField(this.label, this.hint, this.icon);

  final String label;
  final String hint;
  final IconData icon;
}

/// 复盘弹层（晨定计划段 + 晚复盘段）。
class MobileReviewSheet extends ConsumerStatefulWidget {
  /// 创建弹层。
  const MobileReviewSheet({super.key});

  @override
  ConsumerState<MobileReviewSheet> createState() => _MobileReviewSheetState();
}

class _MobileReviewSheetState extends ConsumerState<MobileReviewSheet> {
  /// 三段字段数（学到了什么 / 做得好 / 待改进）。
  ///
  /// 输入框控制器、`_draft` 的下标、渲染循环全都按它对齐，与文案无关。
  static const int _fieldCount = 3;

  /// 输入框控制器。
  late final List<TextEditingController> _controllers = <TextEditingController>[
    for (int index = 0; index < _fieldCount; index++) TextEditingController(),
  ];

  /// 已回填的当日日志行。
  ///
  /// 它的 `controllable` / `uncontrollable` 就是**保存时必须原样带回**的历史值。
  DayLogData? _log;

  /// 仓储实例的缓存。
  ///
  /// `dispose()` 里不能读 `ref` —— widget 卸载时 Riverpod 会抛
  /// 「Using "ref" when a widget is about to or has been unmounted is unsafe」。
  /// 所以在还活着的时候把要用的东西抓进字段，卸载时只用字段。
  DayLogRepository? _repo;

  /// 输入防抖计时器（700 ms，与桌面对齐）。
  Timer? _debounce;

  /// 三段字段（标题 / 占位 / 图标）—— 文案随语言走，故按 `l10n` 现取。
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

  /// 落库草稿。
  ///
  /// `controllable` / `uncontrollable` **取自当日行的原值**（不是常量空串）：
  /// 这两列没有输入框了，但 `saveReview` 仍然写它们 —— 传空串等于在用户
  /// 改一个字的时候把这两段历史静默清空。
  ReviewDraft get _draft => ReviewDraft(
    learning: _controllers[0].text,
    good: _controllers[1].text,
    improve: _controllers[2].text,
    controllable: _log?.controllable ?? '',
    uncontrollable: _log?.uncontrollable ?? '',
  );

  /// 把当日行已有的三段复盘回填进输入框（**不是空框**）。
  ///
  /// 只在拿到**新的一行**时回填（换行 = 换了一天），否则用户刚敲的字会被
  /// 自己这次写入触发的流回读覆盖掉。
  void _seed(DayLogData log) {
    _log = log;
    final List<String> values = <String>[log.learning, log.good, log.improve];
    for (int index = 0; index < _controllers.length; index++) {
      _controllers[index].text = values[index];
    }
  }

  /// 真正的落库动作（与「怎么拿到仓储」解耦）。
  Future<void> _persistTo(DayLogRepository repo, String logId) async {
    await repo.saveReview(logId, _draft);
  }

  /// 输入防抖 700 ms 后自动存。
  void _scheduleSave(String logId) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      final DayLogRepository? repo = _repo;
      if (repo == null) {
        return;
      }
      unawaited(_persistTo(repo, logId));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // 输入框里还没落库的内容在退出前再冲一次，避免「打完字关掉全丢」。
    final DayLogRepository? repo = _repo;
    final DayLogData? log = _log;
    if (repo != null && log != null) {
      unawaited(_persistTo(repo, log.id));
    }
    for (final TextEditingController controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<DayLogData?> dayLog = ref.watch(mobileDayLogProvider);
    final AsyncValue<StandupBrief> brief = ref.watch(mobileStandupBriefProvider);
    // 还活着的时候把仓储抓进字段，供 dispose() 使用（见 `_repo` 的注释）。
    _repo ??= ref.read(repositoriesProvider).dayLog;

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
                l10n.mobileReviewSheetTitle,
                style: theme.textTheme.titleMedium,
                key: const ValueKey<String>('mobile-review-title'),
              ),
              const SizedBox(height: SpacingTokens.md),
              _buildStandup(l10n, theme, brief),
              const SizedBox(height: SpacingTokens.loose),
              _buildReview(l10n, theme, dayLog),
            ],
          ),
        ),
      ),
    );
  }

  /// 晨定计划段（只读）。
  ///
  /// 三段条目从哪来、为什么算亮点，**全部**由 `StandupBuilder` 决定；
  /// 这里只渲染 `StandupBrief`。
  Widget _buildStandup(
    AppLocalizations l10n,
    ThemeData theme,
    AsyncValue<StandupBrief> brief,
  ) {
    return brief.when(
      loading: () => const LinearProgressIndicator(),
      error: (Object error, StackTrace stack) => Text(
        '$error',
        style: TextStyle(color: theme.colorScheme.error),
      ),
      data: (StandupBrief data) {
        if (data.isEmpty) {
          return Text(l10n.todayStandupEmpty, style: theme.textTheme.bodySmall);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.todayStandupTitle,
              style: theme.textTheme.titleSmall,
              key: const ValueKey<String>('mobile-review-standup-title'),
            ),
            const SizedBox(height: SpacingTokens.fine),
            _StandupBlock(
              l10n: l10n,
              label: l10n.todayStandupYesterday,
              icon: Icons.emoji_events_outlined,
              entries: data.yesterdayHighlights,
              emptyHint: l10n.todayStandupYesterdayEmpty,
            ),
            const SizedBox(height: SpacingTokens.snug),
            _StandupBlock(
              l10n: l10n,
              label: l10n.todayStandupToday,
              icon: Icons.playlist_add_check,
              entries: data.todayPriorities,
              emptyHint: l10n.todayStandupTodayEmpty,
            ),
            const SizedBox(height: SpacingTokens.snug),
            _StandupBlock(
              l10n: l10n,
              label: l10n.todayStandupBlockers,
              icon: Icons.report_problem_outlined,
              entries: data.blockers,
              emptyHint: l10n.todayStandupBlockersEmpty,
            ),
          ],
        );
      },
    );
  }

  /// 晚复盘段（可写）。
  ///
  /// 三段**各自可独立留白** —— 任一段为空都不影响其余段落落库，因为
  /// `saveReview` 写的是整份 `ReviewDraft`，空段就是空段。
  Widget _buildReview(
    AppLocalizations l10n,
    ThemeData theme,
    AsyncValue<DayLogData?> dayLog,
  ) {
    return dayLog.when(
      loading: () => const LinearProgressIndicator(),
      error: (Object error, StackTrace stack) => Text(
        '$error',
        style: TextStyle(color: theme.colorScheme.error),
      ),
      data: (DayLogData? log) {
        if (log == null) {
          return Text(l10n.domainDayLogNotStarted);
        }
        // 回填：把当日行已有的三段复盘读进输入框（不是空框）。
        if (_log?.id != log.id) {
          _seed(log);
        }
        final List<_ReviewField> fields = _fields(l10n);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              l10n.domainReviewLabel,
              style: theme.textTheme.titleSmall,
              key: const ValueKey<String>('mobile-review-write-title'),
            ),
            const SizedBox(height: SpacingTokens.fine),
            for (int index = 0; index < fields.length; index++)
              Padding(
                padding: const EdgeInsets.only(bottom: SpacingTokens.snug),
                child: TextField(
                  key: ValueKey<String>('mobile-review-field-$index'),
                  controller: _controllers[index],
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (String _) => _scheduleSave(log.id),
                  decoration: InputDecoration(
                    labelText: fields[index].label,
                    hintText: fields[index].hint,
                    prefixIcon: Icon(fields[index].icon, size: 18),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 站会三段中的一段（只读渲染）。
class _StandupBlock extends StatelessWidget {
  const _StandupBlock({
    required this.l10n,
    required this.label,
    required this.icon,
    required this.entries,
    required this.emptyHint,
  });

  final AppLocalizations l10n;
  final String label;
  final IconData icon;
  final List<StandupEntry> entries;
  final String emptyHint;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                l10n.todayStandupSectionCount(label, entries.length),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: SpacingTokens.loose, top: SpacingTokens.micro),
            child: Text(
              emptyHint,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final StandupEntry entry in entries)
            Padding(
              padding: const EdgeInsets.only(left: SpacingTokens.xs, top: SpacingTokens.microTight),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: SpacingTokens.xs),
                    child: Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(entry.title, style: theme.textTheme.bodyMedium),
                        if (_standupNoteText(entry, l10n).isNotEmpty)
                          Text(
                            _standupNoteText(entry, l10n),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_tagOf(entry, l10n) != null)
                    Padding(
                      padding: const EdgeInsets.only(left: SpacingTokens.fine),
                      child: _MiniTag(text: _tagOf(entry, l10n)!),
                    ),
                ],
              ),
            ),
      ],
    );
  }

  /// 行尾小标签：象限走 l10n 短名（`domain-quadrant-q{1..4}-short-label`）；
  /// 没有象限时退到 ABC 的**字母**（`A` / `B` / `C` 本身与语言无关，
  /// 不引入包层的中文兜底文案）。
  static String? _tagOf(StandupEntry entry, AppLocalizations l10n) {
    final Quadrant? quadrant = entry.quadrant;
    if (quadrant != null) {
      return switch (quadrant) {
        Quadrant.q1 => l10n.quadrantQ1ShortLabel,
        Quadrant.q2 => l10n.quadrantQ2ShortLabel,
        Quadrant.q3 => l10n.quadrantQ3ShortLabel,
        Quadrant.q4 => l10n.quadrantQ4ShortLabel,
      };
    }
    return entry.priorityAbc?.code;
  }

  /// 站会条目第二行的说明文案（B87 W5，与桌面 `standup_section.dart` 同口径）。
  ///
  /// 移动端不 import 桌面插件，故此处保留一份同义实现；两处的输入都只是
  /// `StandupEntry` 的事实字段，不会各自漂移出不同文案。
  static String _standupNoteText(StandupEntry entry, AppLocalizations l10n) {
    if (entry.carriedOverDays > 0) {
      return l10n.deferredDays(entry.carriedOverDays);
    }
    if (entry.source == StandupSource.carriedOver &&
        entry.note.trim().isEmpty) {
      return l10n.todayStandupNotClosed;
    }
    return entry.note;
  }
}

/// 行尾小标签。
class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.fine, vertical: SpacingTokens.hairline),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontSize: AppFonts.fs12,
        ),
      ),
    );
  }
}
