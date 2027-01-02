// =============================================================================
// 移动端待办池弹层（B63 W2 · A）
// =============================================================================
// 三件事：
//   * 新建待办：标题 / 预估 / 到期 / 四象限 / 「同时捞入今日」；
//   * 查看详情：只读字段 + 动作（完成 / 捞入 / 删除）；
//   * 写库动作：全部走 `repositoriesProvider` 的 `repos.todo.*`，
//     **不直接执行 `db.execute`**（裸写会让同步侧看不到）。
//
// 状态口径不另起一套：状态显示用 `TodoStatus.code`，象限显示用
// `Quadrant.code`，文案映射只在 `mobile_strings.dart`。
//
// 数据层**没有** `TodoRepository.update(...)`：所以详情弹层只做「看 + 动作」，
// 不做「编辑保存」，不造一条仓储里不存在写路径。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';

// =============================================================================
// 写库动作（界面与测试共用同一入口）
// =============================================================================

/// 切换待办的完成状态：`done` → `open`（撤销），其余 → `done`。
///
/// 写库走 `markUndone` / `markDone`；随后 invalidate 池子与今日计划 ——
/// 待办状态本身不影响计划行，但「捞入」动作会建计划行，统一刷一次最省心。
Future<void> mobileToggleTodoDone(WidgetRef ref, Todo todo) async {
  final TodoRepository repo = ref.read(repositoriesProvider).todo;
  if (todo.status == TodoStatus.done) {
    await repo.markUndone(todo.id);
  } else {
    await repo.markDone(todo.id);
  }
  ref.invalidate(mobileTodosProvider);
  ref.invalidate(mobileTodayEntriesProvider);
}

/// 把待办捞进 [date] 当天的计划（`source_type='todo'`，不改待办完成态）。
Future<void> mobilePullTodoToDate(
  WidgetRef ref,
  Todo todo,
  String date,
) async {
  await ref.read(repositoriesProvider).todo.pullToPlan(todo.id, date);
  ref.invalidate(mobileTodosProvider);
  ref.invalidate(mobileTodayEntriesProvider);
}

/// 软删除待办（写墓碑，不物理删除）。
Future<void> mobileDeleteTodo(WidgetRef ref, Todo todo) async {
  await ref.read(repositoriesProvider).todo.softDelete(todo.id);
  ref.invalidate(mobileTodosProvider);
  ref.invalidate(mobileTodayEntriesProvider);
}

// =============================================================================
// 新建待办弹层
// =============================================================================

/// 打开「新建待办」弹层。
Future<void> showMobileTodoCreateSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext context) => const MobileTodoCreateSheet(),
  );
}

/// 「新建待办」弹层。
///
/// 校验全部在写库之前做（标题非空、预估 0..1440、到期日 `YYYY-MM-DD`）：
/// 空标题会被仓储以 `ArgumentError` 拒绝，这里先挡是为了给出一句可读文案，
/// 而不是把异常原文甩给用户。
class MobileTodoCreateSheet extends ConsumerStatefulWidget {
  /// 构造。
  const MobileTodoCreateSheet({super.key});

  @override
  ConsumerState<MobileTodoCreateSheet> createState() =>
      _MobileTodoCreateSheetState();
}

class _MobileTodoCreateSheetState extends ConsumerState<MobileTodoCreateSheet> {
  static const List<String> _quadrantCodes = <String>['Q1', 'Q2', 'Q3', 'Q4'];

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _estimateCtrl = TextEditingController();
  final TextEditingController _dueCtrl = TextEditingController();

