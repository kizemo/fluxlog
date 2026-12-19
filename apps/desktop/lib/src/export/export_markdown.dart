import 'export_models.dart';

/// 把导出文档渲染成 Markdown 文本。
///
/// 纯文本拼装；UTF-8 编码由调用方做（见 `ExportService.renderDocument`）。
///
/// 结构：
/// ```text
/// # <文档标题>
/// <时间范围字段>: <起> ~ <止>
/// ## <分区标题>
/// ### <日期> · <记录标题>
/// - <字段名>: <字段值>
/// ```
String buildExportMarkdown(ExportDocument document) {
  final StringBuffer out = StringBuffer();
  out.writeln('# ${document.title}');
  out.writeln();
  out.writeln(
    '${document.rangeLabel}: ${document.rangeStart} ~ ${document.rangeEnd}',
  );
  for (final ExportSection section in document.sections) {
    out.writeln();
    out.writeln('## ${section.heading}');
    for (final ExportEntry entry in section.entries) {
      out.writeln();
      out.writeln('### ${exportEntryHeadline(entry)}');
      for (final ExportField field in entry.fields) {
        out.writeln('- ${field.label}: ${field.value}');
      }
    }
  }
  return out.toString();
}

/// 条目标题：日期 + 标题（无标题时只留日期）。
///
/// md / docx / pdf 三个生成器共用，避免三处标题口径打架。
String exportEntryHeadline(ExportEntry entry) {
  if (entry.headline.trim().isEmpty) {
    return entry.date;
  }
  return '${entry.date} · ${entry.headline}';
}
