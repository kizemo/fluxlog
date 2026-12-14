// apps/desktop/test/b87_w5_f6_f5_test.dart
//
// B87-W5 判别性守卫：英文态两处版式缺陷。
//
//  F6（待办池表头）：`Importance` / `Urgency` 在 64px 定宽列里被折成
//     `Importanc` + `e` 两行。修复是**双保险**：
//      1. `_headCell` 加 `maxLines: 1` + `softWrap: false` + 省略号 ⇒
//         任何字体下都不许折行（装不下就整行省略）；
//      2. 两列由 64 放到 80 ⇒ 常见字体下英文表头整词显示。
//     判别法：同一表头行的 `Due` 只有 3 个字符、必定单行，是**天然单行标尺**；
//     改前 `Importance` 的高度是它的两倍（折行），改后必须与之等高。
//     中文态同时钉住「重要性 / 紧急性」仍整词、仍单行（不许被新加的
//     `softWrap: false` 顺手截成省略号）。
//
//  F5（学习页右轨「Learning Plan」计划行的标题）：英文态按钮合计 365px >
//     右轨 270px ⇒ 标题列被挤到 0 宽、逐字竖排 + RenderFlex 溢出。修复在
//     `learning_plan_section.dart`：`LayoutBuilder` 按**实测按钮宽度**分派
//     版式（放得下同行、放不下竖排），并给标题 / 学习日 / 进度三行加
//     `maxLines: 1` + 省略号兜底。本文件同时钉 en / zh 两态。
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart' hide Todo;
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/pages/todo_pool_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/learning/learning_plan_section.dart';

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _materialId = 'lmat-seed-100words';

/// 四节夹具（与 b37 同口径）：给「1/4 sections learned」这类进度文案用。
const List<LearningSectionDraft> _drafts = <LearningSectionDraft>[
  LearningSectionDraft(id: 'sec-1', title: '词根导论', minutes: 15),
  LearningSectionDraft(id: 'sec-2', title: '高频动词', minutes: 15),
  LearningSectionDraft(id: 'sec-3', title: '场景会话', minutes: 15),
  LearningSectionDraft(id: 'sec-4', title: '复习巩固', minutes: 15),
];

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
      deviceId: 'b87-w5-f6-f5-test',
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        selectedDateProvider.overrideWith((Ref ref) => _today),
        // 把文案表钉死，不依赖「偏好表默认语言」这种间接事实。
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

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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

/// 收尾：卸树并放掉 drift 流订阅。
Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

/// 只挂待办池页本身（不套壳层）：表头宽度断言要的是池子页自己的布局。
Future<void> _mountPool(
  WidgetTester tester,
  _Harness harness, {
  required AppLanguage language,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: l10nScope(
        MaterialApp(
          theme: _theme(),
          home: const Scaffold(body: TodoPoolPage()),
        ),
        language: language,
      ),
    ),
  );
  await _settle(tester);
}

/// 表头里某个标签的**渲染尺寸**。高度就是「几行」的判据。
Size _headSize(WidgetTester tester, String label) {
  final Finder finder = find.text(label);
  expect(finder, findsOneWidget, reason: '表头缺列：$label');
  return tester.getSize(finder);
}

