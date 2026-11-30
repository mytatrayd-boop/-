/// تطبيع عربي للمطابقة فقط؛ لا يُستخدم للعرض أبداً (ARCHITECTURE §6).
///
/// يحذف التشكيل والتطويل وعلامات المصحف الصغيرة، ويوحّد الألف والياء والتاء
/// المربوطة والهمزات، ويحذف الألف كلياً من مفتاح المقارنة حتى تتطابق كتابات مثل
/// «الرحمن» و«الرحمان» و«الصراط» و«الصرط».
final _marks = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');
final _nonLetters = RegExp(r'[^\p{L}]', unicode: true);

const _charMap = {
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ى': 'ي',
  'ی': 'ي',
  'ة': 'ه',
  'ؤ': 'و',
  'ئ': 'ي',
  'ک': 'ك',
};

/// مفتاح مقارنة لكلمة واحدة؛ فارغ إن لم تحوِ حرفاً يُعتد به.
String normalizeArabicWord(String word) {
  final buf = StringBuffer();
  for (final rune in word.replaceAll(_marks, '').runes) {
    final ch = String.fromCharCode(rune);
    final mapped = _charMap[ch] ?? ch;
    // الألف والهمزة المفردة تُحذفان من المفتاح.
    if (mapped == 'ا' || mapped == 'ء') continue;
    buf.write(mapped);
  }
  return buf.toString().replaceAll(_nonLetters, '').toLowerCase();
}
