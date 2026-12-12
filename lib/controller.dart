import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'domain.dart';
import 'vault.dart';

final store = ChangeNotifierProvider<Agenda>((_) => throw UnimplementedError());
final desktop = Platform.isWindows;

class Agenda extends ChangeNotifier {
  final Vault v;
  Agenda(this.v) {
    reload();
  }
  late List<Task> tasks;
  late int level, theme;
  late bool auto, sound;
  bool syncing = false, asking = false;
  String warning = '', failure = '';
  int dirty = 0;
  bool linked = false;
  final ringing = <Task>[];
  final pending = <String, Timer>{};

  Timer? timer;
  DateTime checked = DateTime.now();
  String get label => syncing
      ? '同步中…'
      : failure.isNotEmpty
      ? '重试同步'
      : !linked
      ? '仅本地'
      : dirty == 0
      ? '已同步'
      : '待同步 $dirty 项';
  void reload() {
    tasks = v.all().where((t) => !t.deleted).toList()
      ..sort((a, b) => b.data['created'].compareTo(a.data['created']));
    dirty = v.dirty;
    linked = v.get('dek').isNotEmpty;
    level = int.parse(v.get('glass', '0'));
    theme = int.parse(v.get('theme', '0'));
    auto = v.get('auto') == 'true';
    sound = v.get('sound', 'true') == 'true';
    ringing.removeWhere((r) => !tasks.any((t) => t.id == r.id && !t.done));
    notifyListeners();
  }

  void pref(String key, Object value) {
    v.set(key, value.toString());
    reload();
  }

  Future<void> start() async {
    if (!desktop) {
      os.setMethodCallHandler((call) async {
        if (call.method == 'wake') await action();
      });
      await action();
      await schedule();
    }
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    if (auto && linked) unawaited(sync());
  }

  void tick() {
    final end = DateTime.now();
    if (desktop) {
      for (final t in tasks) {
        final at = t.next(checked);
        if (at != null &&
            at.isBefore(end) &&
            !ringing.any((r) => r.id == t.id)) {
          ringing.add(t);
          unawaited(reveal());
          if (sound) os.invokeMethod('ring');
          notifyListeners();
        }
      }
    }
    if (checked.minute != end.minute) {
      notifyListeners();
      if (checked.day != end.day) schedule();
    }
    checked = end;
  }

  Future<void> reveal() async {
    await windowManager.setSkipTaskbar(false);
    await windowManager.show();
    await windowManager.restore();
    await windowManager.focus();
  }

  Future<void> action() async {
    final m = await os.invokeMapMethod<String, dynamic>('action');
    if (m == null) return;
    final t = tasks.where((e) => e.id == m['id']).firstOrNull;
    if (t != null && !t.done && m['op'] != 'view')
      await respond(t, m['op'] == 'done');
  }

  Future<void> respond(Task t, bool complete) async {
    ringing.removeWhere((e) => e.id == t.id);
    await save(
      t.patch(
        complete
            ? {'done': true, 'completed': now()}
            : {'snooze': now() + 1800000},
      ),
    );
  }

  void toggle(Task t) {
    if (pending.remove(t.id) case final Timer timer) {
      timer.cancel();
      notifyListeners();
      return;
    }
    if (t.done) {
      save(t.patch({'done': false, 'completed': null}));
      return;
    }
    pending[t.id] = Timer(const Duration(milliseconds: 350), () {
      pending.remove(t.id);
      respond(t, true);
    });
    notifyListeners();
  }

  Future<void> save(Task t, {bool ask = false}) async {
    pending.remove(t.id)?.cancel();
    v.save(t);
    reload();
    if (!desktop) {
      await os.invokeMethod('cancel', t.id);
      await schedule(request: ask);
    }
  }

  Future<void> schedule({bool request = false}) async {
    if (desktop || v.closed) return;
    try {
      final plan = <String, Json>{};
      final from = DateTime.now();
      final slots = <(DateTime, Task)>[];
      for (final t in tasks) {
        final dates = t.occurrences(
          from,
          from.add(const Duration(days: 14)),
          limit: 10,
        );
        if (dates.isEmpty && t.next(from) != null) dates.add(t.next(from)!);
        for (final d in dates) {
          slots.add((d, t));
        }
      }
      slots.sort((a, b) => a.$1.compareTo(b.$1));
      for (final (at, t) in slots.take(450)) {
        var id = hashId('${t.id}:${at.millisecondsSinceEpoch}');
        while (plan.containsKey('$id')) {
          id++;
        }
        plan['$id'] = {
          'task': t.id,
          'time': at.millisecondsSinceEpoch,
          'label': t.title,
          'rule': jsonEncode({
            'repeat': t.repeat,
            'dates': t.dates,
            'time': t.time,
          }),
        };
      }
      if (request && plan.isNotEmpty && !asking) {
        asking = true;
        try {
          await os.invokeMethod('request');
        } finally {
          asking = false;
        }
      }
      if (v.closed) return;
      final status = await os.invokeMapMethod('status');
      warning = plan.isEmpty
          ? ''
          : status?['notify'] != true
          ? '提醒已保存 · 点此开启通知'
          : status?['exact'] != true
          ? '提醒可能延迟 · 点此授权精准闹钟'
          : status?['power'] != true
          ? '后台提醒可能受限 · 点此允许后台运行'
          : slots.length > 450
          ? '提醒数量较多，已优先安排最近 450 次'
          : '';
      await os.invokeMethod('plan', jsonEncode(plan));
    } catch (_) {
      warning = '系统提醒安排失败 · 轻点重试';
    }
    notifyListeners();
  }

  Future<void> sync({String? url, String? token, String? phrase}) async {
    if (syncing) return;
    syncing = true;
    failure = '';
    notifyListeners();
    try {
      if (url != null) await v.connect(url, token!, phrase!);
      await v.sync();
    } catch (e) {
      failure = e is String ? e : '同步未完成，请检查网络后重试';
    } finally {
      syncing = false;
      if (!v.closed) {
        reload();
        if (!desktop) {
          for (final t in v.all().where((t) => t.done || t.deleted)) {
            await os.invokeMethod('cancel', t.id);
          }
          await schedule(request: url != null);
        }
      }
    }
  }

  void stop() {
    timer?.cancel();
    for (final task in tasks.where((t) => pending.containsKey(t.id))) {
      v.save(task.patch({'done': true, 'completed': now()}));
    }
    for (final t in pending.values) {
      t.cancel();
    }
    pending.clear();
  }
}
