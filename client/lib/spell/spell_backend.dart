/// One spell checker of a platform (FR-3.25): it knows some languages and
/// answers for one of them at a time. [SpellChecker] asks every language the
/// user chose and keeps a word that any of them knows.
abstract class SpellBackend {
  /// The languages (`fr`, `en`, …) this checker can check here.
  Future<Set<String>> languages();

  /// The words of [words] that [language] does not know. Called with a batch
  /// of distinct words, never from the UI thread's hot path.
  Future<Set<String>> unknown(String language, List<String> words);

  /// Corrections for [word] in [language], best first.
  Future<List<String>> suggest(String language, String word);

  Future<void> dispose() async {}
}
