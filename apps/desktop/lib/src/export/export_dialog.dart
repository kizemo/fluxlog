import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_paths.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/spacing_tokens.dart';
import 'export_models.dart';
import 'export_service.dart';

/// 打开「导出记录为文档」对话框。
Future<void> showExportRecordsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => const ExportRecordsDialog(),
  );
}

/// 从 l10n 拼出导出文案表。
ExportLabels exportLabelsFromLocalizations(AppLocalizations t) {
  return ExportLabels(
    documentTitle: t.exportDialogTitle,
    rangeLabel: t.exportDateRange,
    journalHeading: t.exportCategoryJournal,
    planHeading: t.exportCategoryPlan,
    habitHeading: t.exportCategoryHabit,
    todoHeading: t.exportCategoryTodo,
    projectHeading: t.exportCategoryProject,
    goalHeading: t.exportCategoryGoal,
    fieldLearn: t.todayReviewFieldLearn,
    fieldGood: t.todayReviewFieldGood,
    fieldImprove: t.todayReviewFieldImprove,
    fieldControllable: t.exportFieldControllable,
    fieldUncontrollable: t.exportFieldUncontrollable,
    fieldNextAction: t.exportFieldNextAction,
    fieldDetail: t.exportFieldDetail,
    fieldResult: t.exportFieldResult,
    fieldNote: t.exportFieldNote,
    fieldStatus: t.exportFieldStatus,
    fieldValue: t.exportFieldValue,
    statusLabels: <String, String>{
      'pending': t.exportStatusPending,
      'done': t.exportStatusDone,
      'cancelled': t.exportStatusCancelled,
      'deferred': t.exportStatusDeferred,
      'open': t.exportStatusOpen,
      'archived': t.exportStatusArchived,
      'skip': t.exportStatusSkipped,
      'failed': t.exportStatusFailed,
      'active': t.exportStatusActive,
      'paused': t.exportStatusPaused,
      'draft': t.exportStatusDraft,
    },
    milestoneUnscheduled: t.exportMilestoneUnscheduled,
    milestoneOpenParen: t.exportMilestoneOpenParen,
    milestoneCloseParen: t.exportMilestoneCloseParen,
    milestoneSeparator: t.exportMilestoneSeparator,
  );
}

/// 导出对话框：内容类别多选 + 时间范围 + 格式。
class ExportRecordsDialog extends ConsumerStatefulWidget {
  /// 创建导出对话框。
  const ExportRecordsDialog({super.key});

  @override
  ConsumerState<ExportRecordsDialog> createState() =>
      _ExportRecordsDialogState();
}

class _ExportRecordsDialogState extends ConsumerState<ExportRecordsDialog> {
  /// 勾选的类别（默认勾三类：日志 / 计划项 / 习惯打卡）。
  final Set<ExportCategory> _categories = <ExportCategory>{
    ExportCategory.journal,
    ExportCategory.plan,
    ExportCategory.habit,
  };

  /// 选中的格式。
  ExportFormat _format = ExportFormat.markdown;

  /// 起始日期（null ⇒ 用启用日期）。
  String? _startDate;

  /// 结束日期（null ⇒ 用今天）。
  String? _endDate;

  /// 是否正在导出。
  bool _busy = false;

