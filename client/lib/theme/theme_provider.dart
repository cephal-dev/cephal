import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The theme: the system's, or always light or dark (FR-14.6), kept across
/// launches.
class ThemeProvider with ChangeNotifier {
  static const prefsKey = 'theme_mode';

  ThemeMode _themeMode = ThemeMode.light;

  ThemeMode get themeMode => _themeMode;

  bool get isDarkMode => _themeMode == ThemeMode.dark;

  /// Reads the saved choice; light until one is made, as before it was
  /// saved.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = ThemeMode.values
        .where((m) => m.name == prefs.getString(prefsKey))
        .firstOrNull;
    if (saved != null && saved != _themeMode) {
      _themeMode = saved;
      notifyListeners();
    }
  }

  void toggleTheme() => setTheme(isDarkMode ? ThemeMode.light : ThemeMode.dark);

  void setTheme(ThemeMode themeMode) {
    _themeMode = themeMode;
    notifyListeners();
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setString(prefsKey, themeMode.name),
    );
  }
}
