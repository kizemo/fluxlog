// =============================================================================
// core_db · schema v5 学习五表迁移门禁
// =============================================================================
// 文件名沿用派工书写集里的 `learning_v4_migration_test.dart`，但**内容口径是 v5**：
// 盘上 `currentSchemaVersion` 在本次改动前已经是 4（v4 槽位被
// `project_milestone.start_date` 占用了），学习五表只能落在 v5。
// 详见 reports/b32-w1-report.md 的口径偏差一节。
//
// 三条判据（b19-plan §3.4）：
//   1. 空库：五张表的列 / 约束 / 索引逐项符合 §3.2 的列清单；
//   2. v4 老库升到最新版：五张表与六个索引补出，既有 18 张表的行与内容一行不动；
//   3. 重复打开：不重复建表、不重复插种子（幂等）。
//
// 每条结构判据都配了**坏样本**（应当被拒的写入），
// 因为「0 命中」不能证明约束真的生效 —— 约束可能压根没建。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import 'support/schema_source.dart';

/// 五张学习表的列签名（名 / 类型 / 可空 / 默认值 / 主键），逐列照 §3.2。
const Map<String, List<String>> expectedLearningTableColumns =
    <String, List<String>>{
      'learning_category': <String>[
        'id|TEXT|notnull=1|default=null|pk=1',
        'name|TEXT|notnull=1|default=null|pk=0',
        'sort_order|INTEGER|notnull=1|default=0|pk=0',
        'archived|INTEGER|notnull=1|default=0|pk=0',
        'created_at|INTEGER|notnull=1|default=null|pk=0',
        'updated_at|INTEGER|notnull=1|default=null|pk=0',
      ],
      'learning_material': <String>[
        'id|TEXT|notnull=1|default=null|pk=1',
        'category_id|TEXT|notnull=1|default=null|pk=0',
        'title|TEXT|notnull=1|default=null|pk=0',
        'source|TEXT|notnull=0|default=null|pk=0',
        'summary|TEXT|notnull=0|default=null|pk=0',
        'total_minutes|INTEGER|notnull=1|default=0|pk=0',
        'archived|INTEGER|notnull=1|default=0|pk=0',
        'sort_order|INTEGER|notnull=1|default=0|pk=0',
        'created_at|INTEGER|notnull=1|default=null|pk=0',
        'updated_at|INTEGER|notnull=1|default=null|pk=0',
        // schema v6 追加的 4 列（纯加列，不改上面 10 列）。
        'favorite|INTEGER|notnull=1|default=0|pk=0',
        'source_url|TEXT|notnull=0|default=null|pk=0',
        'downloaded_path|TEXT|notnull=0|default=null|pk=0',
        'downloaded_at|INTEGER|notnull=0|default=null|pk=0',
      ],
      'learning_section': <String>[
        'id|TEXT|notnull=1|default=null|pk=1',
        'material_id|TEXT|notnull=1|default=null|pk=0',
        'title|TEXT|notnull=1|default=null|pk=0',
        'minutes|INTEGER|notnull=1|default=null|pk=0',
        'sort_order|INTEGER|notnull=1|default=null|pk=0',
        'created_at|INTEGER|notnull=1|default=null|pk=0',
        'updated_at|INTEGER|notnull=1|default=null|pk=0',
      ],
      'learning_plan': <String>[
        'id|TEXT|notnull=1|default=null|pk=1',
        'material_id|TEXT|notnull=1|default=null|pk=0',
        'weekday_mask|INTEGER|notnull=1|default=null|pk=0',
        'daily_minutes|INTEGER|notnull=1|default=null|pk=0',
        'start_day|TEXT|notnull=1|default=null|pk=0',
        'status|TEXT|notnull=1|default=null|pk=0',
        'created_at|INTEGER|notnull=1|default=null|pk=0',
        'updated_at|INTEGER|notnull=1|default=null|pk=0',
        // schema v13: appended columns (pure ADD COLUMN, no CHECK).
        'notify_pc|INTEGER|notnull=1|default=0|pk=0',
        'notify_mobile|INTEGER|notnull=1|default=0|pk=0',
        'remind_minute|INTEGER|notnull=0|default=null|pk=0',
      ],
      'learning_session': <String>[
        'id|TEXT|notnull=1|default=null|pk=1',
        'plan_id|TEXT|notnull=1|default=null|pk=0',
        'day|TEXT|notnull=1|default=null|pk=0',
        'section_id|TEXT|notnull=1|default=null|pk=0',
        'minutes|INTEGER|notnull=1|default=null|pk=0',
        'sort_order|INTEGER|notnull=1|default=null|pk=0',
        'status|TEXT|notnull=1|default=null|pk=0',
        'completed_at|INTEGER|notnull=0|default=null|pk=0',
        'created_at|INTEGER|notnull=1|default=null|pk=0',
        'updated_at|INTEGER|notnull=1|default=null|pk=0',
      ],
    };

