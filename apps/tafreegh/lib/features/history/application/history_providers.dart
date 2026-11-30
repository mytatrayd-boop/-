import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/history_connection.dart';
import '../data/history_db.dart';

final historyDbProvider = Provider<HistoryDb>((ref) {
  final db = HistoryDb(openHistoryConnection());
  ref.onDispose(db.close);
  return db;
});

final historyListProvider = StreamProvider<HistoryList>(
  (ref) => ref.watch(historyDbProvider).watchAll(),
);

/// آخر تبويب مفتوح في شاشة السجل (للجلسة فقط): 0 التفريغات، 1 التنزيلات.
class HistoryTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void select(int i) => state = i;
}

final historyTabProvider = NotifierProvider<HistoryTabNotifier, int>(
  HistoryTabNotifier.new,
);
