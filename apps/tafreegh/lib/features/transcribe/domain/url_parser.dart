import '../../../core/app_failure.dart';

final _idPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
const _hosts = {
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
};
const _pathPrefixes = {'shorts', 'embed', 'live', 'v'};

/// يستخرج معرّف الفيديو (11 حرفاً) من رابط يوتيوب، أو null إن لم يكن صالحاً.
/// دالة نقية: لا شبكة.
String? tryParseVideoId(String input) {
  var text = input.trim();
  if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
  if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text)) {
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String? candidate;
  if (host == 'youtu.be' || host == 'www.youtu.be') {
    if (segments.isNotEmpty) candidate = segments.first;
  } else if (_hosts.contains(host)) {
    if (segments.length == 1 && segments.first == 'watch') {
      candidate = uri.queryParameters['v'];
    } else if (segments.length >= 2 && _pathPrefixes.contains(segments.first)) {
      candidate = segments[1];
    }
  }
  if (candidate == null || !_idPattern.hasMatch(candidate)) return null;
  return candidate;
}

/// مثل [tryParseVideoId] لكنها ترمي [InvalidUrlFailure] برسالة SPEC §7.
String parseVideoId(String input) =>
    tryParseVideoId(input) ?? (throw const InvalidUrlFailure());
