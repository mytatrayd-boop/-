import '../../../core/arabic_normalizer.dart';
import '../../quran/domain/quran_index.dart';
import 'transcript_line.dart';

/// أقل عدد كلمات متتالية لقبول مطابقة (SPEC §4).
const minMatchWords = 4;

/// أقل عدد كلمات لجملة تساوي آية قصيرة بالكامل. الكلمة المنفردة (مثل «الرحمن»)
/// لا تُميَّز لأنها شائعة في الكلام العادي (تفضيل ترك الآية غير مميّزة).
const minShortAyahWords = 2;

/// علامة الحذف عند عرض جزء من آية (قرار مؤقت، DECISIONS).
const ellipsis = '…';

/// إن بقي قبل المقطع أقل من هذا العدد من كلمات الآية يُمَدّ إلى بدايتها.
const minPrefixWords = 3;

/// يحوّل الجمل إلى أسطر: كلام عادي أو آية بنص المصحف الأصلي.
/// دالة نقية بلا Flutter ولا شبكة؛ الفهرس يُبنى مرة واحدة بـ [buildQuranIndex].
List<TranscriptLine> matchQuran(List<String> sentences, QuranIndex index) {
  final out = <TranscriptLine>[];
  for (final s in sentences) {
    out.addAll(_matchSentence(s, index));
  }
  return out;
}

class _Event {
  _Event(this.i, this.q, this.exact);
  final int i; // موضع كلمة الجملة (مفتاحياً)
  final int q; // الموضع المسطّح في المصحف
  final bool exact;
}

class _Cand {
  _Cand(
    this.sS,
    this.sE,
    this.qS,
    this.qE,
    this.errors,
    this.whole,
    this.gramKey,
  );
  final int sS, sE, qS, qE, errors;
  final bool whole; // تغطي آية/آيات كاملة
  final String? gramKey;
  int get len => sE - sS + 1;
}

