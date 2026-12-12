import 'dart:convert';

import 'package:http/http.dart' as http;

/// 同步服务异常基类。
class SyncException implements Exception {
  const SyncException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'SyncException($statusCode): $message';
}

/// 令牌无效（401）。
class SyncUnauthorized extends SyncException {
  const SyncUnauthorized(super.message) : super(statusCode: 401);
}

/// 密钥校验值不匹配或账号未初始化（403 / 409）。
class SyncForbidden extends SyncException {
  const SyncForbidden(super.message, {super.statusCode});
}

/// 服务端不可用或返回了无法解析的内容。
class SyncUnavailable extends SyncException {
  const SyncUnavailable(super.message, {super.statusCode});
}

/// 服务端返回的一条记录版本。
class RemoteRecord {
  const RemoteRecord({
    required this.serverSeq,
    required this.recordId,
    required this.schemaVersion,
    required this.ciphertextB64,
    required this.nonceB64,
    required this.updatedAt,
    required this.deviceId,
    required this.deleted,
  });

  factory RemoteRecord.fromJson(Map<String, dynamic> json) => RemoteRecord(
        serverSeq: json['server_seq'] as int,
        recordId: json['record_id'] as String,
        schemaVersion: json['schema_version'] as int,
        ciphertextB64: json['ciphertext_b64'] as String,
        nonceB64: json['nonce_b64'] as String,
        updatedAt: json['updated_at'] as int,
        deviceId: json['device_id'] as String,
        deleted: (json['deleted'] as bool?) ?? false,
      );

  final int serverSeq;
  final String recordId;
  final int schemaVersion;
  final String ciphertextB64;
  final String nonceB64;
  final int updatedAt;
  final String deviceId;
  final bool deleted;
}

/// 待推送的一条记录。
class OutgoingRecord {
  const OutgoingRecord({
    required this.recordId,
    required this.baseServerSeq,
    required this.schemaVersion,
    required this.ciphertextB64,
    required this.nonceB64,
    required this.updatedAt,
    required this.deviceId,
    required this.deleted,
  });

  final String recordId;
  final int baseServerSeq;
  final int schemaVersion;
  final String ciphertextB64;
  final String nonceB64;
  final int updatedAt;
  final String deviceId;
  final bool deleted;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'record_id': recordId,
        'base_server_seq': baseServerSeq,
        'schema_version': schemaVersion,
        'ciphertext_b64': ciphertextB64,
        'nonce_b64': nonceB64,
        'updated_at': updatedAt,
        'device_id': deviceId,
        'deleted': deleted,
      };
}

/// 增量拉取结果。
class PullResult {
  const PullResult({
    required this.records,
    required this.nextCursor,
    required this.hasMore,
    required this.serverSeq,
  });

  final List<RemoteRecord> records;
  final int nextCursor;
  final bool hasMore;
  final int serverSeq;
}

/// 推送结果。
class PushResult {
  const PushResult({
    required this.accepted,
    required this.conflicts,
    required this.serverSeq,
  });

  /// recordId → 服务端确认的版本号。
  final Map<String, int> accepted;

  /// recordId → 服务端当前持有的版本（乐观锁冲突）。
  final Map<String, RemoteRecord> conflicts;

  final int serverSeq;
}

/// 账号状态。
class AccountStatus {
  const AccountStatus({required this.initialized, this.saltB64});

  final bool initialized;
  final String? saltB64;
}

/// 零知识同步服务的 HTTP 客户端。
///
/// 服务端只保存密文：这里发出的每个请求体里都不含任何明文字段。
class SyncApiClient {
  SyncApiClient({
    required String baseUrl,
    required String token,
    required String kcvB64,
    http.Client? httpClient,
  })  : _baseUrl = _normalize(baseUrl),
        _token = token,
        _kcvB64 = kcvB64,
        _http = httpClient ?? http.Client();

  final String _baseUrl;
  final String _token;
  final String _kcvB64;
  final http.Client _http;

  static const Duration _timeout = Duration(seconds: 20);