/// 六个索引：索引名 → 列名列表（顺序有意义）。
const Map<String, List<String>> expectedLearningIndexes =
    <String, List<String>>{
      'idx_learning_category_sort': <String>['sort_order', 'name'],
      'idx_learning_material_category': <String>['category_id', 'sort_order'],
      'idx_learning_section_material': <String>['material_id', 'sort_order'],
      'idx_learning_plan_status': <String>['status', 'material_id'],
      'idx_learning_session_plan_day': <String>['plan_id', 'day'],
      'idx_learning_session_day_status': <String>['day', 'status'],
    };

void main() {
  group('空库 · 学习五表结构', () {
    late FluxLogDatabase db;

    setUp(() async {
      db = openInMemoryFluxLogDatabase();
      // 触发 onCreate。
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('版本常量 = 14（v4 槽位已被 project_milestone.start_date 占用）', () {
      expect(currentSchemaVersion, 14);
    });

    test('五张表都在，且列 / 类型 / 可空性 / 默认值 / 主键逐列符合 §3.2', () async {
      for (final entry in expectedLearningTableColumns.entries) {
        final actual = await _columnSignatures(db, entry.key);
        expect(actual, entry.value, reason: '表 ${entry.key} 的列定义漂移了');
      }
    });

    test('五张表都**没有**正文列 / 同步列（进度追踪器，不是阅读器）', () async {
      for (final table in expectedLearningTableColumns.keys) {
        final names = await _columnNames(db, table);
        expect(
          names,
          isNot(anyOf(contains('content'), contains('body'))),
          reason: '表 $table 不该有正文列',
        );
        expect(
          names,
          isNot(
            anyOf(
              contains('deleted_at'),
              contains('origin_device_id'),
              contains('rev'),
            ),
          ),
          reason: '表 $table 不该有同步列（本批学习表不进同步白名单）',
        );
      }
    });

    test('具名约束：UNIQUE 与 CHECK 都在', () async {
      final categorySql = await _tableSql(db, 'learning_category');
      expect(categorySql, contains('learning_category_name_unique'));

      final sectionSql = await _tableSql(db, 'learning_section');
      expect(sectionSql, contains('learning_section_minutes_check'));

      final planSql = await _tableSql(db, 'learning_plan');
      expect(planSql, contains('learning_plan_weekday_mask_check'));
      expect(planSql, contains('learning_plan_status_check'));

      final sessionSql = await _tableSql(db, 'learning_session');
      expect(sessionSql, contains('learning_session_status_check'));
      expect(sessionSql, contains('learning_session_slot_unique'));
    });

    test('六个索引都在，且列顺序正确', () async {
      for (final entry in expectedLearningIndexes.entries) {
        expect(
          await _indexColumns(db, entry.key),
          entry.value,
          reason: '索引 ${entry.key} 缺失或列顺序漂移',
        );
      }
    });

    test('四张表都**没有**外键（§3.2 的显式裁决）', () async {
      for (final table in expectedLearningTableColumns.keys) {
        final rows = await db.customSelect('PRAGMA foreign_key_list("$table")').get();
        expect(rows, isEmpty, reason: '表 $table 不该建硬外键');
      }
    });

    test('坏样本：CHECK 与 UNIQUE 真的会拒（约束不止是「没命中」）', () async {
      // minutes > 0
      await expectLater(
        db.customStatement(
          'INSERT INTO learning_section '
          '(id, material_id, title, minutes, sort_order, created_at, updated_at) '
          "VALUES ('s-bad', 'm', '零时长', 0, 1, 1, 1)",
        ),
        throwsA(anything),
      );

      // weekday_mask BETWEEN 1 AND 127
      for (final mask in <int>[0, 128]) {
        await expectLater(
          db.customStatement(
            'INSERT INTO learning_plan '
            '(id, material_id, weekday_mask, daily_minutes, start_day, status, '
            'created_at, updated_at) '
            "VALUES ('p-bad-$mask', 'm', $mask, 30, '2026-01-01', 'active', 1, 1)",
          ),
          throwsA(anything),
          reason: 'weekday_mask = $mask 应被拒绝',
        );
      }

      // status IN (...)
      await expectLater(
        db.customStatement(
          'INSERT INTO learning_plan '
          '(id, material_id, weekday_mask, daily_minutes, start_day, status, '
          'created_at, updated_at) '
          "VALUES ('p-bad-x', 'm', 1, 30, '2026-01-01', 'running', 1, 1)",
        ),
        throwsA(anything),
      );
      await expectLater(
        db.customStatement(
          'INSERT INTO learning_session '
          '(id, plan_id, day, section_id, minutes, sort_order, status, '
          'created_at, updated_at) '
          "VALUES ('ss-bad', 'p', '2026-01-01', 's', 30, 1, 'doing', 1, 1)",
        ),
        throwsA(anything),
      );

      // UNIQUE (plan_id, day, section_id)：幂等物化的硬保证
      await db.customStatement(
        'INSERT INTO learning_plan '
        '(id, material_id, weekday_mask, daily_minutes, start_day, status, '
        'created_at, updated_at) '
        "VALUES ('p-ok', 'm', 127, 30, '2026-01-01', 'active', 1, 1)",
      );
      await db.customStatement(
        'INSERT INTO learning_session '
        '(id, plan_id, day, section_id, minutes, sort_order, status, '
        'created_at, updated_at) '
        "VALUES ('ss-1', 'p-ok', '2026-01-01', 's-1', 30, 1, 'planned', 1, 1)",
      );
      await expectLater(
        db.customStatement(
          'INSERT INTO learning_session '
          '(id, plan_id, day, section_id, minutes, sort_order, status, '
          'created_at, updated_at) '
          "VALUES ('ss-2', 'p-ok', '2026-01-01', 's-1', 30, 2, 'planned', 1, 1)",
        ),
        throwsA(anything),
      );

      // 分类重名
      await db.customStatement(
        'INSERT INTO learning_category '
        '(id, name, sort_order, archived, created_at, updated_at) '
        "VALUES ('c-1', '语言', 0, 0, 1, 1)",
      );
      await expectLater(
        db.customStatement(
          'INSERT INTO learning_category '
          '(id, name, sort_order, archived, created_at, updated_at) '
          "VALUES ('c-2', '语言', 1, 0, 1, 1)",
        ),
        throwsA(anything),
      );
    });
  });

  group('v4 老库 → v6', () {
    test('五张学习表与六个索引补出，既有 18 张表的行与内容一行不动', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_learning_v5');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      // 造一个**真正的 v4 库**：v1 的 14 张 + v2/v3 的四张 + start_date 列。
      await _buildV4Database(file);

      // 升级前：记下旧表的行数与关键内容。
      final raw = sqlite.sqlite3.open(file.path);
      final todoCountBefore = _count(raw, 'todo');
      final goalCountBefore = _count(raw, 'goal');
      final milestoneBefore = raw.select(
        'SELECT id, title, start_date, target_date, note FROM project_milestone',
      );
      expect(todoCountBefore, 1);
      expect(goalCountBefore, 1);
      expect(milestoneBefore, hasLength(1));
      final learningTablesBefore = raw
          .select(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name LIKE 'learning_%'",
          )
          .map((r) => r['name'])
          .toList();
      expect(learningTablesBefore, isEmpty, reason: 'v4 库里不该已经有学习表');
      raw.close();

      // 打开 ⇒ 走 onUpgrade 的 `from < 5 && to >= 5` 分支。
      final upgraded = openFluxLogDatabase(file);
      addTearDown(upgraded.close);

      // 1) 五张表与六个索引补出。
      for (final table in expectedLearningTableColumns.keys) {
        final info = await upgraded
            .customSelect('PRAGMA table_info("$table")')
            .get();
        expect(info, isNotEmpty, reason: '升级后缺表 $table');
      }
      for (final index in expectedLearningIndexes.keys) {
        final found = await upgraded
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index' AND name = ?",
              variables: <Variable<Object>>[Variable<String>(index)],
            )
            .get();
        expect(found, hasLength(1), reason: '升级后缺索引 $index');
      }

      // 2) 旧 18 张表一行不动（行数 + 内容）。
      final tables = await upgraded
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      expect(
        tables,
        hasLength(27),
        reason: 'v5 = 18 张旧表 + 5 张学习表，v10 再加 sync_peer / sync_conflict 2 张，'
            'v14 再加 festival_pref / contact_event 2 张',
      );

      expect(
        (await upgraded.select(upgraded.todo).get()).map((r) => r.title),
        <String>['v4 待办'],
      );
      final goalRows = await upgraded.select(upgraded.goal).get();
      expect(goalRows, hasLength(1));
      expect(goalRows.single.title, 'v4 目标');

      final milestones = await upgraded.select(upgraded.projectMilestone).get();
      expect(milestones, hasLength(1));
      final milestone = milestones.single;
      expect(milestone.id, 'ms-v4');
      expect(milestone.title, 'v4 里程碑');
      // v4 已有列的值必须原样保留（升级只加表，不该动任何既有行）。
      expect(milestone.startDate, '2026-11-01');
      expect(milestone.targetDate, '2026-11-15');
      expect(milestone.note, '原样保留的备注');

      // 3) 版本号落库。
      final userVersion = await upgraded
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(userVersion.data['user_version'], currentSchemaVersion);

      final integrity = await upgraded
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      expect(integrity.data['integrity_check'], 'ok');
    });
  });

  group('重复打开与种子幂等', () {
    test('同一文件库打开三次：表数不变、种子不重复', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_learning_seed');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      Future<(int, int, int, int)> openAndSeed() async {
        final db = openFluxLogDatabase(file);
        await seedLearningModule(db);
        final tables = await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name NOT LIKE 'sqlite_%'",
            )
            .get();
        final categories =
            await db.customSelect('SELECT COUNT(*) AS c FROM learning_category').getSingle();
        final materials =
            await db.customSelect('SELECT COUNT(*) AS c FROM learning_material').getSingle();
        final sections =
            await db.customSelect('SELECT COUNT(*) AS c FROM learning_section').getSingle();
        final result = (
          tables.length,
          categories.data['c']! as int,
          materials.data['c']! as int,
          sections.data['c']! as int,
        );
        await db.close();
        return result;
      }

      final first = await openAndSeed();
      final second = await openAndSeed();
      final third = await openAndSeed();

      expect(
        first,
        (27, 4, 2, 105),
        reason: '首次打开：27 表 + 4 分类 + 2 资料（100小词 + fluxlog必读）+ 105 分片',
      );
      expect(second, first, reason: '第二次打开不应该任何东西翻倍');
      expect(third, first, reason: '第三次打开同理（幂等）');
    });
  });

  group('种子内容', () {
    late FluxLogDatabase db;

    setUp(() async {
      db = openInMemoryFluxLogDatabase();
      await seedLearningModule(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('分类 4 条，首项字面就是「语言」', () async {
      final rows = await db
          .customSelect(
            'SELECT name, sort_order FROM learning_category ORDER BY sort_order, name',
          )
          .get();
      expect(rows.map((r) => r.data['name']).toList(), <String>[
        '语言',
        '诗词文学',
        '管理营销',
        '行动日志',
      ]);
      expect(rows.first.data['name'], '语言');
    });

    test('第一资源：标题 / 源路径 / 归属「语言」/ 总时长 = 1500（切片后不变）', () async {
      final material = await db
          .customSelect(
            'SELECT title, source, category_id, total_minutes FROM learning_material '
            'WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterial100WordsId),
            ],
          )
          .getSingle();
      expect(material.data['title'], '100小词走天下');
      expect(material.data['source'], 'G:/study/100小词走天下·学习文档.md');
      expect(material.data['category_id'], learningSeedCategoryLanguageId);
      expect(material.data['total_minutes'], 1500);
    });

    test('100 个分片：Day 1–50 每 Day 两片、每片 15 分钟、标题带（i/2）', () async {
      final rows = await db
          .customSelect(
            'SELECT title, minutes, sort_order FROM learning_section '
            'WHERE material_id = ? ORDER BY sort_order',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterial100WordsId),
            ],
          )
          .get();
      expect(rows, hasLength(100));

      for (var i = 0; i < rows.length; i++) {
        final day = i ~/ 2 + 1;
        final piece = i % 2 + 1;
        final title = rows[i].data['title']! as String;
        expect(title, startsWith('Day $day｜'), reason: '第 ${i + 1} 片标题不符');
        expect(
          title,
          endsWith('（$piece/2）'),
          reason: '第 ${i + 1} 片标题后缀不符',
        );
        expect(rows[i].data['minutes'], 15);
        expect(rows[i].data['sort_order'], i + 1);
      }

      // Day 30 在源文件里只有音频：标题用文件实际文本，不臆造词条。
      expect(
        rows[58].data['title'],
        'Day 30｜（无课件图片）（1/2）',
      );
      expect(rows.first.data['title'], 'Day 1｜小词 break（1/2）');
      expect(rows.last.data['title'], 'Day 50｜小词 happy（2/2）');
    });

    test('种子 id 固定且与标题一一对应（换机器也一致）', () async {
      final rows = await db
          .customSelect(
            'SELECT id FROM learning_section WHERE material_id = ? '
            'ORDER BY sort_order, id',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterial100WordsId),
            ],
          )
          .get();
      expect(rows.first.data['id'], 'lsec-seed-01#1');
      expect(rows[58].data['id'], 'lsec-seed-30#1');
      expect(rows.last.data['id'], 'lsec-seed-50#2');
      expect(rows.map((r) => r.data['id']).toSet(), hasLength(100));

      // B43：必读资料独立成 5 片，id / 顺序 / 时长逐项固定。
      // 注意这 5 片的 sort_order 也是 1..5，与 100 小词的前 5 片同值，
      // 所以只能按 material_id 过滤后再断言（全局 ORDER BY sort_order
      // 会把两组交错插在一起）。
      final fluxlog = await db
          .customSelect(
            'SELECT id, minutes, sort_order FROM learning_section '
            'WHERE material_id = ? ORDER BY sort_order, id',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterialFluxLogGuideId),
            ],
          )
          .get();
      expect(fluxlog, hasLength(5), reason: 'B43 必读资料必须恰好切成 5 片');
      expect(
        fluxlog.map((r) => r.data['id']).toList(),
        <String>[
          for (var i = 1; i <= 5; i++) '$learningSeedFluxLogSectionIdPrefix$i',
        ],
        reason: '必读分片 id 必须是 lsec-seed-fluxlog-1..5',
      );
      for (var i = 0; i < fluxlog.length; i++) {
        expect(fluxlog[i].data['sort_order'], i + 1, reason: '必读第 ${i + 1} 片 sort_order');
        expect(
          fluxlog[i].data['minutes'],
          learningSeedFluxLogGuideSectionMinutes,
          reason: '必读第 ${i + 1} 片必须 12 分钟',
        );
      }
      expect(
        fluxlog.fold<int>(0, (sum, r) => sum + (r.data['minutes']! as int)),
        learningSeedFluxLogGuideTotalMinutes,
        reason: '必读 5 片合计必须 60 分钟',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // 开库路径自动种入（b32 缺陷的判别性用例）
  // ---------------------------------------------------------------------------
  // 缺陷现场：装机件首次打开用户库后，learning_* 三张表是空的 ——
  // 因为 `seedLearningModule` 只在测试里被显式调用，生产开库路径没接。
  // 下面三条用例**不显式调用** seedLearningModule，只走 `openFluxLogDatabase`：
  // 依次覆盖「新建空库」「已是 v5 但没有种子的旧库」「v4 升级上来」。
  // 未接线时三者的行数都是 0 ⇒ 必红。
  group('开库路径自动种入学习种子', () {
    test('新建空库：打开即 4 分类 / 2 资料 / 105 分片，其它表一行未写', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_seed_fresh');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      final counts = await _openPathLearningCounts(file);
      expect(counts['learning_category'], 4, reason: '首次打开就该有 4 个分类');
      expect(counts['learning_material'], 2, reason: '首次打开就该有 2 份资料');
      expect(counts['learning_section'], 105, reason: '首次打开就该有 105 个分片');
      expect(counts['learning_plan'], 1, reason: '种子含 B43 的「21 天行动日志」计划');
      expect(counts['learning_session'], 0, reason: '种子不含学习会话');

      final db = openFluxLogDatabase(file);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      // 内容判据：标题 / 归属「语言」/ 100 × 15 = 1500 分钟。
      final material = await db
          .customSelect(
            'SELECT title, category_id, total_minutes FROM learning_material '
            'WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterial100WordsId),
            ],
          )
          .getSingle();
      expect(material.data['title'], '100小词走天下');
      expect(material.data['category_id'], learningSeedCategoryLanguageId);
      expect(material.data['total_minutes'], 1500);

      final sections = await db
          .customSelect(
            'SELECT minutes, sort_order FROM learning_section WHERE material_id = ?',
            variables: <Variable<Object>>[
              const Variable<String>(learningSeedMaterial100WordsId),
            ],
          )
          .get();
      expect(sections, hasLength(100));
      expect(
        sections.map((r) => r.data['minutes']).toSet(),
        <Object?>{15},
        reason: '每片必须 15 分钟',
      );
      expect(
        sections.fold<int>(0, (sum, r) => sum + (r.data['minutes']! as int)),
        1500,
        reason: '总计必须 1500 分钟',
      );

      final categoryNames = await db
          .customSelect('SELECT name FROM learning_category ORDER BY sort_order')
          .get();
      expect(categoryNames.first.data['name'], '语言');

      // 其它 22 张表一行都不该被种子写入。
      final otherTables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'learning_%'",
          )
          .get();
      expect(
        otherTables,
        hasLength(22),
        reason: 'v5 = 18 张非学习表，v10 再加 sync_peer / sync_conflict 2 张，'
            'v14 再加 festival_pref / contact_event 2 张',
      );
      for (final row in otherTables) {
        final name = row.data['name']! as String;
        final count = await db
            .customSelect('SELECT COUNT(*) AS c FROM "$name"')
            .getSingle();
        expect(count.data['c'], 0, reason: '表 $name 不该被种子写入');
      }
    });

    test('已是 v5 但学习表为空的旧库：再打开会补种，且不碰其它表', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_seed_v5empty');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      // 造出「schema 已是 v5、学习表存在但空」的库（等价于装机件首次打开
      // 之后没种子的现场），并塞一行非学习表数据当对照组。
      final maker = openFluxLogDatabase(file);
      await maker.customSelect('SELECT 1').get();
      await maker.customStatement('DELETE FROM learning_section');
      await maker.customStatement('DELETE FROM learning_material');
      await maker.customStatement('DELETE FROM learning_category');
      await maker.customStatement(
        'INSERT INTO todo (id, title, created_at, updated_at, origin_device_id) '
        "VALUES ('todo-v5', 'v5 老待办', 1000, 1000, 'dev-test')",
      );
      await maker.close();

      final raw = sqlite.sqlite3.open(file.path);
      expect(
        raw.select('PRAGMA user_version').first['user_version'],
        currentSchemaVersion,
      );
      expect(_count(raw, 'learning_section'), 0, reason: '前提：学习表确实是空的');
      raw.close();

      // 再打开一次：这次必须补种。
      final counts = await _openPathLearningCounts(file);
      expect(counts['learning_category'], 4);
      expect(counts['learning_material'], 2);
      expect(counts['learning_section'], 105);

      final db = openFluxLogDatabase(file);
      addTearDown(db.close);
      final todos = await db.select(db.todo).get();
      expect(todos, hasLength(1), reason: '补种不该动既有待办');
      expect(todos.single.title, 'v5 老待办');
      expect((await db.select(db.learningMaterial).get()), hasLength(2),
          reason: '补种后恰好 2 份资料（100小词 + fluxlog必读）');
      expect(
        (await db.select(db.learningMaterial).get())
            .singleWhere((m) => m.id == learningSeedMaterial100WordsId)
            .title,
        '100小词走天下',
      );
    });

    test('v4 升级到 v5：升级那次打开就完成种入，旧表行与内容原样', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_seed_v4up');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      await _buildV4Database(file);

      final db = openFluxLogDatabase(file);
      addTearDown(db.close);
      // 第一次查询触发 onUpgrade(from < 5) + beforeOpen。
      await db.customSelect('SELECT 1').get();

      expect(await db.customSelect('SELECT COUNT(*) AS c FROM learning_category').getSingle().then((r) => r.data['c']), 4);
      expect(await db.customSelect('SELECT COUNT(*) AS c FROM learning_material').getSingle().then((r) => r.data['c']), 2);
      expect(await db.customSelect('SELECT COUNT(*) AS c FROM learning_section').getSingle().then((r) => r.data['c']), 105);

      final todos = await db.select(db.todo).get();
      expect(todos.map((r) => r.title), <String>['v4 待办']);
      final milestone = (await db.select(db.projectMilestone).get()).single;
      expect(milestone.startDate, '2026-11-01');
      expect(milestone.note, '原样保留的备注');
    });
  });
}

