// =============================================================================
// B137 S6 守卫：间距 token 真源冻结 + 间距裸字面量巡检（禁止回潮）
// =============================================================================
// 判据（docs/b137-spacing-plan.md §3.1 / §3.2 / §5 S6）：
//   T1  SpacingTokens 主阶梯 6 常量名与值逐字冻结（4/8/12/16/24/32）；
//   T2  SpacingTokens 在册例外档 16 常量名与值逐字冻结（只减不增）；
//   T3  spacing_tokens.dart 源文恰有 22 个 `static const double` 声明，
//       名单与 T1+T2 完全一致；`0` / `22` 不得作为静态例外档；
//   T4  A 类行级巡检（复刻 reports/b137/scan-spacing-literals.ps1 口径）：
//       `EdgeInsets.all/symmetric/only/fromLTRB` 与
//       `spacing/runSpacing/mainAxisSpacing/crossAxisSpacing/gap/margin/padding:`
//       只允许白名单内 7 行 / 6 文件残余；
//   T5  A 类跨行/括号平衡裸字面实参巡检：EdgeInsets 4 个构造器调用中
//       只剩白名单 18 处裸数字实参 = 行级已知 4 处（值 0 x3 属 S2 豁免、
//       22 x1 属 S4 密度轴待签收）+ 跨行扫描新发现 14 处多行调用残余
//       （值 0/1/2/3/6/7/10/11，均为在册例外档值而非主阶梯，待后续批次收编/签收）；
//   T6  `spacing:` 等间距关键字（含跨行）后不得再跟裸数字字面量（当前 0 命中）；
//   T7  S5a 回归闸门：无 child、无 width 的 `SizedBox(height: 裸字面 ≤48)` 必须为 0；
//   T8  全解析器口径 `SizedBox(height: 裸字面)` 只允许白名单 26 处
//       （S5a 带 child 控件尺寸 22 处 + S5b 带 child 高度 >48 3 处 +
//        S5b 无 child height=120 1 处，均已登记在 design-demos/TOKENS.md §3.4）；
//   T9  B 类行级巡检基线（扫描器口径）：`SizedBox.width` 124 行（S5b 尺寸轴留案）、
//       `SizedBox.height` 仅 1 行且值 >48（mobile_todo_tab.dart:43 h120）。
//
// 巡检实现口径与已知排除：
//   * 纯 Dart 读文件（dart:io），工作目录为 `apps/desktop`（flutter test 约定），
//     递归扫 `lib/src/**/*.dart`；不依赖 PowerShell / 网络；
//   * T4 / T9 逐行复刻 `reports/b137/scan-spacing-literals.ps1` 的过滤规则
//     （跳过 `//` `*` `/*` 开头行、截断行尾 `//`、同一行首次匹配、`px` 后缀排除）；
//   * T5 / T6 / T8 在「屏蔽注释与字符串」后的源文上做括号平衡/跨行解析，因此能抓到
//     跨行书写的裸字面实参；T5 在 HEAD 上实测出 18 处 = 行级可识别的 4 处
//     （0 x3、22 x1；另 3 行表达式实参不计）+ 跨行新发现 14 处
//     （13 处例外档裸字面 + 1 处 0），已逐条白名单化，见 _bareWhitelist；
//     但**表达式实参**（如 `AppTokens.gapCard / 2`、`widget.dense ? 6 : 10`、
//     `viewInsets.bottom + 16`）不是裸数字字面量，
//     按扫描器口径与 S2/S3b 留案排除，不在此处误报（T4 仍按扫描器行口径锁定其同行为白名单）；
//   * 字符串按线性方式屏蔽（不解析 `${...}` 插值里的代码），当前树验证结果与扫描器/全解析器一致；
//   * 允许残余一律白名单化在下方常量中，逐条写明文件、值/位置与理由。
// =============================================================================

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/spacing_tokens.dart';

/// 主阶梯 6 档（§3.1）——顺序与 `spacing_tokens.dart` 声明一致。
const List<String> _mainLadderDecls = <String>[
  'xs=4',
  'sm=8',
  'md=12',
  'lg=16',
  'xl=24',
  'xxl=32',
];

/// 在册例外档 16 档（§3.2，只减不增）——顺序与 `spacing_tokens.dart` 声明一致。
const List<String> _exceptionDecls = <String>[
  'hairline=1',
  'micro=2',
  'microTight=3',
  'microFine=5',
  'fine=6',
  'fineTight=7',
  'fineWide=9',
  'snug=10',
  'snugTight=11',
  'snugFine=13',
  'snugWide=14',
  'loose=18',
  'looseWide=20',
  'wide=26',
  'wider=30',
  'widest=36',
];

