// apps/desktop/lib/src/widgets/learning/learning_study_body.dart
//
// B36 W1（`docs/b36-plan.md` §3 D-36-a…e）：学习页当前节卡片下方的**讲义正文**。
//
// 口径（裁决原文摘要）：
// * 正文**不落库**、不进 schema：每次打开就地读本机文件（D-36-a）；
// * 取文四级回退：`downloadedPath` → `source`（绝对路径）→ `sourceUrl` 自动下载
//   → 提示态（D-36-b）；
// * 分节标题与讲义 `## ` 标题逐字匹配，片后缀 `（1/2）` 先剥掉（D-36-c）；
// * 二进制/网络失败一律收敛成「提示 + 重试」，**不抛到 UI**（D-36-e）。
//
// 可测试性：取文链路整条做成 [learningSectionBodyLoaderProvider]，widget 测试
// 可整体覆写成夹具，不必碰磁盘与 HTTP；纯函数 [loadLearningSectionBody] 也可
// 用注入的 [LearningBodyFileReader] 单测。
import 'dart:async';
import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/learning_store.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../../theme/app_fonts.dart';
import '../../theme/app_tokens.dart';
import 'learning_button_style.dart';
import 'learning_download_service.dart';
import 'learning_study_body_markdown.dart';

/// 读一个本机文件的文本（读不到 / 出错都返回 `null`，不抛）。
typedef LearningBodyFileReader = Future<String?> Function(String path);

/// 自动下载讲义的动作（成功返回本机绝对路径，失败返回 `null`）。
typedef LearningBodyAutoDownload = Future<String?> Function();

/// 取文进度（只用于界面上的「正在读取 / 正在下载」两行文案）。
enum LearningStudyBodyPhase {
  /// 正在读本机文件。
  loading,

  /// 本机没有，正在按 `sourceUrl` 自动下载。
  downloading,
}

/// 取不到正文的原因（决定提示文案与是否给「重试」）。
enum LearningStudyBodyFailureKind {
  /// 资料没有本机文件，也没有下载地址。
  noSource,

  /// 资料声称有本机文件，但文件读不到。
  fileMissing,

  /// 自动下载失败（网络 / 404 / 磁盘）。
  downloadFailed,

  /// 讲义里找不到这一节的标题。
  noMatch,

  /// 标题找到了，但那一节没有正文。
  emptySection,
}

/// 取文结果。
sealed class LearningStudyBodyResult {
  const LearningStudyBodyResult();
}

/// 拿到正文。
final class LearningStudyBodyLoaded extends LearningStudyBodyResult {
  /// 创建「已取到正文」。
  const LearningStudyBodyLoaded({required this.blocks, this.baseUri});

  /// 解析好的块。
  final List<LearningMarkdownBlock> blocks;

  /// 资料来源地址（用于解析图片相对地址）。
  final Uri? baseUri;
}

/// 没取到正文。
final class LearningStudyBodyFailed extends LearningStudyBodyResult {
  /// 创建「没取到正文」。
  const LearningStudyBodyFailed(this.kind);

  /// 失败原因。
  final LearningStudyBodyFailureKind kind;
}

/// 取整套正文链路的入口（widget 测试整体覆写这个）。
typedef LearningSectionBodyLoader =
    Future<LearningStudyBodyResult> Function(
      LearningMaterialData? material,
      String sectionTitle, {
      void Function(LearningStudyBodyPhase phase)? onPhase,
    });

/// 取文里表示「打进安装包的资源」的路径前缀。
///
/// 形如 `asset:assets/learning/actlog_guide.md`（值是 pubspec `assets:` 里登记的
/// 相对路径）。B43 把它加成**最高优先级**一级：随包分发的正文不依赖用户磁盘上
/// 有没有那份文件，也不依赖网络。
const String learningAssetScheme = 'asset:';

/// 默认的「读本机文件」实现。
///
/// 带 [learningAssetScheme] 前缀的走 Flutter 资源（[rootBundle]），其余按本机
/// 绝对路径读；读不到 / 出错一律返回 `null`，不抛。
Future<String?> readLearningBodyFile(String path) async {
  if (path.startsWith(learningAssetScheme)) {
    try {
      return await rootBundle.loadString(
        path.substring(learningAssetScheme.length),
      );
    } on Object {
      return null;
    }
  }
  try {
    final File file = File(path);
    if (!await file.exists()) {
      return null;
    }
    return await file.readAsString();
  } on Object {
    return null;
  }
}

