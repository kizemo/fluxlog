// ignore_for_file: public_member_api_docs
// =============================================================================
// desktop · B104「设置里的启用日期」门禁（判据 C1–C5）
// =============================================================================
// 契约：docs/b104-plan.md §4.2 + §6 判据 C1–C5。
//
// 判别性（红样本）：
//   · 派生默认值写回 KV ⇒ 用户改过一次之后就永远定格（且「无内容 ⇒ 今天」
//     这条在清库后不再成立）⇒ C4 红；
//   · 设置页只显示不可改 ⇒ C5 红；
//   · 改完不落 `settings` KV ⇒ C5 红。
// =============================================================================

import 'package:core_data/core_data.dart';
import 'package:core_db/core_db.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` 只在 misc.dart 导出。
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/pages/settings_page.dart';
import 'package:fluxlog/src/providers.dart';

import 'l10n_harness.dart';

/// 固定「今天」。
const String _today = '2026-11-09';

/// 固定设备标识（写入 `origin_device_id`）。
const String _device = 'b104-enable-date-ui';

/// 系统集成的假实现：只记调用，不碰注册表 / 快捷方式。
final class _FakeSystem implements SystemIntegration {
  @override
  String executablePath() => r'C:\fake\fluxlog.exe';

  @override
  Future<bool> setLaunchOnBoot(bool enabled) async => true;

  @override
  Future<String?> readLaunchOnBoot() async => null;

  @override
  Future<bool> createDesktopShortcut() async => true;

  @override
  Future<bool> openUrl(String url) async => true;
}

void main() {
  late FluxLogDatabase db;
  late FluxLogRepositories repos;
  late ProviderContainer container;

  setUp(() {
    db = openInMemoryFluxLogDatabase();
    repos = FluxLogRepositories(db, deviceId: 'b104-enable-date-ui');
    container = ProviderContainer(
      overrides: <Override>[
        databaseProvider.overrideWithValue(db),
        todayProvider.overrideWithValue(_today),
        repositoriesProvider.overrideWithValue(repos),
        systemIntegrationProvider.overrideWithValue(_FakeSystem()),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// 插一条计划项。
  Future<void> insertPlanItem(String id, String date) async {
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: id,
        date: date,
        title: '计划项',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: _device,
      ),
    );
  }

  test('C1 · 最早的真实内容行日期 = 启用日期默认值', () async {
    await insertPlanItem('p-late', '2026-03-09');
    await insertPlanItem('p-early', '2026-01-05');

    expect(await container.read(enableDateProvider.future), '2026-01-05');
  });

  test('C2 · recurring 物化行不成为最早内容日', () async {
    await db.into(db.planItem).insert(
      PlanItemCompanion.insert(
        id: 'p-recur',
        date: '2025-12-01',
        title: '循环物化',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: 'b104-enable-date-ui',
        originRef: const Value<String?>('recurring:rule-1'),
      ),
    );
    await insertPlanItem('p-manual', '2026-01-05');

    expect(await container.read(enableDateProvider.future), '2026-01-05');
  });

  test('C3 · 空 day_log 行不成为最早内容日', () async {
    await db.into(db.dayLog).insert(
      DayLogCompanion.insert(
        id: 'dl-empty',
        date: '2025-01-01',
        createdAt: 0,
        updatedAt: 0,
        originDeviceId: 'b104-enable-date-ui',
      ),
    );

    expect(await container.read(enableDateProvider.future), _today);
  });

  test('C4 · 没有任何内容 ⇒ 启用日期默认 = 今天', () async {
    expect(await container.read(enableDateProvider.future), _today);
  });

  testWidgets(
    'C5 · 设置页可读可改，改后落 settings KV，重启可读回',
    (WidgetTester tester) async {
      await insertPlanItem('p-early', '2026-01-05');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: l10nScope(
            const MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SettingsPage(initialTab: 'other'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 可读：当前值 = 最早内容日（派生默认值）。
      final Text shown = tester.widget<Text>(
        find.byKey(const ValueKey<String>('settings-enable-date-value')),
      );
      expect(shown.data, '2026-01-05');

      // 可改：手输 `YYYY-MM-DD` + 回车。
      await tester.enterText(
        find.byKey(const ValueKey<String>('settings-enable-date-field')),
        '2026-02-03',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      // 落 KV。
      expect(await repos.settings.get(settingsKeyEnableDate), '2026-02-03');

      // 重启可读回：换一个容器读同一个库（显式值优先于派生默认值）。
      final ProviderContainer restarted = ProviderContainer(
        overrides: <Override>[
          databaseProvider.overrideWithValue(db),
          todayProvider.overrideWithValue(_today),
          repositoriesProvider.overrideWithValue(repos),
          systemIntegrationProvider.overrideWithValue(_FakeSystem()),
        ],
      );
      expect(await restarted.read(enableDateProvider.future), '2026-02-03');
      restarted.dispose();

      // 页面上的当前值也跟着更新。
      final Text updated = tester.widget<Text>(
        find.byKey(const ValueKey<String>('settings-enable-date-value')),
      );
      expect(updated.data, '2026-02-03');
    },
  );

  testWidgets(
    'C5 · 非法日期不落 KV（宁可没变，也不要写坏值）',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: l10nScope(
            const MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SettingsPage(initialTab: 'other'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('settings-enable-date-field')),
        '2026-02-31',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await repos.settings.get(settingsKeyEnableDate), isNull);
    },
  );
}
