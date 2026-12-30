// =============================================================================
// B120 / B121 / B125 / B126 / B127 · 桌面端全局检索（v8 · 多词命中行内可见性）
// =============================================================================
// 这里只放**纯检索逻辑与结果模型**，不依赖 `BuildContext`，便于单测：
//   - 匹配语义：查询词归一化 = `fold(trim().toLowerCase())`；字段命中判定走
//     `globalSearchValueMatches`（半角 contains 快路径 + 全角折叠慢路径）；
//     空查询不出结果。
//   - **等长折叠归一化（B125）**：`foldGlobalSearchText` 把全角 ASCII
//     （U+FF01..U+FF5E）与全角空格（U+3000）映射为半角，逐码点 1:1，
//     **长度保持不变** ⇒ 中文输入法下的全角查询（`ＴＯＤＯ`）能命中半角内容
//     （`todo`），半角查询也能命中全角内容；中文 / 普通 ASCII / emoji 原样。
//   - **折叠保持长度 ⇒ 高亮 / 片段下标仍指向原文**：片段与高亮按折叠串的下标
//     切**原文**，命中段文本仍是原文（全角不会被改成半角），下标不错位。
//   - **多词 AND 语义（B126）**：查询按空白切成若干词（`splitGlobalSearchTerms`），
//     **每个词都必须命中这条记录**才算命中（词可以命中**不同字段** ⇒ 跨字段 AND）；
//     **单词查询的语义逐字不变**（同样的 needle、同样的字段表、同样的
//     `matchedField` / 分数 / 片段 / 高亮）。
//   - **多词聚合分区间仍是 30..120**：`floor(各词 base 分之和 / 词数) + 字段权重`；
//     各词 base 分 = 该词在**所有可搜索字段**上 base 分的**最大值**（一个词可以
//     命中多个字段）；单词查询仍走既有的「命中字段原文 base + 权重」口径。
//   - **多词命中行的可见内容必须覆盖全部命中词（B127）**：一条命中行的**可见
//     内容** = 主行文本（`hit.title`）+ 片段（`hit.snippet`）；两者合起来一定
//     包含这次查询的**每一个命中词**（日志组没有主行 ⇒ 全部命中词都在片段里）。
//   - **多词片段（B127）**：片段回答「哪些词在行内没露脸」——**看不见的命中词**
//     （已命中该记录、但**不出现在主行文本**里的词）都会出现在片段里；片段由
//     若干**片段块**按**查询词序**拼接而成，每块来自一个字段、都含至少一个
//     命中词；块之间用 ` … ` 连接；块按其内查询词序最小的词排序。
//   - **片段来源字段与 `matchedField` 解耦（B127）**：`matchedField` 仍是
//     「命中词最多的字段」（标签语义；取值域与判定规则一字不改）；片段来源
//     字段**独立**选择（可以与 `matchedField` 不同）——标签回答「命中在哪」，
//     片段回答「哪些词没露脸」。
//   - **多词高亮**：高亮把**每个词**的全部出现处都标出来（不重叠、按位置升序），
//     命中段文本仍是**原文**（折叠保持长度 ⇒ 下标不错位 ⇒ 全角不会被改成半角）。
//   - 检索范围（九类，顺序固定）：日志 / 计划条目 / 待办池 / 目标 / 项目 /
//     学习资料 / 习惯 / 循环任务 / 联系人纪念日。
//   - 日志与计划条目限定近 90 天（`today-89 .. today`，含两端）。
//   - 排序（B125）：**先收集全部命中 → 按相关度稳定排序 → 最后才截断**。
//     相关度分 = 命中位置分（相等 100 / 前缀 70 / 词边界 50 / 内部 30）
//     + 字段权重（`title` / `name` / `contactName` 各 +20）。
//     同分保持原顺序：日志按日期倒序；计划条目按日期倒序 → createdAt 倒序 →
//     id 升序；其余组保持仓储返回顺序（项目 = `listProjects()`、学习资料 =
//     `watchMaterials()`、待办池 = `todo.listOpen()`、目标 = `listGoals()`、
//     习惯 = `habit.listActive()`、循环任务 = `recurring.watchAll()`、
//     联系人纪念日 = `contactEvent.listAll()`）。
//   - 每类上限 `kGlobalSearchPerCategoryLimit` 条（**排序后**截断）。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart'
    show
        DayLogData,
        HabitData,
        LearningMaterialData,
        PlanItemData,
        RecurringTaskData;
import 'package:core_domain/core_domain.dart' show ContactEvent, Todo;

import 'goal_store.dart';
import 'project_store.dart';

/// 日志与计划条目的检索窗口天数（含今天，today-89..today）。
const int kGlobalSearchWindowDays = 90;

/// 每类命中的展示上限（排序后截断）。
const int kGlobalSearchPerCategoryLimit = 50;

/// 输入防抖延迟（毫秒）：输入变化后等待该时长再触发检索。
const int kGlobalSearchDebounceMs = 200;

/// 每个分组默认预览条数（B122）：超过该条数的分组默认只显示前 5 条，
/// 其余需要点「查看全部」展开。
const int kGlobalSearchGroupPreviewCount = 5;

/// 检索结果分组（枚举声明顺序即展示顺序）。
enum GlobalSearchCategory {
  /// 日志（`day_log`）。
  log,

  /// 计划条目 / 待办（`plan_item`）。
  planItem,

  /// 待办池（`todo`）。
  todo,

  /// 目标（`goal`）。
  goal,

  /// 项目（`project`）。
  project,

  /// 学习资料（`learning_material`）。
  learning,

  /// 习惯（`habit`）。
  habit,

  /// 循环任务（`recurring_task`，B123）。
  recurringTask,

  /// 联系人纪念日（`contact_event`，B124）。
  contactEvent,
}

/// 一条命中。
class GlobalSearchHit {
  /// 创建一条命中。
  const GlobalSearchHit({
    required this.category,
    required this.id,
    required this.matchedField,
    required this.snippet,
    this.date,
    this.title,
    this.detail,
  });

  /// 所属分组。
  final GlobalSearchCategory category;

  /// 源行 id（日志 / 计划条目 / 项目 / 学习资料各自的主键）。
  final String id;

  /// 命中的字段名（日志：`learning/good/improve/controllable/`
  /// `uncontrollable/nextAction/moodNote`；计划条目：`title/detail/resultNote`；
  /// 待办池：`title/detail`；目标：`title/note/keywords/reviewNote/improveNote`；
  /// 项目：`name/goal`；学习资料：`title/source/summary`；习惯：`name/description`；
  /// 循环任务：`title/note`；联系人纪念日：`contactName`）。
  final String matchedField;

