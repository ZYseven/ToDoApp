import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'domain.dart';

const os = MethodChannel('astra/os');
const endpoint = 'https://todo.zybytes.space';
String randomKey() {
  final r = Random.secure();
  return List.generate(
    32,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

Database unlock(String path, String key) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) throw StateError('密钥格式错误');
  final db = sqlite3.open(path);
  try {
    db.execute("PRAGMA cipher='sqlcipher'");
    if (db.select('PRAGMA cipher').first.values.first != 'sqlcipher')
      throw StateError('加密引擎不可用');
    db.execute("PRAGMA key='$key'");
    db.execute(
      'PRAGMA secure_delete=ON; PRAGMA temp_store=MEMORY; PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;',
    );
    db.execute(
      'CREATE TABLE IF NOT EXISTS tasks(id TEXT PRIMARY KEY, body TEXT NOT NULL,dirty INTEGER,base INTEGER); CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY,v TEXT);',
    );
    return db;
  } catch (_) {
    db.close();
    rethrow;
  }
}

Future<String> derive(String phrase, String salt) async {
  final bytes = utf8.encode(phrase);
  try {
    final root = await Argon2id(
      parallelism: 1,
      memory: 65536,
      iterations: 3,
      hashLength: 32,
    ).deriveKey(secretKey: SecretKey(bytes), nonce: base64Decode(salt));
    final dek = await Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    ).deriveKey(secretKey: root, info: utf8.encode('astra/v1/dek'));
    return base64Encode(await dek.extractBytes());
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

Future<String> deriveWorker(String phrase, String salt) =>
    Isolate.run(() => derive(phrase, salt));

class Envelope {
  final SecretKey key;
  Envelope(String s) : key = SecretKey(base64Decode(s));
  final aes = AesGcm.with256bits();
  Future<String> proof() async => base64Encode(
    (await Hmac.sha256().calculateMac(
      utf8.encode('astra/v1/check'),
      secretKey: key,
    )).bytes.take(16).toList(),
  );
  Future<String> seal(Task task) async => base64Encode(
    (await aes.encrypt(
      utf8.encode(jsonEncode(task.data)),
      secretKey: key,
      aad: utf8.encode('${task.id}|1'),
    )).concatenation(),
  );
  Future<Task> open(String id, String box) async {
    final bytes = await aes.decrypt(
      SecretBox.fromConcatenation(
        base64Decode(box),
        nonceLength: 12,
        macLength: 16,
      ),
      secretKey: key,
      aad: utf8.encode('$id|1'),
    );
    final t = Task(jsonDecode(utf8.decode(bytes)));
    if (t.id != id) throw const FormatException();
    return t;
  }
}

class Vault {
  final Database db;
  final String dir;
  final http.Client client;
  bool closed = false;
  Vault(this.db, this.dir, {http.Client? transport})
    : client = transport ?? http.Client() {
    if (get('device').isEmpty) set('device', const Uuid().v4());
  }
  static Future<Vault> load() async {
    final root = Platform.isWindows
        ? '${Platform.environment["LOCALAPPDATA"]}/Astra'
        : (await getApplicationSupportDirectory()).path;
    final dir = await Directory('$root/data').create(recursive: true);
    final file = '${dir.path}/vault.db';
    var key = await os.invokeMethod<String>('read');
    if (key == null) {
      if (File(file).existsSync()) throw StateError('密钥缺失');
      key = randomKey();
      await os.invokeMethod('write', key);
    }
    return Vault(unlock(file, key), dir.path);
  }

  String get(String k, [String fallback = '']) =>
      db.select('SELECT v FROM meta WHERE k=?', [k]).firstOrNull?['v'] ??
      fallback;
  void set(String k, String v) =>
      db.execute('INSERT OR REPLACE INTO meta VALUES(?,?)', [k, v]);
  List<Task> all() => db
      .select('SELECT body FROM tasks')
      .map((r) => Task(jsonDecode(r['body'])))
      .toList();
  int get dirty =>
      db.select('SELECT count(*) FROM tasks WHERE dirty=1').first.values.first
          as int;
  void save(Task t) {
    final body = t.patch({
      'updated': max(now(), t.updated + 1),
      'device': get('device'),
    });
    db.execute(
      'INSERT INTO tasks VALUES(?,?,1,0) ON CONFLICT(id) DO UPDATE SET body=excluded.body,dirty=1',
      [t.id, jsonEncode(body.data)],
    );
  }

  void transaction(void Function() f) {
    db.execute('BEGIN IMMEDIATE');
    try {
      f();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<Json> request(
    String url,
    String token,
    String path, [
    Json? body,
  ]) async {
    final uri = Uri.parse('$url/v1/$path');
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty)
      throw '请使用 HTTPS 地址';
    final req = http.Request(body == null ? 'GET' : 'POST', uri)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      });
    if (body != null) req.body = jsonEncode(body);
    final res = await client
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    if (closed) throw '已关闭';
    if (res.statusCode == 401) throw '设备令牌无效';
    if (res.statusCode == 409) throw '同步口令不匹配';
    if (res.statusCode != 200) throw '服务暂不可用';
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<void> connect(String url, String token, String phrase) async {
    if (phrase.length < 12) throw '请使用至少 12 位的同步口令';
    final info = await request(url, token, 'key');
    final salt = info['salt'] as String;
    final secret = await deriveWorker(phrase, salt);
    final proof = await Envelope(secret).proof();
    if (info['kcv'] != null && proof != info['kcv']) throw '同步口令不匹配';
    await request(url, token, 'key', {'kcv': proof});
    transaction(() {
      if (get('salt') != salt) {
        set('cursor', '0');
        db.execute('UPDATE tasks SET base=0,dirty=1');
      }
      set('url', url);
      set('token', token);
      set('salt', salt);
      set('dek', secret);
    });
  }

  Future<void> sync() async {
    final url = get('url'), token = get('token'), cipher = Envelope(get('dek'));
    final proof = await cipher.proof();
    final info = await request(url, token, 'key');
    if (info['salt'] != get('salt') || info['kcv'] != proof) throw '请重新核对同步密钥';
    for (int round = 0; round < 3; round++) {
      while (true) {
        final rows =
            (await request(
                  url,
                  token,
                  'sync/pull?after_seq=${get("cursor", "0")}',
                ))['records']
                as List;
        final tasks = <Task>[];
        for (final r in rows) {
          tasks.add(await cipher.open(r['id'], r['box']));
        }
        if (closed) return;
        transaction(() {
          for (final (i, t) in tasks.indexed) {
            final seq = rows[i]['seq'];
            final local = db.select('SELECT * FROM tasks WHERE id=?', [
              t.id,
            ]).firstOrNull;
            if (local == null || local['base'] < seq) {
              final conflict = local?['dirty'] == 1;
              final value = conflict
                  ? merge(Task(jsonDecode(local!['body'])), t)
                  : t;
              db.execute('INSERT OR REPLACE INTO tasks VALUES(?,?,?,?)', [
                t.id,
                jsonEncode(value.data),
                conflict ? 1 : 0,
                seq,
              ]);
            }
            set('cursor', seq.toString());
          }
        });
        if (rows.length < 200) break;
      }
      bool retry = false;
      final pending = db.select('SELECT * FROM tasks WHERE dirty=1').toList();
      for (int i = 0; i < pending.length; i += 10) {
        final batch = <Json>[], sent = <String, String>{};
        for (final row in pending.skip(i).take(10)) {
          final task = Task(jsonDecode(row['body']));
          sent[task.id] = row['body'];
          batch.add({
            'id': task.id,
            'base': row['base'],
            'box': await cipher.seal(task),
          });
        }
        final result = await request(url, token, 'sync/push', {
          'kcv': proof,
          'records': batch,
        });
        transaction(() {
          (result['accepted'] as Map).forEach(
            (id, seq) => db.execute(
              'UPDATE tasks SET base=?,dirty=CASE WHEN body=? THEN 0 ELSE 1 END WHERE id=?',
              [seq, sent[id], id],
            ),
          );
        });
        if (result['conflicts'].isNotEmpty) retry = true;
      }
      if (!retry) return;
    }
    throw '另一端正在修改，请重试';
  }

  void close() {
    if (closed) return;
    closed = true;
    client.close();
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    db.close();
  }

  Future<void> wipe() async {
    close();
    await os.invokeMethod('clear');
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$dir/vault.db$suffix');
      if (f.existsSync()) {
        final len = f.lengthSync();
        final handle = f.openSync(mode: FileMode.writeOnlyAppend);
        handle.setPositionSync(0);
        final zeros = Uint8List(65536);
        for (int j = 0; j < len; j += zeros.length) {
          handle.writeFromSync(zeros, 0, min(zeros.length, len - j));
        }
        handle.flushSync();
        handle.closeSync();
        f.deleteSync();
      }
    }
    if (Directory(dir).listSync().isEmpty) Directory(dir).deleteSync();
  }
}
