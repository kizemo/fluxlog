// B81-W7 §8 · WebDAV 非密配置仓储的好坏样本
//
// 做什么：证明「endpoint / 账号名」能落进既有 `sync_state` 并原样读回，
//   覆盖写是 upsert 而不是追加，clear 能真正丢掉两项。
// 判据：不新增表（sqlite_master 表名集合前后一致）、不抬 `user_version`
//   （PRAGMA 前后同值）、写接口签名里没有口令这一类参数（类型层面）。

// ignore_for_file: public_member_api_docs

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show QueryRow;
import 'package:test/test.dart';

const String _device = 'dev-w7';
const String _endpoint = 'https://dav.example.com/fluxlog/';
const String _user = 'alice';

/// 库内所有表名（排序后），用于证明没新增表。
Future<List<String>> _tableNames(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .get();
  return rows.map((QueryRow r) => r.data['name']! as String).toList();
}

/// 库的 schema 版本（`PRAGMA user_version`）。
Future<int> _userVersion(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db.customSelect('PRAGMA user_version').get();
  return rows.first.data['user_version']! as int;
}

/// `sync_state` 里两行的 (key, value)。
Future<Map<String, String>> _stateRows(FluxLogDatabase db) async {
  final List<QueryRow> rows = await db
      .customSelect(
        "SELECT key, value FROM sync_state WHERE key IN "
        "('${WebDavConfigStore.endpointKey}', "
        "'${WebDavConfigStore.remoteUserKey}')",
      )
      .get();
  return <String, String>{
    for (final QueryRow r in rows) r.data['key']! as String: r.data['value']! as String,
  };
}

void main() {
  late FluxLogDatabase db;
  late WebDavConfigStore store;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    store = WebDavConfigStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('好样本：未配置时 read 为空快照', () async {
    final WebDavConfigData data = await store.read();
    expect(data.isEmpty, isTrue);
    expect(data.endpoint, '');
    expect(data.remoteUser, '');
  });

  test('好样本：save 后原样读回，且落在既有 sync_state 两行上', () async {
    final List<String> tablesBefore = await _tableNames(db);
    final int versionBefore = await _userVersion(db);

    await store.save(
      endpoint: _endpoint,
      remoteUser: _user,
      deviceId: _device,
    );

    final WebDavConfigData data = await store.read();
    expect(data.endpoint, _endpoint);
    expect(data.remoteUser, _user);
    expect(data.isEmpty, isFalse);

    expect(
      await _stateRows(db),
      <String, String>{
        WebDavConfigStore.endpointKey: _endpoint,
        WebDavConfigStore.remoteUserKey: _user,
      },
    );

    // 落点纪律：复用既有表 ⇒ 表集合不变；派生表写入 ⇒ 版本号不抬。
    expect(await _tableNames(db), tablesBefore,
        reason: '新配置仓储不得新增数据库表');
    expect(await _userVersion(db), versionBefore,
        reason: '新配置仓储不得抬 user_version');
  });

  test('好样本：配置写的是本机派生行，不产生 oplog', () async {
    await store.save(
      endpoint: _endpoint,
      remoteUser: _user,
      deviceId: _device,
    );
    final List<QueryRow> ops =
        await db.customSelect('SELECT COUNT(*) AS n FROM oplog').get();
    expect(ops.first.data['n'], 0, reason: '非密配置是本机派生数据，不进 oplog');
  });

  test('坏样本：重复 save 是覆盖而不是追加第二行', () async {
    await store.save(
      endpoint: _endpoint,
      remoteUser: _user,
      deviceId: _device,
    );
    await store.save(
      endpoint: 'https://dav2.example.com/x/',
      remoteUser: 'bob',
      deviceId: _device,
    );

    final Map<String, String> rows = await _stateRows(db);
    expect(rows.length, 2, reason: '同 key 必须 upsert，不能留旧行');
    expect(rows[WebDavConfigStore.endpointKey], 'https://dav2.example.com/x/');
    expect(rows[WebDavConfigStore.remoteUserKey], 'bob');
  });

  test('坏样本：clear 后读回空快照，且两行真的没了', () async {
    await store.save(
      endpoint: _endpoint,
      remoteUser: _user,
      deviceId: _device,
    );
    await store.clear();

    expect((await store.read()).isEmpty, isTrue);
    expect(await _stateRows(db), isEmpty);
  });
}
