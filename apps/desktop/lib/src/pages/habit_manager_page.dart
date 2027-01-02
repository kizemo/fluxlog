import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../providers_p1.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../widgets/habits/habit_completion_chart.dart';
import '../theme/spacing_tokens.dart';

// 习惯管理页（B41 建立，B42 / B2 重做）。路由键 `habit_manager`，与
// `pages\habits_page.dart`（旧「习惯」页，路由键 `habits`）**并行存在**：
// 本页负责增 / 删 / 改 + 打卡 + 习惯记录折线图，旧页一行都没动（R4 不删文件）。
//
// B42 的形状（docs\b42-plan.md §5.3）：
//   · 行内不再有铅笔图标 —— 名称与频次都是**就地编辑**（点文字即进编辑态，
//     回车 / 失焦提交，Esc 取消），范式抄 `goals_month_page.dart`。
//   · 打卡从 `LedgerCheckbox` 换成「打卡 / 撤销」文本按钮 + `N/M 日|周` 进度文案，
//     写操作走 `incrementCheckin` / `decrementCheckin`（计数增量，不再是布尔勾选）。
//
// 写操作全部走 `HabitRepository` 的正式 API（§3.1）：
//   createHabit / updateHabit / softDeleteHabit / incrementCheckin /
//   decrementCheckin / checkinCount / checkinCountInRange / listActive /
//   watchCheckinsByDate / listCheckinsRange。
// 本页**不碰** `packages\**`，也不自己拼 SQL。

/// 在册习惯（含归档过滤，由 `listActive` 保证）。
/// 与 `providers_p1.dart` 的 [activeHabitsProvider] **同源**（B43 / C1）：
/// 右栏习惯清单与本页必须看见同一份「在册习惯」，所以这里只做转发，
/// 不另起一次 `listActive()` 查询 —— 两处各自查询迟早会不同步。
final habitManagerListProvider = FutureProvider<List<HabitData>>(
  (ref) => ref.watch(activeHabitsProvider.future),
);

/// 今天的打卡行。B42 之后打卡列改用 [habitProgressProvider] 的计数，
/// 这个 provider 保留给「今天到底有没有活行」这类外部读者，本页不再 watch。
final habitManagerTodayCheckinsProvider =
    StreamProvider<List<HabitCheckinData>>((ref) {
  final String today = ref.watch(todayProvider);
  return ref.watch(repositoriesProvider).habit.watchCheckinsByDate(today);
});

/// 区间内的打卡行（折线图数据源），参数为区间天数（含两端）。
///
/// B105：区间**下界夹到启用日期**（`enableDateProvider`）—— 统计面不把启用
/// 日期之前的打卡算进来。夹法（唯一一条，`buildHabitChartSeries` 与页面
/// 接线用的是同一条）：
///
/// ```
/// effectiveStart = max(区间起点, 启用日期)
/// effectiveStart > 今天 ⇒ 空集（不抛错、不回退到未夹的起点）
/// ```
///
/// 日期比较用**字符串比较**（`YYYY-MM-DD` 定长 ⇒ 字典序 = 时间序）。
///
/// family key 仍是「区间天数」（不改成日期），既有调用方与缓存语义不变。
final habitManagerRangeCheckinsProvider =
    FutureProvider.family<List<HabitCheckinData>, int>((ref, int days) async {
  final String today = ref.watch(todayProvider);
  final String enableDate = await ref.watch(enableDateProvider.future);
  final String rangeStart = _shiftIsoDate(today, -(days - 1));
  final String start =
      rangeStart.compareTo(enableDate) >= 0 ? rangeStart : enableDate;
  if (start.compareTo(today) > 0) {
    return const <HabitCheckinData>[];
  }
  return ref.watch(repositoriesProvider).habit.listCheckinsRange(start, today);
});

/// 进度查询参数。
///
/// 频次字段的权威口径是 [HabitData.frequencyUnit] + [HabitData.frequencyTimes]
/// —— **不是** `weeklyN`（那是排程间隔，不是目标次数）。
@immutable
class HabitProgressQuery {
  /// 构造查询。
  const HabitProgressQuery({
    required this.habitId,
    required this.date,
    required this.unitCode,
    required this.times,
  });

  /// 习惯 ID。
  final String habitId;

