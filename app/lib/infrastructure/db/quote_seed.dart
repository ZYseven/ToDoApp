import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'app_database.dart';

/// 每日一句的离线灌库。
///
/// 句库随应用打包（`assets/quotes/quotes.json`），只在本地库为空或条数变化时
/// 重灌一次，全程不联网。
class QuoteSeed {
  const QuoteSeed._();

  static const String assetPath = 'assets/quotes/quotes.json';

  /// 灌库。返回最终句库条数。
  static Future<int> ensureSeeded(AppDatabase db) async {
    final raw = await rootBundle.loadString(assetPath);
    final decoded = jsonDecode(raw) as List<dynamic>;

    final existing = await db.quoteCount();
    if (existing == decoded.length) return existing;

    final rows = <DailyQuotesCompanion>[];
    for (final item in decoded) {
      final map = item as Map<String, dynamic>;
      rows.add(
        DailyQuotesCompanion(
          id: Value((map['id'] as num).toInt()),
          content: Value((map['content'] as String?) ?? ''),
          source: Value((map['source'] as String?) ?? ''),
          author: Value((map['author'] as String?) ?? ''),
          category: Value((map['category'] as String?) ?? 'literature'),
        ),
      );
    }

    await db.replaceQuotes(rows);
    return rows.length;
  }
}
