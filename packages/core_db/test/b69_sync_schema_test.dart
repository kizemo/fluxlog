// =============================================================================
// B69-W1-A2 · core_db schema v10：sync_peer / sync_conflict 两张本机表
// =============================================================================
// 做什么：
//   把 schema 从 v9 升到 v10，新增两张**本机表**（绝不入 oplog）。
//   判据全部打在「真实旧库夹具」上：先按当前 schema 建库，再把两张新表
//   DROP 掉并把 user_version 写回 9，最后让 drift 走一遍真实的 v9 → v10 迁移。
// 判据（红 = … / 绿 = …）：
//   1. 升级后 user_version 不是 10                ⇒ 红（迁移分支没接上）
//   2. 两表列名 / 顺序 / 类型 / notnull / 默认值不符契约 ⇒ 红（表定义与 §3 契约漂移）
//   3. 三个索引缺一个或列序不对                   ⇒ 红（漏登记 schemaV10EntityNames）
//   4. transport = 'wan' 能插进去                 ⇒ 红（CHECK 没生效）
//   5. 同 machine_code 能插第二行                 ⇒ 红（UNIQUE 没生效）
//   6. 二次打开又迁移一次 / 直接炸掉              ⇒ 红（迁移不幂等）
//   7. 对两张新表 recordUpsert 没抛 ArgumentError ⇒ 红（本机表漏进 oplog 白名单）
// =============================================================================
// ignore_for_file: public_member_api_docs

import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