  /// 统计日 `YYYY-MM-DD`。
  final String date;

  /// `HabitData.frequencyUnit` 原值。
  final String? unitCode;

  /// `HabitData.frequencyTimes` 原值。
  final int? times;

  /// 周口径：只有显式 `week` 才算周；`null` / `month` 退化为日口径。
  bool get weekly =>
      HabitFrequencyUnit.fromCode(unitCode) == HabitFrequencyUnit.week;

  /// 目标次数（分母）。缺省或非法时按 1 计。
  int get target => (times == null || times! < 1) ? 1 : times!;

  @override
  bool operator ==(Object other) =>
      other is HabitProgressQuery &&
      other.habitId == habitId &&
      other.date == date &&
      other.unitCode == unitCode &&
      other.times == times;

  @override
  int get hashCode => Object.hash(habitId, date, unitCode, times);
}

/// 一个习惯在统计日（或统计周）的打卡进度。
@immutable
class HabitProgress {
  /// 构造进度。
  const HabitProgress({
    required this.done,
    required this.total,
    required this.weekly,
  });

  /// 已完成次数。
  final int done;

  /// 目标次数。
  final int total;

  /// `true` = 周口径（分母是「周」）。
  final bool weekly;
}

/// 进度文案的唯一格式源：`2/3 日` / `2/5 周`。
///
/// 习惯管理页与今日页右栏都走这一条，保证两处的分子分母之间无空格、
/// 分母与单位之间恰好一个空格（C2 逐字要求）。
String habitProgressLabel(AppLocalizations l10n, HabitProgress progress) {
  return progress.weekly
      ? l10n.habitManagerProgressWeek(progress.done, progress.total)
      : l10n.habitManagerProgressDay(progress.done, progress.total);
}

/// 单习惯进度。日口径算当天，周口径算当周（周一起、周日止）。
///
/// B106（docs\b106-plan.md 口径 D1–D4）：
/// - D1：仅**周口径**接启用日期下界；日口径保持原样（单日实时完成度，
///   不是区间聚合，不夹启用日期）。
/// - D2：唯一夹法 `start = max(monday, enableDate)`；若 `start > sunday`
///   （`monday + 6`，启用日晚于本周）⇒ 直接返回 `HabitProgress(done: 0,
///   total: query.target, weekly: true)`，不抛错。日期一律按 ISO
///   `YYYY-MM-DD` 字符串比较（定长 ⇒ 字典序 = 时间序）。
/// - D3：启用日期只从唯一真源 [enableDateProvider] 读取
///   （`await ref.watch(enableDateProvider.future)`），不另起取值逻辑；
///   读不到启用日期时退回未夹的 `monday`，与现状一致；
///   family key [HabitProgressQuery] 与对外签名不变。
/// - D4：分母恒为 `query.target`（只裁计数区间起点，不改用户每周目标）。
final habitProgressProvider =
    FutureProvider.family<HabitProgress, HabitProgressQuery>((ref, query) async {
  final repository = ref.watch(repositoriesProvider).habit;
  if (query.weekly) {
    final String monday = _mondayOf(query.date);
    final String sunday = _shiftIsoDate(monday, 6);
    final String? enableDate = await ref.watch(enableDateProvider.future);
    final String start =
        enableDate == null || monday.compareTo(enableDate) >= 0
        ? monday
        : enableDate;
    if (start.compareTo(sunday) > 0) {
      return HabitProgress(
        done: 0,
        total: query.target,
        weekly: true,
      );
    }
    final double done = await repository.checkinCountInRange(
      habitId: query.habitId,
      from: start,
      to: sunday,
    );
    return HabitProgress(
      done: done.toInt(),
      total: query.target,
      weekly: true,
    );
  }
  final double done = await repository.checkinCount(
    habitId: query.habitId,
    date: query.date,
  );
  return HabitProgress(
    done: done.toInt(),
    total: query.target,
    weekly: false,
  );
});

/// 习惯管理页：增 / 删 / 改 + 今日打卡 + 习惯记录。
class HabitManagerPage extends ConsumerStatefulWidget {
  /// 创建习惯管理页。
  const HabitManagerPage({super.key});

  @override
  ConsumerState<HabitManagerPage> createState() => _HabitManagerPageState();
}

