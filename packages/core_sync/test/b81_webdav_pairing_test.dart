// ignore_for_file: public_member_api_docs

import 'dart:convert';

import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:test/test.dart';

import 'support/webdav_fixture_server.dart';

/// Machine code of this device (already normalized, 16 characters).
const String _localCode = 'AAAABBBBCCCCDDDD';

/// Machine code of the remote peer (already normalized).
const String _peerCode = '1111222233334444';

/// Shared pairing password used by the happy-path cases.
const String _password = 'S3cret-Passw0rd';

/// Directory layout prefix published by the WebDAV channel.
const String _layout = 'fluxlog/v1';

/// Deterministic stand-in for the platform key store.
///
/// XORs every byte with `0x5A` and returns a constant salt, so a stored cipher
/// text is provably different from the clear text while [unprotect] stays
/// reversible.
final class _XorProtector implements LocalSecretProtector {
  @override
  Future<ProtectedSecret> protect(String plainText) async {
    return ProtectedSecret(
      cipher: Uint8List.fromList(
        utf8.encode(plainText).map((int byte) => byte ^ 0x5A).toList(),
      ),
      salt: Uint8List.fromList(<int>[1, 2, 3, 4]),
    );
  }

  @override
  Future<String> unprotect({
    required Uint8List cipher,
    required Uint8List salt,
  }) async {
    return utf8.decode(cipher.map((int byte) => byte ^ 0x5A).toList());
  }
}

/// Client stub used only to prove the LAN pairing path is still intact.
///
/// Echoes the requested machine code so the caller's echo check passes, and
/// derives a unique device id from it.
final class _StubClient extends SyncClient {
  @override
  Future<PairResult> pair({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String deviceId,
    String displayName = '',
  }) async {
    return PairResult.ok(
      deviceId: 'peer-$machineCode',
      machineCode: machineCode,
      salt: base64Encode(<int>[1, 2, 3, 4]),
      sessionKey: Uint8List.fromList(List<int>.filled(sessionKeyLength, 7)),
    );
  }
}

/// Matches a [PairingException] carrying [code].
Matcher _pairingCode(String code) {
  return throwsA(
    isA<PairingException>().having(
      (PairingException e) => e.code,
      'code',
      code,
    ),
  );
}

/// Matches a [SyncChannelException] carrying [kind] and [statusCode].
Matcher _channelError(SyncErrorKind kind, int statusCode) {
  return throwsA(
    isA<SyncChannelException>()
        .having((SyncChannelException e) => e.kind, 'kind', kind)
        .having((SyncChannelException e) => e.statusCode, 'status', statusCode),
  );
}

/// Matches the database rejecting a row for a uniqueness violation.
final Matcher _uniqueViolation = throwsA(
  predicate<Object>(
    (Object error) => error.toString().toLowerCase().contains('unique'),
    'a uniqueness violation',
  ),
);

/// A peer row with sensible defaults, for direct inserts.
SyncPeerRow _row({
  required String id,
  required String machineCode,
  String transport = 'lan',
  String secretHash = '',
  String secretSalt = '',
}) {
  return SyncPeerRow(
    id: id,
    displayName: '',
    machineCode: machineCode,
    secretHash: secretHash,
    secretSalt: secretSalt,
    transport: transport,
    lastHost: '',
    lastPort: 0,
    cursorLamport: 0,
    cursorDeviceId: '',
    lastSyncAt: 0,
    createdAt: 1,
    updatedAt: 1,
    deletedAt: null,
    originDeviceId: 'dev-a',
    rev: 1,
  );
}

/// Inserts [row] straight into `sync_peer`, bypassing [PeerStore.upsertPeer]
/// (which would rebind instead of surfacing the unique constraint).
Future<void> _insertRaw(FluxLogDatabase db, SyncPeerRow row) {
  return db.into(db.syncPeer).insert(
        SyncPeerCompanion.insert(
          id: row.id,
          machineCode: row.machineCode,
          secretHash: row.secretHash,
          secretSalt: row.secretSalt,
          transport: Value<String>(row.transport),
          createdAt: row.createdAt,
          updatedAt: row.updatedAt,
          originDeviceId: row.originDeviceId,
        ),
      );
}

