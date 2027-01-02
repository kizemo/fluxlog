import 'dart:io';

import 'package:core_db/core_db.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../app_paths.dart';
import '../data/snapshot_service.dart';
import '../export/export_dialog.dart';
import '../l10n/app_localizations.dart';
import '../providers.dart';
import '../theme/app_fonts.dart';
import '../theme/app_tokens.dart';
import '../theme/density_profile.dart';
import '../widgets/contact_event_settings_panel.dart';
import '../widgets/festival_settings_panel.dart';
import '../theme/spacing_tokens.dart';
import 'about_page.dart';
// B76：「同步」并入设置标签 —— 这里直接复用同步页本体，不改它的公共 API。
import 'sync_page.dart';

/// 设置页：`kShellNavItems` 里「设置」项的真实落点（B1 / B2）。
///
/// 本页是壳内**内容体**，不自建 `Scaffold`：滚动由 `LedgerPaper` 负责。
/// 因此根节点是 `mainAxisSize: min` 的 `Column` —— 换成 `ListView` 会在
/// 壳的滚动容器里拿到无界高度而抛 `RenderBox was not laid out`。
///
/// 为什么套一层 `Material`：`Switch` / `InkWell` / `AlertDialog` 的 `InkResponse`
/// 都要求 `Material` 祖先。壳内虽然有，但 widget test 会**直接 pump 本页**
/// （brief §5「必须是普通 widget，能被 widget test 直接 pump」），没有这一层
/// 就会在 `Material.of(context)` 断言里崩掉。
///
/// 持久化口径：一律走既有 `SettingsRepository` 的通用 KV（键见
/// `providers.dart` 的 `settingsKey*` 常量），**不新增仓库方法、不改 schema**。
///
/// B75：本页按内容区拆成六个标签（外观 / 系统集成 / 每天计划 / 其它 / 数据快照 /
/// 关于），只渲染选中的那一区。为什么用 `Wrap` + 条件渲染而不用 `TabBar` 家族：
/// 壳的滚动容器给的是**无界高度**，`TabBarView` / `ListView` 拿到会抛
/// `RenderBox was not laid out`；条件渲染也避免隐藏标签的 `initState` 副作用
/// （关于页会起网络请求、快照区会读库）。
class SettingsPage extends ConsumerStatefulWidget {
  /// 创建设置页。
  ///
  /// [initialTab] 只给深链用：`/about` 落成「壳内设置页 + 关于标签」
  /// （见 `app.dart` 的 routes）。非法 id 在 `initState` 里回落到 `appearance`。
  const SettingsPage({super.key, this.initialTab = 'appearance'});

  /// 初始选中的标签 id（取值见 `_SettingsPageState.kTabIds`）。
  final String initialTab;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// 七个标签的 id，顺序即标签栏呈现顺序（B75 / B76：新增 `sync`）。
  ///
  /// `sync` 插在 `snapshots` 与 `about` 之间 —— 两者都是「数据进出本机」的
  /// 语义，放一起更顺手；`about` 仍压在最末。
  static const List<String> kTabIds = <String>[
    'appearance',
    'system',
    'plan',
    'other',
    'festival',
    'contacts',
    'snapshots',
    'sync',
    'about',
  ];

  /// 当前选中的标签 id。
  String _tab = 'appearance';

  /// 上一次操作的反馈文案（创建快捷方式 / 开机启动失败等）。
  ///
  /// 为什么不用 `SnackBar`：本页是壳内内容体，没有自己的 `Scaffold`，拿不到
  /// `ScaffoldMessenger`。行内一行灰字既够用，也不会在测试里要求额外的脚手架。
  String? _status;

  /// 注册表里「开机启动」的**真实**状态（读完之前开关不可操作）。
  bool _bootOn = false;

  /// 是否已从注册表读回过一次。
  bool _bootLoaded = false;

  /// 恢复默认的确认弹窗是否打开（防连点重复叠三层）。
  bool _resetting = false;

  /// 快照列表（null = 还没读过）。
  SnapshotListResult? _snapshotList;

  /// 快照目录与 live 库的真实路径（首次读取后缓存）。
  ///
  /// 两者都从服务层 `PRAGMA database_list` 推出的数据目录派生，**不在页面里
  /// 重算** `resolveDataDirectory` —— 重算会漏掉 `--data-dir` 启动参数。
  Directory? _snapshotsDir;
  File? _liveDb;

  /// 取不到数据目录 / 列表失败时的说明。
  String? _snapshotError;

  /// 当前选中的快照绝对路径。
  String? _snapshotSelected;

  /// 本分组自己的状态行（不挤占系统集成的 `_status`）。
  String? _snapshotStatus;

