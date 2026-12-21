import 'dart:convert';
import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:path/path.dart' as p;

import '../data/goal_store.dart';
import '../data/project_store.dart';
import 'export_docx.dart';
import 'export_markdown.dart';
import 'export_models.dart';
import 'export_pdf.dart';

/// 退路目录名（写进应用数据目录下的这个子目录）。
const String kExportsDirName = 'exports';

/// 导出结果的去向。
enum ExportDestination {
  /// 用户在「另存为」对话框里选了路径（D3 的首选路径）。
  picked,

  /// 退路：写进应用数据目录下的 `exports` 子目录。
  fallbackDirectory,
}

/// 一次导出的结果。
class ExportResult {
  /// 构造导出结果。
  const ExportResult({
    required this.success,
    required this.byteCount,
    this.path,
    this.destination,
    this.message,
  });

  /// 是否成功落盘。
  final bool success;

  /// 落盘字节数（失败时是已生成但没写出去的字节数）。
  final int byteCount;

  /// 落盘绝对路径（失败时为 null）。
  final String? path;

  /// 落盘去向（失败时为 null）。
  final ExportDestination? destination;

  /// 失败原因（只进状态行 / 日志，不进文档正文）。
  final String? message;
}

/// 「另存为」路径选择器。
///
/// 返回 `null` 表示用户取消、或平台不支持 ⇒ 调用方走退路。
typedef ExportPathPicker = Future<String?> Function(String suggestedFileName);

/// 退路目录解析器（返回应用数据目录；返回 null 表示没有退路）。
typedef ExportFallbackDirectoryResolver = Future<Directory?> Function();

/// 打开目录（Windows 走 `explorer`）。
typedef ExportDirectoryOpener = Future<void> Function(String path);

/// 导出服务：把库里的记录组装成文档并落盘。
class ExportService {
  /// 构造导出服务。
  ExportService({
    required this.repositories,
    required this.defaultStartDate,
    required this.todayDate,
    this.pathPicker,
    this.fallbackDirectoryResolver,
    this.directoryOpener,
  });

  /// 仓储（读日志 / 计划项 / 习惯打卡 / 待办）。
  final FluxLogRepositories repositories;

  /// 默认起始日期 = **启用日期**（D1）。
  final String defaultStartDate;

  /// 默认结束日期 = 今天。
  final String todayDate;

  /// 「另存为」路径选择器（为 null ⇒ 直接走退路）。
  final ExportPathPicker? pathPicker;

  /// 退路目录解析器（为 null ⇒ 无退路，导出直接失败）。
  final ExportFallbackDirectoryResolver? fallbackDirectoryResolver;

  /// 打开导出目录（为 null ⇒ 落盘后不打开）。
  final ExportDirectoryOpener? directoryOpener;

  /// 生效的起始日期（选项没给就用启用日期）。
  String resolveStartDate(ExportOptions options) =>
      options.startDate ?? defaultStartDate;

  /// 生效的结束日期（选项没给就用今天）。
  String resolveEndDate(ExportOptions options) => options.endDate ?? todayDate;

  /// 按选项组装导出文档（格式无关的中间表示）。
  ///
  /// 判据落点：B4（区间过滤）、B5（类别多选）、B6（默认起点 = 启用日期）
  /// 都只需在这里各断言一次。
  Future<ExportDocument> buildDocument(
    ExportOptions options,
    ExportLabels labels,
  ) async {
    final String start = resolveStartDate(options);
    final String end = resolveEndDate(options);
    final List<ExportSection> sections = <ExportSection>[];
    if (options.categories.contains(ExportCategory.journal)) {
      sections.add(await _journalSection(start, end, labels));
    }
    if (options.categories.contains(ExportCategory.plan)) {
      sections.add(await _planSection(start, end, labels));
    }
    if (options.categories.contains(ExportCategory.habit)) {
      sections.add(await _habitSection(start, end, labels));
    }
    if (options.categories.contains(ExportCategory.todo)) {
      sections.add(await _todoSection(start, end, labels));
    }
    if (options.categories.contains(ExportCategory.project)) {
      sections.add(await _projectSection(start, end, labels));
    }
    if (options.categories.contains(ExportCategory.goal)) {
      sections.add(await _goalSection(start, end, labels));
    }
    return ExportDocument(
      title: labels.documentTitle,
      rangeLabel: labels.rangeLabel,
      rangeStart: start,
      rangeEnd: end,
      sections: sections,
    );
  }

