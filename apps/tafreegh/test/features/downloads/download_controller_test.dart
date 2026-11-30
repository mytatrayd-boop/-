import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/features/downloads/application/download_controller.dart';
import 'package:tafreegh/features/downloads/data/downloads_dao.dart';
import 'package:tafreegh/features/history/application/history_providers.dart';
import 'package:tafreegh/features/history/data/history_db.dart';

import 'fakes.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late HistoryDb db;
  late FakeAudioSource src;
  late FakeWriter writer;
  late FakeNotifier notifier;
  late ProviderContainer c;

  setUp(() {
    db = HistoryDb(NativeDatabase.memory());
    src = FakeAudioSource();
    writer = FakeWriter();
    notifier = FakeNotifier();
    c = ProviderContainer(
      overrides: [
        historyDbProvider.overrideWithValue(db),
        audioSourceProvider.overrideWithValue(src),
        mediaStoreWriterProvider.overrideWithValue(writer),
        downloadNotifierProvider.overrideWithValue(notifier),
        downloadStallTimeoutProvider.overrideWithValue(
          const Duration(milliseconds: 200),
        ),
      ],
    );
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  DownloadController ctl() => c.read(downloadControllerProvider.notifier);
  DownloadState st() => c.read(downloadControllerProvider);
  Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 20));

  Future<void> expectNoOrphans() async {
    expect(writer.pending, isEmpty);
    expect(writer.files, isEmpty);
    expect((await db.readDownloads()).items, isEmpty);
  }

  test('نجاح: يكتب الملف ويسجّل صفاً ويُنهي الإشعار', () async {
    final f = ctl().start('dQw4w9WgXcQ', 'عنوان');
    await tick();
    expect(st(), isA<DownloadRunning>());
    src.stream.add(List.filled(150, 1));
    await tick();
    expect((st() as DownloadRunning).percent, 50);
    src.stream.add(List.filled(150, 2));
    await src.stream.close();
    expect(await f, isTrue);

    expect(st(), isA<DownloadDone>());
    final row = (await db.readDownloads()).items.single;
    expect(row.videoId, 'dQw4w9WgXcQ');
    expect(row.title, 'عنوان الفيديو');
    expect(row.fileName, 'عنوان الفيديو.m4a');
    expect(row.format, 'm4a');
    expect(row.sizeBytes, 300);
    expect(row.durationMs, 750000);
    expect(writer.pending, isEmpty);
    expect(writer.files[row.contentUri], hasLength(300));
    expect(writer.names[row.contentUri], 'عنوان الفيديو.m4a');
    expect(notifier.events.first, 'start');
    expect(notifier.events, contains('p50'));
    expect(notifier.events.last, 'stop');
  });

  test('تنزيل ثانٍ بنفس العنوان يأخذ (2) ولا يكتب فوق الأول', () async {
    Future<void> once() async {
      src.stream = StreamController<List<int>>();
      final f = ctl().start('dQw4w9WgXcQ', 'x');
      await tick();
      src.stream.add(List.filled(300, 1));
      await src.stream.close();
      await f;
    }

    await once();
    await once();
    final names = (await db.readDownloads()).items.map((e) => e.fileName);
    expect(names, containsAll(['عنوان الفيديو.m4a', 'عنوان الفيديو (2).m4a']));
    expect(writer.files, hasLength(2));
  });

  test('تنزيل جارٍ: الثاني يُرفض ولا يبدأ', () async {
    final f = ctl().start('aaaaaaaaaaa', 'a');
    await tick();
    expect(await ctl().start('bbbbbbbbbbb', 'b'), isFalse);
    expect((st() as DownloadRunning).videoId, 'aaaaaaaaaaa');
    ctl().cancel();
    await f;
  });

  test(
    'انقطاع أثناء التنزيل: يُحذف الناقص، لا صف، قابل لإعادة المحاولة',
    () async {
      final f = ctl().start('dQw4w9WgXcQ', 't');
      await tick();
      src.stream.add(List.filled(100, 1));
      await tick();
      src.stream.addError(const SocketException('reset'));
      await f;
      final s = st() as DownloadFailed;
      expect(s.failure, isA<DownloadInterruptedFailure>());
      expect(s.failure.retryable, isTrue);
      expect(writer.aborted, hasLength(1));
      await expectNoOrphans();
      expect(notifier.events.last, 'stop');
    },
  );

  test('مجرى انتهى ناقصاً يُعامل انقطاعاً ولا يُحفظ', () async {
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(100, 1));
    await src.stream.close();
    await f;
    expect((st() as DownloadFailed).failure, isA<DownloadInterruptedFailure>());
    await expectNoOrphans();
  });

  test('لا تقدّم 30 ث (مهلة): فشل بمهلة وحذف الناقص', () async {
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(100, 1));
    await f; // المهلة 200ms في الاختبار
    expect((st() as DownloadFailed).failure, isA<DownloadTimeoutFailure>());
    await expectNoOrphans();
  });

  test('مساحة غير كافية قبل البدء: لا يُنشأ ملف', () async {
    writer.free = 100;
    await ctl().start('dQw4w9WgXcQ', 't');
    expect((st() as DownloadFailed).failure, isA<StorageFullFailure>());
    expect(writer.names, isEmpty);
    await expectNoOrphans();
  });

  test('نفاد المساحة أثناء الكتابة: يتوقف ويحذف الناقص', () async {
    writer.writeError = const StorageFullFailure();
    writer.writesBeforeError = 1;
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(100, 1));
    await tick();
    src.stream.add(List.filled(100, 1));
    await f;
    expect((st() as DownloadFailed).failure, isA<StorageFullFailure>());
    expect(writer.aborted, hasLength(1));
    await expectNoOrphans();
  });

  test('فيديو محمي: رسالة ثابتة بلا إعادة محاولة ولا ملف', () async {
    src.openError = const AudioUnavailableFailure();
    await ctl().start('dQw4w9WgXcQ', 't');
    final s = st() as DownloadFailed;
    expect(s.failure, isA<AudioUnavailableFailure>());
    expect(s.failure.retryable, isFalse);
    expect(writer.names, isEmpty);
  });

  test('لا إنترنت قبل البدء', () async {
    src.openError = const OfflineFailure();
    await ctl().start('dQw4w9WgXcQ', 't');
    expect((st() as DownloadFailed).failure, isA<OfflineFailure>());
    await expectNoOrphans();
  });

  test('بث مباشر', () async {
    src.openError = const LiveStreamFailure();
    await ctl().start('dQw4w9WgXcQ', 't');
    expect((st() as DownloadFailed).failure, isA<LiveStreamFailure>());
  });

  test('إلغاء في منتصف التنزيل: فوري، بلا ملف يتيم ولا صف', () async {
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(100, 1));
    await tick();
    expect(writer.pending, hasLength(1));
    ctl().cancel();
    expect(st(), isA<DownloadCancelled>());
    await f;
    expect(st(), isA<DownloadCancelled>());
    expect(writer.aborted, hasLength(1));
    await expectNoOrphans();
    expect(notifier.events.last, 'stop');
  });

  test('إلغاء أثناء الفتح (قبل أي ملف)', () async {
    src.openGate = Completer<void>();
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    ctl().cancel();
    await f;
    expect(st(), isA<DownloadCancelled>());
    src.openGate!.complete();
    await tick();
    await expectNoOrphans();
  });

  test('الإلغاء من الإشعار يعمل مثل زر الإلغاء', () async {
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    notifier.onCancel!();
    await f;
    expect(st(), isA<DownloadCancelled>());
    await expectNoOrphans();
  });

  test('بعد الإلغاء أو الفشل يمكن البدء من جديد', () async {
    src.openError = const OfflineFailure();
    await ctl().start('dQw4w9WgXcQ', 't');
    src.openError = null;
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(300, 1));
    await src.stream.close();
    await f;
    expect(st(), isA<DownloadDone>());
  });

  test('فشل حفظ السجل بعد الكتابة: يُحذف الملف ولا يبقى يتيماً', () async {
    writer.beforeFinish = () => db.customStatement('DROP TABLE downloads');
    final f = ctl().start('dQw4w9WgXcQ', 't');
    await tick();
    src.stream.add(List.filled(300, 1));
    await src.stream.close();
    await f;
    expect(st(), isA<DownloadFailed>());
    expect(writer.aborted, hasLength(1));
    expect(writer.files, isEmpty);
  });

  test('تنزيل فاشل لا يمس التفريغات', () async {
    src.openError = const OfflineFailure();
    await ctl().start('dQw4w9WgXcQ', 't');
    expect((await db.readAll()).items, isEmpty);
  });
}
