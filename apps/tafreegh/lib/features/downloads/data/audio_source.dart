/// مجرى صوت جاهز للقراءة. الصيغة الحقيقية m4a (AAC) بلا تحويل.
class AudioStreamHandle {
  const AudioStreamHandle({
    required this.title,
    required this.durationMs,
    required this.sizeBytes,
    required this.bitrateKbps,
    required this.bytes,
    this.extension = 'm4a',
    this.mime = 'audio/mp4',
  });

  final String title;
  final int? durationMs;

  /// الحجم المتوقع (لفحص المساحة وحساب النسبة).
  final int sizeBytes;
  final int bitrateKbps;
  final String extension;
  final String mime;
  final Stream<List<int>> bytes;
}

/// واجهة جلب الصوت الوحيدة (مثل CaptionSource)؛ ترمي AppFailure فقط.
abstract interface class AudioSource {
  Future<AudioStreamHandle> open(String videoId);
}
