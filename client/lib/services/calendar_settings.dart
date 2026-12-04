import 'package:Cephal/services/database/block_property_database.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The settings of the calendar (FR-8.7): whether it is shown at all (a user
/// who does not want it turns it off, and its buttons leave the menus), the
/// property that dates a note, and the week view chosen on narrow screens.
/// Kept in `shared_preferences`, on this device only.
class CalendarSettings extends ChangeNotifier {
  CalendarSettings._();

  static final CalendarSettings instance = CalendarSettings._();

  static const _enabledKey = 'calendar_enabled';
  static const _dateKeyKey = 'calendar_date_key';
  static const _weekKey = 'calendar_week_view';

  /// The property that dates a note when none is chosen: `date:2026-12-24`.
  static const defaultDateKey = 'date';

  bool _enabled = true;
  String _dateKey = defaultDateKey;
  bool _weekView = false;

  bool get enabled => _enabled;
  String get dateKey => _dateKey;
  bool get weekView => _weekView;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? true;
      _dateKey = _validKey(prefs.getString(_dateKeyKey)) ?? defaultDateKey;
      _weekView = prefs.getBool(_weekKey) ?? false;
      notifyListeners();
    } catch (e) {
      debugPrint('Reading the calendar settings failed: $e');
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled == _enabled) return;
    _enabled = enabled;
    notifyListeners();
    await _write((p) => p.setBool(_enabledKey, enabled));
  }

  /// [key] trimmed; an empty one, or one the app keeps for itself, brings
  /// back [defaultDateKey]. Returns the key kept.
  Future<String> setDateKey(String key) async {
    final kept = _validKey(key) ?? defaultDateKey;
    if (kept != _dateKey) {
      _dateKey = kept;
      notifyListeners();
      await _write((p) => p.setString(_dateKeyKey, kept));
    }
    return kept;
  }

  Future<void> setWeekView(bool week) async {
    if (week == _weekView) return;
    _weekView = week;
    notifyListeners();
    await _write((p) => p.setBool(_weekKey, week));
  }

  /// Whether [key] can date a note: not empty, no space or colon, and not
  /// one of the app's own properties.
  static bool validKey(String key) => _validKey(key) != null;

  static String? _validKey(String? key) {
    final k = key?.trim() ?? '';
    if (k.isEmpty || k.contains(RegExp(r'[\s:#"()]'))) return null;
    if (BlockPropertyDatabase.internalKeys.contains(k.toLowerCase())) {
      return null;
    }
    return k;
  }

  Future<void> _write(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (e) {
      debugPrint('Saving the calendar settings failed: $e');
    }
  }

  /// Back to the defaults, for tests.
  @visibleForTesting
  void reset() {
    _enabled = true;
    _dateKey = defaultDateKey;
    _weekView = false;
    notifyListeners();
  }
}
