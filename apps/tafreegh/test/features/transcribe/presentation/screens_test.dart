import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tafreegh/app.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/core/strings.dart';
import 'package:tafreegh/features/history/application/history_providers.dart';
import 'package:tafreegh/features/history/data/history_db.dart';
import 'package:drift/native.dart';
import 'package:tafreegh/features/quran/data/quran_repository.dart';
import 'package:tafreegh/features/quran/domain/quran_index.dart';
import 'package:tafreegh/features/transcribe/application/share_service.dart';
import 'package:tafreegh/features/transcribe/application/transcribe_controller.dart';
import 'package:tafreegh/features/transcribe/data/caption_source.dart';
import 'package:tafreegh/features/transcribe/domain/quran_matcher.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

const _url = 'https://youtu.be/dQw4w9WgXcQ';

class FakeSource implements CaptionSource {
  FakeSource(this.handler);
  final Future<CaptionTrack> Function(String id) handler;
  int calls = 0;
  @override
  Future<CaptionTrack> fetch(String videoId) {
    calls++;
    return handler(videoId);
  }
}

class FakeQuranRepo extends QuranRepository {
  FakeQuranRepo(this.idx);
  final QuranIndex idx;
  @override
  Future<List<TranscriptLine>> annotate(List<String> sentences) async =>
      matchQuran(sentences, idx);
}

class FakeExport implements ExportService {
  final shared = <String>[];
  @override
  Future<void> copy(String text) async {}
  @override
  Future<void> share(String text) async => shared.add(text);
}

CaptionTrack _track({required bool auto, required String text}) => CaptionTrack(
  videoId: 'dQw4w9WgXcQ',
  title: 'عنوان تجريبي',
  segments: [CaptionSegment(text: text, startMs: 0, durationMs: 2000)],
  isAuto: auto,
  languageCode: 'ar',
);

