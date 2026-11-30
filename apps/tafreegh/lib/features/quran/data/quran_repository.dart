import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../transcribe/domain/quran_matcher.dart';
import '../../transcribe/domain/transcript_line.dart';
import '../domain/quran_index.dart';

const quranAssetPath = 'assets/quran/quran-uthmani.txt';

class _MatchJob {
  const _MatchJob(this.sentences, this.index);
  final List<String> sentences;
  final QuranIndex index;
}

List<TranscriptLine> _runMatch(_MatchJob job) =>
    matchQuran(job.sentences, job.index);

/// يحمّل أصل المصحف مرة واحدة ويفهرسه في Isolate، ويشغّل المطابقة في Isolate.
class QuranRepository {
  QuranRepository({Future<String> Function()? loadText})
    : _loadText = loadText ?? (() => rootBundle.loadString(quranAssetPath));

  final Future<String> Function() _loadText;
  Future<QuranIndex>? _index;

  Future<QuranIndex> index() => _index ??= _build();

  Future<QuranIndex> _build() async {
    final text = await _loadText();
    return compute(buildQuranIndex, text);
  }

  /// يمرّر الجمل بالمطابقة خارج خيط الواجهة.
  Future<List<TranscriptLine>> annotate(List<String> sentences) async {
    final idx = await index();
    return compute(_runMatch, _MatchJob(sentences, idx));
  }
}
