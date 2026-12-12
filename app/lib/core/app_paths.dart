import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 单目录收敛：所有本地数据只落在应用数据目录下的 `data/` 里。
///
/// - Android：`getApplicationSupportDirectory()/data`
/// - Windows：`%LOCALAPPDATA%\<AppName>\data`
///
/// 不向 Documents、桌面、注册表散落任何业务文件。
class AppPaths {
  AppPaths._();

  static const String dataDirName = 'data';
  static const String vaultFileName = 'vault.db';
  static const String prefsFileName = 'prefs.json';

  static Directory? _cachedRoot;

  /// 应用数据根目录（已确保存在）。
  static Future<Directory> root() async {
    final cached = _cachedRoot;
    if (cached != null) return cached;

    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, dataDirName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedRoot = dir;
    return dir;
  }

  /// 加密数据库文件。
  static Future<File> vaultFile() async {
    final dir = await root();
    return File(p.join(dir.path, vaultFileName));
  }

  /// 外观与偏好设置（非敏感）。
  static Future<File> prefsFile() async {
    final dir = await root();
    return File(p.join(dir.path, prefsFileName));
  }

  /// 需要一起粉碎的附属文件（WAL / SHM / 临时文件）。
  static Future<List<File>> vaultSidecarFiles() async {
    final vault = await vaultFile();
    return <File>[
      vault,
      File('${vault.path}-wal'),
      File('${vault.path}-shm'),
      File('${vault.path}-journal'),
      File('${vault.path}.tmp'),
    ];
  }

  /// 供设置页展示给用户的绝对路径。
  static Future<String> displayPath() async => (await root()).path;

  /// 仅测试用：重置缓存。
  static void resetCacheForTest() => _cachedRoot = null;
}
