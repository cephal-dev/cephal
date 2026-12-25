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
    'assets/whats_new/1.10.0.en.md': 'Ten',
  });
  const available = ['1.10.0', '1.3.0', '1.2.0'];

  Future<List<String>> due(String version, {bool firstLaunch = false}) async =>
      [
        for (final (v, text) in await WhatsNew.due(
          version: version,
          language: 'fr',
          firstLaunch: firstLaunch,
          available: available,
          bundle: bundle,
        ))
          '$v: $text',
      ];

  Future<String?> seen() async =>
      (await SharedPreferences.getInstance()).getString(WhatsNew.prefsKey);

  test('versions are ordered by their numbers', () {
    final list = ['1.2.0', '1.10.0', '0.9', '1.3.0']
      ..sort((a, b) => WhatsNew.compareVersions(b, a));
    expect(list, ['1.10.0', '1.3.0', '1.2.0', '0.9']);
    expect(WhatsNew.compareVersions('1.2', '1.2.0'), 0);
  });

  test('an update shows the news once', () async {
    SharedPreferences.setMockInitialValues({WhatsNew.prefsKey: '1.1.0'});
    expect(await due('1.2.0'), ['1.2.0: - **Nouvelle** chose']);
    expect(await seen(), '1.2.0');
    expect(await due('1.2.0'), isEmpty);
  });

  test('the versions skipped come too, newest first', () async {
    SharedPreferences.setMockInitialValues({WhatsNew.prefsKey: '1.1.0'});
    expect(await due('1.10.0'), [
      '1.10.0: Ten',
      '1.3.0: Only in English',
      '1.2.0: - **Nouvelle** chose',
    ]);
  });

  test('an update from a version before the news shows its own', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await due('1.3.0'), ['1.3.0: Only in English']);
  });

  test('a first launch remembers the version and shows nothing', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await due('1.2.0', firstLaunch: true), isEmpty);
    expect(await seen(), '1.2.0');
    // The next version's news come at its update.
    expect(await due('1.3.0'), ['1.3.0: Only in English']);
  });

  test('a version with no news shows nothing new', () async {
    SharedPreferences.setMockInitialValues({WhatsNew.prefsKey: '1.10.0'});
    expect(await due('1.10.1'), isEmpty);
    expect(
      await WhatsNew.due(
        version: null,
        language: 'fr',
        firstLaunch: false,
        available: available,
        bundle: bundle,
      ),
      isEmpty,
    );
  });

  test('bold parts between two markers only', () {
    final spans = WhatsNewText.spans('a **b** c ** d');
    expect([for (final s in spans) s.text], ['a ', 'b', ' c ', ' d']);
    expect(spans[1].style?.fontWeight, FontWeight.w600);
    expect(spans[3].style, isNull);
  });

  Widget app(Widget Function(BuildContext) builder) => MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(builder: builder),
  );

  testWidgets('the dialog shows the versions and closes', (tester) async {
    await tester.pumpWidget(
      app(
        (context) => TextButton(
          onPressed:
              () => WhatsNew.show(context, [
                ('1.3.0', 'Intro\n\n- **One** point\n- Two'),
                ('1.2.0', 'Older'),
              ]),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text("What's new in Cephal 1.3.0"), findsOneWidget);
    expect(find.text('Intro'), findsOneWidget);
    expect(find.text('One point', findRichText: true), findsOneWidget);
    expect(find.text('Cephal 1.2.0'), findsOneWidget);
    expect(find.text('Older', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('whats-new-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('whats-new')), findsNothing);
  });

  testWidgets('the history lists every version, the installed one marked', (
    tester,
  ) async {
    final installed = WhatsNew.version;
    WhatsNew.version = () => '1.3.0';
    addTearDown(() => WhatsNew.version = installed);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const WhatsNewHistoryPage(),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final versions =
        [
            for (final f in Directory(WhatsNew.folder).listSync())
              p.basename(f.path).split('.').take(3).join('.'),
          ].toSet().toList()
          ..sort((a, b) => WhatsNew.compareVersions(b, a));
    for (final v in versions) {
      expect(find.text('Cephal $v'), findsOneWidget, reason: v);
    }
    // Newest first.
    final tops = [
      for (final v in versions)
        tester.getTopLeft(find.byKey(ValueKey('whats-new-$v'))).dy,
    ];
    expect(tops, [...tops]..sort());
  });

  test('the app lists the versions of its assets, newest first', () async {
    final versions = await WhatsNew.versions();
    expect(versions, isNotEmpty);
    expect(
      versions,
      [...versions]..sort((a, b) => WhatsNew.compareVersions(b, a)),
    );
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
