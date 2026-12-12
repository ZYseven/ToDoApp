import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/entities/daily_quote.dart';
import '../infrastructure/db/app_database.dart';
import 'core_providers.dart';

/// 「换一句」的偏移量。同一日期内递增，换天自动归零。
final quoteOffsetProvider =
    NotifierProvider<QuoteOffsetController, int>(QuoteOffsetController.new);

class QuoteOffsetController extends Notifier<int> {
  String _day = '';

  @override
  int build() {
    _day = QuoteSelector.formatDate(DateTime.now());
    return 0;
  }

  /// 换一句。同一天内反复切换时顺序稳定、可复现。
  void next() {
    final today = QuoteSelector.formatDate(DateTime.now());
    if (today != _day) {
      _day = today;
      state = 0;
    }
    state = state + 1;
  }

  /// 回到当天默认的那一句。
  void reset() {
    _day = QuoteSelector.formatDate(DateTime.now());
    state = 0;
  }
}

/// 当天应当展示的句子。完全离线，手机与电脑同一天展示同一句。
final dailyQuoteProvider = FutureProvider<DailyQuoteRow?>((ref) async {
  final offset = ref.watch(quoteOffsetProvider);
  final db = ref.watch(databaseProvider);

  final total = await db.quoteCount();
  if (total <= 0) return null;

  final index = QuoteSelector.indexForDateWithOffset(
    DateTime.now(),
    total,
    offset,
  );
  return db.quoteById(index + 1);
});

/// 句库总条数（设置页与调试展示用）。
final quoteTotalProvider = FutureProvider<int>((ref) async {
  return ref.watch(databaseProvider).quoteCount();
});
