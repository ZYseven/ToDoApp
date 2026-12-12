import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../application/task_controller.dart';
import '../../core/time_summary.dart';
import '../../design_system/typography.dart';
import '../../infrastructure/db/app_database.dart';
import '../home/widgets/task_tile.dart';

/// 日历概览：月历网格标记有提醒的日期，点选查看当天事项。
class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late DateTime _month;
  late DateTime _selectedDay;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selectedDay = DateTime(now.year, now.month, now.day);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final rows = ref.watch(activeTasksProvider).value ?? const <TaskRow>[];

    final byDay = <String, List<TaskRow>>{};
    for (final row in rows) {
      final at = row.nextTriggerAt;
      if (at == null || row.status == 1) continue;
      final local =
          DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal();
      final key = _iso(local);
      byDay.putIfAbsent(key, () => <TaskRow>[]).add(row);
    }

    final selectedKey = _iso(_selectedDay);
    final selectedRows = byDay[selectedKey] ?? const <TaskRow>[];

    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        Row(
          children: <Widget>[
            _Nav(
              symbol: '‹',
              onTap: () => setState(() {
                _month = DateTime(_month.year, _month.month - 1);
              }),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '${_month.year} 年 ${_month.month} 月',
                  style: AppTypography.sans(
                    color: scheme.onSurface,
                    size: 14,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            _Nav(
              symbol: '›',
              onTap: () => setState(() {
                _month = DateTime(_month.year, _month.month + 1);
              }),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        Row(
          children: <Widget>[
            for (final label in const <String>['一', '二', '三', '四', '五', '六', '日'])
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    style: AppTypography.sans(
                      color: scheme.onSurfaceVariant,
                      size: 11,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        _Grid(
          month: _month,
          selectedDay: _selectedDay,
          marked: byDay.keys.toSet(),
          onTap: (day) => setState(() => _selectedDay = day),
        ),
        const SizedBox(height: AppSpace.xl),
        SectionLabel(
          label: '${_selectedDay.month} 月 ${_selectedDay.day} 日',
        ),
        if (selectedRows.isEmpty)
          Text(
            '这一天没有提醒',
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 13,
            ),
          )
        else
          TaskGroupCard(
            children: <Widget>[
              for (final row in selectedRows) TaskTile(row: row),
            ],
          ),
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }

  static String _iso(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.month,
    required this.selectedDay,
    required this.marked,
    required this.onTap,
  });

  final DateTime month;
  final DateTime selectedDay;
  final Set<String> marked;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = (first.weekday + 6) % 7;

    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(month.year, month.month, day);
      final iso = _CalendarPageState._iso(date);
      final isSelected = date == selectedDay;
      final hasItems = marked.contains(iso);

      cells.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(date),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? scheme.primary : const Color(0x00000000),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  '$day',
                  style: AppTypography.tabular(
                    color: isSelected ? scheme.onPrimary : scheme.onSurface,
                    size: 13,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: hasItems
                        ? (isSelected ? scheme.onPrimary : scheme.primary)
                        : const Color(0x00000000),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 2,
      crossAxisSpacing: 2,
      children: cells,
    );
  }
}

class _Nav extends StatelessWidget {
  const _Nav({required this.symbol, required this.onTap});

  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Center(
          child: Text(
            symbol,
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}

/// 便捷导出：给外部用的时间摘要（保持与主屏一致）。
String calendarTimeSummary(int? nextTriggerAtMs) =>
    TimeSummary.fromNextTrigger(nextTriggerAtMs);