  /// 命中字段的片段（已折叠空白，过长时围绕命中位置截断）。
  ///
  /// **B127**：片段回答「哪些命中词在行内没露脸」——已命中该记录、但**不出现在
  /// 主行文本**里的词都会出现在片段里（多词命中行的可见内容 = 主行文本 +
  /// 片段，必须覆盖**全部**命中词）；主行已含全部命中词时片段为空串。
  ///
  /// 片段来源字段**独立**于 `matchedField` 选择（可以与它不同）。
  final String snippet;

  /// 日期（`YYYY-MM-DD`）；只有日志 / 计划条目有。
  ///
  /// **例外（B124）**：联系人纪念日用它承载 `'MM-DD'`（补零，如 `'03-14'`），
  /// 语义是「纪念日月日」而非某一天的日期 —— 该组**不做日期跳转**，
  /// 点击命中直接落到日历页。
  final String? date;

  /// 主行标题；日志没有标题行（`null`）。
  final String? title;

  /// 附加上下文码（**由界面层本地化**，数据层不硬编码任何中文）。
  ///
  /// 目前只有联系人纪念日在用：值为纪念日类型码 `'birthday'` / `'anniversary'`
  /// （与 `core_domain` 的 `ContactEvent.eventType` 同口径）。界面层用
  /// `AppLocalizations.contactEventTypeLabel(detail!)` 取本地化文案。
  /// 其它分组为 `null`。
  final String? detail;
}

/// 一次检索的完整结果（九组按固定顺序）。
class GlobalSearchResult {
  /// 创建检索结果。
  const GlobalSearchResult({
    required this.logs,
    required this.planItems,
    required this.todos,
    required this.goals,
    required this.projects,
    required this.learning,
    required this.habits,
    this.recurringTasks = const <GlobalSearchHit>[],
    this.contactEvents = const <GlobalSearchHit>[],
  });

  /// 空结果（空查询 / 无匹配时使用）。
  static const GlobalSearchResult empty = GlobalSearchResult(
    logs: <GlobalSearchHit>[],
    planItems: <GlobalSearchHit>[],
    todos: <GlobalSearchHit>[],
    goals: <GlobalSearchHit>[],
    projects: <GlobalSearchHit>[],
    learning: <GlobalSearchHit>[],
    habits: <GlobalSearchHit>[],
    recurringTasks: <GlobalSearchHit>[],
    contactEvents: <GlobalSearchHit>[],
  );

  /// 日志命中（日期倒序）。
  final List<GlobalSearchHit> logs;

  /// 计划条目命中（日期倒序）。
  final List<GlobalSearchHit> planItems;

  /// 待办池命中（保持 `listOpen()` 顺序）。
  final List<GlobalSearchHit> todos;

  /// 目标命中（保持 `listGoals()` 顺序，已排除 `archivedAt != null`）。
  final List<GlobalSearchHit> goals;

  /// 项目命中（保持 `listProjects()` 顺序）。
  final List<GlobalSearchHit> projects;

  /// 学习资料命中（保持 `watchMaterials()` 顺序）。
  final List<GlobalSearchHit> learning;

  /// 习惯命中（保持 `listActive()` 顺序）。
  final List<GlobalSearchHit> habits;

  /// 循环任务命中（保持 `recurring.watchAll()` 顺序，含已停用规则）。
  final List<GlobalSearchHit> recurringTasks;

  /// 联系人纪念日命中（保持 `contactEvent.listAll()` 顺序，不含墓碑行）。
  final List<GlobalSearchHit> contactEvents;

  /// 九类都没有命中。
  bool get isEmpty =>
      logs.isEmpty &&
      planItems.isEmpty &&
      todos.isEmpty &&
      goals.isEmpty &&
      projects.isEmpty &&
      learning.isEmpty &&
      habits.isEmpty &&
      recurringTasks.isEmpty &&
      contactEvents.isEmpty;

  /// 至少有一条命中。
  bool get isNotEmpty => !isEmpty;

  /// 命中总数。
  int get total =>
      logs.length +
      planItems.length +
      todos.length +
      goals.length +
      projects.length +
      learning.length +
      habits.length +
      recurringTasks.length +
      contactEvents.length;

  /// 全部命中（分组顺序：日志 → 计划条目 → 待办池 → 目标 → 项目 → 学习资料
  /// → 习惯 → 循环任务 → 联系人纪念日）。
  List<GlobalSearchHit> get allInOrder => <GlobalSearchHit>[
        ...logs,
        ...planItems,
        ...todos,
        ...goals,
        ...projects,
        ...learning,
        ...habits,
        ...recurringTasks,
        ...contactEvents,
      ];

  /// 取某一组的命中。
  List<GlobalSearchHit> groupOf(GlobalSearchCategory category) {
    switch (category) {
      case GlobalSearchCategory.log:
        return logs;
      case GlobalSearchCategory.planItem:
        return planItems;
      case GlobalSearchCategory.todo:
        return todos;
      case GlobalSearchCategory.goal:
        return goals;
      case GlobalSearchCategory.project:
        return projects;
      case GlobalSearchCategory.learning:
        return learning;
      case GlobalSearchCategory.habit:
        return habits;
      case GlobalSearchCategory.recurringTask:
        return recurringTasks;
      case GlobalSearchCategory.contactEvent:
        return contactEvents;
    }
  }
}

/// 当前可见命中（扁平列表，顺序同分组固定顺序，B122）。
///
/// 折叠状态（`expandedGroups` 不含该组）下每组只取前
/// [kGlobalSearchGroupPreviewCount] 条；已展开的组取该组全部命中（仍受
/// `kGlobalSearchPerCategoryLimit` 上限约束，因为检索结果本身已截断）。
List<GlobalSearchHit> visibleSearchHits(
  GlobalSearchResult result,
  Set<GlobalSearchCategory> expandedGroups,
) {
  final List<GlobalSearchHit> visible = <GlobalSearchHit>[];
  for (final GlobalSearchCategory category in GlobalSearchCategory.values) {
    final List<GlobalSearchHit> hits = result.groupOf(category);
    if (expandedGroups.contains(category)) {
      visible.addAll(hits);
    } else {
      visible.addAll(hits.take(kGlobalSearchGroupPreviewCount));
    }
  }
  return visible.toList(growable: false);
}

/// 把选中索引按方向步进 [delta] 并夹紧到 `0..length-1`（不循环，B122）。
///
/// 空列表（`length <= 0`）返回 `-1`（无选中项）；非空时首项再上仍首项、
/// 末项再下仍末项。
int clampSearchSelectionIndex(int current, int delta, int length) {
  if (length <= 0) {
    return -1;
  }
  int next = current + delta;
  if (next < 0) {
    next = 0;
  } else if (next >= length) {
    next = length - 1;
  }
  return next;
}

/// 检索窗口起点：`today - (90 - 1)` 天（含今天共 90 天）。
String globalSearchWindowStart(String todayIso) =>
    shiftIsoDate(todayIso, -(kGlobalSearchWindowDays - 1));

