import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import 'learning_button_style.dart';
import 'learning_study_body.dart';
import '../../theme/spacing_tokens.dart';

/// 学习页的「学习」标签页（B35 W4）。
///
/// 结构（自上而下）：
/// 1. **进度头**：资料标题 + `已学 x/y 节` + 按分节逐片着色的进度条；
///    鼠标悬停整行 ⇒ 露出「目录」按钮（点击弹全部分节列表，条目可跳转）。
/// 2. **当前节卡片**：`第 N 节` + 节标题 + 时长 + 「标记本节已学」。
/// 3. **上一节 / 下一节**：首 / 末禁用。
///
/// 所有「第几节」「已学几节」都是**派生量**：只读
/// [learningSectionProgressProvider]（W2 `watchSectionProgress` 的快照），
/// 「当前打开哪一节」只读 [learningPageControllerProvider] 的意图
/// （`sectionId == null` ⇒ 第一个未完成的节；全完成 ⇒ 最后一节）。
class LearningStudyView extends ConsumerWidget {
  /// 创建「学习」标签页。
  const LearningStudyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final LearningPageState page = ref.watch(learningPageControllerProvider);
    final List<LearningPlanData> plans =
        ref.watch(learningActivePlansProvider).asData?.value ??
        const <LearningPlanData>[];
    final List<LearningMaterialData> materials =
        ref.watch(learningMaterialsProvider(null)).asData?.value ??
        const <LearningMaterialData>[];

    return Column(
      key: const ValueKey<String>('learning-study-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: _content(context, ref, l10n, page, plans, materials),
    );
  }

