import 'package:Cephal/spell/spell_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The system's spell checker on macOS (`NSSpellChecker`) and Windows
/// (`ISpellChecker`), through the `cephal/spellcheck` channel of the runner
/// (FR-3.25). See `macos/Runner/SpellCheckChannel.swift` and
/// `windows/runner/spell_check_channel.cpp`.
class ChannelSpellBackend extends SpellBackend {
  ChannelSpellBackend({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('cephal/spellcheck');

  final MethodChannel _channel;

  @override
  Future<Set<String>> languages() async {
    try {
      final list = await _channel.invokeListMethod<String>('languages');
      return {
        for (final tag in list ?? const <String>[])
          tag.split(RegExp('[-_]')).first.toLowerCase(),
      };
    } on MissingPluginException {
      return {};
    } on PlatformException catch (e) {
      debugPrint('Spell check languages failed: $e');
      return {};
    }
  }

  @override
  Future<Set<String>> unknown(String language, List<String> words) async {
    if (words.isEmpty) return {};
    try {
      final list = await _channel.invokeListMethod<String>('unknown', {
        'language': language,
        'words': words,
      });
      return {...?list};
    } on MissingPluginException {
      return {};
    } on PlatformException catch (e) {
      debugPrint('Spell check failed: $e');
      return {};
    }
  }

  @override
  Future<List<String>> suggest(String language, String word) async {
    try {
      final list = await _channel.invokeListMethod<String>('suggest', {
        'language': language,
        'word': word,
      });
      return list ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException catch (e) {
      debugPrint('Spell suggestions failed: $e');
      return const [];
    }
  }
}
