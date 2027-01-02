// apps/desktop/test/b37_learning_display_test.dart
//
// B37 W1 判别性测试：三处界面调整（`docs/b37-plan.md` D-37-b…g）。
//
// 五组（§4 验收判据 3）：
//  T1（4 例）markdown 正文尺度表：标题三级 / 段落·加粗·行内代码·引用 /
//            块间距（普通 12 + 标题上距 + 上块标题下距）/ 列表项行高与项间；
//  T2（2 例）列表 marker 列：无序·有序共用 20px 右对齐定宽列；长行折行后
//            正文左边界仍与首行一致（marker 列 20 + 空隙 6 = 26，B38 去掉了块缩进 6）；
//  T3（3 例）「结束」按钮改文案为「移出计划」/ `Remove from plan`：key 不变、
//            动作仍是 `setPlanStatus(done)`（点完计划行消失）、窄栏 240 不溢出；
//  T4（2 例）分类标签行距：相邻标签 `dy` 差 ≥ 旧按钮高 + 4、标题→首标签 6→10、
//            指示条仍 3px；
//  T5（1 例）版本 `1.2.30+28`：常量三项 + pubspec 逐字 + `lib/` 下无 `1.2.2` 残留；P0.1 出包前抬版 1.2.30+28（营销号 1.2.29→1.2.30，构建号 27→28）。
//
// B38 同步（`docs/b38-plan.md` D-38-i，规格变更非弱化）：T1a 标题尺度改 22/18/15.5，
//  T1b 引用内边距 12→24，T1c 块间距按 D-38-c 等式表，T2b 左边界 32→26、正文宽
//  268→274，T5 版本 1.2.2+3→1.2.4+5。逐条理由见 `reports/b38-w1-report.md` §5。
//
// 判别性（旧实现必红，逐条自证见报告 `reports/b37-w1-report.md`）：
//  * 标题仍用旧统一字级 ⇒ T1a 红；引用仍是旧内边距 ⇒ T1b 红；块间距仍是固定值
//    ⇒ T1c 红；列表项仍 13/1.5、marker 仍是旧小圆点 ⇒ T1d 红；
//  * marker 还是自由宽度 `Text` ⇒ T2a 红；没有 20px 列 ⇒ T2b 的 26 左边界红；
//  * 按钮仍用 `learningPlanEnd` ⇒ T3a / T3b 红；把动作改成只改本地状态 ⇒ T3c 红；
//  * 标签没有上下 4 内边距 / 标签间没有 4 间隔 ⇒ T4a 红；标题间距仍 6 ⇒ T4b 红；
//  * 版本停在 `1.2.2+3` ⇒ T5 红。
import 'dart:io';

import 'package:fluxlog/src/app_version.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_fonts.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/learning/learning_plan_section.dart';
import 'package:fluxlog/src/widgets/learning/learning_resource_section.dart';
import 'package:fluxlog/src/widgets/learning/learning_study_body_markdown.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _materialId = 'lmat-seed-100words';

/// 四节夹具：与 b35 同口径（15 分钟一片）。
const List<LearningSectionDraft> _drafts = <LearningSectionDraft>[
  LearningSectionDraft(id: 'sec-1', title: '词根导论', minutes: 15),
  LearningSectionDraft(id: 'sec-2', title: '高频动词', minutes: 15),
  LearningSectionDraft(id: 'sec-3', title: '场景会话', minutes: 15),
  LearningSectionDraft(id: 'sec-4', title: '复习巩固', minutes: 15),
];

/// T1 夹具：三级标题 + 段落（加粗 / 行内代码）+ 无序 + 有序 + 引用，共 7 块。
const String _styleDoc = '''
# 一级标题

段落**加粗**与`代码`混排。

## 二级标题

### 三级标题

- 项一
- 项二

1. 第一
2） 第二

> 引用一句
''';

/// T2 夹具：长短两枚无序项（验证折行）+ 半角 / 全角有序项（验证 marker 文本）。
const String _markerDoc = '''
- 短项
- 这是一条很长的列表项正文，用来验证折行以后第二行的文字左边界与第一行完全一致，不会跑到 marker 列下面去。

1. 有序甲
2） 有序乙
''';

