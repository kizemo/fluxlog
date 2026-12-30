// apps/desktop/test/b34_learning_rail_test.dart
//
// B34 W4 判别性测试：学习管理页右栏化 + 每份资料三个按钮 + 下载落盘。
//
// 锁七件事（`docs/b34-plan.md` §7）：
//  1. 右栏三模块，顺序：学习计划 → 已下载 → 收藏；
//  2. 学习页这一屏**没有**「快捷键」面板（传**非 null** 的空 `keyHints`），
//     其它页面照旧有（不传 ⇒ 回落壳层默认清单）；
//  3. 每份资料三枚按钮（＋ / 下载 / 收藏）各有 tooltip 与稳定 key；
//  4. 收藏切换真写库，右栏「收藏」模块只列**真实命中**的资料；
//  5. `source_url` 为空 ⇒ 下载按钮**禁用**（tooltip = 该资料没有下载源）；
//  6. 下载成功 ⇒ 落盘到 `<下载根>/<分类名>/<文件名>` 且落库（不留 `.part`）；
//  7. 下载失败 ⇒ **不写库** + 可见提示「下载失败」。
//
// 判别性：把三模块顺序改乱 ⇒ 用例 1 红；把 `keyHints` 传成 `null` ⇒ 用例 2 红；
// 把图标按钮的 tooltip 去掉 ⇒ 用例 3 红；收藏不写库 ⇒ 用例 4 红；
// 把下载按钮改成「无源也可点」⇒ 用例 5 红；下载不落盘 / 失败也写库 ⇒ 用例 6、7 红。
import 'dart:io';

import 'package:fluxlog/src/pages/learning_page.dart';
import 'package:fluxlog/src/providers.dart';
import 'package:fluxlog/src/theme/app_theme.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/widgets/learning/learning_download_service.dart';
import 'package:fluxlog/src/widgets/learning/learning_rail_panels.dart';
import 'package:fluxlog/src/widgets/shell/key_bar.dart';
import 'package:fluxlog/src/widgets/shell/ledger_shell.dart';
import 'package:fluxlog/src/widgets/shell/tool_rail.dart';
import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出（3.5.0 起 flutter_riverpod.dart 不再带它）。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'l10n_harness.dart';

const String _today = '2026-11-09';
const String _materialId = 'lmat-seed-100words';
const String _categoryId = 'lcat-seed-language';
const String _categoryName = '语言';
const String _fileName = '100小词走天下·学习文档.md';

/// 绕开 `flutter_test` 的假 `HttpClient`。
///
/// `flutter_test` 把 `HttpOverrides` 换成了一律返回 400 的假货
/// （`TestWidgetsFlutterBinding.setupHttpOverrides`）；真下载用例必须拿到
/// **真**客户端，否则请求根本发不出去、文件永远不落盘（那是假货的 400，
/// 不是下载失败）。
///
/// `HttpClient` 工厂只认 `HttpOverrides.current`，而 `current` 里 **zone 值
/// 优先于全局值** ⇒ 用 `runWithHttpOverrides` 在一个临时 zone 里放一个
/// 「什么都不改」的 override（继承 `HttpOverrides` 的默认实现 ⇒ 造出真
/// `_HttpClient`），**不动全局**（`HttpOverrides.global` 只有 setter、没有
/// getter，压根读不回来原值）。
class _RealHttpOverrides extends HttpOverrides {}

HttpClient _realHttpClient() {
  late HttpClient client;
  HttpOverrides.runWithHttpOverrides(
    () {
      client = HttpClient();
    },
    _RealHttpOverrides(),
  );
  return client;
}

/// 内存真库 + 真仓储 + 固定今天 + **项目内**下载根目录 + **真** `HttpClient`。
///
/// 下载根目录 override 到 `<包目录>/build/b34_test_downloads`：
/// 生产路径解析的是应用数据目录，测试里绝不能往 Flutter SDK 缓存目录写文件。
final class _Harness {
  _Harness._(
    this.db,
    this.repos,
    this.container,
    this.downloadRoot,
    this.httpClient,
  );

