import 'dart:convert';

import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart';

import 'pairing.dart';
import 'peer_store.dart';
import 'protocol.dart';
import 'transport.dart';
import 'transport_base.dart';
import 'webdav_transport.dart';

/// SQL fragment listing the synced tables.
///
/// Built from the compiled-in [syncedTables] whitelist, never from user input,
/// so interpolating it into a statement cannot inject anything.
final String _syncedTableListSql =
    syncedTables.map((String table) => "'$table'").join(', ');

/// Payload keys the engine owns: they are derived from the op envelope
/// (`lamport`, `deviceId`, `createdAt`) or are pure bookkeeping, so a remote
/// value must never overwrite them field by field and they never take part in
/// conflict detection.
///
/// Keeping `created_at` here matters: a field level diff may repeat it, and
/// treating a repeated bookkeeping value as user data is how a replayed batch
/// fabricates conflicts that never happened.
const Set<String> _engineOwnedPayloadFields = <String>{
  'id',
  'created_at',
  'updated_at',
  'origin_device_id',
  'rev',
};

/// Prefix of the `sync_state` keys that record how far one row has been
/// consumed from the remote streams.
///
/// The watermark lives in a local table on purpose: recording a received op in
/// `oplog` would echo it back to the peer forever. It is what makes a replayed
/// batch a silent no-op instead of a wall of phantom conflicts.
const String _appliedVersionPrefix = 'sync_applied|';

/// Field name used when a remote insert lacks a required column.
///
/// The remote row cannot be inserted without inventing data, so the whole entry
/// is parked in the conflict box under this pseudo field name.
const String missingColumnsFieldName = '__missing_columns__';

/// Outcome of [SyncEngine.applyRemoteOps].
class RemoteApplyResult {
  /// Creates an apply result.
  const RemoteApplyResult({
    this.applied = 0,
    this.conflicts = 0,
    this.skipped = 0,
    this.pullCeiling,
  });

  /// Number of writes performed: `1` per inserted row, plus one per field
  /// actually rewritten on a row that already existed.
  ///
  /// Field-level counting keeps the number honest for partial merges: a single
  /// changed field reports `1`, not a whole-row upsert.
  final int applied;

  /// Number of entries parked in the conflict box.
  final int conflicts;

  /// Number of entries ignored: unknown table, unknown op, empty entity id, or
  /// a delete for a row this device never had.
  final int skipped;

  /// Highest pull cursor this batch may advance to, or `null` when it may
  /// advance to the newest op it carried.
  ///
  /// Set to the position immediately before the oldest op that produced an
  /// undecided conflict. The row watermark and the pull cursor are two halves
  /// of the same "already consumed" guard: a cursor that moved past such an op
  /// would stop the peer from ever sending that version again, so the armed
  /// remote value could never be applied once the user picks it.
  final SyncCursor? pullCeiling;

  @override
  String toString() =>
      'RemoteApplyResult(applied: $applied, conflicts: $conflicts, '
      'skipped: $skipped)';
}

/// One row of the conflict box, before it is written.
class SyncConflictEntry {
  /// Creates a conflict entry.
  const SyncConflictEntry({
    required this.peerId,
    required this.entityTable,
    required this.entityId,
    required this.fieldName,
    required this.localValue,
    required this.remoteValue,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.localDeviceId,
    required this.remoteDeviceId,
  });

  /// Peer the losing value came from.
  final String peerId;

  /// Synced table the field belongs to.
  final String entityTable;

  /// Row identifier inside [entityTable].
  final String entityId;

  /// Column that disagreed.
  final String fieldName;

  /// Value kept locally.
  final Object? localValue;

  /// Value the peer sent.
  final Object? remoteValue;

  /// Local `updated_at` used for the comparison.
  final int localUpdatedAt;

  /// Remote `updated_at` used for the comparison.
  final int remoteUpdatedAt;

  /// Device that wrote the local value.
  final String localDeviceId;

  /// Device that wrote the remote value.
  final String remoteDeviceId;

  /// Deterministic primary key: one row per `(peer, table, row, field)`.
  String get id => '$peerId|$entityTable|$entityId|$fieldName';

  @override
  String toString() =>
      'SyncConflictEntry($entityTable/$entityId.$fieldName from "$peerId")';
}