class _HabitManagerPageState extends ConsumerState<HabitManagerPage> {
  /// 折线图时间范围（档位：7 / 30 / 90）。
  int _rangeDays = 30;

  /// 图谱当前选中的习惯 id（B43 / C4：按习惯分开看）。
  ///
  /// `null` = 还没点过切换按钮，落到当前列表的第一条；被选中的习惯一旦
  /// 被删除（不在 `rows` 里），[build] 会自动回落到第一条，不留悬空 id。
  String? _chartHabitId;

  /// 页内错误（删除失败等）。不弹 SnackBar：本页是壳内容体，不保证有 Scaffold。
  String? _error;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = ref.watch(appLocalizationsProvider);
    final String today = ref.watch(todayProvider);
    // B105：启用日期变化 ⇒ 区间下界与图表横轴一起重建。
    final AsyncValue<String> enableDate = ref.watch(enableDateProvider);
    final AsyncValue<List<HabitData>> habits = ref.watch(
      habitManagerListProvider,
    );

    return Column(
      key: const ValueKey<String>('habit-manager-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _Title(text: l10n.habitManagerTitle, t: t)),
            TextButton(
              key: const ValueKey<String>('habit-manager-add'),
              onPressed: () => _openEditor(l10n, today),
              child: Text(l10n.habitManagerAdd),
            ),
          ],
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.fine),
          Text(
            _error!,
            key: const ValueKey<String>('habit-manager-error'),
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: AppFonts.fs12,
              height: 1.5,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: AppTokens.gapSec),
        Container(
          decoration: BoxDecoration(
            color: t.paper,
            border: Border.all(color: t.hairStrong),
            borderRadius: BorderRadius.circular(AppTokens.radius),
          ),
          padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snugWide, vertical: SpacingTokens.md),
          child: habits.when(
            loading: () => const LinearProgressIndicator(),
            error: (Object error, StackTrace stack) => Text(
              l10n.habitLoadFailed('$error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            data: (List<HabitData> rows) {
              if (rows.isEmpty) {
                return Text(
                  l10n.habitManagerEmpty,
                  key: const ValueKey<String>('habit-manager-empty'),
                  style: TextStyle(
                    fontFamily: AppFonts.body,
                    fontFamilyFallback: AppFonts.bodyFallback,
                    fontSize: AppFonts.fs13,
                    height: 1.5,
                    color: t.meta,
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final HabitData habit in rows)
                    _HabitManagerRow(
                      key: ValueKey<String>('habit-manager-row-${habit.id}'),
                      habit: habit,
                      today: today,
                      l10n: l10n,
                      onDelete: () => _delete(l10n, habit),
                      onCheckin: (bool done) =>
                          _toggleCheckin(l10n, habit, done, today),
                      onSaveName: (String name) =>
                          _rename(l10n, habit, name),
                      onSaveFrequency:
                          (HabitFrequencyUnit? unit, int? times) =>
                              _setFrequency(l10n, habit, unit, times),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: AppTokens.gapSec),
        _Title(text: l10n.habitManagerChartTitle, t: t),
        const SizedBox(height: SpacingTokens.sm),
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.fine,
          children: <Widget>[
            for (final int days in const <int>[7, 30, 90])
              ChoiceChip(
                key: ValueKey<String>('habit-chart-range-$days'),
                label: Text(l10n.habitManagerRangeDays(days)),
                selected: _rangeDays == days,
                onSelected: (_) => setState(() => _rangeDays = days),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.gapCard),
        habits.when(
          loading: () => const LinearProgressIndicator(),
          error: (Object error, StackTrace stack) => const SizedBox.shrink(),
          data: (List<HabitData> rows) =>
              _buildChart(rows, today, enableDate, l10n, t),
        ),
      ],
    );
  }

  Widget _buildChart(
    List<HabitData> rows,
    String today,
    AsyncValue<String> enableDate,
    AppLocalizations l10n,
    ThemeTokens t,
  ) {
    if (rows.isEmpty) {
      return Text(
        l10n.habitManagerChartEmpty,
        key: const ValueKey<String>('habit-chart-empty'),
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          height: 1.5,
          color: t.meta,
        ),
      );
    }
    final AsyncValue<List<HabitCheckinData>> checkins = ref.watch(
      habitManagerRangeCheckinsProvider(_rangeDays),
    );
    // C4：图谱按习惯分开 —— 当前选中的习惯。`_chartHabitId` 悬空（习惯被删）时
    // 回落到第一条，保证任何时候都有一条被选中。
    final String selectedId =
        _chartHabitId != null &&
                rows.any((HabitData habit) => habit.id == _chartHabitId)
            ? _chartHabitId!
            : rows.first.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 切换按钮：**只显示习惯名**。单位标注不在这里，
        // 仍留在图内的 `habit-chart-legend-unit-<habitId>`。
        Wrap(
          key: const ValueKey<String>('habit-chart-habit-switch'),
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.fine,
          children: <Widget>[
            for (final HabitData habit in rows)
              ChoiceChip(
                key: ValueKey<String>('habit-chart-habit-${habit.id}'),
                label: Text(habit.name),
                selected: habit.id == selectedId,
                onSelected: (_) => setState(() => _chartHabitId = habit.id),
              ),
          ],
        ),
        const SizedBox(height: SpacingTokens.snug),
        checkins.when(
          loading: () => const LinearProgressIndicator(),
          error: (Object error, StackTrace stack) => Text(
            l10n.habitLoadFailed('$error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          data: (List<HabitCheckinData> rows2) {
            // B105：数据与横轴用**同一个**生效起点（同一条夹法 + 同一个
            // 启用日期）⇒ 轴标签与桶必然对得上。
            final String effectiveStart = _effectiveStart(today, enableDate.value);
            final List<HabitChartSeries> series = buildHabitChartSeries(
              habits: rows,
              checkins: rows2,
              rangeDays: _rangeDays,
              endDate: today,
              startDate: effectiveStart,
              habitId: selectedId,
              palette: <Color>[
                t.slotHabit,
                t.slotPlan,
                t.slotDone,
                t.slotBackfill,
                t.accent,
                t.ink2,
              ],
            );
            return HabitCompletionChart(
              series: series,
              startDate: effectiveStart,
              endDate: today,
              l10n: l10n,
            );
          },
        ),
      ],
    );
  }

  /// 生效区间首日 = `max(区间起点, 启用日期)`。
  ///
  /// 与 [habitManagerRangeCheckinsProvider] 用的是**同一条**夹法、同一个
  /// `enableDateProvider` ⇒ 查询到的数据与图表横轴必然一致。
  String _effectiveStart(String today, String? enableDate) {
    final String rangeStart = _shiftIsoDate(today, -(_rangeDays - 1));
    if (enableDate == null || enableDate.isEmpty) {
      return rangeStart;
    }
    return rangeStart.compareTo(enableDate) >= 0 ? rangeStart : enableDate;
  }

  Future<void> _openEditor(AppLocalizations l10n, String today) async {
    final _HabitDraft? draft = await showDialog<_HabitDraft>(
      context: context,
      builder: (BuildContext ctx) => _HabitEditorDialog(l10n: l10n),
    );
    if (draft == null || !mounted) {
      return;
    }
    final repo = ref.read(repositoriesProvider).habit;
    try {
      await repo.createHabit(
        name: draft.name,
        description: draft.description,
        frequencyUnit: draft.unit,
        frequencyTimes: draft.times,
        startDate: today,
      );
      _refresh();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = l10n.habitLoadFailed('$error'));
    }
  }

