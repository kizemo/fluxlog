// apps/desktop/lib/src/widgets/learning/learning_study_body_markdown.dart
//
// B36 W1（`docs/b36-plan.md` D-36-d）：Markdown **最小子集**的解析与渲染。
//
// 为什么自研：`apps\desktop\pubspec.yaml` 里没有任何 markdown 渲染依赖，而本批
// 契约（D-36-d）明令**不新增 pub 依赖**。讲义（`100小词走天下·学习文档.md`）只用
// 得到这几样结构：段落 / `- ` 无序 / `1.`·`1）` 有序 / `> ` 引用 / `#`~`###` 标题 /
// 行内加粗·行内代码·链接 / 独占一行的图片。
//
// 纪律：
// * 解析是**纯函数**（[parseLearningMarkdown]），不碰 IO；
// * 渲染是**纯 Widget**（[LearningMarkdownView]），只吃解析结果；
// * 链接**没有**外部打开通道 ⇒ 渲染成「文字（地址）」这种可见文本，不做死按钮
//   （D-36-d 原文：无可用通道则渲染为可见文本）。
//
// B38 W1（`docs/b38-plan.md` D-38-b/c/d）：
// * **唯一正文左基线** [_textLeft] = 26 —— 标题 / 段落 / 列表项文字 / 引用文字 /
//   图片全部落在同一条线上；marker 与引用竖条挂在基线**左侧**的固定槽位里；
// * 标题尺度表按 D-38-c 重排（22 / 18 / 15.5 + 段前 24 / 20 / 16）；
// * 有序序号识别放宽到全角 `）` / 全角 `．` / 序号后无空白，且不误判小数与
//   普通数字开头的句子。
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/l10n_scope.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import '../../theme/spacing_tokens.dart';

/// 普通块与块之间的垂直间距（D-37-b：普通块之间下距 12）。
const double _blockGap = 12;

/// 列表项与项之间的垂直间距（D-37-b：项间 6）。
const double _itemGap = 6;

/// 列表 marker 列宽（D-37-c：固定 20、右对齐 ⇒ 悬挂缩进）。
const double _listMarkerWidth = 20;

/// marker 列与正文之间的空隙（可读性微决策：右对齐后不贴字）。
const double _listMarkerGap = 6;

/// **唯一正文左基线**（D-38-b）：所有块级文字的左边缘都落在这里。
///
/// 标题 / 段落 / 图片文字靠块内左内边距；列表项文字靠「marker 列 20 + 空隙 6」
/// 正好顶到 26；引用文字靠「左竖条 2 + 内边距 24」。三处口径一致 ⇒ 左线不再参差。
const double _textLeft = 26;

/// 引用块内容的左内边距（D-38-b）：左竖条 2 + 24 = [_textLeft]。
const double _quoteContentLeft = _textLeft - 2;

/// 块类型。
enum LearningMarkdownBlockKind {
  /// `#` / `##` / `###` 标题。
  heading,

  /// 普通段落（连续非空行合并成一块，行内换行原样保留）。
  paragraph,

  /// `- ` / `* ` / `+ ` 无序列表。
  bulletList,

  /// `1.` / `1）` 有序列表。
  orderedList,

  /// `> ` 引用块。
  quote,

  /// 独占一行的 `![alt](url)` 图片。
  image,
}

/// 一个已解析的 Markdown 块。
@immutable
final class LearningMarkdownBlock {
  /// 创建块。
  const LearningMarkdownBlock({
    required this.kind,
    this.level = 0,
    this.lines = const <String>[],
    this.imageUrl,
    this.imageAlt = '',
  });

  /// 块类型。
  final LearningMarkdownBlockKind kind;

  /// 标题层级（`1`~`3`；非标题块为 `0`）。
  final int level;

  /// 段落原文行 / 列表项（每项一行） / 引用行。
  final List<String> lines;

  /// 图片地址（相对地址已按资料来源地址解析；无地址时为 `null`）。
  final String? imageUrl;

  /// 图片替代文本。
  final String imageAlt;
}

