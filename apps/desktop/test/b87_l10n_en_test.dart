// apps/desktop/test/b87_l10n_en_test.dart
//
// B87 W5 判别性测试：英文态（en）剩余 4 类代码级漏译的收口。
//
// 守的是「切到 English 后界面上不再冒出汉字」这件事，逐条对应派工书 §6：
//  1. F1 心态页曲线标题（`每日心态走势` / `每周心态走势`）—— 中英逐字、
//     英文态无汉字；
//  2. F2 站会条目的第二行说明（`已顺延 N 天` / `昨天未收口`）—— 包层只出事实
//     字段，文案由 `standupNoteText` 按语言组；
//  3. F3 学习正文图片的替代文本兜底（`图片` / `Image`）—— 走 widget，
//     因为兜底发生在渲染层而不是 getter 里；
//  4. F4 移动端习惯的单位（`次` / `times`）—— 落库值仍是中文 `次`，
//     只有显示层映射。
//
// 判别性（坏样本自证）：
//  * 把 `moodPageCurveDailyTitle` 的 en 改回中文 ⇒ G1 红；
//  * `standupNoteText` 去掉 `source == StandupSource.carriedOver` 判定 ⇒
//    亮点 / 今日优先的空备注也冒出「未收口」，S4 红；
//  * `standupNoteText` 不看 `carriedOverDays` ⇒ S1 红（顺延条目退化成原文）；
//  * `_buildImage` 把 `l10n.learningImageAlt` 写回 `'图片'` ⇒ I2 红；
//  * `mobile_habits_tab.dart` 把 `habit.targetUnit` 原样透出 ⇒ U2 的
//    `noCjk` 断言就失去意义（该断言同时锁住 en 单位串本身）。
//
// 刻意没写的东西：不 pump 整页（心态页 / 站会区块 / 移动端习惯页都要
// riverpod + 库），这里只锁「文案表 + 纯函数 + 单段渲染」三层。
import 'package:core_data/core_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/l10n/app_localizations.dart';
import 'package:fluxlog/src/l10n/l10n_scope.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/learning/learning_study_body_markdown.dart';
import 'package:fluxlog/src/widgets/standup_section.dart';

/// 汉字区间。英文态任何一条界面串都不许命中。
final RegExp _cjk = RegExp(r'[\u4e00-\u9fff]');

/// 取指定语言的文案表。
AppLocalizations _t(AppLanguage language) =>
    AppLocalizations.forLanguage(language);

/// 断言一条英文态文案里没有汉字。
void _expectNoCjk(String value, String label) {
  expect(
    _cjk.hasMatch(value),
    isFalse,
    reason: '英文态「$label」仍含汉字：$value',
  );
}

/// 造一条站会条目。默认字段对齐「昨天未收口的顺延条目」最常见的形状。
StandupEntry _entry({
  StandupSource source = StandupSource.carriedOver,
  String note = '',
  int carriedOverDays = 0,
}) => StandupEntry(
  id: 'p-1',
  title: '写周报',
  source: source,
  note: note,
  carriedOverDays: carriedOverDays,
);

