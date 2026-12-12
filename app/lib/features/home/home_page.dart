import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../application/core_providers.dart';
import '../../application/quote_controller.dart';
import '../../application/task_controller.dart';
import '../../design_system/glass.dart';
import '../../design_system/typography.dart';
import '../../infrastructure/db/app_database.dart';
import '../calendar/calendar_page.dart';
import '../compose/compose_sheet.dart';
import '../settings/settings_sheet.dart';
import 'widgets/control_island.dart';
import 'widgets/quote_header.dart';
import 'widgets/task_tile.dart';

/// 主工作台（唯一主屏）。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _tab = 0;
  bool _completedExpanded = false;
  TaskRow? _selected;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appearanceProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 760;

        return LiquidCanvas(
          accent: settings.accent,
          tier: settings.glass,
          child: SafeArea(
            child: wide
                ? _WideLayout(
                    tab: _tab,
                    onTabChanged: _setTab,
                    selected: _selected,
                    onSelect: _select,
                    completedExpanded: _completedExpanded,
                    onToggleCompleted: _toggleCompleted,
                    onCompose: _compose,
                  )
                : _CompactLayout(
                    tab: _tab,
                    onTabChanged: _setTab,
                    completedExpanded: _completedExpanded,
                    onToggleCompleted: _toggleCompleted,
                    onCompose: _compose,
                    onSelect: _select,
                  ),
          ),
        );
      },
    );
  }

  void _setTab(int value) => setState(() => _tab = value);

  void _toggleCompleted() =>
      setState(() => _completedExpanded = !_completedExpanded);

  void _select(TaskRow? row) => setState(() => _selected = row);

  Future<void> _compose() => showComposeSheet(context);
}

/// 移动端与窄窗口：单栏。
class _CompactLayout extends StatelessWidget {
  const _CompactLayout({
    required this.tab,
    required this.onTabChanged,
    required this.completedExpanded,
    required this.onToggleCompleted,
    required this.onCompose,
    required this.onSelect,
  });

  final int tab;
  final ValueChanged<int> onTabChanged;
  final bool completedExpanded;
  final VoidCallback onToggleCompleted;
  final VoidCallback onCompose;
  final ValueChanged<TaskRow?> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _TopBar(),
          const SizedBox(height: AppSpace.lg),
          Expanded(
            child: tab == 0
                ? _TaskPane(
                    completedExpanded: completedExpanded,
                    onToggleCompleted: onToggleCompleted,
                    onSelect: onSelect,
                  )
                : const CalendarPage(),
          ),
          const SizedBox(height: AppSpace.md),
          ControlIsland(
            selectedIndex: tab,
            onChanged: onTabChanged,
            onCompose: onCompose,
          ),
        ],
      ),
    );
  }
}

/// 桌面端宽度大于 760px：左列表 + 右详情/每日一句画框。
class _WideLayout extends StatelessWidget {
  const _WideLayout({
    required this.tab,
    required this.onTabChanged,
    required this.selected,
    required this.onSelect,
    required this.completedExpanded,
    required this.onToggleCompleted,
    required this.onCompose,
  });

  final int tab;
  final ValueChanged<int> onTabChanged;
  final TaskRow? selected;
  final ValueChanged<TaskRow?> onSelect;
  final bool completedExpanded;
  final VoidCallback onToggleCompleted;
  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xl,
              AppSpace.xl,
              AppSpace.lg,
              AppSpace.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const _TopBar(),
                const SizedBox(height: AppSpace.lg),
                Expanded(
                  child: tab == 0
                      ? _TaskPane(
                          completedExpanded: completedExpanded,
                          onToggleCompleted: onToggleCompleted,
                          onSelect: onSelect,
                        )
                      : const CalendarPage(),
                ),
                const SizedBox(height: AppSpace.md),
                ControlIsland(
                  selectedIndex: tab,
                  onChanged: onTabChanged,
                  onCompose: onCompose,
                ),
              ],
            ),
          ),
        ),
        Container(width: 1, color: scheme.onSurface.withValues(alpha: 0.08)),
        SizedBox(
          width: 320,
          child: _DetailPane(selected: selected, onCompose: onCompose),
        ),
      ],
    );
  }
}

/// 顶部栏：设置入口 + 每日一句 + 同步胶囊。
class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showSettingsSheet(context),
              child: SizedBox(
                width: 28,
                height: 28,
                child: Center(
                  child: CustomPaint(
                    size: const Size(18, 18),
                    painter: _GearPainter(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
            const Spacer(),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        const QuoteHeader(),
      ],
    );
  }
}

/// 两段式列表 + 底部折叠的已完成抽屉。
class _TaskPane extends ConsumerWidget {
  const _TaskPane({
    required this.completedExpanded,
    required this.onToggleCompleted,
    required this.onSelect,
  });

  final bool completedExpanded;
  final VoidCallback onToggleCompleted;
  final ValueChanged<TaskRow?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ColorScheme.of(context);
    final rows = ref.watch(activeTasksProvider).value ?? const <TaskRow>[];

