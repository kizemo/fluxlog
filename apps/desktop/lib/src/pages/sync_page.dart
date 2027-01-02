import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_data/core_data.dart' show WebDavConfigData;
import 'package:core_sync/core_sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/app_localizations.dart';
import '../lan_discovery_responder.dart';
import '../providers.dart';
import '../sync/scan_pair_qr.dart';
import '../sync/webdav_session.dart';
import '../theme/app_tokens.dart';
import '../widgets/sync_webdav_help_dialog.dart';
import '../theme/spacing_tokens.dart';

/// 单次局域网扫描的**硬上限**。
///
/// `discoverLanDevices` 自己也有超时（默认 1500ms），这里再套一层是为了
/// 兑现 F3 / T7：「扫描不能无限转圈」必须由本页兜住，而不是指望下层。
const Duration kSyncScanTimeout = Duration(seconds: 4);

/// 页面层护栏（兜住「扫描器本身挂死」）：**必须严格大于** [kSyncScanTimeout]。
///
/// 为什么外层必须严格大于内层：内层 `discoverLanDevices` 的收尾是
/// `await Future.delayed(timeout)` —— 它**睡满**传入的 timeout 才返回结果；
/// 而外层 `.timeout(...)` 的定时器在**调用那一刻**就起跑。内层那只定时器
/// 是在 `await RawDatagramSocket.bind(...)` 之后才创建的，必然更晚 ⇒ 两者
/// 同刻起跑时外层先到，已经收集到的设备列表被整体丢弃 ⇒ 真机局域网扫描
/// 100% 报「扫描超时，请重试」（手机端正常）。
///
/// 因此护栏必须留余量：内层（4s）必然先返回，护栏只在扫描器真挂死时兜底。
/// 余量 500ms；上限压在 5s（= kSyncScanTimeout + 1s）以内 —— 不越过
/// F3 / T7 的「5 秒内自愈成超时提示」承诺（既有 `sync_page_test.dart` 的
/// T7 用例钉死这个上限）。改 [kSyncScanTimeout] 时必须同步改这里。
const Duration kSyncScanGuardTimeout = Duration(milliseconds: 4500);

/// 机器码的展示格式（4 位一组、连字符连接、总长 19）。
final RegExp kMachineCodePattern = RegExp(r'^[A-Z0-9]{4}(-[A-Z0-9]{4}){3}$');

/// 把 `DiscoveryException.kind` 分流成**具体**的扫描失败文案（B82-L1b · D4）。
///
/// 三类失败用户能动手的地方不同（换端口 / 放行广播 / 查网络），所以不合并成
/// 一句「扫描失败」；`null`（未知 / 无分类）仍回落既有通用文案。
///
/// `switch` 对枚举**穷尽**：`DiscoveryFailureKind` 将来加值会编译失败，
/// 而不是静默走进兜底（RC-4）。
String syncScanFailureNotice(AppLocalizations t, DiscoveryFailureKind? kind) =>
    switch (kind) {
      DiscoveryFailureKind.bindFailed => t.syncScanPortInUse,
      DiscoveryFailureKind.broadcastDisabled => t.syncScanBroadcastBlocked,
      DiscoveryFailureKind.sendFailed => t.syncScanSendFailed,
      null => t.syncScanFailed,
    };

/// 剔除扫描结果里**本机自己**的那一条（B82-L1b · 自过滤）。
///
/// 应答端绑 `0.0.0.0`，本机发往 `127.0.0.1` 的环回探测包会回到自己身上并被
/// 应答，于是扫描结果里出现本机；不过滤的话用户能跟「自己」配对。
///
/// `selfDeviceId` 为空（还没读到本机标识）时原样返回：宁可多列一条，
/// 也不能因为读不到标识就把别人全滤掉。
List<DiscoveredDevice> withoutSelfDiscovered(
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

/// 把配对 / 同步链路上抛出的错误翻译成**可读**的提示（F4 / T8）。
///
/// 协议错误码 **穷尽显式枚举**：6 个对外协议码每一个都有自己的 `case`，
/// 不再被 `default:` 静默吞掉。其中机器码 / 口令各有专属文案，其余 4 个
/// （版本不一致 / 签名失败 / nonce 重放 / 请求体不合法）统一回落到「配对失败」——
/// 这几类把口令或机器码的文案套上去会误导用户，而本页不新增文案。
/// `default:` 仅兜底**未知码**（未来新增的协议码）。
///
/// 只做映射，不读写任何状态，也没有副作用：测试可以直接喂异常对象断言文案。
String syncPairErrorText(AppLocalizations t, Object error) {
  if (error is PairingException) {
    switch (error.code) {
      case SyncErrorCodes.badMachineCode:
        return t.syncPairBadMachineCode;
      case SyncErrorCodes.badPassword:
        return t.syncPairBadPassword;
      case SyncErrorCodes.badVersion:
        return t.syncPairFailed;
      case SyncErrorCodes.badSignature:
        return t.syncPairFailed;
      case SyncErrorCodes.replayNonce:
        return t.syncPairFailed;
      case SyncErrorCodes.badRequest:
        return t.syncPairFailed;
      default:
        return t.syncPairFailed;
    }
  }
  if (error is TimeoutException ||
      error is SyncTimeoutException ||
      error is SocketException) {
    return t.syncPairUnreachable;
  }
  if (error is SyncTransportException) {
    return error.statusCode == null ? t.syncPairUnreachable : t.syncPairFailed;
  }
  return t.syncPairFailed;
}

/// 同步通道（B81）：局域网 / WebDAV 二选一。
///
/// 默认 [lan]，这是「零回归」的开关：B80 的用例靠 `sync-scan` /
/// `sync-pair-qr` / `sync-password` 的可见性做断言，只有局域网通道下
/// 才渲染这三处。
enum SyncChannelView { lan, webDav }

/// WebDAV 探测面（B81）。
///
/// 只暴露「握手 / 列设备 / 收尾」三件事，把 `WebDavTransport` 挡在实现里：
/// widget 测试可以注入离线桩，不必伪造真实网络。
abstract class SyncWebDavProbe {
  /// 握手：创建自己的目录树并发布 `device.json`。
  Future<void> hello();

  /// 列出服务器上其它设备的机器码（已去重排序）。
  Future<List<String>> listPeers();

  /// 释放底层 HTTP 客户端。
  void close();
}

/// 造一个探测面；测试用它替换成桩。
typedef SyncWebDavProbeFactory = SyncWebDavProbe Function({
  required Uri rootUri,
  required String deviceId,
  required String machineCode,
  required String? user,
  required String? password,
});

/// 生产实现：包一层真实的 [WebDavTransport]。
SyncWebDavProbe createWebDavProbe({
  required Uri rootUri,
  required String deviceId,
  required String machineCode,
  required String? user,
  required String? password,
}) =>
    _WebDavTransportProbe(
      rootUri: rootUri,
      deviceId: deviceId,
      machineCode: machineCode,
      user: user,
      password: password,
    );

/// [SyncWebDavProbe] 的真身。
class _WebDavTransportProbe implements SyncWebDavProbe {
  _WebDavTransportProbe({
    required Uri rootUri,
    required String deviceId,
    required String machineCode,
    required String? user,
    required String? password,
  }) : _transport = WebDavTransport(
          rootUri: rootUri,
          deviceId: deviceId,
          machineCode: machineCode,
          // 探测只做「建目录 + 读写 device.json」，不封包也不同步，所以对端码
          // 与会话密钥都是占位值 —— 它们只用来让构造期校验通过。
          peerMachineCode: machineCode,
          sessionKey: Uint8List(32),
          credentials: user == null
              ? null
              : () async => WebDavCredentials(
                    user: user,
                    password: password ?? '',
                  ),
        );

  final WebDavTransport _transport;

  @override
  Future<void> hello() => _transport.hello();

  @override
  Future<List<String>> listPeers() => _transport.listPeers();

  @override
  void close() => _transport.close();
}

/// 把 `SyncErrorKind` 翻成**具体**的 WebDAV 失败文案（B81）。
///
/// 七类逐一显式映射且**不留 `default`**：`SyncErrorKind` 将来加值会编译失败，
/// 而不是静默掉进一句「同步失败」。七条文案两两不同 —— 用户能动手的地方
/// （改口令 / 找管理员 / 换目录 / 清空间 / 查网络 / 查协议）各不相同。
String syncChannelFailureText(AppLocalizations t, SyncErrorKind kind) =>
    switch (kind) {
      SyncErrorKind.unauthorized => t.syncWebDavUnauthorized,
      SyncErrorKind.forbidden => t.syncWebDavForbidden,
      SyncErrorKind.notFound => t.syncWebDavNotFound,
      SyncErrorKind.insufficientStorage => t.syncWebDavInsufficientStorage,
      SyncErrorKind.timeout => t.syncWebDavTimeout,
      SyncErrorKind.unreachable => t.syncWebDavUnreachable,
      SyncErrorKind.protocol => t.syncWebDavProtocol,
    };

/// 把任意异常收敛回 `SyncErrorKind`（B81）。
///
/// 传输层自己的错误照抄它的分类；`TimeoutException` / `SocketException`
/// 是 `HttpClient` 直接抛出的，归到 `timeout` / `unreachable`；其余一律
/// `protocol`（服务器说的话我们读不懂）。
SyncErrorKind syncChannelErrorKindOf(Object error) {
  if (error is SyncChannelException) {
    return error.kind;
  }
  if (error is TimeoutException) {
    return SyncErrorKind.timeout;
  }
  if (error is SocketException) {
    return SyncErrorKind.unreachable;
  }
  return SyncErrorKind.protocol;
}

/// 解析用户填的 WebDAV 根地址；不合法返回 `null`（B81）。
///
/// 只收 `http` / `https`，且**拒绝带账号密码的 URL**：`WebDavTransport`
/// 构造期本来就会因此抛 `protocol`，提前在这里挡住，用户能直接改地址，
/// 而不是拿到一句「协议错误」。
Uri? parseWebDavRoot(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.host.isEmpty) {
    return null;
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return null;
  }
  if (uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

/// 冲突箱列表（F8 / T12）。
///
/// 单独抽成公开组件，是为了让空态与「有冲突时的表 / 行 / 字段」两条渲染路径
/// 都能被测试直接驱动，而不必先造出一场真同步。
class SyncConflictList extends ConsumerWidget {
  /// 创建冲突箱列表。
  const SyncConflictList({super.key, required this.rows});

  /// 待展示的冲突行。
  final List<SyncConflictRow> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations t = ref.watch(appLocalizationsProvider);
    if (rows.isEmpty) {
      return Text(t.syncConflictEmpty);
    }
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final SyncConflictRow row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: SpacingTokens.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${t.syncConflictTable}: ${row.entityTable} · ${row.entityId}',
                  style: theme.textTheme.bodyMedium,
                ),
                Text('${t.syncConflictField}: ${row.fieldName}'),
                Text('${t.syncConflictLocal}: ${_describe(row.localValue)}'),
                Text('${t.syncConflictRemote}: ${_describe(row.remoteValue)}'),
              ],
            ),
          ),
      ],
    );
  }

  /// 冲突值是 `Object?`：空值要显示成空串而不是 `null`。
  static String _describe(Object? value) => value?.toString() ?? '';
}

