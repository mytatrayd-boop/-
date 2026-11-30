import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/core/arabic_normalizer.dart';

void main() {
  test('حذف التشكيل والتطويل', () {
    expect(normalizeArabicWord('بِسْمِ'), 'بسم');
    expect(normalizeArabicWord('الـــله'), normalizeArabicWord('الله'));
  });

  test('توحيد الألف والياء والتاء المربوطة والهمزات', () {
    expect(normalizeArabicWord('إِلَٰهَ'), normalizeArabicWord('اله'));
    expect(normalizeArabicWord('ٱلْحَىُّ'), normalizeArabicWord('الحي'));
    expect(normalizeArabicWord('سِنَةٌ'), normalizeArabicWord('سنه'));
    expect(normalizeArabicWord('مؤمن'), normalizeArabicWord('مومن'));
    expect(normalizeArabicWord('شئ'), normalizeArabicWord('شي'));
  });

  test('الرحمن والرحمان والصراط والصرط تتطابق', () {
    expect(normalizeArabicWord('ٱلرَّحْمَٰنِ'), normalizeArabicWord('الرحمان'));
    expect(normalizeArabicWord('ٱلصِّرَٰطَ'), normalizeArabicWord('الصراط'));
  });

  test('الترقيم وعلامات المصحف تُحذف، والكلمة بلا حروف تعطي فارغاً', () {
    expect(normalizeArabicWord('الله،'), normalizeArabicWord('الله'));
    expect(normalizeArabicWord('ۖ'), '');
    expect(normalizeArabicWord('-'), '');
  });
}
