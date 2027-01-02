// =============================================================================
// B138 S5 守卫：字号阶梯真源冻结 + 字号裸字面量巡检（禁止回潮）
// =============================================================================
// 判据（docs/b138-font-scale-plan.md §3.2 / §3.3 / §3.4 / §5 S5）：
//   T1  AppFonts 主阶梯 11 常量名与值逐字冻结（10/11/12/13/14/15/16/18/19/20/24）；
//   T2  AppFonts 在册例外档 6 常量名与值逐字冻结（只减不增）：
//       10.5/11.5/12.5/14.5/15.5/22；
//   T3  app_fonts.dart 源文恰有 17 个字号 `static const double`，名单与
//       T1+T2 完全一致；不存在值为 0 的字号令牌（0 不入表，E 类豁免）；
//   T4  直接 `fontSize:` 裸字面量巡检（复刻 reports/b138/scan-fontsize-literals.ps1
//       的直接字面行口径）：只剩白名单 5 行，按「路径 + 行号 + 字面值」精确
//       白名单化（锚定 HEAD 7c3be3b）；白名单内命中数 = 5、白名单外命中数 = 0；
//   T5  残余 5 行分列：B 类 4 处（9.5 x1、13.5 x3，S4 待用户签收）+
//       E 类 1 处（0 x1，隐藏文本豁免）；A 类（主阶梯 / 在册例外档）为 0；
//   T6  主阶梯 11 档与在册例外 6 档的值不再以 `fontSize:` 裸字面量出现；
//   T7  间接字号字面量清零（口径同 scan-fontsize-literals.ps1 的 helper 规则）：
//       helper 默认参数与 helper 调用实参 0 命中；
//   T8  间接字号字面量清零：命名常量 / `??` fallback / widget 默认参数 /
//       helper 返回值（return）0 命中。
//
// 巡检实现口径与已知排除：
//   * 纯 Dart 读文件（dart:io），工作目录为 `apps/desktop`（flutter test 约定），
//     递归扫 `lib/src/**/*.dart`；不依赖 PowerShell / 网络 / 外部脚本；
//   * 直接巡检逐行复刻 `reports/b138/scan-fontsize-literals.ps1`：
//     跳过 `//` `*` `/*` 开头行、截断行尾 `//`、按 `fontSize\s*:\s*` 定位、
//     RHS 截到同一行顶层 `,` 或 `)`、仅 RHS 为纯数字字面量时计为直接字面行；
//   * 间接巡检在「屏蔽注释与字符串」后的源文上做括号平衡解析（按行号定位，
//     行号保持不变）；mask 只做线性屏蔽，不解析 `${...}` 插值里的嵌套代码；
//     当前树实测 6 类间接来源命中均为 0，与 S3 收口扫描
//     （INDIRECT_LITERAL_ROWS=0）一致；
//   * 允许残余一律白名单化在下方常量中，逐条写明文件、行号、值与理由；
//     新增/减少残余都必须先更新白名单与 TOKENS.md §2.4。
// =============================================================================

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/app_fonts.dart';

/// 主阶梯 11 档（计划 §3.2）——顺序与 `app_fonts.dart` 声明一致。
const List<String> _mainLadderDecls = <String>[
  'fs10=10',
  'fs11=11',
  'fs12=12',
  'fs13=13',
  'fs14=14',
  'fs15=15',
  'fs16=16',
  'fs18=18',
  'fs19=19',
  'fs20=20',
  'fs24=24',
];

/// 在册例外档 6 档（计划 §3.3，只减不增）——顺序与 `app_fonts.dart` 声明一致。
const List<String> _exceptionDecls = <String>[
  'fs10_5=10.5',
  'fs11_5=11.5',
  'fs12_5=12.5',
  'fs14_5=14.5',
  'fs15_5=15.5',
  'fs22=22',
];

/// 在册 17 档字面值集合（主阶梯 11 + 在册例外 6）。
const Set<String> _registeredValues = <String>{
  '10',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '18',
  '19',
  '20',
  '24',
  '10.5',
  '11.5',
  '12.5',
  '14.5',
  '15.5',
  '22',
};

/// 直接 `fontSize:` 裸字面量巡检允许残余（HEAD 7c3be3b 实测 5 行 / 5 文件）。
/// 键 = `路径:行号|字面值`，任何行号漂移或值变化都会让测试变红。
class _LiteralResidual {
  const _LiteralResidual(
    this.file,
    this.line,
    this.value,
    this.kind,
    this.count,
    this.reason,
  );

