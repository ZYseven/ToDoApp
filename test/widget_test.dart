import 'dart:io';

import 'package:astra/domain.dart';
import 'package:astra/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('encrypted pages and key isolation', () {
    final dir = Directory.systemTemp.createTempSync('astra-test');
    final file = '${dir.path}/vault.db', key = randomKey();
    final v = Vault(unlock(file, key), dir.path);
    expect(v.db.select('PRAGMA secure_delete').first.values.first, 1);
    v.save(Task.fresh().patch({'title': 'PRIVATE-TASK-XYZ'}));
    v.close();
    expect(
      String.fromCharCodes(File(file).readAsBytesSync()),
      isNot(contains('PRIVATE-TASK-XYZ')),
    );
    expect(() => unlock(file, randomKey()), throwsA(isA<SqliteException>()));
    final b = Vault(unlock(file, key), dir.path);
    expect(b.all().single.title, 'PRIVATE-TASK-XYZ');
    b.close();
    dir.deleteSync(recursive: true);
  });
  test('nonce and AAD', () async {
    final k = Envelope('AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=');
    final t = Task.fresh();
    final a = await k.seal(t);
    expect(await k.seal(t), isNot(a));
    expect((await k.open(t.id, a)).id, t.id);
    await expectLater(k.open('swap', a), throwsA(anything));
  });
  test('discrete, weekday and monthly reminders', () {
    final a = Task.fresh().patch({
      'dates': ['2026-12-12', '2026-12-14'],
    });
    expect(
      a.occurrences(DateTime(2026, 12, 12), DateTime(2026, 12, 15)).length,
      2,
    );
    expect(
      a.patch({'repeat': 2}).next(DateTime(2026, 12, 12)),
      DateTime(2026, 12, 14, 9),
    );
    expect(
      a
          .patch({
            'repeat': 4,
            'dates': ['2026-01-31'],
          })
          .next(DateTime(2026, 2)),
      DateTime(2026, 3, 31, 9),
    );
    expect(a.patch({'done': true}).next(DateTime(2026)), isNull);
  });
  test('equal timestamp preserves competing text', () {
    final a = Task.fresh().patch({'title': '甲', 'device': 'a'});
    final b = a.patch({'title': '乙', 'device': 'b'});
    expect(merge(a, b).note, contains('甲'));
    expect(merge(a, b).data, merge(b, a).data);
  });
}