  final FluxLogDatabase db;
  final FluxLogRepositories repos;
  final ProviderContainer container;
  final Directory downloadRoot;

  /// 真 `HttpClient`（测试要在**用例体内**关掉它：keep-alive 的空闲定时器
  /// 在 fake-async 里会变成「测试结束仍挂着的定时器」，触发框架断言）。
  final HttpClient httpClient;

  /// 下载根目录的序号：每个用例一个**独立**根目录。
  ///
  /// 隔离的理由：失败用例要断言「目标文件不存在」，若与成功用例共用根目录，
  /// 上一轮跑剩的落盘文件会让断言误红（不是代码的问题，是测试互相污染）。
  static int _seq = 0;

  static _Harness create() {
    final FluxLogDatabase db = openInMemoryFluxLogDatabase();
    final FluxLogRepositories repos = FluxLogRepositories(
      db,
      deviceId: 'b34-learning-rail-test',
    );
    final Directory downloadRoot = Directory(
      p.join(
        Directory.current.path,
        'build',
        'b34_test_downloads',
        'r${_seq++}',
      ),
    );
    final HttpClient httpClient = _realHttpClient();
    // 注意：**不要**把 `idleTimeout` 压到 0。SDK 的 `_close()` 会拿
    // `idleTimeout` 给响应流 `.timeout(...)`（http_impl.dart:2458）⇒ 0 会在
    // 读完响应体之前把 socket 掐断，下载直接失败。keep-alive 的空闲定时器
    // 改为在用例体内 `close(force: true)` 取消（`destroy()` → `stopTimer()`）。
    addTearDown(() => httpClient.close(force: true));
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        learningDownloadRootProvider.overrideWith(
          (Ref ref) async => downloadRoot,
        ),
        learningHttpClientProvider.overrideWithValue(httpClient),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    return _Harness._(db, repos, container, downloadRoot, httpClient);
  }
}

/// 撑高测试面：真右轨 + 真页面比默认 800×600 高。
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 等真库流回来（禁用 `pumpAndSettle`：drift 流会挂到超时）。
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// 等**真实 I/O**（HTTP 下载）跑完：真 I/O 只在 `runAsync` 里推进。
///
/// [rounds] 要够长：连接被拒（`127.0.0.1:1`）在本机实测要 **2.28 秒**才
/// 报错，8 轮（≈1.2 秒）等不到。
///
/// [until] 可选条件等待：每轮 pump 后若已成立立即返回（不改变默认行为：
/// 不传时固定跑满 [rounds] 轮）。
Future<void> _settleIo(
  WidgetTester tester, {
  int rounds = 8,
  bool Function()? until,
}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    if (until != null && until()) {
      return;
    }
  }
}

