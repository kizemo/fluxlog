// G7 helper: offline usability.
//
// 1. Prove the network really is unreachable from this process by dialing an
//    RFC 5737 documentation address (203.0.113.1:9) with a short timeout.
//    We never touch adapters / firewall / proxy settings.
// 2. With that unreachable network state in effect, exercise business CRUD
//    over an in-memory database + FluxLogRepositories, covering three synced
//    tables (day_log / plan_item / todo), and assert the local oplog grows by
//    exactly one row per write with the expected entity_table.
// 3. Point a WebDavTransport at the same unreachable address and assert the
//    sync surfaces a classified failure instead of hanging or silently
//    reporting success. Bad samples: ok=true, or a raw transport exception
//    with no readable kind.
//
// Output contract (parsed by tools/gates/g7_offline_usable.ps1):
//   G7_NET_FAILED=0|1
//   G7_NET_ELAPSED_MS=<n>
//   G7_NET_HANG_BUDGET_MS=<n>
//   G7_OPLOG_TOTAL=<n>
//   G7_ENTITIES=<csv>
//   G7_WEBDAV_OFFLINE_THREW=0|1
//   G7_WEBDAV_OFFLINE_KIND=<kind|(none)>
//   G7_WEBDAV_OFFLINE_ERROR=<type|(none)>
//   G7_WEBDAV_OFFLINE_ELAPSED_MS=<n>
//   G7_VIOLATION=<detail>        (zero or more lines)
//   G7_VIOLATION_COUNT=<n>
//   G7_DART_FATAL=<detail>       (fatal path only)
//
// Exit codes: 0 = no violations, 1 = violations, 2 = fatal.

import 'dart:io';
import 'dart:typed_data';

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:core_sync/core_sync.dart';

const int netHangBudgetMs = 8000;
const int netTimeoutMs = 900;
const String unreachableHost = '203.0.113.1';
const int unreachablePort = 9;

final List<String> _violations = <String>[];

void _violate(String detail) {
  _violations.add(detail);
  stdout.writeln('G7_VIOLATION=$detail');
}

