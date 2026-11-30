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

  // التنزيلات (SPEC §9، DESIGN §4). الصيغة m4a الحقيقية بلا تحويل (DECISIONS).
  static const historyTabDownloads = 'التنزيلات';
  static const downloadAudio = 'تنزيل الصوت (M4A)';
  static const downloadLegalNote = 'للمحتوى الذي تملكه أو المسموح تنزيله';
  static const downloadPreparing = 'جارٍ التحضير…';
  static const downloadingLabel = 'جارٍ التنزيل';
  static const cancelDownload = 'إلغاء التنزيل';
  static const downloadCancelled = 'أُلغي التنزيل';
  static const downloadDone = 'تم التنزيل ✓';
  static const downloadSaved = 'تم حفظ الملف في الهاتف';
  static const view = 'عرض';
  static const downloadBusy = 'يوجد تنزيل جارٍ، انتظر أو ألغِه';
  static const failAudioUnavailable = 'لا يمكن تنزيل صوت هذا الفيديو';
  static const failDownloadInterrupted = 'انقطع الاتصال أثناء التنزيل';
  static const failStorageFull =
      'لا توجد مساحة كافية في الهاتف، فرّغ مساحة وأعد المحاولة';
  static const failDownloadTimeout = 'انتهت مهلة التنزيل، حاول مرة أخرى';
  static const failDownload = 'تعذّر التنزيل، حاول مرة أخرى';
  static const retryDownload = 'إعادة المحاولة';
  static const remove = 'إزالة';
  static const removeFromList = 'إزالة من القائمة';
  static const downloadsEmptyTitle = 'لا توجد تنزيلات بعد';
  static const downloadsEmptyHint = 'اضغط «تنزيل الصوت» في شاشة النتيجة';
  static const downloadsLoadFailed = 'تعذّرت قراءة التنزيلات';
  static const downloadsSkipped = 'تعذّر فتح بعض الملفات';
  static const fileMissing = 'الملف غير موجود';
  static const play = 'تشغيل';
  static const more = 'المزيد';
  static const noPlayerApp = 'لا يوجد تطبيق لتشغيل الملف';
  static const playFailed = 'تعذّر تشغيل الملف';
  static const deleteFileTitle = 'حذف هذا الملف من الهاتف؟';
  static const deleteFileNote = 'الحذف نهائي ولا يمكن التراجع عنه';
  static const notificationChannelName = 'تنزيل الصوت';
  static const notificationTitle = 'تفريغ: تنزيل الصوت';

  static String downloadsTotal(int files, String size) =>
      'المجموع: $files ${files == 1 ? 'ملف' : 'ملفات'}، $size';
  static String downloadProgress(int percent) => '$percent%';
}
