// tools/gates/g9webdav/g9_webdav.dart
// G9 helper: WebDAV gate for B81 (criteria J1..J8, dispatch doc
// docs/b81-webdav-dispatch-w8.md section 2.3 / section 4).
//
//   J1 fixture start/stop: port ready while up, refuses connections after stop,
//      repeated start/stop leaves no residue.
//   J2 device.json write -> read back byte-identical (plus a raw binary
//      round-trip through PUT/GET so the comparator is exercised on non-UTF8
//      bytes); flipping one byte must be detected.
//   J3 batch upload (.part -> MOVE): ciphertext length + sha256 read back
//      identical, no .part residue; a corrupted body must change the digest.
//   J4 peer pulls this device's batch and opens it with the pairing-derived
//      key; a wrong key must fail.
//   J5 idempotency: the same batch applied twice yields identical results;
//      a zero-apply database must differ (proves the comparison has teeth).
//   J6 ciphertext self-evidence: no >= 32 byte common substring between the
//      server-side bytes and the plaintext JSON; plaintext-vs-plaintext must
//      hit (proves the sampler works).
//   J7 401 / 403 / 404 / 507 each map to a distinct, readable kind; without
//      injection 507 is unreachable (proves the injection path is live).
//   J8 offline: fixture down => local database still writable, failure kind
//      still readable; online must not report unreachable.
//
// Reuses the single WebDAV fixture (packages/core_sync/test/support/
// webdav_fixture_server.dart) by relative import - no second server here.
//
// Output contract (consumed by tools/gates/g9_webdav.ps1):
//   G9_<DETAIL>=<value>            (evidence lines)
//   G9_VIOLATION=<detail>          (zero or more)
//   G9_VIOLATION_COUNT=<n>         (last line before exit)
//   G9_DART_FATAL=<detail>         (fatal path only)
//
// Exit codes: 0 = no violations, 1 = violations.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';

import '../../../packages/core_sync/test/support/webdav_fixture_server.dart';

const String _me = 'AAAA-BBBB-CCCC-DDDD';
const String _peer = 'EEEE-FFFF-GGGG-HHHH';
const String _myDeviceId = 'device-me';
const String _peersPrefix = 'fluxlog/v1/peers';
const String _pairPassword = 'g9-pair-password';

final Uint8List _sessionKey = Uint8List.fromList(
  List<int>.generate(32, (int index) => (index * 7 + 3) % 256),
);

final List<String> _violations = <String>[];

void _violate(String detail) {
  _violations.add(detail);
  stdout.writeln('G9_VIOLATION=$detail');
}

void _expect(String label, Object? actual, Object? expected) {
  if ('$actual' != '$expected') {
    _violate('$label|actual=$actual|expected=$expected');
  }
}

void _check(String label, bool ok, String detail) {
  if (!ok) {
    _violate('$label|$detail');
  }
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  for (int index = 0; index < a.length; index += 1) {
    if (a[index] != b[index]) {
      return false;
    }
  }
  return true;
}

String _sha256Hex(List<int> bytes) => hashes.sha256.convert(bytes).toString();

List<String> _namesUnder(Map<String, List<int>> files, String dir) {
  final List<String> names = <String>[];
  for (final String path in files.keys) {
    if (path.startsWith('$dir/')) {
      names.add(path.substring(dir.length + 1));
    }
  }
  names.sort();
  return names;
}

/// [a] and [b] share any byte run of at least [length] characters?
bool _sharesRun(String a, String b, int length) {
  if (a.length < length || b.length < length) {
    return false;
  }
  final Set<String> windows = <String>{};
  for (int index = 0; index + length <= a.length; index += 1) {
    windows.add(a.substring(index, index + length));
  }
  for (int index = 0; index + length <= b.length; index += 1) {
    if (windows.contains(b.substring(index, index + length))) {
      return true;
    }
  }
  return false;
}

Map<String, Object?> _asObjectMap(Object? decoded) {
  final Map<String, Object?> out = <String, Object?>{};
  if (decoded is Map) {
    decoded.forEach((Object? key, Object? value) {
      out[key.toString()] = value;
    });
  }
  return out;
}

Future<bool> _canConnect(int port) async {
  try {
    final Socket socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(milliseconds: 400),
    );
    socket.destroy();
    return true;
  } on Object {
    return false;
  }
}

Future<List<int>> _httpGet(Uri uri) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client.getUrl(uri);
    final HttpClientResponse response = await request.close();
    final List<int> body = await response.fold<List<int>>(
      <int>[],
      (List<int> acc, List<int> chunk) => acc..addAll(chunk),
    );
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('GET $uri -> ${response.statusCode}');
    }
    return body;
  } finally {
    client.close(force: true);
  }
}