/// 内存真库 + 真仓储 + 固定今天 + 指定语言。
final class _Harness {
  _Harness._(this.db, this.repos, this.container);

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;

  static _Harness create({AppLanguage language = AppLanguage.zh}) {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b37-learning-display-test',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        // 不依赖「偏好表默认语言」这种间接事实：直接把文案表钉死。
        appLocalizationsProvider.overrideWithValue(
          AppLocalizations.forLanguage(language),
        ),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(db, repos, container);
  }
}

ThemeData _theme() => AppTheme.light(DensityProfile.comfortable);

ThemeTokens _tokens() => _theme().extension<ThemeTokens>()!;

/// 按「纯文本」找 `Text`（`Text.rich` 的 `data` 为 null，必须读 span 纯文本）。
Finder _text(String value) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Text &&
      (widget.data ?? widget.textSpan?.toPlainText()) == value,
  description: 'Text("$value")',
);

/// 按「包含」找 `Text`（长行折行用例）。
Finder _textContaining(String value) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Text &&
      (widget.data ?? widget.textSpan?.toPlainText() ?? '').contains(value),
  description: 'Text(contains "$value")',
);

Finder _block(int index) => find.byKey(ValueKey<String>('md-block-$index'));

/// 块内第一个 `Text`（标题 / 段落 / 引用块各只有一个）。
Text _blockText(WidgetTester tester, int index) => tester.widget<Text>(
  find.descendant(of: _block(index), matching: find.byType(Text)).first,
);

/// 相邻块的视觉间距 = 两块矩形间隙 + 下一块 `Padding.top`（间距由该内边距承载）。
double _gap(WidgetTester tester, int previous, int next) {
  final EdgeInsets pad =
      tester.widget<Padding>(_block(next)).padding as EdgeInsets;
  return tester.getTopLeft(_block(next)).dy -
      tester.getBottomLeft(_block(previous)).dy +
      pad.top;
}