/// One row of the conflict box, as read back by [SyncEngine.listConflicts].
///
/// [localValue] and [remoteValue] stay JSON text, exactly as stored: `'null'`
/// means "the column was null", which is different from a missing value.
class SyncConflictRow {
  /// Creates a conflict row snapshot.
  const SyncConflictRow({
    required this.id,
    required this.peerId,
    required this.entityTable,
    required this.entityId,
    required this.fieldName,
    required this.localValue,
    required this.remoteValue,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.localDeviceId,
    required this.remoteDeviceId,
    required this.resolved,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Reads one `sync_conflict` row out of a raw query result.
  factory SyncConflictRow.fromRow(Map<String, Object?> row) {
    return SyncConflictRow(
      id: _asString(row['id']),
      peerId: _asString(row['peer_id']),
      entityTable: _asString(row['entity_table']),
      entityId: _asString(row['entity_id']),
      fieldName: _asString(row['field_name']),
      localValue: row['local_value'] as String?,
      remoteValue: row['remote_value'] as String?,
      localUpdatedAt: _asInt(row['local_updated_at']),
      remoteUpdatedAt: _asInt(row['remote_updated_at']),
      localDeviceId: _asString(row['local_device_id']),
      remoteDeviceId: _asString(row['remote_device_id']),
      resolved: _asInt(row['resolved']) != 0,
      createdAt: _asInt(row['created_at']),
      updatedAt: _asInt(row['updated_at']),
    );
  }

  /// Deterministic primary key, see [SyncConflictEntry.id].
  final String id;

  /// Peer the losing value came from.
  final String peerId;

  /// Synced table the field belongs to.
  final String entityTable;

  /// Row identifier inside [entityTable].
  final String entityId;

  /// Column that disagreed.
  final String fieldName;

  /// Local value, JSON encoded.
  final String? localValue;

  /// Remote value, JSON encoded.
  final String? remoteValue;

  /// Local `updated_at` used for the comparison.
  final int localUpdatedAt;

  /// Remote `updated_at` used for the comparison.
  final int remoteUpdatedAt;

  /// Device that wrote the local value.
  final String localDeviceId;

  /// Device that wrote the remote value.
  final String remoteDeviceId;

  /// Whether the user already resolved this disagreement.
  final bool resolved;

  /// Unix milliseconds the row was created.
  final int createdAt;

  /// Unix milliseconds the row was last written.
  final int updatedAt;

  @override
  String toString() => 'SyncConflictRow($entityTable/$entityId.$fieldName '
      'from "$peerId")';
}

/// Outcome of a full [SyncEngine.syncWithPeer] round trip.
class SyncRunResult {
  /// Creates a run result.
  const SyncRunResult({
    required this.applied,
    required this.conflicts,
    required this.skipped,
    required this.pulled,
    required this.pushed,
    required this.cursor,
  });

  /// Field writes applied from the peer, see [RemoteApplyResult.applied].
  final int applied;

  /// Conflicts recorded while applying the peer's ops.
  final int conflicts;

  /// Entries ignored while applying the peer's ops.
  final int skipped;

  /// Number of ops received from the peer.
  final int pulled;

  /// Number of ops this device pushed.
  final int pushed;

  /// Cursor the peer reported it had consumed from this device.
  final SyncCursor cursor;

  @override
  String toString() =>
      'SyncRunResult(applied: $applied, conflicts: $conflicts, '
      'skipped: $skipped, pulled: $pulled, pushed: $pushed, cursor: $cursor)';
}

/// Raised when a sync round trip cannot run or the peer rejects the batch.
class SyncRunException implements Exception {
  /// Creates a sync run exception.
  SyncRunException(this.code, this.message);

  /// Machine readable reason, from [SyncErrorCodes] or [SyncErrorCodes.internalError].
  final String code;

  /// Human readable explanation. Never contains a key or a password.
  final String message;

  @override
  String toString() => 'SyncRunException($code): $message';
}

/// Field level, last-write-wins sync engine over `oplog` and the v10 tables.
///
/// The engine owns two directions:
///
/// * **pull** — [handleIncoming] applies the ops a peer pushed, advances the
///   `sync_peer` cursor for that peer, and returns this device's own backlog.
/// * **push** — [syncWithPeer] sends unsent `oplog` rows, applies the reply,
///   then marks the acknowledged rows as synced.
///
/// Remote ops are merged field by field (ruling C): a newer remote field wins
/// and is written; a newer local field is kept and the disagreement is parked in
/// `sync_conflict`. Nothing is ever physically deleted — deletes are tombstones
/// carried in the `deleted_at` column.
class SyncEngine {
  /// Creates an engine over [db].
  SyncEngine({
    required this.db,
    required this.oplogWriter,
    required this.peerStore,
    SyncClient? client,
    this.transportFactory,
    this.webDavCredentials,
    this.localMachineCode = '',
    this.localMachineCodeResolver,
  }) : _client = client ?? SyncClient();

  /// Database holding `oplog`, the synced tables and the v10 tables.
  final FluxLogDatabase db;

  /// Writer used for local-only writes (no oplog entry is produced).
  final OplogWriter oplogWriter;

  /// Store used for the `sync_peer` rows.
  final PeerStore peerStore;

  final SyncClient _client;

  /// Injected carrier factory; `null` means [createSyncTransport].
  ///
  /// This is the only seam a test needs: the engine itself never branches on
  /// `peer.transport` beyond building the transport here.
  final SyncTransportFactory? transportFactory;

  /// Password provider of the WebDAV channel. The engine never stores or
  /// logs the value it returns.
  final WebDavCredentialProvider? webDavCredentials;

  /// This device's machine code, needed by the WebDAV carrier to name its own
  /// subtree. Ignored by the LAN carrier.
  final String localMachineCode;

  /// Late binder for [localMachineCode], used when the machine code is only
  /// known once the local device id has been resolved (the desktop app derives
  /// it from the device id at runtime).
  ///
  /// [localMachineCode] wins when it is non-empty; this callback is consulted
  /// only when it is empty. It must never return credential material.
  final Future<String> Function()? localMachineCodeResolver;

  final Map<String, _TableShape> _shapes = <String, _TableShape>{};

  /// This device's identifier, generated on first use.
  Future<String> localDeviceId() => oplogWriter.resolveDeviceId();

  /// Resolves the machine code the WebDAV carrier uses to name our subtree.
  ///
  /// Precedence: an explicit [localMachineCode] wins, then
  /// [localMachineCodeResolver], then the empty string (the carrier then
  /// refuses instead of silently writing into a nameless directory).
  Future<String> resolveLocalMachineCode() async {
    if (localMachineCode.isNotEmpty) {
      return localMachineCode;
    }
    final Future<String> Function()? resolver = localMachineCodeResolver;
    if (resolver == null) {
      return '';
    }
    return resolver();
  }

  /// Reads local ops strictly after [from], oldest first.
  ///
  /// The cursor comparison is `(lamport, device_id)`: lamport orders causally,
  /// and the device id breaks ties so two devices never skip each other's ops.
  /// Rows for local-only tables never reach this query — the whitelist is part
  /// of the SQL, not a post-filter.
  Future<List<SyncOp>> readLocalOps(
    SyncCursor from, {
    int limit = 500,
  }) async {
    final List<QueryRow> rows = await db
        .customSelect(
          'SELECT entity_table, entity_id, op, payload, lamport, device_id, '
          'created_at FROM oplog '
          "WHERE entity_table IN ($_syncedTableListSql) "
          'AND (lamport > ?1 OR (lamport = ?1 AND device_id > ?2)) '
          'ORDER BY lamport ASC, device_id ASC, id ASC LIMIT ?3',
          variables: <Variable<Object>>[
            Variable<int>(from.lamport),
            Variable<String>(from.deviceId),
            Variable<int>(limit),
          ],
          readsFrom: <ResultSetImplementation>{db.oplog},
        )
        .get();
    return rows.map(_opFromRow).toList(growable: false);
  }

  /// Collects local ops that no peer has acknowledged yet.
  ///
  /// `oplog.synced` is a single flag, not a per-peer bitmap: with several peers
  /// it means "at least one peer has this op", so a peer that was offline during
  /// a round trip catches up from its own `sync_peer` cursor instead. That
  /// boundary is documented in `reports/task69-a1-report.md`.
  Future<List<SyncOp>> collectUnsentOps({int limit = 500}) async {
    final List<QueryRow> rows = await db
        .customSelect(
          'SELECT entity_table, entity_id, op, payload, lamport, device_id, '
          'created_at FROM oplog '
          "WHERE synced = 0 AND entity_table IN ($_syncedTableListSql) "
          'ORDER BY lamport ASC, device_id ASC, id ASC LIMIT ?1',
          variables: <Variable<Object>>[Variable<int>(limit)],
          readsFrom: <ResultSetImplementation>{db.oplog},
        )
        .get();
    return rows.map(_opFromRow).toList(growable: false);
  }

  /// Applies [ops] received from [peerId], merging field by field.
  ///
  /// Two invariants make the result a function of the batch content only:
  ///
  /// * **Arrival order is irrelevant.** Ops are sorted by `(lamport,
  ///   device_id)` before they are applied, so a reversed or shuffled batch
  ///   converges to exactly the same rows. Without this, a field level diff
  ///   delivered before the create it belongs to finds no row, and the row is
  ///   only built later from the older payload.
  /// * **A replayed op is a silent no-op.** Each row remembers the highest
  ///   `(lamport, device_id)` already consumed in `sync_state`
  ///   ([_appliedVersionPrefix]); a op of that very device at or below the
  ///   watermark has already been folded in, is skipped, and — critically —
  ///   never counts as a conflict. Lamport counters are per device, so a
  ///   watermark written by device X says nothing about device Y: comparing
  ///   across devices would let one stale counter swallow another device's
  ///   whole history.
  ///
  /// A field disagreement is settled by the row's own clock, not by the Lamport
  /// pair that orders the stream (see [_compareWriteStamps]): the newer
  /// `updated_at` wins, the writing device id breaks a same-millisecond tie, and
  /// a field whose stamp is older is simply left alone. Only a row that still
  /// has an unsynced local write becomes a conflict box entry — that is the one
  /// case where overwriting would destroy a change the user made here.
  ///
  /// The whole batch runs in one transaction: a failure leaves the database
  /// exactly as it was, so the cursor is never advanced past unapplied ops.
  /// Remote ops are written with [OplogWriter.writeLocal] on purpose — a
  /// received op must not be re-logged, otherwise two paired devices would
  /// echo the same change forever.
  Future<RemoteApplyResult> applyRemoteOps({
    required String peerId,
    required List<SyncOp> ops,
  }) {
    if (ops.isEmpty) {
      return Future<RemoteApplyResult>.value(const RemoteApplyResult());
    }
    final List<SyncOp> ordered = ops.toList(growable: false)
      ..sort(_compareOpOrder);
    return oplogWriter.writeLocal<RemoteApplyResult>(write: () async {
      int applied = 0;
      int conflicts = 0;
      int skipped = 0;
      int maxLamport = 0;
      SyncCursor? ceiling;

      // Rows that still carry an undecided conflict from this peer. Their
      // versions were *seen* but never `settled`, so they must keep being
      // re-evaluated instead of being swallowed by the watermark below.
      final Set<String> undecided = await _undecidedConflictKeys(peerId);

      for (final SyncOp op in ordered) {
        if (op.lamport > maxLamport) {
          maxLamport = op.lamport;
        }
        if (!isSyncedTable(op.entityTable) ||
            op.entityId.isEmpty ||
            (op.op != 'upsert' && op.op != 'delete')) {
          skipped++;
          continue;
        }

        final _TableShape shape = await _tableShape(op.entityTable);
        Map<String, Object?>? local = await _selectRow(
          op.entityTable,
          op.entityId,
        );

        // The remote id may name a row this device never saw: the peer
        // created it under its own primary key. The table's own unique key
        // still names the very same row, so the op is redirected onto it
        // instead of inserting a duplicate the unique constraint rejects.
        String rowId = op.entityId;
        if (local == null) {
          final Map<String, Object?>? matched = await _resolveNaturalKeyRow(
            shape,
            op,
          );
          if (matched != null) {
            final String matchedId = _asString(matched['id']);
            if (matchedId.isNotEmpty) {
              local = matched;
              rowId = matchedId;
            }
          }
        }

        // A version this row already folded in is not replayed: touching the
        // row again would resurrect a settled disagreement. The exception is a
        // row whose conflict is still undecided — that version was *seen* but
        // never settled, so it is re-evaluated every round until the user
        // decides, and only then does it become consumed.
        final _Version remote = _Version(op.lamport, op.deviceId);
        final String opKey = _conflictKey(op.entityTable, op.entityId);
        final String rowKey = _conflictKey(op.entityTable, rowId);
        if (!undecided.contains(opKey) && !undecided.contains(rowKey)) {
          final _Version? consumed = await _readAppliedVersion(
            op.entityTable,
            op.entityId,
          );
          // Lamport counters are per device, so a watermark written by device X
          // says nothing about device Y: comparing across devices would let one
          // stale counter swallow another device's whole history.
          if (consumed != null &&
              consumed.deviceId == remote.deviceId &&
              remote.compareTo(consumed) <= 0) {
            continue;
          }
        }

        final _WriteOutcome outcome;
        if (local == null) {
          outcome = await _insertRemoteRow(
            shape: shape,
            op: op,
            peerId: peerId,
          );
        } else {
          // The Lamport pair orders the *stream*, not the row: a device that
          // consumed a far-ahead counter would never let a later write of the
          // peer that produced it win. The row's own clock decides instead,
          // and only an unsynced local write turns a disagreement into a
          // conflict the user has to settle.
          final bool pendingLocalWrite = await _hasPendingLocalWrite(
            op.entityTable,
            <String>{op.entityId, rowId},
          );
          final int order = pendingLocalWrite
              ? -1
              : _compareWriteStamps(
                  remoteAt: op.createdAt,
                  remoteDeviceId: op.deviceId,
                  localAt: _asInt(local['updated_at']),
                  localDeviceId: _asString(local['origin_device_id']),
                );
          if (op.op == 'delete') {
            outcome = await _applyDelete(
              shape: shape,
              op: op,
              peerId: peerId,
              local: local,
              rowId: rowId,
              order: order,
              pendingLocalWrite: pendingLocalWrite,
            );
          } else {
            outcome = await _mergeUpsert(
              shape: shape,
              op: op,
              peerId: peerId,
              local: local,
              rowId: rowId,
              order: order,
              pendingLocalWrite: pendingLocalWrite,
            );
          }
        }

        applied += outcome.applied;
        conflicts += outcome.conflicts;
        skipped += outcome.skipped;

        if (outcome.conflicts > 0) {
          // Still undecided after this round, so the following ops of the same
          // row must be examined too instead of trusting the watermark.
          undecided.add(rowKey);
          undecided.add(opKey);
          // Hold the pull cursor before this op as well: the watermark alone
          // would let a replayed batch re-evaluate the row, but a cursor that
          // moved past the op stops the peer from sending it again at all.
          final SyncCursor before = _cursorBefore(remote);
          if (ceiling == null || _isBeforeCursor(before, ceiling)) {
            ceiling = before;
          }
        }

        // A skipped op changed nothing, so the watermark must stay where it
        // was: a later batch may still carry the create that makes it usable.
        if (outcome.skipped == 0) {
          await _writeAppliedVersion(op.entityTable, op.entityId, remote);
        }
      }

      if (maxLamport > 0) {
        await _raiseLamport(maxLamport);
      }
      return RemoteApplyResult(
        applied: applied,
        conflicts: conflicts,
        skipped: skipped,
        pullCeiling: ceiling,
      );
    });
  }

  /// Builds the carrier for [peer].
  ///
  /// An injected [SyncTransportFactory] wins; otherwise [createSyncTransport]
  /// picks the implementation from `peer.transport`. The injected [SyncClient]
  /// is handed to the LAN carrier so an existing fake keeps working unchanged.
  SyncTransport _transportForTransport(
    SyncPeerRow peer, {
    required String deviceId,
    required String machineCode,
    required Uint8List sessionKey,
  }) {
    final SyncTransportFactory? injected = transportFactory;
    if (injected != null) {
      return injected(peer);
    }
    return createSyncTransport(
      peer,
      webDavCredentials: webDavCredentials,
      localDeviceId: deviceId,
      localMachineCode: machineCode,
      sessionKey: sessionKey,
      lanClient: _client,
    );
  }

  /// Runs one full round trip with [peer]: push, apply, advance cursor, ack.
  ///
  /// The stored cursor and the `synced` flags move only after the peer accepted
  /// the batch; a transport failure throws [SyncRunException] and leaves the
  /// database untouched, so the next attempt retries the same window.
  Future<SyncRunResult> syncWithPeer(
    SyncPeerRow peer, {
    int limit = 500,
  }) async {
    final String host = peer.lastHost;
    final int port = peer.lastPort;
    // host/port only describe the LAN channel; a WebDAV peer is addressed by
    // its `endpoint`, so the check stays scoped to `'lan'` rows.
    if (peer.transport == 'lan' && (host.isEmpty || port <= 0)) {
      throw SyncRunException(
        SyncErrorCodes.badRequest,
        'peer "${peer.id}" has no known address; pair or rediscover first',
      );
    }
    final Uint8List sessionKey = await sessionKeyFromPeer(peer);
    final String deviceId = await localDeviceId();
    final String machineCode = await resolveLocalMachineCode();
    final List<SyncOp> outgoing = await collectUnsentOps(limit: limit);
    final SyncResult result;
    try {
      // The carrier is chosen here and nowhere else: an unknown `transport`
      // value throws instead of falling back to the LAN channel, and the
      // channel failure is reported like any other sync failure.
      final SyncTransport transport = _transportForTransport(
        peer,
        deviceId: deviceId,
        machineCode: machineCode,
        sessionKey: sessionKey,
      );
      result = await transport.sync(cursor: peer.pullCursor, ops: outgoing);
    } on SyncTransportException catch (error) {
      throw SyncRunException(
        SyncErrorCodes.internalError,
        'sync with peer "${peer.id}" failed: ${error.message}',
      );
    } on SyncChannelException catch (error) {
      // Channel failures carry no credential material; keep the kind and the
      // diagnostic text so a WebDAV 401 is not reported as a generic error.
      throw SyncRunException(
        SyncErrorCodes.internalError,
        'sync with peer "${peer.id}" failed (${error.kind.name}): '
        '${error.message}',
      );
    }
    if (!result.ok) {
      throw SyncRunException(
        result.error ?? SyncErrorCodes.internalError,
        'peer "${peer.id}" rejected the batch',
      );
    }

    final RemoteApplyResult applied = await applyRemoteOps(
      peerId: peer.id,
      ops: result.ops,
    );
    final SyncCursor pulled = _holdPullCursor(
      _newestCursor(peer.pullCursor, result.ops),
      applied.pullCeiling,
    );
    if (pulled.lamport != peer.pullCursor.lamport ||
        pulled.deviceId != peer.pullCursor.deviceId) {
      await peerStore.savePullCursor(peer.id, pulled);
    }
    // Only the peer's own consumption watermark may clear `synced`: the pull
    // cursor describes *this* device's progress through the peer's stream, and
    // marking our ops with it would acknowledge writes the peer never received.
    await markSyncedUpTo(result.peerAckCursor);
    await peerStore.markSynced(
      peer.id,
      host: host,
      port: port,
      at: nowMillis(),
    );

    return SyncRunResult(
      applied: applied.applied,
      conflicts: applied.conflicts,
      skipped: applied.skipped,
      pulled: result.ops.length,
      pushed: outgoing.length,
      cursor: result.peerAckCursor,
    );
  }

  /// Serves one incoming sync request from [callerDeviceId].
  ///
  /// Pull side of the protocol: apply what the caller pushed, remember how far
  /// this device has consumed from it, and answer with our own backlog from
  /// `request.cursor` onwards.
  Future<SyncResponse> handleIncoming(
    SyncRequest request, {
    required String callerDeviceId,
    int limit = 500,
  }) async {
    final RemoteApplyResult applied = await applyRemoteOps(
      peerId: callerDeviceId,
      ops: request.ops,
    );

    SyncCursor consumed = _newestCursor(SyncCursor.empty, request.ops);
    if (callerDeviceId.isNotEmpty) {
      final SyncPeerRow? peer = await peerStore.findById(callerDeviceId);
      if (peer != null) {
        consumed = _holdPullCursor(
          _newestCursor(peer.pullCursor, request.ops),
          applied.pullCeiling,
        );
        if (consumed.lamport != peer.pullCursor.lamport ||
            consumed.deviceId != peer.pullCursor.deviceId) {
          await peerStore.savePullCursor(callerDeviceId, consumed);
        }
      }
    }

    final List<SyncOp> outgoing = await readLocalOps(
      request.cursor,
      limit: limit,
    );
    return SyncResponse(
      cursor: consumed,
      applied: applied.applied,
      conflicts: applied.conflicts,
      ops: outgoing,
    );
  }

  /// Adapts [handleIncoming] to the transport's [SyncHandler] signature.
  ///
  /// Handlers registered on [SyncServer] receive a [SyncRequestWithCaller], so
  /// the caller identity is read from the request itself.
  SyncHandler handlerForTransport() {
    return (SyncRequest request) => handleIncoming(
          request,
          callerDeviceId: callerDeviceIdOf(request),
        );
  }

  /// Marks local ops up to [cursor] as acknowledged by a peer.
  ///
  /// Only rows still flagged `synced = 0` are touched, and the comparison uses
  /// the same `(lamport, device_id)` order as [readLocalOps].
  Future<void> markSyncedUpTo(SyncCursor cursor) {
    if (cursor.lamport <= 0) {
      return Future<void>.value();
    }
    return oplogWriter.writeLocal<void>(write: () async {
      await db.customUpdate(
        'UPDATE oplog SET synced = 1 WHERE synced = 0 '
        'AND (lamport < ?1 OR (lamport = ?1 AND device_id <= ?2))',
        variables: <Variable<Object>>[
          Variable<int>(cursor.lamport),
          Variable<String>(cursor.deviceId),
        ],
        updates: <ResultSetImplementation>{db.oplog},
      );
    });
  }

  /// Records one field level disagreement in the conflict box.
  ///
  /// The whole write runs inside [OplogWriter.writeLocal]: `sync_conflict` is a
  /// local table, so parking a conflict never produces an oplog entry. Repeating
  /// the same `(peer, table, row, field)` updates that one row instead of
  /// inserting a duplicate.
  Future<void> recordConflict({
    required String peerId,
    required String entityTable,
    required String entityId,
    required String fieldName,
    required Object? localValue,
    required Object? remoteValue,
    required int localUpdatedAt,
    required int remoteUpdatedAt,
    required String localDeviceId,
    required String remoteDeviceId,
  }) {
    final SyncConflictEntry entry = SyncConflictEntry(
      peerId: peerId,
      entityTable: entityTable,
      entityId: entityId,
      fieldName: fieldName,
      localValue: localValue,
      remoteValue: remoteValue,
      localUpdatedAt: localUpdatedAt,
      remoteUpdatedAt: remoteUpdatedAt,
      localDeviceId: localDeviceId,
      remoteDeviceId: remoteDeviceId,
    );
    return oplogWriter.writeLocal<void>(
      write: () => _writeConflict(entry),
    );
  }

  /// Lists conflict box rows, newest last.
  ///
  /// [onlyUnresolved] defaults to `true` because a user normally only wants the
  /// disagreements still waiting for a decision.
  Future<List<SyncConflictRow>> listConflicts({
    String? peerId,
    bool onlyUnresolved = true,
  }) async {
    final List<String> clauses = <String>[];
    final List<Variable<Object>> variables = <Variable<Object>>[];
    if (peerId != null && peerId.isNotEmpty) {
      clauses.add('peer_id = ?${variables.length + 1}');
      variables.add(Variable<String>(peerId));
    }
    if (onlyUnresolved) {
      clauses.add('resolved = 0');
    }
    final String where =
        clauses.isEmpty ? '' : 'WHERE ${clauses.join(' AND ')} ';
    final List<QueryRow> rows = await db.customSelect(
      'SELECT id, peer_id, entity_table, entity_id, field_name, local_value, '
      'remote_value, local_updated_at, remote_updated_at, local_device_id, '
      'remote_device_id, resolved, created_at, updated_at, deleted_at, '
      'origin_device_id, rev FROM sync_conflict $where'
      'ORDER BY created_at ASC, id ASC',
      variables: variables,
      readsFrom: <ResultSetImplementation>{db.syncConflict},
    ).get();
    return rows
        .map((QueryRow row) => SyncConflictRow.fromRow(row.data))
        .toList(growable: false);
  }

  /// Rows of [peerId] that still carry an undecided conflict.
  ///
  /// Each element is a `"<table>|<row id>"` key (see [_conflictKey]). A
  /// tombstoned conflict is *not* filtered out: the row still owns the
  /// disagreement and keeps being re-evaluated until the user settles it.
  ///
  /// Reading the conflict box instead of remembering a flag is what lets a
  /// database written by an older build heal itself: the next sync round query
  /// returns the rows that were already swallowed and re-evaluates them.
  Future<Set<String>> _undecidedConflictKeys(String peerId) async {
    if (peerId.isEmpty) {
      return <String>{};
    }
    final List<QueryRow> rows = await db.customSelect(
      'SELECT entity_table, entity_id FROM sync_conflict '
      'WHERE peer_id = ?1 AND resolved = 0',
      variables: <Variable<Object>>[Variable<String>(peerId)],
      readsFrom: <ResultSetImplementation>{db.syncConflict},
    ).get();
    return <String>{
      for (final QueryRow row in rows)
        _conflictKey(
          _asString(row.data['entity_table']),
          _asString(row.data['entity_id']),
        ),
    };
  }

  /// Whether [existing] already parks the very disagreement [entry] describes.
  bool _sameConflict(SyncConflictData existing, SyncConflictEntry entry) {
    return existing.peerId == entry.peerId &&
        existing.entityTable == entry.entityTable &&
        existing.entityId == entry.entityId &&
        existing.fieldName == entry.fieldName &&
        existing.localValue == _encodeValue(entry.localValue) &&
        existing.remoteValue == _encodeValue(entry.remoteValue) &&
        existing.localUpdatedAt == entry.localUpdatedAt &&
        existing.remoteUpdatedAt == entry.remoteUpdatedAt &&
        existing.localDeviceId == entry.localDeviceId &&
        existing.remoteDeviceId == entry.remoteDeviceId;
  }

  Future<void> _writeConflict(SyncConflictEntry entry) async {
    final SyncConflictData? existing = await (db.select(db.syncConflict)
          ..where((SyncConflict t) => t.id.equals(entry.id)))
        .getSingleOrNull();
    if (existing != null &&
        existing.resolved == 0 &&
        _sameConflict(existing, entry)) {
      // The same disagreement is already waiting for the user. An undecided
      // conflict is re-evaluated every round, so rewriting the entry would only
      // inflate `rev`/`updated_at` without telling anybody anything new.
      return;
    }
    final int now = nowMillis();
    final String deviceId = await localDeviceId();
    await db.into(db.syncConflict).insertOnConflictUpdate(
          SyncConflictCompanion(
            id: Value<String>(entry.id),
            peerId: Value<String>(entry.peerId),
            entityTable: Value<String>(entry.entityTable),
            entityId: Value<String>(entry.entityId),
            fieldName: Value<String>(entry.fieldName),
            localValue: Value<String?>(_encodeValue(entry.localValue)),
            remoteValue: Value<String?>(_encodeValue(entry.remoteValue)),
            localUpdatedAt: Value<int>(entry.localUpdatedAt),
            remoteUpdatedAt: Value<int>(entry.remoteUpdatedAt),
            localDeviceId: Value<String>(entry.localDeviceId),
            remoteDeviceId: Value<String>(entry.remoteDeviceId),
            resolved: const Value<int>(0),
            createdAt: Value<int>(existing?.createdAt ?? now),
            updatedAt: Value<int>(now),
            deletedAt: const Value<int?>(null),
            originDeviceId: Value<String>(deviceId),
            rev: Value<int>((existing?.rev ?? 0) + 1),
          ),
        );
  }

  /// Merges a remote upsert into the local row it belongs to.
  ///
  /// [rowId] is the primary key of the local row, which is not always the
  /// remote op's entity id: a natural key lookup can redirect the op onto a
  /// row this device created under its own id.
  Future<_WriteOutcome> _mergeUpsert({
    required _TableShape shape,
    required SyncOp op,
    required String peerId,
    required Map<String, Object?> local,
    required String rowId,
    required int order,
    required bool pendingLocalWrite,
  }) async {
    final int localUpdatedAt = _asInt(local['updated_at']);
    final String localDeviceId = _asString(local['origin_device_id']);
    final int remoteUpdatedAt = op.createdAt;

    final Map<String, Object?> changed = <String, Object?>{};
    int conflicts = 0;

    for (final MapEntry<String, Object?> field in op.payload.entries) {
      final String column = field.key;
      if (_engineOwnedPayloadFields.contains(column) ||
          !shape.hasColumn(column)) {
        continue;
      }
      final Object? remoteValue = field.value;
      final Object? localValue = local[column];
      if (_sameValue(localValue, remoteValue)) {
        continue;
      }
      if (order > 0) {
        changed[column] = remoteValue;
        continue;
      }
      // A stamp that merely loses is settled history: the local value stays and
      // the user is not asked. Only an unsynced local write — a change no peer
      // has received yet — must not be dropped silently.
      if (order < 0 && pendingLocalWrite) {
        await _writeConflict(
          SyncConflictEntry(
            peerId: peerId,
            entityTable: op.entityTable,
            entityId: rowId,
            fieldName: column,
            localValue: localValue,
            remoteValue: remoteValue,
            localUpdatedAt: localUpdatedAt,
            remoteUpdatedAt: remoteUpdatedAt,
            localDeviceId: localDeviceId,
            remoteDeviceId: op.deviceId,
          ),
        );
        conflicts++;
      }
    }

    if (changed.isEmpty) {
      return _WriteOutcome(conflicts: conflicts);
    }

    // The row's own clock only moves forward, and it always records who wrote
    // last, so a later tie-break compares a real device id.
    final int mergedUpdatedAt =
        remoteUpdatedAt > localUpdatedAt ? remoteUpdatedAt : localUpdatedAt;
    changed['updated_at'] = mergedUpdatedAt;
    changed['origin_device_id'] = op.deviceId;
    await _updateRow(shape, rowId, changed, bumpRevision: true);
    return _WriteOutcome(applied: changed.length - 2, conflicts: conflicts);
  }

  /// Writes the tombstone of a remote delete onto the local row.
  ///
  /// [rowId] is the primary key of the local row: a delete that carries the
  /// table's unique key is redirected onto the row that key names, so the
  /// tombstone lands on the existing row instead of a duplicate.
  Future<_WriteOutcome> _applyDelete({
    required _TableShape shape,
    required SyncOp op,
    required String peerId,
    required Map<String, Object?> local,
    required String rowId,
    required int order,
    required bool pendingLocalWrite,
  }) async {
    if (!shape.hasColumn('deleted_at')) {
      return const _WriteOutcome(skipped: 1);
    }
    final int remoteDeletedAt = _deletedAt(op);
    final Object? localDeletedAt = local['deleted_at'];
    if (localDeletedAt is int && localDeletedAt == remoteDeletedAt) {
      return const _WriteOutcome();
    }

    final int localUpdatedAt = _asInt(local['updated_at']);
    final String localDeviceId = _asString(local['origin_device_id']);
    if (order < 0) {
      if (!pendingLocalWrite) {
        // A stale delete loses to a newer local row: keep the row, stay quiet.
        return const _WriteOutcome();
      }
      await _writeConflict(
        SyncConflictEntry(
          peerId: peerId,
          entityTable: op.entityTable,
          entityId: rowId,
          fieldName: 'deleted_at',
          localValue: localDeletedAt,
          remoteValue: remoteDeletedAt,
          localUpdatedAt: localUpdatedAt,
          remoteUpdatedAt: remoteDeletedAt,
          localDeviceId: localDeviceId,
          remoteDeviceId: op.deviceId,
        ),
      );
      return const _WriteOutcome(conflicts: 1);
    }
    if (order == 0) {
      return const _WriteOutcome();
    }

    await _updateRow(
      shape,
      rowId,
      <String, Object?>{
        'deleted_at': remoteDeletedAt,
        'updated_at': remoteDeletedAt > localUpdatedAt
            ? remoteDeletedAt
            : localUpdatedAt,
        'origin_device_id': op.deviceId,
      },
      bumpRevision: true,
    );
    return const _WriteOutcome(applied: 1);
  }

  Future<_WriteOutcome> _insertRemoteRow({
    required _TableShape shape,
    required SyncOp op,
    required String peerId,
  }) async {
    final Map<String, Object?> values = <String, Object?>{};
    if (shape.hasColumn('id')) {
      values['id'] = op.entityId;
    }
    if (shape.hasColumn('created_at')) {
      values['created_at'] = op.createdAt;
    }
    if (shape.hasColumn('updated_at')) {
      values['updated_at'] = op.createdAt;
    }
    if (shape.hasColumn('origin_device_id')) {
      values['origin_device_id'] = op.deviceId;
    }
    if (shape.hasColumn('rev')) {
      values['rev'] = 1;
    }
    if (op.op == 'delete' && shape.hasColumn('deleted_at')) {
      values['deleted_at'] = _deletedAt(op);
    }
    for (final MapEntry<String, Object?> field in op.payload.entries) {
      if (_engineOwnedPayloadFields.contains(field.key) ||
          !shape.hasColumn(field.key)) {
        continue;
      }
      values[field.key] = field.value;
    }

    final List<String> missing = <String>[];
    for (final _TableColumn column in shape.columns) {
      if (values.containsKey(column.name)) {
        continue;
      }
      if (column.notNull && column.defaultValue == null) {
        missing.add(column.name);
      }
    }
    if (missing.isNotEmpty) {
      await _writeConflict(
        SyncConflictEntry(
          peerId: peerId,
          entityTable: op.entityTable,
          entityId: op.entityId,
          fieldName: missingColumnsFieldName,
          localValue: missing,
          remoteValue: null,
          localUpdatedAt: 0,
          remoteUpdatedAt: op.createdAt,
          localDeviceId: '',
          remoteDeviceId: op.deviceId,
        ),
      );
      return const _WriteOutcome(conflicts: 1, skipped: 1);
    }

    final List<String> columns = values.keys.toList(growable: false);
    final String placeholders = List<String>.generate(
      columns.length,
      (int index) => '?${index + 1}',
    ).join(', ');
    final String columnList = columns
        .map((String column) => '"$column"')
        .join(', ');
    final List<Variable<Object>> variables = columns
        .map((String column) => Variable<Object>(_bindValue(values[column])))
        .toList(growable: false);

    final int inserted = await db.customInsert(
      'INSERT INTO "${op.entityTable}" ($columnList) VALUES ($placeholders) '
      'ON CONFLICT(id) DO NOTHING',
      variables: variables,
      updates: <ResultSetImplementation>{_tableFor(op.entityTable)},
    );
    return inserted > 0
        ? const _WriteOutcome(applied: 1)
        : const _WriteOutcome(skipped: 1);
  }

  /// Rewrites one row, addressed by its own primary key.
  Future<void> _updateRow(
    _TableShape shape,
    String rowId,
    Map<String, Object?> values, {
    required bool bumpRevision,
  }) async {
    final List<String> columns = values.keys.toList(growable: false);
    final List<String> assignments = <String>[];
    final List<Variable<Object>> variables = <Variable<Object>>[];
    for (int index = 0; index < columns.length; index++) {
      assignments.add('"${columns[index]}" = ?${index + 1}');
      variables.add(Variable<Object>(_bindValue(values[columns[index]])));
    }
    if (bumpRevision && shape.hasColumn('rev')) {
      assignments.add('"rev" = "rev" + 1');
    }
    variables.add(Variable<String>(rowId));
    await db.customUpdate(
      'UPDATE "${shape.name}" SET ${assignments.join(', ')} '
      'WHERE "id" = ?${variables.length}',
      variables: variables,
      updates: <ResultSetImplementation>{_tableFor(shape.name)},
    );
  }

  /// Reads the newest remote version already folded into `table`/`id`.
  Future<_Version?> _readAppliedVersion(String table, String id) async {
    final String key = '$_appliedVersionPrefix$table|$id';
    final SyncStateData? row = await (db.select(db.syncState)
          ..where((SyncState t) => t.key.equals(key)))
        .getSingleOrNull();
    if (row == null || row.deletedAt != null) {
      return null;
    }
    return _Version.parse(row.value);
  }

  /// Records [version] as folded in, so a replayed op becomes a silent no-op.
  ///
  /// The watermark lives in the local-only `sync_state` table on purpose:
  /// writing it into `oplog` would push it straight back to the peer.
  Future<void> _writeAppliedVersion(
    String table,
    String id,
    _Version version,
  ) async {
    final String key = '$_appliedVersionPrefix$table|$id';
    final int now = nowMillis();
    final String deviceId = await localDeviceId();
    await db.into(db.syncState).insertOnConflictUpdate(
          SyncStateCompanion.insert(
            id: key,
            key: key,
            value: Value<String>(version.encode()),
            createdAt: now,
            updatedAt: now,
            originDeviceId: deviceId,
          ),
        );
  }

  /// Whether `table`/[identities] still carries a local write the peer has not
  /// acknowledged.
  ///
  /// This is the only case that may block a remote write. An `oplog` row with
  /// `synced = 0` is a change the user made here and that no peer has received
  /// yet, so dropping it silently would lose data; that disagreement belongs in
  /// the conflict box. Anything already acknowledged is settled history and
  /// must never resurrect as a conflict — the reason the per-row watermark is
  /// *not* used as a row version, only as a replay guard.
  ///
  /// [identities] holds both the remote entity id and the local row id, because
  /// a natural key lookup can redirect an op onto a row this device created.
  Future<bool> _hasPendingLocalWrite(
    String table,
    Set<String> identities,
  ) async {
    final List<String> keys =
        identities.where((String id) => id.isNotEmpty).toList(growable: false);
    if (keys.isEmpty) {
      return false;
    }
    final List<String> placeholders = <String>[
      for (int index = 0; index < keys.length; index++) '?${index + 2}',
    ];
    final List<QueryRow> rows = await db.customSelect(
      'SELECT 1 AS "pending" FROM "oplog" '
      'WHERE "synced" = 0 AND "entity_table" = ?1 '
      'AND "entity_id" IN (${placeholders.join(', ')}) LIMIT 1',
      variables: <Variable<Object>>[
        Variable<String>(table),
        for (final String key in keys) Variable<String>(key),
      ],
      readsFrom: <ResultSetImplementation>{db.oplog},
    ).get();
    return rows.isNotEmpty;
  }

  Future<void> _raiseLamport(int candidate) async {
    final SyncStateData? row = await (db.select(db.syncState)
          ..where((SyncState t) => t.key.equals(lamportStateKey)))
        .getSingleOrNull();
    final int current = int.tryParse(row?.value ?? '') ?? 0;
    if (candidate <= current) {
      return;
    }
    final int now = nowMillis();
    if (row == null) {
      final String deviceId = await localDeviceId();
      await db.into(db.syncState).insert(
            SyncStateCompanion.insert(
              id: lamportStateKey,
              key: lamportStateKey,
              value: Value<String>('$candidate'),
              createdAt: now,
              updatedAt: now,
              originDeviceId: deviceId,
            ),
          );
      return;
    }
    await (db.update(db.syncState)..where((SyncState t) => t.id.equals(row.id)))
        .write(
      SyncStateCompanion(
        value: Value<String>('$candidate'),
        updatedAt: Value<int>(now),
        rev: Value<int>(row.rev + 1),
      ),
    );
  }

  Future<Map<String, Object?>?> _selectRow(String table, String id) async {
    final List<QueryRow> rows = await db.customSelect(
      'SELECT * FROM "$table" WHERE "id" = ?1',
      variables: <Variable<Object>>[Variable<String>(id)],
      readsFrom: <ResultSetImplementation>{_tableFor(table)},
    ).get();
    return rows.isEmpty ? null : rows.first.data;
  }

  Future<_TableShape> _tableShape(String table) async {
    final _TableShape? cached = _shapes[table];
    if (cached != null) {
      return cached;
    }
    final List<QueryRow> rows =
        await db.customSelect('PRAGMA table_info("$table")').get();
    final List<_TableColumn> columns = <_TableColumn>[];
    for (final QueryRow row in rows) {
      final String name = _asString(row.data['name']);
      if (name.isEmpty) {
        continue;
      }
      columns.add(
        _TableColumn(
          name: name,
          type: _asString(row.data['type']).toUpperCase(),
          notNull: _asInt(row.data['notnull']) != 0,
          defaultValue: row.data['dflt_value'] as String?,
        ),
      );
    }
    final List<List<String>> naturalKeys = await _readNaturalKeys(table);
    final _TableShape shape = _TableShape(table, columns, naturalKeys);
    _shapes[table] = shape;
    return shape;
  }

  /// Reads the unique keys of `table` that are not its primary key.
  ///
  /// The keys come from the live schema (`PRAGMA index_list`), so the engine
  /// never hardcodes a table name: every table carrying an extra unique
  /// constraint gets the same treatment. A key that mentions a column the
  /// engine owns is skipped — that would name the row, not identify it.
  Future<List<List<String>>> _readNaturalKeys(String table) async {
    final List<QueryRow> indexRows =
        await db.customSelect('PRAGMA index_list("$table")').get();
    final List<List<String>> keys = <List<String>>[];
    for (final QueryRow index in indexRows) {
      if (_asInt(index.data['unique']) != 1) {
        continue;
      }
      if (_asString(index.data['origin']) == 'pk') {
        continue;
      }
      if (_asInt(index.data['partial']) != 0) {
        continue;
      }
      final String indexName = _asString(index.data['name']);
      if (indexName.isEmpty) {
        continue;
      }
      final List<QueryRow> infoRows =
          await db.customSelect('PRAGMA index_info("$indexName")').get();
      final List<String> columns = <String>[];
      for (final QueryRow info in infoRows) {
        final String column = _asString(info.data['name']);
        if (column.isEmpty) {
          continue;
        }
        columns.add(column);
      }
      if (columns.isEmpty) {
        continue;
      }
      if (columns.any(_engineOwnedPayloadFields.contains)) {
        continue;
      }
      keys.add(columns);
    }
    return keys;
  }

  /// Finds the local row a remote op belongs to, through the table's natural
  /// keys.
  ///
  /// A peer that created the row on its own device carries a primary key this
  /// device has never seen, while the unique key still names the very same
  /// row. Matching on that key redirects the op onto the local row instead of
  /// inserting a duplicate the unique constraint would reject. Only a key the
  /// op's payload carries completely can identify a row, and an ambiguous
  /// match is refused: guessing would merge two different rows.
  Future<Map<String, Object?>?> _resolveNaturalKeyRow(
    _TableShape shape,
    SyncOp op,
  ) async {
    for (final List<String> key in shape.naturalKeys) {
      final List<Object?> values = <Object?>[];
      bool complete = true;
      for (final String column in key) {
        final Object? value = op.payload[column];
        if (value == null) {
          complete = false;
          break;
        }
        values.add(value);
      }
      if (!complete) {
        continue;
      }
      final List<String> clauses = <String>[];
      final List<Variable<Object>> variables = <Variable<Object>>[];
      for (int index = 0; index < key.length; index++) {
        clauses.add('"${key[index]}" = ?${index + 1}');
        variables.add(Variable<Object>(_bindValue(values[index])));
      }
      final List<QueryRow> rows = await db.customSelect(
        'SELECT * FROM "${shape.name}" WHERE ${clauses.join(' AND ')} LIMIT 2',
        variables: variables,
        readsFrom: <ResultSetImplementation>{_tableFor(shape.name)},
      ).get();
      if (rows.length == 1) {
        return rows.first.data;
      }
      if (rows.length > 1) {
        return null;
      }
    }
    return null;
  }

  TableInfo<Table, dynamic> _tableFor(String name) {
    for (final TableInfo<Table, dynamic> table in db.allTables) {
      if (table.actualTableName == name) {
        return table;
      }
    }
    return db.oplog;
  }
}

/// Sync cursor that is further along, comparing `(lamport, device_id)`.
SyncCursor _newestCursor(SyncCursor base, List<SyncOp> ops) {
  SyncCursor newest = base;
  for (final SyncOp op in ops) {
    if (op.lamport > newest.lamport ||
        (op.lamport == newest.lamport &&
            op.deviceId.compareTo(newest.deviceId) > 0)) {
      newest = SyncCursor(lamport: op.lamport, deviceId: op.deviceId);
    }
  }
  return newest;
}

/// Key of one row in the "undecided conflict" set: table plus row id.
String _conflictKey(String table, String id) => '$table|$id';

/// Cursor that sits immediately before [version].
///
/// A cursor is exclusive (`lamport > ?1 OR (lamport = ?1 AND device_id > ?2)`),
/// so dropping the device id of a non-empty one is enough to have the peer send
/// that very op again; the empty device id sorts before every real one.
SyncCursor _cursorBefore(_Version version) {
  if (version.deviceId.isEmpty) {
    return SyncCursor(
      lamport: version.lamport > 0 ? version.lamport - 1 : 0,
      deviceId: '',
    );
  }
  return SyncCursor(lamport: version.lamport, deviceId: '');
}

/// Whether [a] comes strictly before [b] in `(lamport, device_id)` order.
bool _isBeforeCursor(SyncCursor a, SyncCursor b) {
  if (a.lamport != b.lamport) {
    return a.lamport < b.lamport;
  }
  return a.deviceId.compareTo(b.deviceId) < 0;
}

/// Holds [pulled] back to [ceiling] when an undecided conflict must be resent.
///
/// Never moves the cursor forward and never moves it below the position of the
/// oldest conflicting op: the point of lowering it is exactly that the peer
/// starts over at that op.
SyncCursor _holdPullCursor(SyncCursor pulled, SyncCursor? ceiling) {
  if (ceiling == null) {
    return pulled;
  }
  return _isBeforeCursor(ceiling, pulled) ? ceiling : pulled;
}

/// A totally ordered version: the oplog `(lamport, deviceId)` pair.
///
/// This orders the **stream**, not the rows: it tells whether an op has already
/// been folded in ([_appliedVersionPrefix]) and how to sort a batch so a field
/// diff never arrives before the create it belongs to. It deliberately does
/// *not* decide who wins a row, because a Lamport counter pulled from a peer can
/// sit far above a later write of that peer's own device — see
/// [_compareWriteStamps] for the rule that does decide it.
class _Version implements Comparable<_Version> {
  const _Version(this.lamport, this.deviceId);

  /// Parses the `"<lamport>|<deviceId>"` form persisted in `sync_state`.
  static _Version? parse(Object? raw) {
    if (raw is! String) {
      return null;
    }
    final int separator = raw.indexOf('|');
    if (separator <= 0) {
      return null;
    }
    final int? lamport = int.tryParse(raw.substring(0, separator));
    if (lamport == null) {
      return null;
    }
    return _Version(lamport, raw.substring(separator + 1));
  }

  /// Lamport counter of the write that produced this version.
  final int lamport;

  /// Device that produced the write; the deterministic tie breaker.
  final String deviceId;

  /// The exact string written into `sync_state`.
  String encode() => '$lamport|$deviceId';

  @override
  int compareTo(_Version other) {
    if (lamport != other.lamport) {
      return lamport > other.lamport ? 1 : -1;
    }
    return deviceId.compareTo(other.deviceId);
  }

  @override
  String toString() => 'Version($lamport, $deviceId)';
}

/// Sorts a batch so an op is always visited after every op it supersedes.
int _compareOpOrder(SyncOp a, SyncOp b) {
  final int byLamport = a.lamport.compareTo(b.lamport);
  if (byLamport != 0) {
    return byLamport;
  }
  final int byDevice = a.deviceId.compareTo(b.deviceId);
  if (byDevice != 0) {
    return byDevice;
  }
  return a.createdAt.compareTo(b.createdAt);
}

/// Orders two writes of the same row by the row's own clock.
///
/// Lamport counters cannot order concurrent writes of one row: they are only
/// comparable along a causal chain, so a device that pulled a far-ahead counter
/// would shadow every later write of the peer that produced it, forever. The
/// row's `updated_at` (milliseconds) is the "last writer wins" clock the user
/// actually experiences, and the writing device id breaks an exact tie of the
/// same millisecond so both ends deterministically pick the same winner.
///
/// Returns `1` when the remote write is the newer one, `-1` when the local one
/// is, and `0` when both stamps name the very same write.
int _compareWriteStamps({
  required int remoteAt,
  required String remoteDeviceId,
  required int localAt,
  required String localDeviceId,
}) {
  if (remoteAt != localAt) {
    return remoteAt > localAt ? 1 : -1;
  }
  return remoteDeviceId.compareTo(localDeviceId);
}

/// Whether two column values are the same once written to SQLite.
bool _sameValue(Object? left, Object? right) {
  if (left == null || right == null) {
    return left == right;
  }
  if (left is num && right is num) {
    return left == right;
  }
  if (left is bool && right is num) {
    return (left ? 1 : 0) == right;
  }
  if (left is num && right is bool) {
    return left == (right ? 1 : 0);
  }
  return left == right;
}

/// Deletion timestamp carried by a delete op.
int _deletedAt(SyncOp op) {
  final Object? value = op.payload['deleted_at'];
  if (value is int) {
    return value;
  }
  if (value is String) {
    return int.tryParse(value) ?? op.createdAt;
  }
  return op.createdAt;
}

/// Converts a value into something SQLite can bind.
Object? _bindValue(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is bool) {
    return value ? 1 : 0;
  }
  if (value is Map || value is List) {
    return jsonEncode(value);
  }
  return value;
}

/// Serializes a conflict value for the `local_value` / `remote_value` columns.
String _encodeValue(Object? value) {
  if (value == null) {
    return 'null';
  }
  if (value is num || value is String || value is bool) {
    return jsonEncode(value);
  }
  if (value is List || value is Map) {
    try {
      return jsonEncode(value);
    } on JsonUnsupportedObjectError {
      return value.toString();
    }
  }
  if (value is Uint8List) {
    return base64Encode(value);
  }
  return value.toString();
}

int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? 0;
  }
  return 0;
}