/// 归一化查询词：去首尾空白 + 小写 + **等长折叠**（全角 → 半角）。
String normalizeGlobalSearchQuery(String query) =>
    foldGlobalSearchText(query.trim().toLowerCase());

/// 检索词的空白分隔符码点集合（半角空格 / 制表 / 换行 / 回车 / 不换行空格）。
///
/// 全角空格（U+3000）在归一化阶段已被**折叠**成半角空格（0x20），故不在此列。
const Set<int> _globalSearchTermSeparatorCodeUnits = <int>{
  0x20,
  0x09,
  0x0A,
  0x0D,
  0xA0,
};

/// 把归一化查询切成非空词（按空白分隔）。
///
/// - 输入先过 [normalizeGlobalSearchQuery]（trim + 小写 + 等长折叠）；
/// - 分隔符 = 空白：`0x20` / `0x09` / `0x0A` / `0x0D` / `0x00A0`；
/// - 连续空白算一个边界，空词丢弃；
/// - **不含空白的输入保持为 1 个词**（`db-token` / `a.b` 仍是短语匹配）；
/// - 返回空列表 = 无可搜词（结果为空）。
List<String> splitGlobalSearchTerms(String query) {
  final String normalized = normalizeGlobalSearchQuery(query);
  if (normalized.isEmpty) {
    return const <String>[];
  }
  final List<String> terms = <String>[];
  int start = -1;
  for (int i = 0; i <= normalized.length; i++) {
    final bool isSeparator = i < normalized.length &&
        _globalSearchTermSeparatorCodeUnits.contains(
          normalized.codeUnitAt(i),
        );
    if (!isSeparator && i < normalized.length) {
      if (start < 0) {
        start = i;
      }
      continue;
    }
    if (start >= 0) {
      terms.add(normalized.substring(start, i));
      start = -1;
    }
  }
  return terms;
}

/// 全角 ASCII 区间的起点（U+FF01 `！`）。
const int _kFullWidthAsciiStart = 0xFF01;

/// 全角 ASCII 区间的终点（U+FF5E `～`）。
const int _kFullWidthAsciiEnd = 0xFF5E;

/// 全角 ASCII 与半角 ASCII 的码点差（U+FF01 - 0x21）。
const int _kFullWidthAsciiOffset = 0xFEE0;

/// 全角空格（U+3000）的码点。
const int _kIdeographicSpace = 0x3000;

/// 半角空格的码点。
const int _kHalfWidthSpace = 0x20;

/// 该码点是否会被折叠（全角 ASCII 或全角空格）。
bool _isFoldableFullWidth(int rune) =>
    (rune >= _kFullWidthAsciiStart && rune <= _kFullWidthAsciiEnd) ||
    rune == _kIdeographicSpace;