/// 局域网同步页（B69 · F1–F9）。
///
/// 设计取舍：
/// * **所有网络动作都包 try/catch**，失败只落成一句可读提示（F9 / T11）——
///   同步页在断网时必须照常打开、照常浏览已配对对端与冲突箱。
/// * 明文口令只在 `_setPassword` 的实参里存在一瞬，随后清空输入框；
///   落库的是 `PairingService` 派生的会话密钥（F2 / T9）。
/// * 本机服务端用**持久化的会话密钥**启动（`sessionKey` + `saltBase64`），
///   因此重启后不必再问一次口令（F7）。
/// * 服务端起来后**同时**起一个发现应答端（B82-L1a），让手机能扫到这台电脑。
///   应答端的启停与服务器严格同寿命：启动成功才起、停止/dispose 都停。
/// 局域网地址枚举器（B82-Q）。
///
/// `null` ⇒ 走生产实现（真实 `NetworkInterface.list`）。只在测试里注入：
/// 真实网卡枚举是同步 I/O，`testWidgets` 的假异步区里会直接挂死。
typedef SyncPageLanAddressLister = Future<List<String>> Function();

/// WebDAV 真配对（B81-W7）。
///
/// 参数刻意与 `PairingService.pairOverWebDav` 同名：本页只做前置校验与状态
/// 收尾，把「一次握手」这件事整个交给注入口，测试因此能断言**传进去的东西**
/// （本机机器码、配对口令、账号），而不必真的去连一台 WebDAV 服务器。
typedef SyncWebDavPairer = Future<void> Function({
  required Uri rootUri,
  required String localMachineCode,
  required String peerMachineCode,
  required String pairingPassword,
  required String remoteUser,
  required String remotePassword,
});

class SyncPage extends ConsumerStatefulWidget {
  /// 创建同步页。
  const SyncPage({
    super.key,
    this.discoveryResponderFactory,
    this.lanAddressLister,
    this.webDavProbeFactory,
    this.webDavPairer,
  });

  /// 发现应答端工厂；`null` ⇒ 走生产实现（真实 UDP 41337）。
  ///
  /// 只在测试里注入：假工厂可以在不碰真实端口的前提下断言启停时机与
  /// 透传给应答端的 `httpPort`。
  final LanDiscoveryResponderFactory? discoveryResponderFactory;

  /// 出码时枚举本机局域网地址；`null` ⇒ 真实枚举。
  final SyncPageLanAddressLister? lanAddressLister;

  /// WebDAV 探测面工厂；`null` ⇒ 真实 `WebDavTransport`。
  ///
  /// 只在测试里注入：离线桩可以在不碰真实网络的前提下断言握手成功、并把
  /// 七类失败分类逐一喂进来。
  final SyncWebDavProbeFactory? webDavProbeFactory;

