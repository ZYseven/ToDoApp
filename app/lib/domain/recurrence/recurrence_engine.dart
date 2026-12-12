import 'package:rrule/rrule.dart';

import '../entities/reminder_config.dart';

/// 一次待触发的提醒实例（尚未与操作系统通知 ID 绑定）。
class TriggerPoint {
  const TriggerPoint({required this.atUtcMs, required this.taskId});

  /// 精确触发时间（UTC 毫秒）。
  final int atUtcMs;

  final String taskId;

  @override
  bool operator ==(Object other) =>
      other is TriggerPoint && other.atUtcMs == atUtcMs && other.taskId == taskId;

  @override
  int get hashCode => Object.hash(atUtcMs, taskId);
}

/// 重复规则引擎：解析单次、多日离散日期、RFC 5545 RRULE，
/// 输出未来 N 次精确触发时间戳。
///
/// rrule 包要求所有时间参数为 UTC，而提醒规则是按「本地墙上时间」表达的。
/// 这里采用 floating time 技法：把本地墙上时间伪装成 UTC 交给 rrule 迭代，
/// 再把每个结果按墙上时间还原为真实本地时间，最后转 UTC 毫秒。
/// 这样夏令时切换与跨时区都能得到正确结果。
class RecurrenceEngine {
  const RecurrenceEngine._();

  /// 滚动预排程窗口：未来 14 天。
  static const int windowDays = 14;

  /// 单条任务最多预排的实例数。
  static const int maxInstances = 10;

  /// 计算 [from]（含）到 [from + window]（不含）之间尚未触发的提醒时间点。
  ///
  /// 返回值按时间升序，且不超过 [maxInstances] 条。
  static List<int> upcomingTriggers({
    required ReminderConfig config,
    required DateTime from,
    int windowDays = RecurrenceEngine.windowDays,
    int maxInstances = RecurrenceEngine.maxInstances,
  }) {
    if (!config.isActive) return const <int>[];
    final until = from.add(Duration(days: windowDays));

    switch (config.mode) {
      case ReminderMode.none:
        return const <int>[];

      case ReminderMode.once:
        final date = config.onceDate;
        if (date == null || date.length != 10) return const <int>[];
        final at = _localFromIsoDate(date, config.hour, config.minute);
        if (at.isBefore(from) || !at.isBefore(until)) return const <int>[];
        return <int>[at.toUtc().millisecondsSinceEpoch];

      case ReminderMode.discreteDates:
        final results = <int>[];
        for (final date in config.dates) {
          if (date.length != 10) continue;
          final at = _localFromIsoDate(date, config.hour, config.minute);
          if (at.isBefore(from) || !at.isBefore(until)) continue;
          results.add(at.toUtc().millisecondsSinceEpoch);
        }
        results.sort();
        return results.length > maxInstances
            ? results.sublist(0, maxInstances)
            : results;

      case ReminderMode.rrule:
        return _rruleTriggers(
          config: config,
          from: from,
          until: until,
          maxInstances: maxInstances,
        );
    }
  }

  /// 下一触发时间（UTC 毫秒）；没有则返回 null。
  static int? nextTrigger({
    required ReminderConfig config,
    required DateTime from,
  }) {
    final list = upcomingTriggers(
      config: config,
      from: from,
      maxInstances: 1,
    );
    return list.isEmpty ? null : list.first;
  }

  static List<int> _rruleTriggers({
    required ReminderConfig config,
    required DateTime from,
    required DateTime until,
    required int maxInstances,
  }) {
    final ruleText = config.rrule;
    if (ruleText == null || ruleText.isEmpty) return const <int>[];

    final RecurrenceRule rule;
    try {
      rule = RecurrenceRule.fromString(ruleText);
    } catch (_) {
      return const <int>[];
    }

    // rrule 的 dtStart：规则开始生效的本地墙上时间。
    // 若规则自带 UNTIL/COUNT 则以规则为准；否则从窗口起点往前推一个周期开始迭代，
    // 保证窗口内的第一个实例不会被漏掉。
    final fakeStart = _toFloatingUtc(
      from.subtract(const Duration(days: 400)),
    );
    final fakeAfter = _toFloatingUtc(from);
    final fakeBefore = _toFloatingUtc(until);

    final results = <int>[];
    try {
      for (final fake in rule.getInstances(
        start: fakeStart,
        after: fakeAfter,
        includeAfter: true,
        before: fakeBefore,
      )) {
        final local = _fromFloatingUtc(fake);
        // 只保留携带规则时刻的实例：rrule 不会改写时分，但 BYHOUR 缺失时
        // 会沿用 dtStart 的时分，这里统一改写为配置里的时刻。
        final normalized = DateTime(
          local.year,
          local.month,
          local.day,
          config.hour,
          config.minute,
        );
        final at = normalized;
        if (at.isBefore(from) || !at.isBefore(until)) continue;
        results.add(at.toUtc().millisecondsSinceEpoch);
        if (results.length >= maxInstances) break;
      }
    } catch (_) {
      return const <int>[];
    }

    results.sort();
    return results;
  }

  static DateTime _localFromIsoDate(String iso, int hour, int minute) {
    final parts = iso.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
      hour,
      minute,
    );
  }

  /// 把本地墙上时间伪装成 UTC（floating）。
  static DateTime _toFloatingUtc(DateTime local) => DateTime.utc(
        local.year,
        local.month,
        local.day,
        local.hour,
        local.minute,
        local.second,
      );

  /// 把 floating UTC 还原为本地墙上时间。
  static DateTime _fromFloatingUtc(DateTime floating) => DateTime(
        floating.year,
        floating.month,
        floating.day,
        floating.hour,
        floating.minute,
        floating.second,
      );
}
