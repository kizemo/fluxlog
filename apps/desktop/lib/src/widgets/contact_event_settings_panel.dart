import 'package:core_domain/core_domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/l10n_scope.dart';
import '../providers.dart';
import '../providers_contacts.dart';
import '../theme/app_fonts.dart';
import '../theme/spacing_tokens.dart';

/// 联系人纪念日设置面板：导入提示 + 列表 + 双端提醒开关 + 提醒时刻。
///
/// 数据来源是手机端通讯录导入（PC 侧没有通讯录权限），所以这里**只读不建**：
/// 列表为空时给一句「请在手机端导入」，而不是放一个「新增」按钮 —— 手填的
/// 纪念日没有 `contactKey`，下次导入会对不上，凭空长出重复行。
class ContactEventSettingsPanel extends ConsumerWidget {
  /// 创建联系人纪念日设置面板。
  const ContactEventSettingsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = _l10nOf(context);
    final AsyncValue<List<ContactEvent>> events = ref.watch(
      allContactEventsProvider,
    );

    return Column(
      key: const ValueKey<String>('contact-event-settings-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.settingsContactsImportHint,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontFamilyFallback: AppFonts.bodyFallback,
            fontSize: AppFonts.fs12_5,
            height: 1.5,
          ),
        ),
        const SizedBox(height: SpacingTokens.sm),
        events.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: SpacingTokens.lg),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (Object error, StackTrace stack) => SelectableText('$error'),
          data: (List<ContactEvent> rows) {
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: SpacingTokens.md),
                child: Text(
                  l10n.settingsContactsEmpty,
                  key: const ValueKey<String>('contact-event-empty'),
                  style: TextStyle(
                    fontFamily: AppFonts.body,
                    fontFamilyFallback: AppFonts.bodyFallback,
                    fontSize: AppFonts.fs12_5,
                  ),
                ),
              );
            }
            // 按「月 → 日 → 名字」排：一年里翻过去的顺序就是用户想核对的顺序，
            // 按 id 或导入顺序排会在每次导入后整列跳位。
            final List<ContactEvent> sorted = <ContactEvent>[...rows]
              ..sort((ContactEvent a, ContactEvent b) {
                if (a.month != b.month) {
                  return a.month.compareTo(b.month);
                }
                if (a.day != b.day) {
                  return a.day.compareTo(b.day);
                }
                return a.contactName.compareTo(b.contactName);
              });
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final ContactEvent event in sorted)
                  _ContactEventRow(event: event, l10n: l10n),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// 一行纪念日：名称 · 类型 · 日期 + 双端开关 + 提醒时刻。
///
/// 用 [ConsumerStatefulWidget] 而不是纯 `ConsumerWidget`：提醒时刻是一个可编辑
/// 输入框，需要 `TextEditingController` 与「这一行格式对不对」的局部状态。
class _ContactEventRow extends ConsumerStatefulWidget {
  const _ContactEventRow({required this.event, required this.l10n});

  final ContactEvent event;
  final AppLocalizations l10n;

  @override
  ConsumerState<_ContactEventRow> createState() => _ContactEventRowState();
}

class _ContactEventRowState extends ConsumerState<_ContactEventRow> {
  late final TextEditingController _controller;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: _formatMinute(widget.event.remindMinute),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// `1439` → `23:59`；`null` / 越界 → 空串（输入框空着 = 不提醒）。
  static String _formatMinute(int? minute) {
    if (minute == null || minute < 0 || minute > 1439) {
      return '';
    }
    final String hh = (minute ~/ 60).toString().padLeft(2, '0');
    final String mm = (minute % 60).toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final ContactEvent event = widget.event;
    final AppLocalizations l10n = widget.l10n;
    final Color ink = Theme.of(context).colorScheme.onSurface;
    final TextStyle small = TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.bodyFallback,
      fontSize: AppFonts.fs12,
      height: 1.2,
      color: ink.withValues(alpha: 0.7),
    );