  String _quadrant = 'Q4';
  bool _pullToday = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _estimateCtrl.dispose();
    _dueCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final AppLocalizations t = L10nScope.of(context);
    final String title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = t.mobileTodoTitleRequired);
      return;
    }

    final String estimateText = _estimateCtrl.text.trim();
    int? estimate;
    if (estimateText.isNotEmpty) {
      final int? parsed = int.tryParse(estimateText);
      if (parsed == null || parsed < 0 || parsed > 1440) {
        setState(() => _error = t.mobileTodoEstimateInvalid);
        return;
      }
      estimate = parsed;
    }

    final String due = _dueCtrl.text.trim();
    if (due.isNotEmpty && !mobileIsCalendarDate(due)) {
      setState(() => _error = t.mobileTodoDueInvalid);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final TodoRepository repo = ref.read(repositoriesProvider).todo;
      final String id = await repo.create(
        title: title,
        estMinutes: estimate,
        dueDate: due.isEmpty ? null : due,
        quadrant: _quadrant,
      );
      if (_pullToday) {
        await repo.pullToPlan(id, ref.read(todayProvider));
      }
      ref.invalidate(mobileTodosProvider);
      ref.invalidate(mobileTodayEntriesProvider);
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(t.mobileTodoCreated)));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = t.mobileTodoSaveFailed('$error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: const ValueKey<String>('mobile-todo-create-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(t.mobileTodoCreateTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: SpacingTokens.md),
            TextField(
              key: const ValueKey<String>('mobile-todo-title'),
              controller: _titleCtrl,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: t.mobileTodoFieldTitle),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('mobile-todo-estimate'),
              controller: _estimateCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: t.mobileTodoFieldEstimate,
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('mobile-todo-due'),
              controller: _dueCtrl,
              decoration: InputDecoration(labelText: t.mobileTodoFieldDue),
            ),
            const SizedBox(height: SpacingTokens.md),
            Text(
              t.mobileTodoFieldQuadrant,
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: SpacingTokens.xs),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.xs,
              children: <Widget>[
                for (final String code in _quadrantCodes)
                  ChoiceChip(
                    key: ValueKey<String>('mobile-todo-quadrant-$code'),
                    label: Text(t.mobileQuadrantLabel(code)),
                    selected: _quadrant == code,
                    onSelected: (bool selected) {
                      if (!selected) return;
                      setState(() => _quadrant = code);
                    },
                  ),
              ],
            ),
            const SizedBox(height: SpacingTokens.xs),
            SwitchListTile(
              key: const ValueKey<String>('mobile-todo-pull-today'),
              value: _pullToday,
              contentPadding: EdgeInsets.zero,
              title: Text(t.mobileTodoPullToday),
              onChanged: (bool value) => setState(() => _pullToday = value),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.xs),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: SpacingTokens.sm),
            FilledButton(
              key: const ValueKey<String>('mobile-todo-save'),
              onPressed: _busy ? null : _save,
              child: Text(t.mobileTodoSave),
            ),
            const SizedBox(height: SpacingTokens.xs),
            TextButton(
              key: const ValueKey<String>('mobile-todo-cancel'),
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: Text(t.mobileTodoCancel),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 详情弹层
// =============================================================================

/// 打开「待办详情」弹层。
Future<void> showMobileTodoDetailSheet(BuildContext context, Todo todo) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? child) {
        final List<Todo> rows =
            ref.watch(mobileTodosProvider).asData?.value ?? const <Todo>[];
        final Todo current = rows.firstWhere(
          (Todo row) => row.id == todo.id,
          orElse: () => todo,
        );
        return _MobileTodoDetailBody(todo: current);
      },
    ),
  );
}

class _MobileTodoDetailBody extends ConsumerWidget {
  const _MobileTodoDetailBody({required this.todo});