  /// 快照操作进行中（防连点）。
  bool _snapshotBusy = false;

  /// 恢复确认弹窗是否已打开。
  bool _restoreConfirmOpen = false;

  @override
  void initState() {
    super.initState();
    // 深链给的初始标签：只认已知 id，其余回落第一个标签。
    if (kTabIds.contains(widget.initialTab)) {
      _tab = widget.initialTab;
    }
    // 首帧之后再读注册表：`readLaunchOnBoot` 起子进程，不能在 `initState`
    // 里同步等；同时避免在 build 阶段触发 `setState`。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadBootState();
      _refreshSnapshots();
    });
  }

  /// 切到指定标签。
  ///
  /// B75：「关于」不再是壳外路由 —— `settings-open-about` 按钮走这里就地切标签，
  /// 左导航始终本壳的，用户随时能切回别的页（旧实现 push 进无导航的裸 Scaffold，
  /// 进去就退不出来）。
  void _selectTab(String id) {
    if (_tab == id) {
      return;
    }
    setState(() => _tab = id);
  }

  Future<void> _loadBootState() async {
    final SystemIntegration system = ref.read(systemIntegrationProvider);
    final String? value = await system.readLaunchOnBoot();
    if (!mounted) {
      return;
    }
    setState(() {
      _bootLoaded = true;
      _bootOn = value != null && value.isNotEmpty;
    });
  }

  Future<void> _toggleBoot(bool enabled) async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final SystemIntegration system = ref.read(systemIntegrationProvider);
    // 顺序：先动系统，成功才写偏好。反过来会出现「偏好说开机启动、注册表
    // 里其实没有」的假绿状态。
    final bool ok = await system.setLaunchOnBoot(enabled);
    if (!mounted) {
      return;
    }
    if (!ok) {
      setState(() {
        _status = t.operationFailed;
      });
      return;
    }
    await ref.read(preferencesStoreProvider).setLaunchOnBoot(enabled);
    if (!mounted) {
      return;
    }
    setState(() {
      _bootOn = enabled;
      _status = null;
    });
  }

  Future<void> _createShortcut() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final bool ok = await ref
        .read(systemIntegrationProvider)
        .createDesktopShortcut();
    if (!mounted) {
      return;
    }
    setState(() {
      _status = ok ? t.shortcutCreated : t.operationFailed;
    });
  }

  Future<void> _setPriorityMode(PriorityDisplayMode mode) async {
    await ref.read(repositoriesProvider).settings.setPriorityDisplayMode(mode);
    ref.invalidate(priorityDisplayModeProvider);
  }

  /// 写启用日期（手输框回车 / 日期选择器都走这里）。
  ///
  /// 非法日期**直接忽略**：宁可让用户看到「没变」，也不要写坏值进 KV。
  Future<void> _applyEnableDate(String raw) async {
    final String value = raw.trim();
    if (!_isCalendarDate(value)) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    await ref.read(preferencesStoreProvider).setEnableDate(value);
    if (!mounted) {
      return;
    }
    setState(() {
      _status = t.enableDateChanged;
    });
  }

  /// 用日期选择器改启用日期。
  Future<void> _pickEnableDate(String current) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(current) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    await _applyEnableDate(_formatCalendarDay(picked));
  }

  /// `'YYYY-MM-DD'` 是不是合法日历日（`2026-02-31` 这类要判假）。
  bool _isCalendarDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return false;
    }
    final DateTime? parsed = DateTime.tryParse(value);
    if (parsed == null) {
      return false;
    }
    return _formatCalendarDay(parsed) == value;
  }

  /// `DateTime` → `'YYYY-MM-DD'`。
  String _formatCalendarDay(DateTime value) {
    final String month = value.month.toString().padLeft(2, '0');
    final String day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }

  Future<void> _confirmReset() async {
    if (_resetting) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    _resetting = true;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(t.resetPreferences),
        content: Text(t.resetPreferencesConfirm),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('settings-reset-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t.cancel),
          ),
          TextButton(
            key: const ValueKey<String>('settings-reset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t.confirm),
          ),
        ],
      ),
    );
    _resetting = false;
    if (ok != true || !mounted) {
      return;
    }
    await ref.read(preferencesStoreProvider).resetToDefaults();
    if (!mounted) {
      return;
    }
    setState(() {
      _status = t.resetDone;
    });
  }

  /// 读运行时数据目录 + 刷新快照列表。
  ///
  /// 数据目录取 live 库的真实落点（服务层 `PRAGMA database_list`），
  /// 因此 `--data-dir` 启动参数天然生效，也不会与 `main.dart` 的解析结果漂移。
  Future<void> _refreshSnapshots() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final SnapshotService service = ref.read(snapshotServiceProvider);
    try {
      final Directory? dataDir = await service.dataDirectory();
      if (!mounted) {
        return;
      }
      if (dataDir == null) {
        setState(() {
          _snapshotList = null;
          _snapshotError = t.snapshotNoDataDir;
        });
        return;
      }
      final Directory dir = Directory(p.join(dataDir.path, kSnapshotsDirName));
      final SnapshotListResult result = await service.list(dir);
      if (!mounted) {
        return;
      }
      setState(() {
        _liveDb = File(p.join(dataDir.path, kDbFileName));
        _snapshotsDir = dir;
        _snapshotList = result;
        _snapshotError = null;
        _snapshotSelected = _stillPresent(result, _snapshotSelected);
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotList = null;
        _snapshotError = '${t.snapshotFailed}  $error';
      });
    }
  }

  /// 刷新后保留选中项；那份快照没了就清空选择。
  String? _stillPresent(SnapshotListResult result, String? selected) {
    if (selected == null) {
      return null;
    }
    for (final SnapshotInfo info in result.snapshots) {
      if (info.path == selected) {
        return selected;
      }
    }
    return null;
  }

  /// 保证 `_liveDb` / `_snapshotsDir` 已有值（首次点击时先读一次）。
  Future<bool> _ensureSnapshotTargets() async {
    if (_liveDb != null && _snapshotsDir != null) {
      return true;
    }
    await _refreshSnapshots();
    return _liveDb != null && _snapshotsDir != null;
  }

  Future<void> _backupNow() async {
    if (_snapshotBusy) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final SnapshotService service = ref.read(snapshotServiceProvider);
    setState(() {
      _snapshotBusy = true;
      _snapshotStatus = null;
    });
    try {
      if (!await _ensureSnapshotTargets()) {
        if (!mounted) {
          return;
        }
        setState(() {
          _snapshotBusy = false;
          _snapshotStatus = _snapshotError ?? t.snapshotNoDataDir;
        });
        return;
      }
      final SnapshotInfo info = await service.create(
        live: _liveDb!,
        directory: _snapshotsDir!,
      );
      // 备份完立刻重扫一次：新快照就是用户最可能要恢复的那份。
      final SnapshotListResult result = await service.list(_snapshotsDir!);
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotBusy = false;
        _snapshotList = result;
        _snapshotSelected = info.path;
        _snapshotStatus = '${t.snapshotBackupDone}  '
            '${info.path}  ${_formatBytes(info.byteLength)}';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotBusy = false;
        _snapshotStatus = '${t.snapshotFailed}  $error';
      });
    }
  }

  Future<void> _verifySelected() async {
    final String? selected = _snapshotSelected;
    if (selected == null || _snapshotBusy) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    setState(() {
      _snapshotBusy = true;
      _snapshotStatus = null;
    });
    try {
      final SnapshotInfo info =
          await ref.read(snapshotServiceProvider).verify(File(selected));
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotBusy = false;
        _snapshotStatus = info.integrityOk
            ? '${t.snapshotIntegrityOk}  ${info.path}'
            : '${t.snapshotIntegrityBad}  ${info.path}';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotBusy = false;
        _snapshotStatus = '${t.snapshotFailed}  $error';
      });
    }
  }

  Future<void> _openSnapshotsDir() async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final bool ready = await _ensureSnapshotTargets();
    if (!mounted) {
      return;
    }
    if (!ready) {
      setState(() {
        _snapshotStatus = _snapshotError ?? t.snapshotNoDataDir;
      });
      return;
    }
    try {
      await ref.read(snapshotServiceProvider).openDirectory(_snapshotsDir!);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _snapshotStatus = '${t.snapshotFailed}  $error';
      });
    }
  }

  /// 恢复前的二次确认（与「恢复默认设置」同一套 `AlertDialog` 体例）。
  Future<void> _confirmRestore() async {
    final String? selected = _snapshotSelected;
    if (selected == null || _snapshotBusy || _restoreConfirmOpen) {
      return;
    }
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    _restoreConfirmOpen = true;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(t.snapshotRestore),
        content: Text(t.snapshotRestoreConfirm),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('settings-snapshot-restore-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t.cancel),
          ),
          TextButton(
            key: const ValueKey<String>('settings-snapshot-restore-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t.confirm),
          ),
        ],
      ),
    );
    _restoreConfirmOpen = false;
    if (ok != true || !mounted) {
      return;
    }
    await _restoreSnapshot(selected);
  }

  /// 关句柄 → 覆盖 live 库 → 不就地重开 → 退出应用。
  ///
  /// 顺序是硬约束：`restoreDatabaseSnapshot` 的文档写明调用方**必须**先关掉
  /// live 库的 drift 句柄（`packages/core_db/lib/src/snapshot.dart:269`），
  /// 否则 Windows 上文件被占用。关掉之后也不重开：句柄一旦重建，恢复结果就
  /// 说不清是谁的，直接重启进程最干净。
  Future<void> _restoreSnapshot(String snapshotPath) async {
    final AppLocalizations t = ref.read(appLocalizationsProvider);
    final SnapshotService service = ref.read(snapshotServiceProvider);
    final File? live = _liveDb;
    if (live == null) {
      setState(() {
        _snapshotStatus = _snapshotError ?? t.snapshotNoDataDir;
      });
      return;
    }
    setState(() {
      _snapshotBusy = true;
      _snapshotStatus = null;
    });
    bool closed = false;
    late String message;
    try {
      await service.closeDatabase();
      closed = true;
      final RestoreInfo info = await service.restore(
        snapshot: File(snapshotPath),
        live: live,
      );
      message = info.backupPath == null
          ? t.snapshotRestoreDone
          : '${t.snapshotRestoreDone}  ${info.backupPath}';
    } catch (error) {
      message = '${t.snapshotFailed}  $error';
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _snapshotBusy = false;
      _snapshotStatus = message;
    });
    if (closed) {
      // 句柄已关且不重开：无论恢复成败都退出，别留一个写不进数据的进程。
      await service.quit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ThemeTokens tokens = context.tokens;
    final AppPreferences prefs = ref.watch(currentPreferencesProvider);
    final AppLocalizations t = ref.watch(appLocalizationsProvider);
    // B104：启用日期（显式值优先，否则是「第一次填写内容的日期」派生默认值）。
    final String enableDate =
        ref.watch(enableDateProvider).asData?.value ?? ref.watch(todayProvider);
    // 该 provider 是 `FutureProvider`：首帧还没有值时按默认档（四象限）渲染，
    // 值到了再重建 —— 不让设置页为一次数据库读取卡成空屏。
    final PriorityDisplayMode priorityMode =
        ref.watch(priorityDisplayModeProvider).asData?.value ??
            PriorityDisplayMode.quadrant;
    final String exePath = ref.watch(systemIntegrationProvider).executablePath();

    return Material(
      type: MaterialType.transparency,
      child: Column(
        key: const ValueKey<String>('settings-page'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            t.settingsTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: SpacingTokens.xs),
          Text(t.settingsSubtitle, style: _hintStyle(tokens)),
          const SizedBox(height: AppTokens.gapCard),

          // ---------------- 标签栏（B75） ----------------
          // 六个标签复用 `_ChoiceChip` 的观感（选中 ink 底）；用 `Wrap` 而不是
          // `TabBar`：壳给的是无界高度，`TabBarView` 会抛
          // `RenderBox was not laid out`（见类注释）。
          Wrap(
            key: const ValueKey<String>('settings-tabs'),
            spacing: SpacingTokens.sm,
            runSpacing: SpacingTokens.sm,
            children: <Widget>[
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-appearance'),
                label: t.sectionAppearance,
                selected: _tab == 'appearance',
                onTap: () => _selectTab('appearance'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-system'),
                label: t.sectionSystem,
                selected: _tab == 'system',
                onTap: () => _selectTab('system'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-plan'),
                label: t.sectionPlanWindow,
                selected: _tab == 'plan',
                onTap: () => _selectTab('plan'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-other'),
                label: t.sectionOther,
                selected: _tab == 'other',
                onTap: () => _selectTab('other'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-festival'),
                label: t.settingsTabFestival,
                selected: _tab == 'festival',
                onTap: () => _selectTab('festival'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-contacts'),
                label: t.settingsTabContacts,
                selected: _tab == 'contacts',
                onTap: () => _selectTab('contacts'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-snapshots'),
                label: t.sectionSnapshots,
                selected: _tab == 'snapshots',
                onTap: () => _selectTab('snapshots'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-sync'),
                label: t.syncTitle,
                selected: _tab == 'sync',
                onTap: () => _selectTab('sync'),
              ),
              _ChoiceChip(
                chipKey: const ValueKey<String>('settings-tab-about'),
                label: t.aboutTitle,
                selected: _tab == 'about',
                onTap: () => _selectTab('about'),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.gapCard),

          // ---------------- 外观 ----------------
          if (_tab == 'appearance') ...<Widget>[
            _sectionTitle(t.sectionAppearance),
            _SettingRow(
              label: t.sectionAppearance,
              hint: null,
              control: Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-theme-system'),
                    label: t.themeSystem,
                    selected: prefs.themeMode == ThemeMode.system,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setThemeMode(ThemeMode.system),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-theme-light'),
                    label: t.themeLight,
                    selected: prefs.themeMode == ThemeMode.light,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setThemeMode(ThemeMode.light),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-theme-dark'),
                    label: t.themeDark,
                    selected: prefs.themeMode == ThemeMode.dark,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setThemeMode(ThemeMode.dark),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),

            // 配色（B14 第 4 条）：只换纸面与中性阶，赭石语义三档恒定。
            _SettingRow(
              label: t.settingsAccentLabel,
              hint: null,
              control: Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-accent-ink'),
                    label: t.settingsAccentInk,
                    selected: prefs.accent == AppAccent.ink,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setAccent(AppAccent.ink),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-accent-green'),
                    label: t.settingsAccentGreen,
                    selected: prefs.accent == AppAccent.green,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setAccent(AppAccent.green),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-accent-blue'),
                    label: t.settingsAccentBlue,
                    selected: prefs.accent == AppAccent.blue,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setAccent(AppAccent.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),

            // ---------------- 语言 ----------------
            _SettingRow(
              label: t.sectionLanguage,
              hint: null,
              control: Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-lang-zh'),
                    label: t.languageChinese,
                    selected: prefs.language == AppLanguage.zh,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setLanguage(AppLanguage.zh),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-lang-en'),
                    label: t.languageEnglish,
                    selected: prefs.language == AppLanguage.en,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setLanguage(AppLanguage.en),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 系统集成 ----------------
          if (_tab == 'system') ...<Widget>[
            _sectionTitle(t.sectionSystem),
            _SettingRow(
              label: t.launchOnBoot,
              hint: t.launchOnBootHint,
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Switch(
                    key: const ValueKey<String>('settings-launch-on-boot'),
                    value: _bootOn,
                    onChanged: _bootLoaded ? _toggleBoot : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            _SettingRow(
              label: t.desktopShortcut,
              hint: t.desktopShortcutHint,
              control: Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  buttonKey: const ValueKey<String>('settings-shortcut-button'),
                  label: t.desktopShortcut,
                  onTap: _createShortcut,
                ),
              ),
            ),
            const SizedBox(height: SpacingTokens.fine),
            Text(
              '${t.executablePath}  $exePath',
              key: const ValueKey<String>('settings-executable-path'),
              style: _monoStyle(tokens),
            ),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // 操作反馈（B75）：这段原先渲染在「系统集成」块内部，标签化之后切到其它
          // 标签就看不见了 —— 移到条件块之外，任何标签下都可见。
          if (_status != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.fine),
            Text(
              _status!,
              key: const ValueKey<String>('settings-status'),
              style: _monoStyle(tokens).copyWith(color: tokens.ink2),
            ),
          ],

          // ---------------- 每天计划窗口（驱动网格裁剪，B8） ----------------
          if (_tab == 'plan') ...<Widget>[
            _sectionTitle(t.sectionPlanWindow),
            _SettingRow(
              label: t.planStart,
              hint: null,
              control: _HourDropdown(
                dropdownKey: const ValueKey<String>('settings-plan-start'),
                value: prefs.dailyStartHour,
                first: 0,
                last: 23,
                onChanged: (int hour) => ref
                    .read(preferencesStoreProvider)
                    .setDailyWindow(hour, prefs.dailyEndHour),
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            _SettingRow(
              label: t.planEnd,
              hint: null,
              control: _HourDropdown(
                dropdownKey: const ValueKey<String>('settings-plan-end'),
                value: prefs.dailyEndHour,
                first: 1,
                last: 24,
                onChanged: (int hour) => ref
                    .read(preferencesStoreProvider)
                    .setDailyWindow(prefs.dailyStartHour, hour),
              ),
            ),
            const SizedBox(height: SpacingTokens.fine),
            Text(
              t.planWindowHint,
              key: const ValueKey<String>('settings-plan-window-hint'),
              style: _hintStyle(tokens),
            ),

            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 其它（自选项） ----------------
          if (_tab == 'other') ...<Widget>[
            _sectionTitle(t.sectionOther),
            _SettingRow(
              label: t.density,
              hint: null,
              control: Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-density-compact'),
                    label: t.densityCompact,
                    selected: prefs.density == DensityProfile.compact,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setDensity(DensityProfile.compact),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>(
                      'settings-density-comfortable',
                    ),
                    label: t.densityComfortable,
                    selected: prefs.density == DensityProfile.comfortable,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setDensity(DensityProfile.comfortable),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-density-roomy'),
                    label: t.densityRoomy,
                    selected: prefs.density == DensityProfile.roomy,
                    onTap: () => ref
                        .read(preferencesStoreProvider)
                        .setDensity(DensityProfile.roomy),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            _SettingRow(
              label: t.priorityDisplayMode,
              hint: null,
              control: Wrap(
                spacing: SpacingTokens.sm,
                runSpacing: SpacingTokens.sm,
                children: <Widget>[
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-priority-quadrant'),
                    label: t.priorityQuadrant,
                    selected: priorityMode == PriorityDisplayMode.quadrant,
                    onTap: () => _setPriorityMode(PriorityDisplayMode.quadrant),
                  ),
                  _ChoiceChip(
                    chipKey: const ValueKey<String>('settings-priority-abc'),
                    label: t.priorityAbc,
                    selected: priorityMode == PriorityDisplayMode.abc,
                    onTap: () => _setPriorityMode(PriorityDisplayMode.abc),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            // B104 · 启用日期：统计与导出的默认起点（D1）。
            // 可读（当前值）、可改（手输 `YYYY-MM-DD` 回车，或走日期选择器）。
            _SettingRow(
              label: t.enableDate,
              hint: t.enableDateHint,
              control: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    enableDate,
                    key: const ValueKey<String>('settings-enable-date-value'),
                    style: TextStyle(
                      fontFamily: AppFonts.body,
                      fontFamilyFallback: AppFonts.bodyFallback,
                      fontSize: AppFonts.fs13,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: SpacingTokens.fine),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      key: const ValueKey<String>('settings-enable-date-field'),
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontFamilyFallback: AppFonts.bodyFallback,
                        fontSize: AppFonts.fs13,
                        color: tokens.ink,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: enableDate,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: _applyEnableDate,
                    ),
                  ),
                  const SizedBox(height: SpacingTokens.fine),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _ActionButton(
                      buttonKey: const ValueKey<String>(
                        'settings-enable-date-pick',
                      ),
                      label: t.enableDatePick,
                      onTap: () => _pickEnableDate(enableDate),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            // B104 · 导出记录为文档（入口放在「其它」标签区，不新增设置标签页）。
            _SettingRow(
              label: t.exportRecordsAction,
              hint: t.exportRecordsHint,
              control: Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  buttonKey: const ValueKey<String>('settings-export-records'),
                  label: t.exportRecordsAction,
                  onTap: () => showExportRecordsDialog(context),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            _SettingRow(
              label: t.resetPreferences,
              hint: t.resetPreferencesHint,
              control: Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  buttonKey: const ValueKey<String>('settings-reset-button'),
                  label: t.resetPreferences,
                  onTap: _confirmReset,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            // 关于入口（B75）：就地切到「关于」标签，不再 push 壳外路由 —— 旧实现
            // `pushNamed('/about')` 把人送进无左导航的裸 Scaffold，进去就退不出来。
            _SettingRow(
              label: t.aboutTitle,
              hint: null,
              control: Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  buttonKey: const ValueKey<String>('settings-open-about'),
                  label: t.open,
                  onTap: () => _selectTab('about'),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 数据快照（B72） ----------------
          if (_tab == 'snapshots') ...<Widget>[
            // 库路径与数据目录都取运行时真值（见 `_refreshSnapshots`）。
            // 五项控件：备份 / 刷新 / 校验 / 恢复 / 打开目录。
            _sectionTitle(t.sectionSnapshots),
            _SettingRow(
              label: t.snapshotBackupNow,
              hint: t.snapshotBackupHint,
              control: Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  buttonKey: const ValueKey<String>('settings-snapshot-backup'),
                  label: t.snapshotBackupNow,
                  onTap: _snapshotBusy ? null : _backupNow,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.gapSec),
            _SettingRow(
              label: t.snapshotListLabel,
              hint: t.snapshotListHint,
              control: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _ActionButton(
                      buttonKey:
                          const ValueKey<String>('settings-snapshot-refresh'),
                      label: t.snapshotRefresh,
                      onTap: _snapshotBusy ? null : _refreshSnapshots,
                    ),
                  ),
                  const SizedBox(height: SpacingTokens.fine),
                  ..._snapshotListWidgets(tokens, t),
                  const SizedBox(height: SpacingTokens.sm),
                  Wrap(
                    spacing: SpacingTokens.sm,
                    runSpacing: SpacingTokens.sm,
                    children: <Widget>[
                      _ActionButton(
                        buttonKey:
                            const ValueKey<String>('settings-snapshot-verify'),
                        label: t.snapshotVerify,
                        onTap: _snapshotSelected == null || _snapshotBusy
                            ? null
                            : _verifySelected,
                      ),
                      _ActionButton(
                        buttonKey:
                            const ValueKey<String>('settings-snapshot-restore'),
                        label: t.snapshotRestore,
                        onTap: _snapshotSelected == null || _snapshotBusy
                            ? null
                            : _confirmRestore,
                      ),
                      _ActionButton(
                        buttonKey:
                            const ValueKey<String>('settings-snapshot-open-dir'),
                        label: t.snapshotOpenDir,
                        onTap: _snapshotBusy ? null : _openSnapshotsDir,
                      ),
                    ],
                  ),
                  if (_snapshotStatus != null) ...<Widget>[
                    const SizedBox(height: SpacingTokens.fine),
                    Text(
                      _snapshotStatus!,
                      key: const ValueKey<String>('settings-snapshot-status'),
                      style: _monoStyle(tokens).copyWith(color: tokens.ink2),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 节日设置（B94 / B4） ----------------
          // 25 条节假日开关落 `festival_pref` 表；面板自己管读写与刷新。
          if (_tab == 'festival') ...<Widget>[
            _sectionTitle(t.settingsTabFestival),
            const FestivalSettingsPanel(),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 联系人纪念日（B94 / B4） ----------------
          // 列表来自 `contactEventsProvider`；导入与提醒时间都在面板内。
          if (_tab == 'contacts') ...<Widget>[
            _sectionTitle(t.settingsTabContacts),
            const ContactEventSettingsPanel(),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 同步（B76：从独立导航项并入设置标签） ----------------
          // 同步页本体原样复用：`SyncPage` 的公共 API 与全部既有 key 一字不动，
          // 只是宿主从「壳内独立页面」换成「设置页的一个标签」⇒ 左导航不再需要
          // 独立的「同步」项，而旧导航 id `sync` 仍落在这里（见 `app.dart`）。
          if (_tab == 'sync') ...<Widget>[
            const SyncPage(),
            const SizedBox(height: AppTokens.gapCard),
          ],

          // ---------------- 关于（B75：并入设置标签） ----------------
          // 关于页本体原样复用：公共 API 与根 key `about-page` 都不变，只是宿主
          // 从壳外裸 Scaffold 换成设置页标签 ⇒ 左导航恒在，随时可退出。
          if (_tab == 'about') ...<Widget>[
            const AboutPage(),
            const SizedBox(height: AppTokens.gapCard),
          ],

          Text(t.settingsFootnote, style: _hintStyle(tokens)),
        ],
      ),
    );
  }

  /// 快照列表的三态：报错 / 未读取 / 空态或可选项。
  List<Widget> _snapshotListWidgets(ThemeTokens tokens, AppLocalizations t) {
    final String? error = _snapshotError;
    if (error != null) {
      return <Widget>[
        Text(
          error,
          key: const ValueKey<String>('settings-snapshot-error'),
          style: _hintStyle(tokens),
        ),
      ];
    }
    final SnapshotListResult? result = _snapshotList;
    if (result == null) {
      return <Widget>[Text(t.snapshotNotLoaded, style: _hintStyle(tokens))];
    }
    if (result.snapshots.isEmpty) {
      return <Widget>[
        Text(
          t.snapshotEmpty,
          key: const ValueKey<String>('settings-snapshot-empty'),
          style: _hintStyle(tokens),
        ),
      ];
    }
    return <Widget>[
      Wrap(
        key: const ValueKey<String>('settings-snapshot-list'),
        spacing: SpacingTokens.sm,
        runSpacing: SpacingTokens.sm,
        children: <Widget>[
          for (int i = 0; i < result.snapshots.length; i++)
            _ChoiceChip(
              chipKey: ValueKey<String>('settings-snapshot-entry-$i'),
              label: _snapshotLabel(result.snapshots[i], t),
              selected: _snapshotSelected == result.snapshots[i].path,
              onTap: () => setState(() {
                _snapshotSelected = result.snapshots[i].path;
                _snapshotStatus = null;
              }),
            ),
        ],
      ),
      if (result.skippedPaths.isNotEmpty) ...<Widget>[
        const SizedBox(height: SpacingTokens.xs),
        Text(
          '${t.snapshotSkipped} ${result.skippedPaths.join(', ')}',
          key: const ValueKey<String>('settings-snapshot-skipped'),
          style: _hintStyle(tokens),
        ),
      ],
    ];
  }

  /// 单个快照的展示文案：时间 · 字节数 · 是否完整。
  String _snapshotLabel(SnapshotInfo info, AppLocalizations t) {
    final String integrity = info.integrityOk
        ? t.snapshotIntegrityOkShort
        : t.snapshotIntegrityBadShort;
    return '${_formatModified(info.modifiedAt)}  '
        '${_formatBytes(info.byteLength)}  $integrity';
  }

  Widget _sectionTitle(String text) {
    final ThemeTokens tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.gapSec),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs13,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: tokens.ink,
        ),
      ),
    );
  }
}

/// 一行设置：标题 +（可选）说明 + 控件。
///
/// 为什么**竖排**而不是惯常的「左标题右控件」：本页控件里有三连 chip 与下拉，
/// 横排在 800px 测试视口 + 等宽测试字体下必然 `RenderFlex overflowed` ——
/// 那会让「看不全」变成一条测试错误，而不是一个视觉问题。
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.hint,
    required this.control,
  });

  final String label;
  final String? hint;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: SpacingTokens.fine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontFamily: AppFonts.body,
              fontFamilyFallback: AppFonts.bodyFallback,
              fontSize: AppFonts.fs13,
              height: 1.4,
              color: tokens.ink,
            ),
          ),
          if (hint != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.micro),
            Text(hint!, style: _hintStyle(tokens)),
          ],
          const SizedBox(height: SpacingTokens.fine),
          control,
        ],
      ),
    );
  }
}

/// 二/三选一的文字块（主题、语言、密度、优先级显示）。
///
/// 为什么不用 `ChoiceChip`：Material 的 chip 有自己的高度与内边距，既撑高行距，
/// 也把 `AppTokens` 的字号体系撕开一个口子。这里只用 `InkWell` + `Container`。
class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.chipKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Container(
        key: chipKey,
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.md, vertical: SpacingTokens.fineTight),
        decoration: BoxDecoration(
          color: selected ? tokens.ink : tokens.card,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          border: Border.all(color: selected ? tokens.ink : tokens.hair),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs12,
            height: 1.2,
            color: selected ? tokens.paper : tokens.ink2,
          ),
        ),
      ),
    );
  }
}

/// 文字按钮（创建快捷方式 / 恢复默认）。
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.buttonKey,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final String label;

  /// 传 null 表示当前不可用（`InkWell` 会吞掉点击，视觉上仍可读）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Container(
        key: buttonKey,
        padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.md, vertical: SpacingTokens.fineTight),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTokens.radius),
          border: Border.all(color: tokens.hairStrong),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs12,
            height: 1.2,
            color: tokens.ink,
          ),
        ),
      ),
    );
  }
}

