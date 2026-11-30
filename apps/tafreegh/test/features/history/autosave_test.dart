import 'package:flutter/foundation.dart' show debugPrint;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/features/history/application/history_providers.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:tafreegh/features/quran/data/quran_repository.dart';
import 'package:tafreegh/features/transcribe/application/transcribe_controller.dart';
import 'package:tafreegh/features/transcribe/data/caption_source.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

class _Src implements CaptionSource {
  _Src(this.fail);
  final bool fail;
  @override
  Future<CaptionTrack> fetch(String videoId) async {
    if (fail) throw const OfflineFailure();
    return CaptionTrack(
      videoId: videoId,
      title: 'عنوان',
      segments: const [
        CaptionSegment(text: 'مرحبا بكم.', startMs: 0, durationMs: 1000),
      ],
      isAuto: true,
      languageCode: 'ar',
    );
  }
}

class _Repo extends QuranRepository {
  @override
  Future<List<TranscriptLine>> annotate(List<String> s) async => [
    for (final x in s) TranscriptLine.normal(x),
  ];
}

class _FailingDb extends HistoryDb {
  _FailingDb() : super(NativeDatabase.memory());
  int attempts = 0;
  @override
  Future<int> save({
    required String videoId,
    required String url,
    required String title,
    required bool isAuto,
    required List<TranscriptLine> lines,
    DateTime? now,
  }) async {
    attempts++;
    throw StateError('disk full');
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  ProviderContainer make(HistoryDb db, {bool fail = false}) {
    final c = ProviderContainer(
      overrides: [
        historyDbProvider.overrideWithValue(db),
        captionSourceProvider.overrideWithValue(_Src(fail)),
        quranRepositoryProvider.overrideWithValue(_Repo()),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('النجاح يحفظ تلقائياً في السجل', () async {
    final db = HistoryDb(NativeDatabase.memory());
    addTearDown(db.close);
    final c = make(db);
    await c
        .read(transcribeControllerProvider.notifier)
        .start('https://youtu.be/dQw4w9WgXcQ');
    expect(c.read(transcribeControllerProvider), isA<TranscribeSuccess>());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final items = (await db.readAll()).items;
    expect(items, hasLength(1));
    expect(items.single.videoId, 'dQw4w9WgXcQ');
    expect(items.single.url, contains('dQw4w9WgXcQ'));
    expect(items.single.isAuto, isTrue);
    expect(items.single.lines.single.text, 'مرحبا بكم.');
  });

  test('فشل save لا يمنع بقاء الحالة TranscribeSuccess', () async {
    final db = _FailingDb();
    addTearDown(db.close);
    final logs = <String?>[];
    final old = debugPrint;
    debugPrint = (m, {wrapWidth}) => logs.add(m);
    addTearDown(() => debugPrint = old);
    final c = make(db);
    await c
        .read(transcribeControllerProvider.notifier)
        .start('https://youtu.be/dQw4w9WgXcQ');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(c.read(transcribeControllerProvider), isA<TranscribeSuccess>());
    expect(db.attempts, 1);
    expect(logs.single, contains('autosave failed'));
  });

  test('الفشل لا يحفظ شيئاً', () async {
    final db = HistoryDb(NativeDatabase.memory());
    addTearDown(db.close);
    final c = make(db, fail: true);
    await c
        .read(transcribeControllerProvider.notifier)
        .start('https://youtu.be/dQw4w9WgXcQ');
    expect(c.read(transcribeControllerProvider), isA<TranscribeError>());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await db.readAll()).items, isEmpty);
  });
}