/// 主阶梯值集合（用于显式断言「主阶梯裸字面量零回潮」）。
const Set<String> _mainLadderValues = <String>{'4', '8', '12', '16', '24', '32'};

/// 行级巡检命中行（`file|kind|value`）。
class _ScanRow {
  const _ScanRow(this.file, this.kind, this.value);

  final String file;
  final String kind;
  final String value;

  String get key => '$file|$kind|$value';
}

/// A 类行级巡检（扫描器口径）允许残余：7 行 / 6 文件（HEAD 26b0b71 实测）。
/// 每条对应 `reports/b137/scan-spacing-literals.ps1` 的一行命中。
class _AResidual {
  const _AResidual(
    this.file,
    this.kind,
    this.value,
    this.count,
    this.reason,
  );

  final String file;
  final String kind;
  final String value;
  final int count;
  final String reason;

  String get key => '$file|$kind|$value';
}

const List<_AResidual> _aResidualWhitelist = <_AResidual>[
  // 行 893：padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, 0, SpacingTokens.lg, SpacingTokens.md),
  _AResidual(
    'lib/src/mobile/mobile_sync_tab.dart',
    'EdgeInsets.fromLTRB',
    '0',
    1,
    'S2 豁免：仅上边为 0（整调用非零），无等值零值写法，登记于 TOKENS.md §3.4',
  ),
  // 行 89：contentPadding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, 0),
  _AResidual(
    'lib/src/widgets/priority_chips.dart',
    'EdgeInsets.fromLTRB',
    '0',
    1,
    'S2 豁免：仅下边为 0（整调用非零），无等值零值写法，登记于 TOKENS.md §3.4',
  ),
  // 行 86：margin: const EdgeInsets.symmetric(vertical: AppTokens.gapCard / 2),
  _AResidual(
    'lib/src/widgets/section_card.dart',
    'EdgeInsets.symmetric',
    '2',
    1,
    'S2 非间距误报：AppTokens.gapCard / 2 的 2 是算术除数，不得改 token',
  ),
  // 行 495 / 523（两行同文）：padding: EdgeInsets.only(top: i == 0 ? 0 : _itemGap),
  _AResidual(
    'lib/src/widgets/learning/learning_study_body_markdown.dart',
    'EdgeInsets.only',
    '0/0',
    2,
    'S2 豁免：三元条件 i == 0 ? 0 : _itemGap（索引条件 0 + 分支 0），两处同文',
  ),
  // 行 175：padding: EdgeInsets.only(top: kBrandMarkTopGap, bottom: 0),
  _AResidual(
    'lib/src/widgets/shell/app_top_bar.dart',
    'EdgeInsets.only',
    '0',
    1,
    'S2 豁免：仅 bottom 为 0（整调用非零），登记于 TOKENS.md §3.4',
  ),
  // 行 148：padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, 22),
  _AResidual(
    'lib/src/widgets/shell/ledger_shell.dart',
    'EdgeInsets.fromLTRB',
    '22',
    1,
    'S4 密度轴 DensityProfile.gapSec 舒适档值，待用户签收后改读密度轴',
  ),
];

/// A 类跨行裸字面实参命中（`file|kind|arg|value`）。
class _BareHit {
  const _BareHit(this.file, this.kind, this.arg, this.value, this.line);

  final String file;
  final String kind;
  final String arg;
  final String value;
  final int line;

  String get key => '$file|$kind|$arg|$value';
}

/// T5 裸字面实参白名单：18 处（HEAD 26b0b71 全解析器实测 = 行级已知 4 + 跨行新发现 14）。
class _BareWhitelist {
  const _BareWhitelist(
    this.file,
    this.kind,
    this.arg,
    this.value,
    this.count,
    this.reason,
  );

  final String file;
  final String kind;
  final String arg;
  final String value;
  final int count;
  final String reason;

  String get key => '$file|$kind|$arg|$value';
}