  /// 生成并落盘；返回结果。
  Future<ExportResult> export(
    ExportOptions options,
    ExportLabels labels,
  ) async {
    if (options.categories.isEmpty) {
      return const ExportResult(
        success: false,
        byteCount: 0,
        message: 'no category selected',
      );
    }
    final ExportDocument document = await buildDocument(options, labels);
    final List<int> bytes = await renderDocument(document, options.format);
    final String fileName = suggestedFileName(document, options.format);

    final ExportPathPicker? picker = pathPicker;
    String? target = picker == null ? null : await picker(fileName);
    ExportDestination destination = ExportDestination.picked;
    if (target == null || target.isEmpty) {
      final ExportFallbackDirectoryResolver? resolver =
          fallbackDirectoryResolver;
      final Directory? root = resolver == null ? null : await resolver();
      if (root == null) {
        return ExportResult(
          success: false,
          byteCount: bytes.length,
          message: 'no destination',
        );
      }
      final Directory exportsDir = Directory(p.join(root.path, kExportsDirName));
      await exportsDir.create(recursive: true);
      target = p.join(exportsDir.path, fileName);
      destination = ExportDestination.fallbackDirectory;
    }

    final File file = File(target);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    if (destination == ExportDestination.fallbackDirectory) {
      final ExportDirectoryOpener? opener = directoryOpener;
      if (opener != null) {
        await opener(file.parent.path);
      }
    }
    return ExportResult(
      success: true,
      byteCount: bytes.length,
      path: file.path,
      destination: destination,
    );
  }

  /// 按格式渲染文档字节。
  Future<List<int>> renderDocument(
    ExportDocument document,
    ExportFormat format,
  ) async =>
      switch (format) {
        ExportFormat.markdown => utf8.encode(buildExportMarkdown(document)),
        ExportFormat.word => buildExportDocx(document),
        ExportFormat.pdf => (await buildExportPdf(document)).bytes,
      };

