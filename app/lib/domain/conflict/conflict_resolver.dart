import '../entities/task.dart';

/// 冲突合并结果。
class MergeOutcome {
  const MergeOutcome({required this.merged, required this.hadConflict});

  final Task merged;

  /// 双方内容是否真的发生过分歧（用于界面提示与日志）。
  final bool hadConflict;
}

/// 冲突消解器：基于逻辑时钟/时间戳执行确定性合并。
///
/// 规则：
/// 1. 比较双方 `updated_at`，大者胜出；毫秒相等时按 `deviceId` 字典序裁决，
///    保证两端算出的结果完全一致。
/// 2. 胜出方保留主字段。
/// 3. 防丢字兜底：若失败方的 `title` 或 `note` 与胜出方不同，
///    把它追加到合并结果的 `note` 末尾并标注 `[冲突保留 · 原设备时间]`，
///    确保用户手打的文字绝不会静默消失。
class ConflictResolver {
  const ConflictResolver._();

  static const String conflictMarker = '[冲突保留';

  static MergeOutcome resolve({
    required Task local,
    required Task remote,
    required String localDeviceId,
    required String remoteDeviceId,
  }) {
    final localWins = _localWins(
      local: local,
      remote: remote,
      localDeviceId: localDeviceId,
      remoteDeviceId: remoteDeviceId,
    );

    final winner = localWins ? local : remote;
    final loser = localWins ? remote : local;
    final loserDeviceId = localWins ? remoteDeviceId : localDeviceId;

    final preserved = <String>[];
    if (loser.title.trim().isNotEmpty && loser.title != winner.title) {
      preserved.add('标题：${loser.title}');
    }
    if (loser.note.trim().isNotEmpty && loser.note != winner.note) {
      preserved.add('备注：${loser.note}');
    }

    if (preserved.isEmpty) {
      return MergeOutcome(merged: winner, hadConflict: false);
    }

    final stamp = _formatLocalTime(loser.updatedAt);
    final appendix = StringBuffer();
    if (winner.note.trim().isNotEmpty) appendix.writeln();
    appendix.write('$conflictMarker · $loserDeviceId · $stamp] ');
    appendix.write(preserved.join('；'));

    final merged = winner.copyWith(
      note: '${winner.note}$appendix',
      updatedAt: winner.updatedAt,
      syncState: SyncState.dirty,
    );
    return MergeOutcome(merged: merged, hadConflict: true);
  }

  static bool _localWins({
    required Task local,
    required Task remote,
    required String localDeviceId,
    required String remoteDeviceId,
  }) {
    if (local.updatedAt != remote.updatedAt) {
      return local.updatedAt > remote.updatedAt;
    }
    // 毫秒相等：按 device_id 字典序做确定性裁决，较小者胜出。
    return localDeviceId.compareTo(remoteDeviceId) <= 0;
  }

  static String _formatLocalTime(int utcMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }

  /// 判断一条记录的备注里是否已经带有冲突保留标记。
  static bool hasConflictMarker(String note) => note.contains(conflictMarker);
}