  Future<void> _delete(AppLocalizations l10n, HabitData habit) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(l10n.commonDelete),
        content: Text(l10n.habitManagerDeleteConfirm(habit.name)),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('habit-manager-delete-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.habitManagerCancel),
          ),
          TextButton(
            key: const ValueKey<String>('habit-manager-delete-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await ref.read(repositoriesProvider).habit.softDeleteHabit(habit.id);
      _refresh();
    } on StateError catch (error) {
      // 已删再删（并发/重复点击）只给可见反馈，不把异常抛给框架。
      if (!mounted) {
        return;
      }
      setState(() => _error = l10n.habitManagerDeleteFailed('$error'));
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = l10n.habitManagerDeleteFailed('$error'));
    }
  }

  /// 就地改名。返回 `true` = 已落库，行内编辑态可以关。
  Future<bool> _rename(
    AppLocalizations l10n,
    HabitData habit,
    String name,
  ) async {
    if (name == habit.name) {
      return true;
    }
    try {
      await ref
          .read(repositoriesProvider)
          .habit
          .updateHabit(id: habit.id, name: name);
      _refresh();
      return true;
    } on Object catch (error) {
      if (!mounted) {
        return false;
      }
      setState(() => _error = l10n.habitLoadFailed('$error'));
      return false;
    }
  }

  /// 就地改频次。返回 `true` = 已落库。
  Future<bool> _setFrequency(
    AppLocalizations l10n,
    HabitData habit,
    HabitFrequencyUnit? unit,
    int? times,
  ) async {
    try {
      await ref.read(repositoriesProvider).habit.updateHabit(
            id: habit.id,
            frequencyUnit: unit,
            frequencyTimes: unit == null ? null : times,
            clearFrequency: unit == null,
          );
      _refresh();
      return true;
    } on Object catch (error) {
      if (!mounted) {
        return false;
      }
      setState(() => _error = l10n.habitLoadFailed('$error'));
      return false;
    }
  }

  /// 打卡 / 撤销：`done == true` ⇒ 计数减一，否则加一。
  Future<void> _toggleCheckin(
    AppLocalizations l10n,
    HabitData habit,
    bool done,
    String today,
  ) async {
    final repo = ref.read(repositoriesProvider).habit;
    try {
      if (done) {
        await repo.decrementCheckinAndBackfill(habitId: habit.id, date: today);
      } else {
        await repo.incrementCheckinAndBackfill(habitId: habit.id, date: today);
      }
      _refresh();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = l10n.habitCheckinLoadFailed('$error'));
    }
  }

  void _refresh() {
    if (!mounted) {
      return;
    }
    // 计划 §2 C1 的**统一失效清单**：三处打卡入口写库后失效同一组 provider，
    // 三处显示的分子分母才必然一致。清单位于
    // `providers_p1.dart` 的 [invalidateHabitCheckinProviders]，本页不再自己
    // 抄一份 —— 漏掉任一项（尤其列表源转发的 [activeHabitsProvider] 与回填行
    // 依赖的 [planItemsProvider]）就会读到另一侧未失效的旧缓存。
    invalidateHabitCheckinProviders(ref);
  }
}

