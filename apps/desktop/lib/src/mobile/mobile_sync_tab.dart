// =============================================================================
// 移动端「同步」tab（B69 W3-C2）
// =============================================================================
// 三件事：扫描局域网里的电脑 / 用机器码 + 口令配对 / 立即做一次双向增量同步。
//
// 三件事全部经构造函数注入：扫描函数、配对函数、同步函数、已配对设备读取。
// 生产默认走 `providers.dart` 里的真实实现（`syncDeviceScannerProvider` /
// `pairingServiceProvider` / `syncEngineProvider` / `peerStoreProvider`）；
// 测试注入假实现 ⇒ 不真的发 UDP 广播、不真的连 41338（派工书 §7 硬要求）。
//
// 状态全部留在本 State：不往 `providers.dart` 加 provider（那是 C1 的写集），
// 也不 import 桌面端的 `pages/sync_page.dart`（同样是 C1 的写集）。
//
// 布局纪律：整页一个 ListView，卡片与按钮都用内在高度，不写死高度
// ⇒ 411 dp × 200% 字号下不出 `RenderFlex overflowed`。
//
// 失败文案纪律：任何异常都不把 `toString()` 怼到界面上，先归类成
// `_PairFailure` 之类的枚举，再在 build 里换成 `mobile_strings.dart` 的中/英文案。
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../lan_discovery_responder.dart';
import '../pages/sync_page.dart' show kMachineCodePattern, parseWebDavRoot;
// B76：WebDAV 帮助弹框放在中立的 widgets 文件里，桌面设置页与移动端共用同一份。
import '../widgets/sync_webdav_help_dialog.dart';
import '../providers.dart';
import '../sync/scan_pair_deep_link.dart';
import '../sync/scan_pair_qr.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 扫描注入点（形状与 `SyncDeviceScanner` 逐字相同，测试可直接传闭包）。
typedef MobileSyncScanner = Future<List<DiscoveredDevice>> Function({
  Duration? timeout,
});

/// 配对注入点。
typedef MobileSyncPairer = Future<PairOutcome> Function({
  required String host,
  required int port,
  required String machineCode,
  required String password,
  required String displayName,
});

/// 同步注入点。
typedef MobileSyncRunner = Future<SyncRunResult> Function(SyncPeerRow peer);

/// 已配对设备读取注入点。
typedef MobilePeerReader = Future<List<SyncPeerRow>> Function();

/// 本机设备标识读取注入点。
///
/// 发现报文里的 `deviceId` / `machineCode` 必须与配对、同步用的是**同一份**
/// 本机身份，否则对方按机器码配对成功、扫描结果里却是另一台设备。
typedef MobileDeviceIdReader = Future<String> Function();

/// 机器码规范化：去掉分组符与空白，转大写。
String normalizeMobileMachineCode(String raw) =>
    raw.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

/// 机器码格式校验：16 位 base32（`A-Z` + `2-7`），分组符可有可无。
bool isValidMobileMachineCode(String raw) =>
    RegExp(r'^[A-Z2-7]{16}$').hasMatch(normalizeMobileMachineCode(raw));

/// 状态行用的时钟文案（`HH:mm`）。
String mobileSyncClock(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}';
}

/// 配对失败的归类；界面文案由 [MobileSyncStrings] 决定（中英各一套）。
enum _PairFailure {
  noDevice,
  discoveryOnly,
  format,
  machineCode,
  password,
  version,
  offline,
  other,
}

/// 扫码后免口令导入一条对端凭据（B82-Q）。
///
/// 默认走 `PairingService.upsertPeerFromCredential`（A 段落盘的同一条路），
/// 测试注入假实现即可断言落库字段。
typedef MobileCredentialImporter = Future<SyncPeerRow> Function(
  PeerCredential credential,
);

/// WebDAV 配对（B81-W7）：手机端的跨网络配对入口。
///
/// 默认走 `PairingService.pairOverWebDav`，测试注入假实现即可断言入参 ——
/// 手机在测试环境里绝不可能真连一台 WebDAV 服务器。
typedef MobileWebDavPairer = Future<void> Function({
  required Uri rootUri,
  required String localMachineCode,
  required String peerMachineCode,
  required String pairingPassword,
  required String remoteUser,
  required String remotePassword,
});