Future<int> _httpPut(Uri uri, List<int> body) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client.putUrl(uri);
    request.contentLength = body.length;
    request.add(body);
    final HttpClientResponse response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

SyncOp _op(String id, int lamport, {String title = 'record'}) {
  return SyncOp(
    entityTable: 'note',
    entityId: id,
    op: 'upsert',
    payload: <String, Object?>{'title': title, 'body': 'body-$id'},
    lamport: lamport,
    deviceId: _myDeviceId,
    createdAt: 1700000000000 + lamport,
  );
}

WebDavTransport _transport(
  WebDavFixture fixture, {
  String machineCode = _me,
  String deviceId = _myDeviceId,
  String peerMachineCode = _peer,
  Uint8List? sessionKey,
  String displayName = 'G9 laptop',
}) {
  return WebDavTransport(
    rootUri: fixture.rootUri,
    deviceId: deviceId,
    machineCode: machineCode,
    peerMachineCode: peerMachineCode,
    sessionKey: sessionKey ?? _sessionKey,
    displayName: displayName,
    timeout: const Duration(seconds: 5),
  );
}

Future<String> _sealText(Uint8List key, SyncRequest request) async {
  final EncryptedPayload payload = await seal(
    key,
    Uint8List.fromList(utf8.encode(jsonEncode(request.toJson()))),
  );
  return payload.encode();
}

// ---------------------------------------------------------------------------
// J1 fixture start/stop
// ---------------------------------------------------------------------------

