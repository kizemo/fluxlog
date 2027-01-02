// =============================================================================
// B120 / B121 · 桌面端全局检索弹层（v2）
// =============================================================================
// 壳级快捷键 `Ctrl+F` 打开本弹层（`ShellHost` 的 `Shortcuts` 绑定）。
//  - 输入防抖：输入变化后延迟 `kGlobalSearchDebounceMs` 再检索；新输入 / 清空
//    / dispose 会取消未到期定时器；空查询立即清空结果不等待；
//  - 每次输入递增 generation，异步结果回来时若 generation 已过期一律丢弃，
//    防止旧查询覆盖新查询；
//  - 空查询 / 无结果 / 加载态各自独立提示；
//  - 命中按九组顺序展示（日志 → 计划条目 → 待办池 → 目标 → 项目 → 学习资料
//    → 习惯 → 循环任务 → 联系人纪念日），标题与片段里命中词高亮加粗着色；
//  - 点击行（或按 Enter 打开当前选中项）后关闭弹层，由 `onSelected` 回调让壳跳转；
//  - B122：每组默认预览前 5 条，超过 5 条可「查看全部 / 收起」；键盘
//    ArrowDown / ArrowUp 在当前可见命中里移动选中（夹紧不循环），Enter 打开
//    当前选中项；新查询结果到达时重置选中与展开状态；
//  - Esc 关闭由 `ModalRoute` 默认提供（与其它弹层一致）。
// =============================================================================

import 'dart:async';

import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/global_search.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';

/// 打开全局检索弹层；选中某条命中后通过 [onSelected] 通知调用方跳转。
Future<void> showGlobalSearchDialog(
  BuildContext context, {
  required ValueChanged<GlobalSearchHit> onSelected,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => GlobalSearchDialog(onSelected: onSelected),
  );
}

/// 全局检索弹层。
class GlobalSearchDialog extends ConsumerStatefulWidget {
  /// 创建检索弹层。
  const GlobalSearchDialog({required this.onSelected, super.key});

  /// 选中一条命中后的回调（弹层已先关闭）。
  final ValueChanged<GlobalSearchHit> onSelected;

