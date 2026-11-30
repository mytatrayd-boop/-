import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/core/strings.dart';
import 'package:tafreegh/features/transcribe/data/caption_source.dart';
import 'package:tafreegh/features/transcribe/data/youtube_caption_source.dart';
import 'package:tafreegh/features/transcribe/domain/track_selector.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show
        VideoUnavailableException,
        VideoUnplayableException,
        FatalFailureException;

class MockBackend extends Mock implements CaptionBackend {}

class FakeTrack extends Fake implements TrackInfo {}

TrackInfo t(String lang, {bool auto = false}) =>
    TrackInfo(languageCode: lang, isAuto: auto, ref: '$lang$auto');

const meta = VideoMeta(title: 'عنوان', isLive: false);
const segs = [CaptionSegment(text: 'مرحبا', startMs: 0, durationMs: 1000)];

void main() {
  setUpAll(() => registerFallbackValue(FakeTrack()));

  late MockBackend backend;
  late YoutubeCaptionSource source;

  setUp(() {
    backend = MockBackend();
    source = YoutubeCaptionSource(
      backend,
      timeout: const Duration(milliseconds: 200),
    );
    when(() => backend.getVideo(any())).thenAnswer((_) async => meta);
    when(() => backend.download(any())).thenAnswer((_) async => segs);
  });

  Future<void> expectFailure<T extends AppFailure>(String message) async {
    await expectLater(
      source.fetch('x'),
      throwsA(isA<T>().having((e) => e.message, 'message', message)),
    );
  }

  group('اختيار المسار', () {
    test('يفضّل العربية اليدوية على التلقائية', () async {
      final manual = t('ar');
      when(() => backend.listTracks(any()))
          .thenAnswer((_) async => [t('ar', auto: true), t('en'), manual]);
      final r = await source.fetch('x');
      expect(r.isAuto, isFalse);
      expect(r.title, 'عنوان');
      expect(r.segments, segs);
      verify(() => backend.download(manual)).called(1);
    });

    test('يرجع للتلقائية العربية مع isAuto', () async {
      when(() => backend.listTracks(any()))
          .thenAnswer((_) async => [t('en'), t('ar', auto: true)]);
      final r = await source.fetch('x');
      expect(r.isAuto, isTrue);
      expect(r.languageCode, 'ar');
    });

    test('يقبل ar-SA', () {
      expect(selectArabicTrack([t('ar-SA')]), isNotNull);
      expect(selectArabicTrack([t('arb')]), isNull);
      expect(selectArabicTrack([t('en'), t('fr')]), isNull);
    });
  });

  group('حالات الفشل', () {
    test('بلا ترجمات', () async {
      when(() => backend.listTracks(any())).thenAnswer((_) async => []);
      await expectFailure<NoCaptionsFailure>(AppStrings.failNoCaptions);
      verifyNever(() => backend.download(any()));
    });

    test('ترجمة غير عربية فقط', () async {
      when(() => backend.listTracks(any()))
          .thenAnswer((_) async => [t('en'), t('fr', auto: true)]);
      await expectFailure<NoArabicCaptionsFailure>(
        AppStrings.failNoArabicCaptions,
      );
    });

    test('مسار بلا مقاطع يعدّ بلا ترجمات', () async {
      when(() => backend.listTracks(any())).thenAnswer((_) async => [t('ar')]);
      when(() => backend.download(any())).thenAnswer((_) async => []);
      await expectFailure<NoCaptionsFailure>(AppStrings.failNoCaptions);
    });

    test('فيديو خاص/محظور', () async {
      when(() => backend.getVideo(any()))
          .thenThrow(VideoUnavailableException('private'));
      await expectFailure<VideoUnavailableFailure>(
        AppStrings.failVideoUnavailable,
      );
    });

    test('فيديو غير قابل للتشغيل', () async {
      when(() => backend.getVideo(any()))
          .thenThrow(VideoUnplayableException('age'));
      await expectFailure<VideoUnavailableFailure>(
        AppStrings.failVideoUnavailable,
      );
    });

    test('بث مباشر', () async {
      when(() => backend.getVideo(any()))
          .thenAnswer((_) async => const VideoMeta(title: 't', isLive: true));
      await expectFailure<LiveStreamFailure>(AppStrings.failLiveStream);
      verifyNever(() => backend.listTracks(any()));
    });

    test('انقطاع الشبكة (SocketException)', () async {
      when(() => backend.getVideo(any()))
          .thenThrow(const SocketException('no route'));
      await expectFailure<OfflineFailure>(AppStrings.failOffline);
    });

    test('انقطاع أثناء تنزيل الترجمة', () async {
      when(() => backend.listTracks(any())).thenAnswer((_) async => [t('ar')]);
      when(() => backend.download(any()))
          .thenThrow(const SocketException('reset'));
      await expectFailure<OfflineFailure>(AppStrings.failOffline);
    });

    test('تعطل الطريقة (استثناء الحزمة)', () async {
      when(() => backend.listTracks(any()))
          .thenThrow(FatalFailureException('changed', 500));
      await expectFailure<ParserBrokeFailure>(AppStrings.failParserBroke);
    });

    test('تعطل الطريقة (FormatException)', () async {
      when(() => backend.listTracks(any()))
          .thenThrow(const FormatException('bad'));
      await expectFailure<ParserBrokeFailure>(AppStrings.failParserBroke);
    });

    test('انتهاء المهلة', () async {
      when(() => backend.listTracks(any()))
          .thenAnswer((_) => Completer<List<TrackInfo>>().future);
      await expectFailure<TimeoutFailure>(AppStrings.failTimeout);
    });

    test('استثناء مجهول لا يتسرب خاماً', () async {
      when(() => backend.getVideo(any())).thenThrow(ArgumentError('x'));
      await expectFailure<UnknownFailure>(AppStrings.failUnknown);
    });
  });
}
