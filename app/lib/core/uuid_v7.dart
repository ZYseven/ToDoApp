import 'dart:math' as math;
import 'dart:typed_data';

/// UUIDv7 生成器：48 位毫秒时间戳在前，天然按时间有序，
/// 可避免双端各自生成主键时发生碰撞。
class UuidV7 {
  UuidV7._();

  static final math.Random _random = math.Random.secure();

  /// 生成一个 UUIDv7 字符串（36 字符，带连字符）。
  static String generate({int? timestampMs}) {
    final ts = timestampMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    final bytes = Uint8List(16);

    // 48 位时间戳，大端
    bytes[0] = (ts >> 40) & 0xFF;
    bytes[1] = (ts >> 32) & 0xFF;
    bytes[2] = (ts >> 24) & 0xFF;
    bytes[3] = (ts >> 16) & 0xFF;
    bytes[4] = (ts >> 8) & 0xFF;
    bytes[5] = ts & 0xFF;

    // 74 位随机
    for (var i = 6; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }

    // version = 7
    bytes[6] = (bytes[6] & 0x0F) | 0x70;
    // variant = 10xx
    bytes[8] = (bytes[8] & 0x3F) | 0x80;

    return _format(bytes);
  }

  static String _format(Uint8List b) {
    final hex = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) hex.write('-');
      hex.write(b[i].toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  /// 解析 UUIDv7 中内嵌的毫秒时间戳；格式非法时返回 null。
  static int? extractTimestampMs(String id) {
    final clean = id.replaceAll('-', '');
    if (clean.length != 32) return null;
    final tsHex = clean.substring(0, 12);
    final ts = int.tryParse(tsHex, radix: 16);
    return ts;
  }
}
