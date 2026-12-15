// =============================================================================
// B81-W1 · core_db schema v12：重建 sync_peer（CHECK/UNIQUE 放宽 + WebDAV 4 列）
// =============================================================================
// 做什么：
//   把 schema 从 v11 升到 v12。`transport` 的 CHECK 与 `machine_code` 的 UNIQUE
//   都是**表级约束**，SQLite 改不动 ⇒ 必须「建临时表 → 拷数据 → 换名」。
//   判据全部打在真实库上（新建库 + 造出来的真 v11 库）。
// 判据（红 = … / 绿 = …）：
//   1. currentSchemaVersion 不是 13                  ⇒ 红（版本号没抬）
//   2. transport = 'webdav' 插不进去                 ⇒ 红（CHECK 没放宽）
//   3. transport = 'ftp' 能插进去                    ⇒ 红（CHECK 放宽过头）
//   4. 同机器码 + 不同 transport 插不进第二行         ⇒ 红（UNIQUE 没放宽）
//   5. 同机器码 + 同 transport 能插第二行             ⇒ 红（UNIQUE 没生效）
//   6. v11 → v12 后老行丢了 / 新列没取默认值          ⇒ 红（重建分支写坏数据）
//   7. 升级库与新建库的 sync_peer DDL 不逐字一致      ⇒ 红（重建与 tables.dart 漂移）
// =============================================================================
// ignore_for_file: public_member_api_docs

import 'dart:io';

import 'package:core_db/core_db.dart';
// drift 也导出 `isNull`（表达式构造器），与 package:test 的匹配器同名 ⇒ 隐藏 drift 的那个。
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