/// 折叠全角 ASCII（U+FF01..U+FF5E）为半角、全角空格（U+3000）为半角空格。
///
/// **长度必须保持不变**（逐码点 1:1 映射）：高亮与片段按折叠串算出的下标去切
/// **原文**，一旦长度改变下标就会错位 ⇒ 高亮串位。中文、普通 ASCII、emoji
/// 一律原样（代理对按码点原样写出，UTF-16 长度不变）。
String foldGlobalSearchText(String text) {
  bool needsFold = false;
  for (final int rune in text.runes) {
    if (_isFoldableFullWidth(rune)) {
      needsFold = true;
      break;
    }
  }
  if (!needsFold) {
    return text;
  }
  final StringBuffer buffer = StringBuffer();
  for (final int rune in text.runes) {
    if (rune >= _kFullWidthAsciiStart && rune <= _kFullWidthAsciiEnd) {
      buffer.writeCharCode(rune - _kFullWidthAsciiOffset);
    } else if (rune == _kIdeographicSpace) {
      buffer.writeCharCode(_kHalfWidthSpace);
    } else if (rune > 0xFFFF) {
      // 代理对：按码点原样写出，保持 UTF-16 长度不变。
      buffer.write(String.fromCharCode(rune));
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// 字段命中判定：半角 contains 快路径 + 全角折叠慢路径。
///
/// [needle] 必须是已归一化（fold + lower + trim）的查询词。
bool globalSearchValueMatches(String value, String needle) {
  final String lower = value.toLowerCase();
  if (lower.contains(needle)) {
    return true;
  }
  final String folded = foldGlobalSearchText(lower);
  return folded != lower && folded.contains(needle);
}

/// 词边界分隔符的码点集合：空白 + ASCII 标点 + CJK 标点码点常量。
///
/// CJK 标点必须写成**码点常量**（源码里不出现中文字符字面量）：
/// 0x3001 顿号 / 0xFF0C 全角逗号 / 0x3002 全角句号。
const Set<int> _globalSearchSeparatorCodeUnits = <int>{
  // 空白
  0x20,
  0x09,
  0x0A,
  0x0B,
  0x0C,
  0x0D,
  0xA0,
  0x2028,
  0x2029,
  0x202F,
  0x205F,
  0x3000,
  0xFEFF,
  // ASCII 标点
  0x2C,
  0x2E,
  0x3B,
  0x3A,
  0x21,
  0x3F,
  0x2D,
  0x5F,
  0x2F,
  0x7C,
  0x28,
  0x29,
  0x5B,
  0x5D,
  0x22,
  0x27,
  // CJK 标点（码点常量，不写中文字面量）
  0x3001,
  0xFF0C,
  0x3002,
};

/// 该字段是否算「词边界分隔符」。
bool _isGlobalSearchSeparator(int codeUnit) =>
    _globalSearchSeparatorCodeUnits.contains(codeUnit);

/// 主字段的权重加成（`title` / `name` / `contactName` 各 +20）。
int globalSearchFieldWeight(String fieldName) {
  switch (fieldName) {
    case 'title':
    case 'name':
    case 'contactName':
      return 20;
    default:
      return 0;
  }
}

/// 单个词在某个字段上的**位置 base 分**（相等 100 / 前缀 70 / 词边界 50 /
/// 内部 30），**不含字段权重**。
///
/// [matchedValue] 是**命中的字段原文**，[term] 是已归一化的查询词
/// （小写 + 等长折叠）；多词查询里每个词各算一次。
int globalSearchTermBaseScore({
  required String matchedValue,
  required String term,
}) {
  final String hay = foldGlobalSearchText(matchedValue.toLowerCase()).trim();
  if (hay == term) {
    return 100;
  }
  if (hay.startsWith(term)) {
    return 70;
  }
  final int index = hay.indexOf(term);
  if (index > 0 && _isGlobalSearchSeparator(hay.codeUnitAt(index - 1))) {
    return 50;
  }
  return 30;
}

/// 相关度打分：命中位置分（相等 100 / 前缀 70 / 词边界 50 / 内部 30）
/// + 字段权重（主字段 +20），取值区间 30..120。
///
/// [matchedValue] 是**命中的字段原文**，[needle] 是已归一化的查询词，
/// [fieldName] 是命中的字段名（`title` / `name` / `detail` / ...）。
int globalSearchMatchScore({
  required String matchedValue,
  required String needle,
  required String fieldName,
}) {
  return globalSearchTermBaseScore(matchedValue: matchedValue, term: needle) +
      globalSearchFieldWeight(fieldName);
}

/// 稳定排序：按 [compare] 排序，[compare] 相等时保持原下标升序。
///
/// Dart 的 `List.sort` **不稳定** ⇒ 这里先把元素包成 `(原下标, 元素)` 记录
/// 再比较，同分元素的相对次序与传入顺序逐字一致。
List<T> stableSortBy<T>(List<T> items, int Function(T a, T b) compare) {
  final List<(int, T)> records = <(int, T)>[
    for (int i = 0; i < items.length; i++) (i, items[i]),
  ];
  records.sort(((int, T) a, (int, T) b) {
    final int byCompare = compare(a.$2, b.$2);
    if (byCompare != 0) {
      return byCompare;
    }
    return a.$1.compareTo(b.$1);
  });
  return <T>[for (final (int, T) record in records) record.$2];
}

/// 按相关度稳定排序：分降序 + 原下标升序（稳定）。
///
/// [hits] 与 [scores] 必须等长且一一对应：[scores] 是每条命中的相关度分
/// （由 [globalSearchMatchScore] 按**命中字段原文**算出）。
/// Dart 的 `List.sort` **不稳定** ⇒ 这里先把命中包成 `(原下标, 命中)` 记录，
/// 同分时按原下标升序比较，保证同分命中的相对次序与传入顺序逐字一致。
List<GlobalSearchHit> sortGlobalSearchHits(
  List<GlobalSearchHit> hits, {
  required List<int> scores,
}) {
  assert(hits.length == scores.length, 'hits and scores length mismatch');
  final List<(int, GlobalSearchHit)> records = <(int, GlobalSearchHit)>[
    for (int i = 0; i < hits.length; i++) (i, hits[i]),
  ];
  records.sort(((int, GlobalSearchHit) a, (int, GlobalSearchHit) b) {
    final int byScore = scores[b.$1].compareTo(scores[a.$1]);
    if (byScore != 0) {
      return byScore;
    }
    return a.$1.compareTo(b.$1);
  });
  return <GlobalSearchHit>[
    for (final (int, GlobalSearchHit) record in records) record.$2,
  ];
}

/// 组内命中的最终形态：**按相关度稳定排序 → 再按每组上限截断**。
List<GlobalSearchHit> _sortedAndLimited(
  List<GlobalSearchHit> hits,
  List<int> scores,
) {
  return sortGlobalSearchHits(hits, scores: scores)
      .take(kGlobalSearchPerCategoryLimit)
      .toList(growable: false);
}

/// 一条记录在某一组里的**多词命中结果**（命中字段 + 该字段命中的词）。
class _GlobalFieldMatch {
  /// 创建命中结果。
  const _GlobalFieldMatch({
    required this.field,
    required this.value,
    required this.terms,
  });

  /// 命中的字段名（取值域与既有 `matchedField` 一致）。
  final String field;

  /// 命中字段的**原文**（片段与打分都用它）。
  final String value;

  /// 命中该字段的词（**按查询词序**）。
  final List<String> terms;
}

/// 一个字段在一条记录里命中的词（查询词序）。
class _GlobalFieldHit {
  /// 创建字段命中。
  const _GlobalFieldHit({
    required this.field,
    required this.value,
    required this.terms,
  });

  /// 命中的字段名（取值域与既有 `matchedField` 一致）。
  final String field;

  /// 命中字段的**原文**（片段与打分都用它）。
  final String value;

  /// 命中该字段的词（**按查询词序**）。
  final List<String> terms;
}

/// 逐字段收集命中的词：只保留命中 >= 1 个词的字段，顺序 = 字段表顺序。
List<_GlobalFieldHit> _globalSearchFieldHits(
  List<(String, String)> fields,
  List<String> terms,
) {
  final List<_GlobalFieldHit> hits = <_GlobalFieldHit>[];
  for (final (String name, String value) in fields) {
    if (value.trim().isEmpty) {
      continue;
    }
    final List<String> matched = <String>[];
    for (final String term in terms) {
      if (matched.contains(term)) {
        continue;
      }
      if (globalSearchValueMatches(value, term)) {
        matched.add(term);
      }
    }
    if (matched.isEmpty) {
      continue;
    }
    hits.add(_GlobalFieldHit(field: name, value: value, terms: matched));
  }
  return hits;
}

/// 多词 AND 判定：在 [fields]（字段名 + 原文，顺序 = 字段表顺序）里找命中。
///
/// - **记录命中的条件**：每个词都至少命中某一个可搜索字段（词可跨字段）；
/// - 返回的命中字段 = **命中词数最多**的字段；并列时取字段表靠前者；
/// - 单词查询时退化成「字段表里第一个命中的字段」（与既有语义逐字一致）；
/// - 没有任何字段命中时返回 `null`。
_GlobalFieldMatch? _matchGlobalFields(
  List<(String, String)> fields,
  List<String> terms,
) {
  final List<_GlobalFieldHit> hits = _globalSearchFieldHits(fields, terms);
  if (hits.isEmpty) {
    return null;
  }
  final Set<String> covered = <String>{};
  for (final _GlobalFieldHit hit in hits) {
    covered.addAll(hit.terms);
  }
  for (final String term in terms) {
    if (!covered.contains(term)) {
      return null;
    }
  }
  _GlobalFieldHit? best;
  for (final _GlobalFieldHit hit in hits) {
    if (best == null || hit.terms.length > best.terms.length) {
      best = hit;
    }
  }
  return _GlobalFieldMatch(
    field: best!.field,
    value: best.value,
    terms: best.terms,
  );
}

/// 多词聚合分：`floor(各词 base 分之和 / 词数) + 字段权重`，区间仍是 30..120。
///
/// 各词 base 分 = 该词在**所有可搜索字段**上 base 分的**最大值**（一个词可以
/// 命中多个字段）。
///
/// **单词查询走既有口径**（[globalSearchMatchScore]：命中字段原文的 base + 权重）
/// ⇒ 单词语义逐字不变（硬约束）。
int _globalSearchAggregateScore({
  required List<(String, String)> fields,
  required List<String> terms,
  required _GlobalFieldMatch match,
}) {
  if (terms.length == 1) {
    return globalSearchMatchScore(
      matchedValue: match.value,
      needle: terms.first,
      fieldName: match.field,
    );
  }
  int sum = 0;
  for (final String term in terms) {
    int best = 0;
    for (final (String, String) field in fields) {
      final String value = field.$2;
      if (value.trim().isEmpty) {
        continue;
      }
      if (!globalSearchValueMatches(value, term)) {
        continue;
      }
      final int base = globalSearchTermBaseScore(
        matchedValue: value,
        term: term,
      );
      if (base > best) {
        best = base;
      }
    }
    sum += best;
  }
  return sum ~/ terms.length + globalSearchFieldWeight(match.field);
}

/// 日志组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchLogFields(DayLogData row) =>
    <(String, String)>[
      ('learning', row.learning),
      ('good', row.good),
      ('improve', row.improve),
      ('controllable', row.controllable),
      ('uncontrollable', row.uncontrollable),
      ('nextAction', row.nextAction),
      ('moodNote', row.moodNote),
    ];

/// 计划条目组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchPlanItemFields(PlanItemData row) =>
    <(String, String)>[
      ('title', row.title),
      ('detail', row.detail),
      ('resultNote', row.resultNote),
    ];

/// 项目组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchProjectFields(ProjectRow row) =>
    <(String, String)>[
      ('name', row.name),
      ('goal', row.goal),
    ];

/// 学习资料组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchLearningFields(LearningMaterialData row) =>
    <(String, String)>[
      ('title', row.title),
      ('source', row.source ?? ''),
      ('summary', row.summary ?? ''),
    ];

/// 待办池的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchTodoFields(Todo row) => <(String, String)>[
      ('title', row.title),
      ('detail', row.detail),
    ];

/// 目标组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchGoalFields(GoalRow row) => <(String, String)>[
      ('title', row.title),
      ('note', row.note ?? ''),
      ('keywords', row.keywords ?? ''),
      ('reviewNote', row.reviewNote ?? ''),
      ('improveNote', row.improveNote ?? ''),
    ];

/// 习惯组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchHabitFields(HabitData row) =>
    <(String, String)>[
      ('name', row.name),
      ('description', row.description),
    ];

/// 循环任务组的可搜索字段表（字段名 + 原文，顺序固定）。
List<(String, String)> _globalSearchRecurringFields(RecurringTaskData row) =>
    <(String, String)>[
      ('title', row.title),
      ('note', row.note),
    ];

/// 联系人纪念日组的可搜索字段表（只有姓名一个字段）。
List<(String, String)> _globalSearchContactEventFields(ContactEvent row) =>
    <(String, String)>[('contactName', row.contactName)];

/// 纯检索：在已给定的九类数据上执行匹配、窗口裁剪、排序与上限截断。
///
/// 新增的 `todos` / `goals` / `habits` / `recurringTasks` / `contactEvents` 缺省
/// 为空表，既有只传四类的调用点无需改动（`searchGlobal` 会总是加载真实的九类数据）。
GlobalSearchResult runGlobalSearch({
  required String query,
  required String todayIso,
  required List<DayLogData> logs,
  required List<PlanItemData> planItems,
  required List<ProjectRow> projects,
  required List<LearningMaterialData> materials,
  List<Todo> todos = const <Todo>[],
  List<GoalRow> goals = const <GoalRow>[],
  List<HabitData> habits = const <HabitData>[],
  List<RecurringTaskData> recurringTasks = const <RecurringTaskData>[],
  List<ContactEvent> contactEvents = const <ContactEvent>[],
}) {
  // B126：查询按空白分词 ⇒ **每个词都要命中**（词可跨字段）；单词查询走既有路径。
  final List<String> terms = splitGlobalSearchTerms(query);
  if (terms.isEmpty) {
    return GlobalSearchResult.empty;
  }
  final String start = globalSearchWindowStart(todayIso);
  bool inWindow(String date) =>
      date.compareTo(start) >= 0 && date.compareTo(todayIso) <= 0;

  // --- 日志：先收集全部命中 → 日期倒序 → 相关度稳定排序 → 截断 ----------------
  final List<(DayLogData, _GlobalFieldMatch)> matchedLogs =
      <(DayLogData, _GlobalFieldMatch)>[];
  for (final DayLogData row in logs) {
    if (!inWindow(row.date)) {
      continue;
    }
    final _GlobalFieldMatch? match =
        _matchGlobalFields(_globalSearchLogFields(row), terms);
    if (match == null) {
      continue;
    }
    matchedLogs.add((row, match));
  }
  // 原顺序 = 日期倒序（同日期保持传入顺序，稳定）；相关度排序在此基础上稳定叠加。
  final List<(DayLogData, _GlobalFieldMatch)> orderedLogs =
      stableSortBy<(DayLogData, _GlobalFieldMatch)>(
        matchedLogs,
        ((DayLogData, _GlobalFieldMatch) a, (DayLogData, _GlobalFieldMatch) b) =>
            b.$1.date.compareTo(a.$1.date),
      );
  final List<GlobalSearchHit> logHits = <GlobalSearchHit>[];
  final List<int> logScores = <int>[];
  for (final (DayLogData row, _GlobalFieldMatch match) in orderedLogs) {
    logHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.log,
        id: row.id,
        date: row.date,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: _globalSearchLogFields(row),
          terms: terms,
          primaryText: null,
        ),
      ),
    );
    logScores.add(
      _globalSearchAggregateScore(
        fields: _globalSearchLogFields(row),
        terms: terms,
        match: match,
      ),
    );
  }
  final List<GlobalSearchHit> logResult = _sortedAndLimited(logHits, logScores);

  // --- 计划条目：收集全部命中 → 日期/创建时刻/id 排序 → 相关度稳定排序 → 截断 ---
  final List<(PlanItemData, _GlobalFieldMatch)> matchedPlanItems =
      <(PlanItemData, _GlobalFieldMatch)>[];
  for (final PlanItemData row in planItems) {
    if (!inWindow(row.date)) {
      continue;
    }
    final _GlobalFieldMatch? match =
        _matchGlobalFields(_globalSearchPlanItemFields(row), terms);
    if (match == null) {
      continue;
    }
    matchedPlanItems.add((row, match));
  }
  // 原顺序 = 日期倒序 → createdAt 倒序 → id 升序。
  final List<(PlanItemData, _GlobalFieldMatch)> orderedPlanItems =
      stableSortBy<(PlanItemData, _GlobalFieldMatch)>(
        matchedPlanItems,
        ((PlanItemData, _GlobalFieldMatch) a, (PlanItemData, _GlobalFieldMatch) b) {
          final int byDate = b.$1.date.compareTo(a.$1.date);
          if (byDate != 0) {
            return byDate;
          }
          final int byTime = b.$1.createdAt.compareTo(a.$1.createdAt);
          if (byTime != 0) {
            return byTime;
          }
          return a.$1.id.compareTo(b.$1.id);
        },
      );
  final List<GlobalSearchHit> planHits = <GlobalSearchHit>[];
  final List<int> planScores = <int>[];
  for (final (PlanItemData row, _GlobalFieldMatch match) in orderedPlanItems) {
    planHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.planItem,
        id: row.id,
        date: row.date,
        title: row.title,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: _globalSearchPlanItemFields(row),
          terms: terms,
          primaryText: row.title,
        ),
      ),
    );
    planScores.add(
      _globalSearchAggregateScore(
        fields: _globalSearchPlanItemFields(row),
        terms: terms,
        match: match,
      ),
    );
  }
  final List<GlobalSearchHit> planResult = _sortedAndLimited(
    planHits,
    planScores,
  );

  // --- 项目：收集全部命中（保持 listProjects() 顺序）→ 相关度排序 → 截断 -------
  final List<GlobalSearchHit> projectHits = <GlobalSearchHit>[];
  final List<int> projectScores = <int>[];
  for (final ProjectRow row in projects) {
    final List<(String, String)> fields = _globalSearchProjectFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    projectHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.project,
        id: row.id,
        title: row.name,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.name,
        ),
      ),
    );
    projectScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> projectResult = _sortedAndLimited(
    projectHits,
    projectScores,
  );

  // --- 学习资料：收集全部命中（保持 watchMaterials() 顺序）→ 相关度排序 → 截断 -
  final List<GlobalSearchHit> learningHits = <GlobalSearchHit>[];
  final List<int> learningScores = <int>[];
  for (final LearningMaterialData row in materials) {
    final List<(String, String)> fields = _globalSearchLearningFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    learningHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.learning,
        id: row.id,
        title: row.title,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.title,
        ),
      ),
    );
    learningScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> learningResult = _sortedAndLimited(
    learningHits,
    learningScores,
  );

  // --- 待办池：收集全部命中（保持 listOpen() 顺序）→ 相关度排序 → 截断 ----------
  final List<GlobalSearchHit> todoHits = <GlobalSearchHit>[];
  final List<int> todoScores = <int>[];
  for (final Todo row in todos) {
    final List<(String, String)> fields = _globalSearchTodoFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    todoHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.todo,
        id: row.id,
        title: row.title,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.title,
        ),
      ),
    );
    todoScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> todoResult = _sortedAndLimited(
    todoHits,
    todoScores,
  );

  // --- 目标：收集全部命中（保持 listGoals() 顺序，排除已归档）→ 相关度排序 → 截断
  final List<GlobalSearchHit> goalHits = <GlobalSearchHit>[];
  final List<int> goalScores = <int>[];
  for (final GoalRow row in goals) {
    if (row.archivedAt != null) {
      continue;
    }
    final List<(String, String)> fields = _globalSearchGoalFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    goalHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.goal,
        id: row.id,
        title: row.title,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.title,
        ),
      ),
    );
    goalScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> goalResult = _sortedAndLimited(
    goalHits,
    goalScores,
  );

  // --- 习惯：收集全部命中（保持 listActive() 顺序）→ 相关度排序 → 截断 ---------
  final List<GlobalSearchHit> habitHits = <GlobalSearchHit>[];
  final List<int> habitScores = <int>[];
  for (final HabitData row in habits) {
    final List<(String, String)> fields = _globalSearchHabitFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    habitHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.habit,
        id: row.id,
        title: row.name,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.name,
        ),
      ),
    );
    habitScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> habitResult = _sortedAndLimited(
    habitHits,
    habitScores,
  );

  // --- 循环任务：收集全部命中（保持 recurring.watchAll() 顺序）→ 相关度排序 → 截断
  // 不做 90 天窗口过滤：循环规则本身不是日期行；已停用规则也参与检索。
  final List<GlobalSearchHit> recurringHits = <GlobalSearchHit>[];
  final List<int> recurringScores = <int>[];
  for (final RecurringTaskData row in recurringTasks) {
    final List<(String, String)> fields = _globalSearchRecurringFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    recurringHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.recurringTask,
        id: row.id,
        title: row.title,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.title,
        ),
      ),
    );
    recurringScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> recurringResult = _sortedAndLimited(
    recurringHits,
    recurringScores,
  );

  // --- 联系人纪念日：收集全部命中（保持 contactEvent.listAll() 顺序）→ 相关度排序
  // 不做 90 天窗口过滤：纪念日按 `(month, day)` 每年重复，不是按天滚动的数据。
  // 只匹配姓名（`contactName`）：主行标题本身就是命中字段，故 snippet 置空串，
  // 不重复显示；`date` 承载 `'MM-DD'` 仅用于展示，`detail` 承载纪念日类型码
  // （`'birthday'` / `'anniversary'`），两者都由界面层本地化 / 展示。
  final List<GlobalSearchHit> contactEventHits = <GlobalSearchHit>[];
  final List<int> contactEventScores = <int>[];
  for (final ContactEvent row in contactEvents) {
    final List<(String, String)> fields = _globalSearchContactEventFields(row);
    final _GlobalFieldMatch? match = _matchGlobalFields(fields, terms);
    if (match == null) {
      continue;
    }
    contactEventHits.add(
      GlobalSearchHit(
        category: GlobalSearchCategory.contactEvent,
        id: row.id,
        title: row.contactName,
        matchedField: match.field,
        snippet: _globalSearchSnippet(
          fields: fields,
          terms: terms,
          primaryText: row.contactName,
        ),
        date: contactEventMonthDayLabel(row.month, row.day),
        detail: row.eventType,
      ),
    );
    contactEventScores.add(
      _globalSearchAggregateScore(fields: fields, terms: terms, match: match),
    );
  }
  final List<GlobalSearchHit> contactEventResult = _sortedAndLimited(
    contactEventHits,
    contactEventScores,
  );

  return GlobalSearchResult(
    logs: logResult,
    planItems: planResult,
    todos: todoResult,
    goals: goalResult,
    projects: projectResult,
    learning: learningResult,
    habits: habitResult,
    recurringTasks: recurringResult,
    contactEvents: contactEventResult,
  );
}

