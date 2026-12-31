import 'package:flutter/widgets.dart';

/// 共享 motion token（B135 · W1）。
///
/// 为什么单独立一份：改之前全项目**没有**共享动效档位 —— `Duration` 在 16 个
/// 文件里各写各的（见 `docs/b135-plan.md` §4.3），想统一档位就得逐处改，
/// 口径必然漂。这份是**唯一**的动效档位真源：时长只从这里取，曲线只从这里取。
///
/// 档位（取自 B135 方案书 §6.3 的建议档，并按本项目「墨纸编辑感」的克制口径定档；
/// 密度档只管间距 / 字号（`density_profile.dart`），**不管动效**，故此处不分档）：
///
/// | 档 | 时长 | 用途 |
/// |---|---|---|
/// | [fast] | 120ms | 微交互：悬停态、按下态、极小位移 |
/// | [base] | 180ms | 局部元素位移 / 淡入淡出（B135 导航指示条取这一档） |
/// | [slow] | 280ms | 大范围位移、整屏转场、跨页过场 |
///
/// 曲线：入场 / 位移一律 **ease-out**（[easeOut]）—— 起步快、收尾稳，符合
/// 「墨纸」编辑感里「不喧哗」的气质。退场曲线若将来需要，另立一档，不在
/// 控件里私写。
///
/// 降级：系统「减少动态效果」开启时，时长归零（瞬时到位），口径与
/// `widgets/marquee_line.dart` 的既有做法一致（那里读 `MediaQuery.disableAnimations`）。
class MotionTokens {
  const MotionTokens._();

  /// 快档：微交互（悬停 / 按下 / 极小位移）。
  static const Duration fast = Duration(milliseconds: 120);

  /// 基准档：局部元素位移 / 淡入淡出。
  ///
  /// B135 的导航活动指示条走这一档：一个行距的滑动在 180ms 内走完，
  /// 既看得见「滑」，又不打断视线。
  static const Duration base = Duration(milliseconds: 180);

  /// 慢档：大范围位移、整屏转场、跨页过场。
  static const Duration slow = Duration(milliseconds: 280);

  /// 入场 / 位移统一曲线（ease-out）。
  static const Curve easeOut = Curves.easeOut;

  /// 具名时长（B135 · W3）：既有真动画的**逐字同值**收编，不是新档位。
  ///
  /// 这四个时长原本在各控件里各写各的（见 `docs/b135-plan.md` 的 W3 清单）。
  /// 本批只把「值的来源」收进本真源并接上 [resolve] 降级，**不改变任何时长**
  /// ——故不映射到 [fast] / [base] / [slow]，避免档位归并带来行为漂移。

  /// 页内锚点滚动（`pages/about_page.dart` 的 `ensureVisible`）：200ms。
  static const Duration anchorScroll = Duration(milliseconds: 200);

  /// 焦点环显隐（`widgets/focus_ring.dart`）：80ms。
  static const Duration focusRing = Duration(milliseconds: 80);

  /// 闭环进度条填充（`widgets/loop_progress_ring.dart`）：500ms。
  static const Duration progressFill = Duration(milliseconds: 500);

  /// 区块卡片 hover 边框过渡（`widgets/section_card.dart`）：160ms。
  static const Duration sectionHover = Duration(milliseconds: 160);

  /// 按「系统减少动态效果」降级后的**实际时长**。
  ///
  /// 开启减少动态效果 ⇒ [Duration.zero]（瞬时到位，不做过渡）；
  /// 否则原样返回 [duration]。
  ///
  /// 口径统一放这里，是为了全项目只有一处「降级 = 时长归零」的读法
  /// （B135 · W1 落地，W3 会把其余散落的 `Duration` 也接过来）。
  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}