  /// 状态行（成功 / 失败提示）。
  String? _status;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = AppLocalizations.of(context);
    final AsyncValue<String> enableDate = ref.watch(enableDateProvider);
    final String today = ref.watch(todayProvider);
    final String start = _startDate ?? _enableDateOrToday(enableDate, today);
    final String end = _endDate ?? today;
    return AlertDialog(
      title: Text(t.exportDialogTitle),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(t.exportContentCategories),
              const SizedBox(height: SpacingTokens.fine),
              Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _categoryChip(t, ExportCategory.journal, t.exportCategoryJournal),
                  _categoryChip(t, ExportCategory.plan, t.exportCategoryPlan),
                  _categoryChip(t, ExportCategory.habit, t.exportCategoryHabit),
                  _categoryChip(t, ExportCategory.todo, t.exportCategoryTodo),
                  _categoryChip(t, ExportCategory.project, t.exportCategoryProject),
                  _categoryChip(t, ExportCategory.goal, t.exportCategoryGoal),
                ],
              ),
              const SizedBox(height: SpacingTokens.snugWide),
              Text(t.exportDateRange),
              const SizedBox(height: SpacingTokens.fine),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('export-dialog-start-date'),
                      onPressed: () => _pickStartDate(context, start),
                      child: Text('${t.exportStartDate}: $start'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('export-dialog-end-date'),
                      onPressed: () => _pickEndDate(context, end),
                      child: Text('${t.exportEndDate}: $end'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SpacingTokens.snugWide),
              Text(t.exportFormat),
              const SizedBox(height: SpacingTokens.fine),
              Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _formatChip(t, ExportFormat.markdown, t.exportFormatMarkdown),
                  _formatChip(t, ExportFormat.word, t.exportFormatWord),
                  _formatChip(t, ExportFormat.pdf, t.exportFormatPdf),
                ],
              ),
              if (_status != null) ...<Widget>[
                const SizedBox(height: SpacingTokens.snugWide),
                Text(
                  _status!,
                  key: const ValueKey<String>('export-dialog-status'),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('export-dialog-run'),
          onPressed: _busy ? null : _run,
          child: Text(t.exportRun),
        ),
      ],
    );
  }

  /// 类别多选芯片。
  Widget _categoryChip(
    AppLocalizations t,
    ExportCategory category,
    String label,
  ) {
    return FilterChip(
      key: ValueKey<String>('export-dialog-category-${category.name}'),
      label: Text(label),
      selected: _categories.contains(category),
      onSelected: (bool selected) {
        setState(() {
          if (selected) {
            _categories.add(category);
          } else {
            _categories.remove(category);
          }
        });
      },
    );
  }

  /// 格式单选芯片。
  Widget _formatChip(AppLocalizations t, ExportFormat format, String label) {
    return ChoiceChip(
      key: ValueKey<String>('export-dialog-format-${format.name}'),
      label: Text(label),
      selected: _format == format,
      onSelected: (bool selected) {
        if (selected) {
          setState(() {
            _format = format;
          });
        }
      },
    );
  }

  /// 启用日期（未算出来时退回今天）。
  String _enableDateOrToday(AsyncValue<String> value, String today) {
    return value.when(
      data: (String date) => date,
      error: (Object error, StackTrace stackTrace) => today,
      loading: () => today,
    );
  }

  /// 选起始日期。
  Future<void> _pickStartDate(BuildContext context, String current) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _parseDay(current),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _startDate = _formatDay(picked);
    });
  }

  /// 选结束日期。
  Future<void> _pickEndDate(BuildContext context, String current) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _parseDay(current),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _endDate = _formatDay(picked);
    });
  }

  /// 执行导出。
  Future<void> _run() async {
    final AppLocalizations t = AppLocalizations.of(context);
    if (_categories.isEmpty) {
      setState(() {
        _status = t.exportNoCategory;
      });
      return;
    }
    final AsyncValue<String> enableDate = ref.read(enableDateProvider);
    final String today = ref.read(todayProvider);
    final String start = _startDate ?? _enableDateOrToday(enableDate, today);
    final ExportOptions options = ExportOptions(
      format: _format,
      categories: Set<ExportCategory>.of(_categories),
      startDate: _startDate,
      endDate: _endDate,
    );
    final ExportService service = ExportService(
      repositories: ref.read(repositoriesProvider),
      defaultStartDate: start,
      todayDate: today,
      pathPicker: _pickSavePath,
      fallbackDirectoryResolver: _resolveFallbackDirectory,
      directoryOpener: _openDirectory,
    );
    setState(() {
      _busy = true;
      _status = null;
    });
    ExportResult result;
    try {
      result = await service.export(options, exportLabelsFromLocalizations(t));
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = '${t.exportFailed}: $error';
      });
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _status = result.success
          ? '${t.exportDone} · ${t.exportSavedTo}: ${result.path}'
          : '${t.exportFailed}: ${result.message ?? ''}';
    });
  }

  /// 「另存为」对话框；不可用 / 用户取消 ⇒ 返回 null（走退路）。
  Future<String?> _pickSavePath(String suggestedName) async {
    try {
      final FileSaveLocation? location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: <XTypeGroup>[_typeGroup(_format)],
      );
      return location?.path;
    } on Object {
      return null;
    }
  }

  /// 格式对应的保存类型组（对外可见文本一律英文）。
  XTypeGroup _typeGroup(ExportFormat format) {
    switch (format) {
      case ExportFormat.markdown:
        return const XTypeGroup(
          label: 'Markdown',
          extensions: <String>['md'],
        );
      case ExportFormat.word:
        return const XTypeGroup(
          label: 'Word',
          extensions: <String>['docx'],
        );
      case ExportFormat.pdf:
        return const XTypeGroup(label: 'PDF', extensions: <String>['pdf']);
    }
  }

  /// 退路目录 = 应用数据目录（`exports` 子目录由服务层拼）。
  Future<Directory?> _resolveFallbackDirectory() async {
    try {
      final DataDirResolution resolution = await resolveDataDirectory(
        explicitDir: dataDirOverrideFromArgs(const <String>[]),
        dbFileName: kDbFileName,
      );
      return resolution.dir;
    } on Object {
      return null;
    }
  }

  /// 打开导出目录（Windows 走 `explorer`）。
  Future<void> _openDirectory(String path) async {
    await Process.start('explorer', <String>[path]);
  }

  /// `'YYYY-MM-DD'` → `DateTime`（解析失败退回今天）。
  DateTime _parseDay(String raw) {
    return DateTime.tryParse(raw) ?? DateTime.now();
  }

  /// `DateTime` → `'YYYY-MM-DD'`。
  String _formatDay(DateTime value) {
    final String month = value.month.toString().padLeft(2, '0');
    final String day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }
}