    final upcoming = <TaskRow>[];
    final unresolved = <TaskRow>[];
    final completed = <TaskRow>[];
    for (final row in rows) {
      if (row.status == 1) {
        completed.add(row);
      } else if (row.nextTriggerAt != null) {
        upcoming.add(row);
      } else {
        unresolved.add(row);
      }
    }
    upcoming.sort((a, b) => a.nextTriggerAt!.compareTo(b.nextTriggerAt!));
    unresolved.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    completed.sort(
      (a, b) => (b.completedAt ?? 0).compareTo(a.completedAt ?? 0),
    );

    if (rows.isEmpty) {
      return _EmptyState(onCompose: () => showComposeSheet(context));
    }

    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        if (upcoming.isNotEmpty) ...<Widget>[
          const SectionLabel(label: '即将提醒'),
          TaskGroupCard(
            children: <Widget>[
              for (final row in upcoming)
                TaskTile(row: row, onTap: () => onSelect(row)),
            ],
          ),
          const SizedBox(height: AppSpace.xl),
        ],
        if (unresolved.isNotEmpty) ...<Widget>[
          const SectionLabel(label: '未解决事项'),
          for (final row in unresolved)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: scheme.onSurface.withValues(alpha: 0.07),
                  ),
                ),
              ),
              child: TaskTile(
                row: row,
                showTime: false,
                onTap: () => onSelect(row),
              ),
            ),
          const SizedBox(height: AppSpace.xl),
        ],
        if (completed.isNotEmpty) ...<Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleCompleted,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: Row(
                children: <Widget>[
                  Text(
                    '已完成 ${completed.length}',
                    style: AppTypography.sans(
                      color: scheme.onSurfaceVariant,
                      size: 12,
                    ).copyWith(letterSpacing: 0.6),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    completedExpanded ? '收起' : '展开',
                    style: AppTypography.sans(
                      color: scheme.primary,
                      size: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (completedExpanded)
            for (final row in completed)
              Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.onSurface.withValues(alpha: 0.07),
                    ),
                  ),
                ),
                child: TaskTile(
                  row: row,
                  showTime: false,
                  onTap: () => onSelect(row),
                ),
              ),
        ],
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }
}

/// 桌面端右栏：每日一句画框 + 选中事项。
class _DetailPane extends ConsumerWidget {
  const _DetailPane({required this.selected, required this.onCompose});

  final TaskRow? selected;
  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = ColorScheme.of(context);
    final quote = ref.watch(dailyQuoteProvider).value;
    final total = ref.watch(quoteTotalProvider).value ?? 0;
    final row = selected;

    return Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '每日一句',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 11,
            ).copyWith(letterSpacing: 0.8),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            quote?.content ?? '……',
            style: AppTypography.serif(color: scheme.onSurface, size: 23),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            quote == null
                ? ''
                : '—— ${quote.author.isEmpty ? '' : '${quote.author} '}'
                    '《${quote.source}》',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 12,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            quote == null
                ? ''
                : '${_categoryLabel(quote.category)} · '
                    '第 ${quote.id} / $total 句',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 11,
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => ref.read(quoteOffsetProvider.notifier).next(),
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(
                '换一句',
                style: AppTypography.sans(color: scheme.onSurface, size: 12),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xxl),
          Text(
            '选中事项',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 11,
            ).copyWith(letterSpacing: 0.8),
          ),
          const SizedBox(height: AppSpace.sm),
          if (row == null)
            Text(
              '在左侧选择一条待办查看详情',
              style: AppTypography.sans(
                color: scheme.onSurfaceVariant,
                size: 13,
              ),
            )
          else
            PlainSurface(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    row.title,
                    style: AppTypography.sans(
                      color: scheme.onSurface,
                      size: 14,
                      weight: FontWeight.w500,
                    ),
                  ),
                  if (row.note.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      row.note,
                      style: AppTypography.sans(
                        color: scheme.onSurfaceVariant,
                        size: 12,
                        height: 1.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpace.md),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showComposeSheet(context, editing: row),
                    child: Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '编辑',
                        style: AppTypography.sans(
                          color: scheme.primary,
                          size: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _categoryLabel(String category) => switch (category) {
        'poetry' => '诗词',
        'philosophy' => '哲学',
        _ => '文学',
      };
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCompose});

  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '还没有待办',
            style: AppTypography.sans(
              color: scheme.onSurface,
              size: 16,
              weight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            '点右下角的 + 记下第一件事',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _GearPainter extends CustomPainter {
  const _GearPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    final center = Offset(size.width / 2, size.height / 2);
    final outer = size.width / 2 - 1;
    canvas.drawCircle(center, outer * 0.42, paint);

    const teeth = 8;
    for (var i = 0; i < teeth; i++) {
      final angle = (i / teeth) * 6.28318530718;
      final start = center + Offset.fromDirection(angle, outer * 0.62);
      final end = center + Offset.fromDirection(angle, outer);
      canvas.drawLine(start, end, paint);
    }
  }

  @override
  bool shouldRepaint(_GearPainter oldDelegate) => oldDelegate.color != color;
}
