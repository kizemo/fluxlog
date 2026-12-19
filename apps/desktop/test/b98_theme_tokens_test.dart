import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluxlog/src/theme/contrast.dart';
import 'package:fluxlog/src/theme/density_profile.dart';
import 'package:fluxlog/src/theme/theme_tokens.dart';

/// B98 · W1：日历语义底色 + 今日环 + 密度间距的取值与对比度判据。
///
/// B98 的判据（沿用）：
///
///   * `calendarCellFill` 对 `paper` ∈ [1.01, 1.12]；
///   * `ink` / `ink2` / `meta` / `faint` 落在 `calendarCellFill` 上 ≥ 4.5:1；
///   * `calendarTodayFill` 与 `calendarCellFill` 对 `paper` 的对比度差 ≥ 0.03；
///   * `ink` 落在 `calendarTodayFill` 上 ≥ 4.5:1；
///   * `calendarTodayRing` 对 `calendarTodayFill` 与 `calendarCellFill` 各 ≥ 3:1。
///
/// B99 续写（`docs/b99-dispatch-w1-theme-tokens.md` §2.3 的 A–K）：
///
///   * C：浅色档 `calendarTodayRing` 对 `paper` ≤ 3.6:1 —— 描边不许再是
///     「深色边框」（深色档的描边是**亮线**、与纸面对比本来就高，
///     这条判据按派工书原文只管浅色档）；
///   * D：`calendarTodayBadge` 对 `paper` ≥ 4.5:1（角标反白字可读）；
///   * E：`calendarTodayBadge` ≠ `calendarTodayRing`；
///   * F：`calendarTodayRing` ≠ `ink` 且 ≠ `ink2`；
///   * K：`calendarWeekHeaderGap` 三档 = 12 / 16 / 20 且严格递增（B100）；
///   * L：`calendarWeekHeaderLineGap` 三档 = 6 / 8 / 10 且严格递增（B100）。
///
/// 用例名与 `reason:` 一律用 ASCII：红 / 绿样本日志（`reports\b98\b99-*-w1.txt`）
/// 按派工书要求落成 ASCII，中文名会被打成 '?'，日志就读不出失败原因了。
String _hex(Color c) {
  final String r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
  final String g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
  final String b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${r.toUpperCase()}${g.toUpperCase()}${b.toUpperCase()}';
}

int _r(Color c) => (c.r * 255).round();
int _g(Color c) => (c.g * 255).round();
int _b(Color c) => (c.b * 255).round();

