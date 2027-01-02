// =============================================================================
// 移动端 · 学习正文阅读器（B63 W4 · A5）
// =============================================================================
// 用户真机反馈原话：「学习页可以点开学习内容的目录，但点击目录无法看到真实材料正文」。
// 本文件就是那个「正文」的落点：
//   * 点目录项（分节）⇒ 打开本文件，**正文按分节定位**；
//   * 正文来源 = 已下载到手机的**文本类文件**（`downloaded_path` 指向的本地文件）；
//   * 没有本地正文时 ⇒ 显示 `summary` ＋ 来源链接 ＋ 下载入口；
//     **不许空白页、不许假内容**（占位文案 ≠ 正文）。
//
// 纪律：
//   * **自绘**正文视图，不 import 桌面 `lib\src\widgets\learning\**`（那份依赖
//     桌面主题）；markdown 只解析「标题 / 段落 / 列表 / 代码块 / 引用」五种块；
//   * 数据全真：正文逐字来自磁盘文件，不塞任何硬编码样例；
//   * 不写死高度（正文 ListView）；文���全走 `mobile_strings.dart`。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/learning_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import 'mobile_learning_download_service.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 阅读器页面：某份资料的某分节正文。
class MobileLearningReaderPage extends ConsumerStatefulWidget {
  /// 创建阅读器页面。
  const MobileLearningReaderPage({
    super.key,
    required this.materialId,
    required this.sectionId,
    required this.sectionTitle,
  });

  /// 资料 id。
  final String materialId;

  /// 分节 id。
  final String sectionId;

  /// 分节标题（用于在正文里定位到对应小节）。
  final String sectionTitle;

  @override
  ConsumerState<MobileLearningReaderPage> createState() =>
      _MobileLearningReaderPageState();
}