// -----------------------------------------------------------------------------
// 辅助
// -----------------------------------------------------------------------------

/// 列签名：`名|类型|notnull=N|default=X|pk=N`（按 cid 物理顺序）。
Future<List<String>> _columnSignatures(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect('PRAGMA table_info("$table")').get();
  return rows
      .map(
        (r) =>
            '${r.data['name']}|${r.data['type']}'
            '|notnull=${r.data['notnull']}'
            '|default=${r.data['dflt_value']}'
            '|pk=${r.data['pk']}',
      )
      .toList();
}

Future<List<String>> _columnNames(FluxLogDatabase db, String table) async {
  final rows = await db.customSelect('PRAGMA table_info("$table")').get();
  return rows.map((r) => r.data['name']! as String).toList();
}

Future<String> _tableSql(FluxLogDatabase db, String table) async {
  final row = await db
      .customSelect(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: <Variable<Object>>[Variable<String>(table)],
      )
      .getSingle();
  return row.data['sql']! as String;
}

Future<List<String>> _indexColumns(FluxLogDatabase db, String name) async {
  final rows = await db.customSelect('PRAGMA index_info("$name")').get();
  return rows.map((r) => r.data['name']! as String).toList();
}

/// 只用**生产开库路径**（[openFluxLogDatabase]）打开文件库，读学习五表行数后关闭。
///
/// 不显式调用 `seedLearningModule` —— 这正是判别「种子是否已接进开库路径」的关键。
Future<Map<String, int>> _openPathLearningCounts(File file) async {
  final db = openFluxLogDatabase(file);
  try {
    // 第一次查询触发 onCreate / onUpgrade 与 beforeOpen。
    await db.customSelect('SELECT 1').get();
    final result = <String, int>{};
    for (final table in <String>[
      'learning_category',
      'learning_material',
      'learning_section',
      'learning_plan',
      'learning_session',
    ]) {
      final row = await db
          .customSelect('SELECT COUNT(*) AS c FROM "$table"')
          .getSingle();
      result[table] = row.data['c']! as int;
    }
    return result;
  } finally {
    await db.close();
  }
}

