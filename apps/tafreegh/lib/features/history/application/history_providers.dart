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
