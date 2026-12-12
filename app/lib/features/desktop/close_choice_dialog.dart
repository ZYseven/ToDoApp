import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../application/core_providers.dart';
import '../../design_system/glass.dart';
import '../../design_system/typography.dart';

/// 关闭按钮的选择结果。
enum CloseChoice {
  /// 最小化到后台：进程驻留，到点照常提醒。
  minimize,

  /// 退出应用：进程归零，到点不再提醒。
  quit,
}

/// 关闭确认弹窗。
Future<CloseChoice?> showCloseChoiceDialog(BuildContext context) {
  return showFloatingDialog<CloseChoice>(
    context: context,
    child: const _CloseChoiceDialog(),
  );
}

class _CloseChoiceDialog extends ConsumerWidget {
  const _CloseChoiceDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appearanceProvider);
    final scheme = ColorScheme.of(context);
    final onSurface = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: GlassSurface(
            tier: settings.glass,
            borderRadius: BorderRadius.circular(AppSpace.radiusSheet),
            padding: const EdgeInsets.all(AppSpace.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '关闭轻待办',
                  style: AppTypography.sans(
                    color: onSurface,
                    size: 17,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Text(
                  '最小化会继续在后台驻留并按时提醒；'
                  '退出后进程完全结束，到点不再提醒。',
                  style: AppTypography.sans(color: muted, size: 13, height: 1.6),
                ),
                const SizedBox(height: AppSpace.xl),
                _ChoiceButton(
                  label: '最小化到后台',
                  primary: true,
                  onTap: () => Navigator.of(context).pop(CloseChoice.minimize),
                ),
                const SizedBox(height: AppSpace.sm),
                _ChoiceButton(
                  label: '退出应用',
                  primary: false,
                  onTap: () => Navigator.of(context).pop(CloseChoice.quit),
                ),
                const SizedBox(height: AppSpace.sm),
                _ChoiceButton(
                  label: '取消',
                  primary: false,
                  subtle: true,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.primary,
    required this.onTap,
    this.subtle = false,
  });

  final String label;
  final bool primary;
  final bool subtle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final accent = scheme.primary;

    final Color background;
    final Color foreground;
    if (primary) {
      background = accent;
      foreground = scheme.onPrimary;
    } else if (subtle) {
      background = const Color(0x00000000);
      foreground = scheme.onSurfaceVariant;
    } else {
      background = scheme.brightness == Brightness.dark
          ? const Color(0x1FFFFFFF)
          : const Color(0x0F16181D);
      foreground = scheme.onSurface;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: AppTypography.sans(
            color: foreground,
            size: 15,
            weight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
