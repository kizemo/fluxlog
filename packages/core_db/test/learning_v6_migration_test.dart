// =============================================================================
// core_db · schema v6 学习资料元数据迁移门禁（B34 · W1）
// =============================================================================
// 契约：docs/b34-plan.md §3 —— schema v5 → v6 **只给 `learning_material` 加 4 列**
// （favorite / source_url / downloaded_path / downloaded_at），**不加表**（表数仍 23），
// 不改 v5 既有列、不重建表、不丢既有行。
//
// 判据（先红后绿）：
//   红 = v5 夹具升级后 `PRAGMA table_info(learning_material)` 里查不到新列，
//        或种子行 `source_url` 为空；
//   绿 = 新列齐全（逐列名 + 类型 + 可空 + 默认值） + 种子 URL 逐字正确 +
//        重复打开两次结构与行数不变 + v5 老库升级后既有行内容不变。
//
// 夹具口径：**真正的 v5 库** —— 让 drift 按当前 schema 建库，再把 v6 的 4 列
// DROP 掉并把 `PRAGMA user_version` 写成 5（与 migration_test.dart 里
// 「v3 → v4」夹具同款）。这样同一份夹具代码在 v5 盘面与 v6 盘面造出来的
// 都是真 v5 库，红阶段不会因为「夹具造不出来」而假红。
// =============================================================================

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

/// v5 时代 `learning_material` 的 10 个既有列（逐列签名 = 「不许动」的基线）。
const List<String> v5MaterialColumnSignatures = <String>[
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
];

/// v6 新增的 4 列（逐列签名：名 | 类型 | 可空 | 默认值 | 主键）。
const List<String> v6MaterialColumnSignatures = <String>[
  'favorite|INTEGER|notnull=1|default=0|pk=0',
  'source_url|TEXT|notnull=0|default=null|pk=0',
  'downloaded_path|TEXT|notnull=0|default=null|pk=0',
  'downloaded_at|INTEGER|notnull=0|default=null|pk=0',
];

/// v6 新增列的**列名**（夹具退回 v5 时按名 DROP；顺序即迁移加列顺序）。
const List<String> v6MaterialColumnNames = <String>[
  'favorite',
  'source_url',
  'downloaded_path',
  'downloaded_at',
];

/// 种子资料的下载地址（逐字；中文路径**不预编码** —— 客户端用 `Uri.parse` 自己编码）。
const String expectedSeedSourceUrl =
    'https://www.aiec.fun/fluxlog/study/语言/100小词走天下·学习文档.md';

/// v5 夹具里的**种子**资料 id。
const String seedMaterialId = 'lmat-seed-100words';

/// v5 夹具里**非种子**的资料 id（「既有行内容不变」的证人）。
const String customMaterialId = 'lmat-custom-v5';

/// v5 夹具里学习分类「语言」的 id（与种子一致）。
const String languageCategoryId = 'lcat-seed-language';

