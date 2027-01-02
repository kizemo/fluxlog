// =============================================================================
// 安卓在线升级 · 底部弹层 + 拉起系统安装器（B88 W2）
// =============================================================================
// 三件事：
//   1. 把「发现新版本」的结果摊给用户看（版本号 + 说明）；
//   2. 点「下载并安装」→ 下载（带进度）→ 校验通过 → 拉起系统安装界面；
//   3. 失败给**可读**文案，不让异常冒到 UI 上变红屏。
//
// 平台边界：拉起安装器只有安卓能做，且必须是「系统安装界面 + 用户点确认」，
// Android 不允许静默安装。桌面端 / 测试环境一律返回 false，不碰 MethodChannel。
//
// 通道名与 `MainActivity.kt` 里的 `updateChannelName` 逐字一致。
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_version.dart';
import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../services/app_update_service.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// 安卓升级专用方法通道名（与 Kotlin 侧逐字一致）。
const String kAppUpdateChannelName = 'fluxlog/app_update';

/// APK 的 mimeType（系统安装器按它匹配）。
const String kAppUpdateApkMimeType =
    'application/vnd.android.package-archive';

/// 请安卓侧把已下载的 APK 交给系统安装器。
///
/// 返回 `true` 表示安装界面已被拉起；任何平台不支持 / 通道异常 / 安卓侧
/// 自报失败都返回 `false`（调用方据此给「请手动安装」文案）。
Future<bool> appUpdateLaunchInstaller(String path) async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return false;
  }
  try {
    final Map<String, Object?>? result =
        await const MethodChannel(kAppUpdateChannelName)
            .invokeMapMethod<String, Object?>(
      'installApk',
      <String, Object?>{
        'path': path,
        'mimeType': kAppUpdateApkMimeType,
      },
    );
    return result != null && result['ok'] == true;
  } on Object {
    return false;
  }
}

/// 升级弹层的阶段机。
enum _MobileUpdatePhase {
  /// 刚打开，还没点下载。
  idle,

  /// 正在下载 APK。
  downloading,

  /// 下载完成，正在拉起系统安装界面。
  installing,

  /// 下载失败。
  downloadFailed,

  /// 下载好了但拉起安装界面失败。
  installFailed,
}

/// 「发现新版本」弹层。
class MobileUpdateSheet extends StatefulWidget {
  /// 创建弹层。
  const MobileUpdateSheet({
    super.key,
    required this.info,
    required this.service,
  });

  /// 版本检测结果。
  final AppUpdateInfo info;

  /// 下载服务（单测可注入假实现）。
  final AppUpdateService service;

  @override
  State<MobileUpdateSheet> createState() => _MobileUpdateSheetState();
}

class _MobileUpdateSheetState extends State<MobileUpdateSheet> {
  _MobileUpdatePhase _phase = _MobileUpdatePhase.idle;
  int _received = 0;
  int _total = 0;

  bool get _busy =>
      _phase == _MobileUpdatePhase.downloading ||
      _phase == _MobileUpdatePhase.installing;

  Future<void> _downloadAndInstall() async {
    setState(() {
      _phase = _MobileUpdatePhase.downloading;
      _received = 0;
      _total = widget.info.bytes ?? 0;
    });

    final String apkPath;
    try {
      final String path = (await widget.service.downloadApk(
        widget.info,
        onProgress: (int received, int total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _received = received;
            if (total > 0) {
              _total = total;
            }
          });
        },
      ))
          .path;
      apkPath = path;
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() {
        _phase = _MobileUpdatePhase.downloadFailed;
      });
      return;
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _phase = _MobileUpdatePhase.installing;
    });

    final bool launched = await appUpdateLaunchInstaller(apkPath);
    if (!mounted) {
      return;
    }
    if (!launched) {
      setState(() {
        _phase = _MobileUpdatePhase.installFailed;
      });
      return;
    }
    // 系统安装界面已经盖上来，这一层留着只会挡住它。
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final double? progress =
        _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;

    return SafeArea(
      child: Padding(
        key: const ValueKey<String>('mobile-update-sheet'),
        padding: const EdgeInsets.fromLTRB(SpacingTokens.looseWide, SpacingTokens.lg, SpacingTokens.looseWide, SpacingTokens.looseWide),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              t.updateNewVersion(widget.info.version),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: SpacingTokens.xs),
            Text(
              t.updateCurrentVersion(kAppVersionFull),
              style: theme.textTheme.bodySmall,
            ),
            if (widget.info.notes != null) ...<Widget>[
              const SizedBox(height: SpacingTokens.sm),
              Text(widget.info.notes!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: SpacingTokens.lg),
            ..._buildPhaseBody(t, theme, progress),
            const SizedBox(height: SpacingTokens.snugWide),
            FilledButton(
              key: const ValueKey<String>('mobile-update-download'),
              onPressed: _busy ? null : () => _downloadAndInstall(),
              child: Text(
                _phase == _MobileUpdatePhase.downloading
                    ? t.updateDownloading
                    : _phase == _MobileUpdatePhase.installing
                        ? t.updateInstalling
                        : t.updateDownload,
              ),
            ),
            const SizedBox(height: SpacingTokens.fine),
            TextButton(
              key: const ValueKey<String>('mobile-update-later'),
              onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
              child: Text(t.updateLater),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPhaseBody(
    AppLocalizations t,
    ThemeData theme,
    double? progress,
  ) {
    switch (_phase) {
      case _MobileUpdatePhase.downloading:
        return <Widget>[
          LinearProgressIndicator(
            key: const ValueKey<String>('mobile-update-progress'),
            value: progress,
          ),
          const SizedBox(height: SpacingTokens.sm),
          Text(
            _total > 0
                ? t.updateProgress((_received * 100 ~/ _total).clamp(0, 100))
                : t.updateDownloading,
            style: theme.textTheme.bodySmall,
          ),
        ];
      case _MobileUpdatePhase.installing:
        return <Widget>[
          Text(t.updateInstalling, style: theme.textTheme.bodySmall),
        ];
      case _MobileUpdatePhase.downloadFailed:
        return <Widget>[
          Text(
            t.updateDownloadFailed,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ];
      case _MobileUpdatePhase.installFailed:
        return <Widget>[
          Text(
            t.updateInstallFailed,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ];
      case _MobileUpdatePhase.idle:
        return const <Widget>[];
    }
  }
}