const List<_BareWhitelist> _bareWhitelist = <_BareWhitelist>[
  // mobile_sync_tab.dart:893 fromLTRB(SpacingTokens.lg, 0, SpacingTokens.lg, SpacingTokens.md)
  _BareWhitelist(
    'lib/src/mobile/mobile_sync_tab.dart',
    'EdgeInsets.fromLTRB',
    '#2',
    '0',
    1,
    'S2 豁免：仅上边为 0，保持裸 0（不可用 EdgeInsets.zero）',
  ),
  // priority_chips.dart:89 fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, 0)
  _BareWhitelist(
    'lib/src/widgets/priority_chips.dart',
    'EdgeInsets.fromLTRB',
    '#4',
    '0',
    1,
    'S2 豁免：仅下边为 0，保持裸 0',
  ),
  // app_top_bar.dart:175 only(top: kBrandMarkTopGap, bottom: 0)
  _BareWhitelist(
    'lib/src/widgets/shell/app_top_bar.dart',
    'EdgeInsets.only',
    'bottom',
    '0',
    1,
    'S2 豁免：仅 bottom 为 0，保持裸 0',
  ),
  // ledger_shell.dart:148 fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, 22)
  _BareWhitelist(
    'lib/src/widgets/shell/ledger_shell.dart',
    'EdgeInsets.fromLTRB',
    '#4',
    '22',
    1,
    'S4 密度轴 DensityProfile.gapSec，待用户签收',
  ),
  // 以下 14 处为跨行扫描新发现：S2/S3 行级扫描器只匹配同行调用，漏掉多行写法内的裸字面实参。
  // 值均落在在册例外档/豁免（0）而非主阶梯；本批写集仅限 test/**，故先逐条白名单化，待后续批次收编。
  // today_page.dart:679-682 symmetric(horizontal: 10, vertical: 10)
  _BareWhitelist(
    'lib/src/pages/today_page.dart',
    'EdgeInsets.symmetric',
    'horizontal',
    '10',
    1,
    '跨行漏检残余：例外档 10 应走 SpacingTokens.snug（待后续批次收编）',
  ),
  _BareWhitelist(
    'lib/src/pages/today_page.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '10',
    1,
    '跨行漏检残余：例外档 10 应走 SpacingTokens.snug（待后续批次收编）',
  ),
  // today_page.dart:1122-1125 symmetric(horizontal: SpacingTokens.sm, vertical: 3)
  _BareWhitelist(
    'lib/src/pages/today_page.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '3',
    1,
    '跨行漏检残余：发丝档 3 应走 SpacingTokens.microTight（待后续批次收编）',
  ),
  // calendar_month_view.dart:1190-1193 symmetric(horizontal: 3, vertical: 1)
  _BareWhitelist(
    'lib/src/widgets/calendar_month_view.dart',
    'EdgeInsets.symmetric',
    'horizontal',
    '3',
    1,
    '跨行漏检残余：发丝档 3 应走 SpacingTokens.microTight（待后续批次收编）',
  ),
  _BareWhitelist(
    'lib/src/widgets/calendar_month_view.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '1',
    1,
    '跨行漏检残余：发丝档 1 应走 SpacingTokens.hairline（待后续批次收编）',
  ),
  // contact_event_settings_panel.dart:225-228 symmetric(horizontal: 6, vertical: 6)
  _BareWhitelist(
    'lib/src/widgets/contact_event_settings_panel.dart',
    'EdgeInsets.symmetric',
    'horizontal',
    '6',
    1,
    '跨行漏检残余：例外档 6 应走 SpacingTokens.fine（待后续批次收编）',
  ),
  _BareWhitelist(
    'lib/src/widgets/contact_event_settings_panel.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '6',
    1,
    '跨行漏检残余：例外档 6 应走 SpacingTokens.fine（待后续批次收编）',
  ),
  // global_search_dialog.dart:428-431 symmetric(horizontal: SpacingTokens.xs, vertical: 2)
  _BareWhitelist(
    'lib/src/widgets/global_search_dialog.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '2',
    1,
    '跨行漏检残余：发丝档 2 应走 SpacingTokens.micro（待后续批次收编）',
  ),
  // goal_blueprint_matrix.dart:226-229 symmetric(horizontal: SpacingTokens.sm, vertical: 11)
  _BareWhitelist(
    'lib/src/widgets/goal_blueprint_matrix.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '11',
    1,
    '跨行漏检残余：例外档 11 应走 SpacingTokens.snugTight（待后续批次收编）',
  ),
  // goal_split_dialog.dart:216-219 symmetric(horizontal: 10, vertical: 2)
  _BareWhitelist(
    'lib/src/widgets/goals/goal_split_dialog.dart',
    'EdgeInsets.symmetric',
    'horizontal',
    '10',
    1,
    '跨行漏检残余：例外档 10 应走 SpacingTokens.snug（待后续批次收编）',
  ),
  _BareWhitelist(
    'lib/src/widgets/goals/goal_split_dialog.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '2',
    1,
    '跨行漏检残余：发丝档 2 应走 SpacingTokens.micro（待后续批次收编）',
  ),
  // ledger_paper.dart:90-95 fromLTRB(resolved.left, resolved.top, resolved.right, 0)
  _BareWhitelist(
    'lib/src/widgets/shell/ledger_paper.dart',
    'EdgeInsets.fromLTRB',
    '#4',
    '0',
    1,
    'S2 豁免：前三边为动态 resolved 值，仅第 4 边为 0，整调用非零保持裸 0',
  ),
  // nav_rail.dart:660-663 与 782-785 两处 symmetric(horizontal: _navContentInsetX, vertical: 7)
  _BareWhitelist(
    'lib/src/widgets/shell/nav_rail.dart',
    'EdgeInsets.symmetric',
    'vertical',
    '7',
    2,
    '跨行漏检残余：例外档 7 应走 SpacingTokens.fineTight（行 662 / 784 两处，待后续批次收编）',
  ),
];