/// Publishes the peer's side of the handshake, computed independently.
Future<void> _publishPeerFile(
  WebDavFixture fixture, {
  String password = _password,
  String? keyCheck,
}) async {
  final Uint8List salt = webDavPairSalt(_localCode, _peerCode);
  final Uint8List key = await webDavPairKey(password, salt);
  final String check = keyCheck ?? await webDavPairKeyCheck(key);
  await fixture.writeRaw(
    '$_layout/peers/$_peerCode/pair/$_localCode.json',
    utf8.encode(
      jsonEncode(<String, Object?>{
        'salt': base64Encode(salt),
        'keyCheck': check,
        'displayName': 'peer',
        'updatedAt': 1,
      }),
    ),
  );
}

/// Publishes the peer's `device.json` (identity card of the peer).
Future<void> _publishDeviceFile(
  WebDavFixture fixture, {
  String deviceId = 'peer-dev',
  String machineCode = _peerCode,
}) async {
  await fixture.writeRaw(
    '$_layout/peers/$_peerCode/device.json',
    utf8.encode(
      jsonEncode(<String, Object?>{
        'deviceId': deviceId,
        'machineCode': machineCode,
        'displayName': 'peer',
        'protocolVersion': 1,
        'spoolVersion': 1,
        'updatedAt': 1,
      }),
    ),
  );
}

