import 'package:flutter/services.dart';

import '../../../core/app_failure.dart';

/// نتيجة محاولة فتح ملف في تطبيق خارجي.
enum LaunchResult { ok, noApp, missing }

/// الكتابة والقراءة عبر MediaStore (Music/Tafreegh) على أندرويد 10+
/// بلا صلاحيات تخزين. واجهة ليسهل الاستبدال في الاختبار.
abstract interface class MediaStoreWriter {
  /// المساحة الحرة بالبايت (null إن تعذّر).
  Future<int?> freeBytes();

  /// ينشئ مدخلاً معلّقاً (IS_PENDING=1) غير ظاهر للمشغّلات ويعيد URI.
  Future<String> begin(String displayName, String mime);
  Future<void> write(String uri, List<int> bytes);

  /// IS_PENDING=0؛ يعيد الحجم الفعلي.
  Future<int> finish(String uri);

  /// يحذف المدخل المعلّق/الناقص. لا يرمي.
  Future<void> abort(String uri);

  /// يحذف معلّقات التطبيق المتروكة (قتل التطبيق أثناء التنزيل).
  Future<void> cleanupPending();

  Future<bool> exists(String uri);

  /// false إن رفض النظام الحذف.
  Future<bool> delete(String uri);
  Future<LaunchResult> open(String uri, String mime);
  Future<LaunchResult> share(String uri, String mime);
}

/// التنفيذ الحقيقي عبر قناة منصة (MainActivity.kt). غير مُختبَر على جهاز.
class PlatformMediaStoreWriter implements MediaStoreWriter {
  PlatformMediaStoreWriter([MethodChannel? channel])
    : _c = channel ?? const MethodChannel('com.local.tafreegh/media');
  final MethodChannel _c;

  Future<T> _call<T>(String m, [Map<String, Object?>? args]) async {
    try {
      final r = await _c.invokeMethod<T>(m, args);
      return r as T;
    } on PlatformException catch (e) {
      if (e.code == 'NO_SPACE') throw const StorageFullFailure();
      throw const DownloadFailedFailure();
    } on MissingPluginException {
      throw const DownloadFailedFailure();
    }
  }

  @override
  Future<int?> freeBytes() async {
    try {
      return await _c.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> begin(String displayName, String mime) =>
      _call<String>('begin', {'name': displayName, 'mime': mime});

  @override
  Future<void> write(String uri, List<int> bytes) => _call<void>('write', {
    'uri': uri,
    'bytes': bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
  });

  @override
  Future<int> finish(String uri) => _call<int>('finish', {'uri': uri});

  @override
  Future<void> abort(String uri) async {
    try {
      await _c.invokeMethod<void>('abort', {'uri': uri});
    } catch (_) {}
  }

  @override
  Future<void> cleanupPending() async {
    try {
      await _c.invokeMethod<void>('cleanupPending');
    } catch (_) {}
  }

  @override
  Future<bool> exists(String uri) async {
    try {
      return await _c.invokeMethod<bool>('exists', {'uri': uri}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> delete(String uri) async {
    try {
      return await _c.invokeMethod<bool>('delete', {'uri': uri}) ?? false;
    } catch (_) {
      return false;
    }
  }

  LaunchResult _parse(String? s) => switch (s) {
    'ok' => LaunchResult.ok,
    'noApp' => LaunchResult.noApp,
    _ => LaunchResult.missing,
  };

  @override
  Future<LaunchResult> open(String uri, String mime) async {
    try {
      return _parse(
        await _c.invokeMethod<String>('open', {'uri': uri, 'mime': mime}),
      );
    } catch (_) {
      return LaunchResult.missing;
    }
  }

  @override
  Future<LaunchResult> share(String uri, String mime) async {
    try {
      return _parse(
        await _c.invokeMethod<String>('share', {'uri': uri, 'mime': mime}),
      );
    } catch (_) {
      return LaunchResult.missing;
    }
  }
}