final RegExp _headingPattern = RegExp(r'^(#{1,6})\s+(.*)$');
final RegExp _bulletPattern = RegExp(r'^\s*[-*+]\s+(.*)$');
// 有序列表（D-38-d 放宽后）必须**同时**满足四条：
//   1. 序号 = 数字 + 半角 `.` / 半角 `)` / 全角 `）` / 全角 `．`(U+FF0E)；
//   2. 序号字符后**允许 0 个或多个**空白（真实讲义里 `1）正文` / `1．正文` 没空格）；
//   3. 序号字符后**不许紧跟数字**（`(?!\d)`）⇒ `3.5 万` 仍按段落，不是列表项；
//   4. 序号之后必须还有非空正文（`(\S.*)`）。
// 旧正则要求「序号后必须有空白、且只认半角 . ) 与全角 ）」⇒ 真实讲义 172 行
// 有序条目掉成普通段落（无 marker、无悬挂缩进，左线直接跑到 0）。
final RegExp _orderedPattern = RegExp(r'^\s*(\d+[.)）．])(?!\d)\s*(\S.*)$');
final RegExp _quotePattern = RegExp(r'^\s*>\s?(.*)$');
final RegExp _imagePattern = RegExp(r'^\s*!\[([^\]]*)\]\(([^)]*)\)\s*$');

/// 把一段 Markdown 解析成块列表。
///
/// [baseUri] 只用于解析图片的相对地址（D-36-d：相对 URL 按 `sourceUrl` 解析）。
/// 空行是块分隔符；连续的非空行归入同一个段落块（换行原样保留，不做硬折行）。
List<LearningMarkdownBlock> parseLearningMarkdown(
  String source, {
  Uri? baseUri,
}) {
  final List<LearningMarkdownBlock> blocks = <LearningMarkdownBlock>[];
  final List<String> pending = <String>[];
  LearningMarkdownBlockKind? pendingKind;
  int pendingLevel = 0;
  String? pendingImageUrl;
  String pendingImageAlt = '';

  void flush() {
    final LearningMarkdownBlockKind? kind = pendingKind;
    if (kind == null) {
      return;
    }
    blocks.add(
      LearningMarkdownBlock(
        kind: kind,
        level: pendingLevel,
        lines: List<String>.unmodifiable(pending),
        imageUrl: pendingImageUrl,
        imageAlt: pendingImageAlt,
      ),
    );
    pending.clear();
    pendingKind = null;
    pendingLevel = 0;
    pendingImageUrl = null;
    pendingImageAlt = '';
  }

  void start(
    LearningMarkdownBlockKind kind, {
    int level = 0,
    String line = '',
  }) {
    pendingKind = kind;
    pendingLevel = level;
    pending.add(line);
  }

  for (final String rawLine in source.split(RegExp(r'\r?\n'))) {
    final String line = rawLine.trimRight();
    if (line.trim().isEmpty) {
      flush();
      continue;
    }

    final RegExpMatch? image = _imagePattern.firstMatch(line);
    if (image != null) {
      flush();
      pendingKind = LearningMarkdownBlockKind.image;
      pendingImageAlt = image.group(1)!.trim();
      pendingImageUrl = _resolveImageUrl(image.group(2)!.trim(), baseUri);
      flush();
      continue;
    }

    final RegExpMatch? heading = _headingPattern.firstMatch(line);
    if (heading != null) {
      flush();
      pendingKind = LearningMarkdownBlockKind.heading;
      pendingLevel = heading.group(1)!.length.clamp(1, 3);
      pending.add(heading.group(2)!.trim());
      flush();
      continue;
    }

    final RegExpMatch? bullet = _bulletPattern.firstMatch(line);
    if (bullet != null) {
      if (pendingKind != LearningMarkdownBlockKind.bulletList) {
        flush();
      }
      start(LearningMarkdownBlockKind.bulletList, line: bullet.group(1)!.trim());
      continue;
    }

    final RegExpMatch? ordered = _orderedPattern.firstMatch(line);
    if (ordered != null) {
      if (pendingKind != LearningMarkdownBlockKind.orderedList) {
        flush();
      }
      // 保留原序号（`1.` / `1）` 都照原样），不重编号。
      start(
        LearningMarkdownBlockKind.orderedList,
        line: '${ordered.group(1)!} ${ordered.group(2)!.trim()}',
      );
      continue;
    }

    final RegExpMatch? quote = _quotePattern.firstMatch(line);
    if (quote != null) {
      if (pendingKind != LearningMarkdownBlockKind.quote) {
        flush();
      }
      start(LearningMarkdownBlockKind.quote, line: quote.group(1)!.trim());
      continue;
    }

    if (pendingKind != LearningMarkdownBlockKind.paragraph) {
      flush();
    }
    start(LearningMarkdownBlockKind.paragraph, line: line.trim());
  }
  flush();
  return blocks;
}