/// 整点小时下拉（0..23 / 1..24）。
///
/// 为什么只给整点：网格的纵向单位是「一小时一行」（`kHourRowHeight`），起点
/// 落在 06:15 会让整点数字与刻度整体错开 15 分钟（详见 `DayWindow` 的注释）。
class _HourDropdown extends StatelessWidget {
  const _HourDropdown({
    required this.dropdownKey,
    required this.value,
    required this.first,
    required this.last,
    required this.onChanged,
  });

  final Key dropdownKey;
  final int value;
  final int first;
  final int last;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeTokens tokens = context.tokens;
    return SizedBox(
      width: 96,
      child: DropdownButton<int>(
        key: dropdownKey,
        value: value,
        isDense: true,
        underline: const SizedBox.shrink(),
        style: TextStyle(
          fontFamily: AppFonts.mono,
          fontFamilyFallback: AppFonts.bodyFallback,
          fontSize: AppFonts.fs12,
          color: tokens.ink,
        ),
        onChanged: (int? next) {
          if (next != null) {
            onChanged(next);
          }
        },
        items: <DropdownMenuItem<int>>[
          for (int hour = first; hour <= last; hour++)
            DropdownMenuItem<int>(
              value: hour,
              child: Text(
                '${hour.toString().padLeft(2, '0')}:00',
                key: ValueKey<String>('settings-hour-option-$hour'),
              ),
            ),
        ],
      ),
    );
  }
}

/// 说明文字的统一样式（11px 等宽 + `meta` 灰，与习惯页副信息同源）。
TextStyle _hintStyle(ThemeTokens tokens) => TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: AppFonts.fs12,
      height: 1.5,
      color: tokens.meta,
    );

/// 机器可读文字的统一样式（路径、执行结果）。
TextStyle _monoStyle(ThemeTokens tokens) => TextStyle(
      fontFamily: AppFonts.mono,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: AppFonts.fs11,
      height: 1.4,
      color: tokens.meta,
    );

/// 快照时间戳：本地时区的 `yyyy-MM-dd HH:mm`（读不到 mtime 时退成 `--`）。
String _formatModified(DateTime? at) {
  if (at == null) {
    return '--';
  }
  final DateTime local = at.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 字节数的人类可读形态（B / KB / MB）。
String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final double kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(1)} KB';
  }
  return '${(kb / 1024).toStringAsFixed(1)} MB';
}