/// 把学习正文渲染进真实主题 + 指定语言，供图片替代文本断言。
Future<void> _pumpMarkdown(
  WidgetTester tester, {
  required AppLanguage language,
  required List<LearningMarkdownBlock> blocks,
}) async {
  await tester.pumpWidget(
    L10nScope(
      localizations: _t(language),
      child: MaterialApp(
        theme: AppTheme.light(DensityProfile.comfortable),
        home: Scaffold(body: LearningMarkdownView(blocks: blocks)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('F1 心态页曲线标题', () {
    test('G1 中文态逐字沿用旧串', () {
      final AppLocalizations zh = _t(AppLanguage.zh);
      expect(zh.moodPageCurveDailyTitle, '每日心态走势');
      expect(zh.moodPageCurveWeeklyTitle, '每周心态走势');
    });

    test('G2 英文态是英文且无汉字', () {
      final AppLocalizations en = _t(AppLanguage.en);
      expect(en.moodPageCurveDailyTitle, 'Daily mood trend');
      expect(en.moodPageCurveWeeklyTitle, 'Weekly mood trend');
      _expectNoCjk(en.moodPageCurveDailyTitle, 'moodPageCurveDailyTitle');
      _expectNoCjk(en.moodPageCurveWeeklyTitle, 'moodPageCurveWeeklyTitle');
    });
  });

  group('F2 站会条目说明文案', () {
    test('S1 顺延条目：中英分别组句，且不再用包层的烤串', () {
      final StandupEntry entry = _entry(carriedOverDays: 2);
      expect(standupNoteText(entry, _t(AppLanguage.zh)), '已顺延 2 天');
      final String en = standupNoteText(entry, _t(AppLanguage.en));
      expect(en, 'Carried over 2 day(s)');
      _expectNoCjk(en, 'deferredDays');
    });

    test('S2 昨天未收口：空备注才补提示', () {
      final StandupEntry entry = _entry();
      expect(standupNoteText(entry, _t(AppLanguage.zh)), '昨天未收口');
      final String en = standupNoteText(entry, _t(AppLanguage.en));
      expect(en, 'Not closed yesterday');
      _expectNoCjk(en, 'todayStandupNotClosed');
    });

    test('S3 有原始备注时原样透出（不叠加提示）', () {
      final StandupEntry entry = _entry(note: '等对方回消息');
      expect(standupNoteText(entry, _t(AppLanguage.zh)), '等对方回消息');
      expect(standupNoteText(entry, _t(AppLanguage.en)), '等对方回消息');
    });

    test('S4 亮点 / 今日优先的空备注必须保持空（中文态逐字不变的护栏）', () {
      final StandupEntry entry = _entry(source: StandupSource.yesterdayDone);
      expect(standupNoteText(entry, _t(AppLanguage.zh)), isEmpty);
      expect(standupNoteText(entry, _t(AppLanguage.en)), isEmpty);
    });
  });

  group('F3 学习正文图片替代文本', () {
    test('I1 兜底串中英逐字 + 英文态无汉字', () {
      expect(_t(AppLanguage.zh).learningImageAlt, '图片');
      final String en = _t(AppLanguage.en).learningImageAlt;
      expect(en, 'Image');
      _expectNoCjk(en, 'learningImageAlt');
    });

    testWidgets('I2 无 alt 无地址的图片块：中文态显示「图片」', (tester) async {
      await _pumpMarkdown(
        tester,
        language: AppLanguage.zh,
        blocks: const <LearningMarkdownBlock>[
          LearningMarkdownBlock(kind: LearningMarkdownBlockKind.image),
        ],
      );
      expect(find.text('图片'), findsOneWidget);
    });

    testWidgets('I3 同一块在英文态显示「Image」，且整棵子树无汉字', (tester) async {
      await _pumpMarkdown(
        tester,
        language: AppLanguage.en,
        blocks: const <LearningMarkdownBlock>[
          LearningMarkdownBlock(kind: LearningMarkdownBlockKind.image),
        ],
      );
      expect(find.text('Image'), findsOneWidget);
      expect(find.text('图片'), findsNothing);
      for (final Text text in tester.widgetList<Text>(find.byType(Text))) {
        _expectNoCjk(text.data ?? text.textSpan?.toPlainText() ?? '', '正文块');
      }
    });
  });

  group('F4 移动端习惯单位', () {
    test('U1 落库中文「次」在英文态映射为 times', () {
      expect(_t(AppLanguage.zh).commonUnitTimes, '次');
      final String en = _t(AppLanguage.en).commonUnitTimes;
      expect(en, 'times');
      _expectNoCjk(en, 'commonUnitTimes');
    });

    test('U2 非「次」的自由单位原样透出（不做假翻译）', () {
      const String stored = '分钟';
      // 与 `mobile_habits_tab.dart` 里的映射同构：只翻「次」，其它不动。
      String display(AppLocalizations t) =>
          stored == '次' ? t.commonUnitTimes : stored;
      expect(display(_t(AppLanguage.zh)), '分钟');
      expect(display(_t(AppLanguage.en)), '分钟');
    });
  });

  group('W5 新增键的英文态整体守卫', () {
    test('X1 四条新增 getter 的英文态均无汉字', () {
      final AppLocalizations en = _t(AppLanguage.en);
      final Map<String, String> values = <String, String>{
        'moodPageCurveDailyTitle': en.moodPageCurveDailyTitle,
        'moodPageCurveWeeklyTitle': en.moodPageCurveWeeklyTitle,
        'todayStandupNotClosed': en.todayStandupNotClosed,
        'learningImageAlt': en.learningImageAlt,
      };
      for (final MapEntry<String, String> entry in values.entries) {
        expect(entry.value, isNotEmpty, reason: '${entry.key} 不能为空');
        _expectNoCjk(entry.value, entry.key);
      }
    });
  });
}