Future<void> main(List<String> args) async {
  FluxLogDatabase? db;
  try {
    db = openInMemoryFluxLogDatabase();
    final repos = FluxLogRepositories(db, deviceId: 'g7-offline-device');

    // ---- Step 1: assert the network is unusable, and that we do not hang. ----
    final Stopwatch netWatch = Stopwatch()..start();
    bool netFailed = false;
    String netDetail = '';
    try {
      final Socket socket = await Socket.connect(
        unreachableHost,
        unreachablePort,
        // ignore: avoid_redundant_argument_values
        timeout: const Duration(milliseconds: netTimeoutMs),
      );
      socket.destroy();
    } on Object catch (error) {
      netFailed = true;
      netDetail = error.runtimeType.toString();
    }
    netWatch.stop();
    final int netElapsedMs = netWatch.elapsedMilliseconds;

    stdout.writeln('G7_NET_FAILED=${netFailed ? 1 : 0}');
    stdout.writeln('G7_NET_ELAPSED_MS=$netElapsedMs');
    stdout.writeln('G7_NET_HANG_BUDGET_MS=$netHangBudgetMs');
    if (!netFailed) {
      _violate('network_unexpectedly_reachable=$unreachableHost:$unreachablePort');
    }
    if (netElapsedMs > netHangBudgetMs) {
      _violate('network_probe_hang_ms=$netElapsedMs>budget=$netHangBudgetMs');
    }
    stdout.writeln('G7_NET_PROBE=$netDetail');

    // ---- Step 2: business CRUD while offline, one oplog row per write. ----
    final List<String> entities = <String>[];
    int expectedTotal = 0;

    Future<T> step<T>(
      String label,
      String expectedEntity,
      Future<T> Function() action,
    ) async {
      final int before = await _oplogCount(db!);
      T value;
      try {
        value = await action();
      } on Object catch (error) {
        _violate('write_failed[$label]=$error');
        rethrow;
      }
      final List<OplogData> rows = await _oplogRows(db!);
      final int after = rows.length;
      if (after != before + 1) {
        _violate('oplog_delta[$label]=${after - before}n(expected=1)');
      }
      if (rows.isNotEmpty) {
        final String actual = rows.last.entityTable;
        if (actual != expectedEntity) {
          _violate('oplog_entity[$label]=$actual(expected=$expectedEntity)');
        }
      } else {
        _violate('oplog_empty[$label]');
      }
      entities.add(expectedEntity);
      expectedTotal += 1;
      return value;
    }

    // day_log: create (implicit) + update.
    final DayLogData day = await step<DayLogData>(
      'day_log.ensureByDate',
      'day_log',
      () => repos.dayLog.ensureByDate('2026-12-09'),
    );
    await step<void>(
      'day_log.setMode',
      'day_log',
      () => repos.dayLog.setMode(day.id, 'minimal'),
    );

    // plan_item: create + soft delete.
    final String planId = await step<String>(
      'plan_item.create',
      'plan_item',
      () => repos.planItem.create(
        date: '2026-12-09',
        title: 'G7 offline plan item',
      ),
    );
    await step<void>(
      'plan_item.softDelete',
      'plan_item',
      () => repos.planItem.softDelete(planId),
    );

    // todo: create + markDone + soft delete.
    final String todoId = await step<String>(
      'todo.create',
      'todo',
      () => repos.todo.create(title: 'G7 offline todo'),
    );
    await step<void>(
      'todo.markDone',
      'todo',
      () => repos.todo.markDone(todoId),
    );
    await step<void>(
      'todo.softDelete',
      'todo',
      () => repos.todo.softDelete(todoId),
    );

    final int total = await _oplogCount(db);
    stdout.writeln('G7_OPLOG_TOTAL=$total');
    stdout.writeln('G7_OPLOG_EXPECTED=$expectedTotal');
    stdout.writeln('G7_ENTITIES=${entities.toSet().join(',')}');
    if (total != expectedTotal) {
      _violate('oplog_total=$total(expected=$expectedTotal)');
    }
    if (entities.toSet().length < 3) {
      _violate('entity_coverage=${entities.toSet().length}n(expected>=3)');
    }

    // ---- Step 3: sync UI failure state (G7_UI_FAILURE_STATE). ----
    //
    // Leg A (runtime): drive a real pairing attempt against a loopback port
    // that is bound and then closed, so the refusal is genuine, and classify
    // the error the caller actually receives.
    // Leg B (static): both sync pages must map >=3 distinct protocol error
    // codes and expose >=3 distinct, human-readable user texts that carry no
    // raw socket dump.
    final ServerSocket closedProbe =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final int deadPort = closedProbe.port;
    await closedProbe.close();

    Object? runtimeError;
    String runtimeClass = 'none';
    try {
      final PairingService pairing = PairingService(
        db: db,
        oplogWriter: OplogWriter(db, deviceId: 'g7-ui-failure-device'),
      );
      await pairing.pairWithPeer(
        host: InternetAddress.loopbackIPv4.address,
        port: deadPort,
        machineCode: 'ABCD-EFGH-IJKL-MNOP',
        password: 'g7-probe-password',
        displayName: 'g7 ui probe',
      );
    } on Object catch (error) {
      runtimeError = error;
      runtimeClass = error.runtimeType.toString();
    }
    final bool runtimeClassified = _isClassified(runtimeError);
    if (runtimeError == null) {
      _violate('sync_ui_runtime_no_error=port$deadPort');
    } else if (!runtimeClassified) {
      _violate('sync_ui_runtime_unclassified=$runtimeClass');
    }

    final String root = _repoRoot();
    const String desktopRel = 'apps/desktop/lib/src/pages/sync_page.dart';
    const String mobileRel = 'apps/desktop/lib/src/mobile/mobile_sync_tab.dart';
    final String? desktopSrc = _readIfExists('$root/$desktopRel');
    final String? mobileSrc = _readIfExists('$root/$mobileRel');
    if (desktopSrc == null) {
      _violate('sync_ui_missing:$desktopRel');
    }
    if (mobileSrc == null) {
      _violate('sync_ui_missing:$mobileRel');
    }

    final List<String> l10nPool = _l10nPool(root);

    final _UiLeg desktop = _inspectUi(
      src: desktopSrc,
      anchor: 'String syncPairErrorText(',
      pool: l10nPool,
      runtimeClass: runtimeClass,
      runtimeError: runtimeError,
    );
    final _UiLeg mobile = _inspectUi(
      src: mobileSrc,
      anchor: 'String _pairFailureText(',
      pool: l10nPool,
      runtimeClass: runtimeClass,
      runtimeError: runtimeError,
    );

    if (desktopSrc != null) {
      if (desktop.codes < 3) {
        _violate('sync_ui_codes_desktop=${desktop.codes}n(expected>=3)');
      }
      if (desktop.texts < 3) {
        _violate('sync_ui_texts_desktop=${desktop.texts}n(expected>=3)');
      }
      if (!desktop.guarded) {
        _violate('sync_ui_guard_desktop=0(type=$runtimeClass)');
      }
      if (!desktop.readable) {
        _violate('sync_ui_text_dump_desktop=1');
      }
    }
    if (mobileSrc != null) {
      if (mobile.codes < 3) {
        _violate('sync_ui_codes_mobile=${mobile.codes}n(expected>=3)');
      }
      if (mobile.texts < 3) {
        _violate('sync_ui_texts_mobile=${mobile.texts}n(expected>=3)');
      }
      if (!mobile.guarded) {
        _violate('sync_ui_guard_mobile=0(type=$runtimeClass)');
      }
      if (!mobile.readable) {
        _violate('sync_ui_text_dump_mobile=1');
      }
    }

    final bool runtimeReadable = desktop.readable &&
        mobile.readable &&
        desktop.guarded &&
        mobile.guarded &&
        desktop.texts >= 3 &&
        mobile.texts >= 3;
    final bool uiFailureState = runtimeClassified &&
        runtimeReadable &&
        desktop.codes >= 3 &&
        mobile.codes >= 3;

    stdout.writeln('G7_UI_FAILURE_STATE=${uiFailureState ? 1 : 0}');
    stdout.writeln('G7_UI_RUNTIME_CLASSIFIED=${runtimeClassified ? 1 : 0}');
    stdout.writeln('G7_UI_RUNTIME_READABLE=${runtimeReadable ? 1 : 0}');
    stdout.writeln('G7_UI_RUNTIME_CLASS=$runtimeClass');
    stdout.writeln('G7_UI_CODES_DESKTOP=${desktop.codes}');
    stdout.writeln('G7_UI_CODES_MOBILE=${mobile.codes}');
    stdout.writeln('G7_UI_TEXTS_DESKTOP=${desktop.texts}');
    stdout.writeln('G7_UI_TEXTS_MOBILE=${mobile.texts}');

    // ---- Step 3: the WebDAV channel must fail loudly, not silently. ----
    await _webdavOfflineFailure();

    stdout.writeln('G7_VIOLATION_COUNT=${_violations.length}');
    await db.close();
    exit(_violations.isEmpty ? 0 : 1);
  } on Object catch (error, stack) {
    stdout.writeln('G7_DART_FATAL=$error');
    stdout.writeln('G7_DART_FATAL_STACK=${stack.toString().split('\n').first}');
    try {
      await db?.close();
    } on Object {
      // best effort
    }
    exit(2);
  }
}

