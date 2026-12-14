// =============================================================================
// core_db · schema v7「分节按 15 分钟分片」门禁（B35 · W1）
// =============================================================================
// 契约：docs/b35-plan.md §3.1 —— schema v6 → v7 **只改行内容**：
//   · 分节按 15 分钟切成片（片 id = `<原 id>#<i>`，片标题 = `<原标题>（i/N）`，
//     末片时长 = `minutes - (N-1) * 15`）；
//   · 指向原分节的日程拆成 N 条（`status` / `completed_at` / `created_at` /
//     `updated_at` 原样继承），删掉原行；
//   · 拆完后受影响的 (plan_id, day) 组重排 `sort_order` 为 0,1,2…；
//   · `learning_material.total_minutes` **不变**；
//   · **不加表、不加列**（表数仍 23）、不重建表。
//
// 判据（先红后绿）：
//   红 = v6 旧库升级后仍有 `minutes > 15` 的分节行，或历史 done 日程丢失；
//   绿 = 片行齐（种子 100 片 / 全部 15 分钟 / 末片余数合法）/ 总分钟 = 1500 /
//        历史 done 不丢（done 分钟数与完成时刻原样）/ `user_version` = 7 /
//        重复开库行数不变 / **新建库与升级库的种子行逐字一致**。
//
// 夹具口径：**真正的 v6 库** —— drift 按当前 schema 建库（v7 不改表结构，
// 所以库结构与 v6 逐字相同），再把学习表换回 v6 形态的行（50 个源分节
// × 30 分钟、id = `lsec-seed-NN`）、塞入计划与日程、把 `PRAGMA user_version`
// 写成 6。夹具前提（升级前 50 行 × 30 分钟）在用例里显式断言 ——
// 没有这条断言，夹具造错了也会假绿。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

/// 种子资料 id。
const String seedMaterialId = 'lmat-seed-100words';

/// 夹具里的第二个资料（用来验证「末片余数」：20 分钟 ⇒ 15 + 5）。
const String customMaterialId = 'lmat-custom-v6';

/// 夹具里的计划 id。
const String planId = 'lplan-v6';

/// 种子行的固定时刻（与 `learningSeedTimestamp` 同值）。
const int seedTs = 1764288000000;

