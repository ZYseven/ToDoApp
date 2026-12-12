import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../application/core_providers.dart';
import '../../application/task_controller.dart';
import '../../core/time_summary.dart';
import '../../design_system/glass.dart';
import '../../design_system/typography.dart';
import '../../domain/entities/reminder_config.dart';
import '../../infrastructure/db/app_database.dart';

/// 新建与编辑浮层。
///
/// 由 + 号原地弹簧形变为玻璃卡片，默认聚焦标题输入，回车即保存为未解决事项。
Future<void> showComposeSheet(
  BuildContext context, {
  TaskRow? editing,
}) {
  return showFloatingDialog<void>(
    context: context,
    child: _ComposeSheet(editing: editing),
  );
}

class _ComposeSheet extends ConsumerStatefulWidget {
  const _ComposeSheet({this.editing});

  final TaskRow? editing;

  @override
  ConsumerState<_ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends ConsumerState<_ComposeSheet> {
  late final TextEditingController _title;
  late final TextEditingController _note;
  late final FocusNode _titleFocus;

  ReminderConfig _reminder = ReminderConfig.none;
  bool _showMultiDate = false;
  bool _showTimePicker = false;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _title = TextEditingController(text: editing?.title ?? '');
    _note = TextEditingController(text: editing?.note ?? '');
    _titleFocus = FocusNode();
    if (editing != null) {
      _reminder =
          ReminderConfig.decode(editing.reminderConfig) ?? ReminderConfig.none;
      _showMultiDate = _reminder.mode == ReminderMode.discreteDates;
      _showTimePicker = _reminder.mode == ReminderMode.once;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  bool get _isEditing => widget.editing != null;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appearanceProvider);
    final scheme = ColorScheme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: GlassSurface(
            tier: settings.glass,
            borderRadius: BorderRadius.circular(AppSpace.radiusSheet),
            padding: const EdgeInsets.all(AppSpace.lg),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _title,
                    focusNode: _titleFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    style: AppTypography.sans(
                      color: scheme.onSurface,
                      size: 17,
                      weight: FontWeight.w500,
                    ),
                    decoration: InputDecoration.collapsed(
                      hintText: '要做什么？',
                      hintStyle: AppTypography.sans(
                        color: scheme.onSurfaceVariant,
                        size: 17,
                      ),
                    ),
                    onSubmitted: (_) => _save(),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  TextField(
                    controller: _note,
                    maxLines: 3,
                    minLines: 1,
                    style: AppTypography.sans(
                      color: scheme.onSurface,
                      size: 14,
                    ),
                    decoration: InputDecoration.collapsed(
                      hintText: '添加备注…',
                      hintStyle: AppTypography.sans(
                        color: scheme.onSurfaceVariant,
                        size: 14,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.sm,
                    children: <Widget>[
                      _Chip(
                        label: '今天',
                        selected: _isOnceOn(_dayOffset(0)),
                        onTap: () => _applyOnce(_dayOffset(0)),
                      ),
                      _Chip(
                        label: '明天',
                        selected: _isOnceOn(_dayOffset(1)),
                        onTap: () => _applyOnce(_dayOffset(1)),
                      ),
                      _Chip(
                        label: '自选时刻',
                        selected: _showTimePicker,
                        onTap: _toggleTimePicker,
                      ),
                      _Chip(
                        label: '多日',
                        selected: _showMultiDate,
                        onTap: _toggleMultiDate,
                      ),
                      if (_reminder.isActive)
                        _Chip(
                          label: '不提醒',
                          selected: false,
                          onTap: () => setState(() {
                            _reminder = ReminderConfig.none;
                            _showMultiDate = false;
                            _showTimePicker = false;
                          }),
                        ),
                    ],
                  ),
                  if (_showTimePicker) ...<Widget>[
                    const SizedBox(height: AppSpace.lg),
                    _TimeStepper(
                      hour: _reminder.hour,
                      minute: _reminder.minute,
                      onChanged: (hour, minute) => setState(() {
                        _reminder = _reminder.copyWith(
                          time: _two(hour) + ':' + _two(minute),
                        );
                      }),
                    ),
                  ],
                  if (_showMultiDate) ...<Widget>[
                    const SizedBox(height: AppSpace.lg),
                    _MonthGrid(
                      selected: _reminder.dates.toSet(),
                      onToggle: _toggleDate,
                    ),
                  ],
                  if (_reminder.isActive) ...<Widget>[
                    const SizedBox(height: AppSpace.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        TimeSummary.describeReminder(_reminder),
                        style: AppTypography.sans(
                          color: scheme.onSurface,
                          size: 13,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    children: <Widget>[
                      if (_isEditing) ...<Widget>[
                        _ActionButton(
                          label: '删除',
                          destructive: true,
                          onTap: _delete,
                        ),
                        const SizedBox(width: AppSpace.sm),
                      ],
                      const Spacer(),
                      _ActionButton(label: '取消', onTap: _close),
                      const SizedBox(width: AppSpace.sm),
                      _ActionButton(
                        label: _isEditing ? '保存' : '添加',
                        primary: true,
                        onTap: _save,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _dayOffset(int days) {
    final date = DateTime.now().add(Duration(days: days));
    return '${date.year.toString().padLeft(4, '0')}-'
        '${_two(date.month)}-${_two(date.day)}';
  }

  bool _isOnceOn(String isoDate) =>
      _reminder.mode == ReminderMode.once && _reminder.onceDate == isoDate;

  void _applyOnce(String isoDate) {
    setState(() {
      _showMultiDate = false;
      _showTimePicker = true;
      _reminder = _reminder.copyWith(
        mode: ReminderMode.once,
        onceDate: isoDate,
        dates: const <String>[],
      );
    });
  }

  void _toggleTimePicker() {
    setState(() {
      _showTimePicker = !_showTimePicker;
      if (_showTimePicker && !_reminder.isActive) {
        _reminder = _reminder.copyWith(
          mode: ReminderMode.once,
          onceDate: _dayOffset(0),
        );
      }
    });
  }

  void _toggleMultiDate() {
    setState(() {
      _showMultiDate = !_showMultiDate;
      if (_showMultiDate) {
        _showTimePicker = true;
        _reminder = _reminder.copyWith(
          mode: ReminderMode.discreteDates,
          clearOnceDate: true,
          dates: _reminder.dates.isEmpty
              ? <String>[_dayOffset(0)]
              : _reminder.dates,
        );
      }
    });
  }

  void _toggleDate(String isoDate) {
    setState(() {
      final next = <String>{..._reminder.dates};
      if (!next.remove(isoDate)) next.add(isoDate);
      final sorted = next.toList()..sort();
      _reminder = _reminder.copyWith(
        mode: ReminderMode.discreteDates,
        dates: sorted,
      );
    });
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      _titleFocus.requestFocus();
      return;
    }
    final controller = ref.read(taskControllerProvider.notifier);
    final reminder = _reminder.isActive ? _reminder : null;

    if (_isEditing) {
      await controller.edit(
        id: widget.editing!.id,
        title: title,
        note: _note.text,
        reminder: reminder,
        clearReminder: reminder == null,
      );
    } else {
      await controller.create(
        title: title,
        note: _note.text,
        reminder: reminder,
      );
    }
    if (mounted) _close();
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;
    await ref.read(taskControllerProvider.notifier).softDelete(editing.id);
    if (mounted) _close();
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary
              : scheme.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Text(
          label,
          style: AppTypography.sans(
            color: selected ? scheme.onPrimary : scheme.onSurface,
            size: 12,
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
    this.primary = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final Color background;
    final Color foreground;
    if (primary) {
      background = scheme.primary;
      foreground = scheme.onPrimary;
    } else if (destructive) {
      background = scheme.error.withValues(alpha: 0.12);
      foreground = scheme.error;
    } else {
      background = scheme.onSurface.withValues(alpha: 0.06);
      foreground = scheme.onSurface;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: AppTypography.sans(
            color: foreground,
            size: 14,
            weight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// 极简时刻选择：时 / 分各一组步进按钮，外加常用时刻快捷点。
class _TimeStepper extends StatelessWidget {
  const _TimeStepper({
    required this.hour,
    required this.minute,
    required this.onChanged,
  });

  final int hour;
  final int minute;
  final void Function(int hour, int minute) onChanged;

  static const List<(int, int)> presets = <(int, int)>[
    (9, 0),
    (12, 0),
    (18, 0),
    (20, 0),
    (21, 30),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            _StepUnit(
              label: '时',
              value: hour,
              onMinus: () => onChanged((hour + 23) % 24, minute),
              onPlus: () => onChanged((hour + 1) % 24, minute),
            ),
            const SizedBox(width: AppSpace.lg),
            _StepUnit(
              label: '分',
              value: minute,
              onMinus: () => onChanged(hour, (minute + 55) % 60),
              onPlus: () => onChanged(hour, (minute + 5) % 60),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: <Widget>[
            for (final (h, m) in presets)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(h, m),
                child: Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: (hour == h && minute == m)
                        ? scheme.primary.withValues(alpha: 0.14)
                        : scheme.onSurface.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Text(
                    '${h.toString().padLeft(2, '0')}:'
                    '${m.toString().padLeft(2, '0')}',
                    style: AppTypography.tabular(
                      color: (hour == h && minute == m)
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                      size: 12,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _StepUnit extends StatelessWidget {
  const _StepUnit({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final int value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return Row(
      children: <Widget>[
        _StepButton(symbol: '−', onTap: onMinus),
        const SizedBox(width: AppSpace.sm),
        SizedBox(
          width: 54,
          child: Column(
            children: <Widget>[
              Text(
                value.toString().padLeft(2, '0'),
                style: AppTypography.tabular(
                  color: scheme.onSurface,
                  size: 22,
                  weight: FontWeight.w500,
                ),
              ),
              Text(
                label,
                style: AppTypography.sans(
                  color: scheme.onSurfaceVariant,
                  size: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        _StepButton(symbol: '+', onTap: onPlus),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.symbol, required this.onTap});

  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(17),
        ),
        child: Text(
          symbol,
          style: AppTypography.sans(
            color: scheme.onSurface,
            size: 18,
            weight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// 极简月历网格：直接点选多个离散日期，共享同一提醒时刻。
class _MonthGrid extends StatefulWidget {
  const _MonthGrid({required this.selected, required this.onToggle});

  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  State<_MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<_MonthGrid> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    // 周一为一周起点。
    final leading = (first.weekday + 6) % 7;

    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final iso = '${_month.year.toString().padLeft(4, '0')}-'
          '${_month.month.toString().padLeft(2, '0')}-'
          '${day.toString().padLeft(2, '0')}';
      final isSelected = widget.selected.contains(iso);
      cells.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onToggle(iso);
          },
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? scheme.primary : const Color(0x00000000),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Text(
              '$day',
              style: AppTypography.tabular(
                color: isSelected ? scheme.onPrimary : scheme.onSurface,
                size: 13,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            _MonthNav(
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
                    size: 13,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            _MonthNav(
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
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          children: cells,
        ),
      ],
    );
  }
}

class _MonthNav extends StatelessWidget {
  const _MonthNav({required this.symbol, required this.onTap});

  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 32,
        height: 32,
        child: Center(
          child: Text(
            symbol,
            style: AppTypography.sans(
              color: scheme.onSurfaceVariant,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }
}

/// 便捷导出：把行转成领域对象（供外部调用方使用）。
extension ComposeRowX on TaskRow {
  ReminderConfig? get parsedReminder =>
      ReminderConfig.decode(reminderConfig);
}
