/// خيار مجرى صوت (مستقل عن الحزمة ليسهل الاختبار).
class AudioOption<T> {
  const AudioOption({
    required this.isM4a,
    required this.bitrateKbps,
    required this.sizeBytes,
    required this.ref,
  });

  /// حاوية mp4 (AAC) وليست webm (Opus).
  final bool isM4a;
  final int bitrateKbps;
  final int sizeBytes;
  final T ref;
}

/// m4a أولاً (بلا تحويل)، ثم الأعلى معدل بت. يعيد null إن لم يوجد m4a:
/// لا نعيد webm لأن الاسم والصيغة المقررة m4a فقط (DECISIONS).
AudioOption<T>? pickBestAudio<T>(List<AudioOption<T>> options) {
  AudioOption<T>? best;
  for (final o in options) {
    if (!o.isM4a) continue;
    if (best == null || o.bitrateKbps > best.bitrateKbps) best = o;
  }
  return best;
}