void main() {
  group('deterministic pairing salt', () {
    test('is byte-identical when the two machine codes are swapped', () {
      final Uint8List forward = webDavPairSalt(_localCode, _peerCode);
      final Uint8List backward = webDavPairSalt(_peerCode, _localCode);

      expect(forward, equals(backward));
      expect(forward.length, keySaltLength);
      expect(
        webDavPairSalt(_localCode, '9999888877776666'),
        isNot(equals(forward)),
      );
    });

    test('ignores grouping dashes and case', () {
      expect(
        webDavPairSalt('aaaa-bbbb-cccc-dddd', _peerCode),
        equals(webDavPairSalt(_localCode, _peerCode)),
      );
    });

    test('key check is stable per password and differs across passwords',
        () async {
      final Uint8List salt = webDavPairSalt(_localCode, _peerCode);
      final Uint8List same = await webDavPairKey(_password, salt);
      final Uint8List again = await webDavPairKey(_password, salt);
      final Uint8List other = await webDavPairKey('other-password', salt);

      expect(await webDavPairKeyCheck(same), equals(await webDavPairKeyCheck(again)));
      expect(
        await webDavPairKeyCheck(same),
        isNot(equals(await webDavPairKeyCheck(other))),
      );
    });
  });

  group('pairOverWebDav', () {
    late WebDavFixture fixture;
    late FluxLogDatabase db;
    late OplogWriter writer;
    late PairingService pairing;

    setUp(() async {
      fixture = WebDavFixture();
      await fixture.start();
      db = openInMemoryFluxLogDatabase();
      writer = OplogWriter(db, deviceId: 'dev-a');
      pairing = PairingService(db: db, oplogWriter: writer);
    });

    tearDown(() async {
      await fixture.stop();
      await db.close();
    });

    test('stores a webdav peer when both ends used the same password',
        () async {
      await _publishPeerFile(fixture);
      await _publishDeviceFile(fixture);

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        displayName: 'peer',
        remoteUser: 'alice',
        remotePassword: 'dav-pass',
      );

      expect(outcome.peer.id, 'peer-dev');
      expect(outcome.peer.transport, 'webdav');
      expect(outcome.peer.machineCode, _peerCode);
      expect(outcome.peer.endpoint, fixture.rootUri.toString());
      expect(outcome.peer.remoteUser, 'alice');
      // B81-W6：会话密钥与配对 salt 必须落库（此前逐字写的是两个空串）。
      expect(outcome.peer.secretHash, base64Encode(outcome.sessionKey));
      expect(outcome.peer.secretSalt, isNotEmpty);
      expect(outcome.sessionKey.length, sessionKeyLength);

      final List<int> salt = webDavPairSalt(_localCode, outcome.peer.machineCode);
      expect(outcome.peer.secretSalt, base64Encode(salt));
      expect(
        outcome.sessionKey,
        equals(await webDavPairKey(_password, Uint8List.fromList(salt))),
      );
      expect(await pairing.peerStore.listPeers(), hasLength(1));
      expect(
        await fixture.exists('$_layout/peers/$_localCode/pair/$_peerCode.json'),
        isTrue,
      );
    });

    // B81-W6 · T1 好样本：配对算出来的那把 key 必须真的进库，且能被引擎取回。
    // 判据落在「库里那一行」上（回读 `sync_peer`），不是只看返回值。
    test('T1 好样本：会话密钥落库并可被 sessionKeyFromPeer 逐字节取回', () async {
      await _publishPeerFile(fixture);
      await _publishDeviceFile(fixture);

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        displayName: 'peer',
        remoteUser: 'alice',
        remotePassword: 'dav-pass',
      );

      final SyncPeerRow? stored =
          await pairing.peerStore.findById(outcome.peer.id);
      expect(stored, isNotNull, reason: '配对必须真的写下一行');
      final SyncPeerRow row = stored!;
      expect(row.secretHash, isNotEmpty, reason: 'secret_hash 不许是空串');
      expect(row.secretSalt, isNotEmpty, reason: 'secret_salt 不许是空串');
      expect(row.secretHash, base64Encode(outcome.sessionKey));
      expect(
        row.secretSalt,
        base64Encode(webDavPairSalt(_localCode, row.machineCode)),
      );

      // 同一条落库行还原出的 key，必须与配对时用的那把逐字节相等。
      expect(await sessionKeyFromPeer(row), equals(outcome.sessionKey));
      expect(await pairing.sessionKeyFor(row), equals(outcome.sessionKey));

      // 而且这同一把 key 能原样交给 WebDAV 载体（F2/F3 的关口）。
      final SyncTransport transport = createSyncTransport(
        row,
        localDeviceId: 'dev-a',
        localMachineCode: _localCode,
        sessionKey: await sessionKeyFromPeer(row),
      );
      expect(transport, isA<WebDavTransport>());
      expect((transport as WebDavTransport).sessionKey, equals(outcome.sessionKey));
    });

    // B81-W6 · T1 坏样本：把落库行的 `secret_hash` 人为清空后重跑同一判据，
    // 必须失败 —— 否则 T1 就是恒真的。
    test('T1 坏样本：清掉落库行的 secret_hash 后取回密钥必须抛 badSignature',
        () async {
      await _publishPeerFile(fixture);
      await _publishDeviceFile(fixture);

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
      );
      final SyncPeerRow before = (await pairing.peerStore.findById(outcome.peer.id))!;
      // 先证明清空之前确实是好的（否则「清空后失败」无法归因）。
      expect(await sessionKeyFromPeer(before), equals(outcome.sessionKey));

      await db.customStatement(
        "UPDATE sync_peer SET secret_hash = '' WHERE id = ?",
        <Object?>[outcome.peer.id],
      );
      final SyncPeerRow after = (await pairing.peerStore.findById(outcome.peer.id))!;
      expect(after.secretHash, isEmpty, reason: '坏样本必须真的被清空');

      await expectLater(
        sessionKeyFromPeer(after),
        _pairingCode(SyncErrorCodes.badSignature),
      );
    });

    test('falls back to webdav:<code> when the peer published no device.json',
        () async {
      await _publishPeerFile(fixture);

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
      );

      expect(outcome.peer.id, 'webdav:$_peerCode');
      expect(outcome.peer.machineCode, _peerCode);
    });

    test('rejects a missing peer file and writes nothing', () async {
      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _peerCode,
          password: _password,
        ),
        _pairingCode(SyncErrorCodes.badMachineCode),
      );

      expect(await db.select(db.syncPeer).get(), isEmpty);
    });

    test('rejects a mismatching password and writes nothing', () async {
      await _publishPeerFile(fixture, password: 'a-different-password');

      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _peerCode,
          password: _password,
        ),
        _pairingCode(SyncErrorCodes.badPassword),
      );

      expect(await db.select(db.syncPeer).get(), isEmpty);
    });

    test('rejects a peer file without keyCheck', () async {
      await _publishPeerFile(fixture, keyCheck: '');

      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _peerCode,
          password: _password,
        ),
        _pairingCode(SyncErrorCodes.badSignature),
      );
    });

    test('rejects an empty password before touching the network', () async {
      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _peerCode,
          password: '',
        ),
        _pairingCode(SyncErrorCodes.badPassword),
      );

      expect(fixture.requestCount, 0);
    });

    test('rejects malformed machine codes and self pairing', () async {
      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: 'ABC',
          peerMachineCode: _peerCode,
          password: _password,
        ),
        _pairingCode(SyncErrorCodes.badMachineCode),
      );
      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _localCode,
          password: _password,
        ),
        _pairingCode(SyncErrorCodes.badRequest),
      );

      expect(fixture.requestCount, 0);
    });

    test('sends the Basic credentials it was given', () async {
      fixture.setAuthMode(WebDavAuthMode.requireBasic);
      fixture.setCredentials(user: 'alice', password: 'dav-pass');
      await _publishPeerFile(fixture);

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        remoteUser: 'alice',
        remotePassword: 'dav-pass',
      );

      expect(outcome.peer.remoteUser, 'alice');
    });

    test('rejects a wrong WebDAV account password as unauthorized', () async {
      fixture.setAuthMode(WebDavAuthMode.requireBasic);
      fixture.setCredentials(user: 'alice', password: 'dav-pass');
      await _publishPeerFile(fixture);

      await expectLater(
        pairing.pairOverWebDav(
          rootUri: fixture.rootUri,
          localMachineCode: _localCode,
          peerMachineCode: _peerCode,
          password: _password,
          remoteUser: 'alice',
          remotePassword: 'not-the-password',
        ),
        _channelError(SyncErrorKind.unauthorized, 401),
      );

      expect(await db.select(db.syncPeer).get(), isEmpty);
    });

    test('maps 401/403/404/507 to distinct kinds and writes nothing',
        () async {
      const List<(WebDavFault, SyncErrorKind, int)> cases =
          <(WebDavFault, SyncErrorKind, int)>[
        (WebDavFault.unauthorized, SyncErrorKind.unauthorized, 401),
        (WebDavFault.forbidden, SyncErrorKind.forbidden, 403),
        (WebDavFault.notFound, SyncErrorKind.notFound, 404),
        (
          WebDavFault.insufficientStorage,
          SyncErrorKind.insufficientStorage,
          507,
        ),
      ];

      for (final (WebDavFault fault, SyncErrorKind kind, int status) in cases) {
        fixture.setFault(fault);
        await expectLater(
          pairing.pairOverWebDav(
            rootUri: fixture.rootUri,
            localMachineCode: _localCode,
            peerMachineCode: _peerCode,
            password: _password,
          ),
          _channelError(kind, status),
          reason: 'fault $fault must surface as $kind',
        );
        fixture.setFault(WebDavFault.none);
      }

      expect(await db.select(db.syncPeer).get(), isEmpty);
    });
  });

  group('channel aware peer rows', () {
    late WebDavFixture fixture;
    late FluxLogDatabase db;
    late OplogWriter writer;
    late PairingService pairing;

    setUp(() async {
      fixture = WebDavFixture();
      await fixture.start();
      db = openInMemoryFluxLogDatabase();
      writer = OplogWriter(db, deviceId: 'dev-a');
      pairing = PairingService(db: db, oplogWriter: writer);
    });

    tearDown(() async {
      await fixture.stop();
      await db.close();
    });

    test('keeps a lan and a webdav row for the same machine code', () async {
      await pairing.peerStore.upsertPeer(
        _row(id: 'lan-1', machineCode: _peerCode),
      );
      await _publishPeerFile(fixture);
      await _publishDeviceFile(fixture);

      await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
      );

      final SyncPeerRow? lan = await pairing.peerStore.findByMachineCode(
        _peerCode,
        transport: 'lan',
      );
      final SyncPeerRow? webdav = await pairing.peerStore.findByMachineCode(
        _peerCode,
        transport: 'webdav',
      );

      expect(lan?.id, 'lan-1');
      expect(webdav?.id, 'peer-dev');
      expect(await db.select(db.syncPeer).get(), hasLength(2));
    });

    test('a second row on the same channel blows up on the constraint',
        () async {
      await _insertRaw(db, _row(id: 'dup-1', machineCode: _peerCode));
      await expectLater(
        _insertRaw(db, _row(id: 'dup-2', machineCode: _peerCode)),
        _uniqueViolation,
      );

      expect(await db.select(db.syncPeer).get(), hasLength(1));
    });

    test('rebinds only inside the channel the row belongs to', () async {
      await pairing.peerStore.upsertPeer(
        _row(id: 'lan-1', machineCode: _peerCode),
      );
      await pairing.peerStore.upsertPeer(
        _row(id: 'webdav-1', machineCode: _peerCode, transport: 'webdav'),
      );
      expect(await db.select(db.syncPeer).get(), hasLength(2));

      await pairing.peerStore.upsertPeer(
        _row(id: 'webdav-2', machineCode: _peerCode, transport: 'webdav'),
      );

      final List<SyncPeerData> rows = await db.select(db.syncPeer).get();
      expect(rows, hasLength(2));
      expect(
        rows.where((SyncPeerData r) => r.transport == 'webdav').single.id,
        'webdav-2',
      );
      expect(
        rows.where((SyncPeerData r) => r.transport == 'lan').single.id,
        'lan-1',
      );
    });
  });

  group('WebDAV password persistence', () {
    late WebDavFixture fixture;
    late FluxLogDatabase db;
    late OplogWriter writer;

    setUp(() async {
      fixture = WebDavFixture();
      await fixture.start();
      db = openInMemoryFluxLogDatabase();
      writer = OplogWriter(db, deviceId: 'dev-a');
      await _publishPeerFile(fixture);
    });

    tearDown(() async {
      await fixture.stop();
      await db.close();
    });

    test('leaves remote_secret NULL when no protector is injected', () async {
      final PeerStore store = PeerStore(db, oplogWriter: writer);
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        peerStore: store,
      );

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        remoteUser: 'alice',
        remotePassword: 'dav-pass',
      );

      final SyncPeerData row = await db.select(db.syncPeer).getSingle();
      expect(row.remoteSecret, isNull);
      expect(row.remoteSecretSalt, isNull);
      expect(await store.readWebDavPassword(outcome.peer.id), isNull);
    });

    test('seals the password when a protector is injected', () async {
      final PeerStore store = PeerStore(
        db,
        oplogWriter: writer,
        localSecretProtector: _XorProtector(),
      );
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        peerStore: store,
      );

      final PairOutcome outcome = await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        remoteUser: 'alice',
        remotePassword: 'dav-pass',
      );

      final SyncPeerData row = await db.select(db.syncPeer).getSingle();
      expect(row.remoteSecret, isNotNull);
      expect(row.remoteSecretSalt, isNotNull);
      expect(row.remoteSecret, isNot(equals(utf8.encode('dav-pass'))));
      expect(await store.readWebDavPassword(outcome.peer.id), 'dav-pass');
    });

    test('never publishes or stores the clear-text password', () async {
      final PeerStore store = PeerStore(db, oplogWriter: writer);
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        peerStore: store,
      );

      await pairing.pairOverWebDav(
        rootUri: fixture.rootUri,
        localMachineCode: _localCode,
        peerMachineCode: _peerCode,
        password: _password,
        remoteUser: 'alice',
        remotePassword: _password,
      );

      for (final MapEntry<String, List<int>> entry in fixture.files().entries) {
        expect(
          utf8.decode(entry.value, allowMalformed: true),
          isNot(contains(_password)),
          reason: 'server file ${entry.key} leaked the password',
        );
      }
      final List<SyncPeerData> rows = await db.select(db.syncPeer).get();
      for (final SyncPeerData row in rows) {
        expect(row.remoteSecret, isNull);
        expect(row.toString(), isNot(contains(_password)));
      }
    });
  });

  group('lan pairing stays backward compatible', () {
    test('defaults to the lan channel and accepts an explicit one', () async {
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final OplogWriter writer = OplogWriter(db, deviceId: 'dev-a');
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        client: _StubClient(),
      );

      final PairOutcome lan = await pairing.pairWithPeer(
        host: '127.0.0.1',
        port: 9,
        machineCode: _peerCode,
        password: _password,
        displayName: 'peer',
      );
      final PairOutcome webdav = await pairing.pairWithPeer(
        host: '127.0.0.1',
        port: 9,
        machineCode: '9999888877776666',
        password: _password,
        displayName: 'peer',
        transport: 'webdav',
      );

      expect(lan.peer.transport, 'lan');
      expect(webdav.peer.transport, 'webdav');
      expect(await db.select(db.syncPeer).get(), hasLength(2));
    });

    // B81-W6 · T4 好样本：LAN 路径零回归 —— 密钥与 salt 照旧落库，可还原。
    test('T4 好样本：LAN 配对行的 secret_hash/secret_salt 仍非空且可还原',
        () async {
      final FluxLogDatabase db = openInMemoryFluxLogDatabase();
      addTearDown(db.close);
      final OplogWriter writer = OplogWriter(db, deviceId: 'dev-a');
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: writer,
        client: _StubClient(),
      );

      final PairOutcome lan = await pairing.pairWithPeer(
        host: '127.0.0.1',
        port: 9,
        machineCode: _peerCode,
        password: _password,
        displayName: 'peer',
      );

      expect(lan.peer.secretHash, isNotEmpty);
      expect(lan.peer.secretSalt, isNotEmpty);
      expect(
        lan.peer.secretHash,
        base64Encode(Uint8List.fromList(
          List<int>.filled(sessionKeyLength, 7),
        )),
      );
      final SyncPeerRow stored = (await pairing.peerStore.findById(lan.peer.id))!;
      expect(await sessionKeyFromPeer(stored), equals(lan.sessionKey));
    });
  });
}