void main() {
  group('schema v6 · 版本与列定义', () {
    test('currentSchemaVersion = 14', () {
      expect(currentSchemaVersion, 14);
    });

    test('空库：learning_material = v5 的 10 列 + v6 新增的 4 列（逐列签名）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final signatures = await _signatures(db, 'learning_material');
      expect(
        signatures.length,
        14,
        reason: 'v6 只加 4 列，learning_material 应是 10 + 4 = 14 列',
      );
      expect(
        signatures.sublist(0, 10),
        v5MaterialColumnSignatures,
        reason: 'v5 的 10 个既有列不许动（顺序也不许动）',
      );
      expect(
        signatures.sublist(10),
        v6MaterialColumnSignatures,
        reason: 'v6 新增的 4 列：名 / 类型 / 可空 / 默认值必须逐字符合契约',
      );
    });

    test('空库：表数仍是 27（v6 只加列，不加表）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      expect(tables, hasLength(27));
    });

    test('坏样本：favorite 真的是 NOT NULL（显式写 NULL 必须被拒）', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      await expectLater(
        db.customStatement(
          'INSERT INTO learning_material '
          '(id, category_id, title, favorite, created_at, updated_at) '
          "VALUES ('lmat-bad-null', 'c', '收藏写空', NULL, 1, 1)",
        ),
        throwsA(anything),
        reason: 'favorite 是 NOT NULL DEFAULT 0，写 NULL 必须被数据库拒绝',
      );
    });

    test('默认列：favorite = 0，其余三列 = NULL', () async {
      final db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      await db.customStatement(
        'INSERT INTO learning_material '
        '(id, category_id, title, created_at, updated_at) '
        "VALUES ('lmat-defaults', 'c', '默认值样本', 1, 1)",
      );
      final row = await db
          .customSelect(
            'SELECT favorite, source_url, downloaded_path, downloaded_at '
            "FROM learning_material WHERE id = 'lmat-defaults'",
          )
          .getSingle();
      expect(row.data['favorite'], 0);
      expect(row.data['source_url'], isNull);
      expect(row.data['downloaded_path'], isNull);
      expect(row.data['downloaded_at'], isNull);
    });
  });

  group('v5 老库 → v6（纯迁移，不种种子）', () {
    test('加 4 列；v5 既有行内容与行数一字不动；版本号落 6', () async {
      final file = await _buildV5Fixture();

      // 升级前：v5 的 10 列签名 + 两行既有数据。
      final before = _rawSnapshot(file);
      expect(
        before.signatures,
        v5MaterialColumnSignatures,
        reason: '夹具前提：这必须是一个真 v5 库（没有 v6 的 4 列）',
      );
      expect(before.userVersion, 5, reason: '夹具前提：user_version = 5');
      expect(before.rows, hasLength(2));

      // 打开（不种种子）⇒ 只走 onUpgrade 的 `from < 6 && to >= 6` 分支。
      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final after = _rawSnapshot(file);
      expect(
        after.signatures.length,
        14,
        reason: '升级后 learning_material 必须是 14 列',
      );
      expect(after.signatures.sublist(0, 10), v5MaterialColumnSignatures);
      expect(after.signatures.sublist(10), v6MaterialColumnSignatures);
      expect(after.userVersion, 14, reason: 'user_version 必须落 14');

      // 行数不变。
      expect(after.rows, hasLength(2), reason: '加列不许丢行也不许加行');

      // 既有行内容不变：v5 的 10 个列逐行逐字相同；新 4 列取默认值。
      for (final row in after.rows) {
        final original = before.rows.firstWhere((r) => r['id'] == row['id']);
        for (final column in <String>[
          'id',
          'category_id',
          'title',
          'source',
          'summary',
          'total_minutes',
          'archived',
          'sort_order',
          'created_at',
          'updated_at',
        ]) {
          expect(
            row[column],
            original[column],
            reason: '行 ${row['id']} 的既有列 $column 被迁移改了',
          );
        }
        expect(row['favorite'], 0, reason: '新列默认值必须是 0');
        expect(row['source_url'], isNull, reason: '新列默认值必须是 NULL');
        expect(row['downloaded_path'], isNull, reason: '新列默认值必须是 NULL');
        expect(row['downloaded_at'], isNull, reason: '新列默认值必须是 NULL');
      }

      final integrity = await db
          .customSelect('PRAGMA integrity_check')
          .getSingle();
      expect(integrity.data['integrity_check'], 'ok');

      // 证据导出（可选）：设了 `FLUXLOG_B34_DUMP` 才写文件，默认零副作用。
      await _dumpTableInfo(db, 'learning_material');
    });

    test('迁移是 ALTER TABLE ADD COLUMN，不重建表（表 DDL 仍带 v5 的原样列）', () async {
      final file = await _buildV5Fixture();
      final beforeSql = _rawTableSql(file, 'learning_material');

      final db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final afterSql = _rawTableSql(file, 'learning_material');

      // 升级后的 DDL 去掉 4 段新列后，必须与升级前**逐字相同** ——
      // 这才是「只追加、不重建」的硬判据（重建表会连列定义与 PRIMARY KEY
      // 的写法一起重排，逐字比对就会红）。
      final stripped = afterSql
          .replaceAll('"favorite" INTEGER NOT NULL DEFAULT 0, ', '')
          .replaceAll('"source_url" TEXT NULL, ', '')
          .replaceAll('"downloaded_path" TEXT NULL, ', '')
          .replaceAll('"downloaded_at" INTEGER NULL, ', '');
      expect(
        stripped,
        beforeSql,
        reason: '升级只许在原 DDL 上追加 4 列，既有列定义一字不许重写',
      );

      // 新列确实以 ADD COLUMN 的形态落库（类型 / 可空 / 默认值）。
      expect(
        afterSql,
        contains('"favorite" INTEGER NOT NULL DEFAULT 0'),
        reason: '新列必须以 ADD COLUMN 的形态落库',
      );
      expect(afterSql, contains('"source_url" TEXT NULL'));
      expect(afterSql, contains('"downloaded_path" TEXT NULL'));
      expect(afterSql, contains('"downloaded_at" INTEGER NULL'));
    });
  });

  group('v5 老库 → v6（生产开库路径，含种子）', () {
    test('种子 source_url 逐字正确；其余资料不给 source_url', () async {
      final file = await _buildV5Fixture();

      final db = openFluxLogDatabase(file);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final rows = await db
          .customSelect(
            'SELECT id, title, source_url FROM learning_material ORDER BY id',
          )
          .get();
      expect(rows, hasLength(3), reason: '夹具种子 + 夹具自建 + B43 必读，共 3 行，不许再多');

      final seed = rows.firstWhere((r) => r.data['id'] == seedMaterialId);
      expect(
        seed.data['source_url'],
        expectedSeedSourceUrl,
        reason: '种子资料的 source_url 必须逐字等于契约里的地址',
      );
      expect(
        (seed.data['source_url']! as String).contains('%'),
        isFalse,
        reason: '中文路径不许预编码（客户端用 Uri.parse 自己编码）',
      );

      final custom = rows.firstWhere((r) => r.data['id'] == customMaterialId);
      expect(
        custom.data['source_url'],
        isNull,
        reason: '非种子资料不给 source_url',
      );
    });

    test('种子行升级后仍只有一行（多出的只有 B43 必读行）、既有列不变', () async {
      final file = await _buildV5Fixture();
      final before = _rawSnapshot(file);

      final db = openFluxLogDatabase(file);
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();

      final after = _rawSnapshot(file);
      expect(after.rows, hasLength(3), reason: '重复种入不该多出行（2 行夹具 + 1 行必读）');
      final seedRow = after.rows.firstWhere((r) => r['id'] == seedMaterialId);
      final original = before.rows.firstWhere((r) => r['id'] == seedMaterialId);
      expect(seedRow['title'], original['title']);
      expect(seedRow['category_id'], original['category_id']);
      expect(seedRow['total_minutes'], original['total_minutes']);
      expect(seedRow['created_at'], original['created_at']);
      expect(seedRow['updated_at'], original['updated_at']);
      expect(seedRow['source_url'], expectedSeedSourceUrl);
    });
  });

  group('重复打开（幂等）', () {
    test('同一文件库开两次：表结构与行数不变（不重复加列、不清数据）', () async {
      final file = await _buildV5Fixture();

      final first = await _openAndSnapshot(file);
      final second = await _openAndSnapshot(file);

      expect(first.signatures.length, 14);
      expect(second.signatures, first.signatures, reason: '第二次打开不许改结构');
      expect(second.userVersion, 14);
      expect(second.rows, hasLength(3), reason: '第二次打开不许丢行/加行');
      expect(
        second.rows.map((r) => r['source_url']).toList(),
        first.rows.map((r) => r['source_url']).toList(),
        reason: '重复打开不许把 source_url 洗掉',
      );
    });

    test('空库开三次：列数恒 14，资料恒 2 行', () async {
      final dir = Directory.systemTemp.createTempSync('fluxlog_b34_v6_fresh');
      addTearDown(() => _deleteTempDir(dir));
      final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

      for (var i = 0; i < 3; i++) {
        final db = openFluxLogDatabase(file);
        await db.customSelect('SELECT 1').get();
        final signatures = await _signatures(db, 'learning_material');
        expect(signatures.length, 14, reason: '第 ${i + 1} 次打开后列数漂移');
        final materials = await db
            .customSelect('SELECT COUNT(*) AS c FROM learning_material')
            .getSingle();
        expect(materials.data['c'], 2, reason: '第 ${i + 1} 次打开后资料行数漂移');
        await db.close();
      }
    });
  });
}