/// 页内小标题。
class _Title extends StatelessWidget {
  const _Title({required this.text, required this.t});

  final String text;
  final ThemeTokens t;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            color: t.ink,
          ),
    );
  }
}

/// 一行习惯：就地编辑的名称 / 频次 + 进度文案 + 打卡 / 撤销 + 删除。
///
/// 行自身持有编辑态与输入控制器（避免整页 rebuild 丢焦点），写库交给页面，
/// 页面返回 `true` 表示落库成功、可以把编辑态关掉。
class _HabitManagerRow extends ConsumerStatefulWidget {
  const _HabitManagerRow({
    super.key,
    required this.habit,
    required this.today,
    required this.l10n,
    required this.onDelete,
    required this.onCheckin,
    required this.onSaveName,
    required this.onSaveFrequency,
  });

  final HabitData habit;
  final String today;
  final AppLocalizations l10n;
  final VoidCallback onDelete;
  final Future<void> Function(bool done) onCheckin;
  final Future<bool> Function(String name) onSaveName;
  final Future<bool> Function(HabitFrequencyUnit? unit, int? times)
      onSaveFrequency;

  @override
  ConsumerState<_HabitManagerRow> createState() => _HabitManagerRowState();
}

class _HabitManagerRowState extends ConsumerState<_HabitManagerRow> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _timesCtrl;
  late final FocusNode _nameFocus;
  late final FocusNode _freqFocus;
  bool _nameEditing = false;
  bool _freqEditing = false;
  HabitFrequencyUnit? _unit;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.habit.name);
    _timesCtrl = TextEditingController(
      text: widget.habit.frequencyTimes?.toString() ?? '',
    );
    _nameFocus = FocusNode();
    _freqFocus = FocusNode();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _timesCtrl.dispose();
    _nameFocus.dispose();
    _freqFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeTokens t = context.tokens;
    final AppLocalizations l10n = widget.l10n;
    final HabitData habit = widget.habit;
    final AsyncValue<HabitProgress> progress = ref.watch(
      habitProgressProvider(
        HabitProgressQuery(
          habitId: habit.id,
          date: widget.today,
          unitCode: habit.frequencyUnit,
          times: habit.frequencyTimes,
        ),
      ),
    );
    final HabitProgress? data = progress.asData?.value;
    final bool done = (data?.done ?? 0) > 0;
    final String progressText = data == null ? '' : habitProgressLabel(l10n, data);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _nameCell(t, l10n, done),
                const SizedBox(height: SpacingTokens.micro),
                _frequencyCell(t, l10n),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            progressText,
            key: ValueKey<String>('habit-manager-progress-${habit.id}'),
            style: TextStyle(
              fontFamily: AppFonts.mono,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: AppFonts.fs11,
              height: 1.4,
              color: done ? t.accent : t.meta,
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: ValueKey<String>('habit-manager-checkin-${habit.id}'),
            // 「打卡」永远 +1（C1 增量语义）：连点两次就是 2 次，
            // 不像开关那样第二次把计数抹掉。回退走独立的「撤销」。
            onPressed: () => widget.onCheckin(false),
            child: Text(l10n.habitManagerCheckin),
          ),
          if (done)
            TextButton(
              key: ValueKey<String>('habit-manager-checkin-undo-${habit.id}'),
              onPressed: () => widget.onCheckin(true),
              child: Text(l10n.habitManagerCheckinUndo),
            ),
          IconButton(
            key: ValueKey<String>('habit-manager-delete-${habit.id}'),
            tooltip: l10n.commonDelete,
            iconSize: 16,
            onPressed: widget.onDelete,
            icon: Icon(Icons.delete_outline, color: t.ink2),
          ),
        ],
      ),
    );
  }

  /// 名称格：编辑态是可提交的输入框，常态是可直接点的文字。
  Widget _nameCell(ThemeTokens t, AppLocalizations l10n, bool done) {
    if (_nameEditing) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): _cancelNameEdit,
        },
        child: TextField(
          key: ValueKey<String>('habit-manager-name-edit-${widget.habit.id}'),
          controller: _nameCtrl,
          focusNode: _nameFocus,
          autofocus: true,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs14,
            height: 1.5,
            color: t.ink,
          ),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: SpacingTokens.fine, vertical: SpacingTokens.fine),
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _commitName(l10n),
          onTapOutside: (_) => _commitName(l10n),
        ),
      );
    }
    return InkWell(
      key: ValueKey<String>('habit-manager-name-${widget.habit.id}'),
      onTap: _startNameEdit,
      child: Text(
        widget.habit.name,
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs14,
          height: 1.5,
          color: t.ink,
          decoration: done ? TextDecoration.lineThrough : null,
        ),
      ),
    );
  }

  /// 频次格：编辑态是「单位胶囊 + 次数输入 + 保存」，常态是 `3次 每周`。
  Widget _frequencyCell(ThemeTokens t, AppLocalizations l10n) {
    if (_freqEditing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Wrap(
            key: ValueKey<String>('habit-manager-freq-edit-${widget.habit.id}'),
            spacing: SpacingTokens.fine,
            runSpacing: SpacingTokens.xs,
            children: <Widget>[
              for (final HabitFrequencyUnit? unit in <HabitFrequencyUnit?>[
                null,
                HabitFrequencyUnit.day,
                HabitFrequencyUnit.week,
                HabitFrequencyUnit.month,
              ])
                ChoiceChip(
                  key: ValueKey<String>(
                    'habit-manager-freq-unit-${unit?.code ?? 'none'}-${widget.habit.id}',
                  ),
                  label: Text(_unitLabel(l10n, unit)),
                  selected: _unit == unit,
                  onSelected: (_) => setState(() {
                    _unit = unit;
                    _formError = null;
                    if (unit == null) {
                      _timesCtrl.clear();
                    }
                  }),
                ),
            ],
          ),
          if (_unit != null)
            Padding(
              padding: const EdgeInsets.only(top: SpacingTokens.xs),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 120,
                    child: TextField(
                      key: ValueKey<String>(
                        'habit-manager-freq-times-${widget.habit.id}',
                      ),
                      controller: _timesCtrl,
                      focusNode: _freqFocus,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: AppFonts.fs12),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: l10n.habitManagerTimesLabel(_unit!.maxTimes),
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _commitFrequency(l10n),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    key: ValueKey<String>(
                      'habit-manager-freq-save-${widget.habit.id}',
                    ),
                    onPressed: () => _commitFrequency(l10n),
                    child: Text(l10n.commonSave),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: SpacingTokens.xs),
              child: TextButton(
                key: ValueKey<String>(
                  'habit-manager-freq-save-${widget.habit.id}',
                ),
                onPressed: () => _commitFrequency(l10n),
                child: Text(l10n.commonSave),
              ),
            ),
          if (_formError != null)
            Text(
              _formError!,
              key: ValueKey<String>(
                'habit-manager-freq-error-${widget.habit.id}',
              ),
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs11,
                height: 1.4,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
        ],
      );
    }
    return InkWell(
      key: ValueKey<String>('habit-manager-freq-${widget.habit.id}'),
      onTap: _startFreqEdit,
      child: Text(
        _frequencyLabel(widget.habit, l10n),
        style: TextStyle(
          fontFamily: AppFonts.mono,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs10_5,
          height: 1.4,
          color: t.meta,
        ),
      ),
    );
  }

  void _startNameEdit() {
    _nameCtrl.text = widget.habit.name;
    setState(() {
      _nameEditing = true;
      _freqEditing = false;
    });
    _focusSoon(_nameFocus);
  }

  void _cancelNameEdit() {
    if (!_nameEditing) {
      return;
    }
    _nameCtrl.text = widget.habit.name;
    setState(() => _nameEditing = false);
  }

  Future<void> _commitName(AppLocalizations l10n) async {
    if (!_nameEditing) {
      return;
    }
    final String name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _cancelNameEdit();
      return;
    }
    final bool ok = await widget.onSaveName(name);
    if (!mounted || !ok) {
      return;
    }
    setState(() => _nameEditing = false);
  }

  void _startFreqEdit() {
    _unit = HabitFrequencyUnit.fromCode(widget.habit.frequencyUnit);
    _timesCtrl.text = widget.habit.frequencyTimes?.toString() ?? '';
    setState(() {
      _freqEditing = true;
      _nameEditing = false;
      _formError = null;
    });
    if (_unit != null) {
      _focusSoon(_freqFocus);
    }
  }

  Future<void> _commitFrequency(AppLocalizations l10n) async {
    final HabitFrequencyUnit? unit = _unit;
    int? times;
    if (unit != null) {
      times = int.tryParse(_timesCtrl.text.trim());
      if (times == null || times < 1 || times > unit.maxTimes) {
        setState(() => _formError = l10n.habitManagerTimesInvalid(unit.maxTimes));
        return;
      }
    }
    final bool ok = await widget.onSaveFrequency(unit, times);
    if (!mounted || !ok) {
      return;
    }
    setState(() => _freqEditing = false);
  }

  void _focusSoon(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) {
        node.requestFocus();
      }
    });
  }

  /// `3次 每周` / `不限`。
  String _frequencyLabel(HabitData habit, AppLocalizations l10n) {
    final HabitFrequencyUnit? unit = HabitFrequencyUnit.fromCode(
      habit.frequencyUnit,
    );
    final int? times = habit.frequencyTimes;
    if (unit == null || times == null) {
      return l10n.habitManagerFrequencyNone;
    }
    return l10n.habitManagerFrequencyDisplay(times, _unitLabel(l10n, unit));
  }

  String _unitLabel(AppLocalizations l10n, HabitFrequencyUnit? unit) {
    return switch (unit) {
      null => l10n.habitManagerFrequencyNone,
      HabitFrequencyUnit.day => l10n.habitManagerFrequencyDay,
      HabitFrequencyUnit.week => l10n.habitManagerFrequencyWeek,
      HabitFrequencyUnit.month => l10n.habitManagerFrequencyMonth,
    };
  }
}

