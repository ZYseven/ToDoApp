import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'appearance.dart';

/// 主题构建：把「外观模式 × 色彩预设」映射为 prism_ui 的 [ThemeData]。
///
/// 深色模式的画布强制为纯黑 #000000，不使用配色算法生成的深蓝灰表面；
/// 玻璃用低透明度白叠 + 细亮边，背景色带透明度压到 26% 以下。
class AppTheme {
  const AppTheme._();

  /// 浅色画布。
  static const Color lightCanvas = Color(0xFFF1F3F7);

  /// 深色画布：纯黑。
  static const Color darkCanvas = Color(0xFF000000);

  /// 浅色正文。
  static const Color lightOnSurface = Color(0xFF16181D);

  /// 深色正文。
  static const Color darkOnSurface = Color(0xFFEBEBEB);

  static ThemeData build({
    required AccentPreset accent,
    required Brightness brightness,
  }) {
    final seed = accent.of(brightness);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      style: ColorStyle.vivid,
    );

    if (brightness == Brightness.dark) {
      return ThemeData(
        colorScheme: scheme.copyWith(
          surface: darkCanvas,
          surfaceDim: darkCanvas,
          surfaceBright: const Color(0xFF121212),
          surfaceContainerLowest: darkCanvas,
          surfaceContainerLow: const Color(0xFF0A0A0A),
          surfaceContainer: const Color(0xFF0F0F0F),
          surfaceContainerHigh: const Color(0xFF161616),
          surfaceContainerHighest: const Color(0xFF1E1E1E),
          onSurface: darkOnSurface,
          onSurfaceVariant: const Color(0x99EBEBEB),
          outline: const Color(0x33FFFFFF),
          outlineVariant: const Color(0x1FFFFFFF),
          primary: seed,
          onPrimary: const Color(0xFF000000),
        ),
        scaffoldBackgroundColor: darkCanvas,
      );
    }

    return ThemeData(
      colorScheme: scheme.copyWith(
        surface: lightCanvas,
        surfaceContainer: lightCanvas,
        surfaceContainerLow: const Color(0xFFF7F8FB),
        surfaceContainerLowest: const Color(0xFFFFFFFF),
        surfaceContainerHigh: const Color(0xFFFFFFFF),
        surfaceContainerHighest: const Color(0xFFFFFFFF),
        surfaceBright: const Color(0xFFFFFFFF),
        onSurface: lightOnSurface,
        onSurfaceVariant: const Color(0x9916181D),
        outline: const Color(0x1A16181D),
        outlineVariant: const Color(0x0F16181D),
        primary: seed,
        onPrimary: const Color(0xFFFFFFFF),
      ),
      scaffoldBackgroundColor: lightCanvas,
    );
  }

  /// 背景色带的强调色透明度：浅色 40%，深色压到 24% 以下，避免整屏泛色。
  static double bandAlpha(Brightness brightness) =>
      brightness == Brightness.dark ? 0.22 : 0.40;

  /// 玻璃三档对应的全局玻璃质量。省电档返回 null，即完全不绘制玻璃。
  static LiquidGlassQuality? glassQuality(GlassTier tier) => switch (tier) {
        GlassTier.clear => LiquidGlassQuality.ultra,
        GlassTier.tinted => LiquidGlassQuality.standard,
        GlassTier.powerSaver => null,
      };
}
