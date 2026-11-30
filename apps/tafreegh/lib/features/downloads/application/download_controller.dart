import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_failure.dart';
import '../../history/application/history_providers.dart';
import '../data/audio_source.dart';
import '../data/download_notifier.dart';
import '../data/downloads_dao.dart';
import '../data/media_store_writer.dart';
import '../data/youtube_audio_source.dart';
import '../domain/file_name.dart';

final audioSourceProvider = Provider<AudioSource>(
  (ref) => YoutubeAudioSource(),
);

final mediaStoreWriterProvider = Provider<MediaStoreWriter>(
  (ref) => PlatformMediaStoreWriter(),
);

final downloadNotifierProvider = Provider<DownloadNotifier>(
  (ref) => LocalDownloadNotifier(),
);

/// مهلة انعدام التقدم (SPEC §9-7: 30 ثانية).
final downloadStallTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

sealed class DownloadState {
  const DownloadState();
}

class DownloadIdle extends DownloadState {
  const DownloadIdle();
}

class DownloadRunning extends DownloadState {
  const DownloadRunning({
    required this.videoId,
    required this.title,
    this.percent,
  });
  final String videoId;
  final String title;

  /// null أثناء التحضير (قبل معرفة الحجم).
  final int? percent;
}

class DownloadDone extends DownloadState {
  const DownloadDone({required this.videoId, required this.title});
  final String videoId;
  final String title;
}

class DownloadCancelled extends DownloadState {
  const DownloadCancelled({required this.videoId});
  final String videoId;
}

class DownloadFailed extends DownloadState {
  const DownloadFailed({
    required this.videoId,
    required this.title,
    required this.failure,
  });
  final String videoId;
  final String title;
  final AppFailure failure;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// تنزيل واحد في كل مرة (SPEC §9-3). لا يُكتب شيء في السجل إلا عند النجاح،
/// ولا يبقى ملف ناقص عند أي فشل أو إلغاء.
class DownloadController extends Notifier<DownloadState> {
  int _run = 0;
  Completer<void>? _cancelSignal;

  @override
  DownloadState build() => const DownloadIdle();

  /// يعيد false إن كان هناك تنزيل جارٍ (يُعرض "يوجد تنزيل جارٍ…").
  Future<bool> start(String videoId, String title) async {
    if (state is DownloadRunning) return false;
    final run = ++_run;
    final signal = _cancelSignal = Completer<void>();
    final notifier = ref.read(downloadNotifierProvider);
    final writer = ref.read(mediaStoreWriterProvider);
    state = DownloadRunning(videoId: videoId, title: title);
    notifier.onCancel = cancel;
    unawaited(notifier.start(title));

    Future<T> guard<T>(Future<T> f) =>
        Future.any([f, signal.future.then<T>((_) => throw const _Cancelled())]);

    String? uri;
    try {
      final h = await guard(ref.read(audioSourceProvider).open(videoId));
      final free = await guard(writer.freeBytes());
      if (free != null && free < h.sizeBytes + _margin) {
        throw const StorageFullFailure();
      }
      final db = ref.read(historyDbProvider);
      final names = await guard(db.downloadFileNames());
      final shownTitle = h.title.isEmpty ? title : h.title;
      final name = uniqueFileName(
        sanitizeFileName(shownTitle, videoId),
        h.extension,
        names,
      );
      final beginF = writer.begin(name, h.mime);
      try {
        uri = await guard(beginF);
      } on _Cancelled {
        unawaited(beginF.then(writer.abort, onError: (_) {}));
        rethrow;
      }
      state = DownloadRunning(videoId: videoId, title: shownTitle, percent: 0);
      final target = uri!;
      await _pump(run, h, target, writer, notifier, shownTitle, signal);
      final size = await writer.finish(target);
      await db.addDownload(
        videoId: videoId,
        title: shownTitle,
        fileName: name,
        bitrateKbps: h.bitrateKbps,
        sizeBytes: size > 0 ? size : h.sizeBytes,
        durationMs: h.durationMs,
        contentUri: target,
      );
      uri = null; // اكتمل: لا يُحذف
      if (run == _run) {
        state = DownloadDone(videoId: videoId, title: shownTitle);
      }
    } catch (e) {
      if (uri != null) await writer.abort(uri);
      if (run == _run && state is DownloadRunning) {
        state = e is _Cancelled
            ? DownloadCancelled(videoId: videoId)
            : DownloadFailed(
                videoId: videoId,
                title: title,
                failure: mapAudioFailure(e, midStream: uri != null),
              );
      }
      if (e is! _Cancelled && e is! AppFailure) {
        debugPrint('download failed: $e');
      }
    } finally {
      if (run == _run) await notifier.stop();
    }
    return true;
  }

  /// هامش أمان فوق الحجم المتوقع عند فحص المساحة.
  static const _margin = 4 * 1024 * 1024;

  Future<void> _pump(
    int run,
    AudioStreamHandle h,
    String uri,
    MediaStoreWriter writer,
    DownloadNotifier notifier,
    String title,
    Completer<void> signal,
  ) {
    final done = Completer<void>();
    final stall = ref.read(downloadStallTimeoutProvider);
    var received = 0;
    var lastPercent = 0;
    late final StreamSubscription<List<int>> sub;
    Timer? timer;

    void fail(Object e) {
      timer?.cancel();
      sub.cancel();
      if (!done.isCompleted) done.completeError(e);
    }

    void arm() {
      timer?.cancel();
      timer = Timer(stall, () => fail(TimeoutException('stalled')));
    }

    arm();
    sub = h.bytes.listen(
      (chunk) async {
        sub.pause();
        try {
          await writer.write(uri, chunk);
          received += chunk.length;
          final p = h.sizeBytes > 0
              ? (received * 100 ~/ h.sizeBytes).clamp(0, 100)
              : 0;
          final cur = state;
          if (p != lastPercent && run == _run && cur is DownloadRunning) {
            lastPercent = p;
            state = DownloadRunning(
              videoId: cur.videoId,
              title: title,
              percent: p,
            );
            unawaited(notifier.progress(title, p));
          }
          arm();
          sub.resume();
        } catch (e) {
          fail(e);
        }
      },
      onError: fail,
      onDone: () {
        timer?.cancel();
        if (done.isCompleted) return;
        // مجرى انتهى قبل اكتمال الحجم = انقطاع، لا نحفظ ملفاً ناقصاً.
        if (received < h.sizeBytes) {
          done.completeError(const DownloadInterruptedFailure());
        } else {
          done.complete();
        }
      },
      cancelOnError: true,
    );
    signal.future.then((_) => fail(const _Cancelled()));
    return done.future;
  }

  /// فوري: يتحول إلى "أُلغي" حالاً ثم يُحذف الجزء المنزَّل في الخلفية.
  void cancel() {
    final s = state;
    if (s is! DownloadRunning) return;
    final sig = _cancelSignal;
    if (sig != null && !sig.isCompleted) sig.complete();
    state = DownloadCancelled(videoId: s.videoId);
  }

  /// يعيد الحالة الافتراضية (إزالة بطاقة الخطأ، أو بعد الاكتمال).
  void reset() {
    if (state is! DownloadRunning) state = const DownloadIdle();
  }
}

final downloadControllerProvider =
    NotifierProvider<DownloadController, DownloadState>(DownloadController.new);
