import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// 一条记录的加密信封，与服务端 `sync_records` 表结构对应。
class EncryptedEnvelope {
  const EncryptedEnvelope({
    required this.recordId,
    required this.schemaVersion,
    required this.ciphertextB64,
    required this.nonceB64,
  });

  final String recordId;
  final int schemaVersion;

  /// AES-256-GCM 密文（含 16 字节 AuthTag）。
  final String ciphertextB64;

  /// 12 字节随机 Nonce。
  final String nonceB64;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'record_id': recordId,
        'schema_version': schemaVersion,
        'ciphertext_b64': ciphertextB64,
        'nonce_b64': nonceB64,
      };
}

/// 由主同步口令派生出的子密钥组。
class DerivedKeys {
  DerivedKeys({
    required List<int> dataEncryptionKey,
    required List<int> keyCheckValue,
  })  : _dek = Uint8List.fromList(dataEncryptionKey),
        _kcv = Uint8List.fromList(keyCheckValue);

  final Uint8List _dek;
  final Uint8List _kcv;

  /// 32 字节数据加密密钥，只用于加密待办 JSON 载荷。
  List<int> get dek => List<int>.unmodifiable(_dek);

  /// 16 字节密钥校验值。
  List<int> get kcv => List<int>.unmodifiable(_kcv);

  String get kcvB64 => base64Encode(_kcv);

  /// 显式擦除敏感字节，减少内存驻留窗口。
  void wipe() {
    _dek.fillRange(0, _dek.length, 0);
    _kcv.fillRange(0, _kcv.length, 0);
  }
}

/// 端到端加密引擎。
///
/// 密钥体系：
/// 1. 主同步口令（或 32 字节恢复密钥）永不离开客户端。
/// 2. Argon2id（m=64MB, t=3, p=1）从口令 + 16 字节 salt 派生 32 字节 Master Key。
/// 3. HKDF-SHA256 从 Master Key 拆分出 DEK（32 字节）。
/// 4. KCV = HMAC-SHA256(DEK, 固定常量) 截断至 16 字节，存服务端用于校验口令。
/// 5. 单条记录 AES-256-GCM + 每次随机 96-bit nonce，
///    AAD = `record_id + "|" + schema_version`，防止密文被恶意调包。
class CryptoEngine {
  CryptoEngine({Cryptography? cryptography})
      : _crypto = cryptography ?? Cryptography.instance;

  /// 保留注入点，便于测试替换底层实现；算法实例目前直接用包提供的构造器。
  // ignore: unused_field
  final Cryptography _crypto;

  static const int saltLength = 16;
  static const int masterKeyLength = 32;
  static const int dekLength = 32;
  static const int kcvLength = 16;
  static const int nonceLength = 12;
  static const int schemaVersion = 1;

  /// Argon2id 参数（PRD 指定）。
  static const int argon2MemoryKiB = 64 * 1024;
  static const int argon2Iterations = 3;
  static const int argon2Parallelism = 1;

  static const String _kcvConstant = 'todo-glass/kcv/v1';
  static const String _hkdfInfoDek = 'todo-glass/dek/v1';

  static final math.Random _random = math.Random.secure();

  /// 生成随机 salt。
  static List<int> generateSalt() => _randomBytes(saltLength);

  /// 生成 32 字节恢复密钥。
  static List<int> generateRecoveryKey() => _randomBytes(masterKeyLength);

  static List<int> _randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  /// 由口令派生密钥组。
  Future<DerivedKeys> deriveFromPassphrase({
    required String passphrase,
    required List<int> salt,
  }) async {
    final algorithm = Argon2id(
      memory: argon2MemoryKiB,
      iterations: argon2Iterations,
      parallelism: argon2Parallelism,
      hashLength: masterKeyLength,
    );
    final masterKey = await algorithm.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final masterBytes = Uint8List.fromList(await masterKey.extractBytes());
    try {
      return await _splitMasterKey(masterBytes, salt);
    } finally {
      masterBytes.fillRange(0, masterBytes.length, 0);
    }
  }

  /// 由 32 字节恢复密钥派生密钥组。恢复密钥本身已是高熵随机数，
  /// 不再经过 Argon2id，但仍走同一套 HKDF 拆分，保证两条路径产出同构的子密钥。
  Future<DerivedKeys> deriveFromRecoveryKey({
    required List<int> recoveryKey,
    required List<int> salt,
  }) async {
    if (recoveryKey.length != masterKeyLength) {
      throw ArgumentError('恢复密钥必须为 $masterKeyLength 字节');
    }
    final masterBytes = Uint8List.fromList(recoveryKey);
    try {
      return await _splitMasterKey(masterBytes, salt);
    } finally {
      masterBytes.fillRange(0, masterBytes.length, 0);
    }
  }