void main() {
  group('schema v10 常量', () {
    test('currentSchemaVersion = 12，v10 实体集合是 2 表 + 3 索引', () {
      expect(currentSchemaVersion, 12);
      expect(schemaV10EntityNames, <String>{
        'sync_peer',
        'sync_conflict',
        'idx_sync_peer_machine',
        'idx_sync_conflict_entity',
        'idx_sync_conflict_peer',
      });
    });
  });

  group('v9 → v10 真实迁移', () {
    late File file;
    late FluxLogDatabase db;

    setUp(() async {
      file = await _buildV9Fixture();
      db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      // 第一条查询会触发 drift 的 open + onUpgrade。
      await db.customSelect('SELECT 1').get();
    });

    test('升级后 user_version = 12', () async {
      expect(await _userVersion(db), 12);
    });

    test('sync_peer 列签名与契约 §3.1 逐字一致（20 列，含顺序）', () async {
      final info = await _tableInfo(db, 'sync_peer');
      expect(
        info.map(_signature).toList(),
        <String>[
          'id|TEXT|notnull=1|pk=1|default=null',
          'display_name|TEXT|notnull=1|pk=0|default=',
          'machine_code|TEXT|notnull=1|pk=0|default=null',
          'secret_hash|TEXT|notnull=1|pk=0|default=null',
          'secret_salt|TEXT|notnull=1|pk=0|default=null',
          'transport|TEXT|notnull=1|pk=0|default=lan',
          'last_host|TEXT|notnull=1|pk=0|default=',
          'last_port|INTEGER|notnull=1|pk=0|default=0',
          'cursor_lamport|INTEGER|notnull=1|pk=0|default=0',
          'cursor_device_id|TEXT|notnull=1|pk=0|default=',
          'last_sync_at|INTEGER|notnull=1|pk=0|default=0',
          'created_at|INTEGER|notnull=1|pk=0|default=null',
          'updated_at|INTEGER|notnull=1|pk=0|default=null',
          'deleted_at|INTEGER|notnull=0|pk=0|default=null',
          'origin_device_id|TEXT|notnull=1|pk=0|default=null',
          'rev|INTEGER|notnull=1|pk=0|default=1',
          // v12 追加的 4 列，位于表尾（顺序即物理列序）。
          'endpoint|TEXT|notnull=1|pk=0|default=',
          'remote_user|TEXT|notnull=1|pk=0|default=',
          'remote_secret|BLOB|notnull=0|pk=0|default=null',
          'remote_secret_salt|BLOB|notnull=0|pk=0|default=null',
        ],
      );
    });

    test('sync_conflict 列签名与契约 §3.2 逐字一致（17 列，含顺序）', () async {
      final info = await _tableInfo(db, 'sync_conflict');
      expect(
        info.map(_signature).toList(),
        <String>[
          'id|TEXT|notnull=1|pk=1|default=null',
          'peer_id|TEXT|notnull=1|pk=0|default=null',
          'entity_table|TEXT|notnull=1|pk=0|default=null',
          'entity_id|TEXT|notnull=1|pk=0|default=null',
          'field_name|TEXT|notnull=1|pk=0|default=null',
          'local_value|TEXT|notnull=0|pk=0|default=null',
          'remote_value|TEXT|notnull=0|pk=0|default=null',
          'local_updated_at|INTEGER|notnull=1|pk=0|default=null',
          'remote_updated_at|INTEGER|notnull=1|pk=0|default=null',
          'local_device_id|TEXT|notnull=1|pk=0|default=null',
          'remote_device_id|TEXT|notnull=1|pk=0|default=null',
          'resolved|INTEGER|notnull=1|pk=0|default=0',
          'created_at|INTEGER|notnull=1|pk=0|default=null',
          'updated_at|INTEGER|notnull=1|pk=0|default=null',
          'deleted_at|INTEGER|notnull=0|pk=0|default=null',
          'origin_device_id|TEXT|notnull=1|pk=0|default=null',
          'rev|INTEGER|notnull=1|pk=0|default=1',
        ],
      );
    });

    test('三个索引都存在且列序正确（漏登记 schemaV10EntityNames 即红）', () async {
      final peer = await _indexColumns(db, 'sync_peer');
      expect(
        peer['idx_sync_peer_machine'],
        <String>['machine_code'],
        reason: 'sync_peer 只有这一个显式索引；名字抄错会在这里断',
      );

      final conflict = await _indexColumns(db, 'sync_conflict');
      expect(
        conflict['idx_sync_conflict_entity'],
        <String>['entity_table', 'entity_id'],
      );
      expect(conflict['idx_sync_conflict_peer'], <String>['peer_id']);
    });

    test("CHECK 拒绝 transport = 'wan'", () async {
      await expectLater(
        db.into(db.syncPeer).insert(
              _peer(
                id: 'peer-wan',
                machineCode: 'MC-WAN',
                transport: 'wan',
              ),
            ),
        throwsA(_messageContains('CHECK constraint failed')),
      );
    });

    test('UNIQUE 拒绝重复 machine_code（不同 id 也不行）', () async {
      await db.into(db.syncPeer).insert(
            _peer(id: 'peer-a', machineCode: 'MC-DUP'),
          );
      await expectLater(
        db
            .into(db.syncPeer)
            .insert(_peer(id: 'peer-b', machineCode: 'MC-DUP')),
        throwsA(_messageContains('UNIQUE constraint failed')),
      );
    });

    test('幂等重开：第二次打开不再迁移，user_version 仍为 12', () async {
      final FluxLogDatabase again = FluxLogDatabase(NativeDatabase(file));
      addTearDown(again.close);
      expect(await _userVersion(again), 12);
      expect((await _tableInfo(again, 'sync_peer')).length, 20);
      expect((await _tableInfo(again, 'sync_conflict')).length, 17);
    });
  });

  group('两张新表不入 oplog', () {
    late FluxLogDatabase db;

    setUp(() {
      db = openInMemoryFluxLogDatabase();
    });

    tearDown(() async {
      await db.close();
    });

    test('对 sync_peer / sync_conflict 落痕会被当场拒绝', () {
      final writer = OplogWriter(db, deviceId: 'dev-test');
      expect(
        () => writer.recordUpsert('sync_peer', 'p1', const <String, Object?>{}),
        throwsArgumentError,
      );
      expect(
        () => writer.recordUpsert(
          'sync_conflict',
          'c1',
          const <String, Object?>{},
        ),
        throwsArgumentError,
      );
    });
  });
}

// -----------------------------------------------------------------------------
// 夹具与 SQLite introspection
// -----------------------------------------------------------------------------

