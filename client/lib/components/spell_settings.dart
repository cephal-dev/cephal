import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/spell/spell_checker.dart';
import 'package:material_ui/material_ui.dart';

/// The spell check settings (FR-3.25): on or off, the languages checked
/// together, and the words of the personal dictionary.
class SpellSettings extends StatefulWidget {
  const SpellSettings({super.key, this.checker, this.showTitle = true});

  /// False inside the settings page, whose section already says it.
  final bool showTitle;

  final SpellChecker? checker;

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const SafeArea(child: SpellSettings()),
  );

  static String languageName(AppLocalizations l10n, String code) =>
      switch (code) {
        'fr' => l10n.spellLanguageFr,
        'en' => l10n.spellLanguageEn,
        'de' => l10n.spellLanguageDe,
        'es' => l10n.spellLanguageEs,
        'it' => l10n.spellLanguageIt,
        _ => code,
      };

  @override
  State<SpellSettings> createState() => _SpellSettingsState();
}

class _SpellSettingsState extends State<SpellSettings> {
  SpellChecker get _checker => widget.checker ?? SpellChecker.instance;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _checker.addListener(_changed);
    _checker.load().then((_) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  void dispose() {
    _checker.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _toggleLanguage(String code, bool on) {
    final current = [..._checker.languages];
    if (on && !current.contains(code)) current.add(code);
    if (!on) current.remove(code);
    _checker.setLanguages(current);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (!_loaded) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final available = _checker.available;
    final personal = _checker.personalWords.toList()..sort();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.showTitle)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l10n.spellCheckTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            SwitchListTile(
              key: const ValueKey('spell-enabled'),
              title: Text(l10n.spellCheckEnable),
              value: _checker.enabled,
              onChanged: (on) => _checker.setEnabled(on),
            ),
            if (available.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  l10n.spellCheckUnavailable,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l10n.spellCheckLanguagesHint,
                style: theme.textTheme.bodySmall,
              ),
            ),
            for (final code in SpellChecker.offeredLanguages)
              CheckboxListTile(
                key: ValueKey('spell-language-$code'),
                dense: true,
                enabled: _checker.enabled,
                title: Text(SpellSettings.languageName(l10n, code)),
                subtitle:
                    available.contains(code)
                        ? null
                        : Text(l10n.spellLanguageMissing),
                value: _checker.languages.contains(code),
                onChanged: (on) => _toggleLanguage(code, on ?? false),
              ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.spellCheckPersonal,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child:
                  personal.isEmpty
                      ? Text(
                        l10n.spellCheckPersonalEmpty,
                        style: theme.textTheme.bodySmall,
                      )
                      : Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final word in personal)
                            InputChip(
                              key: ValueKey('personal-$word'),
                              label: Text(word),
                              onDeleted:
                                  () => _checker.removeFromDictionary(word),
                            ),
                        ],
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
