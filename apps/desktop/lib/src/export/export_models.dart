// 导出模块的**格式无关**模型。
//
// 三种输出格式（Markdown / Word / PDF）共用同一份中间表示 ExportDocument：
// 数据组装（ExportService）只产出它，各格式生成器只负责排版。
// 这样「勾选哪些类别」「区间过滤」「默认起点」三件事只写一遍，
// 判据 B4 / B5 / B6 也只需在服务层各断言一次。

/// 导出格式。
enum ExportFormat {
  /// Markdown 纯文本（`.md`）。
  markdown,

  /// Word 文档（`.docx`；手写 OOXML + zip）。
  word,

  /// PDF 文档（`.pdf`；内嵌随包分发的中文字体）。
  pdf,
}

/// 导出格式的附加信息。
extension ExportFormatInfo on ExportFormat {
  /// 文件扩展名（不含点）。
  String get extension => switch (this) {
    ExportFormat.markdown => 'md',
    ExportFormat.word => 'docx',
    ExportFormat.pdf => 'pdf',
  };
}

/// 导出内容类别（可多选）。
enum ExportCategory {
  /// 每日日志（复盘三段 + 可控项 + 情绪备注）。
  journal,

  /// 计划项。
  plan,

  /// 习惯打卡。
  habit,

  /// 待办（只有截止日落在区间内、且截止日非空者）。
  todo,

  /// 项目（归属日期 = 实际开始日，回落到实际结束日）。
  project,

  /// 目标（归属日期 = 周期起点的本地日历日）。
  goal,
}

/// 导出选项。
class ExportOptions {
  /// 构造导出选项。
  const ExportOptions({
    required this.format,
    required this.categories,
    this.startDate,
    this.endDate,
  });

  /// 输出格式。
  final ExportFormat format;

  /// 勾选的内容类别（可多选；为空表示没有可导出的内容）。
  final Set<ExportCategory> categories;

  /// 起始日历日（`YYYY-MM-DD`）。
  ///
  /// `null` ⇒ 用**启用日期**（D1：启用日期 = 统计与导出的默认起点）。
  final String? startDate;

  /// 结束日历日（`YYYY-MM-DD`）。
  ///
  /// `null` ⇒ 用今天。
  final String? endDate;
}

/// 一个字段（标签 + 取值）。
class ExportField {
  /// 构造字段。
  const ExportField(this.label, this.value);

  /// 字段名（来自 l10n）。
  final String label;

  /// 字段取值（已 trim；空字段不会进正文）。
  final String value;
}

/// 一条记录。
class ExportEntry {
  /// 构造记录。
  const ExportEntry({
    required this.date,
    required this.headline,
    required this.fields,
  });

  /// 记录归属日期（`YYYY-MM-DD`）。
  final String date;

  /// 记录标题（可空：日志分区没有标题）。
  final String headline;

  /// 字段明细。
  final List<ExportField> fields;
}

/// 一个分区（一类内容）。
class ExportSection {
  /// 构造分区。
  const ExportSection({required this.heading, required this.entries});

  /// 分区标题（来自 l10n）。
  final String heading;

  /// 分区内的记录。
  final List<ExportEntry> entries;
}

/// 导出文档（格式无关的中间表示）。
class ExportDocument {
  /// 构造导出文档。
  const ExportDocument({
    required this.title,
    required this.rangeLabel,
    required this.rangeStart,
    required this.rangeEnd,
    required this.sections,
  });

  /// 文档标题（来自 l10n）。
  final String title;

  /// 时间范围的字段名（来自 l10n）。
  final String rangeLabel;

  /// 区间起点（`YYYY-MM-DD`）。
  final String rangeStart;

  /// 区间终点（`YYYY-MM-DD`）。
  final String rangeEnd;

  /// 分区列表（顺序 = 日志 / 计划项 / 习惯打卡 / 待办 / 项目 / 目标）。
  final List<ExportSection> sections;

  /// 整份文档有没有内容。
  bool get isEmpty => sections.every(
    (ExportSection section) => section.entries.isEmpty,
  );
}

/// 导出用到的全部文案。
///
/// 由 UI 层从 l10n 注入：生成器（md / docx / pdf）**不依赖** Flutter，
/// 单元测试可以随手拼一套中英文文案。
class ExportLabels {
  /// 构造文案表。
  const ExportLabels({
    required this.documentTitle,
    required this.rangeLabel,
    required this.journalHeading,
    required this.planHeading,
    required this.habitHeading,
    required this.todoHeading,
    required this.projectHeading,
    required this.goalHeading,
    required this.fieldLearn,
    required this.fieldGood,
    required this.fieldImprove,
    required this.fieldControllable,
    required this.fieldUncontrollable,
    required this.fieldNextAction,
    required this.fieldDetail,
    required this.fieldResult,
    required this.fieldNote,
    required this.fieldStatus,
    required this.fieldValue,
    required this.statusLabels,
    required this.milestoneUnscheduled,
    required this.milestoneOpenParen,
    required this.milestoneCloseParen,
    required this.milestoneSeparator,
  });

  /// 文档标题。
  final String documentTitle;

  /// 时间范围的字段名。
  final String rangeLabel;

  /// 日志分区标题。
  final String journalHeading;

  /// 计划项分区标题。
  final String planHeading;

  /// 习惯打卡分区标题。
  final String habitHeading;

  /// 待办分区标题。
  final String todoHeading;

  /// 项目分区标题。
  final String projectHeading;

  /// 目标分区标题。
  final String goalHeading;

  /// 字段：学到了什么。
  final String fieldLearn;

  /// 字段：做得好的。
  final String fieldGood;

  /// 字段：待改进的。
  final String fieldImprove;

  /// 字段：可控的事。
  final String fieldControllable;

  /// 字段：不可控的事。
  final String fieldUncontrollable;

  /// 字段：下一步可控动作。
  final String fieldNextAction;

  /// 字段：详情。
  final String fieldDetail;

  /// 字段：成果 / 进展。
  final String fieldResult;

  /// 字段：备注。
  final String fieldNote;

  /// 字段：状态。
  final String fieldStatus;

  /// 字段：完成量。
  final String fieldValue;

  /// 状态码 → 文案（覆盖 plan_item / todo / habit_checkin / project / goal
  /// 五套状态取值；表里没有的码原样透出）。
  final Map<String, String> statusLabels;

  /// 任务摘要：无开始日与目标日时的占位文案。
  final String milestoneUnscheduled;

  /// 任务摘要：日期段左括号。
  final String milestoneOpenParen;

  /// 任务摘要：日期段右括号。
  final String milestoneCloseParen;

  /// 任务摘要：多条任务之间的分隔符。
  final String milestoneSeparator;
}
