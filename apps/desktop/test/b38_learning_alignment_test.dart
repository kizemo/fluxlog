// apps/desktop/test/b38_learning_alignment_test.dart
//
// B38 W1 判别性守卫（`docs/b38-plan.md` D-38-a…d / D-38-i）。
//
// 每条用例都对着**某一处旧实现**写的，撤掉本轮修复就必然红：
//   * T1a  八种块同屏 ⇒ 旧实现左边缘是 0 / 32 / 14 三个值，不是唯一的 26；
//   * T1b  折行行首     ⇒ 旧实现列表项正文整列在 32，行首跟着偏；
//   * T2a  marker 槽位  ⇒ 旧实现 marker 列前还压着一层 6px 块缩进；
//   * T3a  序号形态     ⇒ 旧正则不认全角 `．`、也不认「序号后零空白」；
//   * T3b  误判守卫     ⇒ 放宽正则后不许把 `2 breaking up` / `3.5 万` 吃成列表；
//   * T4a  标题尺度     ⇒ 旧表 20/1.4、16.5/1.45、14.5/1.5；
//   * T4b  段前段后     ⇒ 旧表 24/16/14 上距、6/5/4 下距；
//   * T5   引用         ⇒ 旧左内边距 12（+2 竖条 = 14）；
//   * T6   版本         ⇒ 旧口径 1.2.2+3。
//
// 真实讲义抽验（`100小词走天下·学习文档.md`）不注册在默认跑里：它依赖本机
// 下载目录的绝对路径，只有 `B38_MANUSCRIPT_PROBE=true` 环境变量存在时才注册
// ⇒ 默认全量计数稳定在 1301 + 9。
import 'dart:io';

import 'package:fluxlog/src/app_version.dart';
import 'package:fluxlog/src/theme/app_fonts.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/app_tokens.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/learning/learning_study_body_markdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// `_pump()` 用 `l10nScope(...)` 取 `L10nScope`（图片 alt 走 l10n），
// 该辅助函数定义在 harness 里；缺这行 import 会编译断链。
import 'l10n_harness.dart';

/// 唯一正文左基线（D-38-b）。
const double _textLeft = 26;

/// marker 列宽（D-38-b：20 右对齐，挂在基线左侧）。
const double _markerColumn = 20;

/// marker 列与正文之间的空隙（20 + 6 = 26）。
const double _markerGap = 6;

/// 八种块同屏夹具：标题三级 + 段落 + 无序 + 有序 + 引用 + 图片。
const String _allKindsDoc = '''
# 一级标题

正文段落一句话。

## 二级标题

### 三级标题

- 项一
- 项二

1. 第一
2） 第二

> 引用一句

![图注](a.png)
''';

/// 折行夹具：一段长正文 + 一条长列表项（宽度 300 时各自 ≥3 行）。
const String _wrapDoc = '''
这是一段很长的正文，用来验证折行以后每一行都从同一条左基线起排，不会出现第二行往左跑回零位、也不会往右多缩一截的情况。

- 这是一条很长的列表项正文，用来验证折行以后第二行的文字左边界与第一行完全一致，不会跑到 marker 列下面去。
''';

/// marker 槽位夹具。
const String _markerDoc = '''
- 短项

1. 有序甲
2） 有序乙
''';

/// 序号形态夹具：半角 `.` / 半角 `)` / 全角 `）` / 全角 `．`，
/// 覆盖零空白与两空格两种分隔宽度。
const String _orderedFormsDoc = '''
1. 半角点

2) 半角括号

3） 全角括号

4． 全角点

5）紧贴全角括号

6.紧贴半角点

7.  两空格分隔
''';

/// 误判守卫夹具：数字开头但不是序号的三种行。
const String _noSequenceDoc = '''
2 breaking up is hard

3.5 万次播放

100 小词走天下
''';

