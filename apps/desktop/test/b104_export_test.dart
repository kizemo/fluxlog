// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B104「导出记录为文档」门禁（判据 B1–B6）
// =============================================================================
// 契约：docs/b104-plan.md §4.1 + §6 判据 B1–B6。
//
// 判别性（红样本）：
//   · md 生成器把分区标题 / 日期漏掉 ⇒ B1 红；
//   · docx 少一个部件（`[Content_Types].xml` / `_rels/.rels` /
//     `word/document.xml`）或正文没转义 ⇒ B2 红；
//   · pdf 不内嵌中文字体（体积只有几十 KB、或没有 `/FontFile2`）⇒ B3 红；
//   · 区间过滤失效 ⇒ B4 红；
//   · 类别多选失效（勾一类仍出四类）⇒ B5 红；
//   · 默认起点不用启用日期 ⇒ B6 红。
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/export/export_docx.dart';
import 'package:fluxlog/src/export/export_markdown.dart';
import 'package:fluxlog/src/export/export_models.dart';
import 'package:fluxlog/src/export/export_pdf.dart';
import 'package:fluxlog/src/export/export_service.dart';

const String _device = 'dev-b104-export';

/// 启用日期（本批的默认起点）。
const String _enableDate = '2026-01-05';

/// 今天（默认终点）。
const String _today = '2026-12-31';

