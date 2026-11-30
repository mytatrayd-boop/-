/// تنسيق بيانات الملف للعرض بأرقام غربية (DESIGN §4). دوال نقية.
library;

import '../../../core/strings.dart';

String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes >= mb) {
    final v = bytes / mb;
    return '${v.toStringAsFixed(1)} ميغابايت';
  }
  final kb = (bytes / 1024).ceil();
  return '$kb كيلوبايت';
}

/// m:ss أو h:mm:ss. مدة الملف الصوتي فقط (استثناء DESIGN من قاعدة الأوقات).
String formatDuration(int ms) {
  final total = (ms / 1000).round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$ss';
  return '$m:$ss';
}

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String formatTotal(int files, int bytes) =>
    AppStrings.downloadsTotal(files, formatBytes(bytes));
