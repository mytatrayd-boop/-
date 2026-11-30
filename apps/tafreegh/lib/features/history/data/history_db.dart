import 'dart:convert';

import 'package:drift/drift.dart';

import '../../transcribe/domain/transcript_line.dart';

part 'history_db.g.dart';

/// جدول التفريغات المحفوظة. لا أوقات ولا ترجمة خام (ARCHITECTURE §7).
@TableIndex(name: 'transcripts_created_at', columns: {#createdAt})
class Transcripts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get videoId => text().unique()();
  TextColumn get url => text()();
  TextColumn get title => text()();

  /// true = ترجمة تلقائية، false = يدوية.
  BoolColumn get isAuto => boolean()();

  /// JSON: [{"k":0|1,"t":"..."}] حيث 0 عادي و1 آية. بلا أوقات.
  TextColumn get linesJson => text()();

  /// UTC بالمللي ثانية.
  IntColumn get createdAt => integer()();
}

/// تفريغ محفوظ جاهز للعرض.
class SavedTranscript {
  const SavedTranscript({
    required this.id,
    required this.videoId,
    required this.url,
    required this.title,
    required this.isAuto,
    required this.lines,
    required this.createdAt,
  });

  final int id;
  final String videoId;
  final String url;
  final String title;
  final bool isAuto;
  final List<TranscriptLine> lines;
  final DateTime createdAt;
}

String encodeLines(List<TranscriptLine> lines) => jsonEncode([
  for (final l in lines) {'k': l.kind == LineKind.ayah ? 1 : 0, 't': l.text},
]);

List<TranscriptLine> decodeLines(String json) {
  final list = jsonDecode(json) as List<dynamic>;
  return [
    for (final e in list)
      TranscriptLine(
        (e as Map<String, dynamic>)['k'] == 1 ? LineKind.ayah : LineKind.normal,
        e['t'] as String,
      ),
  ];
}

@DriftDatabase(tables: [Transcripts])
class HistoryDb extends _$HistoryDb {
  HistoryDb(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    // مسار الترقية المستقبلي: يُضاف هنا عند رفع schemaVersion.
    onUpgrade: (m, from, to) async {},
  );

  /// يحفظ تفريغاً؛ إعادة تفريغ نفس الفيديو تحدّث السجل الموجود.
  Future<int> save({
    required String videoId,
    required String url,
    required String title,
    required bool isAuto,
    required List<TranscriptLine> lines,
    DateTime? now,
  }) {
    return into(transcripts).insert(
      onConflict: DoUpdate(
        (_) => TranscriptsCompanion.custom(
          url: Constant(url),
          title: Constant(title),
          isAuto: Constant(isAuto),
          linesJson: Constant(encodeLines(lines)),
          createdAt: Constant(
            (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
          ),
        ),
        target: [transcripts.videoId],
      ),
      TranscriptsCompanion.insert(
        videoId: videoId,
        url: url,
        title: title,
        isAuto: isAuto,
        linesJson: encodeLines(lines),
        createdAt: (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
      ),
    );
  }

  /// الأحدث أولاً. العناصر التالفة تُتخطى ويُعدّ عددها في [skipped].
  Stream<HistoryList> watchAll() {
    final q = select(transcripts)
      ..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    return q.watch().map(_toList);
  }

  Future<HistoryList> readAll() async {
    final q = select(transcripts)
      ..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    return _toList(await q.get());
  }

  HistoryList _toList(List<Transcript> rows) {
    final items = <SavedTranscript>[];
    var skipped = 0;
    for (final r in rows) {
      try {
        items.add(
          SavedTranscript(
            id: r.id,
            videoId: r.videoId,
            url: r.url,
            title: r.title,
            isAuto: r.isAuto,
            lines: decodeLines(r.linesJson),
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
    return HistoryList(items, skipped);
  }

  Future<int> deleteById(int id) =>
      (delete(transcripts)..where((t) => t.id.equals(id))).go();
}

class HistoryList {
  const HistoryList(this.items, this.skipped);
  final List<SavedTranscript> items;
  final int skipped;
}