void main() {
  group('schema v12 常量', () {
    test('currentSchemaVersion = 14，v12 增量列是 4 个', () {
      expect(currentSchemaVersion, 14);
      expect(schemaV12ColumnNames, <String>{
        'endpoint',
        'remote_user',
        'remote_secret',
        'remote_secret_salt',
      });
    });
  });

  group('新建库（v12）的 sync_peer 定义', () {
    late FluxLogDatabase db;

    setUp(() async {
      db = FluxLogDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test('20 列，4 个新列追加在表尾且默认值符合契约', () async {
      final info = await _tableInfo(db, 'sync_peer');
      expect(info, hasLength(20), reason: 'v11 的 16 列 + v12 的 4 列');

      // 老的 16 列一个不动（顺序也不动）。
      expect(
        info.take(16).map(_signature).toList(),
        <String>[
          'id|TEXT|notnull=1|pk=1|default=null',
          "display_name|TEXT|notnull=1|pk=0|default=",
          'machine_code|TEXT|notnull=1|pk=0|default=null',
          'secret_hash|TEXT|notnull=1|pk=0|default=null',
          'secret_salt|TEXT|notnull=1|pk=0|default=null',
          "transport|TEXT|notnull=1|pk=0|default=lan",
          "last_host|TEXT|notnull=1|pk=0|default=",
          'last_port|INTEGER|notnull=1|pk=0|default=0',
          'cursor_lamport|INTEGER|notnull=1|pk=0|default=0',
          "cursor_device_id|TEXT|notnull=1|pk=0|default=",
          'last_sync_at|INTEGER|notnull=1|pk=0|default=0',
          'created_at|INTEGER|notnull=1|pk=0|default=null',
          'updated_at|INTEGER|notnull=1|pk=0|default=null',
          'deleted_at|INTEGER|notnull=0|pk=0|default=null',
          'origin_device_id|TEXT|notnull=1|pk=0|default=null',
          'rev|INTEGER|notnull=1|pk=0|default=1',
        ],
      );

      // v12 的 4 列：两个非空 TEXT（空串默认）+ 两个可空 BLOB（无默认值）。
      expect(
        info.skip(16).map(_signature).toList(),
        <String>[
          "endpoint|TEXT|notnull=1|pk=0|default=",
          "remote_user|TEXT|notnull=1|pk=0|default=",
          'remote_secret|BLOB|notnull=0|pk=0|default=null',
          'remote_secret_salt|BLOB|notnull=0|pk=0|default=null',
        ],
      );
    });

    test('CHECK 放宽到 (lan,webdav)，UNIQUE 换成 (machine_code,transport)', () async {
      final ddl = await _tableSql(db, 'sync_peer');
      expect(
        ddl,
        contains("CONSTRAINT sync_peer_transport_check "
            "CHECK (transport IN ('lan','webdav'))"),
        reason: 'CHECK 必须放宽到 webdav',
      );
      expect(
        ddl,
        contains('CONSTRAINT sync_peer_machine_code_transport_unique '
            'UNIQUE (machine_code, transport)'),
        reason: 'UNIQUE 必须放宽为 (machine_code, transport)',
      );
      expect(
        ddl,
        isNot(contains('sync_peer_machine_code_unique')),
        reason: '旧约束名必须消失（否则升级库与新建库结构不一致）',
      );
    });

    test('索引 idx_sync_peer_machine 仍在，且只覆盖 machine_code', () async {
      final indexes = await _indexColumns(db, 'sync_peer');
      expect(indexes['idx_sync_peer_machine'], <String>['machine_code']);
    });
  });

  group('CHECK / UNIQUE 行为（新建库）', () {
    late FluxLogDatabase db;

    setUp(() async {
      db = FluxLogDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    });

    tearDown(() async {
      await db.close();
    });

    test("transport = 'webdav' 可写入，且 BLOB 两列按字节往返", () async {
      await db.into(db.syncPeer).insert(
            _peer(
              id: 'peer-webdav',
              machineCode: 'machine-webdav',
              transport: 'webdav',
              endpoint: const Value('https://dav.example.com/root'),
              remoteUser: const Value('alice'),
              remoteSecret: Value(Uint8List.fromList(<int>[1, 2, 3, 250])),
              remoteSecretSalt: Value(Uint8List.fromList(<int>[9, 8, 7])),
            ),
          );

      final row = await (db.select(db.syncPeer)
            ..where((t) => t.id.equals('peer-webdav')))
          .getSingle();
      expect(row.transport, 'webdav');
      expect(row.endpoint, 'https://dav.example.com/root');
      expect(row.remoteUser, 'alice');
      expect(row.remoteSecret, <int>[1, 2, 3, 250]);
      expect(row.remoteSecretSalt, <int>[9, 8, 7]);
    });

    test("transport = 'ftp' 被 CHECK 拒绝", () async {
      await expectLater(
        db.into(db.syncPeer).insert(
              _peer(
                id: 'peer-ftp',
                machineCode: 'machine-ftp',
                transport: 'ftp',
              ),
            ),
        throwsA(_messageContains('sync_peer_transport_check')),
      );
      // 触发路径可辨别：上面那条必须抛；下面这条对照必须成功。
      await db.into(db.syncPeer).insert(
            _peer(id: 'peer-lan', machineCode: 'machine-ftp'),
          );
      expect((await db.select(db.syncPeer).get()), hasLength(1));
    });

    test('同 machine_code + 不同 transport ⇒ 两条共存', () async {
      await db.into(db.syncPeer).insert(
            _peer(id: 'peer-a-lan', machineCode: 'machine-a'),
          );
      await db.into(db.syncPeer).insert(
            _peer(
              id: 'peer-a-webdav',
              machineCode: 'machine-a',
              transport: 'webdav',
            ),
          );

      final rows = await db.select(db.syncPeer).get();
      expect(rows, hasLength(2));
      expect(
        rows.map((r) => (r.machineCode, r.transport)).toSet(),
        <(String, String)>{
          ('machine-a', 'lan'),
          ('machine-a', 'webdav'),
        },
      );
    });

    test('同 machine_code + 同 transport 被 UNIQUE 拒绝', () async {
      await db.into(db.syncPeer).insert(
            _peer(id: 'peer-b-1', machineCode: 'machine-b'),
          );
      await expectLater(
        db.into(db.syncPeer).insert(
              _peer(id: 'peer-b-2', machineCode: 'machine-b'),
            ),
        throwsA(_messageContains(
          'UNIQUE constraint failed: '
          'sync_peer.machine_code, sync_peer.transport',
        )),
      );
      expect((await db.select(db.syncPeer).get()), hasLength(1));
    });
  });

  group('v11 → v12 真实迁移（重建表）', () {
    late File file;
    late FluxLogDatabase db;

    setUp(() async {
      file = await _buildV11Fixture();
      db = FluxLogDatabase(NativeDatabase(file));
      addTearDown(db.close);
      // 第一条查询会触发 drift 的 open + onUpgrade。
      await db.customSelect('SELECT 1').get();
    });

    test('升级后 user_version = 14，老行保留且 4 个新列取默认值', () async {
      expect(await _userVersion(db), 14);

      final info = await _tableInfo(db, 'sync_peer');
      expect(info, hasLength(20), reason: '重建后必须是 v12 的 20 列');
      expect(
        info.skip(16).map((c) => c['name']).toList(),
        <String>[
          'endpoint',
          'remote_user',
          'remote_secret',
          'remote_secret_salt',
        ],
        reason: '4 个新列必须追加在表尾（与新建库列序一致）',
      );

      final row = await (db.select(db.syncPeer)
            ..where((t) => t.id.equals('peer-v11')))
          .getSingle();
      expect(row.machineCode, 'machine-v11');
      expect(row.transport, 'lan', reason: '老行的 transport 原样保留');
      expect(row.secretHash, 'hash-v11');
      expect(row.lastHost, '192.168.1.9', reason: '既有列的数据不能丢');
      expect(row.endpoint, '');
      expect(row.remoteUser, '');
      expect(row.remoteSecret, isNull);
      expect(row.remoteSecretSalt, isNull);
    });

    test('升级库的 sync_peer DDL 与新建库逐字一致', () async {
      final fresh = FluxLogDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      await fresh.customSelect('SELECT 1').get();

      expect(
        await _tableSql(db, 'sync_peer'),
        await _tableSql(fresh, 'sync_peer'),
        reason: '重建分支的产物必须与 tables.dart 渲染的 DDL 逐字等价',
      );
    });

    test('重建后索引 idx_sync_peer_machine 仍在且列序正确', () async {
      final indexes = await _indexColumns(db, 'sync_peer');
      expect(indexes['idx_sync_peer_machine'], <String>['machine_code']);
    });

    test('重建后新约束生效：ftp 被拒，同机不同 transport 可共存', () async {
      await expectLater(
        db.into(db.syncPeer).insert(
              _peer(
                id: 'peer-v11-ftp',
                machineCode: 'machine-v11',
                transport: 'ftp',
              ),
            ),
        throwsA(_messageContains('sync_peer_transport_check')),
      );
      await db.into(db.syncPeer).insert(
            _peer(
              id: 'peer-v11-webdav',
              machineCode: 'machine-v11',
              transport: 'webdav',
            ),
          );
      expect((await db.select(db.syncPeer).get()), hasLength(2));
    });
  });
}

/// v11 的 `sync_peer` DDL（**冻结的旧形态**：16 列 + 旧 UNIQUE 名 + 只允许 lan）。
///
/// 逐字取自 v12 之前的 `tables.dart` 里 `SyncPeer` 的渲染结果；夹具必须先造出
/// 这个真形态，`alterTable` 的「重建」才有可被证伪的对象。
const String _v11SyncPeerDdl = '''
CREATE TABLE IF NOT EXISTS "sync_peer" (
  "id" TEXT NOT NULL,
  "display_name" TEXT NOT NULL DEFAULT '',
  "machine_code" TEXT NOT NULL,
  "secret_hash" TEXT NOT NULL,
  "secret_salt" TEXT NOT NULL,
  "transport" TEXT NOT NULL DEFAULT 'lan',
  "last_host" TEXT NOT NULL DEFAULT '',
  "last_port" INTEGER NOT NULL DEFAULT 0,
  "cursor_lamport" INTEGER NOT NULL DEFAULT 0,
  "cursor_device_id" TEXT NOT NULL DEFAULT '',
  "last_sync_at" INTEGER NOT NULL DEFAULT 0,
  "created_at" INTEGER NOT NULL,
  "updated_at" INTEGER NOT NULL,
  "deleted_at" INTEGER,
  "origin_device_id" TEXT NOT NULL,
  "rev" INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY ("id"),
  CONSTRAINT sync_peer_machine_code_unique UNIQUE (machine_code),
  CONSTRAINT sync_peer_transport_check CHECK (transport IN ('lan'))
)''';

/// 造一个**真正的 v11 库**（夹具）。
///
/// 步骤：
///   1. 让 drift 按**当前** schema 建库（此时已是 v12 形态）；
///   2. 把 `sync_peer` DROP 掉，按 [_v11SyncPeerDdl] 重建（连带重建索引）；
///   3. 塞一行**老数据**（transport = 'lan'，且带非默认的 last_host）；
///   4. `PRAGMA user_version = 11`。
///
/// 其余表与 v11 逐字相同（v12 只改 `sync_peer`），因此不必回退。
Future<File> _buildV11Fixture() async {
  final Directory dir = Directory.systemTemp.createTempSync('fluxlog_b81_v11');
  addTearDown(() => _deleteTempDir(dir));
  final File file = File('${dir.path}${Platform.pathSeparator}fluxlog.db');

  final FluxLogDatabase creator = FluxLogDatabase(NativeDatabase(file));
  await creator.customSelect('SELECT 1').get();
  await creator.close();

  final sqlite.Database raw = sqlite.sqlite3.open(file.path);
  raw.execute('DROP TABLE IF EXISTS sync_peer');
  raw.execute(_v11SyncPeerDdl);
  raw.execute(
    'CREATE INDEX IF NOT EXISTS idx_sync_peer_machine '
    'ON sync_peer (machine_code)',
  );
  raw.execute('''
INSERT INTO sync_peer (id, display_name, machine_code, secret_hash,
  secret_salt, transport, last_host, last_port, cursor_lamport,
  cursor_device_id, last_sync_at, created_at, updated_at, origin_device_id, rev)
VALUES ('peer-v11', '老对端', 'machine-v11', 'hash-v11', 'salt-v11', 'lan',
  '192.168.1.9', 8787, 42, 'dev-remote', 1700000000000, 1690000000000,
  1690000000000, 'dev-test', 3)
''');
  // 夹具自检：确实是 16 列的旧形态（否则「重建」这件事没有被真正触发）。
  final columns = raw.select('PRAGMA table_info(sync_peer)');
  if (columns.length != 16) {
    raw.close();
    throw StateError('v11 夹具列数不是 16：${columns.length}');
  }
  raw.execute('PRAGMA user_version = 11');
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

/// 读某张表的建表 SQL（`sqlite_master.sql`，用于逐字比对 DDL）。
Future<String> _tableSql(FluxLogDatabase db, String table) async {
  final rows = await db
      .customSelect(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable.withString(table)],
      )
      .get();
  return rows.single.data['sql']! as String;
}

/// 把 `table_info` 一行压成签名串（默认值脱引号，口径同 b69）。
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

/// `sync_peer` 的一行（只覆盖关心的列；其余走契约默认值）。
SyncPeerCompanion _peer({
  required String id,
  required String machineCode,
  String transport = 'lan',
  Value<String> endpoint = const Value.absent(),
  Value<String> remoteUser = const Value.absent(),
  Value<Uint8List> remoteSecret = const Value.absent(),
  Value<Uint8List> remoteSecretSalt = const Value.absent(),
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
    endpoint: endpoint,
    remoteUser: remoteUser,
    remoteSecret: remoteSecret,
    remoteSecretSalt: remoteSecretSalt,
  );
}

/// 断言异常消息里含指定片段（SQLite 的约束报错文案就是判据本身）。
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
