import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/features/downloads/data/youtube_audio_source.dart';
import 'package:tafreegh/features/downloads/domain/audio_stream_selector.dart';
import 'package:tafreegh/features/downloads/domain/file_name.dart';
import 'package:tafreegh/features/downloads/domain/format.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

AudioOption<int> o(int id, {required bool m4a, required int kbps}) =>
    AudioOption(isM4a: m4a, bitrateKbps: kbps, sizeBytes: 1, ref: id);

void main() {
  group('اختيار المجرى', () {
    test('m4a الأعلى بتاً حتى لو webm أعلى', () {
      final best = pickBestAudio([
        o(1, m4a: false, kbps: 160),
        o(2, m4a: true, kbps: 48),
        o(3, m4a: true, kbps: 128),
      ]);
      expect(best!.ref, 3);
    });
    test('بلا m4a أو قائمة فارغة = null', () {
      expect(pickBestAudio([o(1, m4a: false, kbps: 160)]), isNull);
      expect(pickBestAudio<int>([]), isNull);
    });
  });

  group('تنظيف الاسم', () {
    test('يستبدل الأحرف الممنوعة ويبقي العربية', () {
      expect(
        sanitizeFileName('سورة: البقرة / "مقطع" <1> | ؟*\\', 'vid'),
        'سورة البقرة مقطع 1 ؟',
      );
    });
    test('يقصّ إلى 100 حرف', () {
      expect(sanitizeFileName('أ' * 250, 'v').runes.length, 100);
    });
    test('الفارغ بعد التنظيف يصير معرّف الفيديو', () {
      expect(sanitizeFileName('///***', 'dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(sanitizeFileName('   ', 'abc'), 'abc');
      expect(sanitizeFileName('...', 'abc'), 'abc');
    });
    test('الاسم الفريد: رقم عند التكرار بلا كتابة فوق القديم', () {
      expect(uniqueFileName('عنوان', 'm4a', []), 'عنوان.m4a');
      expect(uniqueFileName('عنوان', 'm4a', ['عنوان.m4a']), 'عنوان (2).m4a');
      expect(
        uniqueFileName('عنوان', 'm4a', ['عنوان.m4a', 'عنوان (2).m4a']),
        'عنوان (3).m4a',
      );
    });
    test('الامتداد m4a لا mp3', () {
      expect(uniqueFileName('x', 'm4a', []), endsWith('.m4a'));
    });
  });

  group('تنسيق بيانات الملف', () {
    test('المدة والحجم والتاريخ بأرقام غربية', () {
      expect(formatDuration(750000), '12:30');
      expect(formatDuration(3725000), '1:02:05');
      expect(formatBytes((11.4 * 1024 * 1024).round()), '11.4 ميغابايت');
      expect(formatBytes(2048), '2 كيلوبايت');
      expect(formatDate(DateTime(2026, 11, 28)), '28 نوفمبر 2026');
      expect(
        formatTotal(3, 45 * 1024 * 1024),
        'المجموع: 3 ملفات، 45.0 ميغابايت',
      );
      expect(formatTotal(1, 1024 * 1024), contains('1 ملف،'));
    });
  });

  group('تحويل الأخطاء', () {
    test('قبل البدء: لا اتصال، مهلة، محمي', () {
      expect(
        mapAudioFailure(const SocketException('x')),
        isA<OfflineFailure>(),
      );
      expect(mapAudioFailure(TimeoutException('x')), isA<TimeoutFailure>());
      expect(
        mapAudioFailure(VideoUnplayableException('محمي')),
        isA<AudioUnavailableFailure>(),
      );
      expect(
        mapAudioFailure(VideoRequiresPurchaseException(VideoId('dQw4w9WgXcQ'))),
        isA<AudioUnavailableFailure>(),
      );
    });
    test('أثناء التنزيل: انقطاع ومهلة', () {
      expect(
        mapAudioFailure(const SocketException('x'), midStream: true),
        isA<DownloadInterruptedFailure>(),
      );
      expect(
        mapAudioFailure(TimeoutException('x'), midStream: true),
        isA<DownloadTimeoutFailure>(),
      );
    });
    test('غير معروف لا ينهار', () {
      expect(mapAudioFailure(Exception('?')), isA<DownloadFailedFailure>());
    });
    test('رسائل SPEC §9-7 الحرفية', () {
      expect(
        const AudioUnavailableFailure().message,
        'لا يمكن تنزيل صوت هذا الفيديو',
      );
      expect(
        const DownloadInterruptedFailure().message,
        'انقطع الاتصال أثناء التنزيل',
      );
      expect(
        const StorageFullFailure().message,
        'لا توجد مساحة كافية في الهاتف، فرّغ مساحة وأعد المحاولة',
      );
      expect(const AudioUnavailableFailure().retryable, isFalse);
    });
  });
}