// -----------------------------------------------------------------------------
// 辅助
// -----------------------------------------------------------------------------

/// 一个 `learning_material` 表的快照（列签名 + 行 + user_version）。
class _MaterialSnapshot {
  _MaterialSnapshot(this.signatures, this.rows, this.userVersion);

  final List<String> signatures;
  final List<Map<String, Object?>> rows;
  final int userVersion;
}

/// 造一个**真正的 v5 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库（不种种子）；
///   2. 把 v6 的 4 列 DROP 掉（列不存在就跳过 ⇒ v5 盘面也能造）；
///   3. `PRAGMA user_version = 5`；
///   4. 塞两行 v5 时代的资料（种子行 + 一行用户自建行）与 3 个分类。
Future<File> _buildV5Fixture() async {
  final dir = Directory.systemTemp.createTempSync('fluxlog_b34_v5');
  addTearDown(() => _deleteTempDir(dir));
  final file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  // 1. drift 建库（当前 schema）。
  final creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  // 2/3/4. 退回 v5 形态 + 塞 v5 时代的行。
  final raw = sqlite.sqlite3.open(file.path);
  final existing = raw
      .select('PRAGMA table_info(learning_material)')
      .map((r) => r['name']! as String)
      .toSet();
  for (final column in v6MaterialColumnNames) {
    if (existing.contains(column)) {
      raw.execute('ALTER TABLE learning_material DROP COLUMN $column');
    }
  }
  raw.execute('PRAGMA user_version = 5');

  raw.execute(
    'INSERT INTO learning_category '
    '(id, name, sort_order, archived, created_at, updated_at) '
    "VALUES ('$languageCategoryId', '语言', 0, 0, 1764288000000, 1764288000000)",
  );
  raw.execute(
    'INSERT INTO learning_category '
    '(id, name, sort_order, archived, created_at, updated_at) '
    "VALUES ('lcat-seed-poetry', '诗词文学', 1, 0, 1764288000000, 1764288000000)",
  );
  raw.execute(
    'INSERT INTO learning_material '
    '(id, category_id, title, source, summary, total_minutes, archived, '
    'sort_order, created_at, updated_at) '
    "VALUES ('$seedMaterialId', '$languageCategoryId', '100小词走天下', "
    "'G:/study/100小词走天下·学习文档.md', NULL, 1500, 0, 0, "
    '1764288000000, 1764288000000)',
  );
  raw.execute(
    'INSERT INTO learning_material '
    '(id, category_id, title, source, summary, total_minutes, archived, '
    'sort_order, created_at, updated_at) '
    "VALUES ('$customMaterialId', '$languageCategoryId', '我的旧资料', "
    "'旧书摘抄', 'v5 时代自建的资料', 90, 0, 3, 1700000000000, 1700000000000)",
  );
  raw.close();
  return file;
}

