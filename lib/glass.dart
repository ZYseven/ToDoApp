import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/physics.dart';

const spring = SpringDescription(mass: 1, stiffness: 410, damping: 32);
bool night(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color ink(BuildContext c) =>
    night(c) ? const Color(0xffe5f2ed) : const Color(0xff193a37);
Color accent(BuildContext c) =>
    night(c) ? const Color(0xff90e1c5) : const Color(0xff12685c);

class MaterialLevel extends InheritedWidget {
  final int level;
  const MaterialLevel({super.key, required this.level, required super.child});
  static int of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<MaterialLevel>()?.level ?? 0;
  @override
  bool updateShouldNotify(MaterialLevel old) => level != old.level;
}

final lensProgram = ui.ImageFilter.isShaderFilterSupported
    ? ui.FragmentProgram.fromAsset('assets/lens.frag')
    : null;

class Lens extends StatefulWidget {
  final Widget child;
  const Lens(this.child, {super.key});
  @override
  State<Lens> createState() => _LensState();
}

class _LensState extends State<Lens> {
  ui.FragmentShader? shader;
  @override
  void initState() {
    super.initState();
    lensProgram?.then((program) {
      if (mounted) setState(() => shader = program.fragmentShader());
    });
  }

  @override
  void dispose() {
    shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BackdropFilter(
    filter: shader == null
        ? ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5)
        : ui.ImageFilter.shader(shader!),
    child: widget.child,
  );
}

class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final bool raised;
  final Color? tint;
  const Glass({
    super.key,
    required this.child,
    this.radius = 32,
    this.raised = false,
    this.tint,
  });
  @override
  Widget build(BuildContext c) {
    final dark = night(c), level = MaterialLevel.of(c);
    final r = BorderRadius.circular(radius);
    final color =
        tint ?? (dark ? const Color(0xff263d40) : const Color(0xfff9fffc));
    final opacity = [.55, .82, .98][level];
    final inner = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              color,
              Colors.white,
              dark ? 0.05 : .2,
            )!.withValues(alpha: math.min(1, opacity + .15)),
            color.withValues(alpha: opacity),
            color.withValues(alpha: math.min(1, opacity + .12)),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.16 : .72),
          width: 1.1,
        ),
      ),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(
            color: const Color(0xff072d2b)
                .withValues(alpha: raised ? 0.16 : .07),
            blurRadius: raised ? 26 : 12,
            offset: Offset(0, raised ? 9 : 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: level == 2
            ? inner
            : level == 0 && radius == 44 && raised && lensProgram != null
            ? Lens(inner)
            : BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: level == 0 ? 6 : 13,
                  sigmaY: level == 0 ? 6 : 13,
                ),
                child: inner,
              ),
      ),
    );
  }
}

class Island extends StatefulWidget {
  final int index;
  final ValueChanged<int> select;
  const Island({super.key, required this.index, required this.select});
  @override
  State<Island> createState() => _IslandState();
}

class _IslandState extends State<Island> with TickerProviderStateMixin {
  late final slide = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  late final press = AnimationController.unbounded(vsync: this, value: 0);
  double speed = 0;
  int? pointer;
  double start = 0, origin = 0;
  bool dragging = false;
  final watch = Stopwatch();
  void go(AnimationController a, double end, [double v = 0]) =>
      a.animateWith(SpringSimulation(spring, a.value, end, v));
  @override
  void didUpdateWidget(Island old) {
    super.didUpdateWidget(old);
    if (pointer == null && old.index != widget.index)
      go(slide, widget.index.toDouble());
  }

  @override
  void dispose() {
    slide.dispose();
    press.dispose();
    super.dispose();
  }

  void up([double? x]) {
    if (pointer == null) return;
    pointer = null;
    final next = x == null
        ? widget.index
        : dragging
        ? (slide.value + speed * .05).round().clamp(0, 1)
        : (x < 88 ? 0 : 1);
    go(slide, next.toDouble(), speed);
    go(press, 0);
    if (next != widget.index) {
      HapticFeedback.selectionClick();
      widget.select(next);
    }
    speed = 0;
  }