/// 测试用文案表（英文，避免依赖 l10n 作用域）。
ExportLabels _labels() {
  return const ExportLabels(
    documentTitle: 'Export records as document',
    rangeLabel: 'Date range',
    journalHeading: 'Journal',
    planHeading: 'Plan items',
    habitHeading: 'Habit check-ins',
    todoHeading: 'Todos',
    projectHeading: 'Projects',
    goalHeading: 'Goals',
    fieldLearn: 'Learned',
    fieldGood: 'Good',
    fieldImprove: 'Improve',
    fieldControllable: 'Controllable',
    fieldUncontrollable: 'Uncontrollable',
    fieldNextAction: 'Next step',
    fieldDetail: 'Detail',
    fieldResult: 'Result',
    fieldNote: 'Note',
    fieldStatus: 'Status',
    fieldValue: 'Count',
    statusLabels: <String, String>{
      'pending': 'Pending',
      'done': 'Done',
      'cancelled': 'Cancelled',
      'deferred': 'Deferred',
      'open': 'Open',
      'archived': 'Archived',
      'skip': 'Skipped',
      'failed': 'Failed',
    },
    milestoneUnscheduled: '未排期',
    milestoneOpenParen: '（',
    milestoneCloseParen: '）',
    milestoneSeparator: '；',
  );
}

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: _device);
  });

  tearDown(() async {
    await db.close();
  });

  /// 插一条日志。
  Future<void> insertDayLog(
    String id,
    String date, {
    String learning = '',
  }) async {
    await db.into(db.dayLog).insert(
      DayLogCompanion.insert(
        id: id,
        date: date,
        learning: Value<String>(learning),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 插一条计划项。
  Future<void> insertPlanItem(
    String id,
    String date,
    String title, {
    String? originRef,
  }) async {
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: id,
        date: date,
        title: title,
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
        originRef: Value<String?>(originRef),
      ),
    );
  }

  /// 插一个习惯 + 一条打卡。
  Future<void> insertHabitWithCheckin(
    String habitId,
    String name,
    String date,
  ) async {
    await db.into(db.habit).insert(
      HabitCompanion.insert(
        id: habitId,
        name: name,
        startDate: '2026-01-01',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    await db.into(db.habitCheckin).insert(
      HabitCheckinCompanion.insert(
        id: 'hc-$habitId',
        habitId: habitId,
        date: date,
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 插一条待办。
  Future<void> insertTodo(String id, String title, {String? dueDate}) async {
    await db.into(db.todo).insert(
      TodoCompanion.insert(
        id: id,
        title: title,
        dueDate: Value<String?>(dueDate),
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  /// 标准数据集：
  ///   · 日志 2026-01-05 / 2026-03-05
  ///   · 计划项 2026-01-01（**早于启用日期**）/ 2026-01-05 / 2026-02-10
  ///   · 习惯打卡 2026-01-06
  ///   · 待办 2026-01-20（截止日非空）+ 一条没有截止日的
  Future<void> seed() async {
    await insertDayLog('dl-1', '2026-01-05', learning: 'learned in january');
    await insertDayLog('dl-2', '2026-03-05', learning: 'learned in march');
    await insertPlanItem('p-0', '2026-01-01', 'Before enable date');
    await insertPlanItem('p-1', '2026-01-05', 'Plan one');
    await insertPlanItem('p-2', '2026-02-10', 'Plan two');
    await insertHabitWithCheckin('h-1', 'Reading', '2026-01-06');
    await insertTodo('t-1', 'Write report', dueDate: '2026-01-20');
    await insertTodo('t-2', 'No due date');
  }

  /// 造一个服务（默认起点 = 启用日期）。
  ExportService service() {
    return ExportService(
      repositories: repos,
      defaultStartDate: _enableDate,
      todayDate: _today,
    );
  }

  /// 全类别选项。
  const ExportOptions allCategories = ExportOptions(
    format: ExportFormat.markdown,
    categories: <ExportCategory>{
      ExportCategory.journal,
      ExportCategory.plan,
      ExportCategory.habit,
      ExportCategory.todo,
    },
  );

  test('B1 · md 生成器输出含标题、日期、分区标题', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      allCategories,
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(markdown, contains('# Export records as document'));
    expect(markdown, contains('Date range: $_enableDate ~ $_today'));
    expect(markdown, contains('## Journal'));
    expect(markdown, contains('## Plan items'));
    expect(markdown, contains('## Habit check-ins'));
    expect(markdown, contains('## Todos'));
    expect(markdown, contains('2026-01-05'));
    expect(markdown, contains('learned in january'));
    expect(markdown, contains('Plan one'));
  });

  test('B2 · docx 是合法 zip，含必需部件与正文', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      allCategories,
      _labels(),
    );
    final List<int> bytes = buildExportDocx(document);

    expect(bytes, isNotEmpty);
    final Archive archive = ZipDecoder().decodeBytes(bytes);
    expect(archive.findFile('[Content_Types].xml'), isNotNull);
    expect(archive.findFile('_rels/.rels'), isNotNull);
    expect(archive.findFile('word/document.xml'), isNotNull);
    expect(archive.findFile('word/_rels/document.xml.rels'), isNotNull);

    final ArchiveFile? part = archive.findFile('word/document.xml');
    final String xml = utf8.decode(part!.content as List<int>);
    expect(xml, contains('Export records as document'));
    expect(xml, contains('Plan items'));
    expect(xml, contains('learned in january'));
  });

  test('B2 · docx 正文里的 & < > 被转义（否则 XML 非法）', () async {
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: 'p-amp',
        date: '2026-01-05',
        title: 'A & B < C > D',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.word,
        categories: <ExportCategory>{ExportCategory.plan},
      ),
      _labels(),
    );
    final Archive archive = ZipDecoder().decodeBytes(buildExportDocx(document));
    final String xml = utf8.decode(
      archive.findFile('word/document.xml')!.content as List<int>,
    );
    expect(xml, contains('A &amp; B &lt; C &gt; D'));
  });

  test('B3 · pdf 以 %PDF 开头、有页数、并内嵌中文字体', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      allCategories,
      _labels(),
    );
    final ExportPdfOutput output = await buildExportPdf(document);

    expect(output.bytes, isNotEmpty);
    // PDF 头是 `%PDF-1.7`，只看前 4 个字节。
    expect(utf8.decode(output.bytes.take(4).toList()), '%PDF');
    expect(output.pageCount, greaterThanOrEqualTo(1));
    // 中文字形随字体嵌入：PDF 必须声明「带内嵌字体程序」的 CID TrueType 字体。
    // 注意 `pdf` 包内嵌的是**子集**（只含用到的字形），所以体积是 KB 级，
    // 不是整份 10.5 MB 的 Noto Sans SC。
    final String latin1 = String.fromCharCodes(output.bytes);
    expect(latin1, contains('/FontFile2'));
    expect(latin1, contains('/Subtype/Type0'));
    expect(latin1, contains('/Encoding/Identity-H'));
    expect(latin1, contains('/CIDFontType2'));
    expect(latin1, contains('/BaseFont/NotoSansSC-Regular'));
    expect(output.bytes.length, greaterThan(2000));
  });

  test('B4 · 时间范围过滤生效：区间外的记录不出现', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{
          ExportCategory.journal,
          ExportCategory.plan,
        },
        startDate: '2026-02-01',
        endDate: '2026-02-28',
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(document.rangeStart, '2026-02-01');
    expect(document.rangeEnd, '2026-02-28');
    expect(markdown, contains('Plan two'));
    expect(markdown, isNot(contains('Plan one')));
    expect(markdown, isNot(contains('learned in january')));
    expect(markdown, isNot(contains('learned in march')));
  });

  test('B5 · 类别多选生效：只勾一类 ⇒ 输出只有该类', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{ExportCategory.plan},
      ),
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(document.sections.length, 1);
    expect(document.sections.single.heading, 'Plan items');
    expect(markdown, contains('## Plan items'));
    expect(markdown, isNot(contains('## Journal')));
    expect(markdown, isNot(contains('## Habit check-ins')));
    expect(markdown, isNot(contains('## Todos')));
    expect(markdown, isNot(contains('learned in january')));
    expect(markdown, isNot(contains('Reading')));
    expect(markdown, isNot(contains('Write report')));
  });

  test('B6 · 导出默认起点 = 启用日期（早于它的记录不进正文）', () async {
    await seed();
    final ExportDocument document = await service().buildDocument(
      allCategories,
      _labels(),
    );
    final String markdown = buildExportMarkdown(document);

    expect(document.rangeStart, _enableDate);
    expect(markdown, contains('Plan one'));
    expect(markdown, isNot(contains('Before enable date')));
  });

  test('落盘 · 首选路径（另存为）写出选定文件', () async {
    await seed();
    final Directory dir = Directory.systemTemp.createTempSync('fluxlog-b104-exp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File target = File('${dir.path}/out.md');
    final ExportService svc = ExportService(
      repositories: repos,
      defaultStartDate: _enableDate,
      todayDate: _today,
      pathPicker: (String name) async => target.path,
    );

    final ExportResult result = await svc.export(allCategories, _labels());

    expect(result.success, isTrue);
    expect(result.destination, ExportDestination.picked);
    expect(result.path, target.path);
    expect(await target.exists(), isTrue);
    expect(result.byteCount, await target.length());
    expect(await target.readAsString(), contains('Plan one'));
  });

  test('落盘 · 退路（另存为不可用）写进 exports 子目录并打开目录', () async {
    await seed();
    final Directory dir = Directory.systemTemp.createTempSync('fluxlog-b104-exp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final List<String> opened = <String>[];
    final ExportService svc = ExportService(
      repositories: repos,
      defaultStartDate: _enableDate,
      todayDate: _today,
      pathPicker: (String name) async => null,
      fallbackDirectoryResolver: () async => dir,
      directoryOpener: (String path) async => opened.add(path),
    );

    final ExportResult result = await svc.export(allCategories, _labels());

    expect(result.success, isTrue);
    expect(result.destination, ExportDestination.fallbackDirectory);
    expect(result.path, startsWith('${dir.path}${Platform.pathSeparator}exports'));
    expect(await File(result.path!).exists(), isTrue);
    // 打开的是 `exports` 目录（结果文件所在目录），不是文件本身。
    final String exportsDir = result.path!.substring(
      0,
      result.path!.lastIndexOf(Platform.pathSeparator),
    );
    expect(opened, <String>[exportsDir]);
  });

  test('一个类别都没选 ⇒ 直接失败，不落盘', () async {
    await seed();
    final ExportService svc = ExportService(
      repositories: repos,
      defaultStartDate: _enableDate,
      todayDate: _today,
    );
    final ExportResult result = await svc.export(
      const ExportOptions(
        format: ExportFormat.markdown,
        categories: <ExportCategory>{},
      ),
      _labels(),
    );
    expect(result.success, isFalse);
    expect(result.path, isNull);
  });

  test('产物 · md / docx / pdf 三种格式落盘到项目内目录（取证产物）', () async {
    await seed();
    final Directory root = Directory(
      '${Directory.current.path}${Platform.pathSeparator}build'
      '${Platform.pathSeparator}b104-export-samples',
    );
    await root.create(recursive: true);
    for (final ExportFormat format in ExportFormat.values) {
      final ExportService svc = ExportService(
        repositories: repos,
        defaultStartDate: _enableDate,
        todayDate: _today,
        pathPicker: (String name) async =>
            '${root.path}${Platform.pathSeparator}$name',
      );
      final ExportResult result = await svc.export(
        ExportOptions(
          format: format,
          categories: allCategories.categories,
        ),
        _labels(),
      );
      expect(result.success, isTrue);
      final File file = File(result.path!);
      expect(await file.exists(), isTrue);
      expect(await file.length(), result.byteCount);
    }
  });
}
