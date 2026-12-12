import 'dart:convert';

/// 提醒模式。
enum ReminderMode {
  none('none'),
  once('once'),
  discreteDates('discrete_dates'),
  rrule('rrule');

  const ReminderMode(this.wire);
  final String wire;

  static ReminderMode fromWire(String? value) {
    for (final mode in ReminderMode.values) {
      if (mode.wire == value) return mode;
    }
    return ReminderMode.none;
  }
}

/// 提醒规则。以轻量 JSON 覆盖全部 MVP 场景，避免为多日提醒建关联子表。
///
/// ```json
/// {
///   "mode": "discrete_dates",
///   "time": "09:30",
///   "dates": ["2026-12-08", "2026-12-10"],
///   "rrule": null,
///   "timezone": "Asia/Shanghai"
/// }
/// ```
class ReminderConfig {
  const ReminderConfig({
    required this.mode,
    required this.time,
    this.dates = const <String>[],
    this.rrule,
    this.timezone = 'Asia/Shanghai',
    this.onceDate,
  });

  final ReminderMode mode;

  /// 24 小时制本地时间，`HH:mm`。
  final String time;

  /// `mode == discreteDates` 时生效，元素为 `YYYY-MM-DD`，升序去重。
  final List<String> dates;

  /// `mode == rrule` 时生效，RFC 5545 字符串。
  final String? rrule;

  final String timezone;

  /// `mode == once` 时生效，`YYYY-MM-DD`。
  final String? onceDate;

  static const ReminderConfig none = ReminderConfig(
    mode: ReminderMode.none,
    time: '09:00',
  );

  bool get isActive => mode != ReminderMode.none;

  int get hour => int.tryParse(time.split(':').first) ?? 0;
  int get minute => int.tryParse(time.split(':').last) ?? 0;

  ReminderConfig copyWith({
    ReminderMode? mode,
    String? time,
    List<String>? dates,
    String? rrule,
    String? timezone,
    String? onceDate,
    bool clearOnceDate = false,
    bool clearRrule = false,
  }) {
    return ReminderConfig(
      mode: mode ?? this.mode,
      time: time ?? this.time,
      dates: dates ?? this.dates,
      rrule: clearRrule ? null : (rrule ?? this.rrule),
      timezone: timezone ?? this.timezone,
      onceDate: clearOnceDate ? null : (onceDate ?? this.onceDate),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mode': mode.wire,
        'time': time,
        'dates': dates,
        'rrule': rrule,
        'timezone': timezone,
        if (onceDate != null) 'once_date': onceDate,
      };

  String encode() => jsonEncode(toJson());

  static ReminderConfig? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rawDates = (map['dates'] as List<dynamic>?) ?? const <dynamic>[];
      final dates = rawDates
          .map((e) => e.toString())
          .where((e) => e.length == 10)
          .toSet()
          .toList()
        ..sort();
      return ReminderConfig(
        mode: ReminderMode.fromWire(map['mode'] as String?),
        time: (map['time'] as String?) ?? '09:00',
        dates: dates,
        rrule: map['rrule'] as String?,
        timezone: (map['timezone'] as String?) ?? 'Asia/Shanghai',
        onceDate: map['once_date'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// 生成主屏「即将提醒」用的自然语言确认条文案。
  String describe() {
    switch (mode) {
      case ReminderMode.none:
        return '不提醒';
      case ReminderMode.once:
        return '${_prettyDate(onceDate)} $time';
      case ReminderMode.discreteDates:
        if (dates.isEmpty) return '未选择日期';
        if (dates.length <= 3) {
          return '${dates.map(_prettyDate).join('、')} 的 $time';
        }
        return '${_prettyDate(dates.first)} 等 ${dates.length} 天的 $time';
      case ReminderMode.rrule:
        return '${describeRrule(rrule)} $time';
    }
  }

  static String _prettyDate(String? iso) {
    if (iso == null || iso.length < 10) return '未选择日期';
    final parts = iso.split('-');
    return '${int.parse(parts[1])} 月 ${int.parse(parts[2])} 日';
  }

  /// 把常用 RRULE 翻成中文，无法解析时回退为原串。
  static String describeRrule(String? rule) {
    if (rule == null || rule.isEmpty) return '重复提醒';
    final parts = <String, String>{};
    for (final segment in rule.split(';')) {
      final kv = segment.split('=');
      if (kv.length == 2) parts[kv[0].toUpperCase()] = kv[1].toUpperCase();
    }
    final freq = parts['FREQ'];
    final byDay = parts['BYDAY'];
    const dayNames = <String, String>{
      'MO': '一',
      'TU': '二',
      'WE': '三',
      'TH': '四',
      'FR': '五',
      'SA': '六',
      'SU': '日',
    };
    String days() {
      if (byDay == null) return '';
      final names = byDay
          .split(',')
          .map((d) => dayNames[d.trim()] ?? d.trim())
          .join('、');
      return names.isEmpty ? '' : '周$names';
    }

    switch (freq) {
      case 'DAILY':
        return '每天';
      case 'WEEKLY':
        final d = days();
        return d.isEmpty ? '每周' : '每$d';
      case 'MONTHLY':
        final day = parts['BYMONTHDAY'];
        return day == null ? '每月' : '每月 $day 日';
      case 'YEARLY':
        return '每年';
      default:
        return rule;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderConfig &&
      other.mode == mode &&
      other.time == time &&
      other.rrule == rrule &&
      other.timezone == timezone &&
      other.onceDate == onceDate &&
      _listEquals(other.dates, dates);

  @override
  int get hashCode =>
      Object.hash(mode, time, rrule, timezone, onceDate, Object.hashAll(dates));

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
