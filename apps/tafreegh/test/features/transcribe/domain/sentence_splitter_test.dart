import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/transcribe/domain/sentence_splitter.dart';

CaptionSegment s(String t, int start, [int dur = 2000]) =>
    CaptionSegment(text: t, startMs: start, durationMs: dur);

String w(int n, [String p = 'كلمة']) => List.generate(
  n,
  (i) => '$p${String.fromCharCode(0x0661 + i % 9)}',
).join(' ');

void expectClean(List<String> out) {
  for (final l in out) {
    expect(l.trim(), isNotEmpty);
    expect(l, isNot(contains('\n')));
    expect(RegExp(r'[\d٠-٩]{1,2}:[\d٠-٩]{2}').hasMatch(l), isFalse);
  }
}

void main() {
  group('القاعدة 1: الدمج والتنظيف', () {
    test('قائمة فارغة أو أجزاء فارغة تنتج قائمة فارغة', () {
      expect(splitSentences([]), isEmpty);
      expect(splitSentences([s('', 0), s('   ', 100)]), isEmpty);
    });
    test('حذف [موسيقى] و♪ ولا تبقى أسطر فارغة', () {
      final out = splitSentences([
        s('[موسيقى]', 0),
        s('♪ ♪', 1000),
        s('مرحبا بكم [تصفيق] في القناة.', 2000),
      ]);
      expect(out, ['مرحبا بكم في القناة.']);
    });
    test('الأوقات داخل النص تُحذف', () {
      final out = splitSentences([
        s('وصلنا عند 00:12 إلى النهاية 1:02:33 هنا.', 0),
      ]);
      expect(out.join(' '), isNot(contains(':')));
      expectClean(out);
    });
    test('أجزاء متتالية تُدمج في جملة واحدة', () {
      final out = splitSentences([s('الحمد لله', 0), s('رب العالمين.', 1000)]);
      expect(out, ['الحمد لله رب العالمين.']);
    });
    test('أسطر داخل الجزء الواحد تصبح مسافات', () {
      expect(splitSentences([s('هذا سطر\nوهذا آخر.', 0)]), [
        'هذا سطر وهذا آخر.',
      ]);
    });
    test('تكرار الجزء حرفياً يُحذف', () {
      final out = splitSentences([
        s('اليوم نتكلم عن العلم', 0),
        s('اليوم نتكلم عن العلم', 1000),
        s('والعمل معا.', 2000),
      ]);
      expect(out, ['اليوم نتكلم عن العلم والعمل معا.']);
    });
    test('تداخل الترجمة التلقائية يُزال', () {
      final out = splitSentences([
        s('نحن نتكلم اليوم عن', 0, 3000),
        s('نتكلم اليوم عن موضوع مهم', 1500, 3000),
        s('عن موضوع مهم جدا.', 3000, 3000),
      ]);
      expect(out, ['نحن نتكلم اليوم عن موضوع مهم جدا.']);
    });
    test('المخرج لا يحوي الأوقات أبداً', () {
      final out = splitSentences([
        s('جملة أولى.', 12000),
        s('جملة ثانية.', 65000),
      ]);
      expect(out.join('\n'), isNot(matches(RegExp(r'\d'))));
    });
  });

  group('القاعدة 2: الترقيم', () {
    test('القطع عند كل علامة: . ؟ ! ؛ ? ۔', () {
      for (final m in ['.', '؟', '!', '؛', '?', '۔']) {
        final out = splitSentences([
          s('هذه الجملة الأولى$m هذه الجملة الثانية$m', 0),
        ]);
        expect(out, [
          'هذه الجملة الأولى$m',
          'هذه الجملة الثانية$m',
        ], reason: 'علامة $m');
      }
    });
    test('الفاصلة العادية لا تقطع', () {
      expect(splitSentences([s('أولاً، ثانياً، ثالثاً', 0)]), [
        'أولاً، ثانياً، ثالثاً',
      ]);
    });
    test('الترقيم يعمل عبر حدود الأجزاء', () {
      final out = splitSentences([
        s('انتهى الدرس.', 0),
        s('ثم بدأ درس آخر.', 500),
      ]);
      expect(out, ['انتهى الدرس.', 'ثم بدأ درس آخر.']);
    });
    test('علامة متبوعة بحرف دون مسافة تُقطع', () {
      expect(splitSentences([s('كيف الحال؟بخير والحمد لله', 0)]), [
        'كيف الحال؟',
        'بخير والحمد لله',
      ]);
    });
    test('علامة تليها علامة اقتباس تغلق الجملة', () {
      final out = splitSentences([s('قال «نعم.» ثم ذهب إلى البيت', 0)]);
      expect(out, ['قال «نعم.»', 'ثم ذهب إلى البيت']);
    });
    test('الترقيم يمنع القطع بالفجوات الزمنية', () {
      final out = splitSentences([s('بداية الحديث', 0), s('ونهايته.', 10000)]);
      expect(out, ['بداية الحديث ونهايته.']);
    });
  });

  group('القاعدة 3: التوقفات الطويلة', () {
    test('فجوة أكثر من 1.5 ثانية تقطع حين لا ترقيم', () {
      final out = splitSentences([
        s('هذه جملة بلا ترقيم', 0, 2000),
        s('وهذه جملة ثانية بعد توقف', 4000, 2000),
      ]);
      expect(out, ['هذه جملة بلا ترقيم', 'وهذه جملة ثانية بعد توقف']);
    });
    test('فجوة 1.5 ثانية بالضبط لا تقطع', () {
      final out = splitSentences([
        s('هذه جملة بلا ترقيم', 0, 2000),
        s('تكمل هنا بعد قليل', 3500, 2000),
      ]);
      expect(out.length, 1);
    });
    test('فجوة أقل من 1.5 ثانية لا تقطع', () {
      final out = splitSentences([
        s('هذه جملة بلا ترقيم', 0, 2000),
        s('تكمل هنا بعد قليل', 2500, 2000),
      ]);
      expect(out, ['هذه جملة بلا ترقيم تكمل هنا بعد قليل']);
    });
    test('الأجزاء المتداخلة (فجوة سالبة) لا تقطع', () {
      final out = splitSentences([
        s('نحن اليوم هنا لنتحدث', 0, 4000),
        s('لنتحدث عن أمر مهم', 2000, 4000),
      ]);
      expect(out, ['نحن اليوم هنا لنتحدث عن أمر مهم']);
    });
    test('عدة فجوات تنتج عدة أسطر', () {
      final out = splitSentences([
        s('الجملة الأولى هنا', 0, 1000),
        s('الجملة الثانية هنا', 5000, 1000),
        s('الجملة الثالثة هنا', 10000, 1000),
      ]);
      expect(out.length, 3);
      expectClean(out);
    });
  });

  group('القاعدة 4: الجمل الطويلة (> 25 كلمة)', () {
    test('25 كلمة بالضبط لا تُقطع', () {
      expect(splitSentences([s(w(25), 0)]).length, 1);
    });
    test('25 كلمة ثم كلمة واحدة: لا يبقى سطر من كلمة واحدة', () {
      final out = splitSentences([s('${w(25)} فهم', 0)]);
      expect(out.length, 1);
      expect(out.first.split(' ').length, 26);
    });
    test('24 كلمة ثم كلمتان: لا يبقى سطر من كلمة واحدة', () {
      final out = splitSentences([s('${w(24)} فهم ز1', 0)]);
      expect(out.every((l) => l.split(' ').length >= 2), isTrue);
      expect(out.join(' ').split(' ').length, 26);
    });
    test('27 كلمة دون عطف: لا سطر من كلمة واحدة', () {
      final out = splitSentences([s('${w(25)} فهم ز1', 0)]);
      expect(out.every((l) => l.split(' ').length >= 2), isTrue);
    });
    test('تُقطع عند حرف عطف قرب المنتصف ويبدأ به السطر الجديد', () {
      final text = '${w(14, 'أ')} ثم ${w(15, 'ب')}';
      final out = splitSentences([s(text, 0)]);
      expect(out.length, 2);
      expect(out[1].startsWith('ثم '), isTrue);
      expect(out[0].split(' ').length, 14);
    });
    test('الواو المستقلة حرف عطف', () {
      final out = splitSentences([s('${w(13, 'أ')} و ${w(14, 'ب')}', 0)]);
      expect(out.length, 2);
      expect(out[1].startsWith('و '), isTrue);
    });
    test('الواو الملتصقة بكلمة تُقبل عند غياب المستقل', () {
      final out = splitSentences([s('${w(13, 'أ')} وقال ${w(14, 'ب')}', 0)]);
      expect(out.length, 2);
      expect(out[1].startsWith('وقال '), isTrue);
    });
    test('حرف عطف بعيد عن المنتصف (أكثر من 5 كلمات) يُتجاهل ويُقطع عند 25', () {
      final text = '${w(3, 'أ')} ثم ${w(40, 'ب')}';
      final out = splitSentences([s(text, 0)]);
      expect(out.first.split(' ').length, 25);
    });
    test('الأقرب للمنتصف يُفضَّل', () {
      final text = '${w(10, 'أ')} لكن ${w(2, 'ب')} ثم ${w(14, 'ج')}';
      // 28 كلمة، المنتصف 14: "ثم" عند 13 أقرب من "لكن" عند 10.
      final out = splitSentences([s(text, 0)]);
      expect(out.any((l) => l.startsWith('ثم ')), isTrue);
    });
    test('نص طويل جداً لا تتجاوز أسطره 25 كلمة', () {
      final out = splitSentences([s(w(200), 0)]);
      for (final l in out) {
        expect(l.split(' ').length, lessThanOrEqualTo(25));
      }
      expect(out.join(' ').split(' ').length, 200);
    });
  });

  group('القاعدة 5: لا أسطر فارغة ولا أسطر كلمة واحدة', () {
    test('كلمة منفردة بلا ترقيم تُدمج بالسابق', () {
      final out = splitSentences([
        s('هذه جملة كاملة', 0, 1000),
        s('نعم', 4000, 500),
      ]);
      expect(out, ['هذه جملة كاملة نعم']);
    });
    test('كلمة منفردة أولاً تُدمج باللاحق', () {
      final out = splitSentences([
        s('نعم', 0, 500),
        s('هذه جملة كاملة', 4000, 1000),
      ]);
      expect(out, ['نعم هذه جملة كاملة']);
    });
    test('كلمة واحدة تنتهي بعلامة تبقى جملة كاملة', () {
      final out = splitSentences([s('نعم. هذا هو الجواب الصحيح.', 0)]);
      expect(out, ['نعم.', 'هذا هو الجواب الصحيح.']);
    });
    test('نص كله كلمة واحدة يبقى كما هو', () {
      expect(splitSentences([s('آمين', 0)]), ['آمين']);
    });
    test('لا أسطر فارغة مهما كانت المدخلات', () {
      final out = splitSentences([
        s('...', 0),
        s('؟ ! .', 100),
        s('[موسيقى] ♪', 200),
        s('جملة عادية.', 9000),
      ]);
      expectClean(out);
    });
  });

  test('ترجمة تلقائية واقعية: تداخل + فجوات بلا ترقيم', () {
    final out = splitSentences([
      s('بسم الله الرحمن الرحيم', 0, 3000),
      s('الرحمن الرحيم الحمد لله', 2000, 3000),
      s('الحمد لله رب العالمين', 4000, 3000),
      s('[موسيقى]', 8000, 2000),
      s('اليوم سنتحدث عن الصبر', 12000, 3000),
    ]);
    expect(out, [
      'بسم الله الرحمن الرحيم الحمد لله رب العالمين',
      'اليوم سنتحدث عن الصبر',
    ]);
    expectClean(out);
  });
}