/// 联系人纪念日的月日展示串：`'MM-DD'`（补零，如 `'03-14'`）。
///
/// 只用于**展示**：纪念日按 `(month, day)` 每年重复，不是某一天的日期，
/// 因此该组的 `date` 不参与日期跳转（点击命中落到日历页）。
String contactEventMonthDayLabel(int month, int day) =>
    '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

/// 命中片段：折叠空白；命中点附近截断（前后各约 40 字符），过长加 `…`。
///
/// 下标在**折叠串**（全角 → 半角）上算，但切的是**原文** `text`：折叠保持
/// 长度 ⇒ 两者下标一致 ⇒ 片段里的命中词仍是原文（全角不会被改成半角）。
String snippetAround(String raw, String needle) =>
    _snippetAroundTerm(raw, needle);

/// 多词命中的片段：围绕 [term]（该字段里命中的**第一个词**，按查询词序）展开。
///
/// [term] 为 `null` ⇒ 该字段**不含任何查询词** ⇒ 走今天的「无命中」分支
/// （头截断片段）。
String _snippetAroundTerm(String raw, String? term) {
  final String text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  const int radius = 40;
  if (term == null) {
    return text.length <= radius * 2 ? text : '${text.substring(0, radius * 2)}…';
  }
  final int index = foldGlobalSearchText(text.toLowerCase()).indexOf(term);
  if (index < 0) {
    return text.length <= radius * 2 ? text : '${text.substring(0, radius * 2)}…';
  }
  int start = index - radius;
  if (start < 0) {
    start = 0;
  }
  int end = index + term.length + radius;
  if (end > text.length) {
    end = text.length;
  }
  final String prefix = start > 0 ? '…' : '';
  final String suffix = end < text.length ? '…' : '';
  return '$prefix${text.substring(start, end)}$suffix';
}

