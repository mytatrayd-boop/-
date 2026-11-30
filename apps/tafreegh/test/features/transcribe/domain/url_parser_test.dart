import 'package:flutter_test/flutter_test.dart';
import 'package:tafreegh/core/app_failure.dart';
import 'package:tafreegh/core/strings.dart';
import 'package:tafreegh/features/transcribe/domain/url_parser.dart';

void main() {
  const id = 'dQw4w9WgXcQ';

  group('روابط صالحة', () {
    final valid = <String>[
      'https://www.youtube.com/watch?v=$id',
      'https://youtube.com/watch?v=$id',
      'http://www.youtube.com/watch?v=$id',
      'www.youtube.com/watch?v=$id',
      'youtube.com/watch?v=$id',
      'https://m.youtube.com/watch?v=$id',
      'https://www.youtube.com/watch?feature=share&v=$id&t=42s&list=PL123',
      'https://youtu.be/$id',
      'https://youtu.be/$id?si=abc123&t=10',
      'youtu.be/$id',
      'https://www.youtube.com/shorts/$id',
      'https://youtube.com/shorts/$id?feature=share',
      'https://m.youtube.com/shorts/$id',
      'https://www.youtube.com/embed/$id',
      'https://www.youtube.com/embed/$id?autoplay=1',
      'https://www.youtube.com/watch?v=$id#t=10',
      '  https://youtu.be/$id  ',
      'HTTPS://WWW.YOUTUBE.COM/watch?v=$id',
    ];
    for (final url in valid) {
      test(url, () => expect(tryParseVideoId(url), id));
    }
    test('معرّف بشرطة وشرطة سفلية', () {
      expect(tryParseVideoId('https://youtu.be/a-b_c1234Zz'), 'a-b_c1234Zz');
    });
  });

  group('روابط غير صالحة', () {
    final invalid = <String>[
      '',
      '   ',
      'مرحبا',
      'https://example.com/watch?v=$id',
      'https://notyoutube.com/watch?v=$id',
      'https://youtube.com.evil.com/watch?v=$id',
      'https://www.youtube.com/',
      'https://www.youtube.com/watch',
      'https://www.youtube.com/watch?v=short',
      'https://www.youtube.com/watch?v=${id}x',
      'https://www.youtube.com/playlist?list=PL123',
      'https://www.youtube.com/@channel',
      'https://youtu.be/',
      'https://youtu.be/bad',
      'ftp://youtu.be/$id',
      'https://www.youtube.com/shorts/',
      'https://www.youtube.com/watch?v=$id https://x.com',
      id,
    ];
    for (final url in invalid) {
      test('"$url"', () => expect(tryParseVideoId(url), isNull));
    }
  });

  test('parseVideoId يرمي InvalidUrlFailure برسالة SPEC §7', () {
    expect(
      () => parseVideoId('https://example.com'),
      throwsA(
        isA<InvalidUrlFailure>().having(
          (e) => e.message,
          'message',
          'الرابط غير صالح، الصق رابط فيديو يوتيوب',
        ),
      ),
    );
    expect(const InvalidUrlFailure().message, AppStrings.failInvalidUrl);
  });

  test('parseVideoId يعيد المعرّف', () {
    expect(parseVideoId('https://youtu.be/$id'), id);
  });
}
