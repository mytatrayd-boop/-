import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/quran/domain/quran_index.dart';
import 'package:tafreegh/features/transcribe/domain/quran_matcher.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

void main() {
  late QuranIndex x;
  late String text;

  setUpAll(() {
    text = File('assets/quran/quran-uthmani.txt').readAsStringSync();
    x = buildQuranIndex(text);
  });

  // نص آية من الملف كما هو (مرجع الاختبار)، بلا بسملة الملصقة.
  String ayah(int s, int n) {
    final a = List.generate(
      x.ayahCount,
      (i) => i,
    ).firstWhere((i) => x.ayahSurah[i] == s && x.ayahNumber[i] == n);
    return x.display.sublist(x.ayahFirst[a], x.ayahLast[a] + 1).join(' ');
  }

  List<TranscriptLine> run(String s) => matchQuran([s], x);

  test('آية كاملة بلا تشكيل تظهر بنص المصحف', () {
    final r = run(
      'إلا الذين آمنوا وعملوا الصالحات وتواصوا بالحق وتواصوا بالصبر',
    );
    expect(r, [TranscriptLine.ayah(ayah(103, 3))]);
    expect(r.single.rendered, '«${ayah(103, 3)}»');
  });

  test('آية كاملة مكتوبة بالتشكيل نفسه ترجع مطابقة للأصل', () {
    final r = run(ayah(103, 3));
    expect(r, [TranscriptLine.ayah(ayah(103, 3))]);
  });

  test('SPEC: قال تعالى بسم الله الرحمن الرحيم', () {
    final r = run('قال تعالى بسم الله الرحمن الرحيم');
    expect(r, [
      const TranscriptLine.normal('قال تعالى'),
      TranscriptLine.ayah(ayah(1, 1)),
    ]);
  });

  test('جزء من آية داخل كلام: قبل وآية وبعد', () {
    final r = run(
      'قال الشيخ ان الله لا يغير ما بقوم حتى يغيروا ما بأنفسهم وهذا مهم جدا',
    );
    expect(r.length, 3);
    expect(r[0], const TranscriptLine.normal('قال الشيخ'));
    expect(r[1].kind, LineKind.ayah);
    expect(r[1].text.startsWith('$ellipsis '), isTrue);
    expect(r[1].text.endsWith(' $ellipsis'), isTrue);
    final core = r[1].text.substring(2, r[1].text.length - 2);
    expect(ayah(13, 11), contains(core));
    expect(core.split(' ').length, 10);
    expect(r[2], const TranscriptLine.normal('وهذا مهم جدا'));
  });

  test('آيتان متتاليتان: سطر لكل آية', () {
    final r = run(
      'إن الإنسان لفي خسر إلا الذين آمنوا وعملوا الصالحات وتواصوا بالحق وتواصوا بالصبر',
    );
    expect(r, [
      TranscriptLine.ayah(ayah(103, 2)),
      TranscriptLine.ayah(ayah(103, 3)),
    ]);
  });

  test('خطأ كلمة واحدة في 12 كلمة (ترجمة تلقائية) يُقبل', () {
    final r = run('الله لا اله الا هو الحق القيوم لا تاخذه سنه ولا نوم');
    expect(r.length, 1);
    final words = ayah(2, 255).split(' ');
    expect(
      r.single,
      TranscriptLine.ayah('${words.take(12).join(' ')} $ellipsis'),
    );
  });

  test('خطآن في 12 كلمة لا يُقبلان معاً: لا تمتد الآية فوق السماح', () {
    final r = run('الله لا اله الا هو الحق القيوم لا تاخذه سنه ولا تعب');
    // لا يجوز أن يتضمن الناتج مقطعاً فيه كلمة الخطأ الأول والثاني معاً.
    for (final l in r.where((l) => l.kind == LineKind.ayah)) {
      expect(
        l.text.split(' ').where((w) => w != ellipsis).length,
        lessThan(12),
      );
    }
  });

  test('آية قصيرة (كلمتان) تساوي الجملة كلها تُميَّز', () {
    expect(run('علم القرآن'), [TranscriptLine.ayah(ayah(55, 2))]);
  });

  test('آية قصيرة داخل جملة أطول لا تُميَّز', () {
    final r = run('هو علم القرآن للناس');
    expect(r, [const TranscriptLine.normal('هو علم القرآن للناس')]);
  });

  test('كلمة واحدة مطابقة لآية لا تُميَّز', () {
    expect(run('الرحمن'), [const TranscriptLine.normal('الرحمن')]);
  });

  test('سلبيات كاذبة: كلام عادي يشبه آية في 2-3 كلمات', () {
    for (final s in [
      'الحمد لله على كل حال',
      'نحن الذين آمنوا بهذه الفكرة من البداية',
      'إن الله كان رحيما بنا جميعا',
      'قال لي صديقي ان الله',
    ]) {
      expect(run(s), [TranscriptLine.normal(s)], reason: s);
    }
  });

  test('مقطع من 4 كلمات متكرر في مواضع كثيرة لا يُميَّز', () {
    const s = 'يا أيها الذين آمنوا هذا كلام مهم';
    expect(run(s), [const TranscriptLine.normal(s)]);
  });

  test('نص ليس في المصحف لا يُميَّز', () {
    const s = 'اليوم ذهبنا إلى السوق واشترينا الخبز والحليب والفاكهة الطازجة';
    expect(run(s), [const TranscriptLine.normal(s)]);
  });

  test('آية مكررة بنص واحد (الرحمن 13) تُقبل لأن العرض واحد', () {
    final r = run('فبأي آلاء ربكما تكذبان');
    expect(r.length, 1);
    expect(r.single.kind, LineKind.ayah);
    expect(r.single.text, ayah(55, 13));
  });

  test('عدة جمل، وجمل فارغة، وقائمة فارغة', () {
    expect(matchQuran([], x), isEmpty);
    expect(matchQuran(['', '   '], x), isEmpty);
    final r = matchQuran(['مرحبا بكم', 'والعصر إن الإنسان لفي خسر'], x);
    expect(r.first, const TranscriptLine.normal('مرحبا بكم'));
    expect(r.last, TranscriptLine.ayah(ayah(103, 2)));
  });

  test('الترقيم بعد الآية لا ينتج سطراً مستقلاً', () {
    final r = run('بسم الله الرحمن الرحيم .');
    expect(r, [TranscriptLine.ayah(ayah(1, 1))]);
  });

  test('2:43 تُميَّز كاملة رغم الألف الخنجرية (الصلاة والزكاة)', () {
    final r = run('وأقيموا الصلاة وآتوا الزكاة واركعوا مع الراكعين');
    expect(r, [TranscriptLine.ayah(ayah(2, 43))]);
  });

  test('الحياة الدنيا: بداية 6:32 بعلامة حذف في آخرها', () {
    final r = run('وما الحياة الدنيا إلا لعب ولهو');
    expect(r.length, 1);
    expect(r.single.kind, LineKind.ayah);
    expect(r.single.text, startsWith(ayah(6, 32).split(' ').take(3).join(' ')));
    expect(r.single.text.endsWith(' $ellipsis'), isTrue);
  });

  test('107:4-5 بلا ساهون: علامة حذف في آخر الجزء المقتطع', () {
    final r = run('فويل للمصلين الذين هم عن صلاتهم');
    expect(r, [
      TranscriptLine.ayah(ayah(107, 4)),
      TranscriptLine.ayah(
        '${ayah(107, 5).split(' ').take(4).join(' ')} $ellipsis',
      ),
    ]);
  });

  test('جزء من أول الآية يُحذف آخره: علامة في النهاية فقط', () {
    final r = run('الله لا اله الا هو الحي القيوم');
    expect(r.single.text.endsWith(' $ellipsis'), isTrue);
    expect(r.single.text.startsWith(ellipsis), isFalse);
  });

  test('بقاء أقل من 3 كلمات قبل المقطع: يُمَدّ إلى بداية الآية', () {
    // «لى» خطأ في كلمة ثانية من 2:255؛ يُقلَّص الخطأ فيبقى «الله لا» قبل المقطع.
    final w = ayah(2, 255).split(' ');
    final r = run('الله لى اله الا هو الحي القيوم');
    expect(r.length, 1);
    expect(r.single.text, '${w.take(7).join(' ')} $ellipsis');
  });
}