/// `SizedBox(height: 裸字面)` 全解析器命中。
class _SizedBoxHit {
  const _SizedBoxHit(
    this.file,
    this.height,
    this.widthKey,
    this.hasChild,
    this.hasWidth,
    this.line,
  );

  final String file;
  final String height;
  final String widthKey;
  final bool hasChild;
  final bool hasWidth;
  final int line;

  String get key => '$file|$height|$widthKey';
}

/// T8 `SizedBox(height: 裸字面)` 白名单：26 处（HEAD 26b0b71 全解析器实测）。
/// 全部登记于 `design-demos/TOKENS.md` §3.4（S5a 留案 22 + S5b 高度 >48 3 + 无 child h120 1）。
class _SizedBoxLeave {
  const _SizedBoxLeave(this.file, this.height, this.width, this.reason);

  final String file;
  final String height;

  /// 裸字面宽度；调用未带 width 参数时为 `-`。
  final String width;
  final String reason;

  String get key => '$file|$height|$width';
}

const List<_SizedBoxLeave> _sizedBoxHeightWhitelist = <_SizedBoxLeave>[
  // 无 child、height > 48：mobile_todo_tab.dart:43 SizedBox(height: 120)
  _SizedBoxLeave(
    'lib/src/mobile/mobile_todo_tab.dart',
    '120',
    '-',
    'S5b 尺寸轴留案：全高占位容器高度（>48），非纯 spacer',
  ),
  // 以下 25 处带 child（S5a 留案 22 处 height≤48 + S5b 高度 >48 3 处）
  _SizedBoxLeave(
    'lib/src/pages/calendar_page.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/goals_week_page.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/mood_page.dart',
    '132',
    '-',
    'S5b 尺寸轴留案：带 child 的 Row 高度（>48）',
  ),
  _SizedBoxLeave(
    'lib/src/pages/projects_page.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/projects_page.dart',
    '16',
    '3',
    'S5a 留案：带 child 的窄条控件尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/today_page.dart',
    '120',
    '-',
    'S5b 尺寸轴留案：带 child 的 Center 容器高度（>48）',
  ),
  _SizedBoxLeave(
    'lib/src/pages/today_page.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/todo_pool_page.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/pages/todo_pool_page.dart',
    '22',
    '22',
    'S5a 留案：Checkbox 命中尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/calendar_day_plan.dart',
    '16',
    '16',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/calendar_month_view.dart',
    '0',
    '0',
    'S5a 留案：带 child 的零尺寸占位容器（Text）',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/contact_event_settings_panel.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/contact_event_settings_panel.dart',
    '28',
    '66',
    'S5a 留案：TextField 输入框尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/contact_event_settings_panel.dart',
    '24',
    '-',
    'S5a 留案：FittedBox 控件约束尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/festival_settings_panel.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/festival_settings_panel.dart',
    '34',
    '-',
    'S5a 留案：Row 行容器高度',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/global_search_dialog.dart',
    '14',
    '14',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/goal_balance_wheel.dart',
    '220',
    '220',
    'S5b 尺寸轴留案：CustomPaint 画布尺寸（>48）',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/goal_blueprint_matrix.dart',
    '24',
    '24',
    'S5a 留案：Checkbox 命中尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/goal_upstream_panel.dart',
    '16',
    '16',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/goals/goal_blueprint_band.dart',
    '26',
    '-',
    'S5a 留案：CustomPaint 绘制区高度',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/learning/learning_study_view.dart',
    '32',
    '32',
    'S5a 留案：带 child 的控件尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/quick_todo_dialog.dart',
    '18',
    '18',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/shell/tool_rail.dart',
    '22',
    '22',
    'S5a 留案：Center（含 InkWell）工具轨命中区尺寸',
  ),
  _SizedBoxLeave(
    'lib/src/widgets/week_goal_rail_panel.dart',
    '16',
    '16',
    'S5a 留案：CircularProgressIndicator 加载图标尺寸',
  ),
];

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

