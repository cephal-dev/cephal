import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/home_sidebar.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The home layout in small: the sidebar on wide windows, the bar's icons on
/// narrow ones, as `home.dart` does.
Widget _home(HomeStateManager stateManager, {required void Function() today}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(create: (_) => LocaleProvider()),
      Provider(create: (_) => NavigationService(stateManager)),
    ],
    child: MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          final wide = HomeSidebar.fits(context);
          final page = Scaffold(
            appBar: CephalAppBar(
              stateManager: stateManager,
              onCreateFolder: () {},
              onOpenToday: today,
              showActions: !wide,
            ),
            body: const SizedBox.expand(),
          );
          if (!wide) return page;
          return Row(
            children: [
              HomeSidebar(
                stateManager: stateManager,
                onCreateFolder: () {},
                onOpenToday: today,
              ),
              Expanded(child: page),
            ],
          );
        },
      ),
    ),
  );
}

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: BlockDatabase.schemaVersion,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });
  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  /// A state manager whose first load is done.
  Future<HomeStateManager> manager(WidgetTester tester) async =>
      (await tester.runAsync(() async {
        final m = HomeStateManager();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return m;
      }))!;

  Future<void> size(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a wide window has the sidebar, with names, and no bar icons', (
    tester,
  ) async {
    await size(tester, 1200);
    var today = 0;
    await tester.pumpWidget(_home(await manager(tester), today: () => today++));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-sidebar')), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Trash'), findsOneWidget);
    // One of each action: in the sidebar, not in the bar.
    expect(find.byKey(const ValueKey('open-today')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('open-today')));
    expect(today, 1);

    await tester.tap(find.byKey(const ValueKey('settings-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Français'), findsOneWidget);
  });

  testWidgets('folding keeps the icons, hides the names, and is remembered', (
    tester,
  ) async {
    await size(tester, 1200);
    await tester.pumpWidget(_home(await manager(tester), today: () {}));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('home-sidebar'))).width,
      HomeSidebar.foldedWidth,
    );
    expect(find.text('Tasks'), findsNothing);
    expect(find.byIcon(Icons.checklist), findsOneWidget);
    expect(find.byTooltip('Tasks'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('sidebar_folded'), isTrue);

    // A new home screen starts folded.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_home(await manager(tester), today: () {}));
    await tester.pumpAndSettle();
    expect(find.text('Tasks'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Tasks'), findsOneWidget);
  });

  testWidgets('a narrow window keeps the icons in the bar', (tester) async {
    await size(tester, 600);
    await tester.pumpWidget(_home(await manager(tester), today: () {}));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-sidebar')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('open-today')),
      ),
      findsOneWidget,
    );
  });
}
