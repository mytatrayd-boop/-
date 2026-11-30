import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../history/application/history_providers.dart';
import '../data/downloads_dao.dart';
import 'download_controller.dart';

/// عنصر تنزيل مع حالة وجود ملفه (قد يُحذف خارج التطبيق).
class DownloadEntry {
  const DownloadEntry(this.item, this.exists);
  final SavedDownload item;
  final bool exists;
}

class DownloadEntries {
  const DownloadEntries(this.items, this.skipped);
  final List<DownloadEntry> items;
  final int skipped;

  int get totalBytes => items.fold(0, (s, e) => s + e.item.sizeBytes);
}

/// الأحدث أولاً. فحص الوجود لا يرمي أبداً (ملف مفقود لا ينهار).
final downloadEntriesProvider = StreamProvider.autoDispose<DownloadEntries>((
  ref,
) {
  final db = ref.watch(historyDbProvider);
  final writer = ref.watch(mediaStoreWriterProvider);
  return db.watchDownloads().asyncMap((list) async {
    final entries = <DownloadEntry>[];
    for (final item in list.items) {
      var exists = false;
      try {
        exists = await writer.exists(item.contentUri);
      } catch (_) {}
      entries.add(DownloadEntry(item, exists));
    }
    return DownloadEntries(entries, list.skipped);
  });
});
