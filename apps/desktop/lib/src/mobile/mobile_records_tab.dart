// =============================================================================
// tab 2 · 记录（默认近 30 天，可切自定义区间）（B60 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 搜索 + 四个状态筛选 + 下拉刷新。列表用 `ListView.builder` 惰性构建：
// 头部（标题 / 搜索框 / 筛选 chip）作为前几个 item 参与构建，滚动位置与拆分前
// 一致，但屏幕外的条目不再进 widget 树（B60 T3）。
//
// 搜索框外面套了一层 `Semantics(label: ...)`（B60 T2）：读屏软件报出的是稳定的
// 控件名，而不是 hint 文案；视觉零变化。
//
// B61 T2：副标题右侧两个入口 ——「区间」打开自定义起止日期面板，「新增」打开
// 详情弹层的空态。默认（provider 为 `null`）时副标题与空态文案逐字沿用 B60。
// =============================================================================

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_home.dart';
import 'mobile_strings.dart';

/// 记录页（tab 2）：近 30 天条目，支持搜索、状态筛选与下拉刷新。
class MobileRecordsTab extends ConsumerStatefulWidget {
  /// 构造。
  const MobileRecordsTab({super.key});

  @override
  ConsumerState<MobileRecordsTab> createState() => _RecordsTabState();
}

