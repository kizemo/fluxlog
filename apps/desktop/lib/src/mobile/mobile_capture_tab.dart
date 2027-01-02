// =============================================================================
// tab 3 · 快速记一条（B60 W1 从 mobile_home.dart 拆出）
// =============================================================================
// 写库之后立刻按同一日期读回：只有「写得进去 + 读得出来」才展示成功卡片，
// 读不回来直接抛 `StateError`，由外层 catch 变成内联错误（不吞异常）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 快速记录页（tab 3）：写下标题 / 备注，落库后回读并展示结果。
class MobileCaptureTab extends ConsumerStatefulWidget {
  /// 构造。
  const MobileCaptureTab({super.key});

  @override
  ConsumerState<MobileCaptureTab> createState() => _CaptureTabState();
}

class _CaptureTabState extends ConsumerState<MobileCaptureTab> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _detail = TextEditingController();
  bool _saving = false;
  String? _error;
  PlanItemData? _readBack;

  @override
  void dispose() {
    _title.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final AppLocalizations t = L10nScope.of(context);
    final String title = _title.text.trim();
    final String detail = _detail.text.trim();
    if (title.isEmpty) {
      setState(() => _error = t.mobileCaptureEmptyTitle);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final String date = ref.read(todayProvider);
      final PlanItemRepository repo = ref.read(repositoriesProvider).planItem;
      final String id = await repo.create(
        date: date,
        title: title,
        detail: detail,
      );
      // 写完立刻按同一日期读回来 —— 「写进去了」+「读得出来」才算能记。
      final List<PlanItemData> rows = await repo.listByDate(date);
      PlanItemData? row;
      for (final PlanItemData candidate in rows) {
        if (candidate.id == id) {
          row = candidate;
          break;
        }
      }
      if (row == null) {
        throw StateError('created id=$id not found after read-back');
      }
      ref.invalidate(mobileTodayEntriesProvider);
      ref.invalidate(mobileHistoryEntriesProvider);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _readBack = row;
        _title.clear();
        _detail.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t.mobileCaptureSaved)),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = t.mobileCaptureFailed('$error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final PlanItemData? readBack = _readBack;
    return ListView(
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(t.mobileCaptureTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: SpacingTokens.micro),
        Text(t.mobileCaptureSubtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: SpacingTokens.lg),
        TextField(
          key: const ValueKey<String>('mobile-capture-title'),
          controller: _title,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: t.mobileCaptureHint,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: SpacingTokens.md),
        TextField(
          key: const ValueKey<String>('mobile-capture-detail'),
          controller: _detail,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: t.mobileCaptureDetailHint,
            border: const OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: SpacingTokens.lg),
        FilledButton(
          key: const ValueKey<String>('mobile-capture-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? t.mobileCaptureSaving : t.mobileCaptureSave),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.md),
          Text(
            _error!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        if (readBack != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.lg),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(SpacingTokens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    t.mobileCaptureReadBack(readBack.title),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: SpacingTokens.xs),
                  Text(
                    '${readBack.date} · ${t.mobileStatusLabel(readBack.status)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}