/// 从 `openParen` 开始找配对的 `)`；找不到返回 -1。
int _matchingParen(String src, int openParen) {
  int depth = 0;
  for (int i = openParen; i < src.length; i++) {
    final int c = src.codeUnitAt(i);
    if (c == 0x28) {
      depth++;
    } else if (c == 0x29) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

class _ArgSlice {
  const _ArgSlice(this.text, this.start);

  final String text;
  final int start;
}

/// 按顶层逗号切分实参（括号/中括号/花括号平衡），返回各实参原文与绝对偏移。
List<_ArgSlice> _splitArgs(String src, int baseOffset) {
  final List<_ArgSlice> parts = <_ArgSlice>[];
  int paren = 0;
  int bracket = 0;
  int brace = 0;
  int start = 0;
  for (int i = 0; i < src.length; i++) {
    final int c = src.codeUnitAt(i);
    if (c == 0x28) {
      paren++;
    } else if (c == 0x29) {
      paren--;
    } else if (c == 0x5B) {
      bracket++;
    } else if (c == 0x5D) {
      bracket--;
    } else if (c == 0x7B) {
      brace++;
    } else if (c == 0x7D) {
      brace--;
    } else if (c == 0x2C && paren == 0 && bracket == 0 && brace == 0) {
      parts.add(_ArgSlice(src.substring(start, i), baseOffset + start));
      start = i + 1;
    }
  }
  final String tail = src.substring(start);
  if (tail.trim().isNotEmpty || parts.isNotEmpty) {
    parts.add(_ArgSlice(tail, baseOffset + start));
  }
  return parts;
}

final RegExp _namedArgRe = RegExp(
  r'^([A-Za-z_$][A-Za-z0-9_$]*)\s*:\s*([\s\S]*)$',
);
final RegExp _bareNumberRe = RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$');

class _ParsedArg {
  const _ParsedArg(this.name, this.expr, this.offset);

  final String name;
  final String expr;
  final int offset;
}

_ParsedArg? _parseArg(_ArgSlice slice, int index) {
  final String trimmed = slice.text.trim();
  if (trimmed.isEmpty) return null;
  final int leading = slice.text.length - slice.text.trimLeft().length;
  final RegExpMatch? m = _namedArgRe.firstMatch(trimmed);
  if (m != null) {
    return _ParsedArg(m.group(1)!, m.group(2)!.trim(), slice.start + leading);
  }
  return _ParsedArg('#${index + 1}', trimmed, slice.start + leading);
}

String? _bareNumber(String expr) {
  final String trimmed = expr.trim();
  if (trimmed.isEmpty) return null;
  if (_bareNumberRe.hasMatch(trimmed)) return trimmed;
  return null;
}

/// T4：逐行复刻 `reports/b137/scan-spacing-literals.ps1` 的 A 类判定。
List<_ScanRow> _scanALines(String relPath, String src) {
  final List<_ScanRow> rows = <_ScanRow>[];
  final RegExp edgeInsetsRe = RegExp(
    r'EdgeInsets\.(all|symmetric|only|fromLTRB)\(([^)]*)\)',
  );
  final RegExp numRe = RegExp(r'[0-9]+(?:\.[0-9]+)?');
  const List<String> keys = <String>[
    'spacing',
    'runSpacing',
    'mainAxisSpacing',
    'crossAxisSpacing',
    'gap',
    'margin',
    'padding',
  ];
  final List<RegExp> keyRes = keys
      .map((String k) => RegExp('\\b$k:\\s*([0-9]+(?:\\.[0-9]+)?)'))
      .toList();
  final List<String> lines = src.split('\n');
  for (int i = 0; i < lines.length; i++) {
    String line = lines[i];
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }
    final String t = line.trim();
    if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) {
      continue;
    }
    String code = line;
    final int ci = line.indexOf('//');
    if (ci >= 0) {
      code = line.substring(0, ci);
    }
    if (code.trim().isEmpty) continue;

    final RegExpMatch? em = edgeInsetsRe.firstMatch(code);
    if (em != null) {
      final List<String> vals = numRe
          .allMatches(em.group(2)!)
          .map((RegExpMatch n) => n.group(0)!)
          .toList();
      if (vals.isNotEmpty) {
        rows.add(
          _ScanRow(relPath, 'EdgeInsets.${em.group(1)}', vals.join('/')),
        );
      }
    }
    for (int k = 0; k < keys.length; k++) {
      final RegExpMatch? km = keyRes[k].firstMatch(code);
      if (km != null) {
        final String after = code.substring(km.end);
        if (after.startsWith('px')) continue;
        rows.add(_ScanRow(relPath, keys[k], km.group(1)!));
      }
    }
  }
  return rows;
}