/// 移动端「同步」tab。
class MobileSyncTab extends ConsumerStatefulWidget {
  /// 构造。注入点默认 `null` ⇒ 走 `providers.dart` 的真实实现。
  const MobileSyncTab({
    super.key,
    this.scan,
    this.pair,
    this.runSync,
    this.listPeers,
    this.localDeviceId,
    this.discoveryResponderFactory,
    this.readInitialLink,
    this.listenDeepLink,
    this.importCredential,
    this.webDavPair,
  });

  /// 局域网扫描（默认 `discoverLanDevices`）。
  final MobileSyncScanner? scan;

  /// 配对（默认 `PairingService.pairWithPeer`）。
  final MobileSyncPairer? pair;

  /// 立即同步（默认 `SyncEngine.syncWithPeer`）。
  final MobileSyncRunner? runSync;

  /// 已配对设备（默认 `PeerStore.listPeers`）。
  final MobilePeerReader? listPeers;

  /// 本机设备标识（默认 `SyncEngine.localDeviceId`）。
  final MobileDeviceIdReader? localDeviceId;

  /// 发现应答端工厂（默认真实 UDP 41337）。
  final LanDiscoveryResponderFactory? discoveryResponderFactory;

  /// 冷启动深链读取（默认 `readInitialDeepLink`，走
  /// `com.fluxlog.app/deeplink` 的 `getInitialLink`）。
  final DeepLinkInitialReader? readInitialLink;

  /// 热启动深链订阅（默认 `listenDeepLink`）。
  final DeepLinkListener? listenDeepLink;

  /// 扫码后免口令落库（默认 `PairingService.upsertPeerFromCredential`）。
  final MobileCredentialImporter? importCredential;

  /// WebDAV 配对（默认 `PairingService.pairOverWebDav`）。
  final MobileWebDavPairer? webDavPair;

  @override
  ConsumerState<MobileSyncTab> createState() => _MobileSyncTabState();
}

class _MobileSyncTabState extends ConsumerState<MobileSyncTab> {
  final TextEditingController _machineCode = TextEditingController();
  final TextEditingController _password = TextEditingController();

  /// WebDAV 通道（B81-W7）：服务器地址 / 账号名 / 账号口令 / 配对口令。
  ///
  /// 两个口令框都只做一次传递，成功后立刻清空；落库的只有地址与账号名
  /// （`WebDavConfigStore`），口令一个字节都不进数据库。
  final TextEditingController _webDavEndpoint = TextEditingController();
  final TextEditingController _webDavUser = TextEditingController();
  final TextEditingController _webDavRemotePassword = TextEditingController();
  final TextEditingController _webDavPairPassword = TextEditingController();
  bool _webDavPairing = false;
  String? _webDavNotice;

  List<SyncPeerRow> _peers = const <SyncPeerRow>[];
  List<DiscoveredDevice> _devices = const <DiscoveredDevice>[];
  DiscoveredDevice? _selectedDevice;
  String? _selectedPeerId;

  bool _scanning = false;
  bool _scanDone = false;
  bool _scanFailed = false;

  /// 扫描失败时的**分类**（B82-L1b）：`null` = 未知 / 无分类，走通用文案。
  DiscoveryFailureKind? _scanFailureKind;
  bool _pairing = false;
  bool _syncing = false;
  bool _syncFailed = false;

  _PairFailure? _pairFailure;

  DateTime? _lastSyncAt;
  int _lastApplied = 0;

  LanDiscoveryResponder? _discovery;
  bool _discoveryFailed = false;

  /// 扫码配对的结果提示（非法码 / 落库失败）；`null` = 无提示。
  String? _qrNotice;

  @override
  void initState() {
    super.initState();
    // provider 读取放在首帧之后：initState 里同步读 provider 会在
    // `ProviderScope` 尚未挂好时抛错。
    Future<void>.microtask(_loadPeers);
    // 手机也要能被电脑扫到（B82-L1a）：本端不提供直连，所以 `httpPort: 0`。
    Future<void>.microtask(_startDiscovery);
    // 扫码配对的深链入口（B82-Q）：冷启动取一次，热启动挂监听。
    Future<void>.microtask(_consumeInitialDeepLink);
    _listenForDeepLinks();
  }

