import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The language chosen by the user, or null to follow the system (FR-14.1).
class LocaleProvider with ChangeNotifier {
  static const _key = 'locale';

  Locale? _locale;

  Locale? get locale => _locale;

  /// Reads the saved choice; call once before the app starts.
  Future<void> load() async {
    try {
      final code = (await SharedPreferences.getInstance()).getString(_key);
      _locale = code == null ? null : Locale(code);
    } catch (e) {
      debugPrint('Could not read the saved language: $e');
    }
  }

  Future<void> setLocale(Locale? locale) async {
    _locale = locale;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (locale == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, locale.languageCode);
      }
    } catch (e) {
      debugPrint('Could not save the language: $e');
    }
  }
}