void main() {
  group('B87-W5 F6 · 待办池表头英文单词不被拦腰折断', () {
    testWidgets('::B87-W5-F6a:: en 态 Importance / Urgency 与 Due 等高（单行）', (
      WidgetTester tester,
    ) async {
      _useSurface(tester, const Size(1200, 2000));
      final _Harness harness = _Harness.create(language: AppLanguage.en);
      await tester.runAsync(() async {
        await harness.repos.todo.create(title: 'already here', quadrant: 'Q1');
      });
      await _mountPool(tester, harness, language: AppLanguage.en);

      // 单行标尺：`Due` 只有 3 个字符，64px / 80px 列宽下都不可能折行。
      final Size due = _headSize(tester, 'Due');
      expect(due.height, greaterThan(0));

      for (final String label in <String>['Importance', 'Urgency']) {
        final Size head = _headSize(tester, label);
        expect(
          head.height,
          moreOrLessEquals(due.height, epsilon: 0.5),
          reason:
              'F6：`$label` 被折成多行（高 ${head.height} vs 单行 ${due.height}）'
              '——单词被拦腰折断',
        );
      }

      // 兜底口径：改后两列宽 80，比旧 64 宽出 16px（英文表头才有整词空间）。
      final Rect importance = tester.getRect(find.text('Importance'));
      final Rect urgency = tester.getRect(find.text('Urgency'));
      expect(importance.top, moreOrLessEquals(urgency.top, epsilon: 0.5));

      await _flushTimers(tester);
    });

    testWidgets('::B87-W5-F6b:: zh 态「重要性 / 紧急性」整词单行，未被省略号截断', (
      WidgetTester tester,
    ) async {
      _useSurface(tester, const Size(1200, 2000));
      final _Harness harness = _Harness.create();
      await tester.runAsync(() async {
        await harness.repos.todo.create(title: '已经在池子里', quadrant: 'Q1');
      });
      await _mountPool(tester, harness, language: AppLanguage.zh);

      final Size due = _headSize(tester, '到期');
      for (final String label in <String>['重要性', '紧急性']) {
        final Size head = _headSize(tester, label);
        expect(
          head.height,
          moreOrLessEquals(due.height, epsilon: 0.5),
          reason: 'F6 中文态：`$label` 不许折行',
        );
        // 测试字体每字符宽 = fontSize(11.5) ⇒ 「重要性」= 34.5px，
        // 远小于列宽 80 ⇒ 整词显示，渲染宽必须够 3 个字。
        expect(
          head.width,
          greaterThanOrEqualTo(34.0),
          reason: 'F6 中文态：`$label` 被截断（宽 ${head.width} < 3 字）',
        );
      }

      await _flushTimers(tester);
    });
  });

  group('B87-W5 F5 · 学习页右轨「Learning Plan」计划行标题', () {
    // F5 实测结论（盘上测出，非推断）：**英文态可复现**，根因是按钮与
    // `Expanded` 在同一 `Row` 里抢宽度。
    //
    // 夹具：270px 定宽（`ToolRail.railWidth = 290` 扣掉面板内边距）+
    // `AppLanguage.en`，产物：
    //   F5-PROBE rail-width=270 title=0.0x168.0 start=137.0x25.0 remove=228.0x25.0
    //   RenderFlex OVERFLOWING: Row ← Padding ← _LearningPlanRow ...
    //     constraints: BoxConstraints(w=270.0, ...) size: Size(270.0, 545.0)
    //
    // 机理：`learning_plan_section.dart:158` 的 `Row` 里，两个 `TextButton`
    // （`:212-219` `Study now` 137px、`:220-227` `Remove from plan` 228px）
    // 和 `Expanded` 平级；英文按钮合计 365px > 270px ⇒ 不可伸缩的按钮吃光
    // 全部宽度，`Expanded` 分到 **0px** ⇒ 标题宽度 0、每个字符各占一行
    // （`0.0x168.0` = 8 个字符 × 21px 行高）＝「逐字竖排」。
    // 中文按钮（立刻学习 / 移出计划）只有 ~144px，不会触发 ⇒ 中文态不复现。
    //
    // 因此本文件钉两条：**中文态不退化**（同行版式照旧）+ **英文态修好**
    // （竖排版式、标题整行宽、无溢出）。
    testWidgets('::B87-W5-F5zh:: zh 态 270px 定宽下计划行标题不被挤压成竖排', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create();
      final String planId = (await tester.runAsync(() async {
        await seedLearningModule(harness.db);
        await harness.repos.learning.replaceSections(_materialId, _drafts);
        return harness.repos.learning.createPlan(
          materialId: _materialId,
          weekdayMask: WeekdayMask.workdays,
          dailyMinutes: 30,
          startDay: _today,
        );
      }))!;

      // 学习页右轨的生产宽度：`ToolRail.railWidth = 290`，面板内边距再吃一圈，
      // 这里取 270 作为计划行的可用宽度（比 290 更严 ⇒ 只会更早暴露挤压）。
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: l10nScope(
            MaterialApp(
              theme: _theme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 270,
                      child: const LearningPlanSection(showHeader: false),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      final Finder title = find.byKey(
        ValueKey<String>('learning-plan-item-$planId'),
      );
      expect(title, findsOneWidget);
      final Size titleSize = tester.getSize(title);
      // ignore: avoid_print
      print('F5-ZH-PROBE rail-width=270 title='
          '${titleSize.width}x${titleSize.height}');

      // 挤压成逐字竖排时宽度会塌到 0（英文态实测 0.0x168.0）⇒ 宽度是主判据。
      expect(
        titleSize.width,
        greaterThan(60),
        reason: 'F5：标题列被按钮挤到不足 60px（宽度 ${titleSize.width}）',
      );
      // 行高 21px（14 × 1.5）：中文态标题最多折两行，超出即挤压失控。
      expect(
        titleSize.height,
        lessThan(63),
        reason: 'F5：标题折成 3 行以上（高 ${titleSize.height}）',
      );

      // 计划行还在（没被挤压异常带崩），两个动作按钮仍可点。
      expect(find.byKey(ValueKey<String>('learning-plan-start-$planId')),
          findsOneWidget);
      expect(find.byKey(ValueKey<String>('learning-plan-end-$planId')),
          findsOneWidget);

      await _flushTimers(tester);
    });

    // 英文态守卫：修复点 `learning_plan_section.dart` 的 `LayoutBuilder` 分派
    // （按钮实测宽 365pt > 270pt ⇒ 切竖排版式：信息列一行 + 按钮 `Wrap` 换行）。
    testWidgets('::B87-W5-F5en:: en 态 270px 定宽下标题不竖排、不溢出', (
      WidgetTester tester,
    ) async {
      final _Harness harness = _Harness.create(language: AppLanguage.en);
      final String planId = (await tester.runAsync(() async {
        await seedLearningModule(harness.db);
        await harness.repos.learning.replaceSections(_materialId, _drafts);
        return harness.repos.learning.createPlan(
          materialId: _materialId,
          weekdayMask: WeekdayMask.workdays,
          dailyMinutes: 30,
          startDay: _today,
        );
      }))!;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: l10nScope(
            MaterialApp(
              theme: _theme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 270,
                      child: const LearningPlanSection(showHeader: false),
                    ),
                  ),
                ),
              ),
            ),
            language: AppLanguage.en,
          ),
        ),
      );
      await _settle(tester);

      final Finder title = find.byKey(
        ValueKey<String>('learning-plan-item-$planId'),
      );
      final Finder start = find.byKey(
        ValueKey<String>('learning-plan-start-$planId'),
      );
      final Finder remove = find.byKey(
        ValueKey<String>('learning-plan-end-$planId'),
      );
      expect(title, findsOneWidget);
      expect(start, findsOneWidget);
      expect(remove, findsOneWidget);

      final Size titleSize = tester.getSize(title);
      final Size startSize = tester.getSize(start);
      final Size removeSize = tester.getSize(remove);
      // ignore: avoid_print
      print('F5-EN-PROBE rail-width=270 title='
          '${titleSize.width}x${titleSize.height} '
          'start=${startSize.width}x${startSize.height} '
          'remove=${removeSize.width}x${removeSize.height}');
      expect(
        tester.takeException(),
        isNull,
        reason: 'F5：计划行仍有 RenderFlex 溢出（按钮挤占标题列）',
      );

      // 改前实测 0.0x168.0（8 个字符各占一行）⇒ 宽度塌到 0 就是逐字竖排。
      expect(
        titleSize.width,
        greaterThan(60),
        reason: 'F5 英文态：标题列被按钮挤到不足 60px（宽 ${titleSize.width}）',
      );
      // 行高 21px（14 × 1.5）：单行 = 21，两行 = 42，超过 63 即逐字竖排。
      expect(
        titleSize.height,
        lessThan(63),
        reason: 'F5 英文态：标题竖排/折行过多（高 ${titleSize.height}）',
      );

      // 两个按钮仍在且可触发（`onPressed` 非空 + 真实点一次「移出计划」）。
      expect(tester.widget<TextButton>(start).onPressed, isNotNull);
      expect(tester.widget<TextButton>(remove).onPressed, isNotNull);

      // 文案重复（用户报「1/10 sections · 1/10 sections」）：先取证再判定。
      // 注意本夹具里 `seedLearningModule` 自带一条种子计划
      // （`learning_seed.dart:401-410`，`lplan-seed-fluxlog`），所以模块里本来就
      // 有**两行不同计划**、各有自己的进度文案 —— 这不是「同一行重复」。
      // 这里按本计划行自己的进度文案判定：同一段文案在模块内只出现一次。
      final List<String> texts = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('learning-plan-section'),
              ),
              matching: find.byType(Text),
            ),
          )
          .map((Text t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .toList();
      final Finder progressText = find.byKey(
        ValueKey<String>('learning-plan-progress-$planId'),
      );
      expect(progressText, findsOneWidget);
      final String progressLabel = tester.widget<Text>(progressText).data!;
      final int learnedHits =
          texts.where((String t) => t.contains(progressLabel)).length;
      // ignore: avoid_print
      print('F5-EN-SECTION-TEXTS ${texts.join(' | ')}');
      expect(
        learnedHits,
        1,
        reason: 'F5：本计划的进度文案「$progressLabel」在模块里出现了 $learnedHits 次：$texts',
      );

      await tester.tap(remove);
      await _settle(tester);
      expect(tester.takeException(), isNull, reason: 'F5：「移出计划」点击后异常');

      await _flushTimers(tester);
    });
  });
}