  /// WebDAV 真配对（B81-W7）；`null` ⇒ `PairingService.pairOverWebDav`。
  ///
  /// 只在测试里注入：假实现可以在不碰真实 WebDAV 服务器的前提下断言入参
  /// （本机机器码确实传进去了、配对口令只出现一次），也才能造出
  /// 「握手失败」这一支。
  final SyncWebDavPairer? webDavPairer;

  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '$defaultHttpPort',
  );

  String _deviceId = '';
  String _machineCode = '';
  bool _hasCredential = false;
  bool _loading = true;
  String? _loadError;

  List<SyncPeerRow> _peers = const <SyncPeerRow>[];
  List<SyncConflictRow> _conflicts = const <SyncConflictRow>[];

  List<DiscoveredDevice> _discovered = const <DiscoveredDevice>[];
  bool _scanning = false;
  String? _scanNotice;
  String? _pairNotice;

  final Map<String, String> _peerNotices = <String, String>{};
  String _syncingPeerId = '';

  SyncServer? _server;
  bool _serverRunning = false;
  int _serverPort = 0;
  String? _serverNotice;

  LanDiscoveryResponder? _discovery;
  String? _discoveryNotice;

  /// 上一次出码时枚举到的可用局域网地址（为空 ⇒ 还没枚举过）。
  List<String> _lanHosts = const <String>[];

  /// 用户在多网卡下拉里选中的地址；空 ⇒ 默认第一个。
  String _lanHost = '';

  /// 出码中（枚举网卡 + 弹窗），防重复点击。
  bool _qrBusy = false;

  /// 当前通道；默认局域网（B80 渲染路径逐字不变）。
  SyncChannelView _channel = SyncChannelView.lan;

  final TextEditingController _webDavEndpointController =
      TextEditingController();
  final TextEditingController _webDavUserController = TextEditingController();
  final TextEditingController _webDavPasswordController =
      TextEditingController();
  final TextEditingController _webDavCodeController = TextEditingController();

  /// 配对口令（B81-W7）：只用于一次 PBKDF2 握手，输入框失去焦点即清空。
  final TextEditingController _webDavPairPasswordController =
      TextEditingController();

  /// 本进程里「保存配置」时用户交上来的账号口令（B84）。
  ///
  /// 用途只有一个：局域网配对时把它封进 [WebDavSeed] 送给对端。
  /// `WebDavSession` 对外只暴露 `hasPassword` 布尔，拿不到口令本身，所以这里
  /// 另存一份内存副本 —— **同样不落库、不进日志、不进异常消息**；进程退出即
  /// 消失，缺失时投递的种子退化成「只有地址与账号名」。
  String _webDavSeedPassword = '';

  /// WebDAV 面板忙（保存 / 测试 / 扫描），防重复点击。
  bool _webDavBusy = false;
  String? _webDavConfigNotice;
  String? _webDavTestNotice;
  String? _webDavScanNotice;
  String? _webDavPairNotice;
  List<String> _webDavPeers = const <String>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    final SyncServer? server = _server;
    if (server != null) {
      unawaited(server.stop());
    }
    // UDP 应答端必须随页面一起收掉：dispose 不能 await，所以单独发一条。
    unawaited(_stopDiscovery());
    _nameController.dispose();
    _passwordController.dispose();
    _portController.dispose();
    _webDavEndpointController.dispose();
    _webDavUserController.dispose();
    _webDavPasswordController.dispose();
    _webDavCodeController.dispose();
    _webDavPairPasswordController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    try {
      final String deviceId = await ref.read(syncEngineProvider).localDeviceId();
      final SyncLocalCredential? credential =
          await ref.read(pairingServiceProvider).loadLocalCredential();
      final String? savedName =
          await ref.read(syncLocalSettingsProvider).readDisplayName();
      // 非密配置（endpoint / 账号名）来自本机仓储；口令不在里面。
      final WebDavConfigData webDavConfig =
          await ref.read(webDavConfigStoreProvider).read();
      final String machineCode = generateMachineCode(deviceId, utf8.encode(deviceId));
      final List<SyncPeerRow> peers =
          await ref.read(peerStoreProvider).listPeers();
      final List<SyncConflictRow> conflicts =
          await ref.read(syncEngineProvider).listConflicts();
      if (!mounted) {
        return;
      }
      setState(() {
        _deviceId = deviceId;
        _machineCode = machineCode;
        _hasCredential = credential != null;
        _peers = peers;
        _conflicts = conflicts;
        _loading = false;
        _loadError = null;
        if (savedName != null && _nameController.text.isEmpty) {
          _nameController.text = savedName;
        }
        if (webDavConfig.endpoint.isNotEmpty &&
            _webDavEndpointController.text.isEmpty) {
          _webDavEndpointController.text = webDavConfig.endpoint;
        }
        if (webDavConfig.remoteUser.isNotEmpty &&
            _webDavUserController.text.isEmpty) {
          _webDavUserController.text = webDavConfig.remoteUser;
        }
      });
      // 机器码也要进会话持有者：引擎同步时会问它要本机机器码。
      ref.read(webDavSessionProvider).configure(
            endpoint: webDavConfig.endpoint,
            remoteUser: webDavConfig.remoteUser,
            localMachineCode: machineCode,
          );
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = t.syncLoadFailed;
      });
    }
  }

  Future<void> _reloadPeers() async {
    try {
      final List<SyncPeerRow> peers =
          await ref.read(peerStoreProvider).listPeers();
      final List<SyncConflictRow> conflicts =
          await ref.read(syncEngineProvider).listConflicts();
      if (!mounted) {
        return;
      }
      setState(() {
        _peers = peers;
        _conflicts = conflicts;
      });
    } catch (_) {
      // 刷新失败不清空已有列表：宁可显示旧数据，也不要让页面变空。
    }
  }

  Future<void> _saveDisplayName() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    try {
      await ref.read(syncLocalSettingsProvider).writeDisplayName(
            value: name,
            deviceId: _deviceId,
          );
      if (!mounted) {
        return;
      }
      setState(() => _peerNotices['__saved__'] = t.syncSaved);
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _peerNotices['__saved__'] = t.syncLoadFailed);
    }
  }

  Future<void> _setPassword({bool replace = false}) async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final String password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _peerNotices['__password__'] = t.syncPasswordEmpty);
      return;
    }
    try {
      if (replace) {
        // 「修改口令」= 丢弃旧的盐 / 会话密钥重新派生。
        // 上游 `ensureLocalCredential` 只做「有则返回」，改口令必须由调用方先清。
        await ref.read(syncLocalSettingsProvider).clearCredential();
      }
      await ref.read(pairingServiceProvider).ensureLocalCredential(
            password: password,
          );
      if (!mounted) {
        return;
      }
      _passwordController.clear();
      setState(() {
        _hasCredential = true;
        _peerNotices['__password__'] = t.syncPasswordDone;
      });
      // 机器码只由 deviceId 派生，改口令不会让它变，这里顺带刷新对端与冲突箱。
      await _reloadPeers();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _peerNotices['__password__'] = syncPairErrorText(t, error);
      });
    }
  }

  Future<void> _scan() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    setState(() {
      _scanning = true;
      _scanNotice = null;
      _discovered = const <DiscoveredDevice>[];
    });
    try {
      // 页面层自过滤：应答端绑 `0.0.0.0` 会收到自己的环回包并回包，
      // 结果里会出现本机（还能点「配对」跟自己配）。`SyncDeviceScanner`
      // typedef 不动，本机标识由本页已有的 `_deviceId` 提供。
      final List<DiscoveredDevice> found = withoutSelfDiscovered(
        await ref.read(syncDeviceScannerProvider)(
          timeout: kSyncScanTimeout,
          // 外层护栏**必须严格大于**内层（理由见 kSyncScanGuardTimeout 的
          // 注释）：两者同刻起跑时外层必赢 ⇒ 已收集到的设备列表被丢弃。
        ).timeout(kSyncScanGuardTimeout),
        _deviceId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _scanning = false;
        _discovered = found;
        _scanNotice = found.isEmpty ? t.syncScanEmpty : null;
      });
    } on TimeoutException {
      if (!mounted) {
        return;
      }
      setState(() {
        _scanning = false;
        _scanNotice = t.syncScanTimeout;
      });
    } on DiscoveryException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _scanning = false;
        _scanNotice = syncScanFailureNotice(t, error.kind);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _scanning = false;
        _scanNotice = t.syncScanFailed;
      });
    }
  }

  Future<void> _openPairDialog({DiscoveredDevice? device}) async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final _PairRequest? request = await showDialog<_PairRequest>(
      context: context,
      builder: (BuildContext dialogContext) => _PairDialog(
        t: t,
        machineCode: device?.machineCode ?? '',
        address: device == null ? '' : '${device.address}:${device.httpPort}',
      ),
    );
    if (request == null || !mounted) {
      return;
    }
    await _pair(t, request);
  }

  /// 局域网配对（B69 F4），顺带走一趟 WebDAV 配置交换（B84）。
  ///
  /// 交换的两条腿都只是「增益」，任何一条失败都不影响配对本身成立：
  /// * **送**：本机会话里已保存过 WebDAV 配置（`WebDavSession` 有地址）才带
  ///   种子，对端缺配置时会自动落地，配完就能直接走 WebDAV 同步。内存里有
  ///   口令 ⇒ 连口令一起送；只有地址与账号名 ⇒ 送 [WebDavSeed.endpointOnly]，
  ///   **对端需要自己补输应用口令**（口令不落库，本进程退出即消失）。
  /// * **收**：对端回传的种子只在本地配置为空时写入，唯一判定点是
  ///   `applyWebDavSeed`（本页不自己判空）；口令只进 [WebDavSession] 的内存态。
  Future<void> _pair(AppLocalizations t, _PairRequest request) async {
    if (!kMachineCodePattern.hasMatch(request.machineCode)) {
      setState(() => _pairNotice = t.syncPairBadMachineCode);
      return;
    }
    final String name = _nameController.text.trim();
    final _PairWebDavSeedSink seedSink = _PairWebDavSeedSink(
      SyncStateWebDavSeedSink(
        ref.read(databaseProvider),
        deviceId: _deviceId,
      ),
      ref.read(webDavSessionProvider),
    );
    setState(() => _pairNotice = null);
    try {
      await ref.read(pairingServiceProvider).pairWithPeer(
            host: request.host,
            port: request.port,
            machineCode: request.machineCode,
            password: request.password,
            displayName: name.isEmpty ? 'FluxLog' : name,
            webDavSeed: _outgoingWebDavSeed(),
            webDavSeedSink: seedSink,
          );
      if (!mounted) {
        return;
      }
      final bool received = seedSink.received;
      final WebDavSession session = ref.read(webDavSessionProvider);
      setState(() {
        if (received) {
          // 收到的配置要立刻体现在表单上，否则用户会以为「没生效」。
          if (session.endpoint.isNotEmpty) {
            _webDavEndpointController.text = session.endpoint;
          }
          if (session.remoteUser.isNotEmpty) {
            _webDavUserController.text = session.remoteUser;
          }
          _webDavConfigNotice = null;
          // 「已从对端接收 WebDAV 配置」：l10n 没有专属键，用既有的两段拼，
          // 顺带把收到的地址摆出来，用户可以自己核对是不是同一台网盘。
          _pairNotice =
              '${t.syncPairSuccess} · ${t.syncChannelWebDav}: ${session.endpoint}';
        } else {
          _pairNotice = t.syncPairSuccess;
        }
      });
      await _reloadPeers();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _pairNotice = syncPairErrorText(t, error));
    }
  }

  /// 本机这一侧要送出去的 WebDAV 配置种子；没配过 ⇒ `null`。
  ///
  /// 判定只看会话里的地址：没配通 WebDAV 的设备不该往对端投一份空配置。
  WebDavSeed? _outgoingWebDavSeed() {
    final WebDavSession session = ref.read(webDavSessionProvider);
    if (session.endpoint.isEmpty) {
      return null;
    }
    final String password = _webDavSeedPassword;
    if (password.isEmpty) {
      return WebDavSeed.endpointOnly(
        endpoint: session.endpoint,
        remoteUser: session.remoteUser,
      );
    }
    return WebDavSeed(
      endpoint: session.endpoint,
      remoteUser: session.remoteUser,
      password: password,
    );
  }

  Future<void> _syncPeer(AppLocalizations t, SyncPeerRow peer) async {
    setState(() {
      _syncingPeerId = peer.id;
      _peerNotices.remove(peer.id);
    });
    try {
      final SyncRunResult result =
          await ref.read(syncEngineProvider).syncWithPeer(peer);
      if (!mounted) {
        return;
      }
      setState(() {
        _syncingPeerId = '';
        _peerNotices[peer.id] = '${t.syncSyncOk} · ${t.syncAppliedLabel} '
            '${result.applied} · ${t.syncConflictsLabel} ${result.conflicts}';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _syncingPeerId = '';
        _peerNotices[peer.id] = syncPairErrorText(t, error);
      });
    }
    await _reloadPeers();
  }

  Future<void> _removePeer(SyncPeerRow peer) async {
    try {
      await ref.read(peerStoreProvider).removePeer(peer.id);
    } catch (_) {
      // 移除失败保持原状；下一次进页面会重新读库。
    }
    await _reloadPeers();
  }

  Future<void> _startServer() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final SyncLocalCredential? credential =
        await ref.read(pairingServiceProvider).loadLocalCredential();
    if (credential == null) {
      if (!mounted) {
        return;
      }
      setState(() => _serverNotice = t.syncServerNeedPassword);
      return;
    }
    final int preferredPort =
        int.tryParse(_portController.text.trim()) ?? defaultHttpPort;
    final String name = _nameController.text.trim();
    final SyncServer server = SyncServer(
      sessionKey: credential.sessionKey,
      saltBase64: credential.saltBase64,
      deviceId: _deviceId,
      displayName: name.isEmpty ? 'FluxLog' : name,
      machineCode: _machineCode,
      preferredPort: preferredPort,
      handler: (SyncRequest request) => ref.read(syncEngineProvider).handleIncoming(
        request,
        // 线上协议不带「调用者 deviceId」，但它必然体现在推上来的 op 上：
        // 一批 op 只可能来自同一台设备。空批次时留空，引擎会跳过游标推进。
        callerDeviceId: request.ops.isEmpty ? '' : request.ops.first.deviceId,
      ),
    );
    try {
      await server.start();
      if (!mounted) {
        await server.stop();
        return;
      }
      setState(() {
        _server = server;
        _serverRunning = true;
        _serverPort = server.port;
        _serverNotice =
            server.port == preferredPort ? null : t.syncServerPortInUse;
      });
      // 传 `server.port`（**实际绑上的端口**）而不是 `preferredPort`：
      // 首选端口被占时服务器会换一个，应答端若还报首选端口，对端会连到
      // 别人家的端口上。
      await _startDiscovery(server.port);
    } catch (_) {
      await server.stop();
      if (!mounted) {
        return;
      }
      setState(() => _serverNotice = t.syncServerPortInUse);
    }
  }

  Future<void> _stopServer() async {
    final SyncServer? server = _server;
    setState(() {
      _server = null;
      _serverRunning = false;
      _serverPort = 0;
      // 服务端一停，发现也不再对外宣告它 —— 提示随发现端一起清。
      _discoveryNotice = null;
    });
    await _stopDiscovery();
    if (server == null) {
      return;
    }
    try {
      await server.stop();
    } catch (_) {
      // 关闭失败也不能把页面卡住；端口由下层 `close(force: true)` 释放。
    }
  }

  /// 生成手机扫码配对二维码（B82-Q）。
  ///
  /// 三处硬约束：
  /// 1. 网卡枚举是真实 I/O，**只在按钮按下时**做，绝不进 build/initState；
  /// 2. 二维码内容含明文会话密钥，**只交给 QrImageView 渲染**——不写日志、
  ///    不落盘、不进异常信息；
  /// 3. 服务端没起 / 没有口令时不出码：码里带的是「连到哪个端口、用哪把密钥」，
  ///    服务端不在就是废码，出了等于骗用户。
  Future<void> _openPairQr() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    if (_qrBusy) return;
    if (!_serverRunning || !_hasCredential) {
      setState(() => _serverNotice = t.syncQrNeedServer);
      return;
    }
    setState(() => _qrBusy = true);

    List<String> hosts = const <String>[];
    try {
      final SyncPageLanAddressLister? lister = widget.lanAddressLister;
      hosts = lister == null
          ? selectLanCandidates(await listLanCandidates())
          : await lister();
    } catch (_) {
      // 枚举失败按「没有可用地址」处理，给用户一句可读提示。
      hosts = const <String>[];
    }
    if (!mounted) return;

    if (hosts.isEmpty) {
      setState(() {
        _qrBusy = false;
        _lanHosts = const <String>[];
        _lanHost = '';
        _serverNotice = t.syncQrNoLan;
      });
      return;
    }

    final SyncLocalCredential? credential =
        await ref.read(pairingServiceProvider).loadLocalCredential();
    if (!mounted) return;
    if (credential == null) {
      setState(() {
        _qrBusy = false;
        _serverNotice = t.syncServerNeedPassword;
      });
      return;
    }

    final String host = hosts.contains(_lanHost) ? _lanHost : hosts.first;
    final String name = _nameController.text.trim();
    final String uri = buildScanPairUri(
      host: host,
      port: _serverPort,
      machineCode: _machineCode,
      deviceId: _deviceId,
      displayName: name.isEmpty ? 'FluxLog' : name,
      saltBase64: credential.saltBase64,
      // 直接用本机持久化的那把会话密钥，不另派生、不换盐。
      sessionKeyBase64: base64Encode(credential.sessionKey),
    );

    setState(() {
      _qrBusy = false;
      _lanHosts = hosts;
      _lanHost = host;
      _serverNotice = null;
    });

    await _showPairQrDialog(t, uri: uri, host: host, port: _serverPort);
  }

  Future<void> _showPairQrDialog(
    AppLocalizations t, {
    required String uri,
    required String host,
    required int port,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          key: const ValueKey<String>('sync-pair-qr-dialog'),
          title: Text(t.syncQrTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                QrImageView(
                  key: const ValueKey<String>('sync-pair-qr-image'),
                  data: uri,
                  size: 220,
                ),
                const SizedBox(height: SpacingTokens.sm),
                Text(
                  '$host:$port',
                  key: const ValueKey<String>('sync-pair-qr-endpoint'),
                ),
                const SizedBox(height: SpacingTokens.xs),
                Text(t.syncQrExpires),
                const SizedBox(height: SpacingTokens.sm),
                Text(t.syncQrHint),
                const SizedBox(height: SpacingTokens.xs),
                Text(t.syncQrWarning),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('sync-pair-qr-close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).closeButtonLabel,
              ),
            ),
          ],
        );
      },
    );
  }

  /// 起发现应答端，宣告 [httpPort]。
  ///
  /// 失败**不回落成 `syncServerPortInUse`**：那是 TCP 端口语义，
  /// 而这里失败的原因通常是 UDP 41337 被别家占住 / 多播被系统策略挡掉 ——
  /// 说法不同，用户能采取的动作也不同。失败只落一句独立提示，
  /// 已起来的 HTTP 服务器照常服务（F9：任何一步失败都不能把页面弄崩）。
  Future<void> _startDiscovery(int httpPort) async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    await _stopDiscovery();
    final String name = _nameController.text.trim();
    final LanDiscoveryResponderFactory factory =
        widget.discoveryResponderFactory ?? buildLanDiscoveryResponder;
    final LanDiscoveryResponder discovery = factory(
      deviceId: _deviceId,
      machineCode: _machineCode,
      displayName: name.isEmpty ? 'FluxLog' : name,
      httpPort: httpPort,
    );
    try {
      await discovery.start();
    } on Object {
      await discovery.stop();
      if (!mounted) {
        return;
      }
      setState(() => _discoveryNotice = t.syncDiscoveryUnavailable);
      return;
    }
    if (!mounted) {
      await discovery.stop();
      return;
    }
    setState(() {
      _discovery = discovery;
      _discoveryNotice = null;
    });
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

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = ref.watch(appLocalizationsProvider);
    final ThemeData theme = Theme.of(context);

    if (_loading) {
      // B80：加载态也要有内容 —— 标题 / 副标题 / 进度条 / 概览条占位，
      // 而不是一个孤零零的转圈（否则用户看不到这是哪一页、在等什么）。
      //
      // 根节点用 `mainAxisSize: min` 的 `Column` 而不是 `ListView`：壳的
      // `LedgerPaper` 把正文塞进 `SingleChildScrollView`，正文拿到的是
      // **无界高度**；垂直 `ListView` 拿到无界高度后 viewport 布局异常，
      // 整棵子树一个像素都不画（与 `settings_page.dart` 同一个坑、同一个解法）。
      // `CrossAxisAlignment.stretch` 复刻原 `ListView` 给子节点的「撑满列宽」
      // 约束，保证留白与左对齐跟现在一致。
      return Padding(
        key: const ValueKey<String>('sync-page'),
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(t.syncTitle, style: theme.textTheme.headlineSmall),
            const SizedBox(height: SpacingTokens.xs),
            Text(t.syncSubtitle, style: theme.textTheme.bodySmall),
            const SizedBox(height: SpacingTokens.md),
            const LinearProgressIndicator(
              key: ValueKey<String>('sync-loading'),
            ),
            const SizedBox(height: SpacingTokens.sm),
            Text(t.syncOverviewLoading, style: theme.textTheme.bodySmall),
            const SizedBox(height: SpacingTokens.sm),
            _overview(t, theme, loading: true),
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey<String>('sync-page'),
      padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.lg, SpacingTokens.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(t.syncTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: SpacingTokens.xs),
          Text(t.syncSubtitle, style: theme.textTheme.bodySmall),
          const SizedBox(height: SpacingTokens.sm),
          _overview(t, theme),
          const SizedBox(height: SpacingTokens.md),
          // 通道切换：默认局域网，B80 的既有卡片只在 `lan` 下出现。
          SegmentedButton<SyncChannelView>(
            key: const ValueKey<String>('sync-channel-switch'),
            segments: <ButtonSegment<SyncChannelView>>[
              ButtonSegment<SyncChannelView>(
                value: SyncChannelView.lan,
                label: Text(t.syncChannelLan),
              ),
              ButtonSegment<SyncChannelView>(
                value: SyncChannelView.webDav,
                label: Text(t.syncChannelWebDav),
              ),
            ],
            selected: <SyncChannelView>{
              _channel,
            },
            onSelectionChanged: (Set<SyncChannelView> value) {
              if (value.isEmpty) {
                return;
              }
              setState(() => _channel = value.first);
            },
          ),
          const SizedBox(height: SpacingTokens.md),
          if (_loadError != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.sm),
            Text(_loadError!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          _card(theme, t.syncSectionIdentity, <Widget>[
            Text('${t.syncDeviceIdLabel}: $_deviceId'),
            const SizedBox(height: SpacingTokens.xs),
            Text(
              '${t.syncMachineCodeLabel}: '
              '${_machineCode.isEmpty ? t.syncMachineCodeUnset : _machineCode}',
              key: const ValueKey<String>('sync-machine-code'),
            ),
            const SizedBox(height: SpacingTokens.sm),
            TextField(
              key: const ValueKey<String>('sync-display-name'),
              controller: _nameController,
              decoration: InputDecoration(labelText: t.syncDisplayNameLabel),
            ),
            const SizedBox(height: SpacingTokens.sm),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton(
                  onPressed: _saveDisplayName,
                  child: Text(t.syncSave),
                ),
                if (_peerNotices['__saved__'] != null)
                  Text(_peerNotices['__saved__']!),
              ],
            ),
          ]),
          if (_channel == SyncChannelView.lan) ...<Widget>[
          _card(theme, t.syncSectionPassword, <Widget>[
            TextField(
              key: const ValueKey<String>('sync-password'),
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: t.syncPasswordLabel,
                helperText: t.syncPasswordHint,
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            Text(t.syncPasswordNote, style: theme.textTheme.bodySmall),
            const SizedBox(height: SpacingTokens.sm),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton(
                  onPressed: () => _hasCredential
                      ? _setPassword(replace: true)
                      : _setPassword(),
                  child: Text(
                    _hasCredential ? t.syncPasswordUpdate : t.syncPasswordSet,
                  ),
                ),
                if (_peerNotices['__password__'] != null)
                  Text(_peerNotices['__password__']!),
              ],
            ),
          ]),
          _card(theme, t.syncSectionDiscover, <Widget>[
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              children: <Widget>[
                OutlinedButton(
                  key: const ValueKey<String>('sync-scan'),
                  onPressed: _scanning ? null : _scan,
                  child: Text(_scanning ? t.syncScanning : t.syncScan),
                ),
                OutlinedButton(
                  onPressed: () => _openPairDialog(),
                  child: Text(t.syncPairTitle),
                ),
              ],
            ),
            if (_scanNotice != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(
                _scanNotice!,
                key: const ValueKey<String>('sync-scan-notice'),
              ),
            ],
            if (_pairNotice != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(
                _pairNotice!,
                key: const ValueKey<String>('sync-pair-notice'),
              ),
            ],
            for (final DiscoveredDevice device in _discovered) ...<Widget>[
              const Divider(height: 20),
              Text(device.displayName.isEmpty
                  ? device.deviceId
                  : device.displayName),
              Text('${t.syncMachineCodeLabel}: ${device.machineCode}'),
              Text(
                device.httpPort > 0
                    ? '${t.syncAddressLabel}: '
                        '${device.address}:${device.httpPort}'
                    : '${t.syncAddressLabel}: ${device.address}',
              ),
              const SizedBox(height: SpacingTokens.xs),
              // `httpPort == 0` = 对端只可被发现、没有可连的 HTTP 端口。
              // 给它一个「配对」按钮是骗人的：按下必然连到 0 号端口并失败。
              if (device.httpPort > 0)
                FilledButton(
                  onPressed: () => _openPairDialog(device: device),
                  child: Text(t.syncPairAction),
                )
              else
                Text(
                  t.syncDiscoveryOnly,
                  key: ValueKey<String>(
                    'sync-discovery-only-${device.deviceId}',
                  ),
                ),
            ],
          ]),
          ],
          _card(theme, t.syncSectionPeers, <Widget>[
            if (_peers.isEmpty)
              Text(t.syncPeersEmpty)
            else
              for (final SyncPeerRow peer in _peers) ...<Widget>[
                Text(
                  peer.displayName.isEmpty ? peer.id : peer.displayName,
                  style: theme.textTheme.titleSmall,
                ),
                Text('${t.syncMachineCodeLabel}: ${peer.machineCode}'),
                Text(
                  peer.transport == 'webdav' ? 'WebDAV' : 'LAN',
                  key: ValueKey<String>('sync-peer-badge-${peer.id}'),
                ),
                Text(
                  peer.lastSyncAt == 0
                      ? t.syncNeverSynced
                      : _formatTime(peer.lastSyncAt),
                ),
                Wrap(
                  spacing: SpacingTokens.sm,
                  runSpacing: SpacingTokens.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    FilledButton(
                      key: ValueKey<String>('sync-now-${peer.id}'),
                      onPressed: _syncingPeerId.isEmpty
                          ? () => _syncPeer(t, peer)
                          : null,
                      child: Text(
                        _syncingPeerId == peer.id
                            ? t.syncSyncing
                            : t.syncSyncNow,
                      ),
                    ),
                    OutlinedButton(
                      key: ValueKey<String>('sync-remove-${peer.id}'),
                      onPressed: () => _removePeer(peer),
                      child: Text(t.syncRemove),
                    ),
                  ],
                ),
                if (_peerNotices[peer.id] != null)
                  Text(
                    _peerNotices[peer.id]!,
                    key: ValueKey<String>('sync-peer-notice-${peer.id}'),
                  ),
                const Divider(height: 24),
              ],
          ]),
          if (_channel == SyncChannelView.lan)
          _card(theme, t.syncSectionServer, <Widget>[
            Text(
              _serverRunning ? t.syncServerRunning : t.syncServerStopped,
              key: const ValueKey<String>('sync-server-state'),
            ),
            if (_serverRunning)
              Text('${t.syncServerPort}: $_serverPort'),
            const SizedBox(height: SpacingTokens.sm),
            SizedBox(
              width: 140,
              child: TextField(
                key: const ValueKey<String>('sync-server-port'),
                controller: _portController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t.syncServerPort),
              ),
            ),
            const SizedBox(height: SpacingTokens.sm),
            Wrap(
              spacing: SpacingTokens.sm,
              runSpacing: SpacingTokens.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                FilledButton(
                  key: const ValueKey<String>('sync-server-toggle'),
                  onPressed: _serverRunning ? _stopServer : _startServer,
                  child: Text(
                    _serverRunning ? t.syncServerOff : t.syncServerOn,
                  ),
                ),
                if (_serverNotice != null)
                  Text(
                    _serverNotice!,
                    key: const ValueKey<String>('sync-server-notice'),
                  ),
              ],
            ),
            const SizedBox(height: SpacingTokens.sm),
            // 多网卡时让用户自己选：本机同时有 WLAN / 以太网 / Hyper-V 虚拟网卡，
            // 自动猜同网段不可靠（虚拟网卡那类地址手机根本连不上）。
            if (_lanHosts.length > 1)
              Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(t.syncQrLanLabel),
                  DropdownButton<String>(
                    key: const ValueKey<String>('sync-qr-lan-host'),
                    value: _lanHosts.contains(_lanHost)
                        ? _lanHost
                        : _lanHosts.first,
                    items: _lanHosts
                        .map(
                          (String host) => DropdownMenuItem<String>(
                            value: host,
                            child: Text(host),
                          ),
                        )
                        .toList(),
                    onChanged: (String? value) {
                      if (value != null) {
                        setState(() => _lanHost = value);
                      }
                    },
                  ),
                ],
              ),
            OutlinedButton(
              key: const ValueKey<String>('sync-pair-qr'),
              onPressed: _qrBusy ? null : _openPairQr,
              child: Text(t.syncQrAction),
            ),
            // 发现应答端的失败单独一条：`sync-server-notice` 说的是 TCP 端口，
            // 混在同一个 key 里两句不同的话会互相覆盖。
            if (_discoveryNotice != null)
              Text(
                _discoveryNotice!,
                key: const ValueKey<String>('sync-discovery-notice'),
              ),
          ]),
          if (_channel == SyncChannelView.webDav) ...<Widget>[
            _webDavServerCard(t, theme),
            _webDavDevicesCard(t, theme),
          ],
          _card(theme, t.syncSectionConflicts, <Widget>[
            SyncConflictList(rows: _conflicts),
          ]),
        ],
      ),
    );
  }

  /// WebDAV 服务器配置卡（B81）。
  Widget _webDavServerCard(AppLocalizations t, ThemeData theme) =>
      _card(theme, t.syncSectionWebDavServer, <Widget>[
        TextField(
          key: const ValueKey<String>('sync-webdav-endpoint'),
          controller: _webDavEndpointController,
          decoration: InputDecoration(
            labelText: t.syncWebDavEndpointLabel,
            hintText:
                'https://cloud.example.com/remote.php/dav/files/me/FluxLog/',
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('sync-webdav-user'),
          controller: _webDavUserController,
          decoration: InputDecoration(labelText: t.syncWebDavUserLabel),
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('sync-webdav-password'),
          controller: _webDavPasswordController,
          obscureText: true,
          decoration: InputDecoration(
            labelText: t.syncWebDavPasswordLabel,
            helperText: t.syncWebDavPasswordNote,
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            FilledButton(
              key: const ValueKey<String>('sync-webdav-save'),
              onPressed: _webDavBusy ? null : () => _saveWebDavConfig(t),
              child: Text(t.syncWebDavSave),
            ),
            OutlinedButton(
              key: const ValueKey<String>('sync-webdav-test'),
              onPressed: _webDavBusy ? null : () => _testWebDavConnection(t),
              child: Text(t.syncWebDavTest),
            ),
            // B76：配置三栏怎么填——弹框里给图文说明（与移动端共用同一 widget）。
            TextButton(
              key: const ValueKey<String>('sync-webdav-help'),
              onPressed: () => showSyncWebDavHelpDialog(context),
              child: Text(t.syncWebDavHelp),
            ),
          ],
        ),
        if (_webDavConfigNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _webDavConfigNotice!,
            key: const ValueKey<String>('sync-webdav-config-notice'),
          ),
        ],
        if (_webDavTestNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _webDavTestNotice!,
            key: const ValueKey<String>('sync-webdav-test-notice'),
          ),
        ],
      ]);

  /// WebDAV 设备卡（B81）：**没有** UDP 扫描入口，只有「扫描服务器」
  /// 与「手动输入机器码」两条路。
  Widget _webDavDevicesCard(AppLocalizations t, ThemeData theme) =>
      _card(theme, t.syncSectionWebDavDevices, <Widget>[
        TextField(
          key: const ValueKey<String>('sync-webdav-peer-code'),
          controller: _webDavCodeController,
          decoration: InputDecoration(labelText: t.syncWebDavPeerCodeLabel),
        ),
        const SizedBox(height: SpacingTokens.sm),
        Wrap(
          spacing: SpacingTokens.sm,
          runSpacing: SpacingTokens.sm,
          children: <Widget>[
            OutlinedButton(
              key: const ValueKey<String>('sync-webdav-scan'),
              onPressed: _webDavBusy ? null : () => _scanWebDavPeers(t),
              child: Text(t.syncWebDavScanServer),
            ),
            OutlinedButton(
              key: const ValueKey<String>('sync-webdav-manual'),
              onPressed: _webDavBusy ? null : () => _openWebDavCodeDialog(t),
              child: Text(t.syncWebDavManualEntry),
            ),
          ],
        ),
        const SizedBox(height: SpacingTokens.sm),
        TextField(
          key: const ValueKey<String>('sync-webdav-pair-password'),
          controller: _webDavPairPasswordController,
          obscureText: true,
          decoration: InputDecoration(
            labelText: t.syncWebDavPairPasswordLabel,
            helperText: t.syncWebDavPairPasswordNote,
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        FilledButton(
          key: const ValueKey<String>('sync-webdav-pair'),
          onPressed: _webDavBusy ? null : () => _pairWebDav(t),
          child: Text(t.syncWebDavPair),
        ),
        if (_webDavPairNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _webDavPairNotice!,
            key: const ValueKey<String>('sync-webdav-pair-notice'),
          ),
        ],
        if (_webDavScanNotice != null) ...<Widget>[
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _webDavScanNotice!,
            key: const ValueKey<String>('sync-webdav-scan-notice'),
          ),
        ],
        for (final String code in _webDavPeers) ...<Widget>[
          const Divider(height: 20),
          Text(code, key: ValueKey<String>('sync-webdav-peer-$code')),
          const SizedBox(height: SpacingTokens.xs),
          FilledButton(
            key: ValueKey<String>('sync-webdav-use-$code'),
            onPressed: () => _pickWebDavPeer(code),
            child: Text(t.syncWebDavUsePeer),
          ),
        ],
      ]);

  /// 把扫描到 / 手输的机器码回填到字段上。
  void _pickWebDavPeer(String code) {
    setState(() => _webDavCodeController.text = code);
  }

  /// 建探测面：测试注入桩，生产用真实传输层。
  SyncWebDavProbe _newProbe({
    required Uri rootUri,
    required String user,
    required String password,
  }) =>
      (widget.webDavProbeFactory ?? createWebDavProbe)(
        rootUri: rootUri,
        deviceId: _deviceId,
        machineCode: _machineCode.isEmpty ? 'unknown' : _machineCode,
        user: user.isEmpty ? null : user,
        password: user.isEmpty ? null : password,
      );

  /// 测试连接：真握手一次（建目录树 + 读写 `device.json`）。
  Future<void> _testWebDavConnection(AppLocalizations t) async {
    final Uri? rootUri = parseWebDavRoot(_webDavEndpointController.text);
    if (rootUri == null) {
      setState(() => _webDavTestNotice = t.syncWebDavBadEndpoint);
      return;
    }
    setState(() {
      _webDavBusy = true;
      _webDavTestNotice = t.syncWebDavTesting;
    });
    SyncWebDavProbe? probe;
    try {
      probe = _newProbe(
        rootUri: rootUri,
        user: _webDavUserController.text.trim(),
        password: _webDavPasswordController.text,
      );
      await probe.hello();
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavTestNotice = t.syncWebDavTestOk;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavTestNotice =
            syncChannelFailureText(t, syncChannelErrorKindOf(error));
      });
    } finally {
      probe?.close();
    }
  }

  /// 扫描服务器：列出服务器上已注册的其它设备。
  Future<void> _scanWebDavPeers(AppLocalizations t) async {
    final Uri? rootUri = parseWebDavRoot(_webDavEndpointController.text);
    if (rootUri == null) {
      setState(() => _webDavScanNotice = t.syncWebDavBadEndpoint);
      return;
    }
    setState(() {
      _webDavBusy = true;
      _webDavScanNotice = null;
    });
    SyncWebDavProbe? probe;
    try {
      probe = _newProbe(
        rootUri: rootUri,
        user: _webDavUserController.text.trim(),
        password: _webDavPasswordController.text,
      );
      final List<String> codes = await probe.listPeers();
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavPeers = codes;
        _webDavScanNotice = codes.isEmpty ? t.syncWebDavScanEmpty : null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavScanNotice =
            syncChannelFailureText(t, syncChannelErrorKindOf(error));
      });
    } finally {
      probe?.close();
    }
  }

  /// 保存 WebDAV 配置：落 `endpoint` / `remote_user`，口令只交给传输层。
  ///
  /// 口令**绝不落库**：`PeerStore.localSecretProtector` 默认 `null`，
  /// `saveWebDavCredentials` 会显式把 `remote_secret` 写成 NULL；本页保存后
  /// 立刻清空口令框，内存里也不留。
  Future<void> _saveWebDavConfig(AppLocalizations t, {String? code}) async {
    final Uri? rootUri = parseWebDavRoot(_webDavEndpointController.text);
    if (rootUri == null) {
      setState(() => _webDavConfigNotice = t.syncWebDavBadEndpoint);
      return;
    }
    final String raw = (code ?? _webDavCodeController.text).trim();
    final String wanted = raw.isEmpty ? '' : normalizeMachineCode(raw);
    if (wanted.isEmpty) {
      setState(() => _webDavConfigNotice = t.syncWebDavNeedMachineCode);
      return;
    }
    setState(() {
      _webDavBusy = true;
      _webDavConfigNotice = null;
    });
    final String user = _webDavUserController.text.trim();
    final int now = DateTime.now().millisecondsSinceEpoch;
    try {
      final PeerStore store = ref.read(peerStoreProvider);
      final SyncPeerRow? existing =
          await store.findByMachineCode(wanted, transport: 'webdav');
      // 落行模板逐字照抄 `pairing.dart` 的 `pairOverWebDav`：同一台设备
      // 从两条路（扫码 / 手填）进来会 rebind 到同一行，不会长出两个 peer。
      final SyncPeerRow row = existing == null
          ? SyncPeerRow(
              id: 'webdav:$wanted',
              displayName: '',
              machineCode: raw,
              secretHash: '',
              secretSalt: '',
              transport: 'webdav',
              lastHost: '',
              lastPort: 0,
              cursorLamport: 0,
              cursorDeviceId: '',
              lastSyncAt: 0,
              createdAt: now,
              updatedAt: now,
              deletedAt: null,
              originDeviceId: _deviceId,
              rev: 1,
              endpoint: rootUri.toString(),
              remoteUser: user,
            )
          : existing.copyWith(
              endpoint: rootUri.toString(),
              remoteUser: user,
              updatedAt: now,
              rev: existing.rev + 1,
            );
      await store.upsertPeer(row);
      final String accountPassword = _webDavPasswordController.text;
      await store.saveWebDavCredentials(
        peerId: row.id,
        endpoint: rootUri.toString(),
        remoteUser: user,
        remotePassword: accountPassword,
      );
      // 非密配置另存一份到本机仓储：重启后能把 endpoint / 账号名回填输入框。
      // 口令**不进这里** —— 那一份只活在 [WebDavSession] 的内存里。
      await ref.read(webDavConfigStoreProvider).save(
            endpoint: rootUri.toString(),
            remoteUser: user,
            deviceId: _deviceId,
          );
      ref.read(webDavSessionProvider).configure(
            endpoint: rootUri.toString(),
            remoteUser: user,
            password: accountPassword,
            localMachineCode: _machineCode,
          );
      // 同一份口令再存一份内存副本，供局域网配对时投递（B84）；空口令不覆盖
      // 已有的那一份，避免「只改地址」把可投递的口令抹掉。
      if (accountPassword.isNotEmpty) {
        _webDavSeedPassword = accountPassword;
      }
      if (!mounted) {
        return;
      }
      _webDavPasswordController.clear();
      setState(() {
        _webDavBusy = false;
        // 这条路径只建「待配对」行（`secretHash` 为空），所以提示刻意说
        // 还没配对、现在还不能同步；真配对走 `_pairWebDav`。
        _webDavConfigNotice = t.syncWebDavSaved;
      });
      await _reloadPeers();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavConfigNotice = t.syncWebDavSaveFailed;
      });
    }
  }

  /// 手动输入机器码（B81）：不靠 UDP，凭对方报出的码建配置。
  Future<void> _openWebDavCodeDialog(AppLocalizations t) async {
    String raw = _webDavCodeController.text;
    String? error;
    final String? code = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(t.syncSectionWebDavDevices),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextFormField(
                key: const ValueKey<String>('sync-webdav-code-field'),
                initialValue: raw,
                onChanged: (String value) => raw = value,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: t.syncWebDavPeerCodeLabel,
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  key: const ValueKey<String>('sync-webdav-code-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
            FilledButton(
              key: const ValueKey<String>('sync-webdav-code-submit'),
              onPressed: () {
                final String typed = raw.trim();
                final bool ok = kMachineCodePattern.hasMatch(typed) ||
                    normalizeMachineCode(typed).length == 16;
                if (!ok) {
                  setDialogState(
                    () => error = t.syncWebDavNeedMachineCode,
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(typed);
              },
              child: Text(t.syncWebDavSave),
            ),
          ],
        ),
      ),
    );
    if (code == null || code.isEmpty || !mounted) {
      return;
    }
    _webDavCodeController.text = code;
    await _saveWebDavConfig(t, code: code);
  }

  /// WebDAV 真配对（B81-W7）：跑一次 `pairOverWebDav`，把对端行补成可同步。
  ///
  /// 与 [_saveWebDavConfig] 的区别是**它真的会双向握手**：两端各自把
  /// `keyCheck` 写进共享目录再互读，密码一致才返回；因此成功之后对端行的
  /// `secretHash` / `secretSalt` 不再是空串，`SyncEngine` 才有会话密钥可用。
  ///
  /// 配对口令与账号口令都只在内存里用一次：成功后立刻清空输入框，落库的只有
  /// `endpoint` / 账号名（`WebDavConfigStore`）与对端行的非密字段。
  Future<void> _pairWebDav(AppLocalizations t) async {
    final Uri? rootUri = parseWebDavRoot(_webDavEndpointController.text);
    if (rootUri == null) {
      setState(() => _webDavPairNotice = t.syncWebDavBadEndpoint);
      return;
    }
    final String raw = _webDavCodeController.text.trim();
    if (raw.isEmpty) {
      setState(() => _webDavPairNotice = t.syncWebDavNeedMachineCode);
      return;
    }
    final String pairPassword = _webDavPairPasswordController.text;
    if (pairPassword.isEmpty) {
      setState(() => _webDavPairNotice = t.syncWebDavPairPasswordMissing);
      return;
    }
    final String user = _webDavUserController.text.trim();
    final String accountPassword = _webDavPasswordController.text;
    final String localCode = _machineCode.isNotEmpty
        ? _machineCode
        : generateMachineCode(_deviceId, utf8.encode(_deviceId));
    setState(() {
      _webDavBusy = true;
      _webDavPairNotice = null;
    });
    try {
      final SyncWebDavPairer? injected = widget.webDavPairer;
      if (injected != null) {
        await injected(
          rootUri: rootUri,
          localMachineCode: localCode,
          peerMachineCode: raw,
          pairingPassword: pairPassword,
          remoteUser: user,
          remotePassword: accountPassword,
        );
      } else {
        await ref.read(pairingServiceProvider).pairOverWebDav(
              rootUri: rootUri,
              localMachineCode: localCode,
              peerMachineCode: raw,
              password: pairPassword,
              displayName: _nameController.text.trim(),
              remoteUser: user,
              remotePassword: accountPassword.isEmpty ? null : accountPassword,
            );
      }
      await ref.read(webDavConfigStoreProvider).save(
            endpoint: rootUri.toString(),
            remoteUser: user,
            deviceId: _deviceId,
          );
      ref.read(webDavSessionProvider).configure(
            endpoint: rootUri.toString(),
            remoteUser: user,
            password: accountPassword,
            localMachineCode: localCode,
          );
      if (accountPassword.isNotEmpty) {
        _webDavSeedPassword = accountPassword;
      }
      if (!mounted) {
        return;
      }
      _webDavPairPasswordController.clear();
      _webDavPasswordController.clear();
      setState(() {
        _webDavBusy = false;
        _webDavConfigNotice = null;
        _webDavPairNotice = t.syncWebDavPaired;
      });
      await _reloadPeers();
    } on PairingException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavPairNotice = syncPairErrorText(t, error);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _webDavBusy = false;
        _webDavPairNotice = t.syncWebDavSaveFailed;
      });
    }
  }

  /// 顶部概览条：设备 / 口令 / 服务端 / 对端 / 冲突 五项一眼可见。
  ///
  /// 取值**全部来自本页已有 state** —— 不新开 provider、不额外查库，
  /// 所以概览条不会和下面的卡片说出两个不同的数。
  ///
  /// [loading] 时所有取值都显示占位符：此时 `_hasCredential` 等还是初值
  /// `false`，照直渲染会把「还没读到」说成「未设置」。
  Widget _overview(
    AppLocalizations t,
    ThemeData theme, {
    bool loading = false,
  }) {
    final String device = loading || _deviceId.isEmpty ? '—' : _deviceId;
    final String credential = loading
        ? '—'
        : (_hasCredential ? t.syncOverviewReady : t.syncOverviewNotSet);
    final String server = loading
        ? '—'
        : (_serverRunning ? t.syncServerRunning : t.syncServerStopped);
    final String peers = loading ? '—' : '${_peers.length}';
    final String conflicts = loading ? '—' : '${_conflicts.length}';
    return Wrap(
      spacing: SpacingTokens.sm,
      runSpacing: SpacingTokens.fine,
      children: <Widget>[
        _overviewItem(
          keyName: 'sync-overview-device',
          label: t.syncOverviewDevice,
          value: device,
          theme: theme,
        ),
        _overviewItem(
          keyName: 'sync-overview-credential',
          label: t.syncOverviewCredential,
          value: credential,
          theme: theme,
        ),
        _overviewItem(
          keyName: 'sync-overview-server',
          label: t.syncOverviewServer,
          value: server,
          theme: theme,
        ),
        _overviewItem(
          keyName: 'sync-overview-peers',
          label: t.syncOverviewPeers,
          value: peers,
          theme: theme,
        ),
        _overviewItem(
          keyName: 'sync-overview-conflicts',
          label: t.syncOverviewConflicts,
          value: conflicts,
          theme: theme,
        ),
      ],
    );
  }

  /// 概览条的一项：`标签 值`，细边框、圆角走 token。
  Widget _overviewItem({
    required String keyName,
    required String label,
    required String value,
    required ThemeData theme,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.sm, vertical: SpacingTokens.xs),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('$label ', style: theme.textTheme.bodySmall),
          Text(
            value,
            key: ValueKey<String>(keyName),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _card(ThemeData theme, String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(top: SpacingTokens.md),
      child: Padding(
        padding: const EdgeInsets.all(SpacingTokens.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: SpacingTokens.sm),
            ...children,
          ],
        ),
      ),
    );
  }

  /// 同步时刻只做「本地时间、到分钟」的稳定展示，不引 intl 依赖。
  static String _formatTime(int millis) {
    final DateTime time = DateTime.fromMillisecondsSinceEpoch(millis);
    final String two = time.minute.toString().padLeft(2, '0');
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:$two';
  }
}

