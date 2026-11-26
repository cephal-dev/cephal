import 'dart:io';

import 'package:Cephal/spell/channel_backend.dart';
import 'package:Cephal/spell/hunspell_backend.dart';
import 'package:Cephal/spell/mobile_backend.dart';
import 'package:Cephal/spell/spell_backend.dart';
import 'package:Cephal/spell/spell_words.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Spell checking of the editor (FR-3.25). Every language the user chose is
/// active at once: a word known to any of them is correct, so an English word
/// in a French note is not a mistake. The personal dictionary is kept on the
/// device. Listeners are told when the settings or the dictionary change, so
/// that the open notes are checked again.
class SpellChecker extends ChangeNotifier {
  SpellChecker({SpellBackend? backend})
    : _backend = backend ?? _platformBackend();

  static SpellChecker? _instance;
  static SpellChecker get instance => _instance ??= SpellChecker();

  /// Replaces the checker the app uses; null goes back to the platform's.
  static void useForTesting(SpellChecker? checker) => _instance = checker;

  static const enabledKey = 'spell.enabled';
  static const languagesKey = 'spell.languages';
  static const personalKey = 'spell.personal';
  static const defaultLanguages = ['fr', 'en'];

  /// The languages offered in the settings, when the platform has them.
  static const offeredLanguages = ['fr', 'en', 'de', 'es', 'it'];

  static SpellBackend _platformBackend() {
    if (kIsWeb) return _NoBackend();
    // Widget tests run on the desktop of the developer: they get the checker
    // they ask for, never the system's.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return _NoBackend();
    if (Platform.isLinux) return HunspellBackend();
    if (Platform.isMacOS || Platform.isWindows) return ChannelSpellBackend();
    if (Platform.isAndroid || Platform.isIOS) return MobileSpellBackend();
    return _NoBackend();
  }

  final SpellBackend _backend;

  bool _enabled = true;
  List<String> _languages = defaultLanguages;
  Set<String> _personal = {};
  Set<String> _available = {};
  Future<void>? _loading;

  /// Whether a word is known, by language: true known, false unknown.
  final Map<String, Map<String, bool>> _cache = {};

  bool get enabled => _enabled;
  List<String> get languages => _languages;

  /// The chosen languages this device can check.
  List<String> get activeLanguages => [
    for (final l in _languages)
      if (_available.contains(l)) l,
  ];

  /// The languages this device can check.
  Set<String> get available => _available;
  Set<String> get personalWords => _personal;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(enabledKey) ?? true;
      _languages = prefs.getStringList(languagesKey) ?? defaultLanguages;
      _personal = (prefs.getStringList(personalKey) ?? const []).toSet();
    } catch (e) {
      debugPrint('Spell settings unreadable: $e');
    }
    try {
      _available = await _backend.languages();
    } catch (e) {
      debugPrint('Spell checker unavailable: $e');
      _available = {};
    }
  }

  Future<void> setEnabled(bool on) async {
    await load();
    _enabled = on;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(enabledKey, on);
  }

  Future<void> setLanguages(List<String> languages) async {
    await load();
    _languages = List.unmodifiable(languages);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(languagesKey, _languages);
  }

  /// Adds [word] to the personal dictionary: it is no longer a mistake, in
  /// any language.
  Future<void> addToDictionary(String word) async {
    await load();
    _personal = {..._personal, word};
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(personalKey, _personal.toList()..sort());
  }

  Future<void> removeFromDictionary(String word) async {
    await load();
    _personal = {..._personal}..remove(word);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(personalKey, _personal.toList()..sort());
  }

  bool _inPersonal(String word) =>
      _personal.contains(word) || _personal.contains(word.toLowerCase());

  /// Looks up, in every active language, the strings not asked yet.
  Future<void> _lookUp(Iterable<String> strings) async {
    for (final language in activeLanguages) {
      final cache = _cache.putIfAbsent(language, () => {});
      if (cache.length > 50000) cache.clear();
      final missing =
          {
            for (final s in strings)
              if (!cache.containsKey(s)) s,
          }.toList();
      if (missing.isEmpty) continue;
      final unknown = await _backend.unknown(language, missing);
      for (final s in missing) {
        cache[s] = !unknown.contains(s);
      }
    }
  }

  bool _known(String s) =>
      activeLanguages.any((l) => _cache[l]?[s] ?? false) || _inPersonal(s);

  bool _correct(String word) {
    if (_inPersonal(word)) return true;
    for (final parts in SpellWords.readings(word)) {
      if (parts.isNotEmpty && parts.every(_known)) return true;
    }
    return false;
  }

  /// The misspelled words of [text]; none while checking is off or no
  /// language can be checked here.
  Future<List<SpellWord>> check(String text) async {
    await load();
    if (!_enabled || activeLanguages.isEmpty) return const [];
    final words = SpellWords.of(text);
    if (words.isEmpty) return const [];
    await _lookUp({
      for (final (_, _, w) in words)
        for (final parts in SpellWords.readings(w)) ...parts,
    });
    return [
      for (final w in words)
        if (!_correct(w.$3)) w,
    ];
  }

  /// The language most of [text]'s words belong to, among the active ones.
  String? mainLanguageOf(String text) {
    final active = activeLanguages;
    if (active.isEmpty) return null;
    var best = active.first;
    var bestCount = -1;
    for (final language in active) {
      final cache = _cache[language] ?? const {};
      final count =
          SpellWords.of(text).where((w) => cache[w.$3] ?? false).length;
      if (count > bestCount) {
        best = language;
        bestCount = count;
      }
    }
    return best;
  }

  /// Corrections for [word], from every active language, those of the main
  /// language of [context] (the block) first. At most [limit].
  Future<List<String>> suggestions(
    String word, {
    String context = '',
    int limit = 6,
  }) async {
    await load();
    final active = activeLanguages;
    final main = mainLanguageOf(context);
    final ordered = [
      if (main != null) main,
      for (final l in active)
        if (l != main) l,
    ];
    final result = <String>[];
    for (final language in ordered) {
      for (final s in await _backend.suggest(language, word)) {
        if (s != word && !result.contains(s)) result.add(s);
      }
    }
    return result.take(limit).toList();
  }

  @override
  void dispose() {
    _backend.dispose();
    super.dispose();
  }
}

class _NoBackend extends SpellBackend {
  @override
  Future<Set<String>> languages() async => {};

  @override
  Future<List<String>> suggest(String language, String word) async => const [];

  @override
  Future<Set<String>> unknown(String language, List<String> words) async => {};
}