List<TranscriptLine> _matchSentence(String sentence, QuranIndex x) {
  final tokens = sentence
      .trim()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return const [];
  final keys = <String>[];
  final tokIdx = <int>[];
  for (var t = 0; t < tokens.length; t++) {
    final k = normalizeArabicWord(tokens[t]);
    if (k.isEmpty) continue;
    keys.add(k);
    tokIdx.add(t);
  }
  final n = keys.length;
  if (n == 0) return [TranscriptLine.normal(tokens.join(' '))];

  final cands = <_Cand>[];

  // (أ) جملة كاملة = آية قصيرة (2-3 كلمات) تماماً.
  if (n >= minShortAyahWords && n < minMatchWords) {
    for (final a in x.shortAyahs[keys.join(' ')] ?? const <int>[]) {
      cands.add(_Cand(0, n - 1, x.ayahFirst[a], x.ayahLast[a], 0, true, null));
    }
  }

  // (ب) بذور 4-gram ثم تمديد مع سماح بخطأ لكل 10 كلمات.
  final seen = <int>{};
  final total = x.wordCount;
  for (var i = 0; i + minMatchWords <= n; i++) {
    final gk = '${keys[i]} ${keys[i + 1]} ${keys[i + 2]} ${keys[i + 3]}';
    for (final q in x.grams[gk] ?? const <int>[]) {
      if (seen.contains(i * total + q)) continue;
      final c = _extend(keys, i, q, x, gk, seen);
      if (c != null) cands.add(c);
    }
  }

  // اختيار غير متداخل: الأطول ثم الأقل أخطاء، وتُرفض المناطق الملتبسة.
  cands.sort((a, b) {
    final l = b.len.compareTo(a.len);
    if (l != 0) return l;
    final e = a.errors.compareTo(b.errors);
    return e != 0 ? e : a.qS.compareTo(b.qS);
  });
  // مطابقة 4 كلمات فقط لا تُقبل إن تكرر المقطع في المصحف إلا لو كانت آية كاملة.
  final pool = cands
      .where(
        (c) =>
            c.whole ||
            c.len > minMatchWords ||
            c.gramKey == null ||
            (x.grams[c.gramKey]?.length ?? 0) == 1,
      )
      .toList();

  final accepted = <_Cand>[];
  final blocked = <(int, int)>[];
  bool blockedHit(int s, int e) => blocked.any((r) => s <= r.$2 && e >= r.$1);
  for (final c in pool) {
    if (blockedHit(c.sS, c.sE)) continue;
    final contenders =
        pool
            .where(
              (o) =>
                  o.sS <= c.sE &&
                  o.sE >= c.sS &&
                  o.len >= c.len - 1 &&
                  !identical(o, c),
            )
            .toList()
          ..insert(0, c);
    final groups = <String, List<_Cand>>{};
    for (final o in contenders) {
      groups.putIfAbsent(_displayKey(o, x), () => []).add(o);
    }
    _Cand? pick;
    if (groups.length == 1) {
      pick = c;
    } else {
      final wholeGroups = groups.values
          .where((g) => g.any((o) => o.whole))
          .toList();
      if (wholeGroups.length == 1) {
        pick = wholeGroups.first.firstWhere((o) => o.whole);
      }
    }
    if (pick != null) {
      accepted.add(pick);
      blocked.add((pick.sS, pick.sE));
    } else {
      blocked.add((
        contenders.map((o) => o.sS).reduce((a, b) => a < b ? a : b),
        contenders.map((o) => o.sE).reduce((a, b) => a > b ? a : b),
      ));
    }
  }
  accepted.sort((a, b) => a.sS.compareTo(b.sS));

  // التجميع: [قبل] [آية] [بعد] مع بقاء الكلام العادي في سطره.
  final out = <TranscriptLine>[];
  void addNormal(int fromTok, int toTokExclusive, {required bool letters}) {
    if (fromTok >= toTokExclusive) return;
    final part = tokens.sublist(fromTok, toTokExclusive);
    if (letters || part.any((t) => normalizeArabicWord(t).isNotEmpty)) {
      out.add(TranscriptLine.normal(part.join(' ')));
    }
  }

  var cursor = 0;
  for (final c0 in accepted) {
    final c = _extendToAyahStart(c0, keys, x, minStart: _lastEnd(accepted, c0));
    addNormal(cursor, tokIdx[c.sS], letters: false);
    var p = c.qS;
    while (p <= c.qE) {
      final a = x.ayahOf[p];
      final end = x.ayahLast[a] < c.qE ? x.ayahLast[a] : c.qE;
      var text = x.display.sublist(p, end + 1).join(' ');
      // علامة حذف في الجهة المقتطعة حتى لا يُشوَّه المعنى.
      if (p > x.ayahFirst[a]) text = '$ellipsis $text';
      if (end < x.ayahLast[a]) text = '$text $ellipsis';
      out.add(TranscriptLine.ayah(text));
      p = end + 1;
    }
    cursor = tokIdx[c.sE] + 1;
  }
  addNormal(cursor, tokens.length, letters: false);
  return out;
}

/// نهاية المطابقة السابقة (موضع كلمة الجملة) كي لا يتداخل التمديد معها.
int _lastEnd(List<_Cand> accepted, _Cand c) {
  var m = -1;
  for (final o in accepted) {
    if (o.sE < c.sS && o.sE > m) m = o.sE;
  }
  return m + 1;
}

/// إن تبقّى قبل المقطع أقل من 3 كلمات من أول الآية (مثل «يا أيها» قبل «الذين
/// آمنوا») يُمَدّ المقطع إلى بداية الآية، بشرط وجود تلك الكلمات في الجملة قبله
/// وتطابق واحدة منها على الأقل (تسامحاً مع خطأ في الترجمة التلقائية).
_Cand _extendToAyahStart(
  _Cand c,
  List<String> keys,
  QuranIndex x, {
  required int minStart,
}) {
  final first = x.ayahFirst[x.ayahOf[c.qS]];
  final k = c.qS - first;
  if (k <= 0 || k >= minPrefixWords || c.sS - k < minStart) return c;
  var hits = 0;
  for (var j = 0; j < k; j++) {
    if (keys[c.sS - k + j] == x.keys[first + j]) hits++;
  }
  if (hits == 0) return c;
  return _Cand(c.sS - k, c.sE, first, c.qE, c.errors, c.whole, c.gramKey);
}