    return Container(
      key: ValueKey<String>('contact-event-row-${event.id}'),
      padding: const EdgeInsets.symmetric(vertical: SpacingTokens.fine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${event.contactName}·'
                  '${l10n.contactEventTypeLabel(event.eventType)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppFonts.body,
                    fontFamilyFallback: AppFonts.bodyFallback,
                    fontSize: AppFonts.fs13,
                    height: 1.2,
                    color: ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${event.month.toString().padLeft(2, '0')}-'
                '${event.day.toString().padLeft(2, '0')}',
                style: TextStyle(
                  fontFamily: AppFonts.mono,
                  fontFamilyFallback: AppFonts.monoFallback,
                  fontSize: AppFonts.fs12,
                  height: 1.2,
                  color: ink.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: SpacingTokens.micro),
          Row(
            children: <Widget>[
              _SwitchLabel(
                switchKey: ValueKey<String>('contact-remind-pc-${event.id}'),
                label: l10n.settingsContactsRemindPc,
                value: event.notifyPc,
                onChanged: (bool value) =>
                    _saveReminder(notifyPc: value, notifyMobile: event.notifyMobile, remindMinute: event.remindMinute),
                style: small,
              ),
              const SizedBox(width: 12),
              _SwitchLabel(
                switchKey: ValueKey<String>('contact-remind-mobile-${event.id}'),
                label: l10n.settingsContactsRemindMobile,
                value: event.notifyMobile,
                onChanged: (bool value) =>
                    _saveReminder(notifyPc: event.notifyPc, notifyMobile: value, remindMinute: event.remindMinute),
                style: small,
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 66,
                height: 28,
                child: TextField(
                  key: ValueKey<String>('contact-remind-time-${event.id}'),
                  controller: _controller,
                  style: small.copyWith(
                    fontFamily: AppFonts.mono,
                    fontFamilyFallback: AppFonts.monoFallback,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'HH:mm',
                    hintStyle: small,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: SpacingTokens.fine,
                      vertical: SpacingTokens.fine,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: _onSubmitted,
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                key: ValueKey<String>('contact-remind-off-${event.id}'),
                onPressed: () {
                  _controller.clear();
                  setState(() => _invalid = false);
                  _saveReminder(
                    notifyPc: event.notifyPc,
                    notifyMobile: event.notifyMobile,
                    remindMinute: null,
                  );
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: SpacingTokens.fine),
                  visualDensity: VisualDensity.compact,
                  textStyle: small,
                  foregroundColor: ink.withValues(alpha: 0.7),
                ),
                child: Text(l10n.settingsContactsRemindOff),
              ),
            ],
          ),
          if (_invalid)
            Padding(
              padding: const EdgeInsets.only(top: SpacingTokens.micro),
              child: Text(
                l10n.settingsContactsRemindInvalid,
                key: ValueKey<String>('contact-remind-error-${event.id}'),
                style: small.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 输入框回车：合法就落库，非法只标红、**不写库**。
  ///
  /// 「超出 0..1439」被拒是硬要求：`25:00` 这种值一旦落库，排期侧会把它算成
  /// 次日凌晨 1 点，用户看到的是「提醒跑到第二天去了」，比直接报错更难查。
  void _onSubmitted(String text) {
    final String trimmed = text.trim();
    int? minute;
    if (trimmed.isNotEmpty) {
      final RegExpMatch? match = RegExp(
        r'^(\d{1,2}):(\d{2})$',
      ).firstMatch(trimmed);
      if (match == null) {
        setState(() => _invalid = true);
        return;
      }
      final int hour = int.parse(match.group(1)!);
      final int min = int.parse(match.group(2)!);
      if (hour > 23 || min > 59) {
        setState(() => _invalid = true);
        return;
      }
      minute = hour * 60 + min;
    }
    setState(() => _invalid = false);
    _saveReminder(
      notifyPc: widget.event.notifyPc,
      notifyMobile: widget.event.notifyMobile,
      remindMinute: minute,
    );
  }

  /// 写回一行提醒配置；提供器失效后以库里的值为准重画。
  Future<void> _saveReminder({
    required bool notifyPc,
    required bool notifyMobile,
    required int? remindMinute,
  }) async {
    await ref
        .read(repositoriesProvider)
        .contactEvent
        .setReminder(
          widget.event.id,
          notifyPc: notifyPc,
          notifyMobile: notifyMobile,
          remindMinute: remindMinute,
        );
    ref.invalidate(allContactEventsProvider);
  }
}

/// 「开关 + 名称」的小组合，两处（PC / 手机）共用一套间距。
class _SwitchLabel extends StatelessWidget {
  const _SwitchLabel({
    required this.switchKey,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.style,
  });

  final Key switchKey;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: 24,
          child: FittedBox(
            child: Switch(
              key: switchKey,
              value: value,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: onChanged,
            ),
          ),
        ),
        const SizedBox(width: 2),
        Text(label, style: style),
      ],
    );
  }
}

/// 取当前语言的文案表；没有 `L10nScope` 时回落中文态。
AppLocalizations _l10nOf(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<L10nScope>()?.localizations ??
    AppLocalizations.zh;