  final String file;
  final int line;
  final String value;
  final String kind;
  final int count;
  final String reason;

  String get key => '$file:$line|$value';
}

const List<_LiteralResidual> _literalWhitelist = <_LiteralResidual>[
  // 行 517：style: (style ?? const TextStyle()).copyWith(fontSize: 0),
  _LiteralResidual(
    'lib/src/widgets/calendar_month_view.dart',
    517,
    '0',
    'E',
    1,
    'E 类豁免：_compatText 用 fontSize: 0 隐藏文本（0 不入表，TOKENS.md §2.4）',
  ),
  // 行 429：static TextStyle tickStyle(...) => TextStyle(... fontSize: 9.5, ...)
  _LiteralResidual(
    'lib/src/widgets/loop_progress_ring.dart',
    429,
    '9.5',
    'B',
    1,
    'B 类待用户签收（S4）：tickStyle 环刻度字 9.5',
  ),
  // 行 108：zhStyle = (...).copyWith(fontSize: 13.5, ...)
  _LiteralResidual(
    'lib/src/widgets/quote_banner.dart',
    108,
    '13.5',
    'B',
    1,
    'B 类待用户签收（S4）：中文正文基样式 13.5',
  ),
  // 行 410：base = TextStyle(... fontSize: 13.5, ...)
  _LiteralResidual(
    'lib/src/widgets/learning/learning_study_body_markdown.dart',
    410,
    '13.5',
    'B',
    1,
    'B 类待用户签收（S4）：Markdown 正文基样式 13.5',
  ),
  // 行 233：style: TextStyle(fontSize: 13.5, color: t.ink),
  _LiteralResidual(
    'lib/src/widgets/timeline/slot_context_menu.dart',
    233,
    '13.5',
    'B',
    1,
    'B 类待用户签收（S4）：菜单项标签 13.5',
  ),
];

/// 直接 `fontSize:` 裸字面量命中行。
class _DirectHit {
  const _DirectHit(this.file, this.line, this.value);

  final String file;
  final int line;
  final String value;

  String get key => '$file:$line|$value';
}

/// 间接字号字面量命中（helper 默认/调用、命名常量、fallback、widget 默认、helper 返回）。
class _IndirectHit {
  const _IndirectHit(this.file, this.kind, this.value, this.line);

  final String file;
  final String kind;
  final String value;
  final int line;

  String get key => '$file:$line|$kind|$value';
}

/// 递归列出 `lib/src/**/*.dart`（相对 `apps/desktop`，统一 `/`，排序确定）。
List<File> _sourceFiles() {
  final List<File> files = <File>[];
  for (final FileSystemEntity entity in Directory(
    'lib/src',
  ).listSync(recursive: true, followLinks: false)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      files.add(entity);
    }
  }
  files.sort((File a, File b) {
    return _relPath(a).compareTo(_relPath(b));
  });
  return files;
}

String _relPath(File file) => file.path.replaceAll('\\', '/');