String _asString(Object? value) => value is String ? value : '';

SyncOp _opFromRow(QueryRow row) {
  final Object? rawPayload = row.data['payload'];
  Map<String, Object?> payload = const <String, Object?>{};
  if (rawPayload is String && rawPayload.isNotEmpty) {
    try {
      final Object? decoded = jsonDecode(rawPayload);
      if (decoded is Map) {
        payload = decoded.map(
          (Object? key, Object? value) =>
              MapEntry<String, Object?>(key.toString(), value),
        );
      }
    } on FormatException {
      payload = const <String, Object?>{};
    }
  }
  return SyncOp(
    entityTable: _asString(row.data['entity_table']),
    entityId: _asString(row.data['entity_id']),
    op: _asString(row.data['op']),
    payload: payload,
    lamport: _asInt(row.data['lamport']),
    deviceId: _asString(row.data['device_id']),
    createdAt: _asInt(row.data['created_at']),
  );
}

class _TableColumn {
  const _TableColumn({
    required this.name,
    required this.type,
    required this.notNull,
    required this.defaultValue,
  });

  final String name;
  final String type;
  final bool notNull;
  final String? defaultValue;
}

class _TableShape {
  _TableShape(this.name, this.columns, this.naturalKeys);

  final String name;
  final List<_TableColumn> columns;

  /// Unique keys of the table that are not the primary key.
  final List<List<String>> naturalKeys;

  bool hasColumn(String column) {
    for (final _TableColumn candidate in columns) {
      if (candidate.name == column) {
        return true;
      }
    }
    return false;
  }
}

class _WriteOutcome {
  const _WriteOutcome({
    this.applied = 0,
    this.conflicts = 0,
    this.skipped = 0,
  });

  final int applied;
  final int conflicts;
  final int skipped;
}