void main() {
  final List<(String, ThemeTokens)> variants = <(String, ThemeTokens)>[
    ('light-ink', ThemeTokens.light),
    ('light-green', ThemeTokens.lightFor(AppAccent.green)),
    ('light-blue', ThemeTokens.lightFor(AppAccent.blue)),
    ('dark-ink', ThemeTokens.dark),
    ('dark-green', ThemeTokens.darkFor(AppAccent.green)),
    ('dark-blue', ThemeTokens.darkFor(AppAccent.blue)),
  ];

  test('b98 cell/today/ring/badge values are pinned per palette variant', () {
    const Map<String, (String, String, String, String)> expected =
        <String, (String, String, String, String)>{
      'light-ink': ('#F9F5F3', '#F0EFE8', '#8F8474', '#75695B'),
      'light-green': ('#F6FAF2', '#F1F2EB', '#808A76', '#656F5B'),
      'light-blue': ('#F4F7FD', '#EDF1F6', '#7C8899', '#616D81'),
      'dark-ink': ('#1D1917', '#211D18', '#7C7468', '#A8A093'),
      'dark-green': ('#181E14', '#1C2216', '#757C6E', '#9EA494'),
      'dark-blue': ('#17191D', '#1A1D21', '#737C87', '#96A0AC'),
    };
    for (final (String name, ThemeTokens t) in variants) {
      final (String cell, String today, String ring, String badge) =
          expected[name]!;
      expect(_hex(t.calendarCellFill), cell, reason: '$name calendarCellFill');
      expect(_hex(t.calendarTodayFill), today, reason: '$name calendarTodayFill');
      expect(_hex(t.calendarTodayRing), ring, reason: '$name calendarTodayRing');
      expect(
        _hex(t.calendarTodayBadge),
        badge,
        reason: '$name calendarTodayBadge',
      );
    }
  });

  test('b98 calendarCellFill vs paper contrast stays within [1.01, 1.12]', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double cr = contrastRatio(t.calendarCellFill, t.paper);
      expect(cr, greaterThanOrEqualTo(1.01), reason: '$name cell/paper=$cr');
      expect(cr, lessThanOrEqualTo(1.12), reason: '$name cell/paper=$cr');
    }
  });

  test('b98 ink/ink2/meta/faint on calendarCellFill are all >= 4.5:1', () {
    for (final (String name, ThemeTokens t) in variants) {
      for (final (String label, Color fg) in <(String, Color)>[
        ('ink', t.ink),
        ('ink2', t.ink2),
        ('meta', t.meta),
        ('faint', t.faint),
      ]) {
        final double cr = contrastRatio(fg, t.calendarCellFill);
        expect(
          cr,
          greaterThanOrEqualTo(4.5),
          reason: '$name $label on cell=$cr',
        );
      }
    }
  });

  test('b98 today fill is one step stronger than cell, weaker than wash1', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double cell = contrastRatio(t.calendarCellFill, t.paper);
      final double today = contrastRatio(t.calendarTodayFill, t.paper);
      final double wash1 = contrastRatio(t.calendarWash1, t.paper);
      expect(today, greaterThan(cell), reason: '$name today=$today cell=$cell');
      expect(
        today - cell,
        greaterThanOrEqualTo(0.03),
        reason: '$name gap=${today - cell}',
      );
      expect(
        today,
        lessThanOrEqualTo(wash1),
        reason: '$name today=$today wash1=$wash1',
      );
    }
  });

  test('b98 ink on calendarTodayFill is >= 4.5:1', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double cr = contrastRatio(t.ink, t.calendarTodayFill);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '$name ink on today=$cr');
    }
  });

  test('b98 calendarTodayRing is >= 3:1 against today fill and cell fill', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double onToday =
          contrastRatio(t.calendarTodayRing, t.calendarTodayFill);
      final double onCell = contrastRatio(t.calendarTodayRing, t.calendarCellFill);
      expect(
        onToday,
        greaterThanOrEqualTo(3.0),
        reason: '$name ring/today=$onToday',
      );
      expect(
        onCell,
        greaterThanOrEqualTo(3.0),
        reason: '$name ring/cell=$onCell',
      );
    }
  });

  test('b98 calendarTodayRing is a softened ink2, never raw ink', () {
    for (final (String name, ThemeTokens t) in variants) {
      expect(t.calendarTodayRing, isNot(t.ink), reason: '$name ring != ink');
      expect(t.calendarTodayRing, isNot(t.ink2), reason: '$name ring != ink2');
      final double ring = contrastRatio(t.calendarTodayRing, t.calendarTodayFill);
      final double ink = contrastRatio(t.ink, t.calendarTodayFill);
      final double ink2 = contrastRatio(t.ink2, t.calendarTodayFill);
      expect(ring, lessThan(ink), reason: '$name ring=$ring ink=$ink');
      expect(ring, lessThan(ink2), reason: '$name ring=$ring ink2=$ink2');
    }
  });

  test('b98 new tokens never reuse the ochre accent colours', () {
    for (final (String name, ThemeTokens t) in variants) {
      for (final Color c in <Color>[
        t.calendarCellFill,
        t.calendarTodayFill,
        t.calendarTodayRing,
        t.calendarTodayBadge,
      ]) {
        expect(c, isNot(t.accent), reason: '$name must not reuse accent');
        expect(c, isNot(t.accentInk), reason: '$name must not reuse accentInk');
      }
    }
  });

  test('b98 new tokens keep their own palette hue', () {
    for (final (String name, ThemeTokens t) in variants) {
      for (final Color c in <Color>[
        t.calendarCellFill,
        t.calendarTodayFill,
        t.calendarTodayRing,
        t.calendarTodayBadge,
      ]) {
        if (name.contains('green')) {
          expect(_g(c), greaterThanOrEqualTo(_r(c)), reason: '$name hue $c');
          expect(_g(c), greaterThanOrEqualTo(_b(c)), reason: '$name hue $c');
        } else if (name.contains('blue')) {
          expect(_b(c), greaterThanOrEqualTo(_r(c)), reason: '$name hue $c');
          expect(_b(c), greaterThanOrEqualTo(_g(c)), reason: '$name hue $c');
        } else {
          expect(_r(c), greaterThanOrEqualTo(_g(c)), reason: '$name hue $c');
          expect(_r(c), greaterThanOrEqualTo(_b(c)), reason: '$name hue $c');
        }
      }
    }
  });

  test('b98 copyWith overrides each new token independently', () {
    const Color probe = Color(0xFF123456);
    final ThemeTokens a = ThemeTokens.light.copyWith(calendarCellFill: probe);
    expect(a.calendarCellFill, probe);
    expect(a.calendarTodayFill, ThemeTokens.light.calendarTodayFill);
    expect(a.calendarTodayRing, ThemeTokens.light.calendarTodayRing);
    expect(a.calendarTodayBadge, ThemeTokens.light.calendarTodayBadge);

    final ThemeTokens b = ThemeTokens.light.copyWith(calendarTodayFill: probe);
    expect(b.calendarTodayFill, probe);
    expect(b.calendarCellFill, ThemeTokens.light.calendarCellFill);
    expect(b.calendarTodayRing, ThemeTokens.light.calendarTodayRing);
    expect(b.calendarTodayBadge, ThemeTokens.light.calendarTodayBadge);

    final ThemeTokens c = ThemeTokens.light.copyWith(calendarTodayRing: probe);
    expect(c.calendarTodayRing, probe);
    expect(c.calendarCellFill, ThemeTokens.light.calendarCellFill);
    expect(c.calendarTodayFill, ThemeTokens.light.calendarTodayFill);
    expect(c.calendarTodayBadge, ThemeTokens.light.calendarTodayBadge);
  });

  test('b98 lerp interpolates the three new tokens (no silent drop)', () {
    final ThemeTokens mid = ThemeTokens.light.lerp(ThemeTokens.dark, 0.5);
    expect(mid.calendarCellFill, isNot(ThemeTokens.light.calendarCellFill));
    expect(mid.calendarTodayFill, isNot(ThemeTokens.light.calendarTodayFill));
    expect(mid.calendarTodayRing, isNot(ThemeTokens.light.calendarTodayRing));
    expect(mid.calendarCellFill, isNot(ThemeTokens.dark.calendarCellFill));
    expect(mid.calendarTodayFill, isNot(ThemeTokens.dark.calendarTodayFill));
    expect(mid.calendarTodayRing, isNot(ThemeTokens.dark.calendarTodayRing));
  });

  test('b98 lerp interpolates calendarTodayBadge (no silent drop)', () {
    final ThemeTokens mid = ThemeTokens.light.lerp(ThemeTokens.dark, 0.5);
    expect(mid.calendarTodayBadge, isNot(ThemeTokens.light.calendarTodayBadge));
    expect(mid.calendarTodayBadge, isNot(ThemeTokens.dark.calendarTodayBadge));
  });

  // ---------------------------------------------------------- B99 判据 C ----
  // 浅色档的今日描边不许再回到「深色边框」：对纸面 ≤ 3.6:1。
  // 深色档的描边是**亮线**（深底上的浅描边），对纸面对比本来就高，
  // 这条「不许太深」的判据按派工书原文只管浅色档。
  test('b98 light calendarTodayRing vs paper stays <= 3.6:1 (no dark border)', () {
    int checked = 0;
    for (final (String name, ThemeTokens t) in variants) {
      if (!name.startsWith('light')) {
        continue;
      }
      checked++;
      final double cr = contrastRatio(t.calendarTodayRing, t.paper);
      expect(cr, lessThanOrEqualTo(3.6), reason: '$name ring/paper=$cr');
    }
    expect(checked, 3, reason: 'light palettes checked=$checked');
  });

  // ---------------------------------------------------------- B99 判据 D ----
  // 角标是字载体：底色对纸面 ≥ 4.5:1（反白「今」/「Today」可读）。
  test('b98 calendarTodayBadge vs paper is >= 4.5:1 (badge text)', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double cr = contrastRatio(t.calendarTodayBadge, t.paper);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '$name badge/paper=$cr');
    }
  });

  test('b98 calendarTodayBadge vs today fill is >= 4.5:1 (badge in situ)', () {
    for (final (String name, ThemeTokens t) in variants) {
      final double cr = contrastRatio(t.calendarTodayBadge, t.calendarTodayFill);
      expect(cr, greaterThanOrEqualTo(4.5), reason: '$name badge/today=$cr');
    }
  });

  // ---------------------------------------------------------- B99 判据 E ----
  test('b98 calendarTodayBadge differs from calendarTodayRing', () {
    for (final (String name, ThemeTokens t) in variants) {
      expect(
        t.calendarTodayBadge,
        isNot(t.calendarTodayRing),
        reason: '$name badge != ring',
      );
    }
  });

  // ---------------------------------------------------------- B99 判据 F ----
  test('b98 calendarTodayRing never equals ink or ink2', () {
    for (final (String name, ThemeTokens t) in variants) {
      expect(t.calendarTodayRing, isNot(t.ink), reason: '$name ring != ink');
      expect(t.calendarTodayRing, isNot(t.ink2), reason: '$name ring != ink2');
    }
  });

  // ---------------------------------------------------------- B99 判据 K ----
  test('b98 density calendarWeekHeaderGap is 12 / 16 / 20 and strictly rising', () {
    expect(DensityProfile.compact.calendarWeekHeaderGap, 12);
    expect(DensityProfile.comfortable.calendarWeekHeaderGap, 16);
    expect(DensityProfile.roomy.calendarWeekHeaderGap, 20);
    expect(
      DensityProfile.compact.calendarWeekHeaderGap,
      lessThan(DensityProfile.comfortable.calendarWeekHeaderGap),
    );
    expect(
      DensityProfile.comfortable.calendarWeekHeaderGap,
      lessThan(DensityProfile.roomy.calendarWeekHeaderGap),
    );
  });

  // ---------------------------------------------------------- B100 判据 L ----
  test('b100 density calendarWeekHeaderLineGap is 6 / 8 / 10 and strictly rising', () {
    expect(DensityProfile.compact.calendarWeekHeaderLineGap, 6);
    expect(DensityProfile.comfortable.calendarWeekHeaderLineGap, 8);
    expect(DensityProfile.roomy.calendarWeekHeaderLineGap, 10);
    expect(
      DensityProfile.compact.calendarWeekHeaderLineGap,
      lessThan(DensityProfile.comfortable.calendarWeekHeaderLineGap),
    );
    expect(
      DensityProfile.comfortable.calendarWeekHeaderLineGap,
      lessThan(DensityProfile.roomy.calendarWeekHeaderLineGap),
    );
  });
}