int _lineAt(String src, int offset) {
  int line = 1;
  final int end = offset < src.length ? offset : src.length;
  for (int i = 0; i < end; i++) {
    if (src.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

/// 把注释与字符串内容替换为空格（保留换行），长度与偏移不变。
/// 只做线性屏蔽，不解析 `${...}` 插值里的嵌套代码（当前树无影响，见文件头说明）。
String _maskCommentsAndStrings(String src) {
  final List<int> out = src.codeUnits.toList();
  final int n = out.length;
  void blank(int index) {
    final int c = out[index];
    if (c != 0x0A && c != 0x0D) out[index] = 0x20;
  }

  int i = 0;
  while (i < n) {
    final int c = out[i];
    // 行注释 //
    if (c == 0x2F && i + 1 < n && out[i + 1] == 0x2F) {
      while (i < n && out[i] != 0x0A) {
        blank(i);
        i++;
      }
      continue;
    }
    // 块注释 /* ... */（支持 Dart 嵌套块注释）
    if (c == 0x2F && i + 1 < n && out[i + 1] == 0x2A) {
      int depth = 1;
      blank(i);
      blank(i + 1);
      i += 2;
      while (i < n && depth > 0) {
        if (out[i] == 0x2F && i + 1 < n && out[i + 1] == 0x2A) {
          depth++;
          blank(i);
          blank(i + 1);
          i += 2;
          continue;
        }
        if (out[i] == 0x2A && i + 1 < n && out[i + 1] == 0x2F) {
          depth--;
          blank(i);
          blank(i + 1);
          i += 2;
          continue;
        }
        blank(i);
        i++;
      }
      continue;
    }
    // 原始字符串前缀 r' / r"
    bool raw = false;
    if (i + 1 < n &&
        out[i] == 0x72 &&
        (out[i + 1] == 0x27 || out[i + 1] == 0x22)) {
      raw = true;
      blank(i);
      i++;
    }
    // 字符串 '...' / "..." / '''...''' / """..."""
    if (i < n && (out[i] == 0x27 || out[i] == 0x22)) {
      final int quote = out[i];
      final bool triple =
          i + 2 < n && out[i + 1] == quote && out[i + 2] == quote;
      final int delimLen = triple ? 3 : 1;
      for (int k = 0; k < delimLen; k++) {
        blank(i);
        i++;
      }
      while (i < n) {
        if (!raw && out[i] == 0x5C) {
          blank(i);
          i++;
          if (i < n) {
            blank(i);
            i++;
          }
          continue;
        }
        if (triple) {
          if (out[i] == quote &&
              i + 2 < n &&
              out[i + 1] == quote &&
              out[i + 2] == quote) {
            for (int k = 0; k < 3; k++) {
              blank(i);
              i++;
            }
            break;
          }
          blank(i);
          i++;
        } else {
          if (out[i] == quote) {
            blank(i);
            i++;
            break;
          }
          if (out[i] == 0x0A) {
            // 非三引号字符串不跨行；遇到换行视为截断，避免吞掉后续代码。
            break;
          }
          blank(i);
          i++;
        }
      }
      continue;
    }
    i++;
  }
  return String.fromCharCodes(out);
}

/// 从 `openIndex`（该位置应为 `openCode`）开始找配对的 `closeCode`；找不到返回 -1。
/// 调用方传入的 `src` 已屏蔽注释与字符串，故只按括号嵌套计数。
int _matching(String src, int openIndex, int openCode, int closeCode) {
  int depth = 0;
  for (int i = openIndex; i < src.length; i++) {
    final int c = src.codeUnitAt(i);
    if (c == openCode) {
      depth++;
    } else if (c == closeCode) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

// ---------------------------------------------------------------------------
// 直接巡检：逐行复刻 reports/b138/scan-fontsize-literals.ps1 的口径
// ---------------------------------------------------------------------------

final RegExp _fontSizeKeyRe = RegExp(r'fontSize\s*:\s*');
final RegExp _numericLiteralRe = RegExp(r'^[0-9]+(?:\.[0-9]+)?$');

/// 等价于扫描脚本 `Get-CodePart`：跳过注释行、截断行尾 `//`。
String _codePart(String line) {
  final String t = line.trim();
  if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) {
    return '';
  }
  final int ci = line.indexOf('//');
  if (ci >= 0) return line.substring(0, ci);
  return line;
}

/// 等价于扫描脚本 `Get-FontSizeRhs`：截到同一行顶层 `,` 或 `)`。
String _fontSizeRhs(String code, int start) {
  int depth = 0;
  int i = start;
  while (i < code.length) {
    final String ch = code[i];
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      if (depth == 0) break;
      depth--;
    } else if (ch == ',' && depth == 0) {
      break;
    }
    i++;
  }
  return code.substring(start, i).trim();
}

List<_DirectHit> _scanDirectLiteralLines(String relPath, String src) {
  final List<_DirectHit> hits = <_DirectHit>[];
  final List<String> lines = src.split('\n');
  for (int i = 0; i < lines.length; i++) {
    String line = lines[i];
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }
    final String code = _codePart(line);
    if (code.isEmpty) continue;
    for (final RegExpMatch m in _fontSizeKeyRe.allMatches(code)) {
      final String rhs = _fontSizeRhs(code, m.end);
      if (rhs.isEmpty) continue;
      if (_numericLiteralRe.hasMatch(rhs)) {
        hits.add(_DirectHit(relPath, i + 1, rhs));
      }
    }
  }
  return hits;
}

// ---------------------------------------------------------------------------
// 间接巡检：纯 Dart 复刻扫描脚本的 6 类间接来源（在屏蔽注释/字符串后的源文上运行）
// ---------------------------------------------------------------------------

/// helper 默认参数与调用实参（`indirect-helper-default` / `indirect-helper-call`）。
List<_IndirectHit> _findHelperLiteralHits(String relPath, String masked) {
  final List<_IndirectHit> hits = <_IndirectHit>[];
  final RegExp fnRe = RegExp(r'(?:TextStyle|Widget)\s+(_[A-Za-z0-9]+)\s*\(');
  final Set<String> seen = <String>{};
  for (final RegExpMatch fm in fnRe.allMatches(masked)) {
    final String fn = fm.group(1)!;
    final int openParen = masked.indexOf('(', fm.start);
    if (openParen < 0) continue;
    final int closeParen = _matching(masked, openParen, 0x28, 0x29);
    if (closeParen < 0) continue;
    final String params = masked.substring(openParen + 1, closeParen);
    final int braceRel = masked.indexOf('{', closeParen + 1);
    if (braceRel < 0) continue;
    final int semiRel = masked.indexOf(';', closeParen + 1);
    if (semiRel >= 0 && semiRel < braceRel) continue;
    final int closeBrace = _matching(masked, braceRel, 0x7B, 0x7D);
    if (closeBrace < 0) continue;
    final String body = masked.substring(braceRel, closeBrace + 1);
    final RegExp paramRe = RegExp(
      r'double\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:=\s*([0-9]+(?:\.[0-9]+)?))?',
    );
    for (final RegExpMatch pm in paramRe.allMatches(params)) {
      final String pname = pm.group(1)!;
      final String pdef = pm.group(2) ?? '';
      final RegExp feedFontRe = RegExp(
        'fontSize\\s*:\\s*${RegExp.escape(pname)}\\b',
      );
      final RegExp feedSizeRe = RegExp(
        'size\\s*:\\s*${RegExp.escape(pname)}\\b',
      );
      if (!feedFontRe.hasMatch(body) && !feedSizeRe.hasMatch(body)) continue;
      final String key = '$fn|$pname';
      if (seen.contains(key)) continue;
      seen.add(key);
      if (pdef.isNotEmpty) {
        hits.add(
          _IndirectHit(
            relPath,
            'indirect-helper-default',
            pdef,
            _lineAt(masked, openParen + 1 + pm.start),
          ),
        );
      }
      final RegExp callRe = RegExp(r'\b' + RegExp.escape(fn) + r'\s*\(');
      for (final RegExpMatch cm in callRe.allMatches(masked)) {
        if (cm.start >= fm.start && cm.start <= closeBrace) continue;
        final int callOpen = masked.indexOf('(', cm.start);
        if (callOpen < 0) continue;
        final int callClose = _matching(masked, callOpen, 0x28, 0x29);
        if (callClose < 0) continue;
        final String argsTxt = masked.substring(callOpen + 1, callClose);
        final RegExp argRe = RegExp(
          r'\b' + RegExp.escape(pname) + r'\s*:\s*([0-9]+(?:\.[0-9]+)?)',
        );
        final RegExpMatch? am = argRe.firstMatch(argsTxt);
        if (am != null) {
          hits.add(
            _IndirectHit(
              relPath,
              'indirect-helper-call',
              am.group(1)!,
              _lineAt(masked, cm.start),
            ),
          );
        }
      }
    }
  }
  return hits;
}

/// 命名常量 / `??` fallback / widget 默认参数（`indirect-const` /
/// `indirect-fallback` / `indirect-widget-default`）。
List<_IndirectHit> _findLineIndirectLiteralHits(String relPath, String masked) {
  final List<_IndirectHit> hits = <_IndirectHit>[];
  final List<String> lines = masked.split('\n');
  final RegExp constRe = RegExp(
    r'^\s*(?:static\s+)?const\s+double\s+([A-Za-z_][A-Za-z0-9_]*[Ff]ontSize[A-Za-z0-9_]*|fontSize)\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*;',
  );
  final RegExp fallbackGuardRe = RegExp(r'fontSize|labelSize');
  final RegExp fallbackRe = RegExp(r'\?\?\s*([0-9]+(?:\.[0-9]+)?)');
  final RegExp widgetDefaultRe = RegExp(
    r'this\.([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([0-9]+(?:\.[0-9]+)?)',
  );
  for (int i = 0; i < lines.length; i++) {
    String line = lines[i];
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }
    final RegExpMatch? constMatch = constRe.firstMatch(line);
    if (constMatch != null) {
      hits.add(
        _IndirectHit(relPath, 'indirect-const', constMatch.group(2)!, i + 1),
      );
    }
    if (fallbackGuardRe.hasMatch(line)) {
      final RegExpMatch? fallbackMatch = fallbackRe.firstMatch(line);
      if (fallbackMatch != null) {
        hits.add(
          _IndirectHit(
            relPath,
            'indirect-fallback',
            fallbackMatch.group(1)!,
            i + 1,
          ),
        );
      }
    }
    final RegExpMatch? widgetMatch = widgetDefaultRe.firstMatch(line);
    if (widgetMatch != null) {
      final String ident = widgetMatch.group(1)!;
      final RegExp feedRe = RegExp(
        'fontSize\\s*:\\s*${RegExp.escape(ident)}\\b',
      );
      if (feedRe.hasMatch(masked)) {
        hits.add(
          _IndirectHit(
            relPath,
            'indirect-widget-default',
            widgetMatch.group(2)!,
            i + 1,
          ),
        );
      }
    }
  }
  return hits;
}

/// helper 返回值字面量（`indirect-helper-return`，如 `_headingFontSize`）。
List<_IndirectHit> _findHelperReturnLiteralHits(String relPath, String masked) {
  final List<_IndirectHit> hits = <_IndirectHit>[];
  final RegExp retFnRe = RegExp(
    r'double\s+([A-Za-z_][A-Za-z0-9_]*[Ff]ontSize[A-Za-z0-9_]*)\s*\(',
  );
  for (final RegExpMatch rf in retFnRe.allMatches(masked)) {
    final int ob = masked.indexOf('(', rf.start);
    if (ob < 0) continue;
    final int cb = _matching(masked, ob, 0x28, 0x29);
    if (cb < 0) continue;
    final int bb = masked.indexOf('{', cb + 1);
    if (bb < 0) continue;
    final int eb = _matching(masked, bb, 0x7B, 0x7D);
    if (eb < 0) continue;
    final String bodyTxt = masked.substring(bb, eb + 1);
    final RegExp returnRe = RegExp(r'return\s+([0-9]+(?:\.[0-9]+)?)\s*;');
    for (final RegExpMatch rm in returnRe.allMatches(bodyTxt)) {
      hits.add(
        _IndirectHit(
          relPath,
          'indirect-helper-return',
          rm.group(1)!,
          _lineAt(masked, bb + rm.start),
        ),
      );
    }
  }
  return hits;
}

/// 复刻扫描脚本 `Get-ClassForValue`：0 = E；主阶梯/在册例外 = A；其余 = B。
String _classForLiteralValue(String value) {
  if (value == '0') return 'E';
  if (_registeredValues.contains(value)) return 'A';
  return 'B';
}

Map<String, int> _countByValue(List<_DirectHit> hits) {
  final Map<String, int> counts = <String, int>{};
  for (final _DirectHit hit in hits) {
    counts[hit.value] = (counts[hit.value] ?? 0) + 1;
  }
  return counts;
}

void main() {
  test('B138 S5 · 主阶梯 11 常量名与值逐字冻结（10/11/12/13/14/15/16/18/19/20/24）', () {
    expect(AppFonts.fs10, 10.0);
    expect(AppFonts.fs11, 11.0);
    expect(AppFonts.fs12, 12.0);
    expect(AppFonts.fs13, 13.0);
    expect(AppFonts.fs14, 14.0);
    expect(AppFonts.fs15, 15.0);
    expect(AppFonts.fs16, 16.0);
    expect(AppFonts.fs18, 18.0);
    expect(AppFonts.fs19, 19.0);
    expect(AppFonts.fs20, 20.0);
    expect(AppFonts.fs24, 24.0);
    expect(AppFonts.fs10, isA<double>());
  });

  test('B138 S5 · 在册例外档 6 常量名与值逐字冻结（只减不增）', () {
    expect(AppFonts.fs10_5, 10.5);
    expect(AppFonts.fs11_5, 11.5);
    expect(AppFonts.fs12_5, 12.5);
    expect(AppFonts.fs14_5, 14.5);
    expect(AppFonts.fs15_5, 15.5);
    expect(AppFonts.fs22, 22.0);
    expect(AppFonts.fs22, isA<double>());
  });

  test('B138 S5 · 真源源文恰有 17 个 static const double 且名单值为 17 档、无 0 令牌', () {
    final String src = File(
      'lib/src/theme/app_fonts.dart',
    ).readAsStringSync();
    final RegExp declRe = RegExp(
      r'static\s+const\s+double\s+(\w+)\s*=\s*([0-9]+(?:\.[0-9]+)?)\s*;',
    );
    final List<String> actual = declRe
        .allMatches(src)
        .map((RegExpMatch m) => '${m.group(1)}=${m.group(2)}')
        .toList();
    final List<String> expected = <String>[
      ..._mainLadderDecls,
      ..._exceptionDecls,
    ];
    expect(
      actual.length,
      17,
      reason: 'AppFonts 必须恰有 17 个字号 static const double（主阶梯 11 + 在册例外 6）',
    );
    expect(actual, expected, reason: 'AppFonts 字号常量名单/顺序/值被静默改动');
    expect(
      actual.where((String d) => d.endsWith('=0')).toList(),
      isEmpty,
      reason: '0 不入表（fontSize: 0 属 E 类隐藏文本豁免，不得作为字号令牌）',
    );
    expect(
      actual.where((String d) => d.startsWith('fs0=')).toList(),
      isEmpty,
      reason: '不存在名为 fs0 的字号令牌',
    );
  });

  test('B138 S5 · 直接 fontSize: 裸字面量巡检只剩白名单 5 行（白名单内=5 / 白名单外=0）', () {
    final List<_DirectHit> hits = <_DirectHit>[];
    for (final File file in _sourceFiles()) {
      hits.addAll(_scanDirectLiteralLines(_relPath(file), file.readAsStringSync()));
    }
    final Map<String, int> actual = <String, int>{};
    for (final _DirectHit hit in hits) {
      actual[hit.key] = (actual[hit.key] ?? 0) + 1;
    }
    final Map<String, int> expected = <String, int>{};
    final List<String> reasons = <String>[];
    for (final _LiteralResidual entry in _literalWhitelist) {
      final String key = entry.key;
      expected[key] = (expected[key] ?? 0) + entry.count;
      reasons.add('$key x${entry.count} (${entry.reason})');
    }
    final Set<String> whitelistKeys = expected.keys.toSet();
    final List<_DirectHit> inside = hits
        .where((_DirectHit h) => whitelistKeys.contains(h.key))
        .toList();
    final List<_DirectHit> outside = hits
        .where((_DirectHit h) => !whitelistKeys.contains(h.key))
        .toList();
    expect(
      inside.length,
      5,
      reason: '白名单内命中数应为 5：实际 ${inside.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      outside,
      isEmpty,
      reason: '白名单外出现未登记的 fontSize: 裸字面量（新增裸字面须走用户签收并更新白名单）：'
          '${outside.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      hits.length,
      5,
      reason: '直接 fontSize: 裸字面量回潮：实际 ${hits.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      actual,
      expected,
      reason: '直接字号白名单不符（路径+行号+字面值精确匹配，锚定 HEAD 7c3be3b）：'
          '白名单=[${reasons.join('; ')}]',
    );
  });

  test('B138 S5 · 残余 5 行分列：B 类 4 处（9.5x1 / 13.5x3）+ E 类 1 处（0x1）', () {
    final List<_DirectHit> hits = <_DirectHit>[];
    for (final File file in _sourceFiles()) {
      hits.addAll(_scanDirectLiteralLines(_relPath(file), file.readAsStringSync()));
    }
    final List<_DirectHit> aHits = hits
        .where((_DirectHit h) => _classForLiteralValue(h.value) == 'A')
        .toList();
    final List<_DirectHit> bHits = hits
        .where((_DirectHit h) => _classForLiteralValue(h.value) == 'B')
        .toList();
    final List<_DirectHit> eHits = hits
        .where((_DirectHit h) => _classForLiteralValue(h.value) == 'E')
        .toList();
    expect(
      aHits,
      isEmpty,
      reason: 'A 类（主阶梯/在册例外档）裸字面必须为 0：'
          '${aHits.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      bHits.length,
      4,
      reason: 'B 类待签收裸字面应为 4 处：实际 ${bHits.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      eHits.length,
      1,
      reason: 'E 类 fontSize: 0 豁免应为 1 处：实际 ${eHits.map((_DirectHit h) => h.key).toList()}',
    );
    expect(
      _countByValue(bHits),
      <String, int>{'9.5': 1, '13.5': 3},
      reason: 'B 类值分布应为 9.5 x1 + 13.5 x3',
    );
    expect(
      _countByValue(eHits),
      <String, int>{'0': 1},
      reason: 'E 类值分布应为 0 x1（隐藏文本豁免）',
    );
    final List<String> expectedBKeys = <String>[
      'lib/src/widgets/learning/learning_study_body_markdown.dart:410|13.5',
      'lib/src/widgets/loop_progress_ring.dart:429|9.5',
      'lib/src/widgets/quote_banner.dart:108|13.5',
      'lib/src/widgets/timeline/slot_context_menu.dart:233|13.5',
    ]..sort();
    final List<String> actualBKeys = bHits
        .map((_DirectHit h) => h.key)
        .toList()
      ..sort();
    expect(actualBKeys, expectedBKeys, reason: 'B 类 4 处路径/行号/值清单不符');
    expect(
      eHits.map((_DirectHit h) => h.key).toList(),
      <String>['lib/src/widgets/calendar_month_view.dart:517|0'],
      reason: 'E 类 fontSize: 0 豁免位置不符',
    );
  });

  test('B138 S5 · 主阶梯 11 档与在册例外 6 档不得再以 fontSize: 裸字面量出现', () {
    final List<_DirectHit> hits = <_DirectHit>[];
    for (final File file in _sourceFiles()) {
      hits.addAll(_scanDirectLiteralLines(_relPath(file), file.readAsStringSync()));
    }
    final List<_DirectHit> ladderHits = hits
        .where((_DirectHit h) => _registeredValues.contains(h.value))
        .toList();
    expect(
      ladderHits,
      isEmpty,
      reason: '主阶梯/在册例外档字面量回潮（应写 AppFonts.fsNN）：'
          '${ladderHits.map((_DirectHit h) => h.key).toList()}',
    );
  });

  test('B138 S5 · 间接字号字面量清零：helper 默认参数与调用实参（0 命中）', () {
    final List<_IndirectHit> hits = <_IndirectHit>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      hits.addAll(_findHelperLiteralHits(_relPath(file), masked));
    }
    final List<_IndirectHit> defaults = hits
        .where((_IndirectHit h) => h.kind == 'indirect-helper-default')
        .toList();
    final List<_IndirectHit> calls = hits
        .where((_IndirectHit h) => h.kind == 'indirect-helper-call')
        .toList();
    expect(
      defaults,
      isEmpty,
      reason: 'helper 默认参数字号字面量回潮：'
          '${defaults.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      calls,
      isEmpty,
      reason: 'helper 调用实参字号字面量回潮：'
          '${calls.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      hits,
      isEmpty,
      reason: 'helper 间接字号字面量命中应为 0：'
          '${hits.map((_IndirectHit h) => h.key).toList()}',
    );
  });

  test('B138 S5 · 间接字号字面量清零：命名常量 / fallback / widget 默认 / helper 返回（0 命中）', () {
    final List<_IndirectHit> hits = <_IndirectHit>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      final String rel = _relPath(file);
      hits.addAll(_findLineIndirectLiteralHits(rel, masked));
      hits.addAll(_findHelperReturnLiteralHits(rel, masked));
    }
    final List<_IndirectHit> consts = hits
        .where((_IndirectHit h) => h.kind == 'indirect-const')
        .toList();
    final List<_IndirectHit> fallbacks = hits
        .where((_IndirectHit h) => h.kind == 'indirect-fallback')
        .toList();
    final List<_IndirectHit> widgetDefaults = hits
        .where((_IndirectHit h) => h.kind == 'indirect-widget-default')
        .toList();
    final List<_IndirectHit> returns = hits
        .where((_IndirectHit h) => h.kind == 'indirect-helper-return')
        .toList();
    expect(
      consts,
      isEmpty,
      reason: '命名常量字号字面量回潮：'
          '${consts.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      fallbacks,
      isEmpty,
      reason: 'fallback 字号字面量回潮：'
          '${fallbacks.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      widgetDefaults,
      isEmpty,
      reason: 'widget 默认参数字号字面量回潮：'
          '${widgetDefaults.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      returns,
      isEmpty,
      reason: 'helper 返回字号字面量回潮：'
          '${returns.map((_IndirectHit h) => h.key).toList()}',
    );
    expect(
      hits,
      isEmpty,
      reason: '间接字号字面量命中应为 0：'
          '${hits.map((_IndirectHit h) => h.key).toList()}',
    );
  });
}