  static String _normalize(String url) {
    var out = url.trim();
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  Map<String, String> get _headers => <String, String>{
        'Authorization': 'Bearer $_token',
        'X-Sync-Kcv': _kcvB64,
        'Content-Type': 'application/json; charset=utf-8',
      };

  Future<AccountStatus> fetchAccount() async {
    final json = await _get('/v1/account');
    return AccountStatus(
      initialized: (json['initialized'] as bool?) ?? false,
      saltB64: json['salt_b64'] as String?,
    );
  }

  Future<AccountStatus> initAccount({
    required String saltB64,
    required String kcvB64,
  }) async {
    final json = await _post('/v1/account', <String, dynamic>{
      'salt_b64': saltB64,
      'kcv_b64': kcvB64,
    });
    return AccountStatus(
      initialized: (json['initialized'] as bool?) ?? true,
      saltB64: json['salt_b64'] as String?,
    );
  }

  Future<bool> verifyKcv(String kcvB64) async {
    final json = await _post('/v1/account/verify', <String, dynamic>{
      'kcv_b64': kcvB64,
    });
    return (json['matched'] as bool?) ?? false;
  }

  Future<PullResult> pull({required int since, int limit = 200}) async {
    final json = await _get('/v1/records?since=$since&limit=$limit');
    final raw = (json['records'] as List<dynamic>?) ?? const <dynamic>[];
    return PullResult(
      records: raw
          .map((e) => RemoteRecord.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      nextCursor: (json['next_cursor'] as int?) ?? since,
      hasMore: (json['has_more'] as bool?) ?? false,
      serverSeq: (json['server_seq'] as int?) ?? since,
    );
  }

  Future<PushResult> push(List<OutgoingRecord> records) async {
    final json = await _post('/v1/records/push', <String, dynamic>{
      'records': records.map((r) => r.toJson()).toList(growable: false),
    });

    final accepted = <String, int>{};
    for (final item in (json['accepted'] as List<dynamic>? ?? const <dynamic>[])) {
      final map = item as Map<String, dynamic>;
      accepted[map['record_id'] as String] = map['server_seq'] as int;
    }

    final conflicts = <String, RemoteRecord>{};
    for (final item
        in (json['conflicts'] as List<dynamic>? ?? const <dynamic>[])) {
      final map = item as Map<String, dynamic>;
      conflicts[map['record_id'] as String] =
          RemoteRecord.fromJson(map['server'] as Map<String, dynamic>);
    }

    return PushResult(
      accepted: accepted,
      conflicts: conflicts,
      serverSeq: (json['server_seq'] as int?) ?? 0,
    );
  }

  void dispose() => _http.close();

  Future<Map<String, dynamic>> _get(String path) async {
    final uri = Uri.parse('$_baseUrl$path');
    return _send(() => _http.get(uri, headers: _headers).timeout(_timeout));
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) {
    final uri = Uri.parse('$_baseUrl$path');
    return _send(
      () => _http
          .post(uri, headers: _headers, body: jsonEncode(body))
          .timeout(_timeout),
    );
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    http.Response response;
    try {
      response = await request();
    } catch (e) {
      throw SyncUnavailable('无法连接同步服务：$e');
    }

    switch (response.statusCode) {
      case 200:
      case 201:
        break;
      case 401:
        throw SyncUnauthorized(_detail(response) ?? '访问令牌无效');
      case 403:
        throw SyncForbidden(_detail(response) ?? '密钥校验值不匹配',
            statusCode: 403);
      case 409:
        throw SyncForbidden(_detail(response) ?? '同步账号状态冲突',
            statusCode: 409);
      default:
        throw SyncUnavailable(
          '同步服务返回 ${response.statusCode}：${_detail(response) ?? ''}',
          statusCode: response.statusCode,
        );
    }

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      throw const SyncUnavailable('响应格式异常');
    } on SyncException {
      rethrow;
    } catch (e) {
      throw SyncUnavailable('响应解析失败：$e');
    }
  }

  static String? _detail(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {}
    return null;
  }
}
