// =============================================================================
// B88 W2 · 安卓在线升级的单测（服务层 + sha256 实现）
// =============================================================================
// 判别力口径：
//   * 版本判定必须区分「更高 / 相同 / 更旧 / 缺平台块 / 脏数据」，且
//     `checkForUpdate()` 对任何异常都只能返回 null（UI 静默的契约）；
//   * 下载必须真的校验字节数与 sha256，失败时**不留半截文件**；
//   * sha256 用公开已知向量自证 —— 否则「哈希校验」等于什么都没验。
//   * B89：安卓版本以平台块 `version` 为准（缺失 / 脏数据才回退顶层）⇒
//     Windows 发版把顶层版本抬高时，安卓端**不得**误提示更新（D2 回归）。
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fluxlog/src/app_version.dart';
import 'package:fluxlog/src/services/app_update_service.dart';

const String _apkUrl =
    'https://www.aiec.fun/fluxlog/apk/fluxlog-1.2.23-arm64.apk';

String _manifestJson({
  String version = '1.2.23',
  Map<String, Object?>? android,
  bool withPlatforms = true,
}) {
  final Map<String, Object?> root = <String, Object?>{
    'version': version,
    'notes': 'B88 test',
  };
  if (withPlatforms) {
    root['platforms'] = <String, Object?>{
      kAppUpdatePlatformKey: android ??
          <String, Object?>{
            'url': _apkUrl,
          },
    };
  }
  return jsonEncode(root);
}