class _MobileLearningReaderPageState extends ConsumerState<MobileLearningReaderPage> {
  Future<_ReaderPayload>? _payload;
  bool _downloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _payload = _load();
  }

  Future<_ReaderPayload> _load() async {
    final LearningMaterialData? material = await ref
        .read(learningRepositoryProvider)
        .findMaterial(widget.materialId);
    if (material == null) {
      return const _ReaderPayload(missing: true);
    }
    final String path = (material.downloadedPath ?? '').trim();
    if (path.isEmpty) {
      return _ReaderPayload(material: material);
    }
    final File file = File(path);
    if (!await file.exists()) {
      return _ReaderPayload(material: material, missingFile: true);
    }
    final String text = await file.readAsString();
    return _ReaderPayload(material: material, text: text);
  }

  Future<void> _reload() async {
    setState(() {
      _payload = _load();
      _error = null;
    });
  }

  Future<void> _download() async {
    final _ReaderPayload? current = await _payload;
    final LearningMaterialData? material = current?.material;
    if (material == null) {
      return;
    }
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      final MobileLearningDownloadService service = await ref.read(
        mobileLearningDownloadServiceProvider.future,
      );
      await service.download(material: material, categoryName: 'learning');
      await _reload();
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => _downloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.sectionTitle.isEmpty ? t.mobileLearningReaderTitle : widget.sectionTitle,
          key: const ValueKey<String>('mobile-learning-reader-title'),
        ),
      ),
      body: FutureBuilder<_ReaderPayload>(
        future: _payload,
        builder: (BuildContext context, AsyncSnapshot<_ReaderPayload> snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Center(child: Text(t.mobileLoading));
          }
          final _ReaderPayload? payload = snapshot.data;
          if (payload == null) {
            return Center(child: Text(t.mobileLoadFailed('${snapshot.error}')));
          }
          if (payload.missing) {
            return _Message(
              key: const ValueKey<String>('mobile-learning-reader-missing'),
              text: t.mobileLearningReaderNoBody,
            );
          }
          final LearningMaterialData material = payload.material!;
          if (payload.text == null) {
            return _buildWithoutBody(context, t, theme, material, payload);
          }
          return _buildWithBody(context, t, theme, material, payload.text!);
        },
      ),
    );
  }

  Widget _buildWithoutBody(
    BuildContext context,
    AppLocalizations t,
    ThemeData theme,
    LearningMaterialData material,
    _ReaderPayload payload,
  ) {
    final String summary = (material.summary ?? '').trim();
    final String source = (material.sourceUrl ?? material.source ?? '').trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(
          material.title,
          style: theme.textTheme.titleMedium,
          key: const ValueKey<String>('mobile-learning-reader-material'),
        ),
        const SizedBox(height: SpacingTokens.sm),
        Text(
          t.mobileLearningReaderNoBody,
          key: const ValueKey<String>('mobile-learning-reader-empty'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: SpacingTokens.md),
        Text(t.mobileLearningReaderDownloadHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.sm),
        if (summary.isNotEmpty) ...<Widget>[
          Text(
            t.mobileLearningReaderSummaryLabel,
            style: theme.textTheme.titleSmall,
            key: const ValueKey<String>('mobile-learning-reader-summary-label'),
          ),
          const SizedBox(height: SpacingTokens.xs),
          Text(
            summary,
            key: const ValueKey<String>('mobile-learning-reader-summary'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: SpacingTokens.md),
        ],
        if (source.isNotEmpty) ...<Widget>[
          Text(
            t.mobileLearningReaderSourceLabel,
            style: theme.textTheme.titleSmall,
            key: const ValueKey<String>('mobile-learning-reader-source-label'),
          ),
          const SizedBox(height: SpacingTokens.xs),
          Text(
            source,
            key: const ValueKey<String>('mobile-learning-reader-source'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: SpacingTokens.md),
        ],
        if (_error != null)
          Text(
            t.mobileLearningDownloadFailed(_error!),
            key: const ValueKey<String>('mobile-learning-reader-error'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        FilledButton(
          key: const ValueKey<String>('mobile-learning-reader-download'),
          onPressed: _downloading ? null : _download,
          child: Text(
            _downloading
                ? t.mobileLearningDownloading
                : t.mobileLearningDownloadAction,
          ),
        ),
      ],
    );
  }

  Widget _buildWithBody(
    BuildContext context,
    AppLocalizations t,
    ThemeData theme,
    LearningMaterialData material,
    String text,
  ) {
    final List<_ReaderBlock> blocks = _parseMobileReaderBlocks(text);
    final _SectionPick pick = _pickMobileReaderSection(blocks, widget.sectionTitle);
    return ListView(
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(
          material.title,
          style: theme.textTheme.titleMedium,
          key: const ValueKey<String>('mobile-learning-reader-material'),
        ),
        const SizedBox(height: SpacingTokens.sm),
        if (!pick.matched)
          Padding(
            padding: const EdgeInsets.only(bottom: SpacingTokens.sm),
            child: Text(
              t.mobileLearningReaderSectionMissing,
              key: const ValueKey<String>('mobile-learning-reader-missing-section'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final _ReaderBlock block in pick.blocks)
          _blockWidget(block, theme),
      ],
    );
  }

  Widget _blockWidget(_ReaderBlock block, ThemeData theme) {
    switch (block) {
      case _HeadingBlock(:final int level, :final String text):
        final TextStyle? style = switch (level) {
          1 => theme.textTheme.headlineSmall,
          2 => theme.textTheme.titleLarge,
          3 => theme.textTheme.titleMedium,
          _ => theme.textTheme.titleSmall,
        };
        return Padding(
          padding: const EdgeInsets.only(top: SpacingTokens.md, bottom: SpacingTokens.xs),
          child: Text(text, style: style),
        );
      case _ParagraphBlock(:final String text):
        return Padding(
          padding: const EdgeInsets.only(bottom: SpacingTokens.sm),
          child: Text(text, style: theme.textTheme.bodyMedium),
        );
      case _BulletBlock(:final String text, :final bool ordered):
        return Padding(
          padding: const EdgeInsets.only(bottom: SpacingTokens.xs, left: SpacingTokens.sm),
          child: Text(
            ordered ? text : '• $text',
            style: theme.textTheme.bodyMedium,
          ),
        );
      case _QuoteBlock(:final String text):
        return Padding(
          padding: const EdgeInsets.only(bottom: SpacingTokens.sm, left: SpacingTokens.sm),
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
        );
      case _CodeBlock(:final String text):
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: SpacingTokens.sm),
          padding: const EdgeInsets.all(SpacingTokens.sm),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppTokens.radius),
          ),
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.monoFallback,
              fontSize: AppFonts.fs13,
            ),
          ),
        );
    }
  }
}

/// 一段正文（读取结果）。
class _ReaderPayload {
  const _ReaderPayload({
    this.material,
    this.text,
    this.missing = false,
    this.missingFile = false,
  });

  final LearningMaterialData? material;
  final String? text;
  final bool missing;
  final bool missingFile;
}

/// 提示态（没有正文时的说明）。
class _Message extends StatelessWidget {
  const _Message({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(SpacingTokens.xl),
      child: Text(text, style: theme.textTheme.bodyMedium),
    );
  }
}

// =============================================================================
// markdown 解析（自绘，桌面那套不 import）
// =============================================================================

/// 一段正文的块。
sealed class _ReaderBlock {
  const _ReaderBlock();
}

/// 标题块。
final class _HeadingBlock extends _ReaderBlock {
  const _HeadingBlock(this.level, this.text);

  final int level;
  final String text;
}

/// 段落块。
final class _ParagraphBlock extends _ReaderBlock {
  const _ParagraphBlock(this.text);

  final String text;
}

/// 列表项。
final class _BulletBlock extends _ReaderBlock {
  const _BulletBlock(this.text, {this.ordered = false});

  final String text;
  final bool ordered;
}

/// 引用块。
final class _QuoteBlock extends _ReaderBlock {
  const _QuoteBlock(this.text);