/// 条件等待：按「短真等待 + pump」分片推进，直到 [dataReady] 与 [uiReady]
/// 同时成立，或共享 [timeout] 截止时间到。
///
/// 为什么不能用「单个大 `runAsync` 里 while 轮询」：`tester.runAsync` 的
/// callback 跑在**真** async zone，只等真实时间、**不** flush fake-async 的
/// 微任务队列；而 `tap` 触发的 `_download()` 整条 await 链（HTTP → 写 `.part`
/// → rename → `markDownloaded` → `invalidate` → 面板重建）挂在 fake-async
/// 队列里，只有 `pump` 才放行。单次 `runAsync` 空等 15 秒 ⇒ 下载链一步未走，
/// 真正推进下载的只剩其后的固定 8 轮 `_settleIo`；负载高时 8 轮不够 ⇒
/// 文件已 rename 但落库 / 面板刷新没赶上（B122 run1：line 524 / 530 红）。
/// 这里每片只等 [step] 真实时间就 `pump` 一次，两者交替，仍在同一 15 s
/// 截止时间内反复检查。
Future<bool> _waitFor(
  WidgetTester tester, {
  required Duration timeout,
  Future<bool> Function()? dataReady,
  bool Function()? uiReady,
  Duration step = const Duration(milliseconds: 100),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (true) {
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump(const Duration(milliseconds: 30));
    bool dataOk = true;
    if (dataReady != null) {
      dataOk = false;
      await tester.runAsync(() async {
        dataOk = await dataReady();
      });
    }
    final bool uiOk = uiReady == null || uiReady();
    if (dataOk && uiOk) {
      return true;
    }
    if (!DateTime.now().isBefore(deadline)) {
      return false;
    }
  }
}

/// 下载成功用例超时时的现场快照（写进 `fail(...)`，不改任何判据）。
Future<String> _downloadDiagnostics(
  WidgetTester tester,
  _Harness harness,
  File target,
) async {
  final List<String> lines = <String>[];
  await tester.runAsync(() async {
    final List<LearningMaterialData> rows = await harness.repos.learning
        .listDownloaded();
    final String summary = rows
        .map(
          (LearningMaterialData m) => '${m.id}=>${m.downloadedPath}',
        )
        .join(', ');
    lines.add('listDownloaded=${rows.length}[$summary]');
    final List<String> files = <String>[];
    if (await harness.downloadRoot.exists()) {
      await for (final FileSystemEntity entity in harness.downloadRoot.list(
        recursive: true,
      )) {
        files.add(p.relative(entity.path, from: harness.downloadRoot.path));
      }
      files.sort();
    }
    lines.add('downloadRootFiles=$files');
    lines.add('targetExists=${await target.exists()}');
    lines.add('partExists=${await File('${target.path}.part').exists()}');
  });
  lines.add(
    'downloadedItem='
    '${_key('learning-downloaded-item-$_materialId').evaluate().length}',
  );
  lines.add('downloadedTooltip=${find.byTooltip('已下载').evaluate().length}');
  lines.add('failText=${find.text('下载失败').evaluate().length}');
  lines.add(
    'downloadButton='
    '${_key('learning-material-download-$_materialId').evaluate().length}',
  );
  lines.add('exception=${tester.takeException()}');
  return lines.join('; ');
}

Future<void> _flushTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
}