/// 只渲染 markdown 正文（自带 `MaterialApp` + 产品真主题 ⇒ `context.tokens` 可用）。
Future<void> _pumpMarkdown(
  WidgetTester tester,
  String doc, {
  double width = 800,
}) async {
  await tester.pumpWidget(
    // B87 W5：正文视图现在经 L10nScope 取图片 alt 文案。生产环境由 app.dart 的
    // 根 widget 挂 scope，这里补同一条前提（默认中文态，渲染结果与改前逐字一致）。
    l10nScope(
      MaterialApp(
        theme: _theme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: LearningMarkdownView(blocks: parseLearningMarkdown(doc)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// 等真库流回来（禁用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 卸树并把挂起的定时器跑掉（drift / 动画）。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

Future<String> _seedPlan(_Harness harness) async {
  await seedLearningModule(harness.db);
  await harness.repos.learning.replaceSections(_materialId, _drafts);
  return harness.repos.learning.createPlan(
    materialId: _materialId,
    weekdayMask: WeekdayMask.workdays,
    dailyMinutes: 30,
    startDay: _today,
  );
}

/// 只渲染「学习计划」模块（组件级装配：既有测试没有组件级样例）。
Future<void> _pumpPlanSection(
  WidgetTester tester,
  _Harness harness, {
  double? width,
}) async {
  Widget child = const LearningPlanSection(showHeader: false);
  if (width != null) {
    child = Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    );
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: l10nScope(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// 只渲染「学习资源」模块。
Future<void> _pumpResourceSection(
  WidgetTester tester,
  _Harness harness,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: l10nScope(
        MaterialApp(
          theme: _theme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: const LearningResourceSection(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// 从当前目录向上找含 `pubspec.yaml` 的包根（T5 读盘）。
Directory _packageRoot() {
  Directory dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) {
      return dir;
    }
    final Directory parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('从 ${Directory.current.path} 向上找不到 pubspec.yaml');
    }
    dir = parent;
  }
}

void main() {
  final ThemeTokens t = _tokens();

  group('B37 W1 T1 · markdown 正文尺度表（D-37-b）', () {
    testWidgets('::B37-T1a:: 标题 H1 22/1.35/w700、H2 18/1.4/w700、H3 15.5/1.5/w600，色 ink', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _styleDoc);

      final List<(int, double, double, FontWeight)> expects =
          <(int, double, double, FontWeight)>[
            (0, 22, 1.35, FontWeight.w700), // H1
            (2, 18, 1.4, FontWeight.w700), // H2
            (3, 15.5, 1.5, FontWeight.w600), // H3
          ];
      for (final (int index, double size, double height, FontWeight weight)
          in expects) {
        final TextStyle style = _blockText(tester, index).style!;
        expect(style.fontSize, size, reason: '块 $index 标题字号');
        expect(style.height, height, reason: '块 $index 标题行高');
        expect(style.fontWeight, weight, reason: '块 $index 标题字重');
        expect(style.color, t.ink, reason: '块 $index 标题色必须是 ink');
        expect(style.fontFamily, AppFonts.body, reason: '字体族沿用 body，不许换族');
      }
    });

    testWidgets('::B37-T1b:: 段落 13.5/1.85/ink2；加粗 w700/ink；行内代码 12 mono/hairSoft；引用 meta+竖条', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _styleDoc);

      final TextStyle paragraph = _blockText(tester, 1).style!;
      expect(paragraph.fontSize, 13.5);
      expect(paragraph.height, 1.85);
      expect(paragraph.color, t.ink2);

      final List<InlineSpan> spans = (_blockText(tester, 1).textSpan! as TextSpan)
          .children!
          .cast<InlineSpan>()
          .toList();
      TextSpan spanOf(String text) =>
          spans.cast<TextSpan>().firstWhere((TextSpan s) => s.text == text);

      final TextStyle strong = spanOf('加粗').style!;
      expect(strong.fontWeight, FontWeight.w700);
      expect(strong.color, t.ink, reason: '行内加粗要随块升到 ink（与正文 ink2 区分）');
      expect(strong.fontSize, 13.5, reason: '加粗不改字号，只升字重与色');

      final TextStyle code = spanOf('代码').style!;
      expect(code.fontSize, 12);
      expect(code.fontFamily, AppFonts.mono);
      expect(code.height, 1.6);
      expect(code.backgroundColor, t.hairSoft);
      expect(code.color, t.ink2);

      // 引用块：2px hair 左竖条 + sunken 底 + 内边距（上下 6 / 左 24 / 右 10）。
      // 左 24 + 竖条 2 = 26，与 `_textLeft` 唯一左基线对齐（D-38-a）。
      final Container box = tester.widget<Container>(
        find.descendant(of: _block(6), matching: find.byType(Container)),
      );
      final BoxDecoration decoration = box.decoration! as BoxDecoration;
      expect(decoration.color, t.sunken, reason: '引用底色 sunken');
      final Border border = decoration.border! as Border;
      expect(border.left.width, 2, reason: '左竖条仍是 2px');
      expect(border.left.color, t.hair);
      expect(box.padding, const EdgeInsets.fromLTRB(24, 6, 10, 6));

      final TextStyle quote = _blockText(tester, 6).style!;
      expect(quote.fontSize, 13.5);
      expect(quote.height, 1.8);
      expect(quote.color, t.meta);
    });

    testWidgets('::B37-T1c:: 块间距 = 12 + 上块标题下距 + 本块标题上距', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _styleDoc);

      // 尺度表按 D-38-c 重排后的 8 条等式（段前 24/20/16、段后 8/6/4）。
      // 0 H1 → 1 段落：12 + H1 下距 8 = 20
      expect(_gap(tester, 0, 1), closeTo(20, 0.01));
      // 1 段落 → 2 H2：12 + H2 上距 20 = 32
      expect(_gap(tester, 1, 2), closeTo(32, 0.01));
      // 2 H2 → 3 H3：12 + H2 下距 6 + H3 上距 16 = 34
      expect(_gap(tester, 2, 3), closeTo(34, 0.01));
      // 3 H3 → 4 无序列表：12 + H3 下距 4 = 16
      expect(_gap(tester, 3, 4), closeTo(16, 0.01));
      // 4 → 5、5 → 6：两侧都不是标题 ⇒ 普通块间距 12
      expect(_gap(tester, 4, 5), closeTo(12, 0.01));
      expect(_gap(tester, 5, 6), closeTo(12, 0.01));
      // 首块上方不留白。
      expect(tester.getTopLeft(_block(0)).dy, 0);
    });

    testWidgets('::B37-T1d:: 列表项 13.5/1.8、项间 6；无序 marker 是 U+00B7 15/w700/ink', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _styleDoc);

      final TextStyle item = _text('项一').evaluate().isEmpty
          ? tester.widget<Text>(_textContaining('项一')).style!
          : tester.widget<Text>(_text('项一')).style!;
      expect(item.fontSize, 13.5);
      expect(item.height, 1.8, reason: '列表项行高 1.8（比段落 1.85 略紧，D-37-b）');
      expect(item.color, t.ink2);

      final Finder marker = _text('·').first;
      final Text markerText = tester.widget<Text>(marker);
      expect(
        markerText.data!.codeUnitAt(0),
        0x00B7,
        reason: '无序 marker 必须是 U+00B7 中点，不许换成 U+2022 圆点',
      );
      expect(markerText.data, '·');
      final TextStyle markerStyle = markerText.style!;
      expect(markerStyle.fontSize, 15);
      expect(markerStyle.height, 1.62, reason: '15×1.62 = 13.5×1.8 ⇒ 与首行正文同高');
      expect(markerStyle.fontWeight, FontWeight.w700);
      expect(markerStyle.color, t.ink);

      // 项间 6：第二项 Text 的顶 - 第一项 Text 的底。
      expect(
        tester.getTopLeft(_text('项二')).dy -
            tester.getBottomLeft(_text('项一')).dy,
        closeTo(6, 0.01),
      );
    });
  });

  group('B37 W1 T2 · 列表 marker 列（D-37-c）', () {
    testWidgets('::B37-T2a:: 无序 / 有序共用 20px 右对齐列，有序 marker 保留原序号', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _markerDoc);

      for (final String marker in <String>['·', '1.', '2）']) {
        final Finder text = _text(marker).first;
        final SizedBox column = tester.widget<SizedBox>(
          find.ancestor(of: text, matching: find.byType(SizedBox)).first,
        );
        expect(
          column.width,
          20,
          reason: 'marker「$marker」的列宽必须是 20（D-37-c）',
        );
        expect(
          tester.widget<Text>(text).textAlign,
          TextAlign.right,
          reason: 'marker「$marker」必须右对齐（悬挂缩进）',
        );
      }

      // 有序 marker 文本保留 `1.` / `2）` 原样，正文各自成段。
      expect(_text('有序甲'), findsOneWidget);
      expect(_text('有序乙'), findsOneWidget);
      expect(_textContaining('1. 有序甲'), findsNothing, reason: '序号不许留在正文里');
    });

    testWidgets('::B37-T2b:: 长行折行后正文左边界仍与首行一致（20 + 6 = 26）', (
      WidgetTester tester,
    ) async {
      await _pumpMarkdown(tester, _markerDoc, width: 300);

      final Finder body = _textContaining('这是一条很长的列表项正文');
      expect(
        tester.getSize(body).height,
        greaterThan(50),
        reason: '夹具必须真的折成 ≥3 行（13.5×1.8 = 24.3/行）',
      );
      expect(
        tester.getTopLeft(body).dx - tester.getTopLeft(_block(0)).dx,
        closeTo(26, 0.01),
        reason: '正文左边界 = marker 列 20 + 空隙 6 = 唯一左基线 26（D-38-a）；'
            '折行后的第二行沿用同一左边界（不是跑到 marker 列下）',
      );
      // 正文列确实被 marker 列挤窄（274 = 300 - 26），不是整宽绘制。
      expect(tester.getSize(body).width, closeTo(274, 0.01));
    });
  });

  group('B37 W1 T3 · 「结束」改文案为「移出计划」（D-37-e）', () {
    testWidgets('::B37-T3a:: 中文文案「移出计划」，按钮 key 不变，旧键字面保留', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      late String planId;
      await tester.runAsync(() async {
        planId = await _seedPlan(harness);
      });
      await _pumpPlanSection(tester, harness);

      final Finder button = find.byKey(
        ValueKey<String>('learning-plan-end-$planId'),
      );
      expect(button, findsOneWidget, reason: 'key 必须保持（B35/B36 的抓手指）');
      final Text label = tester.widget<Text>(
        find.descendant(of: button, matching: find.byType(Text)),
      );
      expect(label.data, '移出计划');
      expect(label.data, AppLocalizations.forLanguage(
        AppLanguage.zh,
      ).learningPlanRemove);
      expect(_text('结束'), findsNothing, reason: '旧文案不许再出现在这一行');

      // 旧键「保留原义原字面」：只增不改。
      final AppLocalizations zh = AppLocalizations.forLanguage(AppLanguage.zh);
      expect(zh.learningPlanEnd, '结束');
      expect(zh.learningPlanRemove, '移出计划');

      await _flushTimers(tester);
    });

    testWidgets('::B37-T3b:: 英文环境文案 Remove from plan', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create(language: AppLanguage.en);
      late String planId;
      await tester.runAsync(() async {
        planId = await _seedPlan(harness);
      });
      await _pumpPlanSection(tester, harness);

      final Finder button = find.byKey(
        ValueKey<String>('learning-plan-end-$planId'),
      );
      expect(button, findsOneWidget);
      final Text label = tester.widget<Text>(
        find.descendant(of: button, matching: find.byType(Text)),
      );
      expect(label.data, 'Remove from plan');
      expect(_text('End'), findsNothing);
      expect(
        AppLocalizations.forLanguage(AppLanguage.en).learningPlanRemove,
        'Remove from plan',
      );

      await _flushTimers(tester);
    });

    testWidgets('::B37-T3c:: 点击仍把计划置 done（行消失），240 窄栏无溢出异常', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      late String planId;
      await tester.runAsync(() async {
        planId = await _seedPlan(harness);
      });
      await _pumpPlanSection(tester, harness, width: 240);

      final Finder button = find.byKey(
        ValueKey<String>('learning-plan-end-$planId'),
      );
      expect(button, findsOneWidget, reason: '点之前必须真的在树上');
      expect(tester.takeException(), isNull, reason: '窄栏首帧不许溢出');

      await tester.tap(button);
      await _settle(tester);

      // 动作仍是 `setPlanStatus(done)` ⇒ 该计划离开「生效中」列表。
      expect(
        find.byKey(ValueKey<String>('learning-plan-end-$planId')),
        findsNothing,
        reason: '点完计划行必须消失（仍写 done，不是只改文案）',
      );
      expect(
        find.byKey(ValueKey<String>('learning-plan-item-$planId')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });
  });

  group('B37 W1 T4 · 资源分类行距（D-37-f）', () {
    testWidgets('::B37-T4a:: 相邻标签 dy 差 ≥ 旧按钮高 + 4（实测 +12：上下内边距 4 + 间隔 4）', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      await _pumpResourceSection(tester, harness);

      final Finder all = find.byKey(
        const ValueKey<String>('learning-category-all'),
      );
      final Finder language = find.byKey(
        const ValueKey<String>('learning-category-chip-lcat-seed-language'),
      );
      expect(all, findsOneWidget, reason: '「全部」标签必须在');
      expect(language, findsOneWidget, reason: '种子分类标签必须在（判别力前提）');

      final double oldButtonHeight = tester.getSize(all).height;
      final double step =
          tester.getTopLeft(language).dy - tester.getTopLeft(all).dy;
      expect(
        step,
        greaterThanOrEqualTo(oldButtonHeight + 4),
        reason: '契约阈值：相邻标签 dy 差 ≥ 旧按钮高 + 4',
      );
      expect(
        step,
        closeTo(oldButtonHeight + 12, 0.01),
        reason: '①上下内边距 4+4 与 ②标签间 4 都做 ⇒ 实测 +12（比契约阈值更强）',
      );
    });

    testWidgets('::B37-T4b:: 标题与首标签间距 6→10，指示条仍 3px，左列仍 168', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      await _pumpResourceSection(tester, harness);

      final Finder all = find.byKey(
        const ValueKey<String>('learning-category-all'),
      );
      final Finder title = _text('资源分类');
      expect(title, findsOneWidget);

      // 标题底 → 标签顶 = SizedBox(10) + 标签外层上内边距 4。
      expect(
        tester.getTopLeft(all).dy - tester.getBottomLeft(title).dy,
        closeTo(14, 0.01),
        reason: '标题与首个标签间距 6→10（另加 D-37-f ① 的上内边距 4）',
      );

      for (final String key in <String>[
        'learning-category-tab-indicator-all',
        'learning-category-tab-indicator-lcat-seed-language',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey<String>(key))).width,
          3,
          reason: '指示条仍 3px（$key）',
        );
      }

      // 左列宽仍 168：按钮宽 = 168 - 12(右内边距) - 1(右边框 hairSoft) - 3(指示条) - 6(空隙) = 146。
      final double buttonWidth = tester.getSize(all).width;
      expect(
        buttonWidth,
        closeTo(146, 0.01),
        reason: '左列仍 168 宽（右侧 12 内边距 + 1px 边框 + 3px 指示条 + 6 空隙 ⇒ 按钮 146）',
      );
    });
  });

  group('B37 W1 T5 · 版本 1.2.30+28（D-37-g）', () {
    test('::B37-T5:: 常量三项 + pubspec 逐字一致，lib 下无 1.2.2 残留', () {
      // B43 抬版 1.2.7+8 → 1.2.8+9（docs\b43-plan.md §216 / §334 由 A 组统一改），
      // Task 46 / D-46-g 再抬 1.2.8+9（构建号不动）；B49 出包前抬版 1.2.13+10；B50 出包前抬版 1.2.14+11；B52 出包前抬版 1.2.15+12；B66 出包前抬版 1.2.16+13；B74 出包前抬版 1.2.19+16；B75 抬构建号 1.2.19+17（关于页并入设置标签，营销号不变）；B88 抬版 1.2.22+20（营销号 1.2.21→1.2.22，构建号 19→20）；B94 出包前抬版 1.2.23+21（营销号 1.2.22→1.2.23，构建号 20→21）；B95 出包前抬版 1.2.24+22（营销号 1.2.23→1.2.24，构建号 21→22）；B109 出包前抬版 1.2.25+23（营销号 1.2.24→1.2.25，构建号 22→23）；B115 出包前抬版 1.2.26+24（营销号 1.2.25→1.2.26，构建号 23→24）；B134 出包前抬版 1.2.27+25（营销号 1.2.26→1.2.27，构建号 24→25）；B136-R 出包前抬版 1.2.28+26（营销号 1.2.27→1.2.28，构建号 25→26）；P0 出包前抬版 1.2.29+27（营销号 1.2.28→1.2.29，构建号 26→27）；P0.1 出包前抬版 1.2.30+28（营销号 1.2.29→1.2.30，构建号 27→28）
      // 断言跟着盘上真实值同步；`lib/` 下无 `1.2.2` 残留的检查保留，
      // 但改为精确版本 token（`1.2.2` 后面不许紧跟数字），否则 `1.2.2` 系列版本号会被误判为残留。
      expect(kAppVersion, '1.2.30');
      expect(kAppBuildNumber, '28');
      expect(kAppVersionFull, '1.2.30+28');

      final Directory root = _packageRoot();
      final String pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
      expect(
        RegExp(r'^version:\s*1\.2\.30\+28\s*$', multiLine: true).hasMatch(pubspec),
        isTrue,
        reason: 'pubspec.yaml 的 version 行必须逐字是 `version: 1.2.30+28`',
      );

      final List<String> stale = <String>[];
      final Directory lib = Directory('${root.path}/lib');
      // 精确版本 token：`1.2.2` 之后不得紧跟数字（避免把 1.2.20 / 1.2.21 误判为残留）。
      final RegExp staleVersion = RegExp(r'1\.2\.2(?!\d)');
      for (final FileSystemEntity entity in lib.listSync(recursive: true)) {
        if (entity is File &&
            entity.path.endsWith('.dart') &&
            staleVersion.hasMatch(entity.readAsStringSync())) {
          stale.add(entity.path.substring(root.path.length + 1));
        }
      }
      expect(
        stale,
        isEmpty,
        reason: 'D-37-g：`grep -rn "1.2.2" apps\\desktop` 逐处同步；'
            'lib 下不许留旧版本号：$stale',
      );
    });
  });
}