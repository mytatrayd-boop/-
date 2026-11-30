import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/quran/domain/quran_index.dart';

void main() {
  late String text;
  late QuranIndex x;

  setUpAll(() {
    text = File('assets/quran/quran-uthmani.txt').readAsStringSync();
    x = buildQuranIndex(text);
  });

  test('6236 آية و114 سورة من الأصل', () {
    expect(x.ayahCount, 6236);
    expect(x.ayahSurah.toSet().length, 114);
  });

  test('الأصل سليم: 6236 سطر آية ومرجع الترخيص موجود', () {
    final lines = text
        .split('\n')
        .where((l) => RegExp(r'^\d+\|\d+\|').hasMatch(l));
    expect(lines.length, 6236);
    expect(text, contains('License: Creative Commons Attribution 3.0'));
    expect(text, contains('CHANGING IT IS NOT ALLOWED'));
  });

  test('عرض الآية هو كلمات الملف الأصلية دون تعديل', () {
    final line = text.split('\n').firstWhere((l) => l.startsWith('2|2|'));
    final orig = line.split('|').last;
    final a = List.generate(
      x.ayahCount,
      (i) => i,
    ).firstWhere((i) => x.ayahSurah[i] == 2 && x.ayahNumber[i] == 2);
    expect(
      x.display.sublist(x.ayahFirst[a], x.ayahLast[a] + 1).join(' '),
      orig,
    );
  });

  test('البسملة الملصقة بأول آية تُستبعد، وتبقى في الفاتحة', () {
    String ayah(int s, int n) {
      final a = List.generate(
        x.ayahCount,
        (i) => i,
      ).firstWhere((i) => x.ayahSurah[i] == s && x.ayahNumber[i] == n);
      return x.display.sublist(x.ayahFirst[a], x.ayahLast[a] + 1).join(' ');
    }

    expect(ayah(1, 1).split(' ').length, 4);
    expect(ayah(112, 1), isNot(contains('بِسْمِ')));
    expect(ayah(112, 1).split(' ').length, 4);
    expect(ayah(2, 1).split(' ').length, 1);
  });
}
