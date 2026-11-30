import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/core/strings.dart';
import 'package:tafreegh/features/downloads/application/download_controller.dart';
import 'package:tafreegh/features/downloads/data/downloads_dao.dart';
import 'package:tafreegh/features/downloads/data/media_store_writer.dart';
import 'package:tafreegh/features/history/application/history_providers.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:tafreegh/features/history/presentation/history_screen.dart';
import 'package:tafreegh/features/transcribe/application/transcribe_controller.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';
import 'package:tafreegh/features/transcribe/presentation/result_screen.dart';
import 'package:tafreegh/theme/app_theme.dart';

import 'fakes.dart';

/// متحكم للاختبار: يفرض الحالة ويسجّل الاستدعاءات دون شبكة.
class StubController extends DownloadController {
  final started = <String>[];
  bool busy = false;
  int cancels = 0;

  void force(DownloadState s) => state = s;

  @override
  Future<bool> start(String videoId, String title) async {
    if (busy) return false;
    started.add(videoId);
    state = DownloadRunning(videoId: videoId, title: title);
    return true;
  }

  @override
  void cancel() {
    cancels++;
    final s = state;
    if (s is DownloadRunning) state = DownloadCancelled(videoId: s.videoId);
  }
}

const _vid = 'dQw4w9WgXcQ';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('ar'));

  late HistoryDb db;
  late FakeWriter writer;
  late StubController stub;

  setUp(() {
    db = HistoryDb(NativeDatabase.memory());
    writer = FakeWriter();
    stub = StubController();
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      historyDbProvider.overrideWithValue(db),
      mediaStoreWriterProvider.overrideWithValue(writer),
      downloadControllerProvider.overrideWith(() => stub),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(Brightness.light),
      home: Directionality(textDirection: TextDirection.rtl, child: home),
    ),
  );

  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  }

  const result = TranscriptResult(
    videoId: _vid,
    title: 'فيديو',
    isAuto: false,
    lines: [TranscriptLine.normal('سطر')],
  );

  group('زر التنزيل في شاشة النتيجة', () {
    testWidgets('الافتراضي: لا يبدأ شيئاً قبل الضغط، والصيغة M4A لا mp3', (
      tester,
    ) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      expect(find.text(AppStrings.downloadAudio), findsOneWidget);
      expect(AppStrings.downloadAudio, contains('M4A'));
      expect(AppStrings.downloadAudio.toLowerCase(), isNot(contains('mp3')));
      expect(find.text(AppStrings.downloadLegalNote), findsOneWidget);
      expect(stub.started, isEmpty);
      // زرّا النسخ والمشاركة باقيان
      expect(find.text(AppStrings.copy), findsOneWidget);
      expect(find.text(AppStrings.share), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('الضغط يبدأ؛ جارٍ: شريط تقدم ونسبة وإلغاء ثم رسالة الإلغاء', (
      tester,
    ) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      await tester.tap(find.byKey(const Key('downloadButton')));
      await tester.pump();
      expect(stub.started, [_vid]);
      expect(find.byKey(const Key('downloadProgress')), findsOneWidget);
      expect(find.text(AppStrings.downloadPreparing), findsOneWidget);

      stub.force(
        const DownloadRunning(videoId: _vid, title: 'فيديو', percent: 42),
      );
      await tester.pump();
      expect(find.text('${AppStrings.downloadingLabel} 42%'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('downloadBar')),
      );
      expect(bar.value, closeTo(0.42, 1e-9));
      // النسخ لا يتعطل أثناء التنزيل
      expect(find.text(AppStrings.copy), findsOneWidget);

      await tester.tap(find.byKey(const Key('downloadCancel')));
      await tester.pump();
      await tester.pump();
      expect(stub.cancels, 1);
      expect(find.text(AppStrings.downloadCancelled), findsOneWidget);
      expect(find.byKey(const Key('downloadButton')), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('تنزيل جارٍ لفيديو آخر: رسالة الانتظار', (tester) async {
      stub.busy = true;
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      await tester.tap(find.byKey(const Key('downloadButton')));
      await tester.pump();
      await tester.pump();
      expect(find.text(AppStrings.downloadBusy), findsOneWidget);
      expect(stub.started, isEmpty);
      await disposeTree(tester);
    });

    testWidgets('اكتمل: تم التنزيل، رسالة "عرض" تفتح تبويب التنزيلات', (
      tester,
    ) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      stub.force(const DownloadRunning(videoId: _vid, title: 'فيديو'));
      await tester.pump();
      stub.force(const DownloadDone(videoId: _vid, title: 'فيديو'));
      await tester.pump();
      await tester.pump();
      expect(find.text(AppStrings.downloadDone), findsOneWidget);
      expect(find.text(AppStrings.downloadSaved), findsOneWidget);
      // الضغط مجدداً لا يكرر التنزيل
      expect(stub.started, isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text(AppStrings.view));
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
      expect(find.byKey(const Key('downloadsEmpty')), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('خطأ قابل للإعادة: رسالة وزر إعادة المحاولة', (tester) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      stub.force(
        const DownloadFailed(
          videoId: _vid,
          title: 'فيديو',
          failure: DownloadInterruptedFailure(),
        ),
      );
      await tester.pump();
      expect(find.text('انقطع الاتصال أثناء التنزيل'), findsOneWidget);
      await tester.tap(find.byKey(const Key('downloadRetry')));
      await tester.pump();
      expect(stub.started, [_vid]);
      await disposeTree(tester);
    });

    testWidgets('فيديو محمي: رسالة بلا زر إعادة محاولة', (tester) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      stub.force(
        const DownloadFailed(
          videoId: _vid,
          title: 'فيديو',
          failure: AudioUnavailableFailure(),
        ),
      );
      await tester.pump();
      expect(find.text('لا يمكن تنزيل صوت هذا الفيديو'), findsOneWidget);
      expect(find.byKey(const Key('downloadRetry')), findsNothing);
      await disposeTree(tester);
    });

    testWidgets('حالة فيديو آخر لا تظهر على هذه النتيجة', (tester) async {
      await tester.pumpWidget(app(const ResultScreen(result: result)));
      stub.force(
        const DownloadRunning(videoId: 'zzzzzzzzzzz', title: 'آخر', percent: 5),
      );
      await tester.pump();
      expect(find.byKey(const Key('downloadButton')), findsOneWidget);
      expect(find.byKey(const Key('downloadProgress')), findsNothing);
      await disposeTree(tester);
    });
  });

  group('تبويب التنزيلات', () {
    Future<void> pumpHistory(WidgetTester tester, {bool openTab = true}) async {
      await tester.pumpWidget(app(const HistoryScreen()));
      await tester.pump();
      if (openTab) {
        await tester.tap(find.text(AppStrings.historyTabDownloads));
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
    }

    Future<int> seedOne(
      WidgetTester tester, {
      required String title,
      required String uri,
      DateTime? at,
      int size = 11953766,
      int? dur = 750000,
    }) async => (await tester.runAsync(
      () => db.addDownload(
        videoId: _vid,
        title: title,
        fileName: '$title.m4a',
        bitrateKbps: 128,
        sizeBytes: size,
        durationMs: dur,
        contentUri: uri,
        now: at ?? DateTime(2026, 11, 28, 12),
      ),
    ))!;

    testWidgets('تبويبان بدور tab، والتفريغات الافتراضي', (tester) async {
      await pumpHistory(tester, openTab: false);
      expect(find.text(AppStrings.historyTabTranscripts), findsOneWidget);
      expect(find.text(AppStrings.historyTabDownloads), findsOneWidget);
      expect(find.byKey(const Key('historyEmpty')), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('حالة الفراغ', (tester) async {
      await pumpHistory(tester);
      expect(find.byKey(const Key('downloadsEmpty')), findsOneWidget);
      expect(find.text(AppStrings.downloadsEmptyTitle), findsOneWidget);
      expect(find.text(AppStrings.downloadsEmptyHint), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('قائمة بالأحدث أولاً مع المدة · الحجم · التاريخ والمجموع', (
      tester,
    ) async {
      final u1 = writer.addCompleted('a');
      final u2 = writer.addCompleted('b');
      await seedOne(tester, title: 'قديم', uri: u1, at: DateTime(2026, 1, 5));
      await seedOne(tester, title: 'جديد', uri: u2);
      await pumpHistory(tester);
      expect(
        tester.getTopLeft(find.text('جديد')).dy,
        lessThan(tester.getTopLeft(find.text('قديم')).dy),
      );
      expect(
        find.text('12:30 · 11.4 ميغابايت · 28 نوفمبر 2026'),
        findsOneWidget,
      );
      expect(find.text('المجموع: 2 ملفات، 22.8 ميغابايت'), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('ملف محذوف خارج التطبيق: لا انهيار، بطاقة "الملف غير موجود"', (
      tester,
    ) async {
      final id = await seedOne(tester, title: 'مفقود', uri: 'content://gone/1');
      await pumpHistory(tester);
      expect(find.byKey(Key('downloadMissing_$id')), findsOneWidget);
      expect(find.text(AppStrings.fileMissing), findsOneWidget);
      expect(find.byKey(Key('downloadPlay_$id')), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(Key('downloadRemove_$id')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('مفقود'), findsNothing);
      expect(find.byKey(const Key('downloadsEmpty')), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('تشغيل عبر Intent، وبلا مشغّل تظهر الرسالة', (tester) async {
      final uri = writer.addCompleted('a');
      final id = await seedOne(tester, title: 'صوت', uri: uri);
      await pumpHistory(tester);
      await tester.tap(find.byKey(Key('downloadPlay_$id')));
      await tester.pump();
      expect(writer.opened, [uri]);

      writer.openResult = LaunchResult.noApp;
      await tester.tap(find.byKey(Key('downloadPlay_$id')));
      await tester.pump();
      await tester.pump();
      expect(find.text(AppStrings.noPlayerApp), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('مشاركة من القائمة تمرّر الملف نفسه', (tester) async {
      final uri = writer.addCompleted('a');
      final id = await seedOne(tester, title: 'صوت', uri: uri);
      await pumpHistory(tester);
      await tester.tap(find.byKey(Key('downloadMenu_$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.share));
      await tester.pumpAndSettle();
      expect(writer.shared, [uri]);
      await disposeTree(tester);
    });

    testWidgets('حذف: تأكيد يذكر العنوان والنهائية، الإلغاء لا يحذف', (
      tester,
    ) async {
      final uri = writer.addCompleted('a');
      final id = await seedOne(tester, title: 'صوت مهم', uri: uri);
      await pumpHistory(tester);
      await tester.tap(find.byKey(Key('downloadMenu_$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.delete));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.deleteFileTitle), findsOneWidget);
      expect(find.textContaining('صوت مهم'), findsWidgets);
      expect(find.textContaining(AppStrings.deleteFileNote), findsOneWidget);

      await tester.tap(find.text(AppStrings.cancel));
      await tester.pumpAndSettle();
      expect(writer.files.containsKey(uri), isTrue);
      expect(find.text('صوت مهم'), findsOneWidget);

      await tester.tap(find.byKey(Key('downloadMenu_$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.delete));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(AppStrings.delete),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(writer.files.containsKey(uri), isFalse);
      expect(find.text('صوت مهم'), findsNothing);
      expect(
        await tester.runAsync(db.readDownloads).then((l) => l!.items),
        isEmpty,
      );
      await disposeTree(tester);
    });

    testWidgets('رفض النظام للحذف: يبقى العنصر وتظهر رسالة', (tester) async {
      final uri = writer.addCompleted('a');
      final id = await seedOne(tester, title: 'صوت', uri: uri);
      writer.deleteResult = false;
      await pumpHistory(tester);
      await tester.tap(find.byKey(Key('downloadMenu_$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppStrings.delete));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(AppStrings.delete),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.actionFailed), findsOneWidget);
      expect(find.text('صوت'), findsOneWidget);
      await disposeTree(tester);
    });

    testWidgets('بطاقة جارٍ بإلغاء، وشارة عدد الجارية على التبويب', (
      tester,
    ) async {
      await pumpHistory(tester, openTab: false);
      stub.force(
        const DownloadRunning(videoId: _vid, title: 'جارٍ', percent: 30),
      );
      await tester.pump();
      expect(find.byKey(const Key('downloadsBadge')), findsOneWidget);
      await tester.tap(find.text(AppStrings.historyTabDownloads));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      expect(find.byKey(const Key('downloadsRunning')), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      await tester.tap(find.byKey(const Key('downloadsCancel')));
      await tester.pump();
      expect(stub.cancels, 1);
      await disposeTree(tester);
    });

    testWidgets('بطاقة فشل: إعادة محاولة وإزالة', (tester) async {
      await pumpHistory(tester);
      stub.force(
        const DownloadFailed(
          videoId: _vid,
          title: 'فاشل',
          failure: StorageFullFailure(),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('downloadsFailed')), findsOneWidget);
      expect(find.text(AppStrings.failStorageFull), findsOneWidget);
      await tester.tap(find.byKey(const Key('downloadsRetry')));
      await tester.pump();
      expect(stub.started, [_vid]);
      await disposeTree(tester);
    });
  });
}
