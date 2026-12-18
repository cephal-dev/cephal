import 'package:Cephal/components/query_guide_view.dart';
import 'package:Cephal/components/settings_page.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/components/settings_search.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app({ThemeProvider? theme, Locale locale = const Locale('fr')}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => theme ?? ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SettingsPage()),
      ),
    );

Future<void> _size(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SettingsSearch', () {
    test('folds case and accents', () {
      expect(SettingsSearch.fold('Thème Œuvre À'), 'theme oeuvre a');
    });

    test('each word of the query starts a word of the text', () {
      expect(SettingsSearch.matches('verr', 'Verrouillage'), isTrue);
      expect(SettingsSearch.matches('theme', 'Thème'), isTrue);
      expect(
        SettingsSearch.matches('note jour', 'Titre de la note du jour'),
        isTrue,
      );
      expect(SettingsSearch.matches('ouill', 'Verrouillage'), isFalse);
      expect(SettingsSearch.matches('note nuit', 'Note du jour'), isFalse);
      expect(SettingsSearch.matches('  ', 'Thème'), isFalse);
    });
  });

  group('searchSettings', () {
    final fr = lookupAppLocalizations(const Locale('fr'));
    const sections = SettingsSection.values;

    test('finds a setting by its name, named in the interface language', () {
      final hits = searchSettings('verrou', fr, sections: sections);
      expect(
        hits.first,
        const SettingsHit(SettingsSection.security, 'Verrouillage'),
      );
    });

    test('finds it by a word of the other language, or of its section', () {
      expect(
        searchSettings('dark', fr, sections: sections),
        contains(const SettingsHit(SettingsSection.general, 'Thème')),
      );
      final backup = searchSettings('sauvegarde', fr, sections: sections);
      expect(backup.map((h) => h.section).toSet(), {SettingsSection.data});
      expect(backup, hasLength(6));
    });

    test('a setting found by its own name comes before its neighbours', () {
      final hits = searchSettings('calendrier', fr, sections: sections);
      expect(hits.first.name, 'Calendrier');
      expect(hits.map((h) => h.section).toSet(), {SettingsSection.journal});
    });

    test('nothing for words no setting has', () {
      expect(searchSettings('zzzz', fr, sections: sections), isEmpty);
    });

    test('the query guide is found by its terms and what they do', () {
      const dueWords = 'due:today  due:week  due:overdue  due:none';
      for (final query in ['due', 'échéance', 'retard', 'overdue']) {
        final hits = searchSettings(query, fr, sections: sections);
        expect(
          hits.where((h) => h.guide != null).map((h) => h.name),
          contains(dueWords),
          reason: query,
        );
      }
      final board = searchSettings('tableau', fr, sections: sections);
      expect(board.map((h) => h.name), contains('view:board'));
      // The guide's own page is a setting of the help section.
      expect(
        searchSettings('syntaxe', fr, sections: sections).first,
        const SettingsHit(SettingsSection.about, 'Syntaxe des requêtes'),
      );
    });

    test('the search of the notes lists no entry of the guide', () {
      final hits = searchSettings(
        'due',
        fr,
        sections: sections,
        namesOnly: true,
      );
      expect(hits.where((h) => h.guide != null), isEmpty);
    });
  });

  testWidgets('on a phone, a section opens as its own page', (tester) async {
    await _size(tester, 400);
    final theme = ThemeProvider();
    await tester.pumpWidget(_app(theme: theme));
    await tester.pumpAndSettle();

    expect(find.text('Général'), findsOneWidget);
    expect(find.text('Sauvegarde et données'), findsOneWidget);
    // Sync and the global capture need their services, not started here.
    expect(find.byKey(const ValueKey('settings-section-sync')), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-section-capture')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('settings-section-general')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-theme')), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.text('Sombre'));
    await tester.pumpAndSettle();
    expect(theme.themeMode, ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ThemeProvider.prefsKey), 'dark');
  });

  testWidgets('the search lists the settings and opens the one chosen', (
    tester,
  ) async {
    await _size(tester, 400);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'theme',
    );
    await tester.pumpAndSettle();
    expect(find.text('Thème'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('settings-section-journal')),
      findsNothing,
    );

    await tester.tap(find.text('Thème'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-theme')), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'zzzz',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-no-match')), findsOneWidget);
  });

  testWidgets('on a wide window, the section chosen shows beside the list', (
    tester,
  ) async {
    await _size(tester, 1200);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // General first, then the section tapped, with no page pushed.
    expect(find.byKey(const ValueKey('settings-language')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-section-journal')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('calendar-settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-language')), findsNothing);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('About shows the version installed, also found by search', (
    tester,
  ) async {
    // The build's `--build-name` and `--build-number`, else the pubspec's.
    expect(appBuildName, isNotNull);
    final version = installedVersion()!;
    expect(version, startsWith(appBuildName!));
    await _size(tester, 1200);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-section-about')));
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('app-version'));
    expect(tile, findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text(version)),
      findsOneWidget,
    );
    final fr = lookupAppLocalizations(const Locale('fr'));
    expect(
      searchSettings('version', fr).map((h) => h.name),
      contains(fr.settingsVersion),
    );
  });

  testWidgets('the language applies at once', (tester) async {
    await _size(tester, 1200);
    final locales = LocaleProvider();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: locales),
        ],
        child: Builder(
          builder:
              (context) => MaterialApp(
                locale:
                    context.watch<LocaleProvider>().locale ??
                    const Locale('fr'),
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const Scaffold(body: SettingsPage()),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Général'), findsWidgets);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(locales.locale, const Locale('en'));
    expect(find.text('General'), findsWidgets);
  });

  test('the theme chosen is read back at the next launch', () async {
    SharedPreferences.setMockInitialValues({ThemeProvider.prefsKey: 'system'});
    final theme = ThemeProvider();
    await theme.load();
    expect(theme.themeMode, ThemeMode.system);
  });

  group('the list of shortcuts (#212)', () {
    final fr = lookupAppLocalizations(const Locale('fr'));
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('is not offered on a phone', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _size(tester, 400);
      expect(ShortcutsHelp.offered, isFalse);
      expect(
        searchSettings(
          'raccourcis',
          fr,
          sections: SettingsSection.values,
        ).map((h) => h.name),
        isNot(contains(fr.shortcutsMenu)),
      );
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-section-about')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shortcuts-help')), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('is offered on a tablet and on a computer', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await _size(tester, 1200);
      expect(ShortcutsHelp.offered, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await _size(tester, 400);
      expect(ShortcutsHelp.offered, isTrue);
      expect(
        searchSettings(
          'raccourcis',
          fr,
          sections: SettingsSection.values,
        ).map((h) => h.name),
        contains(fr.shortcutsMenu),
      );
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('a term of the guide found by the search opens the guide on it', (
    tester,
  ) async {
    await _size(tester, 400);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('settings-search')),
      'limit',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('limit:20'));
    await tester.pumpAndSettle();

    expect(find.byType(QueryGuidePage), findsOneWidget);
    expect(find.text('Syntaxe des requêtes'), findsOneWidget);
    // The entry is on screen and marked.
    final entry = find.ancestor(
      of: find.text('limit:20'),
      matching: find.byType(Material),
    );
    final material = tester.widget<Material>(entry.first);
    expect(material.color, isNot(Colors.transparent));
    expect(tester.getRect(find.text('limit:20')).bottom, lessThan(900));
  });

  testWidgets('an example of the guide is copied', (tester) async {
    await _size(tester, 400);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const QueryGuidePage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#idea -#archive'));
    await tester.pump();
    expect(copied, '#idea -#archive');
    expect(find.text('Requête copiée'), findsOneWidget);
  });
}