  @override
  void dispose() {
    // 页面离开就必须收掉 UDP 监听：手机后台留着一个 41337 的监听，
    // 下一次进页面就会因为端口被自己占住而失败。
    unawaited(_stopDiscovery());
    // 只有走生产监听时才摘全局 handler；注入假实现时不动全局通道。
    if (widget.listenDeepLink == null) {
      stopListeningDeepLink();
    }
    _machineCode.dispose();
    _password.dispose();
    _webDavEndpoint.dispose();
    _webDavUser.dispose();
    _webDavRemotePassword.dispose();
    _webDavPairPassword.dispose();
    super.dispose();
  }

  // --- 发现应答 -------------------------------------------------------------

  /// 起发现应答端，宣告 `httpPort: 0`（只可被发现，不提供直连）。
  ///
  /// 失败只落在一条提示上，**不影响**扫描 / 配对 / 同步这三件事 ——
  /// 手机可以在没有多播权限的老系统上照常用「扫电脑 + 配对」。
  /// 本机 deviceId 的**唯一**取法：注入口优先，否则走 `SyncEngine`。
  ///
  /// 扫描自过滤（[_scanLan]）与应答端宣告（[_startDiscovery]）必须同源，
  /// 否则过滤用的标识与应答端广播出去的标识会对不上。
  Future<String> _readLocalDeviceId() {
    final MobileDeviceIdReader reader = widget.localDeviceId ??
        () => ref.read(syncEngineProvider).localDeviceId();
    return reader();
  }

  Future<void> _startDiscovery() async {
    try {
      final String deviceId = await _readLocalDeviceId();
      final LanDiscoveryResponderFactory factory =
          widget.discoveryResponderFactory ?? buildLanDiscoveryResponder;
      final LanDiscoveryResponder discovery = factory(
        deviceId: deviceId,
        machineCode: generateMachineCode(deviceId, utf8.encode(deviceId)),
        displayName: 'FluxLog',
        httpPort: 0,
      );
      await discovery.start();
      if (!mounted) {
        await discovery.stop();
        return;
      }
      setState(() {
        _discovery = discovery;
        _discoveryFailed = false;
      });
    } on Object {
      await _stopDiscovery();
      if (!mounted) {
        return;
      }
      setState(() => _discoveryFailed = true);
    }
  }

  /// 停发现应答端；未启动时是无操作，**不碰任何 state**（dispose 也会调）。
  Future<void> _stopDiscovery() async {
    final LanDiscoveryResponder? discovery = _discovery;
    _discovery = null;
    if (discovery == null) {
      return;
    }
    try {
      await discovery.stop();
    } catch (_) {
      // 关闭失败不阻塞页面；UDP socket 由下层 close() 释放。
    }
  }

  // --- 数据 -----------------------------------------------------------------

  Future<List<SyncPeerRow>> _readPeers() {
    final MobilePeerReader? injected = widget.listPeers;
    if (injected != null) {
      return injected();
    }
    return ref.read(peerStoreProvider).listPeers();
  }

  Future<void> _loadPeers() async {
    try {
      final List<SyncPeerRow> peers = await _readPeers();
      if (!mounted) {
        return;
      }
      setState(() {
        _peers = peers;
        if (_selectedPeerId == null && peers.isNotEmpty) {
          _selectedPeerId = peers.first.id;
        }
      });
    } on Object {
      // 读不到已配对设备（断网 / 库还没准备好）不能让页面炸：按空列表渲染，
      // 用户仍然可以扫描与配对（F8 离线可用）。
      if (!mounted) {
        return;
      }
      setState(() => _peers = const <SyncPeerRow>[]);
    }
  }

  SyncPeerRow? get _selectedPeer {
    for (final SyncPeerRow peer in _peers) {
      if (peer.id == _selectedPeerId) {
        return peer;
      }
    }
    return _peers.isEmpty ? null : _peers.first;
  }

  // --- 扫描 -----------------------------------------------------------------

  /// 扫描失败文案：按 `kind` 分流，未知 / 无分类回落通用文案（B82-L1b）。
  String _scanFailureText(AppLocalizations t) => switch (_scanFailureKind) {
        DiscoveryFailureKind.bindFailed => t.mobileSyncScanPortInUse,
        DiscoveryFailureKind.broadcastDisabled =>
          t.mobileSyncScanBroadcastBlocked,
        DiscoveryFailureKind.sendFailed => t.mobileSyncScanSendFailed,
        null => t.mobileSyncScanFailed,
      };