String _resolveImageUrl(String raw, Uri? baseUri) {
  if (raw.isEmpty) {
    return raw;
  }
  final Uri? parsed = Uri.tryParse(raw);
  if (parsed == null) {
    return raw;
  }
  if (parsed.hasScheme) {
    return parsed.toString();
  }
  if (baseUri == null || !baseUri.hasScheme) {
    return raw;
  }
  try {
    return baseUri.resolveUri(parsed).toString();
  } on Object {
    return raw;
  }
}

/// 把一行文本切成「普通 / 加粗 / 行内代码 / 链接」四类 span。
///
/// 链接没有外部打开通道 ⇒ 直接展开成 `label（地址）` 的可见文本（D-36-d）。
List<InlineSpan> buildLearningInlineSpans(
  String text, {
  required TextStyle base,
  required TextStyle strong,
  required TextStyle code,
}) {
  final List<InlineSpan> spans = <InlineSpan>[];
  final StringBuffer plain = StringBuffer();

  void flushPlain() {
    if (plain.isEmpty) {
      return;
    }
    spans.add(TextSpan(text: plain.toString(), style: base));
    plain.clear();
  }

  int index = 0;
  while (index < text.length) {
    if (text[index] == '`') {
      final int end = text.indexOf('`', index + 1);
      if (end > index + 1) {
        flushPlain();
        spans.add(TextSpan(text: text.substring(index + 1, end), style: code));
        index = end + 1;
        continue;
      }
    }
    if (text.startsWith('**', index)) {
      final int end = text.indexOf('**', index + 2);
      if (end > index + 2) {
        flushPlain();
        spans.add(
          TextSpan(text: text.substring(index + 2, end), style: strong),
        );
        index = end + 2;
        continue;
      }
    }
    if (text[index] == '[') {
      final int labelEnd = text.indexOf(']', index + 1);
      if (labelEnd > index + 1 &&
          labelEnd + 1 < text.length &&
          text[labelEnd + 1] == '(') {
        final int urlEnd = text.indexOf(')', labelEnd + 2);
        if (urlEnd > labelEnd + 2) {
          final String label = text.substring(index + 1, labelEnd);
          final String url = text.substring(labelEnd + 2, urlEnd);
          flushPlain();
          spans.add(TextSpan(text: '$label（$url）', style: base));
          index = urlEnd + 1;
          continue;
        }
      }
    }
    plain.write(text[index]);
    index++;
  }
  flushPlain();
  return spans;
}

// --- D-38-c 尺度表：标题字号 / 行高 / 字重 / 块上距 / 块下距 ----------------

/// 标题字号（D-38-c）：H1 22 / H2 18 / H3 15.5。
double _headingFontSize(int level) {
  if (level <= 1) {
    return AppFonts.fs22;
  }
  if (level == 2) {
    return AppFonts.fs18;
  }
  return AppFonts.fs15_5;
}

/// 标题行高（D-38-c）：H1 1.35 / H2 1.4 / H3 1.5。
double _headingLineHeight(int level) {
  if (level <= 1) {
    return 1.35;
  }
  if (level == 2) {
    return 1.4;
  }
  return 1.5;
}

