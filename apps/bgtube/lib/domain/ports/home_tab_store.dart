/// وجها الرئيسية (الميزة 11): «مقترحة» و«اشتراكاتي».
enum HomeTab { suggested, subscriptions }

/// تخزين آخر وجه اختاره المستخدم. null = لم يختر بعد (أول تشغيل: «مقترحة»).
abstract interface class HomeTabStore {
  Future<HomeTab?> load();
  Future<void> save(HomeTab tab);
}