/// 新增结果：只回传表单值，写库由页面做（对话框不持有 `ref`）。
class _HabitDraft {
  const _HabitDraft({
    required this.name,
    required this.description,
    required this.unit,
    required this.times,
  });

  final String name;
  final String description;
  final HabitFrequencyUnit? unit;
  final int? times;
}

/// 新增对话框。
///
/// B42 起本对话框**只负责新增**：编辑改走行内就地编辑，所以没有 `habit` 入参。
class _HabitEditorDialog extends StatefulWidget {
  const _HabitEditorDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_HabitEditorDialog> createState() => _HabitEditorDialogState();
}

class _HabitEditorDialogState extends State<_HabitEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _times;
  HabitFrequencyUnit? _unit;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _description = TextEditingController();
    _times = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _times.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = widget.l10n;
    return AlertDialog(
      title: Text(l10n.habitManagerAdd),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('habit-manager-name-field'),
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.habitManagerNameLabel),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('habit-manager-desc-field'),
              controller: _description,
              decoration: InputDecoration(
                labelText: l10n.habitManagerDescriptionLabel,
              ),
            ),
            const SizedBox(height: SpacingTokens.snug),
            Text(
              l10n.habitManagerFrequencyLabel,
              style: const TextStyle(fontSize: AppFonts.fs12),
            ),
            const SizedBox(height: SpacingTokens.xs),
            Wrap(
              spacing: SpacingTokens.fine,
              runSpacing: SpacingTokens.xs,
              children: <Widget>[
                for (final HabitFrequencyUnit? unit in <HabitFrequencyUnit?>[
                  null,
                  HabitFrequencyUnit.day,
                  HabitFrequencyUnit.week,
                  HabitFrequencyUnit.month,
                ])
                  ChoiceChip(
                    key: ValueKey<String>(
                      'habit-manager-unit-${unit?.code ?? 'none'}',
                    ),
                    label: Text(_unitLabel(l10n, unit)),
                    selected: _unit == unit,
                    onSelected: (_) => setState(() {
                      _unit = unit;
                      if (unit == null) {
                        _times.clear();
                      }
                    }),
                  ),
              ],
            ),
            if (_unit != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              TextField(
                key: const ValueKey<String>('habit-manager-times-field'),
                controller: _times,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.habitManagerTimesLabel(_unit!.maxTimes),
                ),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(
                _error!,
                key: const ValueKey<String>('habit-manager-form-error'),
                style: TextStyle(
                  fontSize: AppFonts.fs12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('habit-manager-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.habitManagerCancel),
        ),
        TextButton(
          key: const ValueKey<String>('habit-manager-save'),
          onPressed: _submit,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }

  String _unitLabel(AppLocalizations l10n, HabitFrequencyUnit? unit) {
    return switch (unit) {
      null => l10n.habitManagerFrequencyNone,
      HabitFrequencyUnit.day => l10n.habitManagerFrequencyDay,
      HabitFrequencyUnit.week => l10n.habitManagerFrequencyWeek,
      HabitFrequencyUnit.month => l10n.habitManagerFrequencyMonth,
    };
  }

  void _submit() {
    final AppLocalizations l10n = widget.l10n;
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = l10n.habitManagerNameRequired);
      return;
    }
    int? times;
    if (_unit != null) {
      times = int.tryParse(_times.text.trim());
      if (times == null || times < 1 || times > _unit!.maxTimes) {
        setState(() => _error = l10n.habitManagerTimesInvalid(_unit!.maxTimes));
        return;
      }
    }
    Navigator.of(context).pop(
      _HabitDraft(
        name: name,
        description: _description.text.trim(),
        unit: _unit,
        times: times,
      ),
    );
  }
}

/// 该日期所在周的周一。
String _mondayOf(String date) {
  final DateTime? parsed = DateTime.tryParse(date);
  if (parsed == null) {
    return date;
  }
  final DateTime day = DateTime(parsed.year, parsed.month, parsed.day);
  return _isoOf(day.subtract(Duration(days: day.weekday - DateTime.monday)));
}

/// `2026-12-02` 平移 [days] 天；解析失败时原样返回。
String _shiftIsoDate(String date, int days) {
  final DateTime? parsed = DateTime.tryParse(date);
  if (parsed == null) {
    return date;
  }
  final DateTime shifted = DateTime(
    parsed.year,
    parsed.month,
    parsed.day + days,
  );
  return _isoOf(shifted);
}

/// `DateTime` → `YYYY-MM-DD`。
String _isoOf(DateTime date) {
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-$month-$day';
}