  final String text;
}

/// 代码块。
final class _CodeBlock extends _ReaderBlock {
  const _CodeBlock(this.text);

  final String text;
}

/// 把一段文本解析成块列表。
///
/// 只认五种块：标题（`#`..`######`）、段落、列表（`-` / `*` / `1.`）、引用
/// （`>`）、代码块（``` 围栏）。空行是块分隔；连续非空行归入同一段落。
List<_ReaderBlock> _parseMobileReaderBlocks(String source) {
  final List<_ReaderBlock> blocks = <_ReaderBlock>[];
  final List<String> paragraph = <String>[];
  final List<String> code = <String>[];
  bool inCode = false;

  void flushParagraph() {
    if (paragraph.isEmpty) {
      return;
    }
    blocks.add(_ParagraphBlock(paragraph.join('\n')));
    paragraph.clear();
  }

  for (final String raw in source.split('\n')) {
    final String line = raw.replaceAll('\r', '');
    final String trimmed = line.trim();
    if (inCode) {
      if (trimmed.startsWith('```')) {
        inCode = false;
        blocks.add(_CodeBlock(code.join('\n')));
        code.clear();
        continue;
      }
      code.add(line);
      continue;
    }
    if (trimmed.startsWith('```')) {
      flushParagraph();
      inCode = true;
      continue;
    }
    if (trimmed.isEmpty) {
      flushParagraph();
      continue;
    }
    final RegExpMatch? heading = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      flushParagraph();
      blocks.add(_HeadingBlock(heading.group(1)!.length, heading.group(2)!.trim()));
      continue;
    }
    if (trimmed.startsWith('>')) {
      flushParagraph();
      blocks.add(_QuoteBlock(trimmed.substring(1).trim()));
      continue;
    }
    if (RegExp(r'^[-*+]\s+').hasMatch(trimmed)) {
      flushParagraph();
      blocks.add(_BulletBlock(trimmed.replaceFirst(RegExp(r'^[-*+]\s+'), '')));
      continue;
    }
    final RegExpMatch? ordered = RegExp(r'^(\d+)[.)]\s+(.*)$').firstMatch(trimmed);
    if (ordered != null) {
      flushParagraph();
      blocks.add(
        _BulletBlock(ordered.group(2)!.trim(), ordered: true),
      );
      continue;
    }
    paragraph.add(line);
  }
  if (inCode && code.isNotEmpty) {
    blocks.add(_CodeBlock(code.join('\n')));
  }
  flushParagraph();
  return blocks;
}

/// 分节定位结果。
class _SectionPick {
  const _SectionPick({required this.blocks, required this.matched});

  final List<_ReaderBlock> blocks;
  final bool matched;
}

/// 从正文里挑出某分节对应的块。
///
/// 口径与桌面「分节标题与讲义 `## ` 标题逐字匹配」同源，但**更宽松**：
/// 先剥掉标题尾部的 `（1/2）` / `(1/2)` 序号后缀，再逐字比；比不到就退回
/// 「包含」；再比不到 ⇒ 返回全文并置 `matched = false`（界面据此给一句说明，
/// 不给空白页）。
_SectionPick _pickMobileReaderSection(
  List<_ReaderBlock> blocks,
  String sectionTitle,
) {
  final String wanted = _normalizeSectionTitle(sectionTitle);
  if (wanted.isEmpty) {
    return _SectionPick(blocks: blocks, matched: false);
  }
  int headingIndex = -1;
  int headingLevel = 0;
  String headingText = '';
  for (int i = 0; i < blocks.length; i++) {
    final _ReaderBlock block = blocks[i];
    if (block is! _HeadingBlock) {
      continue;
    }
    final String normalized = _normalizeSectionTitle(block.text);
    if (normalized == wanted) {
      headingIndex = i;
      headingLevel = block.level;
      headingText = normalized;
      break;
    }
    if (headingIndex < 0 && normalized.contains(wanted)) {
      headingIndex = i;
      headingLevel = block.level;
      headingText = normalized;
    }
  }
  if (headingIndex < 0) {
    return _SectionPick(blocks: blocks, matched: false);
  }
  final List<_ReaderBlock> picked = <_ReaderBlock>[];
  for (int i = headingIndex; i < blocks.length; i++) {
    final _ReaderBlock block = blocks[i];
    if (i > headingIndex && block is _HeadingBlock && block.level <= headingLevel) {
      break;
    }
    picked.add(block);
  }
  return _SectionPick(blocks: picked, matched: headingText.isNotEmpty);
}

/// 归一化分节标题：去空白 + 剥掉尾部序号后缀 `（1/2）` / `(1/2)`。
String _normalizeSectionTitle(String raw) {
  String value = raw.trim();
  value = value.replaceAll(RegExp(r'[（(]\s*\d+\s*/\s*\d+\s*[）)]\s*$'), '');
  return value.trim();
}