void main() {
  late Directory cacheDir;

  setUp(() async {
    cacheDir = await Directory.systemTemp.createTemp('b88_update_');
  });

  tearDown(() async {
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
  });

  AppUpdateService buildService({
    String manifest = '',
    List<int>? apkBytes,
    Object? fetchError,
    String currentVersion = '1.2.22',
  }) {
    return AppUpdateService(
      fetchText: (Uri uri) async {
        final Object? error = fetchError;
        if (error != null) {
          throw error;
        }
        return manifest;
      },
      fetchBytes: (Uri uri, void Function(int received, int total)? onProgress) async {
        final List<int> data = apkBytes ?? <int>[];
        onProgress?.call(data.length, data.length);
        return data;
      },
      cacheDir: cacheDir,
      manifestUri: Uri.parse('https://www.aiec.fun/fluxlog/version.json'),
      currentVersion: currentVersion,
    );
  }

  group('B88 W2 · 版本判定', () {
    test('::B88-U1:: 线上版本更高 ⇒ 给出 info（版本号 / 地址 / 字节 / 哈希）', () async {
      final List<int> bytes = utf8.encode('apk-payload');
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          android: <String, Object?>{
            'url': _apkUrl,
            'bytes': bytes.length,
            'sha256': appUpdateSha256OfBytes(bytes),
          },
        ),
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.2.23');
      expect(info.url, _apkUrl);
      expect(info.bytes, bytes.length);
      expect(info.sha256, appUpdateSha256OfBytes(bytes));
      expect(info.notes, 'B88 test');
    });

    test('::B88-U2:: 同版本 ⇒ null', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(version: '1.2.22'),
        currentVersion: '1.2.22',
      ).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U3:: 线上版本更旧 ⇒ null（不许降级）', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(version: '1.2.9'),
        currentVersion: '1.2.22',
      ).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U4:: 清单缺 platforms 块 ⇒ null（不弹窗）', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(withPlatforms: false),
      ).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U5:: 清单缺 android-arm64 键 ⇒ null', () async {
      final String raw = jsonEncode(<String, Object?>{
        'version': '1.2.23',
        'platforms': <String, Object?>{
          'windows-x64': <String, Object?>{'url': _apkUrl},
        },
      });
      final AppUpdateInfo? info =
          await buildService(manifest: raw).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U6:: 清单不是合法 JSON ⇒ null（不抛）', () async {
      final AppUpdateInfo? info =
          await buildService(manifest: '<html>404</html>').checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U7:: 取清单抛异常 ⇒ null（不抛给 UI）', () async {
      final AppUpdateInfo? info = await buildService(
        fetchError: const SocketException('offline'),
      ).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U8:: 版本号含非数字段 ⇒ null', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(version: '1.2.beta'),
      ).checkForUpdate();
      expect(info, isNull);
    });

    test('::B88-U9:: 平台块地址协议非法 ⇒ null', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          android: <String, Object?>{'url': 'file:///tmp/a.apk'},
        ),
      ).checkForUpdate();
      expect(info, isNull);
    });
  });

  group('B89 W1 · 安卓版本真源（平台块 version 优先 / 缺失回退顶层）', () {
    test(
        '::B89-U1:: 平台块 version 与顶层同高 ⇒ 返回该更新'
        '（安卓版本独立于 Windows 版本）', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.9.9',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.9.9'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
    });

    test('::B89-U2:: D2 回归：顶层版本更高、平台块 version 与本机相同 ⇒ null',
        () async {
      // Windows 发版把顶层版本抬到 1.9.9，安卓包其实还是 1.2.22 ⇒ 不许提示更新。
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.9.9',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.2.22'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNull);
    });

    test('::B89-U3:: 平台块 version 更高 ⇒ info.version 等于平台块版本（不是顶层版本）',
        () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.2.22',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.9.9'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
      // 顶层那个（Windows 版）没被当成安卓版本用。
      expect(info.version, isNot('1.2.22'));
    });

    test('::B89-U4:: 平台块没有 version 字段 ⇒ 回退顶层：顶层更高 ⇒ 返回更新', () async {
      // 线上旧清单就长这样（platforms 里没有 version）⇒ 升级通道不能被关掉。
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(version: '1.9.9'),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
    });

    test('::B89-U5:: 平台块 version 是脏数据（1.2.x）⇒ 按缺失回退顶层，通道不关',
        () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.9.9',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.2.x'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
    });

    test('::B89-U5b:: 平台块 version 是脏数据（abc）⇒ 同上：回退顶层不判 null',
        () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.9.9',
          android: <String, Object?>{'url': _apkUrl, 'version': 'abc'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
    });

    test('::B89-U6:: 平台块 version 与本机相同、顶层更高 ⇒ null（U2 的另一写法）',
        () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.2.23',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.2.22'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNull);
    });

    test('::B89-U7:: 平台块 version 更旧 ⇒ null（不提示倒退升级）', () async {
      final AppUpdateInfo? info = await buildService(
        manifest: _manifestJson(
          version: '1.2.23',
          android: <String, Object?>{'url': _apkUrl, 'version': '1.2.10'},
        ),
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNull);
    });

    test('::B89-U8:: 顶层缺 version、平台块 version 合法 ⇒ 仍返回更新（平台块自足）',
        () async {
      final String raw = jsonEncode(<String, Object?>{
        'platforms': <String, Object?>{
          kAppUpdatePlatformKey: <String, Object?>{
            'url': _apkUrl,
            'version': '1.9.9',
          },
        },
        'notes': 'B89 test',
      });
      final AppUpdateInfo? info = await buildService(
        manifest: raw,
        currentVersion: '1.2.22',
      ).checkForUpdate();

      expect(info, isNotNull);
      expect(info!.version, '1.9.9');
    });
  });

  group('B88 W2 · 下载与校验', () {
    test('::B88-U10:: 字节 + sha256 都对 ⇒ 文件落盘且内容一致', () async {
      final List<int> bytes = utf8.encode('fake-apk-bytes-0123456789');
      final AppUpdateService service = buildService(
        manifest: _manifestJson(
          android: <String, Object?>{
            'url': _apkUrl,
            'bytes': bytes.length,
            'sha256': appUpdateSha256OfBytes(bytes),
          },
        ),
        apkBytes: bytes,
      );
      final AppUpdateInfo info = (await service.checkForUpdate())!;

      final File apk = await service.downloadApk(info);

      expect(await apk.exists(), isTrue);
      expect(await apk.readAsBytes(), bytes);
      // 正式名之外不许留 `.part`。
      final List<String> names = cacheDir
          .listSync()
          .map((FileSystemEntity e) => e.path.split(Platform.pathSeparator).last)
          .toList();
      expect(names.where((String n) => n.endsWith('.part')), isEmpty);
      expect(names.every((String n) => n.endsWith('.apk')), isTrue);
    });

    test('::B88-U11:: sha256 不符 ⇒ 抛 AppUpdateException 且不留文件', () async {
      final List<int> bytes = utf8.encode('fake-apk-bytes');
      final AppUpdateService service = buildService(
        manifest: _manifestJson(
          android: <String, Object?>{
            'url': _apkUrl,
            'bytes': bytes.length,
            'sha256': 'a' * 64,
          },
        ),
        apkBytes: bytes,
      );
      final AppUpdateInfo info = (await service.checkForUpdate())!;

      await expectLater(
        service.downloadApk(info),
        throwsA(isA<AppUpdateException>()),
      );
      expect(cacheDir.listSync(), isEmpty);
    });

    test('::B88-U12:: 字节数不符 ⇒ 抛 AppUpdateException 且不留文件', () async {
      final List<int> bytes = utf8.encode('fake-apk-bytes');
      final AppUpdateService service = buildService(
        manifest: _manifestJson(
          android: <String, Object?>{
            'url': _apkUrl,
            'bytes': bytes.length + 7,
          },
        ),
        apkBytes: bytes,
      );
      final AppUpdateInfo info = (await service.checkForUpdate())!;

      await expectLater(
        service.downloadApk(info),
        throwsA(isA<AppUpdateException>()),
      );
      expect(cacheDir.listSync(), isEmpty);
    });

    test('::B88-U13:: 下载过程回报进度（received / total）', () async {
      final List<int> bytes = List<int>.generate(64, (int i) => i);
      final AppUpdateService service = buildService(
        manifest: _manifestJson(
          android: <String, Object?>{
            'url': _apkUrl,
            'bytes': bytes.length,
            'sha256': appUpdateSha256OfBytes(bytes),
          },
        ),
        apkBytes: bytes,
      );
      final AppUpdateInfo info = (await service.checkForUpdate())!;

      int lastReceived = 0;
      int lastTotal = 0;
      await service.downloadApk(
        info,
        onProgress: (int received, int total) {
          lastReceived = received;
          lastTotal = total;
        },
      );
      expect(lastReceived, bytes.length);
      expect(lastTotal, bytes.length);
    });
  });

  group('B88 W2 · sha256 实现', () {
    test('::B88-U14:: 已知向量（"abc" / 空串）逐字一致', () {
      expect(
        appUpdateSha256OfBytes(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        appUpdateSha256OfBytes(<int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });

    test('::B88-U15:: 多块输入（512 字节，跨 8 个 64 字节块）也正确', () {
      // 512 个 'a' 的标准向量（.NET SHA256 独立算得，非本实现自证）。
      expect(
        appUpdateSha256OfBytes(utf8.encode('a' * 512)),
        '471be6558b665e4f6dd49f1184814d1491b0315d466beea768c153cc5500c836',
      );
    });
  });

  group('B88 W2 · 版本比较', () {
    test('::B88-U16:: 数字段比较而不是字符串序（1.2.10 > 1.2.9）', () {
      expect(compareVersions('1.2.10', '1.2.9'), greaterThan(0));
      expect(compareVersions('1.2.9', '1.2.10'), lessThan(0));
      expect(compareVersions('1.2.22', '1.2.22'), 0);
      // 缺段按 0 补齐。
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('1.3', '1.2.99'), greaterThan(0));
    });
  });
}
