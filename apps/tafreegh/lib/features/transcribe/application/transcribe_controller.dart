import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_failure.dart';
import '../../history/application/history_providers.dart';
import '../../quran/data/quran_repository.dart';
import '../data/caption_source.dart';
import '../data/youtube_caption_source.dart';
import '../domain/sentence_splitter.dart';
import '../domain/transcript_line.dart';
import '../domain/url_parser.dart';

final captionSourceProvider = Provider<CaptionSource>(
  (ref) => YoutubeCaptionSource(YoutubeExplodeBackend()),
);

final quranRepositoryProvider = Provider<QuranRepository>(
  (ref) => QuranRepository(),
);

/// ناتج تفريغ ناجح.
class TranscriptResult {
  const TranscriptResult({
    required this.videoId,
    required this.title,
    required this.isAuto,
    required this.lines,
  });

  final String videoId;
  final String title;
  final bool isAuto;
  final List<TranscriptLine> lines;
}

sealed class TranscribeState {
  const TranscribeState();
}

class TranscribeIdle extends TranscribeState {
  const TranscribeIdle();
}

class TranscribeLoading extends TranscribeState {
  const TranscribeLoading();
}

class TranscribeSuccess extends TranscribeState {
  const TranscribeSuccess(this.result);
  final TranscriptResult result;
}

class TranscribeError extends TranscribeState {
  const TranscribeError(this.failure);
  final AppFailure failure;
}

class TranscribeController extends Notifier<TranscribeState> {
  int _run = 0;

  @override
  TranscribeState build() => const TranscribeIdle();

  /// رابط → CaptionSource → splitSentences → matchQuran.
  Future<void> start(String input) async {
    final run = ++_run;
    final id = tryParseVideoId(input);
    if (id == null) {
      state = const TranscribeError(InvalidUrlFailure());
      return;
    }
    state = const TranscribeLoading();
    try {
      final track = await ref.read(captionSourceProvider).fetch(id);
      final sentences = splitSentences(track.segments);
      final lines = sentences.isEmpty
          ? const <TranscriptLine>[]
          : await ref.read(quranRepositoryProvider).annotate(sentences);
      if (run != _run) return; // أُلغي أو بدأ تفريغ أحدث
      if (lines.isEmpty) {
        state = const TranscribeError(NoCaptionsFailure());
        return;
      }
      final result = TranscriptResult(
        videoId: track.videoId,
        title: track.title,
        isAuto: track.isAuto,
        lines: lines,
      );
      // حفظ تلقائي بعد النجاح فقط، دون انتظار؛ فشله لا يمنع عرض النتيجة.
      unawaited(_autoSave(result));
      state = TranscribeSuccess(result);
    } on AppFailure catch (f) {
      if (run == _run) state = TranscribeError(f);
    } catch (_) {
      if (run == _run) state = const TranscribeError(UnknownFailure());
    }
  }

  Future<void> _autoSave(TranscriptResult result) async {
    try {
      await ref
          .read(historyDbProvider)
          .save(
            videoId: result.videoId,
            url: 'https://www.youtube.com/watch?v=${result.videoId}',
            title: result.title,
            isAuto: result.isAuto,
            lines: result.lines,
          );
    } catch (e) {
      // فشل الحفظ لا يمنع عرض النتيجة؛ يُسجَّل محلياً فقط (بلا تتبّع).
      debugPrint('autosave failed: $e');
    }
  }

  /// يعيد الحالة دون حفظ شيء؛ النتيجة المتأخرة تُتجاهل.
  void cancel() {
    _run++;
    state = const TranscribeIdle();
  }

  void reset() => cancel();
}

final transcribeControllerProvider =
    NotifierProvider<TranscribeController, TranscribeState>(
      TranscribeController.new,
    );