/// 一段片段窗口（来源字段的原文 + 起止下标 + 查询词序）。
class _GlobalSnippetSpan {
  /// 创建片段窗口。
  const _GlobalSnippetSpan({
    required this.fieldOrder,
    required this.termOrder,
    required this.text,
    required this.start,
    required this.end,
  });

  /// 来源字段在字段表里的次序（同字段归组 + 并列裁决）。
  final int fieldOrder;

  /// 该窗口对应的查询词在查询里的次序（块排序用）。
  final int termOrder;

  /// 来源字段的原文（已折叠空白并 trim）。
  final String text;

  /// 窗口起点（原文下标，含）。
  final int start;

  /// 窗口终点（原文下标，不含）。
  final int end;
}

/// 多词命中片段（B127）：把「行内看不见的命中词」都放进片段。
///
/// - [fields]：该组的可搜索字段表（字段名 + 原文，顺序 = 字段表顺序）；
/// - [terms]：查询词（查询词序）；
/// - [primaryText]：主行文本；`null` = 该组没有主行（日志）。
///
/// 步骤（顺序不可换）：
///  1. **逐字段收集命中词**（沿用既有折叠口径判定）；
///  2. **可见词** = 命中主行文本的词；**看不见的词** = 已命中、但不在可见词里
///     的词（查询词序）；
///  3. 看不见的词为空 ⇒ 片段 = **空串**（行内已经全部露脸）；
///  4. **给每个看不见的词挑来源字段**：候选 = 命中该词的字段；取胜者 =
///     「该字段命中的词总数」最多者；并列 ⇒ 字段表靠前者；
///  5. **算窗口**：来源字段的原文先折叠空白并 trim，再取
///     `foldGlobalSearchText(T.toLowerCase()).indexOf(term)`（首次出现），
///     窗口 = `[max(0, idx - 40), min(T.length, idx + term.length + 40)]`
///     （半径 **40**，与既有 `_snippetAroundTerm` 一致）；
///  6. **同字段合并**：重叠或相邻（后一个窗口起点 ≤ 前一个窗口终点）的窗口
///     合并成一段；合并后仍不相邻 ⇒ 拆成多段；
///  7. **成块**：每段 = `T.substring(start, end)`；`start > 0` ⇒ 前缀 `…`；
///     `end < T.length` ⇒ 后缀 `…`；
///  8. **排序与拼接**：块按其内**查询词序最小**的那个词排序；块之间用
///     ` … `（空格 + U+2026 + 空格）连接。
///
/// **单词查询**时本函数自然退化成「一个词 ⇒ 一个块」，输出与既有
/// `_snippetAroundTerm` 逐字一致（同样的原文、同样的折叠空白与 trim、同样的
/// ±40 窗口、同样的 `…` 前后缀）。
String _globalSearchSnippet({
  required List<(String, String)> fields,
  required List<String> terms,
  required String? primaryText,
}) {
  final List<_GlobalFieldHit> hits = _globalSearchFieldHits(fields, terms);
  if (hits.isEmpty) {
    return '';
  }

  // 步骤 2：看不见的词 = 已命中该记录、但不出现在主行文本里的词（查询词序）。
  final List<(int, String)> invisible = <(int, String)>[];
  for (int index = 0; index < terms.length; index++) {
    final String term = terms[index];
    bool hit = false;
    for (final _GlobalFieldHit field in hits) {
      if (field.terms.contains(term)) {
        hit = true;
        break;
      }
    }
    if (!hit) {
      continue;
    }
    final bool visible =
        primaryText != null && globalSearchValueMatches(primaryText, term);
    if (!visible) {
      invisible.add((index, term));
    }
  }

  // 步骤 3：看不见的词为空 ⇒ 行内已经全部露脸 ⇒ 片段为空串。
  if (invisible.isEmpty) {
    return '';
  }

  // 步骤 4-6：给每个看不见的词挑来源字段、算窗口；同字段的重叠 / 相邻窗口合并。
  const int radius = 40;
  final List<_GlobalSnippetSpan> windows = <_GlobalSnippetSpan>[];
  for (final (int termOrder, String term) in invisible) {
    _GlobalFieldHit? winner;
    int winnerOrder = -1;
    for (int order = 0; order < hits.length; order++) {
      final _GlobalFieldHit field = hits[order];
      if (!field.terms.contains(term)) {
        continue;
      }
      if (winner == null || field.terms.length > winner.terms.length) {
        winner = field;
        winnerOrder = order;
      }
    }
    if (winner == null) {
      continue;
    }
    final String text = winner.value.replaceAll(RegExp(r'\s+'), ' ').trim();
    final int index = foldGlobalSearchText(text.toLowerCase()).indexOf(term);
    if (index < 0) {
      continue;
    }
    int start = index - radius;
    if (start < 0) {
      start = 0;
    }
    int end = index + term.length + radius;
    if (end > text.length) {
      end = text.length;
    }
    windows.add(
      _GlobalSnippetSpan(
        fieldOrder: winnerOrder,
        termOrder: termOrder,
        text: text,
        start: start,
        end: end,
      ),
    );
  }
  if (windows.isEmpty) {
    return '';
  }

  // 步骤 6：同字段的窗口按起点升序；重叠或相邻的合并成一段。
  final List<_GlobalSnippetSpan> ordered =
      List<_GlobalSnippetSpan>.of(windows)
        ..sort((_GlobalSnippetSpan a, _GlobalSnippetSpan b) {
          final int byField = a.fieldOrder.compareTo(b.fieldOrder);
          if (byField != 0) {
            return byField;
          }
          return a.start.compareTo(b.start);
        });
  final List<_GlobalSnippetSpan> blocks = <_GlobalSnippetSpan>[];
  int cursor = 0;
  while (cursor < ordered.length) {
    final _GlobalSnippetSpan first = ordered[cursor];
    final int start = first.start;
    int end = first.end;
    int termOrder = first.termOrder;
    int next = cursor + 1;
    while (next < ordered.length &&
        ordered[next].fieldOrder == first.fieldOrder &&
        ordered[next].start <= end) {
      final _GlobalSnippetSpan window = ordered[next];
      if (window.end > end) {
        end = window.end;
      }
      if (window.termOrder < termOrder) {
        termOrder = window.termOrder;
      }
      next++;
    }
    blocks.add(
      _GlobalSnippetSpan(
        fieldOrder: first.fieldOrder,
        termOrder: termOrder,
        text: first.text,
        start: start,
        end: end,
      ),
    );
    cursor = next;
  }

  // 步骤 7-8：每段成块（首尾按需加 `…`），块按查询词序排序后用 ` … ` 连接。
  final List<_GlobalSnippetSpan> sorted = List<_GlobalSnippetSpan>.of(blocks)
    ..sort((_GlobalSnippetSpan a, _GlobalSnippetSpan b) {
      final int byTerm = a.termOrder.compareTo(b.termOrder);
      if (byTerm != 0) {
        return byTerm;
      }
      return a.start.compareTo(b.start);
    });
  final List<String> parts = <String>[];
  for (final _GlobalSnippetSpan block in sorted) {
    final String prefix = block.start > 0 ? '…' : '';
    final String suffix = block.end < block.text.length ? '…' : '';
    parts.add('$prefix${block.text.substring(block.start, block.end)}$suffix');
  }
  return parts.join(' … ');
}

