/// 系统通知 ID：把「任务 + 精确触发时刻」稳定映射为 30 位正整数。
///
/// 同一实例永远得到同一个 ID，因此滚动窗口重排时可以直接按 ID 做集合 Diff：
/// 触发时刻变了，ID 必然跟着变，表现为「旧 ID 取消 + 新 ID 注册」。
class NotificationIds {
  const NotificationIds._();

  /// 正常提醒实例。
  static int forInstance(String taskId, int atUtcMs) =>
      _hash('$taskId|$atUtcMs');

  /// 「推迟 30 分钟」产生的临时实例，与正常实例共用 ID 空间但互不撞号。
  static int forSnooze(String taskId, int atUtcMs) =>
      _hash('snooze|$taskId|$atUtcMs');

  /// FNV-1a 32 位，取低 30 位：避开负数、0 与 int32 溢出。
  static int _hash(String key) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < key.length; i++) {
      hash ^= key.codeUnitAt(i) & 0xff;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    final id = hash & 0x3fffffff;
    return id == 0 ? 1 : id;
  }
}
