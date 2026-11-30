/// النصوص المركزية للتطبيق (عربي فقط حسب قرار المالك).
class AppStrings {
  const AppStrings._();

  static const appName = 'تفريغ';

  // الشاشة الرئيسية (DESIGN §1)
  static const urlHint = 'الصق رابط يوتيوب هنا';
  static const paste = 'لصق';
  static const clear = 'مسح';
  static const start = 'تفريغ';
  static const loading = 'جارٍ التفريغ…';
  static const cancel = 'إلغاء';
  static const retry = 'حاول مرة أخرى';

  // شاشة النتيجة (DESIGN §2)
  static const autoWarning =
      'ترجمة تلقائية، قد تحوي أخطاء وقد لا تُعرف بعض الآيات';
  static const badgeManual = 'ترجمة يدوية';
  static const badgeAuto = 'ترجمة تلقائية';
  static const copy = 'نسخ';
  static const share = 'مشاركة';
  static const copied = 'تم النسخ';
  static const actionFailed = 'تعذّر ذلك، حاول مرة أخرى';
  static const back = 'رجوع';
  static const emptyTranscript = 'لم يخرج أي نص من هذا الفيديو';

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

  // السجل (DESIGN §3)
  static const history = 'السجل';
  static const historyTabTranscripts = 'التفريغات';
  static const delete = 'حذف';
  static const deleteConfirmTitle = 'حذف هذا التفريغ؟';
  static const historyEmptyTitle = 'لا توجد تفريغات بعد';
  static const historyEmptyHint = 'الصق رابطاً من الشاشة الرئيسية';
  static const backToHome = 'العودة';
  static const historySkipped = 'تعذّر فتح بعض التفريغات';
  static const historyLoadFailed = 'تعذّرت قراءة السجل';
}