  @override
  ConsumerState<GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends ConsumerState<GlobalSearchDialog> {
  final TextEditingController _controller = TextEditingController();

  /// 输入防抖定时器（输入变化 / 清空 / dispose 时取消）。
  Timer? _debounce;

  /// 查询代次：每次输入 +1；异步结果回来时不匹配当前代次就丢弃。
  int _generation = 0;

  /// 当前正在检索（有未完成的查询）。
  bool _loading = false;

  /// 当前已生效的查询词（去首尾空白）。
  String _query = '';

  /// 当前检索结果。
  GlobalSearchResult _result = GlobalSearchResult.empty;

  /// 当前选中项在「可见命中」扁平列表里的下标（默认 0 = 第一条）。
  int _selectedIndex = 0;

  /// 当前已展开「查看全部」的分组集合（新查询结果到达时清空）。
  Set<GlobalSearchCategory> _expandedGroups = <GlobalSearchCategory>{};

  /// 当前选中行外层的键，用于自动滚动使其可见。
  final GlobalKey _selectedRowKey = GlobalKey();

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    _debounce?.cancel();
    final int generation = ++_generation;
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _loading = false;
        _query = '';
        _result = GlobalSearchResult.empty;
        _selectedIndex = 0;
        _expandedGroups = <GlobalSearchCategory>{};
      });
      return;
    }
    setState(() {
      _loading = true;
      _query = trimmed;
      _selectedIndex = 0;
      _expandedGroups = <GlobalSearchCategory>{};
    });
    _debounce = Timer(
      const Duration(milliseconds: kGlobalSearchDebounceMs),
      () {
        if (!mounted || generation != _generation) {
          return;
        }
        final FluxLogRepositories repos = ref.read(repositoriesProvider);
        final String todayIso = ref.read(todayProvider);
        unawaited(_run(generation, repos, todayIso, raw));
      },
    );
  }

  Future<void> _run(
    int generation,
    FluxLogRepositories repos,
    String todayIso,
    String raw,
  ) async {
    GlobalSearchResult result;
    try {
      result = await searchGlobal(
        repos: repos,
        todayIso: todayIso,
        query: raw,
      );
    } on Object {
      result = GlobalSearchResult.empty;
    }
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _loading = false;
      _result = result;
      _selectedIndex = 0;
      _expandedGroups = <GlobalSearchCategory>{};
    });
  }

  /// 打开当前可见命中里的选中项（默认为第一条）；无可见命中时不动作。
  void _openSelected() {
    final List<GlobalSearchHit> visible =
        visibleSearchHits(_result, _expandedGroups);
    if (visible.isEmpty) {
      return;
    }
    final int index =
        clampSearchSelectionIndex(_selectedIndex, 0, visible.length);
    _select(visible[index]);
  }

  /// 在当前可见命中里上下移动选中项（边界夹紧、不循环）。
  void _moveSelection(int delta) {
    final List<GlobalSearchHit> visible =
        visibleSearchHits(_result, _expandedGroups);
    if (visible.isEmpty) {
      return;
    }
    final int next =
        clampSearchSelectionIndex(_selectedIndex, delta, visible.length);
    if (next == _selectedIndex) {
      return;
    }
    setState(() => _selectedIndex = next);
    _revealSelectedRow();
  }

  /// 展开 / 收起某一组；收起后若选中项落到可见范围外则夹回末项。
  void _toggleGroup(GlobalSearchCategory category) {
    setState(() {
      final Set<GlobalSearchCategory> next =
          <GlobalSearchCategory>{..._expandedGroups};
      if (!next.add(category)) {
        next.remove(category);
      }
      _expandedGroups = next;
      final int length =
          visibleSearchHits(_result, _expandedGroups).length;
      if (length <= 0) {
        _selectedIndex = 0;
      } else if (_selectedIndex >= length) {
        _selectedIndex = length - 1;
      } else if (_selectedIndex < 0) {
        _selectedIndex = 0;
      }
    });
    _revealSelectedRow();
  }

  /// 选中项变化后自动滚动使其可见。
  void _revealSelectedRow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final BuildContext? selectedContext = _selectedRowKey.currentContext;
      if (selectedContext == null) {
        return;
      }
      Scrollable.ensureVisible(selectedContext, alignment: 0.5);
    });
  }

  void _select(GlobalSearchHit hit) {
    Navigator.of(context).pop();
    widget.onSelected(hit);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    // 方向键绑定放在弹层内层（TextField 的焦点节点之下也有本 Shortcuts 作为
    // 更近的祖先），这样输入框聚焦时也能接管 ArrowUp / ArrowDown 做选择。
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveSelection(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveSelection(-1),
      },
      child: Dialog(
        key: const ValueKey<String>('global-search-dialog'),
        backgroundColor: t.paper,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(SpacingTokens.xl),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radius),
          side: BorderSide(color: t.hair, width: 1),
        ),
        child: SizedBox(
          width: 560,
          child: Padding(
            padding: const EdgeInsets.all(SpacingTokens.loose),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  l10n.shellKeySearch,
                  style: TextStyle(
                    fontFamily: AppFonts.display,
                    fontFamilyFallback: AppFonts.displayFallback,
                    fontSize: AppFonts.fs15,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: SpacingTokens.md),
                TextField(
                  key: const ValueKey<String>('global-search-field'),
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                  onSubmitted: (_) => _openSelected(),
                  style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
                  decoration: _fieldDecoration(l10n.shellSearchHint, t),
                ),
                const SizedBox(height: SpacingTokens.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: _buildBody(l10n, t),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AppLocalizations l10n, ThemeTokens t) {
    if (_query.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
        child: Text(
          l10n.shellSearchEmptyQuery,
          key: const ValueKey<String>('global-search-empty-query'),
          style: _bodyStyle(size: AppFonts.fs12_5, color: t.faint),
        ),
      );
    }
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
        child: Row(
          key: const ValueKey<String>('global-search-loading'),
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(l10n.shellSearchLoading, style: _bodyStyle(color: t.faint)),
          ],
        ),
      );
    }
    if (_result.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SpacingTokens.lg),
        child: Text(
          l10n.shellSearchNoResults,
          key: const ValueKey<String>('global-search-no-results'),
          style: _bodyStyle(size: AppFonts.fs12_5, color: t.faint),
        ),
      );
    }
    int flatIndex = 0;
    final List<Widget> groups = <Widget>[];
    for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
      final List<GlobalSearchHit> all = _result.groupOf(category);
      if (all.isEmpty) {
        continue;
      }
      final bool expanded = _expandedGroups.contains(category);
      final List<GlobalSearchHit> shown = expanded
          ? all
          : all.take(kGlobalSearchGroupPreviewCount).toList(growable: false);
      groups.add(
        _buildGroup(
          _categoryTitle(category, l10n),
          _categoryKey(category),
          category,
          all.length,
          shown,
          flatIndex,
          expanded,
          l10n,
          t,
        ),
      );
      flatIndex += shown.length;
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: groups,
      ),
    );
  }

  String _categoryKey(GlobalSearchCategory category) {
    return switch (category) {
      GlobalSearchCategory.log => 'log',
      GlobalSearchCategory.planItem => 'plan',
      GlobalSearchCategory.todo => 'todo',
      GlobalSearchCategory.goal => 'goal',
      GlobalSearchCategory.project => 'project',
      GlobalSearchCategory.learning => 'learning',
      GlobalSearchCategory.habit => 'habit',
      GlobalSearchCategory.recurringTask => 'recurring',
      GlobalSearchCategory.contactEvent => 'contact',
    };
  }

  String _categoryTitle(
    GlobalSearchCategory category,
    AppLocalizations l10n,
  ) {
    return switch (category) {
      GlobalSearchCategory.log => l10n.shellSearchGroupLog,
      GlobalSearchCategory.planItem => l10n.shellSearchGroupPlan,
      GlobalSearchCategory.todo => l10n.shellSearchGroupTodo,
      GlobalSearchCategory.goal => l10n.shellSearchGroupGoal,
      GlobalSearchCategory.project => l10n.shellSearchGroupProject,
      GlobalSearchCategory.learning => l10n.shellSearchGroupLearning,
      GlobalSearchCategory.habit => l10n.shellSearchGroupHabit,
      GlobalSearchCategory.recurringTask => l10n.shellSearchGroupRecurring,
      GlobalSearchCategory.contactEvent => l10n.shellSearchGroupContact,
    };
  }

  Widget _buildGroup(
    String title,
    String keySuffix,
    GlobalSearchCategory category,
    int totalCount,
    List<GlobalSearchHit> shown,
    int startIndex,
    bool expanded,
    AppLocalizations l10n,
    ThemeTokens t,
  ) {
    if (shown.isEmpty) {
      return const SizedBox.shrink();
    }
    final bool canToggle = totalCount > kGlobalSearchGroupPreviewCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: SpacingTokens.xs),
            child: Text(
              title,
              key: ValueKey<String>('global-search-group-$keySuffix'),
              style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
            ),
          ),
          for (int i = 0; i < shown.length; i++)
            _buildHitRow(shown[i], t, startIndex + i, l10n),
          if (canToggle)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: ValueKey<String>('global-search-toggle-$keySuffix'),
                onPressed: () => _toggleGroup(category),
                style: TextButton.styleFrom(
                  foregroundColor: t.accentInk,
                  padding: const EdgeInsets.symmetric(
                    horizontal: SpacingTokens.xs,
                    vertical: SpacingTokens.micro,
                  ),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: AppFonts.fs12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  expanded ? l10n.shellSearchCollapse : l10n.shellSearchShowAll,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHitRow(
    GlobalSearchHit hit,
    ThemeTokens t,
    int flatIndex,
    AppLocalizations l10n,
  ) {
    final String categoryKey = _categoryKey(hit.category);
    final String? title = hit.title;
    final bool selected = flatIndex == _selectedIndex;
    // 附加上下文码（B124）：只有联系人纪念日带类型码，**由界面层本地化**，
    // 数据层不硬编码中文（英文界面不能串中文）。
    final String? detailLabel =
        hit.category == GlobalSearchCategory.contactEvent && hit.detail != null
            ? l10n.contactEventTypeLabel(hit.detail!)
            : null;
    Widget row = Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.fine),
      child: Material(
        color: selected ? t.inkWash : t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: InkWell(
          key: ValueKey<String>('global-search-hit-$categoryKey-${hit.id}'),
          borderRadius: BorderRadius.circular(AppTokens.radius),
          onTap: () => _select(hit),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              color: selected ? t.inkWash : null,
              border: Border.all(
                color: selected ? t.accent : t.hairSoft,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    if (hit.date != null) ...<Widget>[
                      Text(hit.date!, style: _monoStyle(color: t.faint)),
                      const SizedBox(width: 8),
                    ],
                    if (title != null && title.isNotEmpty)
                      Expanded(
                        child: Text.rich(
                          _highlightSpan(
                            title,
                            _bodyStyle(size: AppFonts.fs12_5, color: t.ink),
                            t.accentInk,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (detailLabel != null) ...<Widget>[
                      const SizedBox(width: 8),
                      Text(
                        detailLabel,
                        key: ValueKey<String>(
                          'global-search-hit-label-$categoryKey-${hit.id}',
                        ),
                        style: _bodyStyle(size: AppFonts.fs10_5, color: t.faint),
                      ),
                    ],
                  ],
                ),
                if (hit.snippet.isNotEmpty) ...<Widget>[
                  const SizedBox(height: SpacingTokens.micro),
                  Text.rich(
                    _highlightSpan(
                      hit.snippet,
                      _bodyStyle(size: AppFonts.fs11_5, color: t.meta),
                      t.accentInk,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (selected) {
      row = KeyedSubtree(
        key: _selectedRowKey,
        child: KeyedSubtree(
          key: ValueKey<String>(
            'global-search-selected-$categoryKey-${hit.id}',
          ),
          child: row,
        ),
      );
    }
    return row;
  }

  /// 把 [text] 按当前查询词切成高亮段（命中段加粗 + 赭石文字色）。
  TextSpan _highlightSpan(String text, TextStyle style, Color matchColor) {
    final List<SearchHighlightSegment> segments =
        splitHighlightSegments(text, _query);
    if (segments.isEmpty) {
      return TextSpan(text: text, style: style);
    }
    final bool anyMatch =
        segments.any((SearchHighlightSegment segment) => segment.isMatch);
    if (!anyMatch) {
      return TextSpan(text: text, style: style);
    }
    return TextSpan(
      style: style,
      children: <InlineSpan>[
        for (final SearchHighlightSegment segment in segments)
          TextSpan(
            text: segment.text,
            style: segment.isMatch
                ? style.copyWith(
                    color: matchColor,
                    fontWeight: FontWeight.w700,
                  )
                : null,
          ),
      ],
    );
  }
}

/// 输入框统一外观：4px 圆角 + `hair-strong` 边 + `card` 底。
InputDecoration _fieldDecoration(String hint, ThemeTokens tokens) {
  OutlineInputBorder border(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTokens.radius),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hint,
    hintStyle: _bodyStyle(size: AppFonts.fs13, color: tokens.faint),
    isDense: true,
    filled: true,
    fillColor: tokens.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.snug),
    border: border(tokens.hairStrong),
    enabledBorder: border(tokens.hairStrong),
    focusedBorder: border(tokens.ink, width: 1.5),
  );
}

/// 正文字体样式（`AppFonts.body` + 兜底族）。
TextStyle _bodyStyle({
  double size = AppFonts.fs12_5,
  required Color color,
}) {
  return TextStyle(
    fontFamily: AppFonts.body,
    fontFamilyFallback: AppFonts.bodyFallback,
    fontSize: size,
    color: color,
    height: 1.45,
  );
}

/// 数字/元信息字体样式（`AppFonts.mono` + `tabular-nums`）。
TextStyle _monoStyle({double size = AppFonts.fs11, required Color color}) {
  return TextStyle(
    fontFamily: AppFonts.mono,
    fontFamilyFallback: AppFonts.monoFallback,
    fontSize: size,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );
}