Future<void> _j1() async {
  final WebDavFixture fixture = WebDavFixture();
  final List<int> ports = <int>[];
  try {
    for (int round = 1; round <= 3; round += 1) {
      await fixture.start();
      final int port = fixture.port;
      ports.add(port);
      final Uri root = fixture.rootUri;
      _check(
        'J1.round$round.port_ready',
        port > 0 && root.toString() == 'http://127.0.0.1:$port/dav/',
        'port=$port root=$root',
      );
      _check(
        'J1.round$round.accepts_while_up',
        await _canConnect(port),
        'port $port did not accept a connection while the fixture was up',
      );
      await fixture.stop();
      _check(
        'J1.round$round.refuses_after_stop',
        !(await _canConnect(port)),
        'port $port still accepted a connection after stop()',
      );
    }
    _check(
      'J1.restart_no_residue',
      fixture.files().isEmpty,
      'files left over after restart cycles: ${fixture.files().keys.toList()}',
    );
    stdout.writeln('G9_J1_PORTS=${ports.join(',')}');
    stdout.writeln('G9_J1_ROUNDS=${ports.length}');
    stdout.writeln('G9_J1_RESIDUE_FILES=${fixture.files().length}');
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J2 device.json byte-for-byte round trip
// ---------------------------------------------------------------------------

Future<void> _j2() async {
  final WebDavFixture fixture = WebDavFixture();
  try {
    await fixture.start();
    final WebDavTransport transport = _transport(fixture);
    try {
      final HelloResult hello = await transport.hello();
      _check('J2.hello_ok', hello.ok, 'hello.ok=${hello.ok}');
      _expect('J2.hello_machine_code', hello.machineCode, _me);

      const String devicePath = '$_peersPrefix/$_me/device.json';
      final Map<String, List<int>> files = fixture.files();
      _check(
        'J2.device_json_present',
        files.containsKey(devicePath),
        'missing $devicePath; present=${files.keys.toList()}',
      );
      final List<int> stored = await fixture.read(devicePath);
      final List<int> reread = await fixture.read(devicePath);
      _check(
        'J2.device_json_stable',
        _bytesEqual(stored, reread),
        'two reads of $devicePath differ (${stored.length}/${reread.length})',
      );
      final Map<String, Object?> json = _asObjectMap(jsonDecode(utf8.decode(stored)));
      _expect('J2.deviceId', json['deviceId'], _myDeviceId);
      _expect('J2.machineCode', json['machineCode'], _me);
      _expect('J2.displayName', json['displayName'], 'G9 laptop');
      _expect('J2.protocolVersion', json['protocolVersion'], protocolVersion);
      _expect('J2.spoolVersion', json['spoolVersion'], webDavSpoolVersion);
      stdout.writeln('G9_J2_DEVICE_JSON_BYTES=${stored.length}');
      stdout.writeln('G9_J2_DEVICE_JSON_SHA256=${_sha256Hex(stored)}');

      // Binary round trip through the wire (bytes 0..255 are not valid UTF-8,
      // so this also proves no encoding layer rewrites the payload).
      final List<int> payload = List<int>.generate(256, (int index) => index);
      final Uri probe = fixture.uriFor('$_peersPrefix/$_me/g9_roundtrip.bin');
      final int putStatus = await _httpPut(probe, payload);
      _check(
        'J2.raw_put_status',
        putStatus == HttpStatus.created || putStatus == HttpStatus.noContent,
        'PUT $probe -> $putStatus',
      );
      final List<int> fetched = await _httpGet(probe);
      _check(
        'J2.raw_roundtrip_bytes',
        _bytesEqual(fetched, payload),
        'round trip changed the payload (${fetched.length}/${payload.length})',
      );
      _expect('J2.raw_roundtrip_sha256', _sha256Hex(fetched), _sha256Hex(payload));
      stdout.writeln('G9_J2_ROUNDTRIP_BYTES=${payload.length}');

      // Bad sample: one flipped byte must be visible to the comparator.
      final List<int> bad = List<int>.of(fetched);
      bad[bad.length - 1] = (bad[bad.length - 1] + 1) % 256;
      _check(
        'J2.bad_sample_detected',
        !_bytesEqual(fetched, bad),
        'a single flipped byte was not detected',
      );
      _check(
        'J2.bad_sample_sha256',
        _sha256Hex(fetched) != _sha256Hex(bad),
        'a single flipped byte kept the same digest',
      );
      stdout.writeln('G9_J2_BAD_SHA256=${_sha256Hex(bad)}');
    } finally {
      transport.close();
    }
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J3 batch upload: .part -> MOVE, length + sha256 on read back
// ---------------------------------------------------------------------------

Future<void> _j3() async {
  final WebDavFixture fixture = WebDavFixture();
  try {
    await fixture.start();
    final WebDavTransport transport = _transport(fixture);
    try {
      const SyncCursor cursor = SyncCursor(lamport: 2, deviceId: _myDeviceId);
      final SyncResult first = await transport.sync(
        cursor: cursor,
        ops: <SyncOp>[_op('n1', 1), _op('n2', 2)],
      );
      _check('J3.first_sync_ok', first.ok, 'sync.ok=${first.ok}');
      _expect('J3.first_ops_pulled', first.ops.length, 0);

      const String outDir = '$_peersPrefix/$_me/out/$_peer';
      const String batchPath = '$outDir/000001.fluxop';
      final Map<String, List<int>> files = fixture.files();
      _expect('J3.out_names', _namesUnder(files, outDir).join(','), '000001.fluxop');
      _check('J3.batch_present', files.containsKey(batchPath), 'missing $batchPath');
      final List<int> sealed = await fixture.read(batchPath);
      final String sha = _sha256Hex(sealed);

      final List<String> log = fixture.requestLog();
      final int puts = log.where((String line) => line.startsWith('PUT ')).length;
      final int moves = log.where((String line) => line.startsWith('MOVE ')).length;
      final bool putPart = log.any(
        (String line) => line.startsWith('PUT ') && line.endsWith('.part'),
      );
      _check('J3.put_temp_first', putPart, 'no PUT of a *.part name in the request log');
      _check('J3.move_used', moves >= 1, 'MOVE count=$moves');
      _check('J3.put_count', puts >= 2, 'PUT count=$puts (expected .part then final)');

      final List<int> fetched = await _httpGet(fixture.uriFor(batchPath));
      _expect('J3.readback_length', fetched.length, sealed.length);
      _expect('J3.readback_sha256', _sha256Hex(fetched), sha);
      _check(
        'J3.readback_bytes',
        _bytesEqual(fetched, sealed),
        'read back bytes differ from the stored batch',
      );

      final EncryptedPayload payload = EncryptedPayload.decode(utf8.decode(sealed));
      final SyncRequest request = SyncRequest.fromJson(
        _asObjectMap(jsonDecode(utf8.decode(await open(_sessionKey, payload)))),
      );
      _expect('J3.sealed_cursor_lamport', request.cursor.lamport, 2);
      _expect(
        'J3.sealed_op_ids',
        request.ops.map((SyncOp op) => op.entityId).join(','),
        'n1,n2',
      );

      final List<String> parts = files.keys
          .where((String key) => key.endsWith('.part'))
          .toList();
      _check('J3.no_part_residue', parts.isEmpty, 'residue=$parts');

      final SyncResult second = await transport.sync(
        cursor: cursor,
        ops: <SyncOp>[_op('n3', 3)],
      );
      _check('J3.second_sync_ok', second.ok, 'second sync.ok=${second.ok}');
      _expect(
        'J3.second_out_names',
        _namesUnder(fixture.files(), outDir).join(','),
        '000001.fluxop,000002.fluxop',
      );

      // Bad sample: a corrupted upload body must not keep the same digest.
      final List<int> corrupted = List<int>.of(sealed);
      corrupted[corrupted.length - 1] = (corrupted[corrupted.length - 1] ^ 0x01) & 0xFF;
      _check(
        'J3.bad_sample_detected',
        _sha256Hex(corrupted) != sha,
        'a corrupted .part body kept digest $sha',
      );
      _check(
        'J3.bad_sample_length',
        corrupted.length == sealed.length,
        'corruption changed the length, so only length would be checked',
      );
      stdout.writeln('G9_J3_BATCH_BYTES=${sealed.length}');
      stdout.writeln('G9_J3_BATCH_SHA256=$sha');
      stdout.writeln('G9_J3_BAD_SHA256=${_sha256Hex(corrupted)}');
      stdout.writeln('G9_J3_PUT_COUNT=$puts');
      stdout.writeln('G9_J3_MOVE_COUNT=$moves');
    } finally {
      transport.close();
    }
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J4 peer pulls this device's batch, opening it with the pairing-derived key
// ---------------------------------------------------------------------------

Future<void> _j4() async {
  final WebDavFixture fixture = WebDavFixture();
  try {
    await fixture.start();
    final Uint8List pairKey = await webDavPairKey(
      _pairPassword,
      webDavPairSalt(_me, _peer),
    );
    final Uint8List peerKey = await webDavPairKey(
      _pairPassword,
      webDavPairSalt(_peer, _me),
    );
    _check(
      'J4.pair_key_symmetric',
      _bytesEqual(pairKey, peerKey),
      'argument order changed the derived key',
    );
    final WebDavTransport mine = _transport(fixture, sessionKey: pairKey);
    try {
      const SyncCursor cursor = SyncCursor(lamport: 5, deviceId: _myDeviceId);
      final SyncResult pushed = await mine.sync(
        cursor: cursor,
        ops: <SyncOp>[_op('q1', 5)],
      );
      _check('J4.push_ok', pushed.ok, 'push sync.ok=${pushed.ok}');

      const String batchPath = '$_peersPrefix/$_me/out/$_peer/000001.fluxop';
      final Map<String, List<int>> files = fixture.files();
      _check('J4.batch_published', files.containsKey(batchPath), 'missing $batchPath');
      final List<int> published = await fixture.read(batchPath);

      final EncryptedPayload payload = EncryptedPayload.decode(
        utf8.decode(published),
      );
      final SyncRequest opened = SyncRequest.fromJson(
        _asObjectMap(jsonDecode(utf8.decode(await open(pairKey, payload)))),
      );
      _expect(
        'J4.peer_opens_op_ids',
        opened.ops.map((SyncOp op) => op.entityId).join(','),
        'q1',
      );
      stdout.writeln('G9_J4_PAIR_KEY_CHECK=${await webDavPairKeyCheck(pairKey)}');
      stdout.writeln('G9_J4_BATCH_BYTES=${published.length}');

      // The relay hop must be performed by the receiver's own sync(): B81-W9
      // makes sync() read the peer's outbox (`<me>/out/<peer>`) and copy the
      // bytes into the receiver's inbox (`<peer>/in/<me>`). The gate must NOT
      // writeRaw that hop any more -- doing so hid a broken data channel and is
      // exactly the W8 false green this check replaces.
      const String peerInbox = '$_peersPrefix/$_peer/in/$_me';
      const String ownOutbox = '$_peersPrefix/$_me/out/$_peer';

      final WebDavTransport peer = _transport(
        fixture,
        machineCode: _peer,
        deviceId: 'device-peer',
        peerMachineCode: _me,
        sessionKey: peerKey,
        displayName: 'G9 desktop',
      );
      final int mark = fixture.requests().length;
      try {
        final SyncResult pulled = await peer.sync(
          cursor: SyncCursor.empty,
          ops: const <SyncOp>[],
        );
        _check('J4.peer_pull_ok', pulled.ok, 'peer sync.ok=${pulled.ok}');
        _expect(
          'J4.peer_pull_op_ids',
          pulled.ops.map((SyncOp op) => op.entityId).join(','),
          'q1',
        );
        _expect('J4.peer_pull_lamport', pulled.cursor.lamport, 5);

        // The copy must exist in the receiver's own inbox and be byte-identical
        // to what the sender published; otherwise "pull" could still be reading
        // something the gate planted.
        final Map<String, List<int>> after = fixture.files();
        _check(
          'J4.peer_inbox_copy_exists',
          after.containsKey('$peerInbox/000001.fluxop'),
          'peer sync did not copy the batch into $peerInbox',
        );
        if (after.containsKey('$peerInbox/000001.fluxop')) {
          final List<int> shipped = await fixture.read('$peerInbox/000001.fluxop');
          _check(
            'J4.peer_inbox_copy_bytes',
            _bytesEqual(shipped, published),
            'inbox copy is not byte-identical to $ownOutbox/000001.fluxop',
          );
        }

        // The receiver must never write into the sender's subtree.
        final List<String> peerWrites = <String>[];
        for (final WebDavRequestRecord record
            in fixture.requests().sublist(mark)) {
          if (record.method == 'GET' ||
              record.method == 'PROPFIND' ||
              record.method == 'OPTIONS' ||
              record.method == 'HEAD') {
            continue;
          }
          if (record.path.contains('/peers/$_me/')) {
            peerWrites.add('${record.method} ${record.path}');
          }
        }
        _check(
          'J4.peer_read_only_subtree',
          peerWrites.isEmpty,
          'peer wrote into peers/<me>/: ${peerWrites.join('; ')}',
        );
        _check(
          'J4.peer_read_source_outbox',
          fixture
              .requests()
              .sublist(mark)
              .any(
                (WebDavRequestRecord record) =>
                    record.method == 'GET' &&
                    record.path.contains('/peers/$_me/out/$_peer/'),
              ),
          'peer never GET the sender outbox; pull must not come from a planted file',
        );

        stdout.writeln('G9_J4_PEER_PULLED_OPS=${pulled.ops.length}');
        stdout.writeln('G9_J4_PEER_INBOX_BYTES=${after['$peerInbox/000001.fluxop']?.length ?? 0}');
        stdout.writeln('G9_J4_PEER_WRITES_ON_SENDER=${peerWrites.length}');
      } finally {
        peer.close();
      }

      // Bad sample 1: a wrong password derives a key that cannot open the batch.
      final Uint8List wrongKey = await webDavPairKey(
        'g9-wrong-password',
        webDavPairSalt(_me, _peer),
      );
      bool openFailed = false;
      String openError = '';
      try {
        await open(wrongKey, payload);
      } on Object catch (error) {
        openFailed = true;
        openError = error.runtimeType.toString();
      }
      _check('J4.bad_sample_wrong_key', openFailed, 'wrong key opened the payload');
      stdout.writeln('G9_J4_WRONG_KEY_ERROR=$openError');

      // Bad sample 2: a peer holding the wrong key must fail loudly on pull.
      final WebDavTransport wrongPeer = _transport(
        fixture,
        machineCode: _peer,
        deviceId: 'device-peer',
        peerMachineCode: _me,
        sessionKey: wrongKey,
        displayName: 'G9 desktop',
      );
      try {
        bool pullFailed = false;
        String pullError = '';
        try {
          await wrongPeer.sync(cursor: SyncCursor.empty, ops: const <SyncOp>[]);
        } on Object catch (error) {
          pullFailed = true;
          pullError = error.runtimeType.toString();
        }
        _check(
          'J4.bad_sample_wrong_key_pull',
          pullFailed,
          'wrong-key peer pulled the batch without an error',
        );
        _check(
          'J4.bad_sample_error_type',
          pullError == 'SyncCryptoException',
          'expected SyncCryptoException, got $pullError',
        );
        stdout.writeln('G9_J4_WRONG_KEY_PULL_ERROR=$pullError');
      } finally {
        wrongPeer.close();
      }
    } finally {
      mine.close();
    }
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J5 idempotency of a replayed batch
// ---------------------------------------------------------------------------

Future<String> _snapshot(FluxLogDatabase db, List<String> tables) async {
  final StringBuffer buffer = StringBuffer();
  for (final String table in tables) {
    final rows = await db
        .customSelect('SELECT * FROM "$table" ORDER BY id')
        .get();
    buffer.writeln('#$table:${rows.length}');
    for (final row in rows) {
      final List<String> keys = row.data.keys.toList()..sort();
      buffer.writeln(keys.map((String k) => '$k=${row.data[k]}').join('|'));
    }
  }
  return buffer.toString();
}

Future<int> _count(FluxLogDatabase db, String table) async {
  final row =
      await db.customSelect('SELECT COUNT(*) AS n FROM "$table"').getSingle();
  return (row.data['n'] as int?) ?? -1;
}

Future<List<SyncOp>> _readOps(FluxLogDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT entity_table, entity_id, op, payload, lamport, device_id, '
        'created_at FROM oplog ORDER BY id',
      )
      .get();
  final List<SyncOp> ops = <SyncOp>[];
  for (final row in rows) {
    final Map<String, Object?> data = row.data;
    final String? rawPayload = data['payload'] as String?;
    final Object? decoded = rawPayload == null ? null : jsonDecode(rawPayload);
    ops.add(
      SyncOp(
        entityTable: data['entity_table'] as String,
        entityId: data['entity_id'] as String,
        op: data['op'] as String,
        payload: decoded is Map<String, Object?>
            ? decoded
            : <String, Object?>{},
        lamport: data['lamport'] as int,
        deviceId: data['device_id'] as String,
        createdAt: data['created_at'] as int,
      ),
    );
  }
  return ops;
}

Future<void> _j5() async {
  const List<String> tables = <String>['day_log', 'plan_item', 'todo'];
  FluxLogDatabase? dbA;
  FluxLogDatabase? dbB;
  FluxLogDatabase? dbC;
  try {
    dbA = openInMemoryFluxLogDatabase();
    final FluxLogRepositories reposA =
        FluxLogRepositories(dbA, deviceId: 'g9-device-a');
    final DayLogData day = await reposA.dayLog.ensureByDate('2026-12-12');
    await reposA.dayLog.setMode(day.id, 'minimal');
    await reposA.planItem.create(
      date: '2026-12-12',
      title: 'G9 idempotency plan item',
    );
    final String todoId = await reposA.todo.create(title: 'G9 idempotency todo');
    await reposA.todo.markDone(todoId);

    final List<SyncOp> ops = await _readOps(dbA);
    stdout.writeln('G9_J5_BATCH_OPS=${ops.length}');
    _check('J5.batch_size', ops.length >= 3, 'batch too small: ${ops.length}');

    dbB = openInMemoryFluxLogDatabase();
    final OplogWriter writerB = OplogWriter(dbB, deviceId: 'g9-device-b');
    final SyncEngine engineB = SyncEngine(
      db: dbB,
      oplogWriter: writerB,
      peerStore: PeerStore(dbB, oplogWriter: writerB),
    );
    final RemoteApplyResult first = await engineB.applyRemoteOps(
      peerId: 'g9-device-a',
      ops: ops,
    );
    final String afterFirst = await _snapshot(dbB, tables);
    final int conflictsFirst = await _count(dbB, 'sync_conflict');
    final List<String> rowCounts = <String>[];
    for (final String table in tables) {
      rowCounts.add('$table:${await _count(dbB, table)}');
    }
    stdout.writeln('G9_J5_APPLIED_1=${first.applied}');
    stdout.writeln('G9_J5_CONFLICTS_1=${first.conflicts}');
    stdout.writeln('G9_J5_BIZ_ROWS=${rowCounts.join(',')}');
    _check('J5.first_apply_applied', first.applied > 0, 'applied=${first.applied}');
    _expect('J5.first_apply_conflicts', first.conflicts, 0);

    final RemoteApplyResult second = await engineB.applyRemoteOps(
      peerId: 'g9-device-a',
      ops: ops,
    );
    final String afterSecond = await _snapshot(dbB, tables);
    final int conflictsSecond = await _count(dbB, 'sync_conflict');
    stdout.writeln('G9_J5_APPLIED_2=${second.applied}');
    stdout.writeln('G9_J5_CONFLICTS_2=${second.conflicts}');
    stdout.writeln('G9_J5_ORDER_SAME=${afterSecond == afterFirst ? 1 : 0}');
    _expect('J5.second_apply_applied', second.applied, 0);
    _expect('J5.second_apply_conflicts', second.conflicts, first.conflicts);
    _expect('J5.conflict_rows_unchanged', conflictsSecond, conflictsFirst);
    _check(
      'J5.replay_is_noop',
      afterSecond == afterFirst,
      'business content changed on replay',
    );

    // Bad sample: a database that never received the batch must differ, so the
    // snapshot comparison above cannot be vacuously true.
    dbC = openInMemoryFluxLogDatabase();
    final String neverApplied = await _snapshot(dbC, tables);
    _check(
      'J5.bad_sample_zero_apply_differs',
      neverApplied != afterFirst,
      'a zero-apply database produced the same snapshot as an applied one',
    );
    stdout.writeln('G9_J5_EMPTY_SAME=${neverApplied == afterFirst ? 1 : 0}');
  } finally {
    for (final FluxLogDatabase? db in <FluxLogDatabase?>[dbA, dbB, dbC]) {
      try {
        await db?.close();
      } on Object {
        // best effort close
      }
    }
  }
}

// ---------------------------------------------------------------------------
// J6 ciphertext self-evidence
// ---------------------------------------------------------------------------

Future<void> _j6() async {
  const String marker = 'PLAINTEXT-MARKER-g9-4b7c1e2d-8f6a-4d3b-9c0e-1a2b3c4d5e6f';
  final WebDavFixture fixture = WebDavFixture();
  try {
    await fixture.start();
    final WebDavTransport transport = _transport(fixture);
    try {
      final List<SyncOp> ops = <SyncOp>[_op('secret-note', 1, title: marker)];
      const SyncCursor cursor = SyncCursor(lamport: 1, deviceId: _myDeviceId);
      final SyncResult result = await transport.sync(cursor: cursor, ops: ops);
      _check('J6.sync_ok', result.ok, 'sync.ok=${result.ok}');

      const String outPath = '$_peersPrefix/$_me/out/$_peer/000001.fluxop';
      final Map<String, List<int>> files = fixture.files();
      _check('J6.batch_present', files.containsKey(outPath), 'missing $outPath');
      final List<int> sealed = await fixture.read(outPath);
      final String cipherText = latin1.decode(sealed);
      final String plainText = jsonEncode(
        SyncRequest(v: protocolVersion, cursor: cursor, ops: ops).toJson(),
      );

      final bool cipherHitsPlain = _sharesRun(cipherText, plainText, 32);
      _check(
        'J6.no_shared_run',
        !cipherHitsPlain,
        'ciphertext shares a >= 32 byte run with the plaintext JSON',
      );
      _check(
        'J6.marker_absent',
        !cipherText.contains(marker),
        'plaintext marker found verbatim in the server-side bytes',
      );
      // Reverse sample: the sampler itself must be able to hit.
      _check(
        'J6.sampler_can_hit',
        _sharesRun(plainText, plainText, 32),
        'the 32 byte window sampler reported no hit on identical text',
      );
      stdout.writeln('G9_J6_CIPHER_BYTES=${sealed.length}');
      stdout.writeln('G9_J6_PLAIN_BYTES=${plainText.length}');
      stdout.writeln('G9_J6_SHARED_RUN=${cipherHitsPlain ? 1 : 0}');
      stdout.writeln('G9_J6_SAMPLER_HIT=${_sharesRun(plainText, plainText, 32) ? 1 : 0}');
    } finally {
      transport.close();
    }
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J7 four distinguishable failure codes
// ---------------------------------------------------------------------------

Future<void> _j7() async {
  const Map<WebDavFault, SyncErrorKind> samples =
      <WebDavFault, SyncErrorKind>{
    WebDavFault.unauthorized: SyncErrorKind.unauthorized,
    WebDavFault.forbidden: SyncErrorKind.forbidden,
    WebDavFault.notFound: SyncErrorKind.notFound,
    WebDavFault.insufficientStorage: SyncErrorKind.insufficientStorage,
  };
  final WebDavFixture fixture = WebDavFixture();
  try {
    await fixture.start();
    final Set<String> seen = <String>{};
    for (final MapEntry<WebDavFault, SyncErrorKind> sample in samples.entries) {
      fixture.setFault(sample.key);
      final WebDavTransport transport = _transport(fixture);
      try {
        String kind = '';
        String error = '';
        try {
          await transport.sync(
            cursor: SyncCursor.empty,
            ops: <SyncOp>[_op('e1', 1)],
          );
        } on SyncChannelException catch (exception) {
          kind = exception.kind.name;
          error = exception.runtimeType.toString();
        } on Object catch (exception) {
          error = exception.runtimeType.toString();
        }
        _expect('J7.${sample.key.name}.kind', kind, sample.value.name);
        _check(
          'J7.${sample.key.name}.error_type',
          error == 'SyncChannelException',
          'expected SyncChannelException, got $error',
        );
        seen.add(kind);
        stdout.writeln('G9_J7_${sample.key.name.toUpperCase()}=$kind');
      } finally {
        transport.close();
      }
    }
    _expect('J7.distinct_kinds', seen.length, 4);

    // Bad sample: with no injection the 507 kind must be unreachable, which
    // proves the four kinds above came from the injection path.
    fixture.setFault(WebDavFault.none);
    final WebDavTransport healthy = _transport(fixture);
    try {
      final SyncResult ok = await healthy.sync(
        cursor: SyncCursor.empty,
        ops: <SyncOp>[_op('ok1', 1)],
      );
      _check('J7.healthy_after_faults', ok.ok, 'sync.ok=${ok.ok}');
      String kind = '';
      try {
        await WebDavTransport(
          rootUri: Uri.parse('http://127.0.0.1:${fixture.port}/dav/'),
          deviceId: _myDeviceId,
          machineCode: _me,
          peerMachineCode: _peer,
          sessionKey: _sessionKey,
          timeout: const Duration(seconds: 5),
          supportsMoveRename: false,
        ).sync(cursor: SyncCursor.empty, ops: <SyncOp>[_op('ok2', 2)]);
      } on SyncChannelException catch (exception) {
        kind = exception.kind.name;
      }
      _check(
        'J7.no_fault_no_storage_error',
        kind != SyncErrorKind.insufficientStorage.name,
        'insufficientStorage with no injected fault',
      );
      stdout.writeln('G9_J7_NO_FAULT_KIND=${kind.isEmpty ? '(none)' : kind}');
    } finally {
      healthy.close();
    }
  } finally {
    await fixture.stop();
  }
}

// ---------------------------------------------------------------------------
// J8 offline: local database still usable, failure kind readable
// ---------------------------------------------------------------------------

Future<void> _j8() async {
  final WebDavFixture fixture = WebDavFixture();
  FluxLogDatabase? db;
  try {
    await fixture.start();
    final WebDavTransport transport = _transport(fixture);
    try {
      final SyncResult online = await transport.sync(
        cursor: SyncCursor.empty,
        ops: <SyncOp>[_op('z0', 1)],
      );
      _check(
        'J8.online_not_unreachable',
        online.ok,
        'online sync failed, so the offline sample below would be meaningless',
      );

      await fixture.stop();

      db = openInMemoryFluxLogDatabase();
      final FluxLogRepositories repos =
          FluxLogRepositories(db, deviceId: 'g9-device-offline');
      final String todoId = await repos.todo.create(title: 'G9 offline todo');
      await repos.todo.markDone(todoId);
      final int todoRows = await _count(db, 'todo');
      final rows = await db
          .customSelect('SELECT title, status FROM todo ORDER BY id')
          .get();
      _expect('J8.local_write_rows', todoRows, 1);
      _check(
        'J8.local_read_back',
        rows.isNotEmpty && '${rows.first.data['title']}' == 'G9 offline todo',
        'local read back did not return the written row: $rows',
      );
      _check(
        'J8.local_mark_done_visible',
        rows.isNotEmpty && '${rows.first.data['status']}' == 'done',
        'markDone was not readable offline: $rows',
      );
      stdout.writeln('G9_J8_LOCAL_TODO_ROWS=$todoRows');

      String kind = '';
      String error = '';
      try {
        await transport.sync(
          cursor: SyncCursor.empty,
          ops: <SyncOp>[_op('z1', 2)],
        );
      } on SyncChannelException catch (exception) {
        kind = exception.kind.name;
        error = exception.runtimeType.toString();
      } on Object catch (exception) {
        error = exception.runtimeType.toString();
      }
      _check(
        'J8.offline_kind_readable',
        kind == SyncErrorKind.unreachable.name ||
            kind == SyncErrorKind.timeout.name,
        'expected unreachable/timeout, got kind="$kind" error="$error"',
      );
      _check(
        'J8.offline_error_type',
        error == 'SyncChannelException',
        'expected SyncChannelException, got $error',
      );
      stdout.writeln('G9_J8_OFFLINE_KIND=${kind.isEmpty ? '(none)' : kind}');
    } finally {
      transport.close();
    }
  } finally {
    await fixture.stop();
    try {
      await db?.close();
    } on Object {
      // best effort close
    }
  }
}

Future<void> main(List<String> args) async {
  final String workDir = args.isNotEmpty ? args[0] : '';
  stdout.writeln('G9_WORKDIR=${workDir.isEmpty ? '(none)' : workDir}');
  try {
    await _j1();
    await _j2();
    await _j3();
    await _j4();
    await _j5();
    await _j6();
    await _j7();
    await _j8();
  } on Object catch (error, stack) {
    stdout.writeln('G9_DART_FATAL=${error.runtimeType}: $error');
    stdout.writeln('G9_DART_FATAL_STACK=${stack.toString().split('\n').first}');
    _violations.add('fatal');
  }

  stdout.writeln('G9_VIOLATION_COUNT=${_violations.length}');
  exit(_violations.isEmpty ? 0 : 1);
}