  /// 内容按三种状态分流（B35 裁决 1）：
  ///  - **有分节**：进度头 + 当前节卡片 + 上一节 / 下一节；
  ///  - **有计划但无分节**：`learningStudyEmpty` 提示；
  ///  - **没有生效中计划**：进度头照出（全部未学）+ `learningStudyNoPlan` 提示句 ——
  ///    「学习」页不能退化成一块没有内容的白板。
  ///
  /// 只有资料库本身为空（连一条资料都没有）时才只剩一句提示。
  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    LearningPageState page,
    List<LearningPlanData> plans,
    List<LearningMaterialData> materials,
  ) {
    final ThemeTokens t = context.tokens;
    final LearningPlanData? plan = _resolvePlan(plans, page.planId);
    // 没有计划时也要能画进度：资料 id 走「计划 → 页面意图 → 资料库首条」回退链。
    final String materialId =
        plan?.materialId ??
        page.materialId ??
        (materials.isEmpty ? '' : materials.first.id);
    if (materialId.isEmpty) {
      return <Widget>[
        Text(
          l10n.learningStudyNoPlan,
          key: const ValueKey<String>('learning-study-no-plan'),
          style: _bodyStyle(t),
        ),
      ];
    }

    // 未知 planId（空串）W2 不抛错：仍列出该资料全部分节、`done` 全 false。
    final AsyncValue<List<LearningSectionProgress>> sectionsAsync = ref.watch(
      learningSectionProgressProvider((
        planId: plan?.id ?? page.planId ?? '',
        materialId: materialId,
      )),
    );
    if (!sectionsAsync.hasValue) {
      // 流尚未出值（内存库下极快）：不渲染骨架，避免闪一屏假内容。
      return const <Widget>[SizedBox.shrink()];
    }
    final List<LearningSectionProgress> sections = sectionsAsync.requireValue;
    if (sections.isEmpty) {
      return <Widget>[
        Text(
          l10n.learningStudyEmpty,
          key: const ValueKey<String>('learning-study-empty'),
          style: _bodyStyle(t),
        ),
        if (plan == null) ...<Widget>[
          const SizedBox(height: AppTokens.gapCard),
          Text(
            l10n.learningStudyNoPlan,
            key: const ValueKey<String>('learning-study-no-plan'),
            style: _bodyStyle(t),
          ),
        ],
      ];
    }

    final int index = _currentIndex(sections, page.sectionId);
    final int doneCount = sections
        .where((LearningSectionProgress s) => s.done)
        .length;

    final LearningMaterialData? material = _findMaterial(materials, materialId);

    return <Widget>[
      // 学习计时闸（B44 / A2）：进入本节即起表，停留超阈值自动回填一条
      // 学习记录。key 带节 id ⇒ 换节时旧闸先 dispose（补一次判定），
      // 新闸随后 initState 重新起表，天然是「每节一个计时器」。
      _LearningSessionGate(
        key: ValueKey<String>(
          'learning-session-${plan?.id ?? page.planId ?? ''}-${sections[index].sectionId}',
        ),
        planId: plan?.id ?? page.planId ?? '',
        materialId: materialId,
        sectionId: sections[index].sectionId,
        title: material?.title ?? '',
        sectionMinutes: sections[index].minutes,
      ),
      _StudyProgressHeader(
        l10n: l10n,
        materialTitle: material?.title ?? '',
        sections: sections,
        doneCount: doneCount,
        onOpenSection: (String sectionId) => ref
            .read(learningPageControllerProvider.notifier)
            .openSection(sectionId),
      ),
      if (plan == null) ...<Widget>[
        const SizedBox(height: AppTokens.gapCard),
        Text(
          l10n.learningStudyNoPlan,
          key: const ValueKey<String>('learning-study-no-plan'),
          style: _bodyStyle(t),
        ),
      ],
      const SizedBox(height: AppTokens.gapCard),
      // 当前节卡片只留「这一节是什么」；标记按钮下移到正文之后（D-36-e）。
      _StudySectionCard(l10n: l10n, section: sections[index], index: index),
      const SizedBox(height: AppTokens.gapCard),
      // 讲义正文：先读本机文件，没有就按 sourceUrl 自动下载，再不行给提示 + 重试。
      LearningStudyBody(
        material: material,
        sectionId: sections[index].sectionId,
        sectionTitle: sections[index].title,
      ),
      if (plan != null) ...<Widget>[
        const SizedBox(height: AppTokens.gapCard),
        // 「标记本节已学」只在有真计划时出现（`plan != null` 即证明 planId /
        // materialId 归属成立），异常不冒到 UI 层。
        _MarkSectionDone(
          plan: plan,
          section: sections[index],
          materialId: materialId,
          materialTitle: material?.title ?? '',
        ),
      ],
      const SizedBox(height: AppTokens.gapCard),
      Row(
        children: <Widget>[
          TextButton(
            key: const ValueKey<String>('learning-study-prev'),
            style: learningTextButtonStyle(context),
            onPressed: index > 0
                ? () => ref
                      .read(learningPageControllerProvider.notifier)
                      .openSection(sections[index - 1].sectionId)
                : null,
            child: Text(l10n.learningPreviousSection),
          ),
          const SizedBox(width: AppTokens.gapSec),
          TextButton(
            key: const ValueKey<String>('learning-study-next'),
            style: learningTextButtonStyle(context),
            onPressed: index < sections.length - 1
                ? () => ref
                      .read(learningPageControllerProvider.notifier)
                      .openSection(sections[index + 1].sectionId)
                : null,
            child: Text(l10n.learningNextSection),
          ),
        ],
      ),
    ];
  }
}

LearningPlanData? _resolvePlan(List<LearningPlanData> plans, String? planId) {
  if (planId != null) {
    for (final LearningPlanData plan in plans) {
      if (plan.id == planId) {
        return plan;
      }
    }
  }
  return plans.isEmpty ? null : plans.first;
}

/// 资料 id → 资料对象（找不到就 `null`，调用方一律按「没有资料」处理）。
LearningMaterialData? _findMaterial(
  List<LearningMaterialData> materials,
  String materialId,
) {
  for (final LearningMaterialData m in materials) {
    if (m.id == materialId) {
      return m;
    }
  }
  return null;
}