  /// 日志分区。
  Future<ExportSection> _journalSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final List<ExportEntry> entries = <ExportEntry>[];
    final rows = await repositories.dayLog.listRange(start, end);
    for (final row in rows) {
      final List<ExportField> fields = <ExportField>[];
      _putField(fields, labels.fieldLearn, row.learning);
      _putField(fields, labels.fieldGood, row.good);
      _putField(fields, labels.fieldImprove, row.improve);
      _putField(fields, labels.fieldControllable, row.controllable);
      _putField(fields, labels.fieldUncontrollable, row.uncontrollable);
      _putField(fields, labels.fieldNextAction, row.nextAction);
      _putField(fields, labels.fieldNote, row.moodNote);
      if (fields.isEmpty) {
        // 空日志行（只有日期、正文全空）不进导出正文。
        continue;
      }
      entries.add(ExportEntry(date: row.date, headline: '', fields: fields));
    }
    return ExportSection(heading: labels.journalHeading, entries: entries);
  }

  /// 计划项分区。
  Future<ExportSection> _planSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final List<ExportEntry> entries = <ExportEntry>[];
    final rows = await repositories.planItem.listRange(start, end);
    for (final row in rows) {
      final List<ExportField> fields = <ExportField>[];
      _putField(fields, labels.fieldStatus, _statusText(labels, row.status));
      _putField(fields, labels.fieldDetail, row.detail);
      _putField(fields, labels.fieldResult, row.resultNote);
      entries.add(
        ExportEntry(date: row.date, headline: row.title, fields: fields),
      );
    }
    return ExportSection(heading: labels.planHeading, entries: entries);
  }

  /// 习惯打卡分区。
  Future<ExportSection> _habitSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final Map<String, String> habitNames = <String, String>{};
    final habits = await repositories.habit.listAllForLookup();
    for (final habit in habits) {
      habitNames[habit.id] = habit.name;
    }
    final List<ExportEntry> entries = <ExportEntry>[];
    final checkins = await repositories.habit.listCheckinsRange(start, end);
    for (final checkin in checkins) {
      final List<ExportField> fields = <ExportField>[];
      _putField(fields, labels.fieldValue, _formatReal(checkin.value));
      _putField(fields, labels.fieldStatus, _statusText(labels, checkin.status));
      _putField(fields, labels.fieldNote, checkin.note);
      entries.add(
        ExportEntry(
          date: checkin.date,
          headline: habitNames[checkin.habitId] ?? checkin.habitId,
          fields: fields,
        ),
      );
    }
    return ExportSection(heading: labels.habitHeading, entries: entries);
  }

  /// 待办分区（只有截止日非空且落在区间内的才进正文）。
  Future<ExportSection> _todoSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final List<ExportEntry> entries = <ExportEntry>[];
    final todos = await repositories.todo.listWithDone();
    for (final todo in todos) {
      final String? due = todo.dueDate;
      if (due == null || due.trim().isEmpty) {
        continue;
      }
      if (due.compareTo(start) < 0 || due.compareTo(end) > 0) {
        continue;
      }
      final List<ExportField> fields = <ExportField>[];
      _putField(fields, labels.fieldStatus, _statusText(labels, todo.status.code));
      _putField(fields, labels.fieldDetail, todo.detail);
      entries.add(
        ExportEntry(date: due, headline: todo.title, fields: fields),
      );
    }
    return ExportSection(heading: labels.todoHeading, entries: entries);
  }

  /// 项目分区（归属日期 = 实际开始日，回落到实际结束日；两者皆空不进正文）。
  Future<ExportSection> _projectSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final List<ExportEntry> entries = <ExportEntry>[];
    final projects = await ProjectStore(repositories).listProjects();
    for (final project in projects) {
      final String? date =
          project.effectiveStartDate ?? project.effectiveEndDate;
      if (date == null || date.trim().isEmpty) {
        continue;
      }
      if (date.compareTo(start) < 0 || date.compareTo(end) > 0) {
        continue;
      }
      final List<ExportField> fields = <ExportField>[];
      _putField(fields, labels.fieldStatus, _statusText(labels, project.status));
      _putField(fields, labels.fieldDetail, project.goal);
      _putField(
        fields,
        labels.fieldNote,
        _milestonesSummary(project.milestones, labels),
      );
      entries.add(
        ExportEntry(date: date, headline: project.name, fields: fields),
      );
    }
    return ExportSection(heading: labels.projectHeading, entries: entries);
  }

  /// 目标分区（归属日期 = 周期起点的本地日历日）。
  Future<ExportSection> _goalSection(
    String start,
    String end,
    ExportLabels labels,
  ) async {
    final List<ExportEntry> entries = <ExportEntry>[];
    final goals = await GoalStore(repositories).listGoals();
    for (final goal in goals) {
      final String date = _dateOfMillis(goal.periodStart);
      if (date.compareTo(start) < 0 || date.compareTo(end) > 0) {
        continue;
      }
      final List<ExportField> fields = <ExportField>[];
      _putField(
        fields,
        labels.fieldStatus,
        _statusText(labels, goal.status.code),
      );
      _putField(fields, labels.fieldDetail, goal.note);
      _putField(fields, labels.fieldResult, goal.improveNote);
      _putField(fields, labels.fieldNote, goal.reviewNote);
      entries.add(
        ExportEntry(date: date, headline: goal.title, fields: fields),
      );
    }
    return ExportSection(heading: labels.goalHeading, entries: entries);
  }

  /// 任务摘要：按序拼「标题 + 左括号 + 日期段 + 右括号」，多条用分隔符连接。
  ///
  /// 日期段为 `开始日~目标日` / `目标日` / 无日期时的未排期占位；
  /// 未排期占位、括号与分隔符均由 [ExportLabels] 提供，不硬编码语言标点。
  String _milestonesSummary(List<MilestoneRow> milestones, ExportLabels labels) {
    if (milestones.isEmpty) {
      return '';
    }
    final List<String> parts = <String>[];
    for (final MilestoneRow milestone in milestones) {
      final String title = milestone.title.trim();
      final String? startDate = milestone.startDate;
      final String? targetDate = milestone.targetDate;
      final String datePart;
      if (startDate != null && targetDate != null) {
        datePart =
            startDate == targetDate ? targetDate : '$startDate~$targetDate';
      } else if (targetDate != null) {
        datePart = targetDate;
      } else {
        datePart = labels.milestoneUnscheduled;
      }
      parts.add(
        '$title${labels.milestoneOpenParen}$datePart'
        '${labels.milestoneCloseParen}',
      );
    }
    return parts.join(labels.milestoneSeparator);
  }

  /// 毫秒时间戳 → 本地日历日（`YYYY-MM-DD`）。
  String _dateOfMillis(int millis) {
    final DateTime local = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }

  /// 追加一个字段（空值不进正文）。
  void _putField(List<ExportField> fields, String label, String? value) {
    final String trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return;
    }
    fields.add(ExportField(label, trimmed));
  }

  /// 状态码 → 文案（表里没有的码原样透出，不吞）。
  String _statusText(ExportLabels labels, String? code) {
    if (code == null || code.isEmpty) {
      return '';
    }
    return labels.statusLabels[code] ?? code;
  }

  /// 完成量格式化：整数不带小数点。
  String _formatReal(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }
}

/// 建议文件名（不含目录；纯 ASCII，Windows 友好）。
String suggestedFileName(ExportDocument document, ExportFormat format) {
  final String start = document.rangeStart.replaceAll('-', '');
  final String end = document.rangeEnd.replaceAll('-', '');
  return 'fluxlog-records-$start-$end.${format.extension}';
}
