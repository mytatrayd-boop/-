import 'strings.dart';

/// كل أخطاء التطبيق تمر عبر هذا النوع، ورسائله عربية من SPEC §7.
sealed class AppFailure implements Exception {
  const AppFailure(this.message);

  /// الرسالة المعروضة للمستخدم.
  final String message;

  /// هل يُعرض زر "حاول مرة أخرى".
  bool get retryable => false;

  @override
  String toString() => '$runtimeType: $message';
}

class InvalidUrlFailure extends AppFailure {
  const InvalidUrlFailure() : super(AppStrings.failInvalidUrl);
}

class VideoUnavailableFailure extends AppFailure {
  const VideoUnavailableFailure() : super(AppStrings.failVideoUnavailable);
  @override
  bool get retryable => true;
}

class NoCaptionsFailure extends AppFailure {
  const NoCaptionsFailure() : super(AppStrings.failNoCaptions);
}

class NoArabicCaptionsFailure extends AppFailure {
  const NoArabicCaptionsFailure() : super(AppStrings.failNoArabicCaptions);
}

class OfflineFailure extends AppFailure {
  const OfflineFailure() : super(AppStrings.failOffline);
  @override
  bool get retryable => true;
}

class TimeoutFailure extends AppFailure {
  const TimeoutFailure() : super(AppStrings.failTimeout);
  @override
  bool get retryable => true;
}

class LiveStreamFailure extends AppFailure {
  const LiveStreamFailure() : super(AppStrings.failLiveStream);
}

/// تعطل طريقة الجلب (يوتيوب غيّر شيئاً أو ردّ غير متوقع).
class ParserBrokeFailure extends AppFailure {
  const ParserBrokeFailure() : super(AppStrings.failParserBroke);
  @override
  bool get retryable => true;
}

class UnknownFailure extends AppFailure {
  const UnknownFailure() : super(AppStrings.failUnknown);
  @override
  bool get retryable => true;
}
