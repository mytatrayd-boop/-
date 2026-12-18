import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/ports/home_tab_store.dart';

/// الوجه المعروض في الرئيسية. القيمة الأولية من التخزين عند الإقلاع (main) فلا
/// وميض وجه خاطئ؛ أول تشغيل «مقترحة» (الميزة 11).
final homeTabProvider = NotifierProvider<HomeTabController, HomeTab>(HomeTabController.new);

class HomeTabController extends Notifier<HomeTab> {
  @override
  HomeTab build() => ref.read(initialHomeTabProvider) ?? HomeTab.suggested;

  /// يبدّل فوراً ثم يحفظ. فشل الحفظ لا يمنع التبديل.
  Future<void> select(HomeTab tab) async {
    if (tab == state) return;
    state = tab;
    try {
      await ref.read(homeTabStoreProvider).save(tab);
    } catch (e) {
      debugPrint('home tab save failed: ${e.runtimeType}');
    }
  }
}