/// 读文件动作（测试可注入）。
final learningBodyFileReaderProvider = Provider<LearningBodyFileReader>((ref) {
  return readLearningBodyFile;
});

/// 取文链路（生产实现）。
///
/// 自动下载复用 B34 的 [downloadLearningMaterial]（同一套落盘 + 落库口径），
/// 分类名取当前分类流里的名字，取不到就交给下载服务回落「未分类」。
final learningSectionBodyLoaderProvider = Provider<LearningSectionBodyLoader>((
  ref,
) {
  final LearningBodyFileReader readFile = ref.watch(
    learningBodyFileReaderProvider,
  );
  return (
    LearningMaterialData? material,
    String sectionTitle, {
    void Function(LearningStudyBodyPhase phase)? onPhase,
  }) async {
    LearningBodyAutoDownload? autoDownload;
    if (material != null && _hasDownloadSource(material)) {
      autoDownload = () async {
        try {
          final Directory root = await ref.read(
            learningDownloadRootProvider.future,
          );
          final LearningRepository repository = ref.read(
            learningRepositoryProvider,
          );
          final List<LearningCategoryData> categories =
              ref.read(learningCategoriesProvider).asData?.value ??
              const <LearningCategoryData>[];
          String? categoryName;
          for (final LearningCategoryData category in categories) {
            if (category.id == material.categoryId) {
              categoryName = category.name;
              break;
            }
          }
          return await downloadLearningMaterial(
            material: material,
            categoryName: categoryName,
            root: root,
            repository: repository,
            client: ref.read(learningHttpClientProvider),
          );
        } on Object {
          return null;
        }
      };
    }
    return loadLearningSectionBody(
      material: material,
      sectionTitle: sectionTitle,
      readFile: readFile,
      autoDownload: autoDownload,
      onPhase: onPhase,
    );
  };
});

/// 纯函数：按四级回退取某一节的 Markdown 正文。
///
/// 任何异常都在这里收敛成 [LearningStudyBodyFailed]，**绝不抛出**。
Future<LearningStudyBodyResult> loadLearningSectionBody({
  required LearningMaterialData? material,
  required String sectionTitle,
  required LearningBodyFileReader readFile,
  LearningBodyAutoDownload? autoDownload,
  void Function(LearningStudyBodyPhase phase)? onPhase,
}) async {
  if (material == null) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.noSource,
    );
  }
  onPhase?.call(LearningStudyBodyPhase.loading);

  final Uri? baseUri = _baseUriOf(material);
  final List<String> candidates = _localCandidates(material);
  bool readAny = false;

  for (final String path in candidates) {
    final String? content = await _tryRead(readFile, path);
    if (content == null) {
      continue;
    }
    readAny = true;
    final List<LearningMarkdownBlock>? blocks = _extractBlocks(
      content,
      sectionTitle,
      baseUri,
    );
    if (blocks == null) {
      // 这个文件里没有这一节，继续看下一个候选。
      continue;
    }
    return _loadedOrEmpty(blocks, baseUri);
  }

  // 读到了文件但都没有这一节 ⇒ 是「找不到」，不是「文件缺失」。
  if (readAny) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.noMatch,
    );
  }

  final LearningBodyAutoDownload? download = autoDownload;
  if (!_hasDownloadSource(material) || download == null) {
    return LearningStudyBodyFailed(
      candidates.isEmpty
          ? LearningStudyBodyFailureKind.noSource
          : LearningStudyBodyFailureKind.fileMissing,
    );
  }

  onPhase?.call(LearningStudyBodyPhase.downloading);
  String? downloadedPath;
  try {
    downloadedPath = await download();
  } on Object {
    downloadedPath = null;
  }
  final String? path = _nonEmpty(downloadedPath);
  if (path == null) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.downloadFailed,
    );
  }
  final String? content = await _tryRead(readFile, path);
  if (content == null) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.downloadFailed,
    );
  }
  final List<LearningMarkdownBlock>? blocks = _extractBlocks(
    content,
    sectionTitle,
    baseUri,
  );
  if (blocks == null) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.noMatch,
    );
  }
  return _loadedOrEmpty(blocks, baseUri);
}

LearningStudyBodyResult _loadedOrEmpty(
  List<LearningMarkdownBlock> blocks,
  Uri? baseUri,
) {
  if (blocks.isEmpty) {
    return const LearningStudyBodyFailed(
      LearningStudyBodyFailureKind.emptySection,
    );
  }
  return LearningStudyBodyLoaded(blocks: blocks, baseUri: baseUri);
}