void main() {
  late QuranIndex idx;
  late String basmala; // نص المصحف الأصلي من الأصل نفسه (1:1)
  setUpAll(() {
    final text = File('assets/quran/quran-uthmani.txt').readAsStringSync();
    idx = buildQuranIndex(text);
    basmala = text
        .split('\n')
        .firstWhere((l) => l.startsWith('1|1|'))
        .substring(4)
        .trim();
  });

  Future<FakeSource> pump(
    WidgetTester tester,
    Future<CaptionTrack> Function(String) handler, {
    ExportService? export,
  }) async {
    final src = FakeSource(handler);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          captionSourceProvider.overrideWithValue(src),
          historyDbProvider.overrideWithValue(
            HistoryDb(NativeDatabase.memory()),
          ),
          quranRepositoryProvider.overrideWithValue(FakeQuranRepo(idx)),
          if (export != null) exportServiceProvider.overrideWithValue(export),
        ],
        child: const TafreeghApp(),
      ),
    );
    return src;
  }

  Future<void> enterAndStart(WidgetTester tester, [String url = _url]) async {
    await tester.enterText(find.byType(TextField), url);
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
  }

  testWidgets('الزر معطّل والحقل فارغ ثم يتفعّل', (tester) async {
    await pump(tester, (_) async => _track(auto: false, text: 'x'));
    FilledButton btn() => tester.widget(find.byType(FilledButton));
    expect(btn().onPressed, isNull);
    await tester.enterText(find.byType(TextField), _url);
    await tester.pump();
    expect(btn().onPressed, isNotNull);
  });

  testWidgets('زر اللصق يملأ الحقل من الحافظة', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': _url} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pump(tester, (_) async => _track(auto: false, text: 'x'));
    await tester.tap(find.text(AppStrings.paste));
    await tester.pump();
    expect(find.text(_url), findsOneWidget);
  });

  testWidgets('رابط غير صالح: رسالة فورية بلا جلب', (tester) async {
    final src = await pump(tester, (_) async => _track(auto: false, text: 'x'));
    await enterAndStart(tester, 'https://example.com/x');
    expect(find.text(AppStrings.failInvalidUrl), findsOneWidget);
    expect(find.text(AppStrings.retry), findsNothing);
    expect(src.calls, 0);
  });

  testWidgets('التحميل ثم الإلغاء يعيد الشاشة دون نتيجة', (tester) async {
    final c = Completer<CaptionTrack>();
    await pump(tester, (_) => c.future);
    await enterAndStart(tester);
    expect(find.text(AppStrings.loading), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    FilledButton btn() => tester.widget(find.byType(FilledButton));
    expect(btn().onPressed, isNull);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pump();
    expect(find.text(AppStrings.loading), findsNothing);
    c.complete(_track(auto: false, text: 'نص متأخر.'));
    await tester.pumpAndSettle();
    expect(find.text('عنوان تجريبي'), findsNothing); // لم تظهر نتيجة
  });

  testWidgets('نجاح بآية: سطر مستقل بين « » بخط المصحف', (tester) async {
    await pump(
      tester,
      (_) async =>
          _track(auto: false, text: 'قال تعالى بسم الله الرحمن الرحيم'),
    );
    await enterAndStart(tester);
    await tester.pumpAndSettle();
    expect(find.text('عنوان تجريبي'), findsOneWidget);
    expect(find.text('قال تعالى'), findsOneWidget);
    expect(find.text('«$basmala»'), findsOneWidget);
    expect(find.byKey(const Key('ayahBlock')), findsOneWidget);
    final t = tester.widget<SelectableText>(
      find.descendant(
        of: find.byKey(const Key('ayahBlock')),
        matching: find.byType(SelectableText),
      ),
    );
    expect(t.style?.fontFamily, 'AmiriQuran');
    expect(find.text(AppStrings.badgeManual), findsOneWidget);
    expect(find.byKey(const Key('autoWarning')), findsNothing);
  });

  testWidgets('ترجمة تلقائية: بطاقة تنبيه وشارة', (tester) async {
    await pump(tester, (_) async => _track(auto: true, text: 'كلام عادي هنا.'));
    await enterAndStart(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('autoWarning')), findsOneWidget);
    expect(find.text(AppStrings.autoWarning), findsOneWidget);
    expect(find.text(AppStrings.badgeAuto), findsOneWidget);
  });

  testWidgets('خطأ قابل لإعادة المحاولة: رسالة وزر ثم نجاح', (tester) async {
    var n = 0;
    final src = await pump(tester, (_) async {
      if (n++ == 0) throw const OfflineFailure();
      return _track(auto: false, text: 'جملة أولى.');
    });
    await enterAndStart(tester);
    await tester.pump();
    expect(find.text(AppStrings.failOffline), findsOneWidget);
    expect(find.text(_url), findsOneWidget); // الرابط محفوظ
    await tester.tap(find.text(AppStrings.retry));
    await tester.pumpAndSettle();
    expect(src.calls, 2);
    expect(find.text('جملة أولى.'), findsOneWidget);
  });

  testWidgets('خطأ غير قابل للإعادة: بلا زر', (tester) async {
    await pump(tester, (_) async => throw const NoArabicCaptionsFailure());
    await enterAndStart(tester);
    await tester.pump();
    expect(find.text(AppStrings.failNoArabicCaptions), findsOneWidget);
    expect(find.text(AppStrings.retry), findsNothing);
  });

  testWidgets('النسخ يعطي النص الخالص، والمشاركة تمرره', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final fake = FakeExport();
    final src = FakeSource(
      (_) async => _track(auto: true, text: 'قال تعالى بسم الله الرحمن الرحيم'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          captionSourceProvider.overrideWithValue(src),
          quranRepositoryProvider.overrideWithValue(FakeQuranRepo(idx)),
        ],
        child: const TafreeghApp(),
      ),
    );
    await enterAndStart(tester);
    await tester.pumpAndSettle();
    final expected = 'قال تعالى\n«$basmala»';
    await tester.tap(find.text(AppStrings.copy));
    await tester.pump();
    expect(copied, expected);
    expect(copied, isNot(contains(AppStrings.autoWarning)));
    expect(find.text(AppStrings.copied), findsOneWidget);
    expect(RegExp(r'\d{1,2}:\d{2}').hasMatch(copied!), isFalse);
    expect(fake.shared, isEmpty);
  });

  testWidgets('المشاركة تمرر النص الخالص إلى الخدمة', (tester) async {
    final fake = FakeExport();
    await pump(
      tester,
      (_) async =>
          _track(auto: false, text: 'قال تعالى بسم الله الرحمن الرحيم'),
      export: fake,
    );
    await enterAndStart(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.share));
    await tester.pump();
    expect(fake.shared, ['قال تعالى\n«$basmala»']);
  });
}
