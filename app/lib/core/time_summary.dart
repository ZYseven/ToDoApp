import 'package:intl/intl.dart';

import '../domain/entities/reminder_config.dart';

/// 主屏卡片右侧的时间摘要，格式如「今天 20:00」「明天 09:30」「3 天 · 09:30」。
class TimeSummary {
  const TimeSummary._();

  static final DateFormat _clock = DateFormat('HH:mm');

  /// 由下次触发时间（UTC 毫秒）生成摘要。
  static String fromNextTrigger(int? nextTriggerAtMs, {DateTime? now}) {
    if (nextTriggerAtMs == null) return '';
    final target =
        DateTime.fromMillisecondsSinceEpoch(nextTriggerAtMs, isUtc: true)
            .toLocal();
    return fromDateTime(target, now: now);
  }

  static String fromDateTime(DateTime target, {DateTime? now}) {
    final today = _startOfDay(now ?? DateTime.now());
    final day = _startOfDay(target);
    final diff = day.difference(today).inDays;
    final clock = _clock.format(target);

    if (diff == 0) return '今天 $clock';
    if (diff == 1) return '明天 $clock';
    if (diff == 2) return '后天 $clock';
    if (diff > 2 && diff <= 30) return '$diff 天 · $clock';
    if (diff < 0) return '已过期 · $clock';
    return '${target.month} 月 ${target.day} 日 · $clock';
  }

  /// 该时间是否已过期（用于把时间摘要染成强调色）。
  static bool isOverdue(int? nextTriggerAtMs, {DateTime? now}) {
    if (nextTriggerAtMs == null) return false;
    final current = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    return nextTriggerAtMs < current;
  }

  /// 新建浮层里的自然语言确认条。
  static String describeReminder(ReminderConfig? config) {
    if (config == null || !config.isActive) return '不提醒';
    return config.describe();
  }

  static DateTime _startOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
