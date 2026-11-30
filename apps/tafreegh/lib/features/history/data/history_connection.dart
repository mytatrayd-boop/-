import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// اتصال القاعدة المحلية على الجهاز (فتح كسول عند أول استخدام).
QueryExecutor openHistoryConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    return NativeDatabase.createInBackground(
      File(p.join(dir.path, 'history.sqlite')),
    );
  });
}
