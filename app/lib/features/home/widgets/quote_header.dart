import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../../application/core_providers.dart';
import '../../../application/quote_controller.dart';
import '../../../application/task_controller.dart';
import '../../../design_system/glass.dart';
import '../../../design_system/typography.dart';
import '../../../infrastructure/db/app_database.dart';

/// 顶部呼吸区：日期、每日一句（衬线体）与出处，右上角悬浮同步胶囊。
class QuoteHeader extends ConsumerWidget {
  const QuoteHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ColorScheme.of(context);
    final quote = ref.watch(dailyQuoteProvider).value;
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _dateLabel(now),
                    style: AppTypography.sans(
                      color: scheme.onSurfaceVariant,
                      size: 12,
                    ).copyWith(letterSpacing: 0.8),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Text(
                    quote?.content ?? '……',
                    style: AppTypography.serif(
                      color: scheme.onSurface,
                      size: 20,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          quote == null ? '' : '—— ${_attribution(quote)}',
                          style: AppTypography.sans(
                            color: scheme.onSurfaceVariant,
                            size: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      _TextAction(
                        label: '换一句',
                        onTap: () =>
                            ref.read(quoteOffsetProvider.notifier).next(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.md),
            const SyncCapsule(),
          ],
        ),
      ],
    );
  }

  static String _attribution(DailyQuoteRow quote) {
    final parts = <String>[
      if (quote.author.isNotEmpty) quote.author,
      if (quote.source.isNotEmpty) '《${quote.source}》',
    ];
    return parts.isEmpty ? '佚名' : parts.join(' ');
  }

  static String _dateLabel(DateTime date) {
    const weekdays = <String>['一', '二', '三', '四', '五', '六', '日'];
    return '${date.month} 月 ${date.day} 日 · 周${weekdays[date.weekday - 1]}';
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
        child: Text(
          label,
          style: AppTypography.sans(color: scheme.primary, size: 12),
        ),
      ),
    );
  }
}

/// 右上角液态玻璃同步胶囊。
///
/// 常态显示「已同步 / 仅本地 / 待同步 N 项」；轻点触发同步并弹性延展流光，
/// 不弹遮挡式 Toast。
class SyncCapsule extends ConsumerStatefulWidget {
  const SyncCapsule({super.key});

  @override
  ConsumerState<SyncCapsule> createState() => _SyncCapsuleState();
}

class _SyncCapsuleState extends ConsumerState<SyncCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appearanceProvider);
    final scheme = ColorScheme.of(context);
    final dirty = ref.watch(dirtyCountProvider).value ?? 0;

    final label = dirty > 0 ? '待同步 $dirty' : '已同步';
    final dotColor = dirty > 0 ? scheme.primary : scheme.onSurfaceVariant;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _controller.forward(from: 0);
        // 同步编排器在 M4 接入；此处先给出可打断的弹性延展反馈。
      },
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          final stretch = 1 + 0.08 * (1 - (2 * t - 1).abs());
          return Transform.scale(
            scale: stretch,
            alignment: Alignment.centerRight,
            child: child,
          );
        },
        child: GlassSurface(
          tier: settings.glass,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: 7,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTypography.sans(
                  color: scheme.onSurface,
                  size: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