/// 从仓储加载九类数据并执行检索（一次性查询，不改库）。
Future<GlobalSearchResult> searchGlobal({
  required FluxLogRepositories repos,
  required String todayIso,
  required String query,
}) async {
  if (normalizeGlobalSearchQuery(query).isEmpty) {
    return GlobalSearchResult.empty;
  }
  final String start = globalSearchWindowStart(todayIso);
  // 全部未删除规则（含已停用）：与右轨「规则」段同口径（见 recurring.dart
  // `watchAll()` 注释）。`watchAll()` 是流查询，与其它一次性读取并发启动，
  // 避免排在末尾时额外多等一轮事件循环。
  final Future<List<RecurringTaskData>> recurringFuture =
      repos.recurring.watchAll().first;
  final List<DayLogData> logs = await repos.dayLog.listRange(start, todayIso);
  final List<PlanItemData> planItems =
      await repos.planItem.listRange(start, todayIso);
  final List<Todo> todos = await repos.todo.listOpen();
  final List<GoalRow> goals = await GoalStore(repos).listGoals();
  final List<ProjectRow> projects = await ProjectStore(repos).listProjects();
  final List<LearningMaterialData> materials =
      await repos.learning.watchMaterials().first;
  final List<HabitData> habits = await repos.habit.listActive();
  final List<RecurringTaskData> recurringTasks = await recurringFuture;
  // 联系人纪念日：一次性查询（`listAll()` 已过滤墓碑行并按姓名 / id 排序），
  // 不是流查询，无需 `.first` 并发技巧。
  final List<ContactEvent> contactEvents = await repos.contactEvent.listAll();
  return runGlobalSearch(
    query: query,
    todayIso: todayIso,
    logs: logs,
    planItems: planItems,
    todos: todos,
    goals: goals,
    projects: projects,
    materials: materials,
    habits: habits,
    recurringTasks: recurringTasks,
    contactEvents: contactEvents,
  );
}