  final Todo todo;

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    final AppLocalizations t = L10nScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    try {
      await mobileToggleTodoDone(ref, todo);
      if (!context.mounted) return;
      navigator.pop();
    } on Object catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileTodoToggleFailed('$error'))),
      );
    }
  }

  Future<void> _plan(BuildContext context, WidgetRef ref) async {
    final AppLocalizations t = L10nScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final String date = ref.read(todayProvider);
    try {
      await mobilePullTodoToDate(ref, todo, date);
      if (!context.mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileTodoPlanned(date))),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileTodoPlanFailed('$error'))),
      );
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final AppLocalizations t = L10nScope.of(context);
    final bool confirmed = await _confirmTodoDelete(context, t, todo);
    if (!confirmed || !context.mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    try {
      await mobileDeleteTodo(ref, todo);
      if (!context.mounted) return;
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(t.mobileTodoDeleted)));
    } on Object catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t.mobileTodoDeleteFailed('$error'))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final bool done = todo.status == TodoStatus.done;
    final String quadrant = todo.quadrant == null
        ? t.mobileTodoNotSet
        : t.mobileQuadrantLabel(todo.quadrant!.code);
    final String estimate = todo.estMinutes == null
        ? t.mobileTodoNotSet
        : t.mobileTodoMinutes(todo.estMinutes!);
    return Padding(
      key: const ValueKey<String>('mobile-todo-detail-sheet'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.sm, SpacingTokens.lg, SpacingTokens.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(t.mobileTodoDetailTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: SpacingTokens.sm),
            Text(todo.title, style: theme.textTheme.titleMedium),
            if (todo.detail.isNotEmpty) ...<Widget>[
              const SizedBox(height: SpacingTokens.xs),
              Text(todo.detail, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: SpacingTokens.md),
            _TodoDetailRow(
              label: t.mobileTodoLabelStatus,
              value: t.mobileTodoStatusLabel(todo.status.code),
            ),
            _TodoDetailRow(
              label: t.mobileTodoLabelQuadrant,
              value: quadrant,
            ),
            _TodoDetailRow(
              label: t.mobileTodoLabelDue,
              value: todo.dueDate ?? t.mobileTodoNotSet,
            ),
            _TodoDetailRow(
              label: t.mobileTodoLabelEstimate,
              value: estimate,
            ),
            const SizedBox(height: SpacingTokens.md),
            FilledButton(
              key: const ValueKey<String>('mobile-todo-detail-toggle'),
              onPressed: () => _toggle(context, ref),
              child: Text(
                done ? t.mobileTodoActionUndone : t.mobileTodoActionDone,
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            OutlinedButton(
              key: const ValueKey<String>('mobile-todo-detail-plan'),
              onPressed: done ? null : () => _plan(context, ref),
              child: Text(t.mobileTodoActionPlan),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextButton(
              key: const ValueKey<String>('mobile-todo-detail-delete'),
              onPressed: () => _delete(context, ref),
              child: Text(
                t.mobileTodoActionDelete,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodoDetailRow extends StatelessWidget {
  const _TodoDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.micro),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 2,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(value, style: theme.textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 长按操作单
// =============================================================================

/// 打开待办操作单。
///
/// 先关操作单再执行动作：动作是异步写库，留着弹层会让「已删除」的行在
/// 关闭前继续可点。`messenger` 在关闭前捕获，动作完成后仍能弹提示。
Future<void> showMobileTodoActions(
  BuildContext context,
  WidgetRef ref,
  Todo todo,
) {
  final AppLocalizations t = L10nScope.of(context);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String date = ref.read(todayProvider);
  final bool done = todo.status == TodoStatus.done;

  Future<void> run(
    Future<void> Function() action,
    String? success,
    String Function(Object error) onError,
  ) async {
    try {
      await action();
      if (success != null && context.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(success)));
      }
    } on Object catch (error) {
      if (context.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(onError(error))));
      }
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        key: const ValueKey<String>('mobile-todo-action-sheet'),
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            key: const ValueKey<String>('mobile-todo-action-detail'),
            leading: const Icon(Icons.open_in_new),
            title: Text(t.mobileTodoActionDetail),
            onTap: () {
              Navigator.of(sheetContext).pop();
              showMobileTodoDetailSheet(context, todo);
            },
          ),
          ListTile(
            key: const ValueKey<String>('mobile-todo-action-toggle'),
            leading: Icon(done ? Icons.undo : Icons.check_circle_outline),
            title: Text(
              done ? t.mobileTodoActionUndone : t.mobileTodoActionDone,
            ),
            onTap: () {
              Navigator.of(sheetContext).pop();
              run(
                () => mobileToggleTodoDone(ref, todo),
                null,
                (Object cause) => t.mobileTodoToggleFailed('$cause'),
              );
            },
          ),
          ListTile(
            key: const ValueKey<String>('mobile-todo-action-plan'),
            leading: const Icon(Icons.today_outlined),
            enabled: !done,
            title: Text(t.mobileTodoActionPlan),
            onTap: done
                ? null
                : () {
                    Navigator.of(sheetContext).pop();
                    run(
                      () => mobilePullTodoToDate(ref, todo, date),
                      t.mobileTodoPlanned(date),
                      (Object cause) => t.mobileTodoPlanFailed('$cause'),
                    );
                  },
          ),
          ListTile(
            key: const ValueKey<String>('mobile-todo-action-delete'),
            leading: Icon(
              Icons.delete_outline,
              color: Theme.of(sheetContext).colorScheme.error,
            ),
            title: Text(
              t.mobileTodoActionDelete,
              style: TextStyle(
                color: Theme.of(sheetContext).colorScheme.error,
              ),
            ),
            onTap: () async {
              Navigator.of(sheetContext).pop();
              final bool confirmed = await _confirmTodoDelete(context, t, todo);
              if (!confirmed || !context.mounted) return;
              await run(
                () => mobileDeleteTodo(ref, todo),
                t.mobileTodoDeleted,
                (Object cause) => t.mobileTodoDeleteFailed('$cause'),
              );
            },
          ),
          ListTile(
            key: const ValueKey<String>('mobile-todo-action-cancel'),
            leading: const Icon(Icons.close),
            title: Text(t.mobileTodoCancel),
            onTap: () => Navigator.of(sheetContext).pop(),
          ),
        ],
      ),
    ),
  );
}

Future<bool> _confirmTodoDelete(
  BuildContext context,
  AppLocalizations t,
  Todo todo,
) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text(t.mobileTodoDeleteTitle),
      content: Text(t.mobileTodoDeleteBody(todo.title)),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('mobile-todo-delete-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(t.mobileTodoCancel),
        ),
        FilledButton(
          key: const ValueKey<String>('mobile-todo-delete-confirm'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(t.mobileTodoDeleteConfirm),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}