/// 段前 / 段后等式表夹具（块序号见 T4b 注释）。
const String _gapDoc = '''
# 甲

段一

## 乙

### 丙

段二

段三

## 丁

段四

### 戊

段五

# 己

## 庚
''';

/// 真实讲义抽验开关（见文件头）。
final bool _manuscriptProbe =
    Platform.environment['B38_MANUSCRIPT_PROBE'] == 'true';

/// 本机真实讲义路径（只有本机能命中，故不进默认跑）。
const String _manuscriptPath =
    r'D:\Program Files\fluxlog\userdata\downloads\语言\100小词走天下·学习文档.md';

ThemeData _theme() => AppTheme.light(DensityProfile.comfortable);

ThemeTokens _tokens() => _theme().extension<ThemeTokens>()!;

/// 按「纯文本」找 `Text`（`Text.rich` 的 `data` 为 null，必须读 span 纯文本）。
Finder _text(String value) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Text &&
      (widget.data ?? widget.textSpan?.toPlainText()) == value,
  description: 'Text("$value")',
);

/// 按「包含」找 `Text`（长行折行 / 前缀复用用例）。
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

/// 相邻块的视觉间距 = 两块矩形间隙 + 下一块 `Padding.top`。
double _gap(WidgetTester tester, int previous, int next) {
  final EdgeInsets pad =
      tester.widget<Padding>(_block(next)).padding as EdgeInsets;
  return tester.getTopLeft(_block(next)).dy -
      tester.getBottomLeft(_block(previous)).dy +
      pad.top;
}

/// 某段文字在屏幕上的绝对左边缘。
double _left(WidgetTester tester, String fragment) =>
    tester.getTopLeft(_textContaining(fragment).first).dx;