/// 片后缀：`（1/2）` / `(1/2)`。
///
/// 只剥**数字/数字**的括号：`Day 30｜（无课件图片）` 这类说明括号不动。
final RegExp _sliceSuffixPattern = RegExp(r'[（(]\d+/\d+[）)]\s*$');

/// 讲义里可作为一节起点的标题行（只认 `## `，即 D-36-c 的「只认 2 级」）。
final RegExp _sectionHeadingPattern = RegExp(r'^(#{1,2})\s+(.*)$');

/// 从整篇 Markdown 里抠出 [sectionTitle] 对应的那一节。
///
/// 返回 `null` 表示整篇里没有这个标题；返回空表表示标题在但正文为空。
List<LearningMarkdownBlock>? _extractBlocks(
  String content,
  String sectionTitle,
  Uri? baseUri,
) {
  final String target = stripLearningSectionSliceSuffix(sectionTitle);
  if (target.isEmpty) {
    return null;
  }
  final List<String> lines = content.split(RegExp(r'\r?\n'));
  int start = -1;
  for (int i = 0; i < lines.length; i++) {
    final RegExpMatch? match = _sectionHeadingPattern.firstMatch(lines[i]);
    if (match == null || match.group(1)!.length != 2) {
      continue;
    }
    if (match.group(2)!.trim() == target) {
      start = i + 1;
      break;
    }
  }
  if (start < 0) {
    return null;
  }
  // 一节结束于下一个 1~2 级标题（`###` 及更深的小标题留在本节里）。
  final List<String> body = <String>[];
  for (int i = start; i < lines.length; i++) {
    final RegExpMatch? match = _sectionHeadingPattern.firstMatch(lines[i]);
    if (match != null && match.group(1)!.length <= 2) {
      break;
    }
    body.add(lines[i]);
  }
  return parseLearningMarkdown(body.join('\n'), baseUri: baseUri);
}

/// 去掉标题末尾的片后缀（`Day 1｜xxx（1/2）` → `Day 1｜xxx`）。
String stripLearningSectionSliceSuffix(String title) {
  final String trimmed = title.trim();
  final String stripped = trimmed.replaceFirst(_sliceSuffixPattern, '').trim();
  return stripped.isEmpty ? trimmed : stripped;
}

List<String> _localCandidates(LearningMaterialData material) {
  final List<String> paths = <String>[];
  final String? source = _nonEmpty(material.source);
  // B43：`asset:` 资源排第一 —— 随包分发的正文是权威版本，磁盘副本与下载产物
  // 都只是它缺席时的兜底。
  if (source != null && source.startsWith(learningAssetScheme)) {
    paths.add(source);
  }
  final String? downloaded = _nonEmpty(material.downloadedPath);
  if (downloaded != null) {
    paths.add(downloaded);
  }
  if (source != null && _looksLikeLocalPath(source) && !paths.contains(source)) {
    paths.add(source);
  }
  return paths;
}

bool _hasDownloadSource(LearningMaterialData material) {
  return _nonEmpty(material.sourceUrl) != null;
}

Uri? _baseUriOf(LearningMaterialData material) {
  final String? raw = _nonEmpty(material.sourceUrl);
  if (raw == null) {
    return null;
  }
  final Uri? parsed = Uri.tryParse(raw);
  return parsed != null && parsed.hasScheme ? parsed : null;
}

Future<String?> _tryRead(LearningBodyFileReader readFile, String path) async {
  try {
    final String? content = await readFile(path);
    if (content == null || content.trim().isEmpty) {
      return null;
    }
    return content;
  } on Object {
    return null;
  }
}