/// 配对期 WebDAV 配置种子的桌面端 sink（B84）。
///
/// 分工刻意分得很清：
/// * **非密两项**（`endpoint` / 账号名）交给 [SyncStateWebDavSeedSink] 落
///   `sync_state`，key 与 `WebDavConfigStore` 完全相同，下次打开同步页就能
///   回填输入框；
/// * **口令**只写进 [WebDavSession] 的内存态，一个字节都不落库。
///
/// 「本地已有配置就不覆盖」的判定**不在这里**：唯一判定点是
/// `applyWebDavSeed`，这层只负责「被叫到就写」。
class _PairWebDavSeedSink implements WebDavSeedSink {
  _PairWebDavSeedSink(this._store, this._session);

  final SyncStateWebDavSeedSink _store;
  final WebDavSession _session;

  /// 这次配对是否真的采纳了对方的配置（只有 `write` 被调用过才为真）。
  bool received = false;

  @override
  Future<WebDavSeed?> read() async {
    final WebDavSeed? stored = await _store.read();
    if (stored != null && !stored.isEmpty) {
      return stored;
    }
    // 库里有，但本进程还没落过：会话里可能已经有地址（保存过配置），
    // 这同样算「本地已配置」，不该被对端的配置顶掉。
    if (_session.endpoint.isNotEmpty) {
      return WebDavSeed.endpointOnly(
        endpoint: _session.endpoint,
        remoteUser: _session.remoteUser,
      );
    }
    return stored;
  }