/// T9：逐行复刻扫描器的 B 类 `SizedBox(width|height: 数字)` 判定。
List<_ScanRow> _scanBLines(String relPath, String src) {
  final List<_ScanRow> rows = <_ScanRow>[];
  final RegExp sizedBoxRe = RegExp(
    r'SizedBox\(\s*(width|height):\s*([0-9]+(?:\.[0-9]+)?)',
  );
  final List<String> lines = src.split('\n');
  for (int i = 0; i < lines.length; i++) {
    String line = lines[i];
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }
    final String t = line.trim();
    if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) {
      continue;
    }
    String code = line;
    final int ci = line.indexOf('//');
    if (ci >= 0) {
      code = line.substring(0, ci);
    }
    if (code.trim().isEmpty) continue;
    final RegExpMatch? m = sizedBoxRe.firstMatch(code);
    if (m != null) {
      final String after = code.substring(m.end);
      if (after.startsWith('px')) continue;
      rows.add(_ScanRow(relPath, 'SizedBox.${m.group(1)}', m.group(2)!));
    }
  }
  return rows;
}

/// T5：跨行/括号平衡解析 `EdgeInsets.all/symmetric/only/fromLTRB` 调用，
/// 只收「整个实参就是裸数字字面量」的命中；表达式实参按口径排除。
List<_BareHit> _findEdgeInsetsBareHits(String relPath, String masked) {
  final RegExp re = RegExp(
    r'\bEdgeInsets\.(all|symmetric|only|fromLTRB)\s*\(',
  );
  final List<_BareHit> hits = <_BareHit>[];
  for (final RegExpMatch m in re.allMatches(masked)) {
    final int open = m.end - 1; // 正则为 ...\s*\(，末字符即 '('
    final int close = _matchingParen(masked, open);
    if (close < 0) continue;
    final String argsText = masked.substring(open + 1, close);
    final List<_ArgSlice> slices = _splitArgs(argsText, open + 1);
    for (int i = 0; i < slices.length; i++) {
      final _ParsedArg? arg = _parseArg(slices[i], i);
      if (arg == null) continue;
      final String? num = _bareNumber(arg.expr);
      if (num != null) {
        hits.add(
          _BareHit(
            relPath,
            'EdgeInsets.${m.group(1)}',
            arg.name,
            num,
            _lineAt(masked, arg.offset),
          ),
        );
      }
    }
  }
  return hits;
}

/// T6：间距关键字后紧跟裸数字字面量（跨行也算）。
List<String> _findKeywordBareHits(String relPath, String masked) {
  final RegExp re = RegExp(
    r'\b(spacing|runSpacing|mainAxisSpacing|crossAxisSpacing|gap|margin|padding)\s*:\s*([0-9]+(?:\.[0-9]+)?)',
  );
  final List<String> hits = <String>[];
  for (final RegExpMatch m in re.allMatches(masked)) {
    final String after = masked.substring(m.end);
    if (after.startsWith('px')) continue;
    hits.add(
      '$relPath:${_lineAt(masked, m.start)} ${m.group(1)}=${m.group(2)}',
    );
  }
  return hits;
}

/// T7 / T8：跨行/括号平衡解析 `SizedBox(...)` 调用中的裸字面 height / width。
List<_SizedBoxHit> _findSizedBoxHeightHits(String relPath, String masked) {
  final RegExp re = RegExp(r'\bSizedBox\s*\(');
  final List<_SizedBoxHit> hits = <_SizedBoxHit>[];
  for (final RegExpMatch m in re.allMatches(masked)) {
    final int open = m.end - 1;
    final int close = _matchingParen(masked, open);
    if (close < 0) continue;
    final String argsText = masked.substring(open + 1, close);
    final List<_ArgSlice> slices = _splitArgs(argsText, open + 1);
    bool hasChild = false;
    bool hasWidth = false;
    String? widthValue;
    String? heightValue;
    int heightOffset = open;
    for (int i = 0; i < slices.length; i++) {
      final _ParsedArg? arg = _parseArg(slices[i], i);
      if (arg == null) continue;
      if (arg.name == 'child') {
        hasChild = true;
      } else if (arg.name == 'width') {
        hasWidth = true;
        widthValue = _bareNumber(arg.expr);
      } else if (arg.name == 'height') {
        heightValue = _bareNumber(arg.expr);
        heightOffset = arg.offset;
      }
    }
    if (heightValue != null) {
      final String widthKey = hasWidth ? (widthValue ?? '<expr>') : '-';
      hits.add(
        _SizedBoxHit(
          relPath,
          heightValue,
          widthKey,
          hasChild,
          hasWidth,
          _lineAt(masked, heightOffset),
        ),
      );
    }
  }
  return hits;
}

