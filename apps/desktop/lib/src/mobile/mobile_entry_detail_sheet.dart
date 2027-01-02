// =============================================================================
// 条目详情弹层（B60 W1 从 mobile_home.dart 拆出）
// =============================================================================
// B61 T3 起兼任「新增」入口：`MobileEntryDetailSheet.newEntry()` 没有条目，
// 只保留标题 / 备注 + 保存，保存走 `PlanItemRepository.create` 新建一行。
// 编辑模式下的一切行为（三个状态按钮、改标题备注、软删除）保持原样。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';

/// 条目详情弹层：编辑标题 / 备注、标记完成 / 已取消、二次确认后软删除；
/// 新增模式只写一行新条目。
///
/// 每次操作都走仓储真写库，成功后同时刷新记录页与今日概览；失败一律
/// 内联提示 + `SnackBar`，不吞异常（与今日页的习惯打卡同一写法）。
class MobileEntryDetailSheet extends ConsumerStatefulWidget {
  /// 编辑既有条目。
  const MobileEntryDetailSheet({super.key, required this.entry});

  /// 新增模式：没有条目，保存即新建。
  const MobileEntryDetailSheet.newEntry({super.key}) : entry = null;

  /// 要编辑的条目；`null` 表示新增模式（软删除 / 改状态都只认它的 `id`）。
  final PlanItemData? entry;

  @override
  ConsumerState<MobileEntryDetailSheet> createState() =>
      _EntryDetailSheetState();
}

class _EntryDetailSheetState extends ConsumerState<MobileEntryDetailSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.entry?.title ?? '');
  late final TextEditingController _detail =
      TextEditingController(text: widget.entry?.detail ?? '');
  bool _busy = false;
  String? _error;

  /// 新增模式没有既有行：标题、副行与三个状态按钮整体不出现。
  bool get _isNew => widget.entry == null;

  /// 编辑专用动作（改状态 / 软删除）的目标 id。新增模式没有这一行，
  /// 走到这里就是接线错误，直接抛而不是静默写库。
  String get _entryId {
    final PlanItemData? entry = widget.entry;
    if (entry == null) {
      throw StateError('edit-only action used in new-entry mode');
    }
    return entry.id;
  }

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    super.dispose();
  }

  /// 一次改动同时影响两个列表：记录页（30 天）与今日概览（当天）。
  void _refreshLists() {
    ref.invalidate(mobileHistoryEntriesProvider);
    ref.invalidate(mobileTodayEntriesProvider);
  }

  Future<void> _save() async {
    final AppLocalizations t = L10nScope.of(context);
    final String title = _title.text.trim();
    final String detail = _detail.text.trim();
    if (title.isEmpty) {
      // 仓储层的 `setTitle` 明确不校验空串（空串是界面决策）；标题为空
      // 会变成列表里一条没有内容的行，所以必须在写库前挡住。
      setState(() => _error = t.mobileCaptureEmptyTitle);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final PlanItemRepository repo = ref.read(repositoriesProvider).planItem;
    try {
      if (_isNew) {
        // 新增：`create` 只回传新行 id。写库后立刻按当天回读，确认这一行
        // 真的在库里（与捕获页同一口径），再刷新列表。
        final String date = ref.read(todayProvider);
        final String id = await repo.create(
          date: date,
          title: title,
          detail: detail,
        );
        final List<PlanItemData> rows = await repo.listByDate(date);
        if (!rows.any((PlanItemData row) => row.id == id)) {
          throw StateError('created id=$id not found after read-back');
        }
      } else {
        await repo.setTitle(_entryId, title);
        await repo.setDetail(_entryId, detail);
      }
      _refreshLists();
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileCaptureSaved)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileEntrySaveFailed('$error');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.mobileEntrySaveFailed('$error'))),
      );
    }
  }

  Future<void> _setStatus(PlanStatus status) async {
    final AppLocalizations t = L10nScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(repositoriesProvider)
          .planItem
          .setStatus(_entryId, status);
      _refreshLists();
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            t.mobileEntryMarked(t.mobileStatusLabel(status.code)),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileEntryStatusFailed('$error');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.mobileEntryStatusFailed('$error'))),
      );
    }
  }

  Future<void> _confirmDelete() async {
    final AppLocalizations t = L10nScope.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(t.mobileEntryDeleteTitle),
        content: Text(t.mobileEntryDeleteBody),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('mobile-entry-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(t.mobileEntryCancel),
          ),
          FilledButton(
            key: const ValueKey<String>('mobile-entry-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(t.mobileEntryDelete),
          ),
        ],
      ),
    );
    // 取消 / 点外部关闭都返回 null：一个字节都不写。
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoriesProvider).planItem.softDelete(_entryId);
      _refreshLists();
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileEntryDeleted)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileEntryDeleteFailed('$error');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.mobileEntryDeleteFailed('$error'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final PlanItemData? entry = widget.entry;
    return Padding(
      key: const ValueKey<String>('mobile-entry-sheet'),
      // 键盘顶起来时把弹层整体抬高，避免输入框被输入法盖住。
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            Text(
              _isNew ? t.mobileEntryNewTitle : t.mobileEntrySheetTitle,
              style: theme.textTheme.titleLarge,
            ),
            // 日期 + 状态只对既有条目有意义：新增行还没有 date / status。
            if (entry != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.xs),
              Text(
                '${entry.date} · ${t.mobileStatusLabel(entry.status)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: SpacingTokens.lg),
            TextField(
              key: const ValueKey<String>('mobile-entry-title'),
              controller: _title,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: t.mobileEntryTitleLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-entry-detail'),
              controller: _detail,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: t.mobileEntryDetailLabel,
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.md),
              Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: SpacingTokens.lg),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              children: <Widget>[
                FilledButton(
                  key: const ValueKey<String>('mobile-entry-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(t.mobileEntrySave),
                ),
                // 新增模式下这三件事都没有对象：已完成 / 已取消会作用到哪一行？
                // 软删除更是无行可删，所以整体不渲染而不是置灰。
                if (!_isNew) ...<Widget>[
                  OutlinedButton(
                    key: const ValueKey<String>('mobile-entry-mark-done'),
                    onPressed: _busy ? null : () => _setStatus(PlanStatus.done),
                    child: Text(t.mobileEntryMarkDone),
                  ),
                  OutlinedButton(
                    key: const ValueKey<String>('mobile-entry-mark-dropped'),
                    onPressed:
                        _busy ? null : () => _setStatus(PlanStatus.cancelled),
                    child: Text(t.mobileEntryMarkDropped),
                  ),
                  TextButton(
                    key: const ValueKey<String>('mobile-entry-delete'),
                    onPressed: _busy ? null : _confirmDelete,
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    child: Text(t.mobileEntryDelete),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}