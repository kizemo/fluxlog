import 'dart:convert';

import 'package:archive/archive.dart';

import 'export_models.dart';
import 'export_markdown.dart';

/// 把导出文档渲染成 `.docx` 字节。
///
/// **手写 OOXML**：pub.dev 上并不存在 `docx` / `docx_templates` 包（镜像与
/// pub.dev 均 404），所以这里自己拼 XML 再用 `archive` 打成 zip。
///
/// 产出的包至少含：
/// * `[Content_Types].xml`
/// * `_rels/.rels`
/// * `word/document.xml`
/// * `word/_rels/document.xml.rels`
///
/// 另附 `word/styles.xml` 供标题分级（Heading1/2/3）。
List<int> buildExportDocx(ExportDocument document) {
  final StringBuffer body = StringBuffer();
  body.writeln(_paragraph(_escapeXml(document.title), style: 'Heading1'));
  body.writeln(
    _paragraph(
      _escapeXml(
        '${document.rangeLabel}: ${document.rangeStart} ~ ${document.rangeEnd}',
      ),
    ),
  );
  for (final ExportSection section in document.sections) {
    body.writeln(_paragraph(_escapeXml(section.heading), style: 'Heading2'));
    for (final ExportEntry entry in section.entries) {
      body.writeln(
        _paragraph(_escapeXml(exportEntryHeadline(entry)), style: 'Heading3'),
      );
      for (final ExportField field in entry.fields) {
        body.writeln(_paragraph(_escapeXml('${field.label}: ${field.value}')));
      }
    }
  }

  final String documentXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
      'w:header="851" w:footer="992" w:gutter="0"/></w:sectPr>'
      '</w:body></w:document>';

  final Archive archive = Archive();
  _addXml(archive, '[Content_Types].xml', _contentTypesXml);
  _addXml(archive, '_rels/.rels', _rootRelsXml);
  _addXml(archive, 'word/document.xml', documentXml);
  _addXml(archive, 'word/_rels/document.xml.rels', _documentRelsXml);
  _addXml(archive, 'word/styles.xml', _stylesXml);

  final List<int>? encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('docx zip encode failed');
  }
  return encoded;
}

/// 把一个 XML 文本部件塞进 zip。
void _addXml(Archive archive, String name, String content) {
  final List<int> bytes = utf8.encode(content);
  archive.addFile(ArchiveFile(name, bytes.length, bytes));
}

/// 拼一个 `w:p` 段落（可选标题样式）。
String _paragraph(String text, {String? style}) {
  final String styleXml = style == null
      ? ''
      : '<w:pPr><w:pStyle w:val="$style"/></w:pPr>';
  return '<w:p>$styleXml<w:r><w:t xml:space="preserve">$text</w:t></w:r></w:p>';
}

/// XML 文本转义：`&` `<` `>` 都要处理，否则正文里的 `&` 会让 XML 非法。
///
/// 另外丢掉 XML 1.0 不允许的控制字符（用户备注里可能有）。
String _escapeXml(String raw) {
  final StringBuffer out = StringBuffer();
  for (final int rune in raw.runes) {
    if (rune == 0x26) {
      out.write('&amp;');
    } else if (rune == 0x3C) {
      out.write('&lt;');
    } else if (rune == 0x3E) {
      out.write('&gt;');
    } else if (rune == 0x22) {
      out.write('&quot;');
    } else if (rune < 0x20 && rune != 0x09 && rune != 0x0A && rune != 0x0D) {
      continue;
    } else {
      out.write(String.fromCharCode(rune));
    }
  }
  return out.toString();
}

/// 内容类型表。
const String _contentTypesXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" '
    'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/word/document.xml" ContentType="application/'
    'vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    '<Override PartName="/word/styles.xml" ContentType="application/'
    'vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '</Types>';

/// 包级关系（指向 `word/document.xml`）。
const String _rootRelsXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships '
    'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/'
    'officeDocument" Target="word/document.xml"/>'
    '</Relationships>';

/// 文档级关系（指向 `word/styles.xml`）。
const String _documentRelsXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships '
    'xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/'
    'styles" Target="styles.xml"/>'
    '</Relationships>';

/// 标题样式（Heading1/2/3）。
const String _stylesXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/'
    '2006/main">'
    '<w:style w:type="paragraph" w:styleId="Heading1">'
    '<w:name w:val="heading 1"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr>'
    '<w:rPr><w:b/><w:sz w:val="36"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading2">'
    '<w:name w:val="heading 2"/><w:pPr><w:outlineLvl w:val="1"/></w:pPr>'
    '<w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading3">'
    '<w:name w:val="heading 3"/><w:pPr><w:outlineLvl w:val="2"/></w:pPr>'
    '<w:rPr><w:b/><w:sz w:val="24"/></w:rPr></w:style>'
    '</w:styles>';
