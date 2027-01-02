import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../providers_p1.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/spacing_tokens.dart';
import 'est_duration_text.dart';
import 'priority_marks.dart';

/// 打开「手写一条」面板（键条第一条 `Ctrl+N` 的真身）。
///
/// 面板挂在 `showDialog` 上：`Esc` 与点遮罩关闭都由 `ModalRoute` 默认提供，
/// 键条 `Esc 关闭弹层` 一说的依据就在这里。
Future<void> showQuickTodoDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => const QuickTodoDialog(),
  );
}

/// 打开「从待办池捞」面板（今日计划段正文顶部那枚入口）。
Future<void> showPullFromPoolDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext context) => const PullFromPoolDialog(),
  );
}

/// 「手写一条」面板：新建待办，可选同时捞入当前选中日。
///
/// 字段：标题 / 预估 / 优先级（四维度字形芯片）/ 是否捞入。优先级只回答
/// 「重不重要、急不急」，象限由两者算出；ABC 仍由计划条目行自己改。
class QuickTodoDialog extends ConsumerStatefulWidget {
  /// 创建「手写一条」面板。
  const QuickTodoDialog({super.key});

  @override
  ConsumerState<QuickTodoDialog> createState() => _QuickTodoDialogState();
}

class _QuickTodoDialogState extends ConsumerState<QuickTodoDialog> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _est = TextEditingController();

  /// 到期日期（`YYYY-MM-DD`，留空 ⇒ 落库 NULL）。待办池页的新建表单同样有这一格，
  /// 日志页入口不得比它少（C2）。
  final TextEditingController _due = TextEditingController();

  /// 待办的四维度优先级；null = 不分级（落库 `quadrant = null`）。
  Quadrant? _quadrant;

  /// 「同时捞入今天」默认勾选：多数场景是「现在就做」。
  bool _pullIntoToday = true;

  /// 提交中禁用按钮，防止连点写出两条。
  bool _submitting = false;

  /// 写库已成功：退出动画期间的重复触发一律无效（同 `habit_quick_dialog`）。
  bool _saved = false;

  /// 预估时间的输入单位；落库永远是分钟（[estMinutesOf] 换算）。
  EstUnit _unit = EstUnit.minute;

  /// 面板内错误原文（不写库、不关面板）。
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _est.dispose();
    _due.dispose();
    super.dispose();
  }

  /// 选到期日期：点输入框弹系统日历盘，手输仍然可用（与待办池页同一策略）。
  Future<void> _pickDue() async {
    final DateTime? initial = DateTime.tryParse(_due.text.trim());
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    final String month = picked.month.toString().padLeft(2, '0');
    final String day = picked.day.toString().padLeft(2, '0');
    setState(() {
      _due.text = '${picked.year.toString().padLeft(4, '0')}-$month-$day';
    });
  }

  Future<void> _submit() async {
    if (_submitting || _saved) {
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = l10n.dialogTodoTitleRequired);
      return;
    }
    // 数量 × 单位 ⇒ 分钟；留空 ⇒ 不写库（NULL）。
    final estText = _est.text.trim();
    int? estMinutes;
    if (estText.isNotEmpty) {
      final amount = double.tryParse(estText);
      if (amount == null || amount <= 0) {
        setState(() => _error = l10n.dialogTodoEstInvalid);
        return;
      }
      // 四舍五入到 0 视为未填（例如 0.001 分钟），存 NULL。
      estMinutes = estMinutesOf(amount, _unit);
    }

    // 到期日期原样透传：格式由 `TodoRepository.create` 的 `_requireCalendarDate`
    // 校验（与待办池页共用同一条校验），非法值会原样抛回面板内显示。
    final String dueText = _due.text.trim();

    setState(() {
      _submitting = true;
      _error = null;
    });
    // 先取好 navigator：await 之后 `context` 不能再直接用于导航（异步安全规则）。
    final NavigatorState navigator = Navigator.of(context);
    try {
      final repos = ref.read(repositoriesProvider);
      final todoId = await repos.todo.create(
        title: title,
        estMinutes: estMinutes,
        dueDate: dueText.isEmpty ? null : dueText,
        quadrant: _quadrant?.code,
        priorityAbc: null,
      );
      if (_pullIntoToday) {
        await repos.todo.pullToPlan(
          todoId,
          // 填了到期日就把它当作计划落点（与待办池页一致）；否则沿用当前选中日。
          dueText.isEmpty ? ref.read(todoPullTargetDateProvider) : dueText,
        );
      }
      // 池子是 `FutureProvider` ⇒ 必须显式失效；计划是 Stream ⇒ 自动 +1。
      ref.invalidate(todoPoolProvider);
      if (!mounted) {
        return;
      }
      _saved = true;
      navigator.pop();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = _errorMessage(error));
    } finally {
      // 成功后不复位：退出动画期间 widget 仍 mounted、按钮仍可点，
      // 放开 `_submitting` 会让双击的第二击再写一条待办。
      if (mounted && !_saved) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final target = ref.watch(todoPullTargetDateProvider);
    return _LedgerDialog(
      title: l10n.dialogTodoCreateTitle,
      subtitle: l10n.dialogTodoCreateSubtitle(target),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(l10n.commonTitle, style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint)),
          const SizedBox(height: SpacingTokens.xs),
          TextField(
            controller: _title,
            autofocus: true,
            textInputAction: TextInputAction.next,
            style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
            decoration: _fieldDecoration(l10n.dialogTodoTitleHint, t),
          ),
          const SizedBox(height: SpacingTokens.snug),
          Text(
            l10n.dialogPoolDueHint,
            style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
          ),
          const SizedBox(height: SpacingTokens.xs),
          TextField(
            key: const ValueKey<String>('quick-todo-due'),
            controller: _due,
            enabled: !_submitting && !_saved,
            style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
            // 点一下弹系统日历盘；手输同样可用（与待办池页同一策略）。
            onTap: _pickDue,
            decoration: _fieldDecoration(l10n.dialogPoolDueHint, t),
          ),
          const SizedBox(height: SpacingTokens.snug),
          Text(
            l10n.dialogTodoEstLabel,
            style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
          ),
          const SizedBox(height: SpacingTokens.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 104,
                child: TextField(
                  key: const ValueKey<String>('quick-todo-est'),
                  controller: _est,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  style: _bodyStyle(size: AppFonts.fs13, color: t.ink),
                  decoration: _fieldDecoration(l10n.dialogTodoEstHint, t),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: EstUnitPicker(
                  keyPrefix: 'quick-todo',
                  t: l10n,
                  selected: _unit,
                  enabled: !_submitting && !_saved,
                  onChanged: (EstUnit unit) => setState(() => _unit = unit),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.snug),
          Text(
            l10n.dialogTodoPriorityLabel,
            style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
          ),
          const SizedBox(height: SpacingTokens.xs),
          PriorityMarkPicker(
            value: _quadrant,
            enabled: !_submitting,
            onChanged: (next) => setState(() => _quadrant = next),
          ),
          const SizedBox(height: SpacingTokens.fine),
          // 200% 缩放下文案会变长，用 `Expanded` 包住让它换行而不是挤出面板。
          Row(
            children: <Widget>[
              Checkbox(
                value: _pullIntoToday,
                visualDensity: VisualDensity.compact,
                onChanged: (checked) {
                  setState(() => _pullIntoToday = checked ?? false);
                },
              ),
              Expanded(
                child: Text(
                  l10n.dialogTodoPullToday,
                  style: _bodyStyle(size: AppFonts.fs12_5, color: t.ink2),
                ),
              ),
            ],
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.xs),
            _DialogError(message: _error!),
          ],
          const SizedBox(height: SpacingTokens.snugWide),
          // 按钮行用 `Wrap`：200% 下两枚按钮放不下时自然换行，不溢出。
          Wrap(
            alignment: WrapAlignment.end,
            spacing: SpacingTokens.sm,
            runSpacing: SpacingTokens.sm,
            children: <Widget>[
              _DialogButton(
                label: l10n.cancel,
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(),
              ),
              _DialogButton(
                label: _submitting ? l10n.dialogTodoSaving : l10n.commonSave,
                primary: true,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 「从待办池捞」面板：把池子里的待办捞进当前选中日。
///
/// 三态分开渲染（加载 / 出错 / 空），失败时不关面板 —— 用户能改选另一条。
class PullFromPoolDialog extends ConsumerStatefulWidget {
  /// 创建「从待办池捞」面板。
  const PullFromPoolDialog({super.key});

  @override
  ConsumerState<PullFromPoolDialog> createState() =>
      _PullFromPoolDialogState();
}

class _PullFromPoolDialogState extends ConsumerState<PullFromPoolDialog> {
  /// 正在捞的那条（其余行的按钮一起禁用，避免并发写同一日）。
  String? _pullingId;

  String? _error;

  Future<void> _pull(Todo todo) async {
    if (_pullingId != null) {
      return;
    }
    setState(() {
      _pullingId = todo.id;
      _error = null;
    });
    final NavigatorState navigator = Navigator.of(context);
    try {
      await ref
          .read(repositoriesProvider)
          .todo
          .pullToPlan(todo.id, ref.read(todoPullTargetDateProvider));
      ref.invalidate(todoPoolProvider);
      if (!mounted) {
        return;
      }
      // 成功后关面板：捞完一条基本就该回去看计划了。
      navigator.pop();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _pullingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final pool = ref.watch(todoPoolProvider);
    final target = ref.watch(todoPullTargetDateProvider);
    return _LedgerDialog(
      title: l10n.dialogTodoPullTitle,
      subtitle: l10n.dialogTodoPullSubtitle(target),
      child: pool.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: SpacingTokens.loose),
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
        error: (error, stack) => _DialogError(message: _errorMessage(error)),
        data: (rows) {
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: SpacingTokens.snug),
              child: Text(
                l10n.dialogTodoPoolEmpty,
                style: _bodyStyle(size: AppFonts.fs12_5, color: t.faint),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // 列表自身滚动：条数多时不把面板撑出屏幕。
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (final Todo todo in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: SpacingTokens.fine),
                          child: _PoolRow(
                            todo: todo,
                            busy: _pullingId != null,
                            pulling: _pullingId == todo.id,
                            onPull: () => _pull(todo),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: SpacingTokens.fine),
                _DialogError(message: _error!),
              ],
              const SizedBox(height: SpacingTokens.md),
              Wrap(
                alignment: WrapAlignment.end,
                children: <Widget>[
                  _DialogButton(
                    label: l10n.commonClose,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 池子里的一行：标题 + 优先级 + 预估 + 「捞入」。
class _PoolRow extends StatelessWidget {
  const _PoolRow({
    required this.todo,
    required this.busy,
    required this.pulling,
    required this.onPull,
  });

  final Todo todo;

  /// 面板里有任意一条在捞 ⇒ 全部按钮禁用。
  final bool busy;

  /// 本条正在捞。
  final bool pulling;

  final VoidCallback onPull;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final meta = <String>[
      if (todo.priorityAbc != null) todo.priorityAbc!.code,
      if (todo.estMinutes != null)
        formatEstDuration(todo.estMinutes!, l10n),
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.hairSoft, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  todo.title,
                  style: _bodyStyle(size: AppFonts.fs12_5, color: t.ink),
                ),
                if (meta.isNotEmpty) ...<Widget>[
                  const SizedBox(height: SpacingTokens.micro),
                  Text(meta, style: _monoStyle(color: t.faint)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _DialogButton(
            label: pulling ? l10n.dialogTodoPulling : l10n.dialogTodoPull,
            dense: true,
            onPressed: busy ? null : onPull,
          ),
        ],
      ),
    );
  }
}

/// 账页风的面板外壳：`paper` 底 + `hair` 边 + 4px 圆角。
///
/// 宽度固定 480（落在派工书要求的 420–520 之间）；`SizedBox` 的宽度会被父约束
/// 夹紧，所以窄窗口下不会溢出，只是变窄。
class _LedgerDialog extends StatelessWidget {
  const _LedgerDialog({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Dialog(
      backgroundColor: t.paper,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(SpacingTokens.xl),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(color: t.hair, width: 1),
      ),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(SpacingTokens.loose),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontFamily: AppFonts.display,
                  fontFamilyFallback: AppFonts.displayFallback,
                  fontSize: AppFonts.fs15,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: t.ink,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: SpacingTokens.microTight),
                Text(
                  subtitle!,
                  style: _bodyStyle(size: AppFonts.fs11_5, color: t.faint),
                ),
              ],
              const SizedBox(height: SpacingTokens.md),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// 面板内错误（`accentWash` 底 + `accent` 边，与待办池页的横幅同 token）。
class _DialogError extends StatelessWidget {
  const _DialogError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: t.accentWash,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: t.accent, width: 1),
      ),
      child: Text(
        message,
        style: _bodyStyle(size: AppFonts.fs12_5, color: t.accentInk),
      ),
    );
  }
}

/// 面板按钮：`card` 底 + `hair-strong` 边 + `ink2` 字；
/// `primary` 用 `ink` 反白（B 版允许反白的三处之一）。
class _DialogButton extends StatefulWidget {
  const _DialogButton({
    required this.label,
    this.onPressed,
    this.primary = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool dense;

  @override
  State<_DialogButton> createState() => _DialogButtonState();
}

class _DialogButtonState extends State<_DialogButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final enabled = widget.onPressed != null;
    final Color background;
    final Color foreground;
    if (!enabled) {
      background = t.sunken;
      foreground = t.faint;
    } else if (widget.primary) {
      background = _hovered ? t.ink2 : t.ink;
      foreground = t.paper;
    } else {
      background = _hovered ? t.sunken : t.card;
      foreground = _hovered ? t.ink : t.ink2;
    }

    return Semantics(
      button: true,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          child: InkWell(
            onTap: widget.onPressed,
            borderRadius: BorderRadius.circular(AppTokens.radius),
            child: Container(
              constraints: BoxConstraints(minHeight: widget.dense ? 22 : 28),
              padding: EdgeInsets.symmetric(
                horizontal: widget.dense ? 6 : 10,
                vertical: widget.dense ? 2 : 5,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTokens.radius),
                border: Border.all(
                  color: widget.primary && enabled
                      ? t.ink
                      : t.hairStrong,
                  width: 1,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                widget.label,
                style: _bodyStyle(
                  size: widget.dense ? 11.5 : 12.5,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 仓储异常的统一提取：`ArgumentError` / `StateError` 取 `message` 原文。
String _errorMessage(Object error) {
  if (error is StateError) {
    return error.message;
  }
  if (error is ArgumentError) {
    return '${error.message}';
  }
  return '$error';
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