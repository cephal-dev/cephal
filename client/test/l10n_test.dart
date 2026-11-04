import 'dart:convert';
import 'dart:io';

import 'package:Cephal/editor/slash_commands.dart';
import 'package:Cephal/l10n/app_localizations_en.dart';
import 'package:Cephal/l10n/app_localizations_fr.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  test('French translates every English message, and only those', () {
    Set<String> keys(Map<String, dynamic> m) =>
        m.keys.where((k) => !k.startsWith('@')).toSet();

    expect(keys(_arb('fr')), keys(_arb('en')));
  });

  test('no French message is left empty', () {
    for (final e in _arb('fr').entries) {
      if (e.key.startsWith('@')) continue;
      expect(e.value, isNotEmpty, reason: e.key);
    }
  });

  test('plurals follow the language', () {
    expect(AppLocalizationsEn().referencedInBlocks(1), 'Referenced in 1 block');
    expect(
      AppLocalizationsEn().referencedInBlocks(3),
      'Referenced in 3 blocks',
    );
    expect(AppLocalizationsFr().referencedInBlocks(1), 'Référencé dans 1 bloc');
    expect(
      AppLocalizationsFr().referencedInBlocks(3),
      'Référencé dans 3 blocs',
    );
  });

  test('the slash menu is found by its French names and English keywords', () {
    final fr = AppLocalizationsFr();
    List<String> found(String q) => [
      for (final c in SlashCommand.filter(q, fr)) c.label(fr),
    ];

    expect(found('cita'), ['Citation']);
    expect(found('quote'), ['Citation']);
    expect(found('titre'), ['Titre 1', 'Titre 2', 'Titre 3']);
  });
}
