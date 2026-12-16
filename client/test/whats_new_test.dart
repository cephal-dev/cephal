import 'dart:convert';
import 'dart:io';

import 'package:Cephal/components/whats_new.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Assets read from a map.
class _Bundle extends AssetBundle {
  _Bundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw FlutterError('No asset $key');
    return ByteData.sublistView(utf8.encode(text));
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) async => parser(await loadString(key));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final bundle = _Bundle({
    'assets/whats_new/1.2.0.en.md': '- **New** thing',
    'assets/whats_new/1.2.0.fr.md': '- **Nouvelle** chose',
    'assets/whats_new/1.3.0.en.md': 'Only in English',
  });

  Future<String?> due(String version, {bool firstLaunch = false}) =>
      WhatsNew.due(
        version: version,
        language: 'fr',
        firstLaunch: firstLaunch,
        bundle: bundle,
      );

  Future<String?> seen() async =>
      (await SharedPreferences.getInstance()).getString(WhatsNew.prefsKey);

  test('an update shows the news once', () async {
    SharedPreferences.setMockInitialValues({WhatsNew.prefsKey: '1.1.0'});
    expect(await due('1.2.0'), '- **Nouvelle** chose');
    expect(await seen(), '1.2.0');
    expect(await due('1.2.0'), isNull);
  });

  test('an update from a version before the news shows them', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await due('1.2.0'), isNotNull);
  });

  test('a first launch remembers the version and shows nothing', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await due('1.2.0', firstLaunch: true), isNull);
    expect(await seen(), '1.2.0');
    // The next version's news come at its update.
    expect(await due('1.3.0'), 'Only in English');
  });

  test('a version with no news shows nothing and changes nothing', () async {
    SharedPreferences.setMockInitialValues({WhatsNew.prefsKey: '1.1.0'});
    expect(await due('1.2.1'), isNull);
    expect(await seen(), '1.1.0');
    expect(
      await WhatsNew.due(
        version: null,
        language: 'fr',
        firstLaunch: false,
        bundle: bundle,
      ),
      isNull,
    );
  });

  test('bold parts between two markers only', () {
    final spans = WhatsNewText.spans('a **b** c ** d');
    expect([for (final s in spans) s.text], ['a ', 'b', ' c ', ' d']);
    expect(spans[1].style?.fontWeight, FontWeight.w600);
    expect(spans[3].style, isNull);
  });

  testWidgets('the dialog shows the points and closes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => WhatsNew.show(
                      context,
                      '1.2.0',
                      'Intro\n\n- **One** point\n- Two',
                    ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text("What's new in Cephal 1.2.0"), findsOneWidget);
    expect(find.text('Intro'), findsOneWidget);
    expect(find.text('One point', findRichText: true), findsOneWidget);
    expect(find.text('Two', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('whats-new-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whats-new')), findsNothing);
  });

  test('the news are in the app\'s assets', () async {
    final versions = {
      for (final f in Directory(WhatsNew.folder).listSync())
        p.basename(f.path).split('.').take(3).join('.'),
    };
    for (final v in versions) {
      expect(await WhatsNew.textOf(v, 'fr'), isNotEmpty, reason: v);
    }
  });

  test('every version has its news in English and French', () {
    final files =
        Directory(
          WhatsNew.folder,
        ).listSync().map((f) => p.basename(f.path)).toSet();
    expect(files, isNotEmpty);
    final versions = {for (final f in files) f.split('.').take(3).join('.')};
    for (final v in versions) {
      expect(files, containsAll(['$v.en.md', '$v.fr.md']), reason: v);
    }
  });
}
