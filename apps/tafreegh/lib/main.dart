import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'features/downloads/application/download_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  final container = ProviderContainer();
  // تنزيل قُطع بقتل التطبيق: نحذف المدخلات المعلّقة فلا يبقى ملف ناقص.
  unawaited(container.read(mediaStoreWriterProvider).cleanupPending());
  runApp(
    UncontrolledProviderScope(container: container, child: const TafreeghApp()),
  );
}