void main() {
  group('切分函数（纯函数 · 唯一真源）', () {
    test('30 分钟 ⇒ 2 片，各 15 分钟，id = `<id>#<i>`，标题带（i/N）', () {
      final pieces = splitLearningSection('lsec-seed-01', 'Day 1｜小词 break', 30);
      expect(pieces, hasLength(2));
      expect(pieces[0].id, 'lsec-seed-01#1');
      expect(pieces[1].id, 'lsec-seed-01#2');
      expect(pieces[0].minutes, 15);
      expect(pieces[1].minutes, 15);
      expect(pieces[0].title, 'Day 1｜小词 break（1/2）');
      expect(pieces[1].title, 'Day 1｜小词 break（2/2）');
    });

    test('45 分钟 ⇒ 3 片（15 / 15 / 15）', () {
      final pieces = splitLearningSection('x', '长节', 45);
      expect(pieces.map((p) => p.minutes).toList(), <int>[15, 15, 15]);
      expect(pieces.map((p) => p.id).toList(), <String>['x#1', 'x#2', 'x#3']);
      expect(pieces.map((p) => p.title).toList(), <String>[
        '长节（1/3）',
        '长节（2/3）',
        '长节（3/3）',
      ]);
    });

    test('20 分钟 ⇒ 15 + 5（末片是余数）', () {
      final pieces = splitLearningSection('y', '零头节', 20);
      expect(pieces, hasLength(2));
      expect(pieces[0].minutes, 15);
      expect(pieces[1].minutes, 5);
      expect(pieces[1].title, '零头节（2/2）');
    });

    test('15 分钟 ⇒ 1 片，标题逐字不变', () {
      final pieces = splitLearningSection('z', '刚好一节', 15);
      expect(pieces, hasLength(1));
      expect(pieces[0].id, 'z#1');
      expect(pieces[0].title, '刚好一节');
      expect(pieces[0].minutes, 15);
    });

    test('16 分钟 ⇒ 15 + 1', () {
      final pieces = splitLearningSection('w', '多一分钟', 16);
      expect(pieces.map((p) => p.minutes).toList(), <int>[15, 1]);
    });

    test('id 已含 # ⇒ 幂等：原样返回一片，不重复拆', () {
      final pieces = splitLearningSection('lsec-seed-01#1', 'Day 1｜小词 break（1/2）', 15);
      expect(pieces, hasLength(1));
      expect(pieces[0].id, 'lsec-seed-01#1');
      expect(pieces[0].title, 'Day 1｜小词 break（1/2）');
      expect(pieces[0].minutes, 15);
    });

    test('minutes 之和恒等于原时长（切分不丢分钟）', () {
      for (final minutes in <int>[1, 5, 15, 16, 20, 30, 45, 60, 75]) {
        final pieces = splitLearningSection('m', '节', minutes);
        expect(
          pieces.fold<int>(0, (sum, p) => sum + p.minutes),
          minutes,
          reason: '$minutes 分钟切开后总分钟必须不变',
        );
        expect(pieces.every((p) => p.minutes <= 15), isTrue, reason: '$minutes 分钟的片都不得超 15');
      }
    });

    test('unit <= 0 抛 ArgumentError（片数算不出来）', () {
      expect(() => splitLearningSection('a', 'b', 30, 0), throwsArgumentError);
    });
  });

  group('新建库（onCreate）种子按 15 分钟片插入', () {
    test('currentSchemaVersion = 12', () {
      expect(currentSchemaVersion, 12);
    });

    test('空库开三次：100 小词 100 片 / 必读 5 片、全表 105、user_version = 12', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_b35_v7_fresh');
      addTearDown(() => _deleteTempDir(dir));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      for (var i = 0; i < 3; i++) {
        final db = openFluxLogDatabase(file);
        await db.customSelect('SELECT 1').get();

        final total = await db
            .customSelect('SELECT COUNT(*) AS c FROM learning_section')
            .getSingle();
        expect(total.data['c'], 105, reason: '第 ${i + 1} 次打开后分节总行数漂移');

        final sections = await db
            .customSelect(
              'SELECT id, title, minutes, sort_order FROM learning_section '
              'WHERE material_id = ? ORDER BY sort_order, id',
              variables: <Variable<Object>>[
                const Variable<String>(seedMaterialId),
              ],
            )
            .get();
        expect(sections, hasLength(100), reason: '第 ${i + 1} 次打开后 100 小词分片数漂移');
        expect(
          sections.map((r) => r.data['minutes']).toSet(),
          <Object?>{15},
          reason: '第 ${i + 1} 次打开后 100 小词出现非 15 分钟的分节',
        );
        expect(
          sections.fold<int>(0, (sum, r) => sum + (r.data['minutes']! as int)),
          1500,
          reason: '第 ${i + 1} 次打开后 100 小词总分钟漂移',
        );

        // B43 必读资料：5 片、每片 12 分钟、合计 60。
        final guide = await db
            .customSelect(
              'SELECT id, minutes FROM learning_section '
              'WHERE material_id = ? ORDER BY sort_order, id',
              variables: <Variable<Object>>[
                const Variable<String>(learningSeedMaterialFluxLogGuideId),
              ],
            )
            .get();
        expect(guide, hasLength(5), reason: '第 ${i + 1} 次打开后必读分片数漂移');
        expect(
          guide.map((r) => r.data['minutes']).toSet(),
          <Object?>{learningSeedFluxLogGuideSectionMinutes},
          reason: '第 ${i + 1} 次打开后必读分节不是 12 分钟',
        );
        expect(
          guide.fold<int>(0, (sum, r) => sum + (r.data['minutes']! as int)),
          learningSeedFluxLogGuideTotalMinutes,
          reason: '第 ${i + 1} 次打开后必读总分钟漂移',
        );

        final userVersion = await db
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(userVersion.data['user_version'], 12);

        await db.close();
      }
    });

    test('片 id / 标题逐字正确（`lsec-seed-NN#i` + `Day N｜…（i/2）`）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      await seedLearningModule(db);

      final rows = await db
          .customSelect(
            'SELECT id, title, minutes, sort_order FROM learning_section '
            'WHERE material_id = ? ORDER BY sort_order, id',
            variables: <Variable<Object>>[
              const Variable<String>(seedMaterialId),
            ],
          )
          .get();
      expect(rows, hasLength(100));

      // 第 1 天（sort_order 1、2）。
      expect(rows[0].data['id'], 'lsec-seed-01#1');
      expect(rows[0].data['title'], 'Day 1｜小词 break（1/2）');
      expect(rows[0].data['minutes'], 15);
      expect(rows[0].data['sort_order'], 1);
      expect(rows[1].data['id'], 'lsec-seed-01#2');
      expect(rows[1].data['title'], 'Day 1｜小词 break（2/2）');
      expect(rows[1].data['sort_order'], 2);

      // 最后一天（sort_order 99、100）。
      expect(rows[98].data['id'], 'lsec-seed-50#1');
      expect(rows[98].data['title'], 'Day 50｜小词 happy（1/2）');
      expect(rows[98].data['sort_order'], 99);
      expect(rows[99].data['id'], 'lsec-seed-50#2');
      expect(rows[99].data['sort_order'], 100);

      // Day 30 在源文件里只有音频：标题用文件实际文本，不臆造词条。
      expect(rows[58].data['title'], 'Day 30｜（无课件图片）（1/2）');

      // 资料总时长不变。
      final material = await db
          .customSelect(
            'SELECT total_minutes FROM learning_material WHERE id = ?',
            variables: <Variable<Object>>[
              const Variable<String>(seedMaterialId),
            ],
          )
          .getSingle();
      expect(material.data['total_minutes'], 1500);
    });

    test('表数仍是 25；learning_section 列数不变（v7 不加表不加列）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      expect(tables, hasLength(25));

      final columns = await db
          .customSelect('PRAGMA table_info(learning_section)')
          .get();
      expect(columns, hasLength(7));
    });
  });

  group('v6 老库 → v7（升级路径）', () {
    test('夹具前提：升级前确实是 v6 形态（50 × 30 分钟、日程指向源分节）', () async {
      final file = await _buildV6Fixture();

      final before = await _readSections(file);
      final seedBefore = before
          .where((r) => r['material_id'] == seedMaterialId)
          .toList();
      expect(seedBefore, hasLength(50), reason: '夹具前提：v6 是 50 个源分节');
      expect(
        seedBefore.map((r) => r['minutes']).toSet(),
        <Object?>{30},
        reason: '夹具前提：v6 的分节是 30 分钟（> 15 ⇒ 正是红态）',
      );
      expect(seedBefore.first['id'], 'lsec-seed-01');

      final sessionsBefore = await _readSessions(file);
      expect(sessionsBefore, hasLength(3));
      expect(
        sessionsBefore.where((r) => r['status'] == 'done').length,
        2,
        reason: '夹具前提：历史 done 日程 2 条',
      );
    });

    test('升级后：片行齐（全部 ≤ 15 分钟）、片 id / 标题逐字正确、总分钟 = 1500', () async {
      final file = await _buildV6Fixture();

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final rows = await db
          .customSelect(
            'SELECT id, title, minutes, sort_order FROM learning_section '
            'ORDER BY material_id, sort_order, id',
          )
          .get();

      // 种子资料：50 源分节 ⇒ 100 片。
      final seedRows = rows
          .where((r) => r.data['id']!.toString().startsWith('lsec-seed-'))
          .toList();
      expect(seedRows, hasLength(100));
      expect(
        seedRows.where((r) => (r.data['minutes']! as int) > 15).isEmpty,
        isTrue,
        reason: '红态判据：升级后不许再有 minutes > 15 的分节',
      );
      expect(
        seedRows.map((r) => r.data['minutes']).toSet(),
        <Object?>{15},
      );
      expect(
        seedRows.fold<int>(0, (sum, r) => sum + (r.data['minutes']! as int)),
        1500,
        reason: '片分钟之和必须等于原分钟（1500）',
      );
      expect(seedRows.first.data['id'], 'lsec-seed-01#1');
      expect(seedRows.first.data['title'], 'Day 1｜小词 break（1/2）');
      expect(seedRows.first.data['sort_order'], 1);
      expect(seedRows.last.data['id'], 'lsec-seed-50#2');
      expect(seedRows.last.data['sort_order'], 100);

      // 末片余数合法：20 分钟 ⇒ 15 + 5；45 分钟 ⇒ 15 / 15 / 15。
      final customRows = rows
          .where((r) => r.data['id']!.toString().startsWith('lsec-custom-'))
          .toList();
      expect(customRows, hasLength(5));
      expect(
        customRows.map((r) => r.data['minutes']).toList(),
        <int>[15, 5, 15, 15, 15],
      );
      expect(customRows.first.data['id'], 'lsec-custom-a#1');
      expect(customRows.first.data['title'], '零头节（1/2）');
      expect(customRows[1].data['title'], '零头节（2/2）');
      expect(customRows[2].data['title'], '长节（1/3）');

      // 资料总时长不变。
      final material = await db
          .customSelect('SELECT total_minutes FROM learning_material WHERE id = ?',
              variables: <Variable<Object>>[const Variable<String>(seedMaterialId)])
          .getSingle();
      expect(material.data['total_minutes'], 1500);
    });

    test('升级后：历史 done 日程不丢（状态 / 完成时刻原样，done 分钟数不变）', () async {
      final file = await _buildV6Fixture();
      final before = await _readSessions(file);
      final beforeDoneMinutes = before
          .where((r) => r['status'] == 'done')
          .fold<int>(0, (sum, r) => sum + (r['minutes']! as int));

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final after = await _readSessions(file);

      // 红态判据的另一半：done 条数不许减少。
      final doneAfter = after.where((r) => r['status'] == 'done').toList();
      expect(
        doneAfter.length,
        greaterThanOrEqualTo(2),
        reason: '历史 done 日程不许减少',
      );
      // 真正的「进度不丢」判据：done 分钟数原样（每条 done 拆成 2 条 15 分钟）。
      expect(
        doneAfter.fold<int>(0, (sum, r) => sum + (r['minutes']! as int)),
        beforeDoneMinutes,
        reason: 'done 分钟数必须原样（60 分钟）',
      );
      expect(beforeDoneMinutes, 60);

      // 完成时刻原样继承。
      final doneIds = doneAfter.map((r) => r['section_id']! as String).toSet();
      expect(
        doneIds,
        <String>{
          'lsec-seed-01#1',
          'lsec-seed-01#2',
          'lsec-seed-03#1',
          'lsec-seed-03#2',
        },
        reason: 'done 的日程必须指向拆出来的片',
      );
      final completed = doneAfter.map((r) => r['completed_at']).toSet();
      expect(completed, <Object?>{1765000000000, 1765100000000});

      // planned 的日程也拆成 2 条，状态与完成时刻（NULL）原样。
      final planned = after.where((r) => r['status'] == 'planned').toList();
      expect(planned, hasLength(2));
      expect(
        planned.map((r) => r['section_id']).toSet(),
        <String>{'lsec-seed-02#1', 'lsec-seed-02#2'},
      );
      expect(planned.every((r) => r['completed_at'] == null), isTrue);

      // 原行必须被删掉（不留指向已删分节的悬空日程）。
      expect(
        after.map((r) => r['section_id']).toSet().intersection(<String>{
          'lsec-seed-01',
          'lsec-seed-02',
          'lsec-seed-03',
        }).isEmpty,
        isTrue,
        reason: '原分节 id 的日程必须被拆掉',
      );
    });

    test('升级后：受影响的 (plan_id, day) 组 sort_order 重排为 0,1,2…', () async {
      final file = await _buildV6Fixture();

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final rows = await db
          .customSelect(
            'SELECT id, day, section_id, sort_order FROM learning_session '
            'ORDER BY plan_id, day, sort_order, id',
          )
          .get();

      final day1 = rows.where((r) => r.data['day'] == '2026-11-02').toList();
      expect(day1, hasLength(4));
      expect(
        day1.map((r) => r.data['sort_order']).toList(),
        <int>[0, 1, 2, 3],
        reason: '拆分会撞序号 ⇒ 必须重排为连续序号',
      );
      expect(
        day1.map((r) => r.data['section_id']).toList(),
        <String>[
          'lsec-seed-01#1',
          'lsec-seed-01#2',
          'lsec-seed-02#1',
          'lsec-seed-02#2',
        ],
        reason: '原相对顺序必须保留',
      );

      final day2 = rows.where((r) => r.data['day'] == '2026-11-03').toList();
      expect(day2, hasLength(2));
      expect(day2.map((r) => r.data['sort_order']).toList(), <int>[0, 1]);
    });

    test('升级后：user_version = 12；表数仍是 25', () async {
      final file = await _buildV6Fixture();

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final userVersion = await db
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(userVersion.data['user_version'], 12);

      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      expect(tables, hasLength(25));

      final integrity = await db
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      expect(integrity.data['integrity_check'], 'ok');
    });

    test('升级后：新建库与升级库的种子分节行**逐字一致**', () async {
      // 新建库（onCreate + 种子）。
      final freshDir = Directory.systemTemp.createTempSync('fluxlog_b35_v7_cmp');
      addTearDown(() => _deleteTempDir(freshDir));
      final freshFile =
          File('${freshDir.path}${Platform.pathSeparator}fluxlog.db');
      final freshDb = openFluxLogDatabase(freshFile);
      await freshDb.customSelect('SELECT 1').get();
      final freshRows = await freshDb
          .customSelect(
            'SELECT id, material_id, title, minutes, sort_order, created_at, '
            'updated_at FROM learning_section WHERE material_id = ? '
            'ORDER BY sort_order, id',
            variables: <Variable<Object>>[
              const Variable<String>(seedMaterialId),
            ],
          )
          .get();
      await freshDb.close();

      // 升级库（v6 → v7）。
      final upgradedFile = await _buildV6Fixture();
      final upgradedDb = FluxLogDatabase(NativeDatabase(upgradedFile));
      await upgradedDb.customSelect('SELECT 1').get();
      final upgradedRows = await upgradedDb
          .customSelect(
            'SELECT id, material_id, title, minutes, sort_order, created_at, '
            'updated_at FROM learning_section WHERE material_id = ? '
            'ORDER BY sort_order, id',
            variables: <Variable<Object>>[const Variable<String>(seedMaterialId)],
          )
          .get();
      await upgradedDb.close();

      expect(upgradedRows, hasLength(100));
      expect(
        _rowTuples(upgradedRows.map((r) => r.data)),
        _rowTuples(freshRows.map((r) => r.data)),
        reason: '新库与升级库的种子分节行必须逐字一致（id/标题/分钟/顺序/时刻）',
      );
    });
  });

  group('重复打开（幂等）', () {
    test('升级后的库再开两次：分节 / 日程行数与内容不变', () async {
      final file = await _buildV6Fixture();

      final first = await _openAndCount(file);
      final second = await _openAndCount(file);
      final third = await _openAndCount(file);

      expect(first.sections, 110, reason: '种子 100 片 + 必读 5 片 + 自建资料 5 片');
      expect(second.sections, first.sections);
      expect(third.sections, first.sections);
      expect(second.sessions, first.sessions);
      expect(third.sessions, first.sessions);
      expect(second.userVersion, 12);
      expect(second.doneMinutes, first.doneMinutes);
      expect(second.sectionMinutes, first.sectionMinutes);
    });
  });
}

