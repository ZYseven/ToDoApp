import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 密钥托管：把本地库密钥、同步 DEK 与服务器 Token 交给操作系统隔离保管。
///
/// - Android：Android Keystore
/// - Windows：Windows Credential Manager
///
/// 这些值不写入任何配置文件或明文日志。
class SecureKeyVault {
  SecureKeyVault({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              // 默认即 AES-GCM + RSA-OAEP 密钥包裹，密钥由 Android Keystore 保管。
              aOptions: AndroidOptions(),
              wOptions: WindowsOptions(useBackwardCompatibility: false),
            );

  final FlutterSecureStorage _storage;

  static const String _localDbKeyName = 'todo_glass.local_db_key';
  static const String _dekName = 'todo_glass.sync_dek';
  static const String _kcvName = 'todo_glass.sync_kcv';
  static const String _saltName = 'todo_glass.sync_salt';
  static const String _serverUrlName = 'todo_glass.server_url';
  static const String _serverTokenName = 'todo_glass.server_token';
  static const String _deviceIdName = 'todo_glass.device_id';
  static const String _deviceNameName = 'todo_glass.device_name';

  /// 本地 SQLite 整库加密密钥（32 字节随机）。首次访问时生成并写入系统密钥库。
  Future<Uint8List> localDbKey() async {
    final existing = await _readBytes(_localDbKeyName);
    if (existing != null && existing.length == 32) {
      return Uint8List.fromList(existing);
    }

    final generated = randomBytes(32);
    await _writeBytes(_localDbKeyName, generated);
    return generated;
  }

  /// 本地库密钥的十六进制形式，供 `PRAGMA key = 'raw:...'` 使用。
  Future<String> localDbKeyHex() async {
    final key = await localDbKey();
    return key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<List<int>?> readSyncDek() => _readBytes(_dekName);
  Future<void> writeSyncDek(List<int> dek) => _writeBytes(_dekName, dek);

  Future<List<int>?> readKcv() => _readBytes(_kcvName);
  Future<void> writeKcv(List<int> kcv) => _writeBytes(_kcvName, kcv);

  /// 16 字节 KDF salt。允许明文存放在服务端用于新设备登录拉取。
  Future<List<int>?> readSalt() => _readBytes(_saltName);
  Future<void> writeSalt(List<int> salt) => _writeBytes(_saltName, salt);

  Future<String?> readServerUrl() => _storage.read(key: _serverUrlName);
  Future<void> writeServerUrl(String url) =>
      _storage.write(key: _serverUrlName, value: url);

  Future<String?> readServerToken() => _storage.read(key: _serverTokenName);
  Future<void> writeServerToken(String token) =>
      _storage.write(key: _serverTokenName, value: token);

  Future<String?> readDeviceId() => _storage.read(key: _deviceIdName);
  Future<void> writeDeviceId(String id) =>
      _storage.write(key: _deviceIdName, value: id);

  Future<String?> readDeviceName() => _storage.read(key: _deviceNameName);
  Future<void> writeDeviceName(String name) =>
      _storage.write(key: _deviceNameName, value: name);

  /// 同步相关的全部密钥与凭据（不含本地库密钥）。
  Future<void> clearSyncCredentials() async {
    await _storage.delete(key: _dekName);
    await _storage.delete(key: _kcvName);
    await _storage.delete(key: _saltName);
    await _storage.delete(key: _serverUrlName);
    await _storage.delete(key: _serverTokenName);
  }

  /// 「一键彻底清除」时调用：抹掉系统密钥库中本应用写入的全部条目。
  Future<void> wipeAll() async {
    await _storage.deleteAll();
  }

  Future<List<int>?> _readBytes(String key) async {
    final raw = await _storage.read(key: key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeBytes(String key, List<int> value) =>
      _storage.write(key: key, value: base64Encode(value));

  /// 密码学安全的随机字节。
  static Uint8List randomBytes(int length) {
    final random = Random.secure();
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = random.nextInt(256);
    }
    return out;
  }
}