/// 当前应在第几节（0 基）。
///
/// 优先级：显式打开的节 → 第一个未完成的节 → 最后一节（全完成）。
int _currentIndex(List<LearningSectionProgress> sections, String? sectionId) {
  if (sectionId != null) {
    for (int i = 0; i < sections.length; i++) {
      if (sections[i].sectionId == sectionId) {
        return i;
      }
    }
  }
  for (int i = 0; i < sections.length; i++) {
    if (!sections[i].done) {
      return i;
    }
  }
  return sections.length - 1;
}

TextStyle _bodyStyle(ThemeTokens t) => TextStyle(
  fontFamily: AppFonts.body,
  fontFamilyFallback: AppFonts.bodyFallback,
  fontSize: AppFonts.fs12,
  height: 1.4,
  color: t.meta,
);

TextStyle _metaStyle(ThemeTokens t) => TextStyle(
  fontFamily: AppFonts.mono,
  fontFamilyFallback: AppFonts.monoFallback,
  fontSize: AppFonts.fs11,
  height: 1.4,
  color: t.meta,
);

/// 进度头：资料标题 + 进度文字 + 逐片进度条 + 悬停露出的「目录」按钮。
class _StudyProgressHeader extends StatefulWidget {
  const _StudyProgressHeader({
    required this.l10n,
    required this.materialTitle,
    required this.sections,
    required this.doneCount,
    required this.onOpenSection,
  });

  final AppLocalizations l10n;
  final String materialTitle;
  final List<LearningSectionProgress> sections;
  final int doneCount;
  final ValueChanged<String> onOpenSection;

  @override
  State<_StudyProgressHeader> createState() => _StudyProgressHeaderState();
}

class _StudyProgressHeaderState extends State<_StudyProgressHeader> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = widget.l10n;
    return MouseRegion(
      key: const ValueKey<String>('learning-study-progress-hover'),
      onEnter: (PointerEnterEvent _) => setState(() => _hovering = true),
      onExit: (PointerExitEvent _) => setState(() => _hovering = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.materialTitle,
                  key: const ValueKey<String>('learning-study-material-title'),
                  style: TextStyle(
                    fontFamily: AppFonts.body,
                    fontFamilyFallback: AppFonts.bodyFallback,
                    fontSize: AppFonts.fs14,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
              ),
              Text(
                l10n.learningMaterialProgress(
                  widget.doneCount,
                  widget.sections.length,
                ),
                key: const ValueKey<String>('learning-study-progress-text'),
                style: _metaStyle(t),
              ),
              const SizedBox(width: AppTokens.gapSec),
              // 悬停前也占位（32×32），避免进度文字随悬停左右跳动。
              SizedBox(
                width: 32,
                height: 32,
                child: _hovering
                    ? IconButton(
                        key: const ValueKey<String>('learning-study-toc-button'),
                        tooltip: l10n.learningTableOfContents,
                        icon: const Icon(Icons.list_outlined, size: 18),
                        color: t.ink2,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        onPressed: _openTableOfContents,
                      )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.sm),
          Row(
            key: const ValueKey<String>('learning-study-progress-bar'),
            children: <Widget>[
              for (int i = 0; i < widget.sections.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: i == widget.sections.length - 1 ? 0 : 2,
                    ),
                    child: Container(
                      key: ValueKey<String>(
                        'learning-study-progress-segment-'
                        '${widget.sections[i].sectionId}',
                      ),
                      height: 6,
                      // 已学 = 实墨色，未学 = 极浅分隔色（只用既有 token）。
                      color: widget.sections[i].done ? t.ink : t.hairSoft,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openTableOfContents() async {
    final AppLocalizations l10n = widget.l10n;
    final ThemeTokens t = context.tokens;
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return Dialog(
          key: const ValueKey<String>('learning-study-toc-dialog'),
          backgroundColor: t.card,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.gapCard),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l10n.learningTableOfContents,
                    style: TextStyle(
                      fontFamily: AppFonts.body,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs14,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: t.ink,
                    ),
                  ),
                  const SizedBox(height: AppTokens.gapCard),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (int i = 0; i < widget.sections.length; i++)
                            _tocEntry(dialogContext, l10n, t, i),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || picked == null) {
      return;
    }
    widget.onOpenSection(picked);
  }

  Widget _tocEntry(
    BuildContext dialogContext,
    AppLocalizations l10n,
    ThemeTokens t,
    int i,
  ) {
    final LearningSectionProgress section = widget.sections[i];
    return TextButton(
      key: ValueKey<String>('learning-study-toc-item-${section.sectionId}'),
      style: learningTextButtonStyle(dialogContext),
      onPressed: () => Navigator.of(dialogContext).pop(section.sectionId),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '${l10n.learningSectionIndex(i + 1)} · ${section.title}',
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs13,
                height: 1.4,
                color: section.done ? t.ink2 : t.ink,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.gapSec),
          Text(
            section.done
                ? l10n.learningSectionLearned
                : l10n.learningSectionNotLearned,
            key: ValueKey<String>(
              'learning-study-toc-state-${section.sectionId}',
            ),
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              fontSize: AppFonts.fs11,
              height: 1.4,
              color: section.done ? t.meta : t.faint,
            ),
          ),
        ],
      ),
    );
  }
}

