import '../domain/sentence_splitter.dart' show CaptionSegment;

export '../domain/sentence_splitter.dart' show CaptionSegment;

/// ترجمة عربية مجلوبة لفيديو. الأوقات داخلية فقط.
class CaptionTrack {
  const CaptionTrack({
    required this.videoId,
    required this.title,
    required this.segments,
    required this.isAuto,
    required this.languageCode,
  });

  final String videoId;
  final String title;
  final List<CaptionSegment> segments;

  /// true للترجمة التلقائية (تنبيه الجودة).
  final bool isAuto;
  final String languageCode;
}

/// واجهة الجلب الوحيدة؛ ترمي AppFailure فقط.
abstract interface class CaptionSource {
  Future<CaptionTrack> fetch(String videoId);
}
