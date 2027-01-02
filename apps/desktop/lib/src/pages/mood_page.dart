import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../providers_p1.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../widgets/mood_section.dart';
import '../theme/spacing_tokens.dart';

/// 心态页（B43 / C7，B44 / 意见 1）。
///
/// 口径**只认** `packages\core_data\lib\src\mood_dimensions.dart` 的 3 + 2 结构
/// （[moodDimensionDefs]：[MoodPeriod.day] 三维在前、[MoodPeriod.week] 两维在后），
/// 不碰 `core_domain` 的 8 维 `MoodDimension` 枚举当作展示口径 ——
/// 那 8 维只是「主存列」，3+2 才是给人看的分组。
///
/// 本页是壳内**内容体**，不自建 `Scaffold`：滚动由 `LedgerPaper` 负责。
/// 写入仍归今日页的 `MoodSection`（唯一写入面），本页只读 —— 不造第二个
/// 心态数据源，也不造第二个写入面。
///
/// Key 契约：
/// - `mood-page`（页面根，保留）
/// - `mood-page-dim-<key>`（每个维度卡片）
/// - `mood-page-average`（均分）
/// - `mood-page-curve-daily` / `mood-page-curve-weekly`（两组折线画布）
/// - `mood-page-curve-daily-empty` / `mood-page-curve-weekly-empty`（各组空态）
/// - `mood-page-legend-<dimKey>`（图例项）
/// - `<curveKey>-yaxis` / `<curveKey>-x-first` / `<curveKey>-x-last`（坐标轴）
///
/// B44 起**不再渲染**「备注」与「近 30 天均分曲线」两个模块（用户意见 1）。
class MoodPage extends ConsumerWidget {
  /// 创建心态页。
  const MoodPage({super.key});

  /// 曲线窗口（天）。两组折线共用同一份区间快照。
  static const int historyDays = 30;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeTokens tokens = context.tokens;
    final AppLocalizations t = ref.watch(appLocalizationsProvider);
    final AsyncValue<DayLogData?> logAsync = ref.watch(dayLogProvider);
    final AsyncValue<MoodDimensionHistory> history = ref.watch(
      moodDimensionHistoryProvider(historyDays),
    );

    return Material(
      type: MaterialType.transparency,
      child: Column(
        key: const ValueKey<String>('mood-page'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            t.moodPageTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: AppTokens.gapSec),
          logAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (Object error, StackTrace stack) => Text(
              '$error',
              style: TextStyle(
                fontFamily: AppFonts.body,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            data: (DayLogData? log) => log == null
                ? Text(
                    t.moodPageCurveEmpty,
                    key: const ValueKey<String>('mood-page-empty'),
                    style: _metaStyle(tokens),
                  )
                : _MoodBody(log: log, t: t, tokens: tokens),
          ),
          const SizedBox(height: AppTokens.gapCard),
          _MoodCurveSection(
            period: MoodPeriod.day,
            title: t.moodPageCurveDailyTitle,
            curveKey: 'mood-page-curve-daily',
            history: history,
            emptyLabel: t.moodPageCurveEmpty,
            t: t,
            tokens: tokens,
          ),
          const SizedBox(height: AppTokens.gapCard),
          _MoodCurveSection(
            period: MoodPeriod.week,
            title: t.moodPageCurveWeeklyTitle,
            curveKey: 'mood-page-curve-weekly',
            history: history,
            emptyLabel: t.moodPageCurveEmpty,
            t: t,
            tokens: tokens,
          ),
        ],
      ),
    );
  }
}

/// 正文：3+2 维度 + 汇总。
class _MoodBody extends ConsumerWidget {
  const _MoodBody({required this.log, required this.t, required this.tokens});

  final DayLogData log;
  final AppLocalizations t;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 单一口径：直接复用今日页同一个 `moodProvider`，不另算一套。
    final MoodSummary summary = ref.watch(moodProvider(log));
    final int ratedCount = summary.scores.length;
    final double? average = ratedCount == 0
        ? null
        : summary.scores.values.fold<int>(0, (int a, int b) => a + b) /
              ratedCount;