  void _finishScanFailure({DiscoveryFailureKind? kind}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _scanning = false;
      _scanDone = true;
      _scanFailed = true;
      _scanFailureKind = kind;
      _devices = const <DiscoveredDevice>[];
    });
  }

  /// 剔除扫描结果里**本机自己**那一条（B82-L1b · 自过滤）。
  ///
  /// 应答端绑 `0.0.0.0`，本机发往 `127.0.0.1` 的环回探测包会回到自己身上并被
  /// 应答，于是列表里出现本机。`selfDeviceId` 为空时原样返回（读不到标识时
  /// 宁可不滤，也不能把别人一起滤掉）。
  static List<DiscoveredDevice> _withoutSelf(
    List<DiscoveredDevice> found,
    String selfDeviceId,
  ) {
    if (selfDeviceId.isEmpty) {
      return found;
    }
    return found
        .where((DiscoveredDevice device) => device.deviceId != selfDeviceId)
        .toList(growable: false);
  }

  Future<void> _scanLan() async {
    if (_scanning) {
      return;
    }
    final MobileSyncScanner scanner =
        widget.scan ?? ref.read(syncDeviceScannerProvider);
    // 自过滤用的本机标识与应答端同源；读不到就只当作「不过滤」，不让
    // 取标识这件事把扫描本身搞挂。
    String selfDeviceId = '';
    try {
      selfDeviceId = await _readLocalDeviceId();
    } on Object {
      selfDeviceId = '';
    }
    setState(() {
      _scanning = true;
      _scanDone = false;
      _scanFailed = false;
      _scanFailureKind = null;
    });
    try {
      final List<DiscoveredDevice> found = await scanner(
        timeout: const Duration(milliseconds: defaultDiscoveryTimeoutMs),
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _scanning = false;
        _scanDone = true;
        _devices = _withoutSelf(found, selfDeviceId);
      });
    } on DiscoveryException catch (error) {
      // 看见 `kind` 才分流：先认具体失败，别让宽泛 catch 把它吞掉。
      _finishScanFailure(kind: error.kind);
    } on Object {
      _finishScanFailure();
    }
  }

  // --- 配对 -----------------------------------------------------------------

  Future<PairOutcome> _defaultPair({
    required String host,
    required int port,
    required String machineCode,
    required String password,
    required String displayName,
  }) {
    return ref.read(pairingServiceProvider).pairWithPeer(
          host: host,
          port: port,
          machineCode: machineCode,
          password: password,
          displayName: displayName,
        );
  }

  _PairFailure _mapPairError(Object error) {
    if (error is PairingException) {
      switch (error.code) {
        case SyncErrorCodes.badMachineCode:
          return _PairFailure.machineCode;
        case SyncErrorCodes.badPassword:
          return _PairFailure.password;
        case SyncErrorCodes.badVersion:
          return _PairFailure.version;
      }
      return _PairFailure.other;
    }
    if (error is SyncTimeoutException || error is SyncTransportException) {
      return _PairFailure.offline;
    }
    return _PairFailure.other;
  }

  Future<void> _pair() async {
    if (_pairing) {
      return;
    }
    // 格式校验先于「有没有选设备」：机器码本身非法时，用户看到的应该是
    // 「机器码应为 16 位」而不是「先选一台设备」。
    if (!isValidMobileMachineCode(_machineCode.text)) {
      setState(() => _pairFailure = _PairFailure.format);
      return;
    }
    final DiscoveredDevice? device = _selectedDevice;
    if (device == null) {
      setState(() => _pairFailure = _PairFailure.noDevice);
      return;
    }
    // `httpPort == 0` = 该端只可被发现、没有可连端口。连 0 号端口只会等到
    // 超时，不如直接说清原因。
    if (device.httpPort <= 0) {
      setState(() => _pairFailure = _PairFailure.discoveryOnly);
      return;
    }
    final MobileSyncPairer pairer = widget.pair ?? _defaultPair;
    setState(() {
      _pairing = true;
      _pairFailure = null;
    });
    try {
      final PairOutcome outcome = await pairer(
        host: device.address,
        port: device.httpPort,
        machineCode: normalizeMobileMachineCode(_machineCode.text),
        password: _password.text,
        displayName: device.displayName.isEmpty
            ? device.machineCode
            : device.displayName,
      );
      await _loadPeers();
      if (!mounted) {
        return;
      }
      setState(() {
        _pairing = false;
        _selectedPeerId = outcome.peer.id;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _pairing = false;
        _pairFailure = _mapPairError(error);
      });
    }
  }

  // --- 扫码配对（B82-Q）-----------------------------------------------------

  /// 冷启动：问原生要一次初始深链。没有通道（桌面/单测）时静默返回。
  Future<void> _consumeInitialDeepLink() async {
    final DeepLinkInitialReader reader =
        widget.readInitialLink ?? readInitialDeepLink;
    String? raw;
    try {
      raw = await reader();
    } on Object {
      raw = null;
    }
    if (raw == null || !mounted) {
      return;
    }
    await _handleDeepLinkUri(raw);
  }

  /// 热启动：挂深链监听。真正的解析/落库在 [_handleDeepLinkUri]。
  void _listenForDeepLinks() {
    final DeepLinkListener listener = widget.listenDeepLink ?? listenDeepLink;
    listener((String raw) {
      unawaited(_handleDeepLinkUri(raw));
    });
  }

  Future<SyncPeerRow> _defaultImport(PeerCredential credential) {
    return ref
        .read(pairingServiceProvider)
        .upsertPeerFromCredential(credential: credential);
  }

  /// 处理一条 `fluxlog://pair?...` 深链：解析 → 用户确认 → 免口令落库 → 立即同步。
  ///
  /// 解析失败只给一句提示、**不弹确认框**：让用户在「确定/取消」里选一件本来
  /// 就做不到的事，比直接说「码无效」更糟。
  Future<void> _handleDeepLinkUri(String raw) async {
    if (!mounted) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final ScanPairPayload? payload = parseScanPairUri(raw);
    if (payload == null) {
      setState(() => _qrNotice = t.mobileSyncQrInvalid);
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('mobile-sync-qr-confirm'),
        title: Text(t.mobileSyncQrTitle),
        content: Text(t.mobileSyncQrConfirmBody),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('mobile-sync-qr-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(t.mobileSyncQrCancel),
          ),
          FilledButton(
            key: const ValueKey<String>('mobile-sync-qr-confirm-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(t.mobileSyncQrConfirmOk),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final MobileCredentialImporter importer =
        widget.importCredential ?? _defaultImport;
    final SyncPeerRow row;
    try {
      row = await importer(
        PeerCredential(
          peerDeviceId: payload.deviceId,
          peerMachineCode: payload.machineCode,
          peerDisplayName: payload.displayName,
          host: payload.host,
          port: payload.port,
          sessionKeyBase64: payload.sessionKeyBase64,
          saltBase64: payload.saltBase64,
        ),
      );
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() => _qrNotice = t.mobileSyncQrFailed);
      return;
    }
    await _loadPeers();
    if (!mounted) {
      return;
    }
    setState(() {
      _selectedPeerId = row.id;
      _qrNotice = null;
    });
    // 配对成功立刻同步一次：扫码给出的承诺就是「扫完就能用」。
    await _syncNow();
  }

  // --- 同步 -----------------------------------------------------------------

  Future<SyncRunResult> _defaultSync(SyncPeerRow peer) {
    return ref.read(syncEngineProvider).syncWithPeer(peer);
  }

  Future<void> _syncNow() async {
    final SyncPeerRow? peer = _selectedPeer;
    if (_syncing || peer == null) {
      return;
    }
    final MobileSyncRunner runner = widget.runSync ?? _defaultSync;
    setState(() {
      _syncing = true;
      _syncFailed = false;
    });
    try {
      final SyncRunResult result = await runner(peer);
      if (!mounted) {
        return;
      }
      setState(() {
        _syncing = false;
        _lastSyncAt = DateTime.now();
        _lastApplied = result.applied;
      });
      await _loadPeers();
    } on Object {
      // 对端离线 / 传输失败：只标失败，页面结构不变（F8）。
      if (!mounted) {
        return;
      }
      setState(() {
        _syncing = false;
        _syncFailed = true;
      });
    }
  }

  // --- WebDAV 通道（B81-W7）--------------------------------------------------

  /// 走一次 `pairOverWebDav`：真握手，两端互读 `keyCheck`，一致才落 `secretHash`。
  ///
  /// 与局域网配对（[_pair]）的区别只有传输层：手机在**外面**（不同网络）时
  /// UDP 扫不到电脑，只能靠一台共享 WebDAV 服务器传手。因此这里不做局域网
  /// 发现，直接按「对端机器码」配对。
  Future<void> _pairWebDav() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final Uri? rootUri = parseWebDavRoot(_webDavEndpoint.text);
    if (rootUri == null) {
      setState(() => _webDavNotice = t.mobileSyncWebDavBadEndpoint);
      return;
    }
    final String peerCode = _machineCode.text.trim();
    final bool codeOk = kMachineCodePattern.hasMatch(peerCode) ||
        normalizeMachineCode(peerCode).length == 16;
    if (!codeOk) {
      setState(() => _webDavNotice = t.mobileSyncBadMachineCode);
      return;
    }
    final String pairPassword = _webDavPairPassword.text;
    if (pairPassword.isEmpty) {
      setState(() => _webDavNotice = t.mobileSyncWebDavPairPasswordMissing);
      return;
    }
    // 账号名 / 账号口令在配对**之前**取出来：配对成功后两个口令框立刻清空，
    // 而口令必须还能交给内存会话（引擎问凭据的时刻就在这之后）。
    final String remoteUser = _webDavUser.text.trim();
    final String accountPassword = _webDavRemotePassword.text;
    setState(() {
      _webDavPairing = true;
      _webDavNotice = null;
    });
    try {
      final String deviceId = await _readLocalDeviceId();
      final String localMachineCode =
          generateMachineCode(deviceId, utf8.encode(deviceId));
      final MobileWebDavPairer pairer =
          widget.webDavPair ?? _defaultWebDavPair;
      await pairer(
        rootUri: rootUri,
        localMachineCode: localMachineCode,
        peerMachineCode: peerCode,
        pairingPassword: pairPassword,
        remoteUser: remoteUser,
        remotePassword: accountPassword,
      );
      if (!mounted) {
        return;
      }
      // 凭据进内存会话（`webDavSessionProvider` 单例）：引擎的
      // `webDavCredentials` 回调问的就是它。没有这一步，手机端点「立即同步」
      // 只会发出匿名请求 ⇒ 服务器回 401（真机 B83 第十棒坐实）。
      // 口令**只**进内存：一个字节都不落库、不进日志、不进异常消息。
      // 口令为空 ⇒ 显式清空 ⇒ `credentials` 仍是 null ⇒ 引擎明确失败，
      // 不会拿空口令发请求，也不会拿旧口令配新地址。
      ref.read(webDavSessionProvider).configure(
            endpoint: rootUri.toString(),
            remoteUser: remoteUser,
            password: accountPassword,
            localMachineCode: localMachineCode,
          );
      _webDavPairPassword.clear();
      _webDavRemotePassword.clear();
      setState(() {
        _webDavPairing = false;
        _webDavNotice = t.mobileSyncWebDavPaired;
      });
      await _loadPeers();
    } on PairingException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavPairing = false;
        _webDavNotice = _webDavFailureText(t, error);
      });
    } on Object {
      // 对端离线 / 服务器不可达：只落一句提示，页面结构不变。
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavPairing = false;
        _webDavNotice = t.mobileSyncPairOffline;
      });
    }
  }

  /// 生产实现的 WebDAV 配对：委托给 `PairingService.pairOverWebDav`。
  Future<void> _defaultWebDavPair({
    required Uri rootUri,
    required String localMachineCode,
    required String peerMachineCode,
    required String pairingPassword,
    required String remoteUser,
    required String remotePassword,
  }) async {
    await ref.read(pairingServiceProvider).pairOverWebDav(
          rootUri: rootUri,
          localMachineCode: localMachineCode,
          peerMachineCode: peerMachineCode,
          password: pairingPassword,
          remoteUser: remoteUser,
          remotePassword: remotePassword.isEmpty ? null : remotePassword,
        );
  }

  /// 配对异常 ⇒ 手机端文案。口令 / 机器码各有专属句，其余回落到一条。
  String _webDavFailureText(AppLocalizations t, PairingException error) {
    return switch (error.code) {
      SyncErrorCodes.badPassword => t.mobileSyncPairBadPassword,
      SyncErrorCodes.badMachineCode => t.mobileSyncPairBadMachineCode,
      SyncErrorCodes.badVersion => t.mobileSyncPairBadVersion,
      _ => t.mobileSyncWebDavPairFailed,
    };
  }

  // --- 渲染 -----------------------------------------------------------------

  String _pairFailureText(AppLocalizations t, _PairFailure failure) {
    return switch (failure) {
      _PairFailure.noDevice => t.mobileSyncPickDevice,
      _PairFailure.discoveryOnly => t.mobileSyncDiscoveryOnly,
      _PairFailure.format => t.mobileSyncBadMachineCode,
      _PairFailure.machineCode => t.mobileSyncPairBadMachineCode,
      _PairFailure.password => t.mobileSyncPairBadPassword,
      _PairFailure.version => t.mobileSyncPairBadVersion,
      _PairFailure.offline => t.mobileSyncPairOffline,
      _PairFailure.other => t.mobileSyncPairFailed,
    };
  }

  String _lastSyncText(AppLocalizations t, SyncPeerRow peer) {
    final DateTime? local = _lastSyncAt;
    if (local != null) {
      return t.mobileSyncLastSync(mobileSyncClock(local));
    }
    if (peer.lastSyncAt > 0) {
      return t.mobileSyncLastSync(
        mobileSyncClock(DateTime.fromMillisecondsSinceEpoch(peer.lastSyncAt)),
      );
    }
    return t.mobileSyncNeverSynced;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final SyncPeerRow? peer = _selectedPeer;
    final _PairFailure? pairFailure = _pairFailure;

    return ListView(
      key: const ValueKey<String>('mobile-sync-page'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, SpacingTokens.xl),
      children: <Widget>[
        Text(t.mobileSyncTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: SpacingTokens.xs),
        Text(t.mobileSyncSubtitle, style: theme.textTheme.bodyMedium),
        if (_discoveryFailed) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            t.mobileSyncDiscoveryUnavailable,
            key: const ValueKey<String>('mobile-sync-discovery-error'),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: SpacingTokens.md),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const ValueKey<String>('mobile-sync-scan'),
            onPressed: _scanning ? null : _scanLan,
            icon: const Icon(Icons.wifi_find),
            label: Text(_scanning ? t.mobileSyncScanning : t.mobileSyncScan),
          ),
        ),
        if (_scanning) ...<Widget>[
          const SizedBox(height: SpacingTokens.md),
          const LinearProgressIndicator(
            key: ValueKey<String>('mobile-sync-scan-progress'),
          ),
        ],
        if (_scanFailed) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _scanFailureText(t),
            key: const ValueKey<String>('mobile-sync-scan-error'),
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        if (_scanDone && !_scanFailed && _devices.isEmpty) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            t.mobileSyncScanEmpty,
            key: const ValueKey<String>('mobile-sync-empty'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        for (final DiscoveredDevice device in _devices)
          Card(
            key: ValueKey<String>('mobile-sync-device-${device.deviceId}'),
            margin: const EdgeInsets.only(top: SpacingTokens.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ListTile(
                  onTap: () => setState(() {
                    _selectedDevice = device;
                    _machineCode.text = device.machineCode;
                  }),
                  title: Text(
                    device.displayName.isEmpty
                        ? device.machineCode
                        : device.displayName,
                  ),
                  subtitle: Text(
                    t.mobileSyncDeviceLine(
                      device.machineCode,
                      // `httpPort == 0` 时地址后面挂个 `:0` 只会让人以为
                      // 「端口是 0，试着连一下」，不如只给地址。
                      device.httpPort > 0
                          ? '${device.address}:${device.httpPort}'
                          : device.address,
                    ),
                  ),
                  trailing: Icon(
                    _selectedDevice?.deviceId == device.deviceId
                        ? Icons.check_circle
                        : Icons.chevron_right,
                  ),
                ),
                // 只可被发现的设备：标注出来，配对由 `_pair` 明确拒绝。
                if (device.httpPort <= 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, 0, SpacingTokens.lg, SpacingTokens.md),
                    child: Text(
                      t.mobileSyncDiscoveryOnly,
                      key: ValueKey<String>(
                        'mobile-sync-discovery-only-${device.deviceId}',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        const Divider(height: 28),
        Text(t.mobileSyncPairTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        Text(
          t.mobileSyncQrScanHint,
          key: const ValueKey<String>('mobile-sync-qr-hint'),
          style: theme.textTheme.bodySmall,
        ),
        if (_qrNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.xs),
          Text(
            _qrNotice!,
            key: const ValueKey<String>('mobile-sync-qr-notice'),
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-machine-code'),
          controller: _machineCode,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: t.mobileSyncMachineCodeLabel,
            hintText: 'ABCD-EFGH-IJKL-MNOP',
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-password'),
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(
            labelText: t.mobileSyncPasswordLabel,
          ),
        ),
        const SizedBox(height: SpacingTokens.md),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            key: const ValueKey<String>('mobile-sync-pair'),
            onPressed: _pairing ? null : _pair,
            child: Text(_pairing ? t.mobileSyncPairing : t.mobileSyncPair),
          ),
        ),
        if (pairFailure != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _pairFailureText(t, pairFailure),
            key: const ValueKey<String>('mobile-sync-pair-error'),
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        const Divider(height: 28),
        Text(t.mobileSyncPeersTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        if (_peers.isEmpty)
          Text(
            t.mobileSyncPeersEmpty,
            key: const ValueKey<String>('mobile-sync-peers-empty'),
            style: theme.textTheme.bodyMedium,
          )
        else
          for (final SyncPeerRow row in _peers)
            Card(
              key: ValueKey<String>('mobile-sync-peer-${row.id}'),
              margin: const EdgeInsets.only(top: SpacingTokens.sm),
              child: ListTile(
                onTap: () => setState(() => _selectedPeerId = row.id),
                leading: Icon(
                  row.id == peer?.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(
                  row.displayName.isEmpty
                      ? t.mobileSyncUnnamedPeer
                      : row.displayName,
                ),
                subtitle: Text(
                  t.mobileSyncPeerLine(
                    row.machineCode,
                    _lastSyncText(t, row),
                  ),
                ),
              ),
            ),
        const SizedBox(height: SpacingTokens.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const ValueKey<String>('mobile-sync-now'),
            onPressed: (_syncing || peer == null) ? null : _syncNow,
            icon: const Icon(Icons.sync),
            label: Text(_syncing ? t.mobileSyncSyncing : t.mobileSyncSyncNow),
          ),
        ),
        if (peer != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.md),
          Card(
            key: const ValueKey<String>('mobile-sync-status'),
            child: Padding(
              padding: const EdgeInsets.all(SpacingTokens.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    t.mobileSyncPeerLine(
                      peer.displayName.isEmpty
                          ? t.mobileSyncUnnamedPeer
                          : peer.displayName,
                      peer.machineCode,
                    ),
                    key: const ValueKey<String>('mobile-sync-status-peer'),
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: SpacingTokens.xs),
                  Text(
                    _lastSyncText(t, peer),
                    key: const ValueKey<String>('mobile-sync-status-last'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: SpacingTokens.xs),
                  Text(
                    t.mobileSyncApplied(_lastApplied),
                    key: const ValueKey<String>('mobile-sync-status-applied'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_syncFailed) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            t.mobileSyncSyncFailed,
            key: const ValueKey<String>('mobile-sync-error'),
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        const Divider(height: 28),
        Text(t.mobileSyncWebDavTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: SpacingTokens.xs),
        Text(
          t.mobileSyncWebDavHint,
          key: const ValueKey<String>('mobile-sync-webdav-hint'),
          style: theme.textTheme.bodySmall,
        ),
        // B76：帮助入口。与桌面设置页同名 key —— 两端弹的是同一个 widget。
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey<String>('sync-webdav-help'),
            onPressed: () => showSyncWebDavHelpDialog(context),
            child: Text(t.syncWebDavHelp),
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-webdav-endpoint'),
          controller: _webDavEndpoint,
          decoration: InputDecoration(
            labelText: t.mobileSyncWebDavEndpointLabel,
            hintText:
                'https://cloud.example.com/remote.php/dav/files/me/FluxLog/',
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-webdav-user'),
          controller: _webDavUser,
          decoration: InputDecoration(labelText: t.mobileSyncWebDavUserLabel),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-webdav-password'),
          controller: _webDavRemotePassword,
          obscureText: true,
          decoration: InputDecoration(
            labelText: t.mobileSyncWebDavPasswordLabel,
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('mobile-sync-webdav-pair-password'),
          controller: _webDavPairPassword,
          obscureText: true,
          decoration: InputDecoration(
            labelText: t.mobileSyncWebDavPairPasswordLabel,
          ),
        ),
        const SizedBox(height: SpacingTokens.md),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            key: const ValueKey<String>('mobile-sync-webdav-pair'),
            onPressed: _webDavPairing ? null : _pairWebDav,
            child: Text(
              _webDavPairing
                  ? t.mobileSyncWebDavPairing
                  : t.mobileSyncWebDavPair,
            ),
          ),
        ),
        if (_webDavNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _webDavNotice!,
            key: const ValueKey<String>('mobile-sync-webdav-notice'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}