import 'dart:io';

import 'package:astra/controller.dart';
import 'package:astra/domain.dart';
import 'package:astra/glass.dart';
import 'package:astra/main.dart';
import 'package:astra/vault.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'compact window, capture, calendar drag, undo, responsive split',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('astra-ui');
      final a = Agenda(
        Vault(unlock('${dir.path}/ui.db', randomKey()), dir.path),
      );
      addTearDown(() {
        a.stop();
        a.v.close();
        dir.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 680);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [store.overrideWith((_) => a)],
          child: const Astra(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('新建待办'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '散步');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(a.tasks.single.title, '散步');
      await tester.tap(find.byTooltip('标记完成'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('撤销完成'));
      await tester.pumpAndSettle();
      expect(a.tasks.single.done, false);
      await tester.drag(find.byType(Island), const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(find.byTooltip('上个月'), findsOneWidget);
      await tester.tap(find.text('待办'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(960, 680);
      await tester.pumpAndSettle();
      await tester.tap(find.text('散步'));
      await tester.pumpAndSettle();
      expect(find.text('编辑'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('clock rollover and snooze', () {
    final d = DateTime(2026, 12, 31, 23, 59);
    final task = Task.fresh().patch({
      'dates': ['2026-12-31'],
      'time': '23:58',
      'repeat': 1,
      'snooze': d.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
    });
    expect(task.next(d), DateTime(2027, 1, 1, 0, 29));
  });
}