    final List<MoodDimensionDef> daily = moodDimensionDefs
        .where((MoodDimensionDef d) => d.period == MoodPeriod.day)
        .toList(growable: false);
    final List<MoodDimensionDef> weekly = moodDimensionDefs
        .where((MoodDimensionDef d) => d.period == MoodPeriod.week)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _GroupHeader(text: t.moodPageDailyGroup, tokens: tokens),
        const SizedBox(height: SpacingTokens.sm),
        _DimensionGrid(defs: daily, summary: summary, t: t, tokens: tokens),
        const SizedBox(height: AppTokens.gapSec),
        _GroupHeader(text: t.moodPageWeeklyGroup, tokens: tokens),
        const SizedBox(height: SpacingTokens.sm),
        _DimensionGrid(defs: weekly, summary: summary, t: t, tokens: tokens),
        const SizedBox(height: AppTokens.gapSec),
        Row(
          children: <Widget>[
            Text(
              '${t.moodPageRatedCount} $ratedCount/${moodDimensionDefs.length}',
              key: const ValueKey<String>('mood-page-rated-count'),
              style: _metaStyle(tokens),
            ),
            const Spacer(),
            Text(
              average == null
                  ? '—'
                  : '${t.moodPageAverage} ${average.toStringAsFixed(1)}',
              key: const ValueKey<String>('mood-page-average'),
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontFamilyFallback: AppFonts.bodyFallback,
                fontSize: AppFonts.fs12,
                height: 1.4,
                color: tokens.ink,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 一个分组（每日 / 每周）的小标题。
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.text, required this.tokens});

  final String text;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(width: 3, height: 12, color: tokens.accent),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs12,
            height: 1.4,
            color: tokens.ink2,
          ),
        ),
      ],
    );
  }
}

/// 维度卡片网格。
class _DimensionGrid extends StatelessWidget {
  const _DimensionGrid({
    required this.defs,
    required this.summary,
    required this.t,
    required this.tokens,
  });

  final List<MoodDimensionDef> defs;
  final MoodSummary summary;
  final AppLocalizations t;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SpacingTokens.sm,
      runSpacing: SpacingTokens.sm,
      children: <Widget>[
        for (final MoodDimensionDef def in defs)
          _DimensionCard(
            def: def,
            score: summary.scores[def.primary],
            t: t,
            tokens: tokens,
          ),
      ],
    );
  }
}

/// 单个维度卡片：名称 + 说明 + 分数点阵。
class _DimensionCard extends StatelessWidget {
  const _DimensionCard({
    required this.def,
    required this.score,
    required this.t,
    required this.tokens,
  });

  final MoodDimensionDef def;
  final int? score;
  final AppLocalizations t;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    final int? value = score;
    return Container(
      key: ValueKey<String>('mood-page-dim-${def.key}'),
      width: 190,
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.snug, vertical: SpacingTokens.sm),
      decoration: BoxDecoration(
        color: tokens.paper,
        border: Border.all(color: tokens.hairStrong),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  moodDimensionLabel(def, t),
                  style: TextStyle(
                    fontFamily: AppFonts.body,
                    fontFamilyFallback: AppFonts.bodyFallback,
                    fontSize: AppFonts.fs13,
                    height: 1.4,
                    color: tokens.ink,
                  ),
                ),
              ),
              Text(
                value == null ? '—' : '$value',
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontFamilyFallback: AppFonts.bodyFallback,
                  fontSize: AppFonts.fs12,
                  height: 1.4,
                  color: value == null ? tokens.faint : tokens.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.xs),
          // 1..5 点阵：已达分的点用 accent，其余 hair —— 不给维度新配色。
          Row(
            children: <Widget>[
              for (var i = 1; i <= 5; i++)
                Container(
                  margin: const EdgeInsets.only(right: SpacingTokens.xs),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: (value ?? 0) >= i ? tokens.accent : tokens.hair,
                  ),
                ),
            ],
          ),
          const SizedBox(height: SpacingTokens.xs),
          Text(
            moodDimensionDesc(def, t),
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: AppFonts.fs11,
              height: 1.4,
              color: tokens.meta,
            ),
          ),
        ],
      ),
    );
  }
}

/// 一组维度折线（日组 3 条线 / 周组 2 条线）。
///
/// 数据由 [moodDimensionHistoryProvider] 一次取回，本段只负责选组、画线与标签。
/// 空态判定按「该组是否至少有一个桶有值」，而不是按整页是否为空 ——
/// 刚打完日维度、周维度还没打时，日组有图、周组显示空态，这是正确行为。
class _MoodCurveSection extends StatelessWidget {
  const _MoodCurveSection({
    required this.period,
    required this.title,
    required this.curveKey,
    required this.history,
    required this.emptyLabel,
    required this.t,
    required this.tokens,
  });