/// Step 3: with the network unreachable, a WebDAV sync attempt must surface a
/// classified, readable failure and must not hang past the gate budget.
Future<void> _webdavOfflineFailure() async {
  final Stopwatch watch = Stopwatch()..start();
  final WebDavTransport transport = WebDavTransport(
    rootUri: Uri.parse('http://$unreachableHost:$unreachablePort/dav/'),
    deviceId: 'g7-offline-device',
    machineCode: 'g7me',
    peerMachineCode: 'g7peer',
    sessionKey: Uint8List.fromList(
      List<int>.generate(32, (int index) => index + 1),
    ),
    displayName: 'G7 offline',
    timeout: const Duration(milliseconds: 1200),
  );
  bool threw = false;
  String kind = '';
  String error = '';
  try {
    await transport.sync(
      cursor: SyncCursor.empty,
      ops: <SyncOp>[
        SyncOp(
          entityTable: 'note',
          entityId: 'g7-offline-1',
          op: 'upsert',
          payload: <String, Object?>{'title': 'g7 offline'},
          lamport: 1,
          deviceId: 'g7-offline-device',
          createdAt: 1700000000001,
        ),
      ],
    );
  } on SyncChannelException catch (exception) {
    threw = true;
    kind = exception.kind.name;
    error = exception.runtimeType.toString();
  } on Object catch (exception) {
    threw = true;
    error = exception.runtimeType.toString();
  } finally {
    transport.close();
  }
  watch.stop();
  final int elapsedMs = watch.elapsedMilliseconds;
  stdout.writeln('G7_WEBDAV_OFFLINE_THREW=${threw ? 1 : 0}');
  stdout.writeln('G7_WEBDAV_OFFLINE_KIND=${kind.isEmpty ? '(none)' : kind}');
  stdout.writeln('G7_WEBDAV_OFFLINE_ERROR=${error.isEmpty ? '(none)' : error}');
  stdout.writeln('G7_WEBDAV_OFFLINE_ELAPSED_MS=$elapsedMs');
  if (!threw) {
    _violate('webdav_offline_sync_silently_succeeded');
  } else if (error != 'SyncChannelException' ||
      (kind != SyncErrorKind.unreachable.name &&
          kind != SyncErrorKind.timeout.name)) {
    _violate('webdav_offline_failure_unreadable=kind:$kind,error:$error');
  }
  if (elapsedMs > netHangBudgetMs) {
    _violate('webdav_offline_hang_ms=$elapsedMs');
  }
}