/// 标题字重（D-38-c）：H1 / H2 用 `w700`，H3 用 `w600`。
FontWeight _headingWeight(int level) =>
    level >= 3 ? FontWeight.w600 : FontWeight.w700;

/// 标题块上距（D-38-c）：H1 24 / H2 20 / H3 16。
double _headingTopGap(int level) {
  if (level <= 1) {
    return 24;
  }
  if (level == 2) {
    return 20;
  }
  return 16;
}

/// 标题块下距（D-38-c）：H1 8 / H2 6 / H3 4。
double _headingBottomGap(int level) {
  if (level <= 1) {
    return 8;
  }
  if (level == 2) {
    return 6;
  }
  return 4;
}

/// 相邻两块之间的垂直间距 = [_blockGap] + 上一块标题下距 + 本块标题上距。
///
/// 首个块不调用本函数（页面顶部不留白）。
double _blockTopGap(LearningMarkdownBlock previous, LearningMarkdownBlock next) {
  double gap = _blockGap;
  if (previous.kind == LearningMarkdownBlockKind.heading) {
    gap += _headingBottomGap(previous.level);
  }
  if (next.kind == LearningMarkdownBlockKind.heading) {
    gap += _headingTopGap(next.level);
  }
  return gap;
}

/// 有序列表项的行首序号（`1.` / `1）`）。
///
/// 解析器把序号与正文用**一个半角空格**拼成一行（[parseLearningMarkdown]
/// 语义冻结），渲染层在这里拆回两段交给 marker 列。
String _orderedMarker(String line) {
  final int space = line.indexOf(' ');
  return space <= 0 ? line : line.substring(0, space);
}

/// 有序列表项的正文（去掉行首序号后的部分）。
String _orderedText(String line) {
  final int space = line.indexOf(' ');
  return space <= 0 ? '' : line.substring(space + 1);
}

/// 把解析好的块列表渲染成一段连续正文。
///
/// **不自带滚动**：学习页的滚动由外层 `LedgerPaper` 承担（D-36-e 明令不新增
/// 内层滚动），所以这里只输出一个 `mainAxisSize.min` 的 `Column`。
class LearningMarkdownView extends StatelessWidget {
  /// 创建正文渲染。
  const LearningMarkdownView({super.key, required this.blocks});

