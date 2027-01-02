// =============================================================================
// 移动端 · 新建学习资料 / 分节 / 计划（B63 W4 · A6）
// =============================================================================
// 为什么必须有它：控制器盘上回读坐实「手机上**没有任何途径产生学习数据**」——
// W3 学习页整页无写入口、PC⇄手机同步（B64）尚未开工 ⇒ 只做阅读器（A5），
// 真机上仍然无材料可读。本表单是 A5/A6 的依赖项。
//
// 写路径只用 `LearningRepository` 的既有公开方法（brief §1 A6 点名的四个）：
//   `upsertCategory` → `upsertMaterial` → `replaceSections` → `createPlan`。
// **不新增数据模型、不自造 SQL**。
//
// 为什么**不**调 `ensureWeek`（桌面 `add_learning_plan_dialog.dart` 调了）：
// `ensureWeek` 的既有语义是「该资料的分节**全部被排课消费** ⇒ 计划置 `done`」，
// 而学习页的计划列表只列 `status = 'active'` 的计划（`learningActivePlansProvider`）
// ⇒ 手机上刚建的计划会当场从学习页消失，**分节弹层（开始学习 / 收藏 / 下载 /
// 阅读器）也就再也点不到**（移动端没有桌面的「资料」模块做第二个入口）。
// 所以本表单**只建不排**：计划保持 `active`，日程行由「开始学习 / 回填」写库时
// 用 `markSectionDone` 落（同一条真源，见 `docs\b63-w4-report.md` §4 / §6）。
//
// 「来源 URL」落在哪一列：`LearningRepository.upsertMaterial` **没有**
// `sourceUrl` 参数（只有 `source` / `summary`），而 brief §2 要求「写路径必须走
// core_data 的既有仓储方法」⇒ URL 写进 `source` 那一列。移动端下载服务
// `mobileLearningSourceUri` 优先读 `source_url`、读不到再读 `source`，
// 所以下载链路照常可用（代价见 `docs\b63-w4-report.md` §4 / §6）。
//
// 纪律：不 import 桌面插件；不写死高度（`SingleChildScrollView` 兜底）；
// 文案全走 `mobile_strings.dart`；不写 `print(`。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learning_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../widgets/time_field.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 一行分节草稿（自带输入框控制器）。
class _DraftSection {
  _DraftSection({String title = '', String minutes = '15'})
      : titleController = TextEditingController(text: title),
        minutesController = TextEditingController(text: minutes);

  final TextEditingController titleController;
  final TextEditingController minutesController;

  void dispose() {
    titleController.dispose();
    minutesController.dispose();
  }
}

/// 新建资料弹层（资料 + 分节 + 计划一次建齐）。
class MobileLearningMaterialSheet extends ConsumerStatefulWidget {
  /// 创建弹层。
  const MobileLearningMaterialSheet({super.key});

  @override
  ConsumerState<MobileLearningMaterialSheet> createState() =>
      _MobileLearningMaterialSheetState();
}

