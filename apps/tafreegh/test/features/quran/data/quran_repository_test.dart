import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/features/quran/data/quran_repository.dart';
import 'package:tafreegh/features/transcribe/domain/transcript_line.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('يحمّل الأصل المعلن في pubspec ويفهرسه في Isolate ويطابق', () async {
    final repo = QuranRepository();
    final idx = await repo.index();
    expect(idx.ayahCount, 6236);
    expect(identical(await repo.index(), idx), isTrue); // مرة واحدة
    final r = await repo.annotate(['قال تعالى بسم الله الرحمن الرحيم']);
    expect(r.length, 2);
    expect(r[0], const TranscriptLine.normal('قال تعالى'));
    expect(r[1].kind, LineKind.ayah);
  });
}