/// 只渲染 markdown 正文（产品真主题 ⇒ `context.tokens` 可用）。
Future<void> _pump(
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

/// 从当前目录向上找含 `pubspec.yaml` 的包根（T6 读盘）。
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

  group('B38 W1 T1 · 唯一正文左基线 26（D-38-a）', () {
    testWidgets('::B38-T1a:: 八种块同屏，正文左边缘全部落在 26 这一条线上', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _allKindsDoc);

      // 每种块挑一段「正文文字」量左边缘（列表项取正文而不是 marker）。
      const List<(String, String)> samples = <(String, String)>[
        ('H1 标题', '一级标题'),
        ('段落', '正文段落一句话'),
        ('H2 标题', '二级标题'),
        ('H3 标题', '三级标题'),
        ('无序列表文字', '项一'),
        ('有序列表文字', '第一'),
        ('引用文字', '引用一句'),
        ('图片替代文本', '图注'),
      ];

      final Map<String, double> lefts = <String, double>{};
      for (final (String label, String fragment) in samples) {
        lefts[label] = _left(tester, fragment);
      }
      expect(lefts.length, 8, reason: '八种块必须各命中一次');

      for (final MapEntry<String, double> entry in lefts.entries) {
        expect(
          entry.value,
          closeTo(_textLeft, 0.01),
          reason: '${entry.key} 的左边缘必须是 26（实测 ${entry.value}）',
        );
      }

      // 真正的判据是「八条线塌成一条」：最大 - 最小必须为 0。
      final List<double> sorted = lefts.values.toList()..sort();
      expect(
        sorted.last - sorted.first,
        closeTo(0, 0.01),
        reason: '八种块左边缘的极差必须为 0；旧实现是 0 / 32 / 14 三个值',
      );
    });

    testWidgets('::B38-T1b:: 折行后每一行的行首仍在 26（段落与列表项各验一次）', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _wrapDoc, width: 300);

      for (final (String label, String fragment, double lineHeight)
          in <(String, String, double)>[
            ('段落', '这是一段很长的正文', 13.5 * 1.85),
            ('列表项', '这是一条很长的列表项正文', 13.5 * 1.8),
          ]) {
        final Finder body = _textContaining(fragment);
        final RenderParagraph para = tester.renderObject<RenderParagraph>(body);
        final int lineCount = (para.size.height / lineHeight).round();
        expect(
          lineCount,
          greaterThanOrEqualTo(3),
          reason: '$label 夹具必须真的折成 ≥3 行（实测 $lineCount 行）',
        );
        // 末行行首：取段落左下角处最近的字符位置，再量它的包围盒。
        // 行首 box 相对段落 = 0 ⇒ 绝对位置就是段落左边缘 26（悬挂缩进未被破坏）。
        final List<TextBox> firstBoxes = para.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 1),
        );
        expect(firstBoxes, isNotEmpty, reason: '$label 首行行首字符必须有包围盒');
        final TextPosition lastLineStart = para.getPositionForOffset(
          Offset(0, para.size.height - 1),
        );
        final List<TextBox> boxes = para.getBoxesForSelection(
          TextSelection(
            baseOffset: lastLineStart.offset,
            extentOffset: lastLineStart.offset + 1,
          ),
        );
        expect(boxes, isNotEmpty, reason: '$label 末行行首字符必须有包围盒');
        // TextBox 是字形墨迹包围盒，含亚像素 bearing（实测 0.125），故留 1px 容差；
        // 真正的判据是「末行行首 ≡ 首行行首」——若悬挂缩进被破坏，
        // 末行会掉进 marker 列，差值约 20px（marker 槽位宽）。
        expect(
          boxes.first.left - firstBoxes.first.left,
          closeTo(0, 1.0),
          reason: '$label 末行行首必须与首行行首同一条线（不是跑到 marker 列下面）',
        );
        expect(
          boxes.first.left,
          closeTo(0, 1.0),
          reason: '$label 末行行首相对段落左边缘的偏移（字形 bearing 容差 1px）',
        );
        expect(
          tester.getTopLeft(body).dx,
          closeTo(_textLeft, 0.01),
          reason: '$label 段落左边缘',
        );
        expect(
          para.size.width,
          closeTo(300 - _textLeft, 0.01),
          reason: '$label 可用宽度 = 300 - 26（没有被 marker 列二次挤压）',
        );
      }
    });
  });

  group('B38 W1 T2 · marker 挂在基线左侧固定槽位（D-38-a）', () {
    testWidgets('::B38-T2a:: marker 右对齐到 20，再空 6 到 26；序号原样保留', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _markerDoc);

      for (final (String marker, String body) in <(String, String)>[
        ('·', '短项'),
        ('1.', '有序甲'),
        ('2）', '有序乙'),
      ]) {
        final Finder m = _text(marker).first;
        expect(
          tester.getSize(m).width,
          closeTo(_markerColumn, 0.01),
          reason: 'marker「$marker」的槽位宽度必须是 20',
        );
        expect(
          tester.getTopRight(m).dx,
          closeTo(_markerColumn, 0.01),
          reason: 'marker「$marker」必须右对齐到槽位右边界 20',
        );
        expect(
          tester.getTopLeft(m).dx,
          greaterThanOrEqualTo(0),
          reason: 'marker「$marker」不许溢出到负坐标',
        );
        // 槽位整体在基线**左侧**：20 + 6 = 26。
        expect(
          _textLeft - tester.getTopRight(m).dx,
          closeTo(_markerGap, 0.01),
          reason: 'marker「$marker」右边缘到 26 的空隙必须是 6',
        );
        expect(
          tester.getTopLeft(_textContaining(body)).dx,
          closeTo(_textLeft, 0.01),
          reason: '「$body」的正文左边缘',
        );

        // 结构断言（契约字面口径）：槽位就是 SizedBox(width: 20)，
        // 里面那个 Text 必须 textAlign: right，而不是靠布局碰巧对齐。
        final Finder slot = find
            .ancestor(of: m, matching: find.byType(SizedBox))
            .first;
        expect(
          tester.widget<SizedBox>(slot).width,
          _markerColumn,
          reason: 'marker「$marker」的槽位必须是 SizedBox(width: 20)',
        );
        expect(
          tester.widget<Text>(m).textAlign,
          TextAlign.right,
          reason: 'marker「$marker」必须 textAlign: TextAlign.right',
        );
      }

      // 序号不许被重编号、也不许留在正文里。
      expect(_textContaining('2） 有序乙'), findsNothing);
      expect(_textContaining('1. 有序甲'), findsNothing);
    });
  });

  group('B38 W1 T3 · 有序序号识别放宽（D-38-d）', () {
    testWidgets('::B38-T3a:: 四种序号形态 + 零空白/两空格都识别为有序列表', (
      WidgetTester tester,
    ) async {
      final List<LearningMarkdownBlock> blocks = parseLearningMarkdown(
        _orderedFormsDoc,
      );
      expect(blocks.length, 7, reason: '七行各自成块');

      const List<String> markers = <String>[
        '1.',
        '2)',
        '3）',
        '4．',
        '5）',
        '6.',
        '7.',
      ];
      const List<String> bodies = <String>[
        '半角点',
        '半角括号',
        '全角括号',
        '全角点',
        '紧贴全角括号',
        '紧贴半角点',
        '两空格分隔',
      ];

      for (int i = 0; i < blocks.length; i++) {
        expect(
          blocks[i].kind,
          LearningMarkdownBlockKind.orderedList,
          reason: '第 $i 块必须是有序列表（实际 ${blocks[i].kind}）',
        );
        expect(
          blocks[i].lines.single,
          '${markers[i]} ${bodies[i]}',
          reason: '第 $i 块：序号原样保留，正文与序号用单空格拼接',
        );
      }

      // 渲染层同样要把它们摆进 marker 槽位（不是整块掉成段落）。
      await _pump(tester, _orderedFormsDoc);
      for (int i = 0; i < markers.length; i++) {
        expect(
          tester.getTopRight(_text(markers[i]).first).dx,
          closeTo(_markerColumn, 0.01),
          reason: 'marker「${markers[i]}」右边缘',
        );
        expect(
          tester.getTopLeft(_text(bodies[i]).first).dx,
          closeTo(_textLeft, 0.01),
          reason: '「${bodies[i]}」正文左边缘',
        );
      }
    });

    testWidgets('::B38-T3b:: 数字开头的普通句子不被误判为有序列表', (
      WidgetTester tester,
    ) async {
      final List<LearningMarkdownBlock> blocks = parseLearningMarkdown(
        _noSequenceDoc,
      );
      expect(blocks.length, 3);
      for (int i = 0; i < blocks.length; i++) {
        expect(
          blocks[i].kind,
          LearningMarkdownBlockKind.paragraph,
          reason: '第 $i 行必须仍是段落（实际 ${blocks[i].kind}）',
        );
      }
      expect(blocks[0].lines.single, '2 breaking up is hard');
      expect(blocks[1].lines.single, '3.5 万次播放');
      expect(blocks[2].lines.single, '100 小词走天下');

      await _pump(tester, _noSequenceDoc);
      // 没有 marker 被拆出来。
      expect(_text('3.'), findsNothing, reason: '`3.5` 不许拆出 marker「3.」');
      expect(_text('100'), findsNothing);
      // 三行都按段落落在 26，而不是被当成列表项二次缩进。
      for (final String fragment in <String>[
        '2 breaking up is hard',
        '3.5 万次播放',
        '100 小词走天下',
      ]) {
        expect(_left(tester, fragment), closeTo(_textLeft, 0.01));
      }
    });
  });

  group('B38 W1 T4 · 标题尺度表与段前段后（D-38-c）', () {
    testWidgets('::B38-T4a:: H1 22/1.35、H2 18/1.4、H3 15.5/1.5，字重 w700/w700/w600', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _allKindsDoc);

      final List<(int, double, double, FontWeight)> expects =
          <(int, double, double, FontWeight)>[
            (0, 22, 1.35, FontWeight.w700), // H1
            (2, 18, 1.4, FontWeight.w700), // H2
            (3, 15.5, 1.5, FontWeight.w600), // H3
          ];
      for (final (int index, double size, double height, FontWeight weight)
          in expects) {
        final Text widget = _blockText(tester, index);
        final TextStyle style = widget.style!;
        expect(style.fontSize, size, reason: '块 $index 标题字号');
        expect(style.height, height, reason: '块 $index 标题行高');
        expect(style.fontWeight, weight, reason: '块 $index 标题字重');
        expect(style.color, t.ink, reason: '块 $index 标题色必须是 ink');
        expect(style.fontFamily, AppFonts.body, reason: '字体族沿用 body');
        // 单行标题的行盒高度 = 字号 × 行高（像素级证据，挡「只改 style 不改渲染」）。
        expect(
          tester.getSize(find.byWidget(widget)).height,
          closeTo(size * height, 0.5),
          reason: '块 $index 标题行盒高度必须 = $size × $height',
        );
      }
    });

    testWidgets('::B38-T4b:: 段前/段后等式表 8 条逐条成立，首块不留白', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _gapDoc);

      // 块序号：# 甲(0) 段一(1) ## 乙(2) ### 丙(3) 段二(4) 段三(5)
      //         ## 丁(6) 段四(7) ### 戊(8) 段五(9) # 己(10) ## 庚(11)
      expect(tester.getTopLeft(_block(0)).dy, 0, reason: '首块上方不留白');

      final List<(int, int, double, String)> equations =
          <(int, int, double, String)>[
            (0, 1, 20, 'H1 下距 8'),
            (1, 2, 32, 'H2 上距 20'),
            (2, 3, 34, 'H2 下距 6 + H3 上距 16'),
            (3, 4, 16, 'H3 下距 4'),
            (4, 5, 12, '两侧都不是标题'),
            (6, 7, 18, 'H2 下距 6'),
            (7, 8, 28, 'H3 上距 16'),
            (10, 11, 40, 'H1 下距 8 + H2 上距 20'),
          ];
      for (final (int a, int b, double gap, String why) in equations) {
        expect(
          _gap(tester, a, b),
          closeTo(gap, 0.01),
          reason: '$a → $b 的块间距必须 = 12 + $why',
        );
      }
    });
  });

  group('B38 W1 T5 · 引用块也落在基线 26（D-38-b）', () {
    testWidgets('::B38-T5:: 2px 竖条挂在左侧槽位，左内边距 24 ⇒ 文字 26', (
      WidgetTester tester,
    ) async {
      await _pump(tester, _allKindsDoc);

      final Container box = tester.widget<Container>(
        find.descendant(of: _block(6), matching: find.byType(Container)),
      );
      final BoxDecoration decoration = box.decoration! as BoxDecoration;
      final Border border = decoration.border! as Border;
      expect(border.left.width, 2, reason: '左竖条仍是 2px');
      expect(border.left.color, t.hair);
      expect(decoration.color, t.sunken);
      expect(
        box.padding,
        const EdgeInsets.fromLTRB(24, 6, 10, 6),
        reason: '竖条 2 + 左内边距 24 = 26（旧值 12 ⇒ 文字落在 14）',
      );

      expect(
        tester.getTopLeft(_block(6)).dx,
        closeTo(0, 0.01),
        reason: '引用块自身从 0 起，装饰件挂在基线左侧',
      );
      expect(
        _left(tester, '引用一句'),
        closeTo(_textLeft, 0.01),
        reason: '引用文字必须落在 26',
      );

      final TextStyle style = tester
          .widget<Text>(_textContaining('引用一句'))
          .style!;
      expect(style.fontSize, 13.5);
      expect(style.height, 1.8);
      expect(style.color, t.meta);
    });
  });

  group('B38 W1 T6 · 版本抬到 1.2.30+28', () {
    test('::B38-T6:: 常量三项 + pubspec version 行逐字一致', () {
      // B43 抬版 1.2.7+8 → 1.2.8+9（docs\b43-plan.md §216 / §334 由 A 组统一改），
      // Task 46 / D-46-g 再抬 1.2.8+9（构建号不动）；B49 出包前抬版 1.2.13+10；B50 出包前抬版 1.2.14+11；B52 出包前抬版 1.2.15+12；B66 出包前抬版 1.2.16+13；B74 出包前抬版 1.2.19+16；B75 抬构建号 1.2.19+17（关于页并入设置标签，营销号不变）；B88 抬版 1.2.22+20（营销号 1.2.21→1.2.22，构建号 19→20）；B94 出包前抬版 1.2.23+21（营销号 1.2.22→1.2.23，构建号 20→21）；B95 出包前抬版 1.2.24+22（营销号 1.2.23→1.2.24，构建号 21→22）；B109 出包前抬版 1.2.25+23（营销号 1.2.24→1.2.25，构建号 22→23）；B115 出包前抬版 1.2.26+24（营销号 1.2.25→1.2.26，构建号 23→24）；B134 出包前抬版 1.2.27+25（营销号 1.2.26→1.2.27，构建号 24→25）；B136-R 出包前抬版 1.2.28+26（营销号 1.2.27→1.2.28，构建号 25→26）；P0 出包前抬版 1.2.29+27（营销号 1.2.28→1.2.29，构建号 26→27）；P0.1 出包前抬版 1.2.30+28（营销号 1.2.29→1.2.30，构建号 27→28）
      // 断言跟着盘上真实值同步，仍是「常量三项 + pubspec 行」逐字一致，判别力不变。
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
    });
  });

  // 真实讲义抽验：只在 B38_MANUSCRIPT_PROBE=true 时注册（见文件头）。
  if (_manuscriptProbe) {
    test('::B38-PROBE:: 真实讲义有序条目全识别，无序号残留成段落', () {
      final File file = File(_manuscriptPath);
      if (!file.existsSync()) {
        // 其它机器没有这份讲义 ⇒ 本探针不构成判据（默认也不注册）。
        return;
      }
      final String source = file.readAsStringSync();
      final List<String> lines = source.split('\n');
      // 期望值从文档自身算出来，不写死总数（讲义改版会让总数漂移）；
      // 真正的判据是「文档里每一行合法序号都进了有序列表」。
      final RegExp eligible = RegExp(r'^\s*\d+[.)）．](?!\d)\s*\S');
      final RegExp legacy = RegExp(r'^\s*\d+\.\s+\S');
      final int eligibleCount = lines.where(eligible.hasMatch).length;
      final int legacyCount = lines.where(legacy.hasMatch).length;

      final List<LearningMarkdownBlock> blocks = parseLearningMarkdown(source);
      int ordered = 0;
      final List<String> leftover = <String>[];
      for (final LearningMarkdownBlock block in blocks) {
        if (block.kind == LearningMarkdownBlockKind.orderedList) {
          ordered += block.lines.length;
        } else if (block.kind == LearningMarkdownBlockKind.paragraph) {
          for (final String line in block.lines) {
            if (eligible.hasMatch(line)) {
              leftover.add(line);
            }
          }
        }
      }

      expect(
        leftover,
        isEmpty,
        reason: '仍有 ${leftover.length} 行合法序号掉成段落：${leftover.take(5)}',
      );
      expect(
        ordered,
        eligibleCount,
        reason: '有序条目数必须等于文档合法序号行数（本机实测 607）',
      );
      // 补全规模是 D-38-d 的效果量：旧正则 369 → 新正则 607。
      expect(
        eligibleCount - legacyCount,
        greaterThanOrEqualTo(200),
        reason:
            '放宽后的补全规模（本机实测 607 - 369 = 238）'
            '；同目录讲义另有 1 行裸序号 `2）` 不含正文，按 `(\\S.*)` 设计排除',
      );
    });
  }
}