  @override
  Widget build(BuildContext c) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (pointer != null) return;
        pointer = e.pointer;
        start = e.localPosition.dx;
        origin = slide.value;
        slide.stop();
        dragging = false;
        speed = 0;
        watch
          ..reset()
          ..start();
        go(press, 1);
        HapticFeedback.lightImpact();
      },
      onPointerMove: (e) {
        if (e.pointer != pointer) return;
        final delta = e.localPosition.dx - start;
        if (delta.abs() > 3) dragging = true;
        if (!dragging) return;
        final dt = math.max(6, watch.elapsedMilliseconds);
        watch.reset();
        speed = (speed * .54 + e.delta.dx / dt * 5.5).clamp(-4, 4);
        final x = origin + delta / 82;
        slide.value = x < 0
            ? x * .12
            : x > 1
            ? 1 + (x - 1) * .12
            : x;
      },
      onPointerUp: (e) {
        if (e.pointer == pointer) up(e.localPosition.dx);
      },
      onPointerCancel: (e) {
        if (e.pointer == pointer) up();
      },
      child: SizedBox(
        width: 176,
        height: 64,
        child: AnimatedBuilder(
          animation: Listenable.merge([slide, press]),
          builder: (c, _) {
            final p = press.value, x = slide.value.clamp(-.13, 1.13);
            final w = 82 + 13 * p + speed.abs() * 2 * p;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned.fill(
                  child: Glass(raised: true, child: SizedBox.expand()),
                ),
                Positioned(
                  left: 47 + 82 * x - w / 2,
                  top: 5 - 8 * p,
                  width: w,
                  height: 54 + 16 * p,
                  child: CustomPaint(
                    foregroundPainter: _Rim(p),
                    child: Glass(
                      radius: 44,
                      raised: p > .1,
                      tint: night(c)
                          ? const Color(0xff43776e)
                          : const Color(0xffafe3d1),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                for (int i = 0; i < 2; i++)
                  Positioned(
                    left: 6 + i * 82,
                    top: 0,
                    width: 82,
                    height: 64,
                    child: Semantics(
                      button: true,
                      selected: i == widget.index,
                      onTap: () {
                        widget.select(i);
                      },
                      child: Builder(
                        builder: (c) {
                          final v = (1 - (x - i).abs()).clamp(0.0, 1.0);
                          final color = Color.lerp(
                            ink(c).withValues(alpha: .63),
                            accent(c),
                            v,
                          )!;
                          return Transform.scale(
                            scale: 1 + .115 * p * v,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  i == 0
                                      ? Icons.checklist_rounded
                                      : Icons.calendar_month_outlined,
                                  color: color,
                                  size: 23,
                                ),
                                Text(
                                  i == 0 ? '待办' : '日历',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _Rim extends CustomPainter {
  final double amount;
  _Rim(this.amount);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    final colors = [
      Colors.white,
      Colors.cyanAccent,
      Colors.deepOrangeAccent,
      Colors.white,
      Colors.transparent,
      Colors.white,
      Colors.amberAccent,
      Colors.lightBlueAccent,
      Colors.white,
    ];
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 + amount
      ..shader = SweepGradient(
        colors: colors
            .map(
              (e) =>
                  e.withValues(alpha: e.a * (.08 + .65 * amount).clamp(0, 1)),
            )
            .toList(),
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(48)),
      brush,
    );
  }

  @override
  bool shouldRepaint(_Rim old) => amount != old.amount;
}

class Landscape extends CustomPainter {
  final bool dark;
  Landscape(this.dark);
  @override
  void paint(Canvas c, Size s) {
    final rect = Offset.zero & s;
    c.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [
                  const Color(0xff152e32),
                  const Color(0xff101d24),
                  const Color(0xff15292c),
                ]
              : [
                  const Color(0xffdeeee9),
                  const Color(0xfff8f7f0),
                  const Color(0xffebf3ef),
                ],
        ).createShader(rect),
    );
    final sun = Offset(s.width * .78, 112);
    c.drawCircle(
      sun,
      88,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xffffca91).withValues(alpha: dark ? 0.18 : .55),
            const Color(0x00ffdcb3),
          ],
        ).createShader(Rect.fromCircle(center: sun, radius: 88)),
    );
    c.drawCircle(
      sun,
      22,
      Paint()..color = Color(dark ? 0xffedcb98 : 0xffffe7b9),
    );
    for (int i = 0; i < 4; i++) {
      final path = Path()..moveTo(0, 230);
      for (double x = 0; x <= s.width + 2; x += 2) {
        final t = x / s.width;
        final y =
            174 +
            17 * i +
            math.sin(t * 6 + i * 1.3) * 18 +
            math.sin(t * 15 - i * 2) * 6 +
            math.cos(t * 43 + i) * 1.3 -
            24 * t;
        path.lineTo(x, y);
      }
      path
        ..lineTo(s.width, 315)
        ..lineTo(0, 315)
        ..close();
      c.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(dark ? 0xff72c9ba : 0xff388c7b)
                  .withValues(alpha: .13 + .034 * i),
              const Color(0x00388c7b),
            ],
          ).createShader(const Rect.fromLTWH(0, 130, 1, 155)),
      );
    }
  }

  @override
  bool shouldRepaint(Landscape old) => dark != old.dark;
}