String? _nonEmpty(String? value) {
  final String? trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

final RegExp _absolutePathPattern = RegExp(r'^(?:[A-Za-z]:[\\/]|\\\\|/)');

bool _looksLikeLocalPath(String value) => _absolutePathPattern.hasMatch(value);

/// 当前节正文：进度 / 正文 / 提示三态，**不自带滚动**（滚动归外层）。
class LearningStudyBody extends ConsumerStatefulWidget {
  /// 创建正文区。
  const LearningStudyBody({
    super.key,
    required this.material,
    required this.sectionId,
    required this.sectionTitle,
  });

  /// 当前资料（读它身上的 `downloadedPath` / `source` / `sourceUrl`）。
  final LearningMaterialData? material;

  /// 当前节 id（只用于判断「换节了要重读」）。
  final String sectionId;

  /// 当前节标题（与讲义 `## ` 标题逐字匹配）。
  final String sectionTitle;

  @override
  ConsumerState<LearningStudyBody> createState() => _LearningStudyBodyState();
}

class _LearningStudyBodyState extends ConsumerState<LearningStudyBody> {
  int _request = 0;
  LearningStudyBodyPhase _phase = LearningStudyBodyPhase.loading;
  LearningStudyBodyResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LearningStudyBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectionId != widget.sectionId ||
        oldWidget.sectionTitle != widget.sectionTitle ||
        oldWidget.material?.id != widget.material?.id ||
        oldWidget.material?.downloadedPath != widget.material?.downloadedPath) {
      _load();
    }
  }

  void _load() {
    final int request = ++_request;
    _phase = LearningStudyBodyPhase.loading;
    _result = null;
    unawaited(_run(request));
  }

  Future<void> _run(int request) async {
    final LearningSectionBodyLoader loader = ref.read(
      learningSectionBodyLoaderProvider,
    );
    LearningStudyBodyResult result;
    try {
      result = await loader(
        widget.material,
        widget.sectionTitle,
        onPhase: (LearningStudyBodyPhase phase) {
          if (!mounted || request != _request || _phase == phase) {
            return;
          }
          setState(() => _phase = phase);
        },
      );
    } on Object {
      result = const LearningStudyBodyFailed(
        LearningStudyBodyFailureKind.noSource,
      );
    }
    if (!mounted || request != _request) {
      return;
    }
    setState(() {
      _phase = LearningStudyBodyPhase.loading;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    return Column(
      key: const ValueKey<String>('learning-study-body'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[_content(t, l10n)],
    );
  }

  Widget _content(ThemeTokens t, AppLocalizations l10n) {
    final LearningStudyBodyResult? result = _result;
    if (result == null) {
      return _message(
        t: t,
        messageKey: 'learning-study-body-loading',
        text: _phase == LearningStudyBodyPhase.downloading
            ? l10n.learningStudyBodyDownloading
            : l10n.learningStudyBodyLoading,
      );
    }
    if (result is LearningStudyBodyLoaded) {
      if (result.blocks.isEmpty) {
        return _message(
          t: t,
          messageKey: 'learning-study-body-message',
          text: l10n.learningStudyBodyEmptySection,
        );
      }
      return LearningMarkdownView(
        key: const ValueKey<String>('learning-study-body-markdown'),
        blocks: result.blocks,
      );
    }
    final LearningStudyBodyFailureKind kind =
        (result as LearningStudyBodyFailed).kind;
    final bool retryable =
        kind == LearningStudyBodyFailureKind.fileMissing ||
        kind == LearningStudyBodyFailureKind.downloadFailed;
    return _message(
      t: t,
      messageKey: 'learning-study-body-message',
      text: _failureText(l10n, kind),
      retryLabel: retryable ? l10n.learningErrorRetry : null,
      onRetry: retryable ? () => setState(_load) : null,
    );
  }

  Widget _message({
    required ThemeTokens t,
    required String messageKey,
    required String text,
    String? retryLabel,
    VoidCallback? onRetry,
  }) {
    final TextStyle style = TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: AppFonts.fs12,
      height: 1.5,
      color: t.meta,
    );
    return Row(
      key: ValueKey<String>(messageKey),
      children: <Widget>[
        Expanded(child: Text(text, style: style)),
        if (onRetry != null && retryLabel != null) ...<Widget>[
          const SizedBox(width: AppTokens.gapSec),
          TextButton(
            key: const ValueKey<String>('learning-study-body-retry'),
            style: learningTextButtonStyle(context),
            onPressed: onRetry,
            child: Text(retryLabel),
          ),
        ],
      ],
    );
  }
}

String _failureText(AppLocalizations l10n, LearningStudyBodyFailureKind kind) {
  switch (kind) {
    case LearningStudyBodyFailureKind.noSource:
      return l10n.learningStudyBodyNoSource;
    case LearningStudyBodyFailureKind.fileMissing:
      return l10n.learningStudyBodyFileMissing;
    case LearningStudyBodyFailureKind.downloadFailed:
      return l10n.learningStudyBodyDownloadFailed;
    case LearningStudyBodyFailureKind.noMatch:
      return l10n.learningStudyBodyNoMatch;
    case LearningStudyBodyFailureKind.emptySection:
      return l10n.learningStudyBodyEmptySection;
  }
}