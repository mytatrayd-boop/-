import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/ports/home_tab_store.dart';

/// ليس سرّاً، فيكفي shared_preferences. قيمة غير معروفة تُعامَل كأن لا اختيار.
class PrefsHomeTabStore implements HomeTabStore {
  PrefsHomeTabStore([SharedPreferencesAsync? prefs]) : _prefs = prefs ?? SharedPreferencesAsync();
  final SharedPreferencesAsync _prefs;

  static const key = 'home_tab';

  @override
  Future<HomeTab?> load() async {
    final v = await _prefs.getString(key);
    for (final t in HomeTab.values) {
      if (t.name == v) return t;
    }
    return null;
  }

  @override
  Future<void> save(HomeTab tab) => _prefs.setString(key, tab.name);
}
