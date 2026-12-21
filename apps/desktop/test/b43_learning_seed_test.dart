// B43 C6 —— 随包分发的学习资料「用日志帮助精进 —— FluxLog必读」的资产侧判据。
//
// 这条测试守的是「**发出去的包里的正文，逐字节等于仓库里的源文章**」：
//   * 资产副本 vs `docs/learning/actlog_guide.md` 逐字节比对（不引 crypto，零新依赖）；
//   * pubspec 真把 `assets/learning/` 登记了（`rootBundle` 取不到就红）；
//   * `core_db` 种子里的 `source` / 字节数 / 5 条分节标题与正文对得上。
//
// 判别性：把 `assets/learning/actlog_guide.md` 挪走、或改一个字符、或删掉 pubspec
// 里那行 assets 登记，下面至少一条必红。

import 'dart:convert';
import 'dart:io';

import 'package:fluxlog/src/app_version.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 资产副本相对路径（`flutter test` 的工作目录是 `apps/desktop`）。
const String _assetRelPath = 'assets/learning/actlog_guide.md';

/// 仓库内源文章相对路径（同上工作目录口径）。
const String _repoSourceRelPath = '../../docs/learning/actlog_guide.md';

/// 逐字节比对，返回第一处不同的偏移；完全一致返回 -1。
///
/// 不用 `expect(a, b)` 直接比 List —— 9000 多个元素不同时失败信息会把日志灌满。
int _firstDiffByte(List<int> a, List<int> b) {
  final int n = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < n; i++) {
    if (a[i] != b[i]) {
      return i;
    }
  }
  return a.length == b.length ? -1 : n;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<int> assetBytes;
  late List<int> sourceBytes;

  setUpAll(() {
    assetBytes = File(_assetRelPath).readAsBytesSync();
    sourceBytes = File(_repoSourceRelPath).readAsBytesSync();
  });

  test('随包正文与仓库源文章逐字节一致', () {
    expect(
      assetBytes.length,
      sourceBytes.length,
      reason: '字节数不一致：资产 ${assetBytes.length} vs 源 ${sourceBytes.length}',
    );
    expect(
      _firstDiffByte(assetBytes, sourceBytes),
      -1,
      reason: '资产副本与 docs/learning/actlog_guide.md 内容不一致，'
          '重跑一次逐字节 Copy-Item 即可（不要手工编辑资产文件）',
    );
  });

  test('字节数与 core_db 种子常量一致', () {
    expect(assetBytes.length, learningSeedFluxLogGuideBytes);
    expect(sourceBytes.length, learningSeedFluxLogGuideBytes);
  });

  test('正文无 BOM、无 CRLF（LF 单换行）', () {
    // BOM：UTF-8 的 EF BB BF。
    final bool hasBom = assetBytes.length >= 3 &&
        assetBytes[0] == 0xEF &&
        assetBytes[1] == 0xBB &&
        assetBytes[2] == 0xBF;
    expect(hasBom, isFalse, reason: '资产正文带 UTF-8 BOM，会导致首行标题解析失败');

    // 0x0D（CR）不应出现在正文任何位置。
    final int crIndex = assetBytes.indexOf(0x0D);
    expect(crIndex, -1, reason: '资产正文在偏移 $crIndex 处出现 CR，应为纯 LF');
  });

  test('5 条分节标题在正文里逐字命中 ## 行', () {
    final String body = utf8.decode(assetBytes);
    final List<String> lines = const LineSplitter().convert(body);
    final Set<String> headingLines = <String>{
      for (final String line in lines)
        if (line.startsWith('## ')) line,
    };

    expect(learningSeedFluxLogGuideSections, hasLength(5));
    for (final String title in learningSeedFluxLogGuideSections) {
      expect(
        headingLines,
        contains('## $title'),
        reason: '正文里找不到二级标题「## $title」—— 种子标题与正文已脱钩',
      );
    }
  });

  test('rootBundle 能按种子 source 取到同一份正文', () {
    // source 形如 `asset:assets/learning/actlog_guide.md`，去掉前缀即资源键。
    const String prefix = 'asset:';
    expect(
      learningSeedMaterialFluxLogGuideSource.startsWith(prefix),
      isTrue,
      reason: '种子的 source 必须是 asset: 前缀，否则桌面端不会走 rootBundle 分支',
    );
    final String assetKey = learningSeedMaterialFluxLogGuideSource.substring(
      prefix.length,
    );
    expect(assetKey, _assetRelPath);

    return rootBundle.loadString(assetKey).then((String loaded) {
      expect(
        loaded,
        utf8.decode(assetBytes),
        reason: 'pubspec 里没登记 assets/learning/，或登记的正文与资产副本不一致',
      );
    });
  });

  test('pubspec 登记了 assets/learning/ 且版本号已升到 1.2.26+24', () {
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec.split('\n').map((String line) => line.trim()).toList(),
      contains('- assets/learning/'),
      reason: 'pubspec.yaml 的 flutter.assets 缺少 `- assets/learning/`',
    );
    expect(pubspec, contains('version: 1.2.26+24'));
    expect(kAppVersion, '1.2.26');
    expect(kAppBuildNumber, '24');
  });
}