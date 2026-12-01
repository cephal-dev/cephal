import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget breadcrumb, {double width = 800}) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: breadcrumb),
    ),
  ),
);

void main() {
  const path = ['Notes', 'Work', 'Clients', 'Acme', 'Specs'];

  testWidgets('a short path shows every folder, the root with a home icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(Breadcrumb(items: const ['Notes', 'Work', 'Acme'], onTap: (_) {})),
    );
    for (final name in ['Notes', 'Work', 'Acme']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('breadcrumb-more')), findsNothing);
  });

  testWidgets('a long path folds its middle into a menu that opens them', (
    tester,
  ) async {
    int? tapped;
    await tester.pumpWidget(
      _app(Breadcrumb(items: path, onTap: (i) => tapped = i)),
    );
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Work'), findsNothing);
    expect(find.text('Clients'), findsNothing);
    expect(find.text('Acme'), findsOneWidget);
    expect(find.text('Specs'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('breadcrumb-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    expect(tapped, 2);
  });

  testWidgets('a narrow bar shows only the folder being shown', (tester) async {
    int? tapped;
    await tester.pumpWidget(
      _app(Breadcrumb(items: path, onTap: (i) => tapped = i), width: 240),
    );
    expect(find.text('Specs'), findsOneWidget);
    expect(find.text('Notes'), findsNothing);
    expect(find.text('Acme'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('breadcrumb-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(tapped, 0);
  });
}