  Future<DerivedKeys> _splitMasterKey(
    Uint8List masterBytes,
    List<int> salt,
  ) async {
    final hkdf = Hkdf(
      hmac: Hmac.sha256(),
      outputLength: dekLength,
    );
    final dekSecret = await hkdf.deriveKey(
      secretKey: SecretKey(masterBytes),
      nonce: salt,
      info: utf8.encode(_hkdfInfoDek),
    );
    final dek = Uint8List.fromList(await dekSecret.extractBytes());

    final hmac = Hmac.sha256();
    final mac = await hmac.calculateMac(
      utf8.encode(_kcvConstant),
      secretKey: SecretKey(dek),
    );
    final kcv = Uint8List.fromList(mac.bytes.sublist(0, kcvLength));

    return DerivedKeys(dataEncryptionKey: dek, keyCheckValue: kcv);
  }

  /// 比对 KCV，用于在输入错误口令时立刻拒绝，避免用错密钥污染同步数据。
  static bool kcvMatches(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// 加密单条记录。
  Future<EncryptedEnvelope> encryptRecord({
    required String recordId,
    required Map<String, dynamic> payload,
    required List<int> dek,
    int schemaVersion = CryptoEngine.schemaVersion,
  }) async {
    final plaintext = utf8.encode(canonicalJson(payload));
    final nonce = _randomBytes(nonceLength);
    final aad = utf8.encode('$recordId|$schemaVersion');

    final algorithm = AesGcm.with256bits();
    final box = await algorithm.encrypt(
      plaintext,
      secretKey: SecretKey(dek),
      nonce: nonce,
      aad: aad,
    );

    return EncryptedEnvelope(
      recordId: recordId,
      schemaVersion: schemaVersion,
      ciphertextB64: base64Encode(box.concatenation(nonce: false)),
      nonceB64: base64Encode(nonce),
    );
  }

  /// 解密单条记录。AAD 校验失败或 AuthTag 不匹配会抛出 [SecretBoxAuthenticationError]。
  Future<Map<String, dynamic>> decryptRecord({
    required String recordId,
    required int schemaVersion,
    required String ciphertextB64,
    required String nonceB64,
    required List<int> dek,
  }) async {
    final algorithm = AesGcm.with256bits();
    final cipherBytes = base64Decode(ciphertextB64);
    final nonce = base64Decode(nonceB64);
    final mac = Mac(cipherBytes.sublist(cipherBytes.length - 16));
    final cipherText = cipherBytes.sublist(0, cipherBytes.length - 16);

    final box = SecretBox(
      cipherText,
      nonce: nonce,
      mac: mac,
    );
    final clear = await algorithm.decrypt(
      box,
      secretKey: SecretKey(dek),
      aad: utf8.encode('$recordId|$schemaVersion'),
    );
    return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  }

  /// 规范化 JSON：键按字典序排序、紧凑无空白，保证同一明文得到同一字节串。
  static String canonicalJson(Object? value) {
    final buffer = StringBuffer();
    _writeCanonical(value, buffer);
    return buffer.toString();
  }

  static void _writeCanonical(Object? value, StringBuffer out) {
    if (value == null) {
      out.write('null');
    } else if (value is bool || value is num) {
      out.write(value.toString());
    } else if (value is String) {
      out.write(jsonEncode(value));
    } else if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _writeCanonical(value[i], out);
      }
      out.write(']');
    } else if (value is Map) {
      final keys = value.keys.map((e) => e.toString()).toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _writeCanonical(value[keys[i]], out);
      }
      out.write('}');
    } else {
      out.write(jsonEncode(value.toString()));
    }
  }
}

/// 恢复密钥的文本编解码。
///
/// 采用 Crockford Base32（去掉易混淆字符），按 4 字符分组，便于抄写与核对。
class RecoveryKeyCodec {
  const RecoveryKeyCodec._();

  static const String _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// 把 32 字节恢复密钥编码为分组文本。
  static String encode(List<int> bytes) {
    final chars = <String>[];
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        chars.add(_alphabet[(buffer >> bits) & 0x1F]);
      }
    }
    if (bits > 0) {
      chars.add(_alphabet[(buffer << (5 - bits)) & 0x1F]);
    }
    final joined = chars.join();
    final groups = <String>[];
    for (var i = 0; i < joined.length; i += 4) {
      groups.add(joined.substring(i, (i + 4).clamp(0, joined.length)));
    }
    return groups.join('-');
  }

  /// 把分组文本解码回 32 字节；格式非法或长度不符时返回 null。
  static List<int>? decode(String text) {
    final normalized = text
        .toUpperCase()
        .replaceAll(RegExp(r'[\s\-]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    if (normalized.isEmpty) return null;

    final bytes = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in normalized.split('')) {
      final index = _alphabet.indexOf(ch);
      if (index < 0) return null;
      buffer = (buffer << 5) | index;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        bytes.add((buffer >> bits) & 0xFF);
      }
    }
    if (bytes.length != CryptoEngine.masterKeyLength) return null;
    return bytes;
  }
}