// -----------------------------------------------------------------------------
// 辅助
// -----------------------------------------------------------------------------

/// 一次开库的计数快照。
class _Counts {
  _Counts({
    required this.sections,
    required this.sessions,
    required this.doneMinutes,
    required this.sectionMinutes,
    required this.userVersion,
  });

  final int sections;
  final int sessions;
  final int doneMinutes;
  final int sectionMinutes;
  final int userVersion;
}

/// 用**生产开库路径**打开一次并读计数（走迁移 + 种子）。
Future<_Counts> _openAndCount(File file) async {
  final db = openFluxLogDatabase(file);
  try {
    await db.customSelect('SELECT 1').get();
    final sections = await db
        .customSelect(
          'SELECT COUNT(*) AS c, '
          'COALESCE(SUM(minutes), 0) AS m FROM learning_section',
        )
        .getSingle();
    final sessions = await db
        .customSelect(
          "SELECT COUNT(*) AS c, "
          "COALESCE(SUM(CASE WHEN status = 'done' THEN minutes ELSE 0 END), 0) AS d "
          'FROM learning_session',
        )
        .getSingle();
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    return _Counts(
      sections: sections.data['c']! as int,
      sessions: sessions.data['c']! as int,
      doneMinutes: sessions.data['d']! as int,
      sectionMinutes: sections.data['m']! as int,
      userVersion: version.data['user_version']! as int,
    );
  } finally {
    await db.close();
  }
}

