/// أسماء ملفات التنزيل (SPEC §9-4). دوال نقية.
library;

const maxFileNameChars = 100;

final _forbidden = RegExp(r'[/\\:*?"<>|\u0000-\u001F]');

/// ينظّف [title] من الأحرف الممنوعة ويقصّه إلى نحو 100 حرف.
/// إن صار فارغاً يُستخدم [videoId].
String sanitizeFileName(String title, String videoId) {
  var s = title
      .replaceAll(_forbidden, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (s.runes.length > maxFileNameChars) {
    s = String.fromCharCodes(s.runes.take(maxFileNameChars)).trim();
  }
  // نقاط/مسافات في الطرفين تسبب مشاكل في أسماء الملفات.
  s = s.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  return s.isEmpty ? videoId : s;
}

/// اسم كامل بالامتداد غير مستخدم في [existing] (مقارنة بلا حساسية للحالة).
/// عند التكرار: `عنوان (2).m4a` ثم `(3)`.
String uniqueFileName(String base, String ext, Iterable<String> existing) {
  final taken = {for (final e in existing) e.toLowerCase()};
  var name = '$base.$ext';
  var n = 2;
  while (taken.contains(name.toLowerCase())) {
    name = '$base ($n).$ext';
    n++;
  }
  return name;
}