  final MoodPeriod period;
  final String title;
  final String curveKey;
  final AsyncValue<MoodDimensionHistory> history;
  final String emptyLabel;
  final AppLocalizations t;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _GroupHeader(text: title, tokens: tokens),
        const SizedBox(height: SpacingTokens.sm),
        history.when(
          loading: () => const LinearProgressIndicator(),
          error: (Object error, StackTrace stack) => Text(
            '$error',
            style: _metaStyle(tokens),
          ),
          data: (MoodDimensionHistory data) {
            final List<MoodDimensionPoint> points = period == MoodPeriod.day
                ? data.daily
                : data.weekly;
            final bool hasAny = points.any(
              (MoodDimensionPoint point) => point.rated,
            );
            if (!hasAny) {
              return Text(
                emptyLabel,
                key: ValueKey<String>('$curveKey-empty'),
                style: _metaStyle(tokens),
              );
            }
            final List<MoodCurveSeries> series = _seriesFor(
              period: period,
              points: points,
              t: t,
              tokens: tokens,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _CurveLegend(series: series, tokens: tokens),
                const SizedBox(height: SpacingTokens.fine),
                SizedBox(
                  height: 132,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Column(
                        key: ValueKey<String>('$curveKey-yaxis'),
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          // 刻度与写入面一致：0..10 共 11 档（`moodScoreMax = 10`）。
                          for (final int tick in const <int>[10, 5, 0])
                            Text(tick.toString(), style: _axisStyle(tokens)),
                        ],
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: CustomPaint(
                          key: ValueKey<String>(curveKey),
                          painter: MoodCurvesPainter(
                            series: series,
                            minValue: 0,
                            maxValue: 10,
                            gridColor: tokens.hairSoft,
                            axisColor: tokens.hair,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: SpacingTokens.xs),
                Row(
                  children: <Widget>[
                    const SizedBox(width: 28),
                    Text(
                      points.first.bucket,
                      key: ValueKey<String>('$curveKey-x-first'),
                      style: _axisStyle(tokens),
                    ),
                    const Spacer(),
                    Text(
                      points.last.bucket,
                      key: ValueKey<String>('$curveKey-x-last'),
                      style: _axisStyle(tokens),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// 图例：一条线一项（颜色条 + 维度名）。
class _CurveLegend extends StatelessWidget {
  const _CurveLegend({required this.series, required this.tokens});

  final List<MoodCurveSeries> series;
  final ThemeTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SpacingTokens.md,
      runSpacing: SpacingTokens.fine,
      children: <Widget>[
        for (final MoodCurveSeries line in series)
          Row(
            key: ValueKey<String>('mood-page-legend-${line.dimensionKey}'),
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 10,
                height: 3,
                decoration: BoxDecoration(
                  color: line.color,
                  borderRadius: BorderRadius.circular(1.5),
                ),
              ),
              const SizedBox(width: 5),
              Text(line.label, style: _axisStyle(tokens)),
            ],
          ),
      ],
    );
  }
}

/// 按维度把桶序列摊成一条线。
List<MoodCurveSeries> _seriesFor({
  required MoodPeriod period,
  required List<MoodDimensionPoint> points,
  required AppLocalizations t,
  required ThemeTokens tokens,
}) {
  final Map<String, Color> palette = moodCurvePalette(tokens);
  return <MoodCurveSeries>[
    for (final MoodDimensionDef def in moodDimensionDefs)
      if (def.period == period)
        MoodCurveSeries(
          dimensionKey: def.key,
          label: moodDimensionLabel(def, t),
          color: palette[def.key] ?? tokens.accent,
          values: <double?>[
            for (final MoodDimensionPoint point in points) point.scoreOf(def.key),
          ],
        ),
  ];
}

/// 页内配色：字面量已收进 `theme_tokens.dart` 的 `MoodCurvePalette`（B135），
/// 不给维度加第二个 token 概念；浅底用低饱和暖调、深底用同色系的提亮档，
/// 保证纸面上都能看清。
///
/// 三个标识符**公开**（B45 · D-45-e）：色板判据要能被测试直接断言
/// 「五条线两两不同」「positiveMind 与 efficiency 色相差 ≥90°」，
/// 私有常量只能靠渲染像素推断，判据不硬。
Map<String, Color> moodCurvePalette(ThemeTokens tokens) {
  final bool dark = tokens.paper.computeLuminance() < 0.5;
  return dark ? moodCurvePaletteDark : moodCurvePaletteLight;
}

/// 浅色纸面（`paper` 亮度高）用的五条线颜色。
///
/// `positiveMind` 由蓝灰 `0xFF4A5A82` 改紫（B45 · D-45-e）：原色与
/// `efficiency` 的墨绿在色相上只差约 60°，五条线里最容易被看混的一对。
/// 紫色约 271°，与 `efficiency`（约 158°）拉开 ≥90°。
const Map<String, Color> moodCurvePaletteLight = <String, Color>{
  'fulfillment': MoodCurvePalette.fulfillmentLight,
  'efficiency': MoodCurvePalette.efficiencyLight,
  'positiveMind': MoodCurvePalette.positiveMindLight,
  'selfEfficacy': MoodCurvePalette.selfEfficacyLight,
  'contribution': MoodCurvePalette.contributionLight,
};

/// 深色纸面用的五条线颜色（同色系提亮，避免黑底压成一片）。
const Map<String, Color> moodCurvePaletteDark = <String, Color>{
  'fulfillment': MoodCurvePalette.fulfillmentDark,
  'efficiency': MoodCurvePalette.efficiencyDark,
  'positiveMind': MoodCurvePalette.positiveMindDark,
  'selfEfficacy': MoodCurvePalette.selfEfficacyDark,
  'contribution': MoodCurvePalette.contributionDark,
};

/// 一条折线：维度 key + 图例文字 + 颜色 + 逐桶取值（`null` = 该桶未评，断线）。
class MoodCurveSeries {
  /// 创建一条折线。
  const MoodCurveSeries({
    required this.dimensionKey,
    required this.label,
    required this.color,
    required this.values,
  });

  /// 维度 key（同 [moodDimensionDefs] 的 `key`）。
  final String dimensionKey;

  /// 图例文字。
  final String label;

  /// 线色。
  final Color color;

  /// 逐桶取值；`null` 处**断线**，不补 0。
  final List<double?> values;
}

/// 多条折线画布：纵轴固定 [minValue]..[maxValue]，`null` 处断开。
class MoodCurvesPainter extends CustomPainter {
  /// 创建画布。
  const MoodCurvesPainter({
    required this.series,
    required this.minValue,
    required this.maxValue,
    required this.gridColor,
    required this.axisColor,
  });

  /// 要画的线（顺序即图例顺序）。
  final List<MoodCurveSeries> series;

  /// 纵轴下界（含）。
  final double minValue;

  /// 纵轴上界（含）。
  final double maxValue;

  /// 网格线颜色。
  final Color gridColor;

  /// 轴线颜色。
  final Color axisColor;

  @override
  void paint(Canvas canvas, Size size) {
    const double inset = 4;
    final double left = inset;
    final double right = size.width - inset;
    final double top = inset;
    final double bottom = size.height - inset;
    final double width = right - left;
    final double height = bottom - top;
    if (width <= 0 || height <= 0) {
      return;
    }

    // 横向网格：0 / 5 / 10 三档，与左侧刻度一一对齐。
    final Paint grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var row = 0; row <= 2; row++) {
      final double y = top + height * row / 2;
      canvas.drawLine(Offset(left, y), Offset(right, y), grid);
    }
    canvas.drawLine(
      Offset(left, bottom),
      Offset(right, bottom),
      Paint()
        ..color = axisColor
        ..strokeWidth = 1,
    );

    final double span = maxValue - minValue;
    for (final MoodCurveSeries line in series) {
      final Paint stroke = Paint()
        ..color = line.color
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final Paint dot = Paint()..color = line.color;
      final int count = line.values.length;
      Offset? previous;
      for (var i = 0; i < count; i++) {
        final double? value = line.values[i];
        if (value == null) {
          // 断开：不把「没记录」连成一条斜线，也不补 0。
          previous = null;
          continue;
        }
        final double x = count > 1
            ? left + width * i / (count - 1)
            : (left + right) / 2;
        final double ratio = span <= 0
            ? 0
            : (value.clamp(minValue, maxValue).toDouble() - minValue) / span;
        final Offset current = Offset(x, top + height - ratio * height);
        if (previous != null) {
          canvas.drawLine(previous, current, stroke);
        }
        canvas.drawCircle(current, 2, dot);
        previous = current;
      }
    }
  }

  @override
  bool shouldRepaint(MoodCurvesPainter oldDelegate) => true;
}

TextStyle _metaStyle(ThemeTokens tokens) => TextStyle(
  fontFamily: AppFonts.body,
  fontFamilyFallback: AppFonts.bodyFallback,
  fontSize: AppFonts.fs12,
  height: 1.5,
  color: tokens.meta,
);

TextStyle _axisStyle(ThemeTokens tokens) => TextStyle(
  fontFamily: AppFonts.mono,
  fontFamilyFallback: AppFonts.bodyFallback,
  fontSize: AppFonts.fs10,
  height: 1.2,
  color: tokens.meta,
);