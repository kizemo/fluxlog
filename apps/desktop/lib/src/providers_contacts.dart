/// 节日开关与联系人纪念日的 provider。
///
/// 单独成文件而不是塞进 `providers.dart`：后者是 B93 立起来的护栏文件
/// （R1），B94 只允许**读**它导出的既有 provider。新 provider 放这里，
/// 靠只读引用 `repositoriesProvider` 接上仓储，护栏文件一个字都不用动。
library;

import 'package:core_domain/core_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// 被用户关掉的节日 key。
///
/// 语义是「**没有行 = 启用**」（见 `FestivalPref` 的文档）：空集合就等于
/// 25 条默认全开，所以 UI 判断一条节日要不要显示时，只需要问
/// `disabled.contains(key)`，不必先判断「有没有配置过」。
final festivalPrefsProvider = FutureProvider<Set<String>>((ref) async {
  return ref.watch(repositoriesProvider).festivalPref.disabledKeys();
});

/// 某个**月**的联系人纪念日原始行，键是 1..12 的月号（B2 契约）。
///
/// 只按「月」取、不按年取：纪念日是年年重复的，`listForMonth` 返回的已经
/// 含各年份的行。日历页按当前视图月份 watch，切月时 `family` 自然换缓存条目。
final contactEventsProvider =
    FutureProvider.family<List<ContactEvent>, int>((ref, month) async {
      return ref.watch(repositoriesProvider).contactEvent.listForMonth(month);
    });

/// 全部联系人纪念日（设置页列表用，不分月）。
///
/// 与 [contactEventsProvider] 分开：日历页只要当月那几十条，设置页要跨月全量
/// 列出来。合成一个 family 会让设置页为了拿全量而逐个 12 个月去 watch。
final allContactEventsProvider = FutureProvider<List<ContactEvent>>((ref) async {
  return ref.watch(repositoriesProvider).contactEvent.listAll();
});

/// 从 `yyyy-MM` / `yyyyMM` 里取出 1..12 的月号；取不到返回 null。
///
/// 日历页的 `_month` 是 `yyyy-MM` 形状，provider 的键要 int，中间靠这个
/// 解析；面板与测试也用同一套，避免在「带不带横杠」这种小事上分叉。
int? monthOfKey(String key) {
  final String text = key.replaceAll('-', '').trim();
  if (text.length != 6) {
    return null;
  }
  final int? month = int.tryParse(text.substring(4));
  if (month == null || month < 1 || month > 12) {
    return null;
  }
  return month;
}