Future<List<OplogData>> _oplogRows(FluxLogDatabase db) {
  return db.select(db.oplog).get();
}

Future<int> _oplogCount(FluxLogDatabase db) async {
  return (await _oplogRows(db)).length;
}

/// Protocol error codes the sync pages are expected to surface.
const Set<String> _protocolCodeLiterals = <String>{
  'bad_machine_code',
  'bad_password',
  'bad_version',
  'bad_request',
  'bad_signature',
  'replay_nonce',
};

/// `SyncErrorCodes.<identifier>` -> wire literal.
const Map<String, String> _codeLiteralOf = <String, String>{
  'badMachineCode': 'bad_machine_code',
  'badPassword': 'bad_password',
  'badVersion': 'bad_version',
  'badRequest': 'bad_request',
  'badSignature': 'bad_signature',
  'replayNonce': 'replay_nonce',
};

/// Substrings that betray a raw exception dump instead of a user-facing text.
const List<String> _rawDumpMarkers = <String>[
  'SocketException',
  'Exception:',
  'errno',
  'OS Error',
  'Failed host lookup',
  'Connection refused',
  'could not reach',
  '127.0.0.1:',
];

/// Outcome of the static leg for one sync page.
class _UiLeg {
  _UiLeg({
    required this.codes,
    required this.texts,
    required this.guarded,
    required this.readable,
  });

  /// Distinct protocol error codes the page discriminates.
  final int codes;

  /// Distinct, resolved, non-empty user texts in the failure mapping.
  final int texts;

  /// The page branches on the concrete runtime type of the probe error.
  final bool guarded;

  /// Every resolved text is readable and never echoes the raw error.
  final bool readable;

  static final _UiLeg absent =
      _UiLeg(codes: 0, texts: 0, guarded: false, readable: false);
}

/// True when [error] is a typed, machine-distinguishable core_sync failure.
bool _isClassified(Object? error) {
  if (error is PairingException) {
    return error.code.isNotEmpty;
  }
  if (error is SyncTimeoutException) {
    return true;
  }
  if (error is SyncTransportException) {
    return true;
  }
  return false;
}

/// Repository root: derived from this script's location, then from the cwd.
String _repoRoot() {
  final String script = Platform.script.toFilePath();
  final String derived = File(script).parent.parent.parent.parent.path;
  if (Directory('$derived/apps/desktop').existsSync()) {
    return derived;
  }
  final String cwd = Directory.current.path;
  if (Directory('$cwd/apps/desktop').existsSync()) {
    return cwd;
  }
  return derived;
}

String? _readIfExists(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  return file.readAsStringSync();
}

/// Text pool used to resolve `t.<key>` back to the literal the user sees.
List<String> _l10nPool(String root) {
  final List<String> pool = <String>[];
  final Directory parts =
      Directory('$root/apps/desktop/lib/src/l10n/parts');
  if (parts.existsSync()) {
    final List<File> files = parts
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
    for (final File f in files) {
      pool.add(f.readAsStringSync());
    }
  }
  final String? mobileStrings =
      _readIfExists('$root/apps/desktop/lib/src/mobile/mobile_strings.dart');
  if (mobileStrings != null) {
    pool.add(mobileStrings);
  }
  return pool;
}