class _RecordsTabState extends ConsumerState<MobileRecordsTab> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _statusFilter = kMobileRecordFilterAll;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 四个筛选 chip：值直接用 `PlanStatus.code`，这样界面与库里的状态字符串
  /// 是同一个口径，中间不再造一层映射（`all` 是「不过滤」的哨兵值）。
  List<(String, String)> _filters(AppLocalizations t) => <(String, String)>[
        (kMobileRecordFilterAll, t.mobileFilterAll),
        (PlanStatus.pending.code, t.mobileFilterPending),
        (PlanStatus.done.code, t.mobileFilterDone),
        (PlanStatus.cancelled.code, t.mobileFilterDropped),
      ];

  Future<void> _openEntry(PlanItemData entry) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) =>
          MobileEntryDetailSheet(entry: entry),
    );
  }

  /// 自定义区间面板（B61 T2）。校验全在面板内完成，非法区间不写库也不关弹层。
  Future<void> _openRange() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => const MobileRecordsRangeSheet(),
    );
  }

  /// 新增条目（B61 T3）：复用详情弹层的空态，保存即 `create` 一行。
  Future<void> _openNewEntry() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) =>
          const MobileEntryDetailSheet.newEntry(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<PlanItemData>> async =
        ref.watch(mobileHistoryEntriesProvider);
    // `null` = 默认近 30 天；非空 = 用户在区间面板里选定的窗口。
    final MobileDateRange? range = ref.watch(mobileRecordsRangeProvider);
    // 先排序再过滤：过滤只删行、不重排，所以「按日期倒序」在筛选后仍然成立。
    final List<PlanItemData> all = <PlanItemData>[
      ...?async.asData?.value,
    ]..sort((PlanItemData a, PlanItemData b) {
        final int byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
      });
    final List<PlanItemData> rows = filterMobileRecords(
      all,
      query: _query,
      statusFilter: _statusFilter,
    );

    final List<_RecordsRow> items = <_RecordsRow>[
      _HeaderRow(Text(t.mobileRecordsTitle, style: theme.textTheme.titleLarge)),
      const _HeaderRow(SizedBox(height: SpacingTokens.micro)),
      _HeaderRow(
        // 副标题与两个入口同一行：不新增一行垂直高度，列表首屏可视区不变。
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                range == null
                    ? t.mobileRecordsSubtitle
                    : t.mobileRecordsRangeSubtitle(range.start, range.end),
                style: theme.textTheme.bodySmall,
              ),
            ),
            TextButton(
              key: const ValueKey<String>('mobile-records-range'),
              onPressed: _openRange,
              child: Text(t.mobileRecordsRange),
            ),
            TextButton(
              key: const ValueKey<String>('mobile-entry-new'),
              onPressed: _openNewEntry,
              child: Text(t.mobileEntryNew),
            ),
          ],
        ),
      ),
      const _HeaderRow(SizedBox(height: SpacingTokens.md)),
      _HeaderRow(
        Semantics(
          label: t.mobileRecordsSearchLabel,
          child: TextField(
            key: const ValueKey<String>('mobile-records-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: t.mobileRecordsSearchLabel,
              hintText: t.mobileRecordsSearchHint,
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey<String>(
                        'mobile-records-search-clear',
                      ),
                      tooltip: t.mobileRecordsSearchClear,
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
            onChanged: (String value) => setState(() => _query = value),
          ),
        ),
      ),
      const _HeaderRow(SizedBox(height: SpacingTokens.sm)),
      _HeaderRow(
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.xs,
          children: <Widget>[
            for (final (String code, String label) in _filters(t))
              FilterChip(
                key: ValueKey<String>('mobile-records-filter-$code'),
                label: Text(label),
                selected: _statusFilter == code,
                onSelected: (bool selected) {
                  // chip 再点一次不改变口径：四个里总有一个是选中态，
                  // 「取消选中」没有对应的语义。
                  if (!selected) return;
                  setState(() => _statusFilter = code);
                },
              ),
          ],
        ),
      ),
      const _HeaderRow(SizedBox(height: SpacingTokens.sm)),
    ];
    if (async.isLoading && all.isEmpty) {
      items.add(_HeaderRow(Text(t.mobileLoading)));
    } else if (async.hasError) {
      items.add(
        _HeaderRow(
          Text(
            t.mobileLoadFailed('${async.error}'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      );
    } else if (all.isEmpty) {
      items.add(
        _HeaderRow(
          // 窗口内本来就没有：默认态与自定义态的文案分开，否则用户会拿
          // 「近 30 天」的口径去解释一个别的区间。
          Text(
            range == null
                ? t.mobileRecordsEmpty
                : t.mobileRecordsRangeEmpty(range.start, range.end),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    } else if (rows.isEmpty) {
      // 库里有记录、只是被搜索 / 筛选挡住了：文案必须与「窗口内本来就没有」
      // 分开，否则用户会以为记录丢了。
      items.add(
        _HeaderRow(
          Text(t.mobileRecordsNoMatch, style: theme.textTheme.bodyMedium),
        ),
      );
    } else {
      String? lastDate;
      for (final PlanItemData row in rows) {
        if (row.date != lastDate) {
          lastDate = row.date;
          items.add(_DateHeaderRow(row.date));
        }
        items.add(_EntryItemRow(row));
      }
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(mobileHistoryEntriesProvider);
        ref.invalidate(mobileTodayEntriesProvider);
        try {
          await ref.read(mobileHistoryEntriesProvider.future);
        } on Object {
          // 失败由 error 分支展示，下拉动作本身不抛。
        }
      },
      child: ListView.builder(
        key: const ValueKey<String>('mobile-records-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
        itemCount: items.length,
        itemBuilder: (BuildContext context, int index) {
          final _RecordsRow item = items[index];
          return switch (item) {
            _HeaderRow(:final Widget child) => child,
            _DateHeaderRow(:final String date) => Padding(
                padding: const EdgeInsets.only(top: SpacingTokens.lg, bottom: SpacingTokens.xs),
                child: Text(date, style: theme.textTheme.titleSmall),
              ),
            _EntryItemRow(:final PlanItemData entry) => MobileEntryRow(
                // 记录页的 key 与今日页区分：同一条记录会在两个 tab 里同时存在，
                // 共用一个 key 会让测试和命中测试分不清是哪一份。
                key: ValueKey<String>('mobile-records-entry-${entry.id}'),
                entry: entry,
                statusLabel: t.mobileStatusLabel(entry.status),
                onTap: () => _openEntry(entry),
              ),
          };
        },
      ),
    );
  }
}

// =============================================================================
// 惰性列表的行模型（B60 T3）
// =============================================================================
// 头部控件也包成 item，因此 `ListView.builder` 的 index 与拆分前的 children
// 顺序一一对应：滚动位置、下拉刷新与视觉顺序都不变，差别只在屏幕外的条目
// 不再被构建。

sealed class _RecordsRow {
  const _RecordsRow();
}

final class _HeaderRow extends _RecordsRow {
  const _HeaderRow(this.child);

  final Widget child;
}

final class _DateHeaderRow extends _RecordsRow {
  const _DateHeaderRow(this.date);

  final String date;
}

final class _EntryItemRow extends _RecordsRow {
  const _EntryItemRow(this.entry);

  final PlanItemData entry;
}