/// 读一张表的全行（`Map` 列表）。
Future<List<Map<String, Object?>>> _readSections(File file) async {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    return raw
        .select('SELECT * FROM learning_section ORDER BY sort_order, id')
        .map((r) => Map<String, Object?>.from(r))
        .toList();
  } finally {
    raw.close();
  }
}

/// 读一张表的全行（`Map` 列表）。
Future<List<Map<String, Object?>>> _readSessions(File file) async {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    return raw
        .select('SELECT * FROM learning_session ORDER BY plan_id, day, sort_order, id')
        .map((r) => Map<String, Object?>.from(r))
        .toList();
  } finally {
    raw.close();
  }
}

/// 把查询结果拍成可比对的元组列表。
List<List<Object?>> _rowTuples(Iterable<Map<String, Object?>> rows) => rows
    .map(
      (data) => <Object?>[
        data['id'],
        data['material_id'],
        data['title'],
        data['minutes'],
        data['sort_order'],
        data['created_at'],
        data['updated_at'],
      ],
    )
    .toList();

/// 造一个**真正的 v6 库**（夹具）。
///
/// 步骤：
///   1. drift 按**当前** schema 建库（v7 不改表结构 ⇒ 结构与 v6 逐字相同）；
///   2. 把学习表换回 v6 形态的行（50 个源分节 × 30 分钟 + 计划 + 3 条日程
///      + 第二个资料的两个分节：20 分钟 / 45 分钟）；
///   3. `PRAGMA user_version = 6`。
Future<File> _buildV6Fixture() async {
  final dir = Directory.systemTemp.createTempSync('fluxlog_b35_v6');
  addTearDown(() => _deleteTempDir(dir));
  final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final raw = sqlite.sqlite3.open(file.path);
  raw.execute('DELETE FROM learning_session');
  raw.execute('DELETE FROM learning_plan');
  raw.execute('DELETE FROM learning_section');
  raw.execute('DELETE FROM learning_material');
  raw.execute('DELETE FROM learning_category');

  raw.execute(
    'INSERT INTO learning_category '
    '(id, name, sort_order, archived, created_at, updated_at) '
    "VALUES ('lcat-seed-language', '语言', 0, 0, $seedTs, $seedTs)",
  );
  raw.execute(
    'INSERT INTO learning_material (id, category_id, title, source, summary, '
    'total_minutes, archived, sort_order, created_at, updated_at, source_url) '
    "VALUES ('$seedMaterialId', 'lcat-seed-language', '100小词走天下', "
    "'G:/study/100小词走天下·学习文档.md', NULL, 1500, 0, 0, $seedTs, $seedTs, "
    "'https://www.aiec.fun/fluxlog/study/语言/100小词走天下·学习文档.md')",
  );
  raw.execute(
    'INSERT INTO learning_material (id, category_id, title, source, summary, '
    'total_minutes, archived, sort_order, created_at, updated_at, source_url) '
    "VALUES ('$customMaterialId', 'lcat-seed-language', '自建资料', NULL, NULL, "
    '65, 0, 3, $seedTs, $seedTs, NULL)',
  );

  // v6 形态：50 个源分节 × 30 分钟。
  for (final section in learningSeedSections) {
    raw.execute(
      'INSERT INTO learning_section (id, material_id, title, minutes, '
      'sort_order, created_at, updated_at) '
      "VALUES ('${learningSeedSectionId(section.day)}', '$seedMaterialId', "
      "'${_escape(section.title)}', 30, ${section.day}, $seedTs, $seedTs)",
    );
  }
  // 末片余数样本：20 分钟（⇒ 15 + 5）与 45 分钟（⇒ 15 / 15 / 15）。
  raw.execute(
    'INSERT INTO learning_section (id, material_id, title, minutes, sort_order, '
    'created_at, updated_at) '
    "VALUES ('lsec-custom-a', '$customMaterialId', '零头节', 20, 0, $seedTs, $seedTs)",
  );
  raw.execute(
    'INSERT INTO learning_section (id, material_id, title, minutes, sort_order, '
    'created_at, updated_at) '
    "VALUES ('lsec-custom-b', '$customMaterialId', '长节', 45, 1, $seedTs, $seedTs)",
  );

  raw.execute(
    'INSERT INTO learning_plan (id, material_id, weekday_mask, daily_minutes, '
    'start_day, status, created_at, updated_at) '
    "VALUES ('$planId', '$seedMaterialId', 127, 30, '2026-11-02', 'active', "
    '$seedTs, $seedTs)',
  );

  // 历史日程：2 条 done + 1 条 planned，都指向 v6 的源分节。
  raw.execute(
    'INSERT INTO learning_session (id, plan_id, day, section_id, minutes, '
    'sort_order, status, completed_at, created_at, updated_at) '
    "VALUES ('lsess-v6-1', '$planId', '2026-11-02', 'lsec-seed-01', 30, 0, "
    "'done', 1765000000000, $seedTs, 1765000000000)",
  );
  raw.execute(
    'INSERT INTO learning_session (id, plan_id, day, section_id, minutes, '
    'sort_order, status, completed_at, created_at, updated_at) '
    "VALUES ('lsess-v6-2', '$planId', '2026-11-02', 'lsec-seed-02', 30, 1, "
    "'planned', NULL, $seedTs, $seedTs)",
  );
  raw.execute(
    'INSERT INTO learning_session (id, plan_id, day, section_id, minutes, '
    'sort_order, status, completed_at, created_at, updated_at) '
    "VALUES ('lsess-v6-3', '$planId', '2026-11-03', 'lsec-seed-03', 30, 0, "
    "'done', 1765100000000, $seedTs, 1765100000000)",
  );

  raw.execute('PRAGMA user_version = 6');
  raw.close();
  return file;
}

/// SQL 字符串转义（单引号加倍）。
String _escape(String value) => value.replaceAll("'", "''");

/// 删临时目录（句柄未释放时忽略 —— 临时目录在系统临时区，不影响判据）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}