class _MobileLearningMaterialSheetState
    extends ConsumerState<MobileLearningMaterialSheet> {
  final TextEditingController _categoryController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _dailyController =
      TextEditingController(text: '30');
  final List<_DraftSection> _sections = <_DraftSection>[
    _DraftSection(title: '第 1 节'),
    _DraftSection(title: '第 2 节'),
  ];
  final Set<int> _weekdays = <int>{1, 2, 3, 4, 5, 6, 7};
  String _startDay = '';
  String? _error;
  bool _busy = false;

  /// 提醒时刻（当天第几分钟，B90 · D-4）；null = 留空 ⇒ 不提醒。
  ///
  /// B93-W2（B2）：改由共用控件 [TimeField] 产出，不再手填 `HH:mm`
  /// —— 于是没有「格式非法」这一态，只剩「有没有值」。
  int? _remindMinute;

  /// 两个提醒通道的勾选态（默认都关 ⇒ 行为与今天完全一致）。
  bool _notifyPc = false;
  bool _notifyMobile = false;

  @override
  void initState() {
    super.initState();
    _startDay = ref.read(todayProvider);
    _fillDefaultCategory();
  }

  @override
  void dispose() {
    _categoryController.dispose();
    _titleController.dispose();
    _urlController.dispose();
    _dailyController.dispose();
    for (final _DraftSection section in _sections) {
      section.dispose();
    }
    super.dispose();
  }

  /// 没有分类时先建一个默认分类（表单里分类名可改）。
  Future<void> _fillDefaultCategory() async {
    final List<LearningCategoryData> categories = await ref
        .read(learningRepositoryProvider)
        .watchCategories()
        .first;
    if (categories.isEmpty) {
      return;
    }
    if (!mounted || _categoryController.text.trim().isNotEmpty) {
      return;
    }
    _categoryController.text = categories.first.name;
  }

  void _addSection() {
    setState(() {
      _sections.add(_DraftSection(title: '第 ${_sections.length + 1} 节'));
    });
  }

  void _removeSection(int index) {
    if (_sections.length <= 1) {
      return;
    }
    setState(() {
      final _DraftSection removed = _sections.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _pickStartDay() async {
    final DateTime today = DateTime.parse(ref.read(todayProvider));
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_startDay) ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() => _startDay = learningIsoDate(picked));
  }

  Future<void> _save() async {
    final String categoryName = _categoryController.text.trim();
    final String title = _titleController.text.trim();
    final String url = _urlController.text.trim();
    if (categoryName.isEmpty || title.isEmpty) {
      setState(() => _error = 'required');
      return;
    }
    if (url.isNotEmpty) {
      final Uri? parsed = Uri.tryParse(url);
      if (parsed == null ||
          (parsed.scheme != 'http' && parsed.scheme != 'https')) {
        setState(() => _error = 'url');
        return;
      }
    }
    final int dailyMinutes = int.tryParse(_dailyController.text.trim()) ?? 0;
    if (dailyMinutes <= 0) {
      setState(() => _error = 'minutes');
      return;
    }
    if (_weekdays.isEmpty) {
      setState(() => _error = 'weekdays');
      return;
    }
    final int? remindMinute = _remindMinute;
    final List<LearningSectionDraft> drafts = <LearningSectionDraft>[];
    for (final _DraftSection section in _sections) {
      final String sectionTitle = section.titleController.text.trim();
      final int minutes = int.tryParse(section.minutesController.text.trim()) ?? 0;
      if (sectionTitle.isEmpty || minutes <= 0) {
        setState(() => _error = 'minutes');
        return;
      }
      drafts.add(
        LearningSectionDraft(title: sectionTitle, minutes: minutes),
      );
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final LearningRepository repository = ref.read(learningRepositoryProvider);
      // 分类：同名复用，不新建重复分类。
      String? categoryId;
      final List<LearningCategoryData> categories =
          await repository.watchCategories().first;
      for (final LearningCategoryData category in categories) {
        if (category.name == categoryName) {
          categoryId = category.id;
          break;
        }
      }
      categoryId ??= await repository.upsertCategory(name: categoryName);
      final String materialId = await repository.upsertMaterial(
        categoryId: categoryId,
        title: title,
        // 「来源 URL」落 `source` 列（`upsertMaterial` 没有 `sourceUrl` 参数）。
        source: url.isEmpty ? null : url,
      );
      await repository.replaceSections(materialId, drafts);
      int weekdayMask = 0;
      for (final int weekday in _weekdays) {
        weekdayMask |= 1 << (weekday - 1);
      }
      await repository.createPlan(
        materialId: materialId,
        weekdayMask: weekdayMask,
        dailyMinutes: dailyMinutes,
        startDay: _startDay,
        // B90（D-4）：时刻留空 ⇒ 不提醒，与今天一致；没时刻就没有锚点，
        // 两个通道强制为关，不把勾选带出去。
        remindMinute: remindMinute,
        notifyPc: remindMinute != null && _notifyPc,
        notifyMobile: remindMinute != null && _notifyMobile,
      );
      // **不**排本周日程（`ensureWeek` 会把「分节全被排课消费」的计划置 `done`，
      // 学习页只列 `active` 计划 ⇒ 刚建的计划会当场从学习页消失）——理由见文件头。
      if (mounted) {
        Navigator.of(context).pop(title);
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

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);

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
                t.mobileLearningNewMaterial,
                style: theme.textTheme.titleMedium,
                key: const ValueKey<String>('mobile-learning-material-titlebar'),
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningCategoryLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              TextField(
                key: const ValueKey<String>('mobile-learning-material-category'),
                controller: _categoryController,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningMaterialTitleLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              TextField(
                key: const ValueKey<String>('mobile-learning-material-name'),
                controller: _titleController,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningSourceUrlLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              TextField(
                key: const ValueKey<String>('mobile-learning-material-url'),
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningSectionsLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              for (int i = 0; i < _sections.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: SpacingTokens.sm),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: ValueKey<String>(
                            'mobile-learning-material-section-title-$i',
                          ),
                          controller: _sections[i].titleController,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            isDense: true,
                            labelText: t.mobileLearningSectionTitleLabel,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 88,
                        child: TextField(
                          key: ValueKey<String>(
                            'mobile-learning-material-section-minutes-$i',
                          ),
                          controller: _sections[i].minutesController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            isDense: true,
                            labelText: t.mobileLearningMinutesLabel,
                          ),
                        ),
                      ),
                      IconButton(
                        key: ValueKey<String>(
                          'mobile-learning-material-section-remove-$i',
                        ),
                        icon: const Icon(Icons.remove_circle_outline),
                        tooltip: t.mobileLearningRemoveSectionAction,
                        onPressed: _sections.length <= 1 ? null : () => _removeSection(i),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey<String>('mobile-learning-material-add-section'),
                  onPressed: _addSection,
                  child: Text(t.mobileLearningAddSectionAction),
                ),
              ),
              const SizedBox(height: SpacingTokens.sm),
              Text(
                t.mobileLearningDailyMinutesLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              TextField(
                key: const ValueKey<String>('mobile-learning-material-daily'),
                controller: _dailyController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningWeekdaysLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              Wrap(
                spacing: SpacingTokens.fine,
                runSpacing: SpacingTokens.fine,
                children: <Widget>[
                  for (int weekday = 1; weekday <= 7; weekday++)
                    FilterChip(
                      key: ValueKey<String>(
                        'mobile-learning-material-weekday-$weekday',
                      ),
                      label: Text(t.mobileWeekdayShort(weekday)),
                      selected: _weekdays.contains(weekday),
                      onSelected: (bool selected) {
                        setState(() {
                          if (selected) {
                            _weekdays.add(weekday);
                          } else {
                            _weekdays.remove(weekday);
                          }
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: SpacingTokens.md),
              Text(
                t.mobileLearningStartDateLabel,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: SpacingTokens.xs),
              OutlinedButton(
                key: const ValueKey<String>('mobile-learning-material-startday'),
                onPressed: _pickStartDay,
                child: Text(_startDay),
              ),
              const SizedBox(height: SpacingTokens.md),
              // B93-W2（B2）：手填 `HH:mm` 换成小时/分下拉。
              TimeField(
                minuteOfDay: _remindMinute,
                onChanged: (int? value) =>
                    setState(() => _remindMinute = value),
              ),
              const SizedBox(height: SpacingTokens.sm),
              CheckboxListTile(
                key: const ValueKey<String>('mobile-learning-notify-pc'),
                value: _remindMinute != null && _notifyPc,
                onChanged: _remindMinute == null
                    ? null
                    : (bool? value) => setState(() => _notifyPc = value ?? false),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(t.commonReminderPc),
              ),
              CheckboxListTile(
                key: const ValueKey<String>('mobile-learning-notify-mobile'),
                value: _remindMinute != null && _notifyMobile,
                onChanged: _remindMinute == null
                    ? null
                    : (bool? value) =>
                          setState(() => _notifyMobile = value ?? false),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(t.commonReminderMobile),
              ),
              if (_remindMinute == null) ...[
                const SizedBox(height: SpacingTokens.micro),
                Text(
                  t.commonReminderNoStartTime,
                  key: const ValueKey<String>('mobile-learning-notify-hint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: SpacingTokens.md),
              if (_error != null)
                Text(
                  _error == 'required'
                      ? t.mobileLearningRequiredField
                      : _error == 'url'
                          ? t.mobileLearningInvalidUrl
                          : _error == 'minutes'
                              ? t.mobileLearningInvalidMinutes
                              : _error == 'remindAt'
                              ? t.dialogRecurringTimeInvalid
                              : t.mobileLearningDownloadFailed(_error!),
                  key: const ValueKey<String>('mobile-learning-material-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              Row(
                children: <Widget>[
                  Expanded(
                    child: ElevatedButton(
                      key: const ValueKey<String>('mobile-learning-material-save'),
                      onPressed: _busy ? null : _save,
                      child: Text(t.mobileLearningSaveAction),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      key: const ValueKey<String>('mobile-learning-material-cancel'),
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(t.mobileLearningCancelAction),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
