import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'appearance.dart';

/// 液态玻璃表面。玻璃材质只给顶层悬浮控件使用，
/// 列表项一律走 [PlainSurface]，以保证滚动帧率。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    required this.tier,
    this.borderRadius,
    this.padding,
    this.shadows = const <BoxShadow>[],
  });

  final Widget child;
  final GlassTier tier;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow> shadows;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(999);
    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    if (tier == GlassTier.powerSaver) {
      return _SolidSurface(radius: radius, child: content);
    }

    final scheme = ColorScheme.of(context);
    final style = switch (tier) {
      GlassTier.clear => LiquidGlassStyle.regular(scheme),
      GlassTier.tinted => LiquidGlassStyle.pill(scheme),
      GlassTier.powerSaver => LiquidGlassStyle.pill(scheme),
    };

    return LiquidGlass(
      style: style,
      borderRadius: radius,
      shadows: shadows,
      child: content,
    );
  }
}

/// 非玻璃的内容卡片表面：半透明实底，不做折射。
class PlainSurface extends StatelessWidget {
  const PlainSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding,
    this.elevated = false,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final dark = scheme.brightness == Brightness.dark;
    final radius = borderRadius ?? BorderRadius.circular(18);

    final fill = dark
        ? const Color(0x12FFFFFF)
        : (elevated ? const Color(0xF2FFFFFF) : const Color(0xA8FFFFFF));
    final border = dark ? const Color(0x1FFFFFFF) : const Color(0xF2FFFFFF);

    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: border, width: 1),
      ),
      padding: padding,
      child: child,
    );
  }
}

/// 省电档下的实底表面。
class _SolidSurface extends StatelessWidget {
  const _SolidSurface({required this.radius, required this.child});

  final BorderRadius radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF141414) : const Color(0xFFFFFFFF),
        borderRadius: radius,
        border: Border.all(
          color: dark ? const Color(0x1FFFFFFF) : const Color(0x1A16181D),
          width: 1,
        ),
      ),
      child: child,
    );
  }
}

/// 背景层：画布 + 强调色色带。省电档不绘制色带。
class LiquidCanvas extends StatelessWidget {
  const LiquidCanvas({
    super.key,
    required this.child,
    required this.accent,
    required this.tier,
  });

  final Widget child;
  final AccentPreset accent;
  final GlassTier tier;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final brightness = scheme.brightness;
    final canvas = brightness == Brightness.dark
        ? const Color(0xFF000000)
        : const Color(0xFFF1F3F7);

    if (tier == GlassTier.powerSaver) {
      return ColoredBox(color: canvas, child: child);
    }

    final color = accent.of(brightness);
    final alpha = brightness == Brightness.dark ? 0.22 : 0.40;

    return Stack(
      children: <Widget>[
        Positioned.fill(child: ColoredBox(color: canvas)),
        Positioned(
          left: -90,
          top: -70,
          width: 340,
          height: 340,
          child: _Band(color: color, alpha: alpha),
        ),
        Positioned(
          right: -110,
          bottom: 80,
          width: 360,
          height: 360,
          child: _Band(color: color, alpha: alpha * 0.5),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}

class _Band extends StatelessWidget {
  const _Band({required this.color, required this.alpha});

  final Color color;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
          stops: const <double>[0, 0.68],
        ),
      ),
    );
  }
}
