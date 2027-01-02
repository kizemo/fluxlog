// =============================================================================
// 移动端待办池 tab（B63 W2 · A）
// =============================================================================
// 数据口径：`mobileTodosProvider`（真实 DB）。
//   * 默认 `listOpen()`：只 `status='open'`；
//   * 「显示已完成」打开后 `listWithDone()`：`open` + `done`。
// 卡片左侧圆点直接切完成态（写库），长按 / 右侧三点打开操作单。
//
// 不写死高度：整页一个 ListView，卡片用 `Card` + `ListTile` 内在高度，
// 200% 字号下高度随内容长，不会 `RenderFlex overflowed`。
// =============================================================================

import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../theme/spacing_tokens.dart';
import 'mobile_data.dart';
import 'mobile_strings.dart';
import 'mobile_todo_sheet.dart';

/// 待办池 tab。
class MobileTodoTab extends ConsumerWidget {
  /// 构造。
  const MobileTodoTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = L10nScope.of(context);
    final AsyncValue<List<Todo>> asyncTodos = ref.watch(mobileTodosProvider);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(mobileTodosProvider);
        await ref.read(mobileTodosProvider.future);
      },
      child: asyncTodos.when(
        data: (List<Todo> todos) => _buildList(context, ref, t, todos),
        loading: () => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const <Widget>[
            SizedBox(height: 120),
            Center(child: CircularProgressIndicator()),
          ],
        ),
        error: (Object error, StackTrace stack) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(SpacingTokens.xl),
          children: <Widget>[Text(t.mobileLoadFailed('$error'))],
        ),
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations t,
    List<Todo> todos,
  ) {
    final ThemeData theme = Theme.of(context);
    final bool showDone = ref.watch(mobileTodoShowDoneProvider);
    final int done = todos
        .where((Todo todo) => todo.status == TodoStatus.done)
        .length;
    final int open = todos.length - done;
    return ListView(
      key: const ValueKey<String>('mobile-todo-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(t.mobileTodoTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: SpacingTokens.xs),
        Text(t.mobileTodoSubtitle, style: theme.textTheme.bodyMedium),
        const SizedBox(height: SpacingTokens.md),
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('mobile-todo-new'),
              onPressed: () => showMobileTodoCreateSheet(context),
              icon: const Icon(Icons.add),
              label: Text(t.mobileTodoNew),
            ),
            FilterChip(
              key: const ValueKey<String>('mobile-todo-show-done'),
              label: Text(t.mobileTodoShowDone),
              selected: showDone,
              onSelected: (bool value) {
                ref.read(mobileTodoShowDoneProvider.notifier).state = value;
              },
            ),
          ],
        ),
        const SizedBox(height: SpacingTokens.sm),
        Text(
          t.mobileTodoSummary(open, done),
          style: theme.textTheme.labelMedium,
        ),
        const SizedBox(height: SpacingTokens.sm),
        if (todos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SpacingTokens.xl),
            child: Text(
              t.mobileTodoEmpty,
              style: theme.textTheme.bodyMedium,
            ),
          )
        else
          for (final Todo todo in todos) _buildCard(context, ref, t, todo),
      ],
    );
  }

  Widget _buildCard(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations t,
    Todo todo,
  ) {
    final ThemeData theme = Theme.of(context);
    final bool done = todo.status == TodoStatus.done;
    final List<String> meta = <String>[
      t.mobileTodoStatusLabel(todo.status.code),
      if (todo.quadrant != null) t.mobileQuadrantLabel(todo.quadrant!.code),
      if (todo.dueDate != null) todo.dueDate!,
      if (todo.estMinutes != null) t.mobileTodoMinutes(todo.estMinutes!),
    ];
    return Card(
      key: ValueKey<String>('mobile-todo-card-${todo.id}'),
      margin: const EdgeInsets.only(bottom: SpacingTokens.sm),
      child: ListTile(
        onTap: () => showMobileTodoDetailSheet(context, todo),
        onLongPress: () => showMobileTodoActions(context, ref, todo),
        leading: IconButton(
          key: ValueKey<String>('mobile-todo-check-${todo.id}'),
          tooltip: done ? t.mobileTodoActionUndone : t.mobileTodoActionDone,
          icon: Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: done
                ? theme.colorScheme.primary
                : theme.colorScheme.outline,
          ),
          onPressed: () async {
            final ScaffoldMessengerState messenger =
                ScaffoldMessenger.of(context);
            try {
              await mobileToggleTodoDone(ref, todo);
            } on Object catch (error) {
              if (!context.mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text(t.mobileTodoToggleFailed('$error'))),
              );
            }
          },
        ),
        title: Text(
          todo.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          meta.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          key: ValueKey<String>('mobile-todo-more-${todo.id}'),
          tooltip: t.mobileTodoActionDetail,
          icon: const Icon(Icons.more_vert),
          onPressed: () => showMobileTodoActions(context, ref, todo),
        ),
      ),
    );
  }
}