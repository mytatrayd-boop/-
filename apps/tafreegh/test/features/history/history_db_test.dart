import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late HistoryDb db;
  setUp(() => db = HistoryDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> add(String id, DateTime at, {bool auto = false}) => db.save(
    videoId: id,
    url: 'https://www.youtube.com/watch?v=$id',
    title: 'عنوان $id',
    isAuto: auto,
    lines: const [
      TranscriptLine.normal('قال تعالى'),
      TranscriptLine.ayah('الْحَمْدُ لِلَّهِ'),
    ],
    now: at,
  );

  test('إضافة ثم قراءة تحفظ كل الحقول وأنواع الأسطر', () async {
    await add('aaaaaaaaaaa', DateTime.utc(2026, 11, 1), auto: true);
    final list = await db.readAll();
    expect(list.items, hasLength(1));
    final t = list.items.single;
    expect(t.videoId, 'aaaaaaaaaaa');
    expect(t.url, contains('aaaaaaaaaaa'));
    expect(t.title, 'عنوان aaaaaaaaaaa');
    expect(t.isAuto, isTrue);
    expect(t.createdAt.toUtc(), DateTime.utc(2026, 11, 1));
    expect(t.lines, const [
      TranscriptLine.normal('قال تعالى'),
      TranscriptLine.ayah('الْحَمْدُ لِلَّهِ'),
    ]);
  });

  test('الترتيب من الأحدث إلى الأقدم', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1));
    await add('b2222222222', DateTime.utc(2026, 3, 1));
    await add('c3333333333', DateTime.utc(2026, 2, 1));
    final ids = (await db.readAll()).items.map((e) => e.videoId).toList();
    expect(ids, ['b2222222222', 'c3333333333', 'a1111111111']);
  });

  test('الحذف يزيل عنصراً واحداً فقط', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1));
    await add('b2222222222', DateTime.utc(2026, 2, 1));
    final items = (await db.readAll()).items;
    await db.deleteById(items.first.id);
    final left = (await db.readAll()).items;
    expect(left.map((e) => e.videoId), ['a1111111111']);
  });

  test('إعادة تفريغ نفس الفيديو تحدّث ولا تكرّر', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1), auto: true);
    await add('a1111111111', DateTime.utc(2026, 2, 1), auto: true);
    final items = (await db.readAll()).items;
    expect(items, hasLength(1));
    expect(items.single.createdAt.toUtc(), DateTime.utc(2026, 2, 1));
  });

  test('النسخة اليدوية لا تُستبدل بتلقائية', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1));
    await db.save(
      videoId: 'a1111111111',
      url: 'u2',
      title: 'عنوان جديد',
      isAuto: true,
      lines: const [TranscriptLine.normal('نص تلقائي')],
      now: DateTime.utc(2026, 2, 1),
    );
    final items = (await db.readAll()).items;
    expect(items, hasLength(1));
    expect(items.single.isAuto, isFalse);
    expect(items.single.title, 'عنوان a1111111111');
    expect(items.single.createdAt.toUtc(), DateTime.utc(2026, 1, 1));
    expect(items.single.lines.first.text, 'قال تعالى');
  });

  test('التلقائية تُستبدل بيدوية، واليدوية بيدوية', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1), auto: true);
    await add('a1111111111', DateTime.utc(2026, 2, 1));
    var items = (await db.readAll()).items;
    expect(items.single.isAuto, isFalse);
    await db.save(
      videoId: 'a1111111111',
      url: 'u',
      title: 'أحدث',
      isAuto: false,
      lines: const [TranscriptLine.normal('x')],
      now: DateTime.utc(2026, 3, 1),
    );
    items = (await db.readAll()).items;
    expect(items.single.title, 'أحدث');
  });

  test('بلا حد للعدد', () async {
    for (var i = 0; i < 250; i++) {
      await add('v${i.toString().padLeft(10, '0')}', DateTime.utc(2026, 1, 1));
    }
    expect((await db.readAll()).items, hasLength(250));
  });

  test('لا تُحفظ أوقات: أعمدة الجدول وJSON الأسطر', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1));
    final cols = db.transcripts.$columns.map((c) => c.name).toSet();
    expect(cols, {
      'id',
      'video_id',
      'url',
      'title',
      'is_auto',
      'lines_json',
      'created_at',
    });
    final raw = (await db.select(db.transcripts).get()).single.linesJson;
    expect(raw, isNot(contains('startMs')));
    expect(raw, isNot(contains('duration')));
    expect(raw, isNot(matches(RegExp(r'\d{1,2}:\d{2}'))));
    expect(raw, '[{"k":0,"t":"قال تعالى"},{"k":1,"t":"الْحَمْدُ لِلَّهِ"}]');
  });

  test('صف تالف يُتخطى ويُعدّ', () async {
    await add('a1111111111', DateTime.utc(2026, 1, 1));
    await db.customStatement(
      "INSERT INTO transcripts (video_id,url,title,is_auto,lines_json,created_at) VALUES ('bad','u','t',0,'{not json',1)",
    );
    final list = await db.readAll();
    expect(list.items, hasLength(1));
    expect(list.skipped, 1);
  });
}
