import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../../application/task_controller.dart';
import '../../../core/time_summary.dart';
import '../../../design_system/glass.dart';
import '../../../design_system/typography.dart';
import '../../../infrastructure/db/app_database.dart';

/// 流体勾选环。点击后进入 350ms 水墨延迟消融缓冲，期间可再次点击反悔。
class CheckRing extends StatelessWidget {
  const CheckRing({
    super.key,
    required this.checked,
    required this.pending,
    required this.accent,
    required this.onTap,
    this.size = 22,
  });

  final bool checked;
  final bool pending;
  final Color accent;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final ringColor = scheme.onSurface.withValues(alpha: 0.26);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: size + 12,
        height: size + 12,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (checked || pending) ? accent : const Color(0x00000000),
              border: Border.all(
                color: (checked || pending) ? accent : ringColor,
                width: 1.6,
              ),
            ),
            child: (checked || pending)
                ? Center(
                    child: CustomPaint(
                      size: Size(size * 0.5, size * 0.5),
                      painter: _CheckPainter(color: scheme.onPrimary),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// 单条待办卡片。严控三元素：勾选环 / 正文 / 等宽数字时间摘要。
class TaskTile extends ConsumerWidget {
  const TaskTile({
    super.key,
    required this.row,
    this.showTime = true,
    this.onTap,
  });

  final TaskRow row;

  /// 「即将提醒」分组显示时间摘要；「未解决事项」分组不显示。
  final bool showTime;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ColorScheme.of(context);
    final pending = ref.watch(
      taskControllerProvider.select((s) => s.isPending(row.id)),
    );
    final done = row.status == 1;

    final summary = showTime
        ? TimeSummary.fromNextTrigger(row.nextTriggerAt)
        : '';
    final overdue = showTime && TimeSummary.isOverdue(row.nextTriggerAt);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
        child: Row(
          children: <Widget>[
            CheckRing(
              checked: done,
              pending: pending,
              accent: scheme.primary,
              onTap: () =>
                  ref.read(taskControllerProvider.notifier).toggleWithBuffer(
                        row.id,
                      ),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                row.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.sans(
                  color: done
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                  size: 15,
                ).copyWith(
                  decoration: done ? TextDecoration.lineThrough : null,
                  decorationColor: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (summary.isNotEmpty) ...<Widget>[
              const SizedBox(width: AppSpace.sm),
              Text(
                summary,
                style: AppTypography.tabular(
                  color: overdue ? scheme.primary : scheme.onSurfaceVariant,
                  size: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(size.width * 0.14, size.height * 0.52)
      ..lineTo(size.width * 0.40, size.height * 0.78)
      ..lineTo(size.width * 0.86, size.height * 0.24);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) => oldDelegate.color != color;
}

/// 分组小标题。
class SectionLabel extends StatelessWidget {  const SectionLabel({super.key, required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 12,
            ).copyWith(letterSpacing: 0.6),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 「即将提醒」分组的内容卡片（半透明实底，不做折射）。
class TaskGroupCard extends StatelessWidget {
  const TaskGroupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final divider = scheme.onSurface.withValues(alpha: 0.07);

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 38),
            child: Container(height: 1, color: divider),
          ),
        );
      }
    }

    return PlainSurface(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
      child: Column(children: rows),
    );
  }
}