String _displayKey(_Cand c, QuranIndex x) {
  final parts = <String>[];
  var p = c.qS;
  while (p <= c.qE) {
    final a = x.ayahOf[p];
    final end = x.ayahLast[a] < c.qE ? x.ayahLast[a] : c.qE;
    parts.add(x.display.sublist(p, end + 1).join(' '));
    p = end + 1;
  }
  return parts.join('\u0001');
}

/// يمدّد بذرة (i,q) يميناً ويساراً. الخطأ (استبدال/إدراج/حذف كلمة) يُقبل
/// فقط إن أعقبته كلمتان مطابقتان، ثم تُقلَّص الأطراف حتى لا يتجاوز الأخطاء
/// كلمة لكل 10 كلمات.
_Cand? _extend(
  List<String> s,
  int i,
  int q,
  QuranIndex x,
  String gk,
  Set<int> seen,
) {
  final total = x.wordCount;
  final surahOfQ = x.ayahSurah[x.ayahOf[q]];
  bool inSurah(int p) =>
      p >= 0 && p < total && x.ayahSurah[x.ayahOf[p]] == surahOfQ;
  bool eq(int si, int qp) =>
      si >= 0 && si < s.length && inSurah(qp) && s[si] == x.keys[qp];

  List<_Event> walk(int step) {
    final ev = <_Event>[];
    var ci = i + (step > 0 ? 3 : 0);
    var cq = q + (step > 0 ? 3 : 0);
    while (true) {
      final ni = ci + step, nq = cq + step;
      if (ni < 0 || ni >= s.length || !inSurah(nq)) break;
      if (eq(ni, nq)) {
        ev.add(_Event(ni, nq, true));
        ci = ni;
        cq = nq;
      } else if (eq(ni + step, nq + step) && eq(ni + 2 * step, nq + 2 * step)) {
        ev.add(_Event(ni, nq, false)); // استبدال
        ci = ni;
        cq = nq;
      } else if (eq(ni + step, nq) && eq(ni + 2 * step, nq + step)) {
        ev.add(_Event(ni, nq, false)); // كلمة زائدة في الجملة
        ci = ni;
      } else if (eq(ni, nq + step) && eq(ni + step, nq + 2 * step)) {
        ev.add(_Event(ni, nq, false)); // كلمة ناقصة من الجملة
        cq = nq;
      } else {
        break;
      }
    }
    return ev;
  }

  var events = <_Event>[
    ...walk(-1).reversed,
    for (var k = 0; k < 4; k++) _Event(i + k, q + k, true),
    ...walk(1),
  ];

  // قلّص الأخطاء الزائدة من الطرف الذي يُبقي المقطع الأطول.
  int errs(List<_Event> e) => e.where((v) => !v.exact).length;
  int span(List<_Event> e) {
    final ex = e.where((v) => v.exact);
    return ex.last.i - ex.first.i + 1;
  }

  while (errs(events) > span(events) ~/ 10) {
    final first = events.indexWhere((v) => !v.exact);
    final last = events.lastIndexWhere((v) => !v.exact);
    final a = events.sublist(0, last); // قطع عند آخر خطأ
    final b = events.sublist(first + 1); // قطع عند أول خطأ
    final la = a.any((v) => v.exact) ? span(a) : 0;
    final lb = b.any((v) => v.exact) ? span(b) : 0;
    events = la >= lb ? a : b;
    if (events.every((v) => !v.exact)) return null;
  }

  // يجب أن يبقى مقطع من 4 كلمات متتالية تماماً.
  var run = 0, best = 0;
  for (final e in events) {
    run = e.exact ? run + 1 : 0;
    if (run > best) best = run;
  }
  if (best < minMatchWords) return null;
  for (final e in events) {
    if (e.exact) seen.add(e.i * total + e.q);
  }

  final ex = events.where((v) => v.exact).toList();
  final qS = ex.first.q, qE = ex.last.q;
  final whole =
      qS == x.ayahFirst[x.ayahOf[qS]] && qE == x.ayahLast[x.ayahOf[qE]];
  return _Cand(ex.first.i, ex.last.i, qS, qE, errs(events), whole, gk);
}
