/// النصوص المركزية للتطبيق (عربي فقط حسب قرار المالك).
class AppStrings {
  const AppStrings._();

  static const appName = 'تفريغ';
  static const homePlaceholder = 'الصق رابط يوتيوب';

  // رسائل الفشل (SPEC §7)
  static const failInvalidUrl = 'الرابط غير صالح، الصق رابط فيديو يوتيوب';
  static const failVideoUnavailable = 'تعذّر الوصول إلى هذا الفيديو';
  static const failNoCaptions =
      'هذا الفيديو بلا ترجمات، ولا يمكن تفريغه (التطبيق لا يحوّل الصوت)';
  static const failNoArabicCaptions = 'لا توجد ترجمة عربية لهذا الفيديو';
  static const failOffline = 'لا يوجد اتصال';
  static const failTimeout = 'انتهت مهلة الجلب، حاول مرة أخرى';
  static const failLiveStream = 'البث المباشر غير مدعوم حتى ينتهي';
  static const failParserBroke = 'تعذّر الجلب، قد يكون يوتيوب غيّر الطريقة';
  static const failUnknown = 'حدث خطأ غير متوقع، حاول مرة أخرى';

  // نوع مصدر الترجمة (SPEC §2)
  static const sourceManual = 'ترجمة يدوية';
  static const sourceAuto = 'ترجمة تلقائية (قد تحوي أخطاء)';

  // مصدر نص المصحف (شرط ترخيص Tanzil: ذكر المصدر + رابط tanzil.net)
  static const quranSourceCredit = 'نص القرآن: Tanzil.net';
  static const quranSourceUrl = 'https://tanzil.net';
}
