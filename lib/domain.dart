import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
int now() => DateTime.now().millisecondsSinceEpoch;
DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
String stamp(DateTime d) => d.toIso8601String().substring(0, 10);
String clock(DateTime d) => d.toIso8601String().substring(11, 16);
String pretty(DateTime d) {
  final today = day(DateTime.now());
  return day(d) == today
      ? '今天'
      : day(d) == DateTime(today.year, today.month, today.day + 1)
      ? '明天'
      : '${d.month}月${d.day}日';
}

class Task {
  final Json data;
  Task(this.data);
  factory Task.fresh() => Task({
    'id': const Uuid().v7(),
    'title': '',
    'note': '',
    'created': now(),
    'updated': now(),
    'done': false,
    'deleted': false,
    'dates': <String>[],
    'time': '09:00',
    'repeat': 0,
    'snooze': 0,
  });
  String get id => data['id'];
  String get title => data['title'];
  String get note => data['note'];
  bool get done => data['done'];
  bool get deleted => data['deleted'];
  int get updated => data['updated'];
  List<String> get dates => List<String>.from(data['dates']);
  int get repeat => data['repeat'];
  String get time => data['time'];
  Task patch(Json values) => Task({...data, ...values});
  List<DateTime> occurrences(DateTime from, DateTime until, {int limit = 50}) {
    if (done || deleted) return [];
    final out = <DateTime>{};
    void add(DateTime d) {
      if (!d.isBefore(from) && d.isBefore(until)) out.add(d);
    }

    if (data['snooze'] > 0)
      add(DateTime.fromMillisecondsSinceEpoch(data['snooze']));
    for (final date in dates) {
      final first = DateTime.parse('${date}T$time');
      if (repeat == 0) {
        add(first);
        continue;
      }
      var d = day(first.isAfter(from) ? first : from);
      var count = 0;
      while (d.isBefore(until) && count < limit) {
        if (repeat == 1 ||
            (repeat == 2 && d.weekday <= 5) ||
            (repeat == 3 && first.weekday == d.weekday) ||
            (repeat == 4 && first.day == d.day)) {
          final slot = DateTime(
            d.year,
            d.month,
            d.day,
            first.hour,
            first.minute,
          );
          if (!slot.isBefore(from)) {
            add(slot);
            count++;
          }
        }
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    return (out.toList()..sort()).take(limit).toList();
  }

  DateTime? next(DateTime from) =>
      occurrences(from, DateTime(9999, 12, 31), limit: 1).firstOrNull;
  String get summary {
    final n = next(DateTime.now());
    if (n == null) return dates.isEmpty ? '' : '已到期';
    final count = dates
        .where(
          (e) => DateTime.parse('${e}T$time').millisecondsSinceEpoch >= now(),
        )
        .length;
    return '${count > 1 ? "$count 天 ·" : pretty(n)} ${clock(n)}';
  }
}

Task merge(Task a, Task b) {
  final wins =
      a.updated > b.updated ||
      (a.updated == b.updated &&
          (a.data['device'] as String).compareTo(b.data['device']) > 0);
  final winner = wins ? a : b, other = wins ? b : a;
  if (winner.title == other.title && winner.note == other.note) return winner;
  final text = [
    if (other.title != winner.title) other.title,
    if (other.note != winner.note) other.note,
  ].where((s) => s.isNotEmpty).join('\n');
  if (text.isEmpty || winner.note.contains(text)) return winner;
  return winner.patch({
    'note':
        '${winner.note}\n[冲突保留 · ${DateTime.fromMillisecondsSinceEpoch(other.updated)}]\n$text'
            .trim(),
  });
}

int hashId(String s) => int.parse(
  sha256.convert(utf8.encode(s)).toString().substring(0, 7),
  radix: 16,
);
const repeats = ['不重复', '每天', '工作日', '每周', '每月'];
const quotes = [
  ('行到水穷处，坐看云起时。', '王维 · 终南别业'),
  ('人间有味是清欢。', '苏轼 · 浣溪沙'),
  ('一庭春色恼人来，满地落花红几片。', '魏承班 · 玉楼春'),
  ('山气日夕佳，飞鸟相与还。', '陶渊明 · 饮酒'),
  ('明月松间照，清泉石上流。', '王维 · 山居秋暝'),
  ('竹杖芒鞋轻胜马，谁怕？', '苏轼 · 定风波'),
  ('且将新火试新茶。诗酒趁年华。', '苏轼 · 望江南'),
  ('小楼一夜听春雨，深巷明朝卖杏花。', '陆游 · 临安春雨初霁'),
  ('春水碧于天，画船听雨眠。', '韦庄 · 菩萨蛮'),
  ('星垂平野阔，月涌大江流。', '杜甫 · 旅夜书怀'),
  ('落霞与孤鹜齐飞，秋水共长天一色。', '王勃 · 滕王阁序'),
  ('疏影横斜水清浅，暗香浮动月黄昏。', '林逋 · 山园小梅'),
  ('海上生明月，天涯共此时。', '张九龄 · 望月怀远'),
  ('采菊东篱下，悠然见南山。', '陶渊明 · 饮酒'),
  ('掬水月在手，弄花香满衣。', '于良史 · 春山夜月'),
  ('天意怜幽草，人间重晚晴。', '李商隐 · 晚晴'),
  ('山重水复疑无路，柳暗花明又一村。', '陆游 · 游山西村'),
  ('江流天地外，山色有无中。', '王维 · 汉江临泛'),
  ('纸上得来终觉浅，绝知此事要躬行。', '陆游 · 冬夜读书示子聿'),
  ('长风破浪会有时，直挂云帆济沧海。', '李白 · 行路难'),
  ('云淡风轻近午天，傍花随柳过前川。', '程颢 · 春日偶成'),
  ('清风徐来，水波不兴。', '苏轼 · 赤壁赋'),
  ('绿树阴浓夏日长，楼台倒影入池塘。', '高骈 · 山亭夏日'),
  ('此中有真意，欲辨已忘言。', '陶渊明 · 饮酒'),
];