/// 挂真页面 + 真右轨（B34 的生产布局：学习计划在右轨）。
Future<void> _pumpApp(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: l10nScope(
        MaterialApp(
          theme: AppTheme.light(DensityProfile.comfortable),
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Expanded(
                    child: SingleChildScrollView(child: LearningPage()),
                  ),
                  SizedBox(
                    width: ToolRail.railWidth,
                    child: ToolRail(panels: learningRailPanels(context)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// 改一条资料的 `source_url`（下载源；W2 的仓储方法里没有这一项，
/// 写侧直接走一条 SQL —— 测试专用，不扩写仓储 API）。
Future<void> _setSourceUrl(
  _Harness harness,
  String materialId,
  String url,
) async {
  await harness.db.customStatement(
    'UPDATE learning_material SET source_url = ? WHERE id = ?',
    <Object?>[url, materialId],
  );
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

IconData? _iconOf(WidgetTester tester, String key) => tester
    .widget<Icon>(
      find.descendant(of: _key(key), matching: find.byType(Icon)),
    )
    .icon;

void main() {
  group('B34 W4 学习管理页 · 右栏三模块', () {
    testWidgets('右栏三块：学习计划 → 已下载 → 收藏（顺序逐条断言）', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      await _pumpApp(tester, harness);

      expect(find.text('学习计划'), findsOneWidget);
      expect(find.text('已下载'), findsOneWidget);
      expect(find.text('收藏'), findsOneWidget);

      final double planY = tester.getTopLeft(find.text('学习计划')).dy;
      final double downloadedY = tester.getTopLeft(find.text('已下载')).dy;
      final double favoritesY = tester.getTopLeft(find.text('收藏')).dy;
      expect(planY, lessThan(downloadedY), reason: '学习计划必须在已下载之上');
      expect(downloadedY, lessThan(favoritesY), reason: '已下载必须在收藏之上');

      // 学习计划**不在正文里**（正文只剩学习资源）。
      expect(
        find.descendant(
          of: _key('learning-page-root'),
          matching: _key('learning-plan-section'),
        ),
        findsNothing,
      );
      expect(_key('learning-plan-section'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });

    testWidgets('学习页传空 keyHints ⇒ 无「快捷键」面板；不传则照旧有', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));

      // 学习页：传**非 null** 的空数组。
      expect(learningKeyHints(), isNotNull);
      expect(learningKeyHints(), isEmpty);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: l10nScope(
            MaterialApp(
              theme: AppTheme.light(DensityProfile.comfortable),
              home: Scaffold(
                body: Builder(
                  builder: (BuildContext context) => LedgerShell(
                    currentNavId: 'learning',
                    railPanels: learningRailPanels(context),
                    keyHints: learningKeyHints(),
                    content: const LearningPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byType(KeyHintList), findsNothing);
      expect(find.text('快捷键'), findsNothing);

      // 对照组：不传 `keyHints`（`null`）⇒ 壳层回落默认清单，面板照旧出现。
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: l10nScope(
            MaterialApp(
              theme: AppTheme.light(DensityProfile.comfortable),
              home: const Scaffold(
                body: LedgerShell(content: SizedBox.shrink()),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(find.byType(KeyHintList), findsOneWidget);
      expect(find.text('快捷键'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });
  });

  group('B34 W4 每份资料的三个按钮', () {
    testWidgets('＋ / 下载 / 收藏：tooltip 逐字 + 稳定 key + 图标', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      await _pumpApp(tester, harness);

      expect(_key('learning-material-add-$_materialId'), findsOneWidget);
      expect(_key('learning-material-download-$_materialId'), findsOneWidget);
      expect(_key('learning-material-favorite-$_materialId'), findsOneWidget);

      // 图标按钮没有文字标签 ⇒ tooltip 是唯一语义来源。
      // B43 起种子含两份资料（第二份随包、无 HTTP 下载源）⇒ 全局 `byTooltip`
      // 会命中多个，改为按本资料自己的按钮 key 读 tooltip，逐份断言。
      expect(
        tester
            .widget<IconButton>(_key('learning-material-add-$_materialId'))
            .tooltip,
        '加入学习计划',
      );
      expect(
        tester
            .widget<IconButton>(_key('learning-material-download-$_materialId'))
            .tooltip,
        '下载到本地',
      );
      expect(
        tester
            .widget<IconButton>(_key('learning-material-favorite-$_materialId'))
            .tooltip,
        '收藏',
      );

      expect(_iconOf(tester, 'learning-material-add-$_materialId'), Icons.add);
      expect(
        _iconOf(tester, 'learning-material-download-$_materialId'),
        Icons.download_outlined,
      );
      expect(
        _iconOf(tester, 'learning-material-favorite-$_materialId'),
        Icons.star_outline,
      );

      // 按钮组在卡的右侧（x 起点大于标题的 x 起点）。
      final double titleX = tester
          .getTopLeft(_key('learning-material-title-$_materialId'))
          .dx;
      final double addX = tester
          .getTopLeft(_key('learning-material-add-$_materialId'))
          .dx;
      expect(addX, greaterThan(titleX));
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });

    testWidgets('无下载源 ⇒ 下载按钮禁用（tooltip = 该资料没有下载源）', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      // 插入一条**没有下载源**的资料：`upsertMaterial` 传 `id` 时只走
      // UPDATE（不存在的 id ⇒ 空操作），所以必须**不传 id**、用返回值当主键。
      late String noSourceId;
      await tester.runAsync(() async {
        noSourceId = await harness.repos.learning.upsertMaterial(
          categoryId: _categoryId,
          title: '没有下载源的资料',
        );
      });
      expect(noSourceId, isNotEmpty);
      await _pumpApp(tester, harness);

      final IconButton button = tester.widget<IconButton>(
        _key('learning-material-download-$noSourceId'),
      );
      expect(button.onPressed, isNull);
      // B43 种子里的随包资料（`asset:`）同样没有 HTTP 下载源 ⇒ 全局 `byTooltip`
      // 会命中两条，故直接读本资料按钮的 tooltip。
      expect(button.tooltip, '该资料没有下载源');
      // 有源的那条仍然可点（对照组）。
      expect(
        tester
            .widget<IconButton>(_key('learning-material-download-$_materialId'))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });

    testWidgets('收藏切换真写库；右栏「收藏」模块只列真实命中项', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));
      await _pumpApp(tester, harness);

      // 初始：没收藏 ⇒ 右轨收藏模块是空态。
      expect(_key('learning-favorite-item-$_materialId'), findsNothing);
      expect(find.text('还没有收藏的资料'), findsOneWidget);

      await tester.tap(_key('learning-material-favorite-$_materialId'));
      await _settle(tester);

      await tester.runAsync(() async {
        final List<LearningMaterialData> favorites = await harness.repos.learning
            .listFavorites();
        expect(favorites.map((LearningMaterialData m) => m.id), <String>[
          _materialId,
        ]);
      });
      expect(_key('learning-favorite-item-$_materialId'), findsOneWidget);
      expect(find.byTooltip('取消收藏'), findsOneWidget);

      // 再点一次 ⇒ 取消收藏 ⇒ 右轨回到空态。
      await tester.tap(_key('learning-material-favorite-$_materialId'));
      await _settle(tester);
      await tester.runAsync(() async {
        final List<LearningMaterialData> favorites = await harness.repos.learning
            .listFavorites();
        expect(favorites, isEmpty);
      });
      expect(_key('learning-favorite-item-$_materialId'), findsNothing);
      expect(tester.takeException(), isNull);

      await _flushTimers(tester);
    });
  });

  group('B34 W4 下载落盘', () {
    testWidgets('成功 ⇒ 落到 <下载根>/<分类名>/<文件名> 且落库、无 .part 残留', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));

      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((HttpRequest request) async {
          request.response.headers.contentType = ContentType.text;
          request.response.write('# 学习文档\n');
          await request.response.close();
        });
      });
      addTearDown(() async {
        await server.close(force: true);
      });

      final int port = server.port;
      await tester.runAsync(
        () => _setSourceUrl(
          harness,
          _materialId,
          'http://127.0.0.1:$port/fluxlog/study/$_categoryName/$_fileName',
        ),
      );
      await _pumpApp(tester, harness);

      try {
        await tester.tap(_key('learning-material-download-$_materialId'));
        final File file = File(
          p.join(harness.downloadRoot.path, _categoryName, _fileName),
        );
        // 条件等待（共享 15 s 上限、判据不变）：分片 runAsync + pump 交替
        // 推进下载链，DB 落库与右轨渲染都到位即提前退出；超时把现场写进
        // fail 诊断。替代旧的「单次 runAsync 空轮询 + 固定 8 轮 _settleIo」。
        final bool settled = await _waitFor(
          tester,
          timeout: const Duration(seconds: 15),
          dataReady: () async =>
              (await harness.repos.learning.listDownloaded()).isNotEmpty,
          uiReady: () =>
              _key('learning-downloaded-item-$_materialId')
                  .evaluate()
                  .isNotEmpty &&
              find.byTooltip('已下载').evaluate().isNotEmpty,
        );
        if (!settled) {
          final String diagnostics = await _downloadDiagnostics(
            tester,
            harness,
            file,
          );
          fail('15 s 内未等到下载落库并渲染：$diagnostics');
        }

        await tester.runAsync(() async {
          expect(await file.exists(), isTrue, reason: '下载文件必须落盘');
          expect(
            await file.readAsString(),
            contains('学习文档'),
          );
          expect(
            await File('${file.path}.part').exists(),
            isFalse,
            reason: '.part 临时文件不能残留',
          );
        });

        await tester.runAsync(() async {
          final List<LearningMaterialData> downloaded = await harness.repos.learning
              .listDownloaded();
          expect(downloaded, hasLength(1));
          expect(downloaded.single.id, _materialId);
          expect(downloaded.single.downloadedPath, file.path);
        });

        // 右轨「已下载」模块列出这一条。
        expect(_key('learning-downloaded-item-$_materialId'), findsOneWidget);
        expect(find.byTooltip('已下载'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        // 真客户端必须在**用例体内**关掉：keep-alive 空闲定时器若还挂着，
        // 框架会在收尾断言「A Timer is still pending」；失败路径同样要清。
        harness.httpClient.close(force: true);
        await _flushTimers(tester);
      }
    });

    testWidgets('失败（连接被拒）⇒ 不写库 + 可见提示「下载失败」', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));

      // 指向一个没人监听的端口 ⇒ 连接被拒。
      await tester.runAsync(
        () => _setSourceUrl(
          harness,
          _materialId,
          'http://127.0.0.1:1/fluxlog/study/$_categoryName/$_fileName',
        ),
      );
      await _pumpApp(tester, harness);

      try {
        await tester.tap(_key('learning-material-download-$_materialId'));
        // 连接被拒在本机实测要 2.28 秒 ⇒ 等待上限保持 40 轮（≈6 秒）；
        // 改为条件等待：失败提示一出现立即退出，不再空转满 40 轮。
        await _settleIo(
          tester,
          rounds: 40,
          until: () => find.text('下载失败').evaluate().isNotEmpty,
        );

        expect(find.text('下载失败'), findsOneWidget);
        await tester.runAsync(() async {
          final List<LearningMaterialData> downloaded = await harness.repos.learning
              .listDownloaded();
          expect(downloaded, isEmpty, reason: '下载失败不得写库');
        });
        expect(_key('learning-downloaded-item-$_materialId'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        harness.httpClient.close(force: true);
        await _flushTimers(tester);
      }
    });

    testWidgets('失败（HTTP 404）⇒ 不写库 + 不落盘 + 可见提示「下载失败」', (
      WidgetTester tester,
    ) async {
      _useTallSurface(tester);
      final _Harness harness = _Harness.create();
      await tester.runAsync(() => seedLearningModule(harness.db));

      // 起一个**真的**本地服务器，但让它回 404 ⇒ 非 200 一律判失败。
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((HttpRequest request) async {
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('not found');
          await request.response.close();
        });
      });
      addTearDown(() async {
        await server.close(force: true);
      });

      final int port = server.port;
      await tester.runAsync(
        () => _setSourceUrl(
          harness,
          _materialId,
          'http://127.0.0.1:$port/fluxlog/study/$_categoryName/$_fileName',
        ),
      );
      await _pumpApp(tester, harness);

      try {
        await tester.tap(_key('learning-material-download-$_materialId'));
        // 负载下 8 轮（≈1 秒）可能等不到 404 响应与失败提示重建 ⇒ 等待上限
        // 保持 40 轮（≈6 秒），与连接被拒用例同口径；改为条件等待：失败提示
        // 一出现立即退出；断言语义不变。
        await _settleIo(
          tester,
          rounds: 40,
          until: () => find.text('下载失败').evaluate().isNotEmpty,
        );

        expect(find.text('下载失败'), findsOneWidget);
        await tester.runAsync(() async {
          final List<LearningMaterialData> downloaded = await harness.repos.learning
              .listDownloaded();
          expect(downloaded, isEmpty, reason: '下载失败不得写库');
          final File file = File(
            p.join(harness.downloadRoot.path, _categoryName, _fileName),
          );
          expect(await file.exists(), isFalse, reason: '失败不得留下目标文件');
          expect(
            await File('${file.path}.part').exists(),
            isFalse,
            reason: '失败不得留下 .part 临时文件',
          );
        });
        expect(_key('learning-downloaded-item-$_materialId'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        harness.httpClient.close(force: true);
        await _flushTimers(tester);
      }
    });
  });
}
