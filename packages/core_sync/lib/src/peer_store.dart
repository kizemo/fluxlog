import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart';

import 'protocol.dart';

/// A secret sealed with the device-local key.
///
/// Produced by [LocalSecretProtector.protect]: [cipher] is what may be
/// persisted (`sync_peer.remote_secret`), [salt] is the per-secret salt
/// (`sync_peer.remote_secret_salt`). Neither is ever the clear text.
class ProtectedSecret {
  /// Creates a sealed secret.
  const ProtectedSecret({required this.cipher, required this.salt});

  /// Cipher text safe to persist.
  final Uint8List cipher;

  /// Salt the cipher text was produced with; safe to persist.
  final Uint8List salt;
}

/// Seals and opens device-local secrets (today: the WebDAV account password).
///
/// The concrete key storage (a file restricted by ACL to the current user)
/// belongs to W7 / `core_data`; this wave only defines the seam. When no
/// protector is injected, [PeerStore] keeps `remote_secret` NULL, i.e. a
/// WebDAV password must be supplied by the caller on every connection.
abstract class LocalSecretProtector {
  /// Seals [plainText]; the result must not contain the clear text.
  Future<ProtectedSecret> protect(String plainText);

  /// Opens a previously protected [cipher] with its [salt].
  Future<String> unprotect({
    required Uint8List cipher,
    required Uint8List salt,
  });
}

/// Plain Dart snapshot of one `sync_peer` row.
///
/// The sync engine and the UI work with this value type instead of drift's
/// generated row class, so storage details never leak into their APIs.
class SyncPeerRow {
  /// Creates a peer snapshot.
  const SyncPeerRow({
    required this.id,
    required this.displayName,
    required this.machineCode,
    required this.secretHash,
    required this.secretSalt,
    required this.transport,
    required this.lastHost,
    required this.lastPort,
    required this.cursorLamport,
    required this.cursorDeviceId,
    required this.lastSyncAt,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.originDeviceId,
    required this.rev,
    this.endpoint = '',
    this.remoteUser = '',
    this.remoteSecret,
    this.remoteSecretSalt,
  });

  /// Peer device identifier (the primary key, and the peer's own `device_id`).
  final String id;

  /// Human readable peer name; empty when the user never named it.
  final String displayName;

  /// Peer machine code, checked again on every pairing attempt.
  final String machineCode;

  /// Base64 of the derived session key — never a clear-text password.
  final String secretHash;

  /// Base64 of the salt the session key was derived from.
  final String secretSalt;

  /// Transport discriminator: `'lan'` or `'webdav'`.
  ///
  /// Part of the row identity together with [machineCode]: the same machine may
  /// be paired once over each channel, and the two rows keep separate keys.
  final String transport;

  /// Host of the last successful connection; empty when never connected.
  final String lastHost;

  /// Port of the last successful connection; `0` when never connected.
  final int lastPort;

  /// Pull cursor: how far this device consumed the peer's oplog.
  final int cursorLamport;

  /// Device identifier owning [cursorLamport]; empty before the first sync.
  final String cursorDeviceId;

  /// Unix milliseconds of the last successful sync; `0` when never synced.
  final int lastSyncAt;

  /// Unix milliseconds the row was created.
  final int createdAt;

  /// Unix milliseconds the row was last written.
  final int updatedAt;

  /// Unix milliseconds of the tombstone, or `null` for a live row.
  final int? deletedAt;

  /// Device that wrote this row.
  final String originDeviceId;

  /// Local revision counter.
  final int rev;

  /// WebDAV server root URL; empty when this peer has no WebDAV channel.
  final String endpoint;

  /// WebDAV account name; empty when unset.
  final String remoteUser;

  /// Sealed WebDAV account password; `null` when nothing was stored.
  ///
  /// With no [LocalSecretProtector] injected this stays `null` (never the
  /// clear text), so the caller has to supply the password per connection.
  final Uint8List? remoteSecret;

  /// Salt [remoteSecret] was sealed with; `null` together with [remoteSecret].
  final Uint8List? remoteSecretSalt;

