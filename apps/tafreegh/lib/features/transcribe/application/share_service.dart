import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// واجهة النسخ والمشاركة (قابلة للاستبدال في الاختبار).
abstract interface class ExportService {
  Future<void> copy(String text);
  Future<void> share(String text);
}

class PlatformExportService implements ExportService {
  const PlatformExportService();

  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<void> share(String text) async {
    await SharePlus.instance.share(ShareParams(text: text));
  }
}

final exportServiceProvider = Provider<ExportService>(
  (ref) => const PlatformExportService(),
);
