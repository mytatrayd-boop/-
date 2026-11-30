/// جزء ترجمة واحد. الأوقات للاستخدام الداخلي فقط ولا تظهر في المخرج.
class CaptionSegment {
  const CaptionSegment({
    required this.text,
    required this.startMs,
    required this.durationMs,
  });

  final String text;
  final int startMs;
  final int durationMs;
}

/// كلمة مع وقت بدايتها (داخلياً) وعلامة قطع قبلها عند توقف طويل.
class _Word {
  _Word(this.text, this.startMs, {this.breakBefore = false});
  final String text;
  final int startMs;
  final bool breakBefore;
}

/// تجاوز مسموح لـ maxWords عند دمج سطر الكلمة الواحدة (SPEC §3 القاعدة 5).
const _overflow = 2;

const _terminators = '.؟!؛?۔';
const _closers = ')]}»"\'”’';
const _standaloneConjunctions = {
  'و',
  'ف',
  'ثم',
  'لكن',
  'ولكن',
  'أو',
  'او',
  'بل',
};

final _bracketed = RegExp(r'\[[^\]]*\]');
final _timeLike = RegExp(
  r'(?<![\d٠-٩])[\d٠-٩]{1,2}:[\d٠-٩]{2}(?::[\d٠-٩]{2})?(?:[.,][\d٠-٩]+)?(?![\d٠-٩])',
);
final _afterTerminator = RegExp('([؟!؛۔?])(?=[^\\s.؟!؛?۔)\\]}»"\'”’])');

bool _endsSentence(String word) {
  var i = word.length;
  while (i > 0 && _closers.contains(word[i - 1])) {
    i--;
  }
  return i > 0 && _terminators.contains(word[i - 1]);
}

bool _hasTerminatorWord(String w) => _endsSentence(w);

/// يقسّم أجزاء الترجمة إلى جمل، كل جملة سطر (SPEC §3). لا أوقات في المخرج
/// ولا أسطر فارغة.
List<String> splitSentences(
  List<CaptionSegment> segments, {
  int maxWords = 25,
  int gapMs = 1500,
}) {
  // 1) تنظيف ودمج مع إزالة تداخل الترجمة التلقائية.
  final words = <_Word>[];
  String? prevCleaned;
  int? prevEnd;
  for (final seg in segments) {
    final cleaned = seg.text
        .replaceAll(_bracketed, ' ')
        .replaceAll('♪', ' ')
        .replaceAll(_timeLike, ' ')
        .replaceAllMapped(_afterTerminator, (m) => '${m[1]} ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) continue;
    if (cleaned == prevCleaned) {
      prevEnd = _max(prevEnd, seg.startMs + seg.durationMs);
      continue;
    }
    prevCleaned = cleaned;
    var tokens = cleaned.split(' ');

    var overlap = 0;
    final maxK = tokens.length < words.length ? tokens.length : words.length;
    // تداخل زمني مع الجزء السابق دليل كافٍ لتكرار كلمة واحدة.
    final timeOverlap = prevEnd != null && seg.startMs < prevEnd;
    final minK = timeOverlap ? 1 : 2;
    for (var k = maxK; k >= minK; k--) {
      var same = true;
      for (var j = 0; j < k; j++) {
        if (words[words.length - k + j].text != tokens[j]) {
          same = false;
          break;
        }
      }
      if (same) {
        overlap = k;
        break;
      }
    }
    tokens = tokens.sublist(overlap);
    final end = seg.startMs + seg.durationMs;
    if (tokens.isEmpty) {
      prevEnd = _max(prevEnd, end);
      continue;
    }
    final hasGap =
        overlap == 0 && prevEnd != null && seg.startMs - prevEnd > gapMs;
    for (var i = 0; i < tokens.length; i++) {
      words.add(_Word(tokens[i], seg.startMs, breakBefore: i == 0 && hasGap));
    }
    prevEnd = _max(prevEnd, end);
  }
  if (words.isEmpty) return [];

  // 2) القطع عند الترقيم؛ 3) وإن لم يوجد ترقيم إطلاقاً فعند التوقفات الطويلة.
  final hasPunctuation = words.any((w) => _hasTerminatorWord(w.text));
  final sentences = <List<String>>[];
  var current = <String>[];
  for (final w in words) {
    if (!hasPunctuation && w.breakBefore && current.isNotEmpty) {
      sentences.add(current);
      current = <String>[];
    }
    current.add(w.text);
    if (_endsSentence(w.text)) {
      sentences.add(current);
      current = <String>[];
    }
  }
  if (current.isNotEmpty) sentences.add(current);

  // 4) تقطيع الجمل الطويلة.
  var lines = <List<String>>[];
  for (final s in sentences) {
    lines.addAll(_splitLong(s, maxWords));
  }

  // 5) دمج سطر الكلمة الواحدة بجاره، إلا إن كان جملة كاملة (منتهياً بترقيم).
  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (line.length == 1 && !_endsSentence(line.first) && lines.length > 1) {
      final prevOk =
          i > 0 &&
          !_endsSentence(lines[i - 1].last) &&
          lines[i - 1].length + 1 <= maxWords + _overflow;
      final nextOk =
          i + 1 < lines.length &&
          lines[i + 1].length + 1 <= maxWords + _overflow;
      if (prevOk) {
        lines[i - 1].addAll(line);
        lines.removeAt(i);
        continue;
      } else if (nextOk) {
        lines[i + 1].insertAll(0, line);
        lines.removeAt(i);
        continue;
      }
    }
    i++;
  }

  return [
    for (final l in lines)
      if (l.join(' ').trim().isNotEmpty) l.join(' ').trim(),
  ];
}

int _max(int? a, int b) => a == null || b > a ? b : a;

bool _isConjunction(String w) =>
    _standaloneConjunctions.contains(w) ||
    (w.length >= 3 && (w.startsWith('و') || w.startsWith('ف')));

List<List<String>> _splitLong(List<String> words, int maxWords) {
  if (words.length <= maxWords) return [words];
  final mid = words.length ~/ 2;
  int? best;
  var bestScore = 1 << 30;
  for (var i = mid - 5; i <= mid + 5; i++) {
    if (i <= 0 || i >= words.length) continue;
    if (i > maxWords || words.length - i < 1) continue;
    final w = words[i];
    if (!_isConjunction(w)) continue;
    // الحرف المستقل أفضل من الملتصق؛ ثم الأقرب إلى المنتصف.
    final standalone = _standaloneConjunctions.contains(w);
    final score = (i - mid).abs() * 2 + (standalone ? 0 : 20);
    if (score < bestScore) {
      bestScore = score;
      best = i;
    }
  }
  final cut = best ?? maxWords;
  return [
    ..._splitLong(words.sublist(0, cut), maxWords),
    ..._splitLong(words.sublist(cut), maxWords),
  ];
}