int _count(sqlite.Database db, String table) =>
    db.select('SELECT COUNT(*) AS c FROM "$table"').first['c']! as int;

/// 造一个真正的 v4 库：schema_v1.sql + v2/v3 实体 + start_date 列，user_version = 4。
Future<void> _buildV4Database(File file) async {
  // v2 / v3 实体的 CREATE 语句从 drift 建出来的库里抄（不手抄 DDL 文本）。
  final source = openInMemoryFluxLogDatabase();
  await source.customSelect('SELECT 1').get();
  final extraSql = <String>[];
  for (final name in <String>[
    'recurring_task',
    'recurring_occurrence',
    'idx_recurring_task_active',
    'idx_recurring_task_updated_at',
    'idx_recurring_occurrence_date',
    'idx_recurring_occurrence_updated_at',
    'goal',
    'goal_link',
    'idx_goal_kind_period',
    'idx_goal_parent',
    'idx_goal_domain',
    'idx_goal_link_goal',
    'idx_goal_link_target',
  ]) {
    final row = await source
        .customSelect(
          "SELECT sql FROM sqlite_master WHERE name = ? AND sql IS NOT NULL",
          variables: <Variable<Object>>[Variable<String>(name)],
        )
        .getSingle();
    extraSql.add(row.data['sql']! as String);
  }
  await source.close();

  final raw = sqlite.sqlite3.open(file.path);
  for (final statement in splitSqlStatements(readSchemaV1Sql())) {
    raw.execute(statement);
  }
  for (final statement in extraSql) {
    raw.execute(statement);
  }
  // v4 的增量列。
  raw.execute('ALTER TABLE project_milestone ADD COLUMN start_date TEXT');

  raw.execute(
    "INSERT INTO todo (id, title, created_at, updated_at, origin_device_id) "
    "VALUES ('todo-v4', 'v4 待办', 1000, 1000, 'dev-test')",
  );
  raw.execute(
    "INSERT INTO goal (id, title, kind, created_at, updated_at, "
    "origin_device_id) "
    "VALUES ('goal-v4', 'v4 目标', 'yearly', 1000, 1000, 'dev-test')",
  );
  raw.execute(
    "INSERT INTO project (id, name, created_at, updated_at, origin_device_id) "
    "VALUES ('proj-v4', 'v4 项目', 1000, 1000, 'dev-test')",
  );
  raw.execute(
    "INSERT INTO project_milestone "
    "(id, project_id, title, target_date, note, start_date, created_at, "
    "updated_at, origin_device_id) "
    "VALUES ('ms-v4', 'proj-v4', 'v4 里程碑', '2026-11-15', '原样保留的备注', "
    "'2026-11-01', 1000, 1000, 'dev-test')",
  );
  raw.execute('PRAGMA user_version = 4');
  raw.close();
}