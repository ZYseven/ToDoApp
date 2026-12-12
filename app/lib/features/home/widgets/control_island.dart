import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../../application/core_providers.dart';
import '../../../design_system/glass.dart';
import '../../../design_system/typography.dart';

/// 底部操控岛：左侧「待办 / 日历概览」切换，右侧独立 + 号液态玻璃胶囊。
///
/// 移动端沉底至拇指热区；桌面端位于列表底部。
class ControlIsland extends ConsumerWidget {
  const ControlIsland({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
    required this.onCompose,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);

    return Row(
      children: <Widget>[
        GlassSurface(
          tier: settings.glass,
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _Segment(
                label: '待办',
                selected: selectedIndex == 0,
                onTap: () => onChanged(0),
              ),
              _Segment(
                label: '日历',
                selected: selectedIndex == 1,
                onTap: () => onChanged(1),
              ),
            ],
          ),
        ),
        const Spacer(),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onCompose,
          child: GlassSurface(
            tier: settings.glass,
            padding: const EdgeInsets.all(15),
            child: CustomPaint(
              size: const Size(20, 20),
              painter: _PlusPainter(color: ColorScheme.of(context).primary),
            ),
          ),
        ),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final dark = scheme.brightness == Brightness.dark;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? (dark ? const Color(0x29FFFFFF) : const Color(0xF2FFFFFF))
              : const Color(0x00000000),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: AppTypography.sans(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            size: 13,
            weight: selected ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _PlusPainter extends CustomPainter {
  const _PlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.42;
    canvas.drawLine(Offset(cx, cy - r), Offset(cx, cy + r), paint);
    canvas.drawLine(Offset(cx - r, cy), Offset(cx + r, cy), paint);
  }

  @override
  bool shouldRepaint(_PlusPainter oldDelegate) => oldDelegate.color != color;
}