  /// Cursor pair as the wire type expects it.
  SyncCursor get pullCursor =>
      SyncCursor(lamport: cursorLamport, deviceId: cursorDeviceId);

  /// Whether the row is a tombstone and should stay hidden from callers.
  bool get isDeleted => deletedAt != null;

  /// Returns a copy with the given fields replaced.
  SyncPeerRow copyWith({
    String? id,
    String? displayName,
    String? machineCode,
    String? secretHash,
    String? secretSalt,
    String? transport,
    String? lastHost,
    int? lastPort,
    int? cursorLamport,
    String? cursorDeviceId,
    int? lastSyncAt,
    int? createdAt,
    int? updatedAt,
    int? deletedAt,
    String? originDeviceId,
    int? rev,
    String? endpoint,
    String? remoteUser,
    Uint8List? remoteSecret,
    Uint8List? remoteSecretSalt,
  }) {
    return SyncPeerRow(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      machineCode: machineCode ?? this.machineCode,
      secretHash: secretHash ?? this.secretHash,
      secretSalt: secretSalt ?? this.secretSalt,
      transport: transport ?? this.transport,
      lastHost: lastHost ?? this.lastHost,
      lastPort: lastPort ?? this.lastPort,
      cursorLamport: cursorLamport ?? this.cursorLamport,
      cursorDeviceId: cursorDeviceId ?? this.cursorDeviceId,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      originDeviceId: originDeviceId ?? this.originDeviceId,
      rev: rev ?? this.rev,
      endpoint: endpoint ?? this.endpoint,
      remoteUser: remoteUser ?? this.remoteUser,
      remoteSecret: remoteSecret ?? this.remoteSecret,
      remoteSecretSalt: remoteSecretSalt ?? this.remoteSecretSalt,
    );
  }

  @override
  String toString() {
    return 'SyncPeerRow(id: "$id", machineCode: "$machineCode", '
        'last: "$lastHost:$lastPort", cursor: $pullCursor)';
  }
}

/// Reads and writes the `sync_peer` table.
///
/// `sync_peer` is a local table: it never travels through the oplog, so every
/// write goes through [OplogWriter.writeLocal] when a writer is supplied.
/// Deletion is a tombstone (`deleted_at`), never a physical `DELETE`.
class PeerStore {
  /// Creates a store over [db].
  PeerStore(this.db, {this.oplogWriter, this.localSecretProtector});

  /// Database holding the `sync_peer` table.
  final FluxLogDatabase db;

  /// Optional writer used to group local writes in one transaction.
  final OplogWriter? oplogWriter;

  /// Seals local secrets before they are persisted.
  ///
  /// `null` (the default until W7 provides a key file) means a WebDAV password
  /// is never stored: `remote_secret` stays NULL and the caller has to pass the
  /// password for every connection. Injected, the password is sealed and only
  /// the cipher text plus its salt reach the database.
  final LocalSecretProtector? localSecretProtector;

  /// Lists live peers, oldest first.
  Future<List<SyncPeerRow>> listPeers() async {
    final List<SyncPeerData> rows =
        await (db.select(db.syncPeer)..where(_isLive)).get();
    return _sorted(rows).map(_toRow).toList();
  }

  /// Finds a live peer by its device identifier.
  Future<SyncPeerRow?> findById(String peerId) async {
    final SyncPeerData? row = await _selectById(peerId);
    if (row == null || row.deletedAt != null) {
      return null;
    }
    return _toRow(row);
  }

  /// Finds a live peer by machine code on one [transport] channel.
  ///
  /// The same machine code may legitimately exist twice (`lan` and `webdav`),
  /// so the channel is required: without it the lookup would be ambiguous.
  /// Grouping dashes and case are still ignored.
  Future<SyncPeerRow?> findByMachineCode(
    String machineCode, {
    required String transport,
  }) async {
    final String wanted = normalizeMachineCode(machineCode);
    final List<SyncPeerData> rows =
        await (db.select(db.syncPeer)..where(_isLive)).get();
    for (final SyncPeerData row in _sorted(rows)) {
      if (row.transport != transport) {
        continue;
      }
      if (normalizeMachineCode(row.machineCode) == wanted) {
        return _toRow(row);
      }
    }
    return null;
  }

