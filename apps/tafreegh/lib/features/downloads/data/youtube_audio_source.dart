import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../../core/app_failure.dart';
import '../domain/audio_stream_selector.dart';
import 'audio_source.dart';

/// يحوّل استثناء التنزيل إلى AppFailure. [midStream] = بعد بدء استلام البايتات.
AppFailure mapAudioFailure(Object e, {bool midStream = false}) {
  if (e is AppFailure) return e;
  if (e is TimeoutException) {
    return midStream ? const DownloadTimeoutFailure() : const TimeoutFailure();
  }
  if (e is SocketException || e.runtimeType.toString() == 'ClientException') {
    return midStream
        ? const DownloadInterruptedFailure()
        : const OfflineFailure();
  }
  // محمي، مقيّد بالعمر، خاص، يتطلب شراء، غير متاح.
  if (e is VideoUnplayableException) return const AudioUnavailableFailure();
  if (e is RequestLimitExceededException) return const DownloadFailedFailure();
  if (e is YoutubeExplodeException ||
      e is FormatException ||
      e is TypeError ||
      e is StateError) {
    return midStream
        ? const DownloadInterruptedFailure()
        : const ParserBrokeFailure();
  }
  return const DownloadFailedFailure();
}

class YoutubeAudioSource implements AudioSource {
  YoutubeAudioSource([
    YoutubeExplode? yt,
    this.timeout = const Duration(seconds: 30),
  ]) : _yt = yt ?? YoutubeExplode();
  final YoutubeExplode _yt;
  final Duration timeout;

  @override
  Future<AudioStreamHandle> open(String videoId) async {
    try {
      return await _open(videoId).timeout(timeout);
    } catch (e) {
      throw mapAudioFailure(e);
    }
  }

  Future<AudioStreamHandle> _open(String videoId) async {
    final video = await _yt.videos.get(videoId);
    if (video.isLive) throw const LiveStreamFailure();
    final manifest = await _yt.videos.streams.getManifest(videoId);
    final best = pickBestAudio([
      for (final s in manifest.audioOnly)
        AudioOption<AudioOnlyStreamInfo>(
          isM4a: s.container == StreamContainer.mp4,
          bitrateKbps: (s.bitrate.bitsPerSecond / 1000).round(),
          sizeBytes: s.size.totalBytes,
          ref: s,
        ),
    ]);
    if (best == null) throw const AudioUnavailableFailure();
    return AudioStreamHandle(
      title: video.title,
      durationMs: video.duration?.inMilliseconds,
      sizeBytes: best.sizeBytes,
      bitrateKbps: best.bitrateKbps,
      bytes: _yt.videos.streams.get(best.ref),
    );
  }

  void close() => _yt.close();
}
