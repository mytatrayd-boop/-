import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/downloads/data/downloads_dao.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<int> add(HistoryDb db, String id, DateTime at, {String? uri}) =>
      db.addDownload(
        videoId: id,
        title: 'عنوان $id',
        fileName: 'عنوان $id.m4a',
        bitrateKbps: 128,
        sizeBytes: 1000,
        durationMs: 60000,
        contentUri: uri ?? 'content://media/$id',
        now: at,
      );

  test('إضافة وقراءة بالأحدث أولاً وكل الحقول', () async {
    final db = HistoryDb(NativeDatabase.memory());
    addTearDown(db.close);
    await add(db, 'a1111111111', DateTime.utc(2026, 1, 1));
    await add(db, 'b2222222222', DateTime.utc(2026, 3, 1));
    final list = (await db.readDownloads()).items;
    expect(list.map((e) => e.videoId), ['b2222222222', 'a1111111111']);
    final d = list.first;
    expect(d.format, 'm4a');
    expect(d.fileName, endsWith('.m4a'));
    expect(d.bitrateKbps, 128);
    expect(d.sizeBytes, 1000);
    expect(d.durationMs, 60000);
    expect(d.contentUri, startsWith('content://'));
    expect(d.url, 'https://www.youtube.com/watch?v=b2222222222');
    expect(d.createdAt.toUtc(), DateTime.utc(2026, 3, 1));
  });

  test('الجدول منفصل: حذف تنزيل لا يمس التفريغ والعكس', () async {
    final db = HistoryDb(NativeDatabase.memory());
    addTearDown(db.close);
    await db.save(
      videoId: 'a1111111111',
      url: 'u',
      title: 't',
      isAuto: false,
      lines: const [TranscriptLine.normal('س')],
    );
    final id = await add(db, 'a1111111111', DateTime.utc(2026, 1, 1));
    await db.deleteDownloadById(id);
    expect((await db.readDownloads()).items, isEmpty);
    expect((await db.readAll()).items, hasLength(1));

    await add(db, 'a1111111111', DateTime.utc(2026, 1, 1));
    await db.deleteById((await db.readAll()).items.single.id);
    expect((await db.readDownloads()).items, hasLength(1));
  });

  test('لا توجد أعمدة أوقات جمل ولا رابط كامل', () async {
    final db = HistoryDb(NativeDatabase.memory());
    addTearDown(db.close);
    expect(db.downloads.$columns.map((c) => c.name).toSet(), {
      'id',
      'video_id',
      'title',
      'file_name',
      'format',
      'bitrate_kbps',
      'size_bytes',
      'duration_ms',
      'content_uri',
      'created_at',
    });
  });

  test('ترقية 1 → 2 تضيف downloads وتبقي transcripts سليمة', () async {
    final db = HistoryDb(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
CREATE TABLE transcripts (
  id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  video_id TEXT NOT NULL UNIQUE,
  url TEXT NOT NULL,
  title TEXT NOT NULL,
  is_auto INTEGER NOT NULL,
  lines_json TEXT NOT NULL,
  created_at INTEGER NOT NULL
)''');
          raw.execute(
            'CREATE INDEX transcripts_created_at ON transcripts (created_at)',
          );
          raw.execute(
            'INSERT INTO transcripts (video_id,url,title,is_auto,lines_json,created_at) '
            '''VALUES ('old11111111','u','قديم',0,'[{"k":0,"t":"سطر"}]',5)''',
          );
          raw.execute('PRAGMA user_version = 1');
        },
      ),
    );
    addTearDown(db.close);
    final t = (await db.readAll()).items;
    expect(t.single.title, 'قديم');
    expect(t.single.lines.single.text, 'سطر');
    expect((await db.readDownloads()).items, isEmpty);
    await add(db, 'new11111111', DateTime.utc(2026, 5, 1));
    expect((await db.readDownloads()).items, hasLength(1));
  });
}
