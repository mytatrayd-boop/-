import 'package:drift/drift.dart';

import '../../history/data/history_db.dart';

/// تنزيل محفوظ جاهز للعرض.
class SavedDownload {
  const SavedDownload({
    required this.id,
    required this.videoId,
    required this.title,
    required this.fileName,
    required this.format,
    required this.bitrateKbps,
    required this.sizeBytes,
    required this.durationMs,
    required this.contentUri,
    required this.createdAt,
  });

  final int id;
  final String videoId;
  final String title;
  final String fileName;
  final String format;
  final int bitrateKbps;
  final int sizeBytes;
  final int? durationMs;
  final String contentUri;
  final DateTime createdAt;

  String get url => 'https://www.youtube.com/watch?v=$videoId';
  String get mime => 'audio/mp4';
}

class DownloadList {
  const DownloadList(this.items, this.skipped);
  final List<SavedDownload> items;
  final int skipped;
}

extension DownloadsQueries on HistoryDb {
  Future<int> addDownload({
    required String videoId,
    required String title,
    required String fileName,
    required int bitrateKbps,
    required int sizeBytes,
    required int? durationMs,
    required String contentUri,
    String format = 'm4a',
    DateTime? now,
  }) {
    return into(downloads).insert(
      DownloadsCompanion.insert(
        videoId: videoId,
        title: title,
        fileName: fileName,
        format: format,
        bitrateKbps: bitrateKbps,
        sizeBytes: sizeBytes,
        durationMs: Value(durationMs),
        contentUri: contentUri,
        createdAt: (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
      ),
    );
  }

  SimpleSelectStatement<$DownloadsTable, Download> _newestFirst() =>
      select(downloads)..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);

  Stream<DownloadList> watchDownloads() =>
      _newestFirst().watch().map(_toDownloads);

  Future<DownloadList> readDownloads() async =>
      _toDownloads(await _newestFirst().get());

  Future<List<String>> downloadFileNames() async => [
    for (final d in await select(downloads).get()) d.fileName,
  ];

  /// يحذف صف السجل فقط (الملف يُحذف من MediaStore بشكل منفصل).
  Future<int> deleteDownloadById(int id) =>
      (delete(downloads)..where((t) => t.id.equals(id))).go();

  DownloadList _toDownloads(List<Download> rows) {
    final items = <SavedDownload>[];
    var skipped = 0;
    for (final r in rows) {
      try {
        items.add(
          SavedDownload(
            id: r.id,
            videoId: r.videoId,
            title: r.title,
            fileName: r.fileName,
            format: r.format,
            bitrateKbps: r.bitrateKbps,
            sizeBytes: r.sizeBytes,
            durationMs: r.durationMs,
            contentUri: r.contentUri,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r.createdAt,
              isUtc: true,
            ).toLocal(),
          ),
        );
      } catch (_) {
        skipped++;
      }
    }
    return DownloadList(items, skipped);
  }
}