  /// Inserts or updates [row], rebinding a machine code that moved to a new id.
  ///
  /// A peer may reinstall and come back with a fresh `device_id` while its
  /// machine code stays stable, so a plain insert would hit the
  /// `sync_peer_machine_code_transport_unique` constraint. The existing row on
  /// the **same transport** is rebound to the new identifier instead, keeping
  /// its history (cursors, last sync). A `lan` row and a `webdav` row for the
  /// same machine code are independent records and never rebind each other.
  Future<void> upsertPeer(SyncPeerRow row) {
    return _write<void>(() async {
      final SyncPeerData? byId = await _selectById(row.id);
      if (byId == null) {
        final SyncPeerData? byCode = await _selectByMachineCode(
          row.machineCode,
          row.transport,
        );
        if (byCode != null && byCode.id != row.id) {
          await db.customUpdate(
            'UPDATE sync_peer SET id = ?1 WHERE id = ?2',
            variables: <Variable<Object>>[
              Variable<String>(row.id),
              Variable<String>(byCode.id),
            ],
            updates: <ResultSetImplementation<dynamic, dynamic>>{
              db.syncPeer,
            },
          );
        }
      }
      await db
          .into(db.syncPeer)
          .insertOnConflictUpdate(_companion(row));
    });
  }

  /// Stores the pull cursor reached for [peerId].
  Future<void> savePullCursor(String peerId, SyncCursor cursor) {
    return _write<void>(() async {
      await (db.update(db.syncPeer)..where((SyncPeer t) => t.id.equals(peerId)))
          .write(
        SyncPeerCompanion(
          cursorLamport: Value<int>(cursor.lamport),
          cursorDeviceId: Value<String>(cursor.deviceId),
          updatedAt: Value<int>(nowMillis()),
        ),
      );
    });
  }

  /// Records a successful round trip with [peerId].
  Future<void> markSynced(
    String peerId, {
    required String host,
    required int port,
    required int at,
  }) {
    return _write<void>(() async {
      await (db.update(db.syncPeer)..where((SyncPeer t) => t.id.equals(peerId)))
          .write(
        SyncPeerCompanion(
          lastHost: Value<String>(host),
          lastPort: Value<int>(port),
          lastSyncAt: Value<int>(at),
          updatedAt: Value<int>(nowMillis()),
        ),
      );
    });
  }

  /// Stores the WebDAV channel settings for [peerId].
  ///
  /// [remotePassword] is sealed with [localSecretProtector] when one is
  /// injected. Without a protector the password is **not** persisted at all:
  /// `remote_secret` / `remote_secret_salt` are explicitly set to NULL, so the
  /// clear text cannot leak through this path either way.
  Future<void> saveWebDavCredentials({
    required String peerId,
    required String endpoint,
    required String remoteUser,
    String? remotePassword,
  }) {
    return _write<void>(() async {
      final LocalSecretProtector? protector = localSecretProtector;
      Uint8List? cipher;
      Uint8List? salt;
      if (protector != null &&
          remotePassword != null &&
          remotePassword.isNotEmpty) {
        final ProtectedSecret sealed = await protector.protect(remotePassword);
        cipher = sealed.cipher;
        salt = sealed.salt;
      }
      await (db.update(db.syncPeer)
            ..where((SyncPeer t) => t.id.equals(peerId)))
          .write(
        SyncPeerCompanion(
          endpoint: Value<String>(endpoint),
          remoteUser: Value<String>(remoteUser),
          remoteSecret: Value<Uint8List?>(cipher),
          remoteSecretSalt: Value<Uint8List?>(salt),
          updatedAt: Value<int>(nowMillis()),
        ),
      );
    });
  }

  /// Opens the stored WebDAV password for [peerId], or `null` when none is
  /// stored.
  ///
  /// Returns `null` when no [localSecretProtector] is injected (the default),
  /// because in that mode nothing was ever persisted.
  Future<String?> readWebDavPassword(String peerId) async {
    final LocalSecretProtector? protector = localSecretProtector;
    if (protector == null) {
      return null;
    }
    final SyncPeerData? row = await _selectById(peerId);
    final Uint8List? cipher = row?.remoteSecret;
    final Uint8List? salt = row?.remoteSecretSalt;
    if (cipher == null || salt == null) {
      return null;
    }
    return protector.unprotect(cipher: cipher, salt: salt);
  }

