import 'dart:io';
import 'dart:math';

import '../core/app_paths.dart';
import '../design_system/appearance.dart';
import '../infrastructure/db/app_database.dart';
import '../infrastructure/keyvault/secure_key_vault.dart';
import '../infrastructure/notifications/notification_bridge.dart';

/// 「一键彻底清除」的执行结果。
class WipeReport {
  const WipeReport({required this.removedFiles, required this.cancelledAlarms});

  final List<String> removedFiles;
  final int cancelledAlarms;

  @override
  String toString() =>
      'WipeReport(removed: ${removedFiles.length}, alarms: $cancelledAlarms)';
}

/// 本地数据彻底清除。
///
/// 顺序固定，任何一步失败都继续往下走，保证不留半截状态：
/// 1. 取消全部系统闹钟（否则清除后还会响）；
/// 2. 刷 WAL 并关闭加密库；
/// 3. 用随机字节覆写 `vault.db` 及附属文件后再删除；
/// 4. 抹掉系统密钥库中本应用写入的全部条目；
/// 5. 删除 `prefs.json`。
class DataWipeService {
  DataWipeService({
    required AppDatabase database,
    required NotificationBridge bridge,
    required SecureKeyVault vault,
    AppearanceStore appearance = const AppearanceStore(),
  })  : _db = database,
        _bridge = bridge,
        _vault = vault,
        _appearance = appearance;

  final AppDatabase _db;
  final NotificationBridge _bridge;
  final SecureKeyVault _vault;
  final AppearanceStore _appearance;

  Future<WipeReport> wipe() async {
    var cancelled = 0;
    try {
      final pending = await _bridge.pendingIds();
      cancelled = pending.length;
      await _bridge.cancelAll();
    } catch (_) {
      // 通知桥接不可用时继续，保证数据仍然被清除。
    }

    try {
      await _db.checkpointAndClose();
    } catch (_) {
      // 库已关闭或损坏：直接进入文件删除阶段。
    }

    final removed = <String>[];
    for (final file in await AppPaths.vaultSidecarFiles()) {
      if (await _shred(file)) removed.add(file.path);
    }

    try {
      await _vault.wipeAll();
    } catch (_) {
      // 密钥库写入失败不阻塞文件删除。
    }

    try {
      await _appearance.wipe();
    } catch (_) {}

    return WipeReport(removedFiles: removed, cancelledAlarms: cancelled);
  }

  /// 用随机字节覆写整个文件再删除，避免被磁盘恢复工具还原。
  static Future<bool> _shred(File file) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length > 0) {
        final random = Random.secure();
        final sink = file.openWrite(mode: FileMode.write);
        const chunk = 64 * 1024;
        var written = 0;
        while (written < length) {
          final size = (length - written) < chunk ? (length - written) : chunk;
          final bytes = List<int>.generate(size, (_) => random.nextInt(256));
          sink.add(bytes);
          written += size;
        }
        await sink.flush();
        await sink.close();
      }
      await file.delete();
      return true;
    } catch (_) {
      return false;
    }
  }
}