/// 当前节卡片：`第 N 节` + 标题 + 时长。
///
/// B36 W1：标记按钮搬到卡片之后的 [_MarkSectionDone]，卡片只为正文做定位。
class _StudySectionCard extends StatelessWidget {
  const _StudySectionCard({
    required this.l10n,
    required this.section,
    required this.index,
  });

  final AppLocalizations l10n;
  final LearningSectionProgress section;
  final int index;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;

    return Container(
      key: const ValueKey<String>('learning-study-section'),
      padding: const EdgeInsets.all(AppTokens.gapCard),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            l10n.learningSectionIndex(index + 1),
            key: const ValueKey<String>('learning-study-section-index'),
            style: _metaStyle(t),
          ),
          const SizedBox(height: SpacingTokens.xs),
          Text(
            section.title,
            key: const ValueKey<String>('learning-study-section-title'),
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: AppFonts.fs16,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: t.ink,
            ),
          ),
          const SizedBox(height: SpacingTokens.micro),
          Text(
            l10n.learningSectionMinutes(section.minutes),
            key: const ValueKey<String>('learning-study-section-minutes'),
            style: _bodyStyle(t),
          ),
        ],
      ),
    );
  }
}

/// 「标记本节已学」/ 已学回执（B36 W1 从当前节卡片里搬出来）。
///
/// B44 / A2 起，点这个按钮同时做两件事：**先回填一条学习记录**（时间轴可见），
/// 再走原有的 `markSectionDone`（分节进度置 done）。顺序不能反 ——
/// 仓储写库都是异步的，若先置 done，视图可能先重建出「已学」回执、
/// 而回填那条还没落库，用户会以为没生效。
class _MarkSectionDone extends ConsumerWidget {
  const _MarkSectionDone({
    required this.plan,
    required this.section,
    required this.materialId,
    required this.materialTitle,
  });

  final LearningPlanData plan;
  final LearningSectionProgress section;
  final String materialId;
  final String materialTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    if (section.done) {
      return Text(
        l10n.learningSectionLearned,
        key: const ValueKey<String>('learning-study-current-learned'),
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          height: 1.4,
          color: t.ink2,
        ),
      );
    }
    final LearningRepository repo = ref.watch(learningRepositoryProvider);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const ValueKey<String>('learning-study-mark-done'),
        style: learningTextButtonStyle(context, active: true),
        onPressed: () {
          final DateTime now = ref.read(learningStudyClockProvider)();
          final LearningStudyTimer timer = ref.read(
            learningStudyTimerProvider,
          );
          // 计时起点可能不存在（直接点按钮、闸还没建）：退回「现在」，
          // 这样回填行至少是一段有意义的零长度记录。
          final DateTime startedAt =
              timer.startOf(
                planId: plan.id,
                materialId: materialId,
                sectionId: section.sectionId,
              ) ??
              now;
          unawaited(
            ref
                .read(learningBackfillWriterProvider)
                .write(
                  startedAt: startedAt,
                  at: now,
                  materialId: materialId,
                  sectionId: section.sectionId,
                  title: materialTitle,
                  sectionMinutes: section.minutes,
                ),
          );
          unawaited(
            repo.markSectionDone(
              planId: plan.id,
              sectionId: section.sectionId,
              day: ref.read(todayProvider),
            ),
          );
        },
        child: Text(l10n.learningMarkSectionLearned),
      ),
    );
  }
}