/// Body of the first block opened after [anchor], matched by brace depth.
String? _functionBody(String src, String anchor) {
  final int start = src.indexOf(anchor);
  if (start < 0) {
    return null;
  }
  final int open = src.indexOf('{', start);
  if (open < 0) {
    return null;
  }
  int depth = 0;
  for (int i = open; i < src.length; i++) {
    final String ch = src[i];
    if (ch == '{') {
      depth += 1;
    } else if (ch == '}') {
      depth -= 1;
      if (depth == 0) {
        return src.substring(open + 1, i);
      }
    }
  }
  return null;
}

/// Distinct protocol error codes referenced by [src].
Set<String> _protocolCodesIn(String src) {
  final Set<String> found = <String>{};
  for (final Match m
      in RegExp(r'SyncErrorCodes\.([A-Za-z_]\w*)').allMatches(src)) {
    final String? literal = _codeLiteralOf[m.group(1)!];
    if (literal != null) {
      found.add(literal);
    }
  }
  for (final String literal in _protocolCodeLiterals) {
    if (src.contains("'$literal'") || src.contains('"$literal"')) {
      found.add(literal);
    }
  }
  return found;
}

/// Type names this file tests with `is <Type>`.
Set<String> _guardedTypes(String src) {
  return RegExp(r'\bis\s+([A-Z][A-Za-z0-9_]*)')
      .allMatches(src)
      .map((Match m) => m.group(1)!)
      .toSet();
}

/// Resolve `t.<key>` to the literal declared in the l10n pool.
///
/// A getter written as `_en ? 'a' : 'b'` keeps the last literal, i.e. the
/// Chinese branch, which is the one shipped in this repository's default UI.
String? _resolveText(List<String> pool, String key) {
  final RegExp re = RegExp('String get $key\\s*=>\\s*([\\s\\S]*?);');
  for (final String source in pool) {
    final Match? m = re.firstMatch(source);
    if (m == null) {
      continue;
    }
    final List<String> literals = RegExp(r"'((?:[^'\\]|\\.)*)'")
        .allMatches(m.group(1)!)
        .map((Match x) => x.group(1)!)
        .toList();
    if (literals.isEmpty) {
      return null;
    }
    return literals.last;
  }
  return null;
}

/// Distinct resolved user texts referenced from [body].
List<String> _uiTexts(List<String> pool, String body) {
  final Set<String> keys = RegExp(r'\bt\.([A-Za-z_]\w*)')
      .allMatches(body)
      .map((Match m) => m.group(1)!)
      .toSet();
  final List<String> texts = <String>[];
  for (final String key in keys) {
    final String? text = _resolveText(pool, key);
    if (text != null && text.trim().isNotEmpty && !texts.contains(text)) {
      texts.add(text);
    }
  }
  return texts;
}

/// True when every text is non-empty, is not a bare code, and carries no dump.
bool _allClean(List<String> texts) {
  if (texts.isEmpty) {
    return false;
  }
  for (final String text in texts) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (_protocolCodeLiterals.contains(trimmed)) {
      return false;
    }
    for (final String marker in _rawDumpMarkers) {
      if (text.contains(marker)) {
        return false;
      }
    }
  }
  return true;
}

/// True when no resolved text is the raw error string itself.
bool _noRawEcho(List<String> texts, Object? error) {
  if (error == null) {
    return false;
  }
  final String raw = error.toString().trim();
  for (final String text in texts) {
    if (text.trim() == raw) {
      return false;
    }
  }
  return true;
}

/// Run both static checks for one sync page.
_UiLeg _inspectUi({
  required String? src,
  required String anchor,
  required List<String> pool,
  required String runtimeClass,
  required Object? runtimeError,
}) {
  if (src == null) {
    return _UiLeg.absent;
  }
  final int codes = _protocolCodesIn(src).length;
  final String? body = _functionBody(src, anchor);
  final List<String> texts = body == null ? <String>[] : _uiTexts(pool, body);
  final bool guarded =
      body != null && _guardedTypes(src).contains(runtimeClass);
  final bool readable = body != null &&
      _allClean(texts) &&
      _noRawEcho(texts, runtimeError);
  return _UiLeg(
    codes: codes,
    texts: texts.length,
    guarded: guarded,
    readable: readable,
  );
}