  /// 已解析的块。
  final List<LearningMarkdownBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    // B87 W5：图片替代文本兜底「图片 / Image」属界面文案，走当前语言。
    final AppLocalizations l10n = L10nScope.of(context);
    final TextStyle base = TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: 13.5,
      height: 1.85,
      color: t.ink2,
    );
    final TextStyle strong = base.copyWith(
      fontWeight: FontWeight.w700,
      color: t.ink,
    );
    final TextStyle code = base.copyWith(
      fontFamily: AppFonts.mono,
      fontFamilyFallback: AppFonts.monoFallback,
      fontSize: AppFonts.fs12,
      height: 1.6,
      backgroundColor: t.hairSoft,
      color: t.ink2,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < blocks.length; i++)
          Padding(
            key: ValueKey<String>('md-block-$i'),
            padding: EdgeInsets.only(
              top: i == 0 ? 0 : _blockTopGap(blocks[i - 1], blocks[i]),
            ),
            child: _buildBlock(t, base, strong, code, blocks[i], l10n),
          ),
      ],
    );
  }

  Widget _buildBlock(
    ThemeTokens t,
    TextStyle base,
    TextStyle strong,
    TextStyle code,
    LearningMarkdownBlock block,
    AppLocalizations l10n,
  ) {
    switch (block.kind) {
      case LearningMarkdownBlockKind.heading:
        final TextStyle heading = base.copyWith(
          fontSize: _headingFontSize(block.level),
          height: _headingLineHeight(block.level),
          fontWeight: _headingWeight(block.level),
          color: t.ink,
        );
        return _inset(
          Text.rich(
            TextSpan(
              children: buildLearningInlineSpans(
                block.lines.isEmpty ? '' : block.lines.first,
                base: heading,
                strong: heading.copyWith(fontWeight: FontWeight.w700),
                code: code,
              ),
            ),
            style: heading,
          ),
        );
      case LearningMarkdownBlockKind.paragraph:
        return _inset(
          Text.rich(
            TextSpan(
              children: buildLearningInlineSpans(
                block.lines.join('\n'),
                base: base,
                strong: strong,
                code: code,
              ),
            ),
            style: base,
          ),
        );
      case LearningMarkdownBlockKind.bulletList:
        final TextStyle bulletItem = base.copyWith(height: 1.8);
        // 列表块**不再**整体左缩进：marker 列 20 + 空隙 6 ⇒ 文字正落在 26。
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < block.lines.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : _itemGap),
                child: _listRow(
                  marker: '·',
                  markerStyle: bulletItem.copyWith(
                    fontSize: AppFonts.fs15,
                    height: 1.62,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                  text: block.lines[i],
                  base: bulletItem,
                  strong: bulletItem.copyWith(
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                  code: code,
                ),
              ),
          ],
        );
      case LearningMarkdownBlockKind.orderedList:
        final TextStyle orderedItem = base.copyWith(height: 1.8);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < block.lines.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : _itemGap),
                child: _listRow(
                  marker: _orderedMarker(block.lines[i]),
                  markerStyle: orderedItem.copyWith(
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                  text: _orderedText(block.lines[i]),
                  base: orderedItem,
                  strong: orderedItem.copyWith(
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                  code: code,
                ),
              ),
          ],
        );
      case LearningMarkdownBlockKind.quote:
        final TextStyle quote = base.copyWith(height: 1.8, color: t.meta);
        return Container(
          padding: const EdgeInsets.fromLTRB(_quoteContentLeft, SpacingTokens.fine, SpacingTokens.snug, SpacingTokens.fine),
          decoration: BoxDecoration(
            color: t.sunken,
            border: Border(left: BorderSide(color: t.hair, width: 2)),
          ),
          child: Text.rich(
            TextSpan(
              children: buildLearningInlineSpans(
                block.lines.join('\n'),
                base: quote,
                strong: quote.copyWith(
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
                code: code,
              ),
            ),
            style: quote,
          ),
        );
      case LearningMarkdownBlockKind.image:
        return _inset(_buildImage(t, base, block, l10n));
    }
  }

  /// 把标题 / 段落 / 图片顶到唯一正文左基线 [_textLeft]（D-38-b）。
  Widget _inset(Widget child) =>
      Padding(padding: const EdgeInsets.only(left: _textLeft), child: child);

  Widget _listRow({
    required String marker,
    required TextStyle markerStyle,
    required String text,
    required TextStyle base,
    required TextStyle strong,
    required TextStyle code,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: _listMarkerWidth,
          child: Text(
            marker,
            textAlign: TextAlign.right,
            style: markerStyle,
          ),
        ),
        const SizedBox(width: _listMarkerGap),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: buildLearningInlineSpans(
                text,
                base: base,
                strong: strong,
                code: code,
              ),
            ),
            style: base,
          ),
        ),
      ],
    );
  }

  Widget _buildImage(
    ThemeTokens t,
    TextStyle base,
    LearningMarkdownBlock block,
    AppLocalizations l10n,
  ) {
    final String? url = block.imageUrl;
    final Uri? parsed = url == null ? null : Uri.tryParse(url);
    final bool remote =
        parsed != null && (parsed.scheme == 'http' || parsed.scheme == 'https');
    final String label = block.imageAlt.isNotEmpty
        ? block.imageAlt
        : (url == null || url.isEmpty ? l10n.learningImageAlt : url);
    final TextStyle labelStyle = base.copyWith(color: t.meta);
    if (!remote) {
      // 解析不出可用的远程地址 ⇒ 只显示可见替代文本，不摆一张必然加载失败的图。
      return Text(label, style: labelStyle);
    }
    return Image.network(
      parsed.toString(),
      fit: BoxFit.contain,
      alignment: Alignment.centerLeft,
      errorBuilder:
          (BuildContext context, Object error, StackTrace? stackTrace) =>
              Text(label, style: labelStyle),
    );
  }
}