/// 删临时目录（锁未释放时忽略 —— 临时目录在系统临时区，不影响判据）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}

/// 证据导出：把一张表的 `PRAGMA table_info` **原文**写到 `FLUXLOG_B34_DUMP`
/// 指向的路径。
///
/// 默认**不做任何事**（环境变量没设就直接返回）⇒ 常态跑测试零副作用。
/// 判据本身不依赖这个文件 —— 它只是把盘上的实测值原样留一份给人核对。
Future<void> _dumpTableInfo(FluxLogDatabase db, String table) async {
  final path = Platform.environment['FLUXLOG_B34_DUMP'];
  if (path == null || path.isEmpty) {
    return;
  }
  final rows = await db.customSelect('PRAGMA table_info("$table")').get();
  final buffer = StringBuffer();
  buffer.writeln('PRAGMA table_info($table)');
  buffer.writeln(
    'cid|name|type|notnull|dflt_value|pk',
  );
  for (final row in rows) {
    buffer.writeln(
      '${row.data['cid']}|${row.data['name']}|${row.data['type']}'
      '|${row.data['notnull']}|${row.data['dflt_value']}|${row.data['pk']}',
    );
  }
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(buffer.toString());
}

/// 读盘上快照（列签名 + 全部行 + user_version）。
_MaterialSnapshot _rawSnapshot(File file) {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    final signatures = raw
        .select('PRAGMA table_info(learning_material)')
        .map(
          (r) =>
              '${r['name']}|${r['type']}|notnull=${r['notnull']}'
              '|default=${r['dflt_value']}|pk=${r['pk']}',
        )
        .toList();
    final rows = raw
        .select('SELECT * FROM learning_material ORDER BY id')
        .map((r) => Map<String, Object?>.from(r))
        .toList();
    final version = raw.select('PRAGMA user_version').first['user_version'];
    return _MaterialSnapshot(signatures, rows, version! as int);
  } finally {
    raw.close();
  }
}

/// 读一张表的建表 DDL。
String _rawTableSql(File file, String table) {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    final rows = raw.select(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
      <Object?>[table],
    );
    return rows.isEmpty ? '' : rows.first['sql']! as String;
  } finally {
    raw.close();
  }
}

/// 用**生产开库路径**打开一次并读快照（走迁移 + 种子）。
Future<_MaterialSnapshot> _openAndSnapshot(File file) async {
  final db = openFluxLogDatabase(file);
  try {
    await db.customSelect('SELECT 1').get();
  } finally {
    await db.close();
  }
  return _rawSnapshot(file);
}

/// drift 库里的列签名（名 | 类型 | 可空 | 默认值 | 主键）。
Future<List<String>> _signatures(FluxLogDatabase db, String table) async {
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