  /// Hides [peerId] behind a `deleted_at` tombstone.
  Future<void> removePeer(String peerId) {
    return _write<void>(() async {
      final int now = nowMillis();
      await (db.update(db.syncPeer)..where((SyncPeer t) => t.id.equals(peerId)))
          .write(
        SyncPeerCompanion(
          deletedAt: Value<int>(now),
          updatedAt: Value<int>(now),
        ),
      );
    });
  }

  Future<T> _write<T>(Future<T> Function() body) {
    final OplogWriter? writer = oplogWriter;
    if (writer == null) {
      return body();
    }
    return writer.writeLocal<T>(write: body);
  }

  Future<SyncPeerData?> _selectById(String peerId) {
    return (db.select(db.syncPeer)..where((SyncPeer t) => t.id.equals(peerId)))
        .getSingleOrNull();
  }

  /// Finds the row for [machineCode] on [transport], if any.
  ///
  /// Must filter on both columns: `UNIQUE (machine_code, transport)` allows a
  /// `lan` and a `webdav` row to share a machine code, and a machine-code-only
  /// query would make `getSingleOrNull()` throw on the second row.
  Future<SyncPeerData?> _selectByMachineCode(
    String machineCode,
    String transport,
  ) {
    return (db.select(db.syncPeer)
          ..where(
            (SyncPeer t) =>
                t.machineCode.equals(machineCode) &
                t.transport.equals(transport),
          ))
        .getSingleOrNull();
  }

  static Expression<bool> _isLive(SyncPeer t) => t.deletedAt.isNull();

  static List<SyncPeerData> _sorted(List<SyncPeerData> rows) {
    final List<SyncPeerData> copy = List<SyncPeerData>.of(rows);
    copy.sort((SyncPeerData a, SyncPeerData b) {
      final int byCreated = a.createdAt.compareTo(b.createdAt);
      return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
    });
    return copy;
  }

  static SyncPeerRow _toRow(SyncPeerData row) {
    return SyncPeerRow(
      id: row.id,
      displayName: row.displayName,
      machineCode: row.machineCode,
      secretHash: row.secretHash,
      secretSalt: row.secretSalt,
      transport: row.transport,
      lastHost: row.lastHost,
      lastPort: row.lastPort,
      cursorLamport: row.cursorLamport,
      cursorDeviceId: row.cursorDeviceId,
      lastSyncAt: row.lastSyncAt,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
      originDeviceId: row.originDeviceId,
      rev: row.rev,
      endpoint: row.endpoint,
      remoteUser: row.remoteUser,
      remoteSecret: row.remoteSecret,
      remoteSecretSalt: row.remoteSecretSalt,
    );
  }

  static SyncPeerCompanion _companion(SyncPeerRow row) {
    return SyncPeerCompanion(
      id: Value<String>(row.id),
      displayName: Value<String>(row.displayName),
      machineCode: Value<String>(row.machineCode),
      secretHash: Value<String>(row.secretHash),
      secretSalt: Value<String>(row.secretSalt),
      transport: Value<String>(row.transport),
      lastHost: Value<String>(row.lastHost),
      lastPort: Value<int>(row.lastPort),
      cursorLamport: Value<int>(row.cursorLamport),
      cursorDeviceId: Value<String>(row.cursorDeviceId),
      lastSyncAt: Value<int>(row.lastSyncAt),
      createdAt: Value<int>(row.createdAt),
      updatedAt: Value<int>(row.updatedAt),
      deletedAt: Value<int?>(row.deletedAt),
      originDeviceId: Value<String>(row.originDeviceId),
      rev: Value<int>(row.rev),
      endpoint: Value<String>(row.endpoint),
      remoteUser: Value<String>(row.remoteUser),
      remoteSecret: Value<Uint8List?>(row.remoteSecret),
      remoteSecretSalt: Value<Uint8List?>(row.remoteSecretSalt),
    );
  }
}