/// 学习计时闸：本节停留在屏幕上的这段时间里，负责「待够阈值 ⇒ 回填」。
///
/// 它**不渲染任何东西**（`SizedBox.shrink`）：只是一个挂在节内容里的
/// 生命周期锚点。放在视图里而不是 `LearningPageController` 里，是因为
/// 「这一节真的被打开了」只有视图解析完之后才知道（`studyNow` 只给计划 id，
/// 具体落在哪一节要等库里进度算出来），而「离开这一节」正好等于 widget
/// dispose —— AC5 要求的两处判定都由这一层自然满足。
class _LearningSessionGate extends ConsumerStatefulWidget {
  const _LearningSessionGate({
    super.key,
    required this.planId,
    required this.materialId,
    required this.sectionId,
    required this.title,
    required this.sectionMinutes,
  });

  final String planId;
  final String materialId;
  final String sectionId;
  final String title;

  /// 本节标称时长，作为回填时段的**下限**（B45 · D-45-a）。
  final int sectionMinutes;

  @override
  ConsumerState<_LearningSessionGate> createState() =>
      _LearningSessionGateState();
}

class _LearningSessionGateState extends ConsumerState<_LearningSessionGate> {
  late final DateTime Function() _clock;
  late final LearningStudyTimer _timer;
  late final LearningBackfillWriter _writer;

  Timer? _ticker;

  /// 本节已经判定过（写过或试过写）；避免每秒重复落库。
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    // 三个依赖全部在这里抓成字段：dispose 之后 widget 已失效，
    // 不能再通过 `ref` 读 provider（虽然本 state 的 ref 仍可用，
    // 但提前取好语义更清楚，也不依赖框架实现细节）。
    _clock = ref.read(learningStudyClockProvider);
    _timer = ref.read(learningStudyTimerProvider);
    _writer = ref.read(learningBackfillWriterProvider);
    // `start` 是 putIfAbsent 语义：视图重建（上游流重发、主题切换）
    // 不会把已经走过的秒数清零。
    _timer.start(
      planId: widget.planId,
      materialId: widget.materialId,
      sectionId: widget.sectionId,
      at: _clock(),
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    // 离开这一节也做一次判定（AC5）：待够时间却一直没被 tick 抓到的，
    // 在卸载时补写。
    _check();
    super.dispose();
  }

  /// 判定一次：待够且标题可用就写一行；写成功 / 写过之后不再重复。
  void _check() {
    if (_settled) {
      return;
    }
    final DateTime? startedAt = _timer.startOf(
      planId: widget.planId,
      materialId: widget.materialId,
      sectionId: widget.sectionId,
    );
    if (startedAt == null) {
      return;
    }
    final DateTime now = _clock();
    // **严格大于**阈值：正好 60 秒不算，口径写死在这里，
    // 测试与界面读的是同一个常量。
    if (now.difference(startedAt).inSeconds <=
        learningStudyBackfillThresholdSeconds) {
      return;
    }
    _settled = true;
    unawaited(
      _writer.write(
        startedAt: startedAt,
        at: now,
        materialId: widget.materialId,
        sectionId: widget.sectionId,
        title: widget.title,
        sectionMinutes: widget.sectionMinutes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}