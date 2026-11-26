import 'dart:ui';

import 'package:Cephal/spell/spell_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The system's spell checker on Android and iOS (FR-3.25), reached through
/// Flutter's own spell check channel, one language at a time. The words are
/// sent as one line and the misspelled ranges mapped back to them.
class MobileSpellBackend extends SpellBackend {
  MobileSpellBackend({SpellCheckService? service})
    : _service = service ?? DefaultSpellCheckService();

  final SpellCheckService _service;

  /// Suggestions received with the last checks, by language and word.
  final Map<String, Map<String, List<String>>> _suggestions = {};

  static const _locales = {
    'fr': Locale('fr', 'FR'),
    'en': Locale('en', 'US'),
    'de': Locale('de', 'DE'),
    'es': Locale('es', 'ES'),
    'it': Locale('it', 'IT'),
  };

  @override
  Future<Set<String>> languages() async =>
      PlatformDispatcher.instance.nativeSpellCheckServiceDefined
          ? _locales.keys.toSet()
          : {};

  @override
  Future<Set<String>> unknown(String language, List<String> words) async {
    final locale = _locales[language];
    if (locale == null || words.isEmpty) return {};
    final line = words.join(' ');
    final starts = <int>[];
    var at = 0;
    for (final w in words) {
      starts.add(at);
      at += w.length + 1;
    }
    try {
      final spans = await _service.fetchSpellCheckSuggestions(locale, line);
      final unknown = <String>{};
      final known = _suggestions.putIfAbsent(language, () => {});
      for (final span in spans ?? const <SuggestionSpan>[]) {
        final i = starts.indexOf(span.range.start);
        if (i == -1) continue;
        unknown.add(words[i]);
        known[words[i]] = span.suggestions;
      }
      return unknown;
    } catch (e) {
      debugPrint('Spell check failed: $e');
      return {};
    }
  }

  @override
  Future<List<String>> suggest(String language, String word) async {
    final cached = _suggestions[language]?[word];
    if (cached != null) return cached;
    await unknown(language, [word]);
    return _suggestions[language]?[word] ?? const [];
  }
}
