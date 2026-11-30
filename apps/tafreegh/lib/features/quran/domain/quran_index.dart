import '../../../core/arabic_normalizer.dart';

/// فهرس المصحف للمطابقة. كل الكلمات في مصفوفة مسطّحة واحدة بترتيب المصحف،
/// فيكون الامتداد عبر حدود الآيات اتصالاً عادياً. النص الأصلي لا يُعدَّل أبداً.
class QuranIndex {
  QuranIndex({
    required this.keys,
    required this.display,
    required this.ayahOf,
    required this.ayahFirst,
    required this.ayahLast,
    required this.ayahSurah,
    required this.ayahNumber,
    required this.grams,
    required this.shortAyahs,
  });

  /// مفتاح المقارنة المطبّع لكل كلمة (مسطّح).
  final List<String> keys;

  /// الكلمة الأصلية بالتشكيل كما في الملف (مسطّح).
  final List<String> display;

  /// فهرس الآية (داخلي) لكل موضع مسطّح.
  final List<int> ayahOf;
  final List<int> ayahFirst;
  final List<int> ayahLast;
  final List<int> ayahSurah;
  final List<int> ayahNumber;

  /// 4-gram مطبّع -> مواضع بدايته المسطّحة (داخل السورة الواحدة).
  final Map<String, List<int>> grams;

  /// آيات ≤ 3 كلمات: النص المطبّع الكامل -> فهارس الآيات.
  final Map<String, List<int>> shortAyahs;

  int get ayahCount => ayahFirst.length;
  int get wordCount => keys.length;
}

/// يبني الفهرس من نص Tanzil (`سورة|آية|نص`، وأسطر `#` تُتجاهل).
/// دالة نقية على المستوى الأعلى كي تعمل داخل Isolate عبر `compute`.
QuranIndex buildQuranIndex(String text) {
  final keys = <String>[];
  final display = <String>[];
  final ayahOf = <int>[];
  final ayahFirst = <int>[];
  final ayahLast = <int>[];
  final ayahSurah = <int>[];
  final ayahNumber = <int>[];
  List<String>? basmala;

  for (final raw in text.split('\n')) {
    final line = raw.trimRight();
    if (line.isEmpty || line.startsWith('#')) continue;
    final p1 = line.indexOf('|');
    final p2 = p1 < 0 ? -1 : line.indexOf('|', p1 + 1);
    if (p2 < 0) continue;
    final surah = int.tryParse(line.substring(0, p1));
    final ayah = int.tryParse(line.substring(p1 + 1, p2));
    if (surah == null || ayah == null) continue;

    var words = line
        .substring(p2 + 1)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    var wordKeys = words.map(normalizeArabicWord).toList();

    if (surah == 1 && ayah == 1) basmala = wordKeys.sublist(0, 4);
    // التنزيل يلصق البسملة بأول آية في كل سورة (عدا الفاتحة والتوبة): تُستبعد
    // من المطابقة والعرض لأنها ليست من الآية. الملف نفسه لا يُعدَّل.
    if (ayah == 1 && surah != 1 && surah != 9 && basmala != null) {
      final b = basmala;
      if (wordKeys.length > b.length &&
          List.generate(b.length, (i) => wordKeys[i] == b[i]).every((e) => e)) {
        words = words.sublist(b.length);
        wordKeys = wordKeys.sublist(b.length);
      }
    }

    // كلمة بلا حروف معتدّة (علامات فقط) تُلحق بسابقتها للعرض.
    final id = ayahFirst.length;
    final first = keys.length;
    for (var i = 0; i < words.length; i++) {
      if (wordKeys[i].isEmpty) {
        if (keys.length > first) {
          display[display.length - 1] = '${display.last} ${words[i]}';
        }
        continue;
      }
      keys.add(wordKeys[i]);
      display.add(words[i]);
      ayahOf.add(id);
    }
    if (keys.length == first) continue;
    ayahFirst.add(first);
    ayahLast.add(keys.length - 1);
    ayahSurah.add(surah);
    ayahNumber.add(ayah);
  }

  final grams = <String, List<int>>{};
  for (var a = 0; a < ayahFirst.length; a++) {
    // لا أي 4-gram يعبر حدود السور.
    var s = a;
    while (s + 1 < ayahFirst.length && ayahSurah[s + 1] == ayahSurah[a]) {
      s++;
    }
    final end = ayahLast[s];
    if (a > 0 && ayahSurah[a - 1] == ayahSurah[a]) continue;
    for (var p = ayahFirst[a]; p + 3 <= end; p++) {
      grams
          .putIfAbsent(
            '${keys[p]} ${keys[p + 1]} ${keys[p + 2]} ${keys[p + 3]}',
            () => <int>[],
          )
          .add(p);
    }
  }

  final shortAyahs = <String, List<int>>{};
  for (var a = 0; a < ayahFirst.length; a++) {
    final n = ayahLast[a] - ayahFirst[a] + 1;
    if (n > 3) continue;
    shortAyahs
        .putIfAbsent(
          keys.sublist(ayahFirst[a], ayahLast[a] + 1).join(' '),
          () => <int>[],
        )
        .add(a);
  }

  return QuranIndex(
    keys: keys,
    display: display,
    ayahOf: ayahOf,
    ayahFirst: ayahFirst,
    ayahLast: ayahLast,
    ayahSurah: ayahSurah,
    ayahNumber: ayahNumber,
    grams: grams,
    shortAyahs: shortAyahs,
  );
}
