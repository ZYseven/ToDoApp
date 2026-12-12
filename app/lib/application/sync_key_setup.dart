import 'dart:convert';

import '../core/uuid_v7.dart';
import '../domain/crypto/crypto_engine.dart';
import '../infrastructure/keyvault/secure_key_vault.dart';

/// 同步密钥与服务器凭据的当前状态（供设置页展示）。
class SyncKeyStatus {
  const SyncKeyStatus({
    this.serverUrl,
    this.hasToken = false,
    this.hasDek = false,
    this.kcvHex,
    this.deviceId,
    this.deviceName,
  });

  final String? serverUrl;
  final bool hasToken;

  /// 是否已经派生出数据加密密钥。
  final bool hasDek;

  /// 密钥校验值指纹（十六进制前 8 位），两端一致即说明口令相同。
  final String? kcvHex;

  final String? deviceId;
  final String? deviceName;

  bool get isReady => hasDek && serverUrl != null && hasToken;
}

/// 一次密钥建立/校验的结果。
class SyncKeyResult {
  const SyncKeyResult({required this.ok, this.message, this.kcvHex});

  final bool ok;
  final String? message;
  final String? kcvHex;
}

/// 同步密钥建立流程。
///
/// 主口令或恢复密钥只在本地参与派生，永不落盘、永不外发；
/// 落进系统密钥库的只有派生出的 DEK、KCV 与 KDF salt。
class SyncKeySetup {
  SyncKeySetup({required SecureKeyVault vault, required CryptoEngine crypto})
      : _vault = vault,
        _crypto = crypto;

  final SecureKeyVault _vault;
  final CryptoEngine _crypto;

  /// 读取当前状态，并保证设备 ID 存在。
  Future<SyncKeyStatus> status() async {
    final dek = await _vault.readSyncDek();
    final kcv = await _vault.readKcv();
    return SyncKeyStatus(
      serverUrl: await _vault.readServerUrl(),
      hasToken: (await _vault.readServerToken())?.isNotEmpty ?? false,
      hasDek: dek != null && dek.length == CryptoEngine.dekLength,
      kcvHex: kcv == null ? null : _fingerprint(kcv),
      deviceId: await ensureDeviceId(),
      deviceName: await _vault.readDeviceName(),
    );
  }

  /// 设备 ID：首次调用时生成并写入系统密钥库。
  Future<String> ensureDeviceId() async {
    final existing = await _vault.readDeviceId();
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = UuidV7.generate();
    await _vault.writeDeviceId(generated);
    return generated;
  }

  Future<void> saveDeviceName(String name) =>
      _vault.writeDeviceName(name.trim());

  Future<void> saveServer({required String url, required String token}) async {
    await _vault.writeServerUrl(_normalizeUrl(url));
    await _vault.writeServerToken(token.trim());
  }

  /// 用主口令建立同步密钥。已存在 KCV 时会校验口令是否与既有数据一致。
  Future<SyncKeyResult> setupWithPassphrase(String passphrase) async {
    final trimmed = passphrase.trim();
    if (trimmed.length < 8) {
      return const SyncKeyResult(ok: false, message: '主口令至少 8 位');
    }
    try {
      final salt = await _ensureSalt();
      final keys = await _crypto.deriveFromPassphrase(
        passphrase: trimmed,
        salt: salt,
      );
      return await _commit(keys, salt);
    } catch (e) {
      return SyncKeyResult(ok: false, message: '派生失败：$e');
    }
  }

  /// 用恢复密钥建立同步密钥。
  Future<SyncKeyResult> setupWithRecoveryKey(String recoveryKeyText) async {
    final bytes = RecoveryKeyCodec.decode(recoveryKeyText);
    if (bytes == null) {
      return const SyncKeyResult(ok: false, message: '恢复密钥格式不正确');
    }
    try {
      final salt = await _ensureSalt();
      final keys = await _crypto.deriveFromRecoveryKey(
        recoveryKey: bytes,
        salt: salt,
      );
      return await _commit(keys, salt);
    } catch (e) {
      return SyncKeyResult(ok: false, message: '派生失败：$e');
    }
  }

  /// 生成一枚新的恢复密钥，并用它建立同步密钥。返回给用户抄写的文本。
  Future<({SyncKeyResult result, String? recoveryKeyText})>
      generateRecoveryKey() async {
    final salt = await _ensureSalt();
    final bytes = CryptoEngine.generateRecoveryKey();
    final text = RecoveryKeyCodec.encode(bytes);
    try {
      final keys = await _crypto.deriveFromRecoveryKey(
        recoveryKey: bytes,
        salt: salt,
      );
      return (result: await _commit(keys, salt), recoveryKeyText: text);
    } catch (e) {
      return (
        result: SyncKeyResult(ok: false, message: '派生失败：$e'),
        recoveryKeyText: null,
      );
    }
  }

  /// 断开同步：清掉 DEK / KCV / salt 与服务器凭据，本地待办保持不动。
  Future<void> disconnect() => _vault.clearSyncCredentials();

  Future<List<int>> _ensureSalt() async {
    final existing = await _vault.readSalt();
    if (existing != null && existing.length == CryptoEngine.saltLength) {
      return existing;
    }
    final salt = CryptoEngine.generateSalt();
    await _vault.writeSalt(salt);
    return salt;
  }

  Future<SyncKeyResult> _commit(DerivedKeys keys, List<int> salt) async {
    final existingKcv = await _vault.readKcv();
    if (existingKcv != null &&
        !CryptoEngine.kcvMatches(existingKcv, keys.kcv)) {
      keys.wipe();
      return const SyncKeyResult(
        ok: false,
        message: '口令与本机已有同步数据不匹配，请使用原口令或恢复密钥',
      );
    }

    await _vault.writeSyncDek(keys.dek);
    await _vault.writeKcv(keys.kcv);
    await _vault.writeSalt(salt);
    final fingerprint = _fingerprint(keys.kcv);
    keys.wipe();
    return SyncKeyResult(ok: true, kcvHex: fingerprint);
  }

  static String _fingerprint(List<int> kcv) =>
      kcv.take(4).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static String _normalizeUrl(String raw) {
    var url = raw.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// 供日志与界面展示的脱敏令牌。
  static String maskToken(String token) {
    if (token.length <= 8) return '••••';
    return '${token.substring(0, 4)}••••${token.substring(token.length - 4)}';
  }

  /// salt 的 Base64（服务端需要它来校验新设备）。
  static String saltB64(List<int> salt) => base64Encode(salt);
}
