import 'dart:io';

import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

import 'export_markdown.dart';
import 'export_models.dart';
import '../theme/spacing_tokens.dart';
import '../theme/app_fonts.dart';

/// 导出用的中文字体资源（随包分发，OFL）。
///
/// 与 `pubspec.yaml` 的 `fonts:` 段同源；这里另加进 `assets:` 段，
/// 是为了能用 `rootBundle` 按**字节**读回来内嵌进 PDF
/// （`fonts:` 段只能让 Flutter 按字体族加载，导出生成器拿不到原始字节）。
const String kExportCjkFontAsset = 'assets/fonts/NotoSansSC-Regular.ttf';

/// PDF 渲染产物。
class ExportPdfOutput {
  /// 构造渲染产物。
  const ExportPdfOutput({required this.bytes, required this.pageCount});

  /// PDF 字节（以 `%PDF` 开头）。
  final List<int> bytes;

  /// 页数（≥ 1）。
  final int pageCount;
}

/// 读取随包分发的中文字体字节。
///
/// 先走 `rootBundle`（打包后走这条），失败再读工作目录下的同名文件
/// （`flutter test` 里 `rootBundle` 未必能取到二进制资源）。
Future<Uint8List> loadExportCjkFontBytes() async {
  try {
    final ByteData data = await rootBundle.load(kExportCjkFontAsset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } on Object {
    final File file = File(kExportCjkFontAsset);
    if (await file.exists()) {
      return file.readAsBytes();
    }
    rethrow;
  }
}

/// 把导出文档渲染成 PDF。
///
/// 中文必须靠**内嵌字体**才不乱码：`pdf` 包自带的 Helvetica 没有 CJK 字形，
/// 所以这里把仓库内随包分发的 Noto Sans SC 内嵌进 PDF（整份字库 ⇒ 产物体积
/// 是 MB 级，属预期）。
Future<ExportPdfOutput> buildExportPdf(
  ExportDocument document, {
  Uint8List? fontBytes,
}) async {
  final Uint8List fontData = fontBytes ?? await loadExportCjkFontBytes();
  final pw.Font font = pw.Font.ttf(
    ByteData.view(fontData.buffer, fontData.offsetInBytes, fontData.lengthInBytes),
  );
  final pw.Document doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      theme: pw.ThemeData.withFont(base: font, bold: font),
      build: (pw.Context context) => _buildBody(document),
    ),
  );
  final List<int> bytes = await doc.save();
  // pdf 3.12 的 `Document` 没公开页数；页表在底层 `PdfDocument` 上。
  final int pageCount = doc.document.pdfPageList.pages.length;
  return ExportPdfOutput(bytes: bytes, pageCount: pageCount);
}

/// 排 PDF 正文。
List<pw.Widget> _buildBody(ExportDocument document) {
  final List<pw.Widget> widgets = <pw.Widget>[
    pw.Text(
      document.title,
      style: pw.TextStyle(fontSize: AppFonts.fs20, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: SpacingTokens.fine),
    pw.Text(
      '${document.rangeLabel}: ${document.rangeStart} ~ ${document.rangeEnd}',
    ),
    pw.SizedBox(height: SpacingTokens.md),
  ];
  for (final ExportSection section in document.sections) {
    widgets.add(
      pw.Text(
        section.heading,
        style: pw.TextStyle(fontSize: AppFonts.fs15, fontWeight: pw.FontWeight.bold),
      ),
    );
    widgets.add(pw.SizedBox(height: SpacingTokens.xs));
    for (final ExportEntry entry in section.entries) {
      widgets.add(
        pw.Text(
          exportEntryHeadline(entry),
          style: pw.TextStyle(fontSize: AppFonts.fs12, fontWeight: pw.FontWeight.bold),
        ),
      );
      for (final ExportField field in entry.fields) {
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: SpacingTokens.md, top: SpacingTokens.micro),
            child: pw.Text('${field.label}: ${field.value}'),
          ),
        );
      }
      widgets.add(pw.SizedBox(height: SpacingTokens.fine));
    }
    widgets.add(pw.SizedBox(height: SpacingTokens.sm));
  }
  return widgets;
}