void main() {
  test('B137 S6 · 主阶梯 6 常量名与值逐字冻结（4/8/12/16/24/32）', () {
    expect(SpacingTokens.xs, 4.0);
    expect(SpacingTokens.sm, 8.0);
    expect(SpacingTokens.md, 12.0);
    expect(SpacingTokens.lg, 16.0);
    expect(SpacingTokens.xl, 24.0);
    expect(SpacingTokens.xxl, 32.0);
    expect(SpacingTokens.xs, isA<double>());
  });

  test('B137 S6 · 在册例外档 16 常量名与值逐字冻结（只减不增）', () {
    expect(SpacingTokens.hairline, 1.0);
    expect(SpacingTokens.micro, 2.0);
    expect(SpacingTokens.microTight, 3.0);
    expect(SpacingTokens.microFine, 5.0);
    expect(SpacingTokens.fine, 6.0);
    expect(SpacingTokens.fineTight, 7.0);
    expect(SpacingTokens.fineWide, 9.0);
    expect(SpacingTokens.snug, 10.0);
    expect(SpacingTokens.snugTight, 11.0);
    expect(SpacingTokens.snugFine, 13.0);
    expect(SpacingTokens.snugWide, 14.0);
    expect(SpacingTokens.loose, 18.0);
    expect(SpacingTokens.looseWide, 20.0);
    expect(SpacingTokens.wide, 26.0);
    expect(SpacingTokens.wider, 30.0);
    expect(SpacingTokens.widest, 36.0);
    expect(SpacingTokens.hairline, isA<double>());
  });

  test('B137 S6 · 真源源文恰有 22 个 static const double 且名单值为 22 档', () {
    final String src = File(
      'lib/src/theme/spacing_tokens.dart',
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
    expect(actual.length, 22, reason: 'SpacingTokens 必须恰有 22 个 static const double');
    expect(actual, expected, reason: 'SpacingTokens 常量名单/顺序/值被静默改动');
    expect(
      actual.where(
        (String d) => d.endsWith('=0') || d.endsWith('=22'),
      ),
      isEmpty,
      reason: '0（EdgeInsets.zero）与 22（密度轴 DensityProfile.gapSec）不得作为静态例外档',
    );
  });

  test('B137 S6 · A 类行级巡检只剩白名单 7 行 / 6 文件（扫描器口径）', () {
    final List<_ScanRow> rows = <_ScanRow>[];
    for (final File file in _sourceFiles()) {
      rows.addAll(_scanALines(_relPath(file), file.readAsStringSync()));
    }
    final Map<String, int> actual = <String, int>{};
    for (final _ScanRow row in rows) {
      actual[row.key] = (actual[row.key] ?? 0) + 1;
    }
    final Map<String, int> expected = <String, int>{};
    final List<String> reasons = <String>[];
    for (final _AResidual entry in _aResidualWhitelist) {
      expected[entry.key] = (expected[entry.key] ?? 0) + entry.count;
      reasons.add('${entry.key} x${entry.count} (${entry.reason})');
    }
    expect(
      rows.length,
      7,
      reason: 'A 类行级命中回潮：实际 ${rows.map((_ScanRow r) => r.key).toList()}',
    );
    expect(
      actual,
      expected,
      reason: 'A 类白名单不符（新增/减少都必须先更新白名单与 TOKENS.md §3.4）：'
          '白名单=[${reasons.join('; ')}]',
    );
    for (final _ScanRow row in rows) {
      for (final String value in row.value.split('/')) {
        expect(
          _mainLadderValues.contains(value),
          isFalse,
          reason: '主阶梯裸字面量回潮：${row.file}: ${row.kind} = ${row.value}',
        );
      }
    }
  });

  test('B137 S6 · A 类跨行裸字面实参只剩白名单 18 处（EdgeInsets 全解析）', () {
    final List<_BareHit> hits = <_BareHit>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      hits.addAll(_findEdgeInsetsBareHits(_relPath(file), masked));
    }
    final Map<String, int> actual = <String, int>{};
    for (final _BareHit hit in hits) {
      actual[hit.key] = (actual[hit.key] ?? 0) + 1;
    }
    final Map<String, int> expected = <String, int>{};
    final List<String> reasons = <String>[];
    for (final _BareWhitelist entry in _bareWhitelist) {
      expected[entry.key] = (expected[entry.key] ?? 0) + entry.count;
      reasons.add('${entry.key} x${entry.count} (${entry.reason})');
    }
    expect(
      hits.length,
      18,
      reason: 'EdgeInsets 裸数字实参回潮：实际 '
          '${hits.map((_BareHit h) => '${h.file}:${h.line} ${h.kind} ${h.key}').toList()}',
    );
    expect(
      actual,
      expected,
      reason: 'EdgeInsets 裸数字实参白名单不符：白名单=[${reasons.join('; ')}]',
    );
    for (final _BareHit hit in hits) {
      expect(
        _mainLadderValues.contains(hit.value),
        isFalse,
        reason: '主阶梯裸字面实参回潮：${hit.file}:${hit.line} ${hit.kind}(${hit.arg}) = ${hit.value}',
      );
    }
  });

  test('B137 S6 · spacing / runSpacing / 栅格间距 / gap 等关键字后无裸数字', () {
    final List<String> hits = <String>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      hits.addAll(_findKeywordBareHits(_relPath(file), masked));
    }
    expect(
      hits,
      isEmpty,
      reason: '间距关键字裸数字回潮（应改用 SpacingTokens / DensityProfile）：$hits',
    );
  });

  test('B137 S6 · S5a 回归闸门：无 child/width 的 SizedBox(height: 裸字面 ≤48) 为 0', () {
    final List<String> pureSpacers = <String>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      final String rel = _relPath(file);
      for (final _SizedBoxHit hit in _findSizedBoxHeightHits(rel, masked)) {
        if (!hit.hasChild &&
            !hit.hasWidth &&
            double.parse(hit.height) <= 48) {
          pureSpacers.add('${hit.file}:${hit.line} height=${hit.height}');
        }
      }
    }
    expect(
      pureSpacers,
      isEmpty,
      reason: 'S5a 纯 spacer 裸 height 回潮（应改用 SpacingTokens）：$pureSpacers',
    );
  });

  test('B137 S6 · SizedBox(height: 裸字面) 只剩白名单 26 处尺寸轴留案', () {
    final List<_SizedBoxHit> hits = <_SizedBoxHit>[];
    for (final File file in _sourceFiles()) {
      final String masked = _maskCommentsAndStrings(file.readAsStringSync());
      hits.addAll(_findSizedBoxHeightHits(_relPath(file), masked));
    }
    final Map<String, int> actual = <String, int>{};
    for (final _SizedBoxHit hit in hits) {
      actual[hit.key] = (actual[hit.key] ?? 0) + 1;
    }
    final Map<String, int> expected = <String, int>{};
    final List<String> reasons = <String>[];
    for (final _SizedBoxLeave entry in _sizedBoxHeightWhitelist) {
      expected[entry.key] = 1;
      reasons.add('${entry.key} (${entry.reason})');
    }
    expect(
      hits.length,
      26,
      reason: 'SizedBox 裸 height 回潮：实际 '
          '${hits.map((_SizedBoxHit h) => '${h.file}:${h.line} height=${h.height} width=${h.widthKey} child=${h.hasChild}').toList()}',
    );
    expect(
      actual,
      expected,
      reason: 'SizedBox(height) 尺寸轴留案白名单不符（新增裸 height 须走用户签收并更新 TOKENS.md §3.4）：'
          '白名单=[${reasons.join('; ')}]',
    );
  });

  test('B137 S6 · B 类行级巡检基线：SizedBox.width 124 行 / height>48 仅 1 行', () {
    final List<_ScanRow> rows = <_ScanRow>[];
    for (final File file in _sourceFiles()) {
      rows.addAll(_scanBLines(_relPath(file), file.readAsStringSync()));
    }
    final List<_ScanRow> widthRows = rows
        .where((_ScanRow r) => r.kind == 'SizedBox.width')
        .toList();
    final List<_ScanRow> heightRows = rows
        .where((_ScanRow r) => r.kind == 'SizedBox.height')
        .toList();
    final List<_ScanRow> smallHeights = heightRows
        .where((_ScanRow r) => double.parse(r.value) <= 48)
        .toList();
    final List<_ScanRow> largeHeights = heightRows
        .where((_ScanRow r) => double.parse(r.value) > 48)
        .toList();
    expect(
      smallHeights,
      isEmpty,
      reason: 'SizedBox.height ≤48 的 B-spacer 行级命中回潮：'
          '${smallHeights.map((_ScanRow r) => r.key).toList()}',
    );
    expect(
      largeHeights.map((_ScanRow r) => r.key).toList(),
      <String>['lib/src/mobile/mobile_todo_tab.dart|SizedBox.height|120'],
      reason: 'SizedBox.height >48 尺寸轴留案基线变化',
    );
    expect(
      widthRows.length,
      124,
      reason: 'SizedBox.width 尺寸轴留案基线应为 124 行（design-demos/TOKENS.md §3.4 S5b，'
          '新增宽度裸字面量需先登记/签收）',
    );
  });
}
