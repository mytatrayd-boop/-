/// وصف مسار ترجمة متاح (مستقل عن حزمة الجلب).
class TrackInfo {
  const TrackInfo({
    required this.languageCode,
    required this.isAuto,
    required this.ref,
  });

  final String languageCode;
  final bool isAuto;

  /// مرجع المنفذ لتنزيل المسار.
  final Object ref;
}

bool isArabicCode(String code) {
  final c = code.toLowerCase();
  return c == 'ar' || c.startsWith('ar-') || c.startsWith('ar_');
}

/// يختار المسار العربي: اليدوي أولاً ثم التلقائي؛ null إن لم يوجد عربي.
TrackInfo? selectArabicTrack(List<TrackInfo> tracks) {
  final arabic = tracks.where((t) => isArabicCode(t.languageCode)).toList();
  for (final t in arabic) {
    if (!t.isAuto) return t;
  }
  return arabic.isEmpty ? null : arabic.first;
}
