// =============================================================================
// B94 · 移动端「联系人纪念日」页
// =============================================================================
// 数据流：手机通讯录 --(MethodChannel `com.fluxlog.app/contacts`)--> 本页
//        --`upsertFromContact`--> `contact_event` 表 --同步--> 电脑。
//
// 页面本身不解析通讯录：W3 的安卓侧负责读原始记录，这里只做落库与展示。
// 三条错误分支（§2.7 / B5）各自给一句可读文案，不抛红屏。
// =============================================================================

import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import '../theme/app_tokens.dart';
import 'mobile_strings.dart';
import '../theme/spacing_tokens.dart';

/// W3 交付的通讯录通道（契约见派工书 §2.7，不许改名）。
const MethodChannel kContactsChannel = MethodChannel('com.fluxlog.app/contacts');

/// 移动端「联系人纪念日」页。
class MobileContactsPage extends ConsumerStatefulWidget {
  /// 构造。
  const MobileContactsPage({super.key});

  @override
  ConsumerState<MobileContactsPage> createState() => _MobileContactsPageState();
}

class _MobileContactsPageState extends ConsumerState<MobileContactsPage> {
  bool _busy = false;
  String? _message;
  bool _failed = false;

  /// 导入：读通讯录 → 逐条 upsert → 刷新列表。
  Future<void> _import() async {
    if (_busy) {
      return;
    }
    final AppLocalizations t = L10nScope.of(context);
    setState(() {
      _busy = true;
      _message = null;
      _failed = false;
    });
    String? message;
    bool failed = false;
    try {
      // 通道回包的运行期类型由平台侧编解码决定：标准编解码解出来是
      // `List<Object?>`，元素是 `Map<Object?, Object?>`。写成
      // `invokeMethod<List<Map<String, Object?>>>` 会在真机上抛 TypeError
      // （`List<Object?>` 不是 `List<Map<String, Object?>>` 的子类型），整页
      // 直接落到「读取失败」分支。按 `Object?` 取回再逐条判型，坏行跳过。
      final Object? raw = await kContactsChannel.invokeMethod<Object?>(
        'readEvents',
      );
      final List<Object?> rows = raw is List<Object?> ? raw : const <Object?>[];
      final repo = ref.read(repositoriesProvider).contactEvent;
      int imported = 0;
      for (final Object? item in rows) {
        if (item is! Map) {
          continue;
        }
        final Map<Object?, Object?> row = item;
        final String? key = _asString(row['contactKey']);
        final String? name = _asString(row['contactName']);
        final String? type = _asString(row['eventType']);
        final int? month = _asInt(row['month']);
        final int? day = _asInt(row['day']);
        if (key == null || name == null || type == null) {
          continue;
        }
        if (month == null || day == null) {
          continue;
        }
        if (month < 1 || month > 12 || day < 1 || day > 31) {
          continue;
        }
        await repo.upsertFromContact(
          contactKey: key,
          contactName: name,
          eventType: type,
          month: month,
          day: day,
          year: _asInt(row['year']),
        );
        imported++;
      }
      ref.invalidate(allContactEventsProvider);
      message = t.mobileContactsImported(imported);
    } on MissingPluginException {
      // 桌面端 / 旧包没有这个通道：提示不支持，不冒泡。
      message = t.mobileContactsUnsupported;
      failed = true;
    } on PlatformException catch (error) {
      message = error.code == 'permission_denied'
          ? t.mobileContactsPermissionDenied
          : t.mobileContactsReadFailed;
      failed = true;
    } on Object {
      message = t.mobileContactsReadFailed;
      failed = true;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _message = message;
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<ContactEvent>> events =
        ref.watch(allContactEventsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(t.mobileContactsTitle)),
      body: ListView(
        key: const ValueKey<String>('mobile-contacts-list'),
        padding: const EdgeInsets.fromLTRB(SpacingTokens.lg, SpacingTokens.md, SpacingTokens.lg, SpacingTokens.xl),
        children: <Widget>[
          Text(t.mobileContactsSubtitle, style: theme.textTheme.bodySmall),
          const SizedBox(height: SpacingTokens.md),
          FilledButton(
            key: const ValueKey<String>('mobile-contacts-import'),
            onPressed: _busy ? null : _import,
            child: Text(
              _busy ? t.mobileContactsImporting : t.mobileContactsImport,
            ),
          ),
          if (_message != null) ...<Widget>[
            const SizedBox(height: SpacingTokens.sm),
            Text(
              _message!,
              key: const ValueKey<String>('mobile-contacts-message'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: _failed ? theme.colorScheme.error : null,
              ),
            ),
          ],
          const SizedBox(height: SpacingTokens.lg),
          events.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: SpacingTokens.xl),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (Object error, StackTrace stack) =>
                Text(t.mobileContactsReadFailed),
            data: (List<ContactEvent> list) {
              if (list.isEmpty) {
                return Text(
                  t.mobileContactsEmpty,
                  key: const ValueKey<String>('mobile-contacts-empty'),
                  style: theme.textTheme.bodySmall,
                );
              }
              final List<ContactEvent> sorted = <ContactEvent>[...list]
                ..sort((ContactEvent a, ContactEvent b) {
                  final int byMonth = a.month.compareTo(b.month);
                  if (byMonth != 0) {
                    return byMonth;
                  }
                  final int byDay = a.day.compareTo(b.day);
                  return byDay != 0
                      ? byDay
                      : a.contactName.compareTo(b.contactName);
                });
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final ContactEvent event in sorted)
                    _MobileContactRow(
                      key: ValueKey<String>('mobile-contact-row-${event.id}'),
                      event: event,
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 单条纪念日：摘要行 + 双端开关 + 提醒时刻。
class _MobileContactRow extends ConsumerStatefulWidget {
  const _MobileContactRow({required this.event, super.key});

  final ContactEvent event;

  @override
  ConsumerState<_MobileContactRow> createState() => _MobileContactRowState();
}

class _MobileContactRowState extends ConsumerState<_MobileContactRow> {
  late final TextEditingController _time;

  /// 本地校验态：格式不合法时标红且**不写库**。
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _time = TextEditingController(text: _hhmm(widget.event.remindMinute));
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  Future<void> _save({
    bool? notifyPc,
    bool? notifyMobile,
    int? remindMinute,
    bool clear = false,
  }) async {
    final ContactEvent event = widget.event;
    final repo = ref.read(repositoriesProvider).contactEvent;
    await repo.setReminder(
      event.id,
      notifyPc: notifyPc ?? event.notifyPc,
      notifyMobile: notifyMobile ?? event.notifyMobile,
      remindMinute:
          clear ? null : (remindMinute ?? event.remindMinute),
    );
    ref.invalidate(allContactEventsProvider);
  }

  Future<void> _submitTime() async {
    final String text = _time.text.trim();
    if (text.isEmpty) {
      setState(() {
        _invalid = false;
      });
      await _save(clear: true);
      return;
    }
    final int? minute = parseReminderMinute(text);
    if (minute == null) {
      setState(() {
        _invalid = true;
      });
      return;
    }
    setState(() {
      _invalid = false;
    });
    await _save(remindMinute: minute);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations t = L10nScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ContactEvent event = widget.event;
    return Container(
      margin: const EdgeInsets.only(bottom: SpacingTokens.md),
      padding: const EdgeInsets.fromLTRB(SpacingTokens.md, SpacingTokens.snug, SpacingTokens.md, SpacingTokens.md),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            t.mobileContactsEventLine(
              event.contactName,
              t.contactEventTypeLabel(event.eventType),
              event.month,
              event.day,
            ),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: SpacingTokens.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: _Toggle(
                  label: t.mobileContactsRemindPc,
                  value: event.notifyPc,
                  onChanged: (bool value) => _save(notifyPc: value),
                ),
              ),
              Expanded(
                child: _Toggle(
                  label: t.mobileContactsRemindMobile,
                  value: event.notifyMobile,
                  onChanged: (bool value) => _save(notifyMobile: value),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('mobile-contact-time'),
                  controller: _time,
                  keyboardType: TextInputType.datetime,
                  decoration: InputDecoration(
                    labelText: t.mobileContactsRemindAt,
                    hintText: 'HH:mm',
                    isDense: true,
                    errorText: _invalid ? t.mobileContactsRemindInvalid : null,
                  ),
                  onSubmitted: (String _) {
                    _submitTime();
                  },
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                key: const ValueKey<String>('mobile-contact-time-off'),
                onPressed: () {
                  _time.clear();
                  setState(() {
                    _invalid = false;
                  });
                  _save(clear: true);
                },
                child: Text(t.mobileContactsRemindOff),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 开关 + 文案的组合（移动端窄屏用 `FittedBox` 防溢出）。
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FittedBox(
          child: Switch(value: value, onChanged: onChanged),
        ),
      ],
    );
  }
}

/// `0..1439` → `HH:mm`；null → 空串。
String _hhmm(int? minute) {
  if (minute == null) {
    return '';
  }
  final int h = minute ~/ 60;
  final int m = minute % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// `HH:mm` → `0..1439`；格式或范围不合法返回 null。
int? parseReminderMinute(String text) {
  final RegExpMatch? match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
  if (match == null) {
    return null;
  }
  final int hour = int.parse(match.group(1)!);
  final int minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) {
    return null;
  }
  return hour * 60 + minute;
}

String? _asString(Object? value) {
  if (value is String && value.trim().isNotEmpty) {
    return value;
  }
  return null;
}

int? _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}