/// 高亮片段：把 [text] 按 [query] 拆成「命中 / 非命中」交替的段。
///
/// 匹配口径与主检索一致（`trim().toLowerCase()`，大小写不敏感，全部出现处）。
/// 空白 [query] 或空 [text] 时只返回一段非命中文本。
///
/// **多词（B126）**：查询按空白分成若干词时，**每个词**的全部出现处都被标出来
/// （互不重叠、按位置升序）；段文本取**原文**（折叠保持长度 ⇒ 下标不错位）。
List<SearchHighlightSegment> splitHighlightSegments(String text, String query) {
  final String needle = normalizeGlobalSearchQuery(query);
  if (text.isEmpty) {
    return const <SearchHighlightSegment>[];
  }
  if (needle.isEmpty) {
    return <SearchHighlightSegment>[
      SearchHighlightSegment(text: text, isMatch: false),
    ];
  }
  // 下标在折叠串上算，切的是原文：折叠保持长度 ⇒ 下标不错位，命中段仍是原文。
  final String lower = foldGlobalSearchText(text.toLowerCase());
  final List<String> terms = splitGlobalSearchTerms(query);
  if (terms.length > 1) {
    return _splitHighlightSegmentsByTerms(text, lower, terms);
  }
  final List<SearchHighlightSegment> segments = <SearchHighlightSegment>[];
  int cursor = 0;
  int index = lower.indexOf(needle, cursor);
  while (index >= 0) {
    if (index > cursor) {
      segments.add(
        SearchHighlightSegment(
          text: text.substring(cursor, index),
          isMatch: false,
        ),
      );
    }
    segments.add(
      SearchHighlightSegment(
        text: text.substring(index, index + needle.length),
        isMatch: true,
      ),
    );
    cursor = index + needle.length;
    index = lower.indexOf(needle, cursor);
  }
  if (cursor < text.length) {
    segments.add(
      SearchHighlightSegment(text: text.substring(cursor), isMatch: false),
    );
  }
  return segments;
}

/// 多词高亮：把 [terms] 的全部出现处标成命中段（互不重叠、按位置升序）。
///
/// 段文本取**原文** [text]（下标在折叠串 [lower] 上算，折叠保持长度 ⇒ 不错位）。
List<SearchHighlightSegment> _splitHighlightSegmentsByTerms(
  String text,
  String lower,
  List<String> terms,
) {
  final List<(int, int)> intervals = <(int, int)>[];
  for (final String term in terms) {
    if (term.isEmpty) {
      continue;
    }
    int index = lower.indexOf(term);
    while (index >= 0) {
      intervals.add((index, index + term.length));
      index = lower.indexOf(term, index + term.length);
    }
  }
  intervals.sort(((int, int) a, (int, int) b) {
    final int byStart = a.$1.compareTo(b.$1);
    if (byStart != 0) {
      return byStart;
    }
    // 同一位置：长匹配优先（短词被长词盖住时不重复标）。
    return b.$2.compareTo(a.$2);
  });
  final List<SearchHighlightSegment> segments = <SearchHighlightSegment>[];
  int cursor = 0;
  int lastEnd = 0;
  for (final (int start, int end) in intervals) {
    if (start < lastEnd) {
      continue;
    }
    if (start > cursor) {
      segments.add(
        SearchHighlightSegment(text: text.substring(cursor, start), isMatch: false),
      );
    }
    segments.add(
      SearchHighlightSegment(text: text.substring(start, end), isMatch: true),
    );
    cursor = end;
    lastEnd = end;
  }
  if (cursor < text.length) {
    segments.add(
      SearchHighlightSegment(text: text.substring(cursor), isMatch: false),
    );
  }
  return segments;
}

/// 高亮切分后的一个文本段。
class SearchHighlightSegment {
  /// 创建文本段。
  const SearchHighlightSegment({required this.text, required this.isMatch});

  /// 段文本。
  final String text;

  /// 是否命中查询词。
  final bool isMatch;
}