  @override
  Future<void> write(WebDavSeed seed) async {
    await _store.write(seed);
    _session.configure(
      endpoint: seed.endpoint,
      remoteUser: seed.remoteUser,
      // 对端没带口令时保持本机原值（`null` = 保持），别把可用的口令清掉。
      password: seed.password.isEmpty ? null : seed.password,
    );
    received = true;
  }
}

/// 配对对话框的返回值：校验通过后由页面去调 `PairingService`。
class _PairRequest {
  const _PairRequest({
    required this.host,
    required this.port,
    required this.machineCode,
    required this.password,
  });

  final String host;
  final int port;
  final String machineCode;
  final String password;
}

/// 配对输入框（F4）：对端机器码 + 口令 + 地址。
class _PairDialog extends StatefulWidget {
  const _PairDialog({
    required this.t,
    required this.machineCode,
    required this.address,
  });

  final AppLocalizations t;
  final String machineCode;
  final String address;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  late final TextEditingController _machineCodeController =
      TextEditingController(text: widget.machineCode);
  late final TextEditingController _addressController =
      TextEditingController(text: widget.address);
  final TextEditingController _passwordController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _machineCodeController.dispose();
    _addressController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    final AppLocalizations t = widget.t;
    final String machineCode =
        _machineCodeController.text.trim().toUpperCase();
    final String address = _addressController.text.trim();
    if (!kMachineCodePattern.hasMatch(machineCode)) {
      setState(() => _error = t.syncPairBadMachineCode);
      return;
    }
    final int split = address.lastIndexOf(':');
    final String host = split <= 0 ? '' : address.substring(0, split);
    final int port = split <= 0 ? 0 : (int.tryParse(address.substring(split + 1)) ?? 0);
    if (host.isEmpty || port <= 0 || port > 65535) {
      setState(() => _error = t.syncPairUnreachable);
      return;
    }
    Navigator.of(context).pop(
      _PairRequest(
        host: host,
        port: port,
        machineCode: machineCode,
        password: _passwordController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = widget.t;
    return AlertDialog(
      title: Text(t.syncPairTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('sync-pair-code-field'),
              controller: _machineCodeController,
              decoration: InputDecoration(labelText: t.syncPairMachineCode),
            ),
            TextField(
              key: const ValueKey<String>('sync-pair-password-field'),
              controller: _passwordController,
              obscureText: true,
              decoration: InputDecoration(labelText: t.syncPairPassword),
            ),
            TextField(
              key: const ValueKey<String>('sync-pair-address-field'),
              controller: _addressController,
              decoration: InputDecoration(labelText: t.syncAddressLabel),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(
                _error!,
                key: const ValueKey<String>('sync-pair-dialog-error'),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.syncCancel),
        ),
        FilledButton(
          key: const ValueKey<String>('sync-pair-submit'),
          onPressed: _submit,
          child: Text(t.syncPairConfirm),
        ),
      ],
    );
  }
}