/// 造一个**真正的 v9 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库（此时已有两张新表）；
///   2. 把 `sync_conflict` / `sync_peer` DROP 掉（`DROP TABLE` 连带删掉索引，
///      不存在也照样能反复跑）；
///   3. `PRAGMA user_version = 9`。
Future<File> _buildV9Fixture() async {
  final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b69_v9');
  addTearDown(() => _deleteTempDir(dir));
  final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final FluxLogDatabase creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final sqlite.Database raw = sqlite.sqlite3.open(file.path);
  raw.execute('DROP TABLE IF EXISTS sync_conflict');
  raw.execute('DROP TABLE IF EXISTS sync_peer');
  raw.execute('PRAGMA user_version = 9');
  raw.close();
  return file;
}

/// 读 `PRAGMA user_version`。
Future<int> _userVersion(FluxLogDatabase db) async {
  final row = await db.customSelect('PRAGMA user_version').getSingle();
  return row.data['user_version']! as int;
}

/// 读 `PRAGMA table_info(<table>)` 的原始行（保持物理列序）。
Future<List<Map<String, Object?>>> _tableInfo(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect("PRAGMA table_info('$table')").get();
  return rows.map((r) => r.data).toList(growable: false);
}

/// 把 `table_info` 一行压成签名串。
///
/// 默认值统一「脱引号」后比较：`DEFAULT ''` 与 `DEFAULT 'lan'` 分别归成
/// 空串与 `lan`，避免把 SQL 引号写法当成契约的一部分。
String _signature(Map<String, Object?> row) {
  final Object? rawDefault = row['dflt_value'];
  final String normalized;
  if (rawDefault == null) {
    normalized = 'null';
  } else if (rawDefault is String &&
      rawDefault.length >= 2 &&
      rawDefault.startsWith("'") &&
      rawDefault.endsWith("'")) {
    normalized = rawDefault.substring(1, rawDefault.length - 1);
  } else {
    normalized = '$rawDefault';
  }
  return '${row['name']}|${row['type']}|notnull=${row['notnull']}'
      '|pk=${row['pk']}|default=$normalized';
}

/// 取某张表的全部索引 → `索引名: [列名, ...]`（保持索引内的列序）。
Future<Map<String, List<String>>> _indexColumns(
  FluxLogDatabase db,
  String table,
) async {
  final rows = await db.customSelect("PRAGMA index_list('$table')").get();
  final result = <String, List<String>>{};
  for (final row in rows) {
    final name = row.data['name']! as String;
    final info = await db.customSelect("PRAGMA index_info('$name')").get();
    result[name] = info
        .map((r) => (r.data['name'] ?? '') as String)
        .toList(growable: false);
  }
  return result;
}

/// `sync_peer` 的一行（只覆盖非默认列；其余走契约默认值）。
SyncPeerCompanion _peer({
  required String id,
  required String machineCode,
  String transport = 'lan',
}) {
  return SyncPeerCompanion.insert(
    id: id,
    machineCode: machineCode,
    secretHash: 'hash-not-plaintext',
    secretSalt: 'salt',
    createdAt: 1700000000000,
    updatedAt: 1700000000000,
    originDeviceId: 'dev-test',
    transport: Value(transport),
  );
}

/// 断言异常消息里含指定片段（SQLite 的约束报错文案是判据本身）。
///
/// 只返回**内层** predicate —— 调用点自己套 `throwsA(...)`；这里再套一层
/// 就成了 `throwsA(throwsA(...))`，永远匹配不上（实际抛的异常本身不含
/// 「抛异常」这个行为）。
Matcher _messageContains(String needle) {
  return predicate<Object>(
    (error) => '$error'.contains(needle),
    '异常消息含 "$needle"',
  );
}

/// 删临时目录（锁未释放时忽略）。
void _deleteTempDir(Directory dir) {
  try {
    dir.deleteSync(recursive: true);
  } on Object {
    // 忽略：句柄尚未释放时 Windows 会报 OS Error 32。
  }
}