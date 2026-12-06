import 'package:Cephal/components/search_bar.dart';
import 'package:Cephal/components/tag_suggestions.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The home search bar lets the on-screen keyboard go (FR-3.30): a tap
/// outside it, or its Search key on a phone.
void main() {
  late FocusNode focus;
  late List<String> picked;

  Future<void> pump(WidgetTester tester) async {
    focus = FocusNode();
    addTearDown(focus.dispose);
    picked = [];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              TextFieldTapRegion(
                child: CephalSearchBar(
                  query: 'kar',
                  tags: const [],
                  onChanged: (_) {},
                  onSubmitted: () {},
                  onRemoveTag: (_) {},
                  onClear: () {},
                  focusNode: focus,
                ),
              ),
              TextFieldTapRegion(
                child: TagSuggestions(
                  tags: const ['karate'],
                  onSelected: picked.add,
                ),
              ),
              const Expanded(
                child: Center(child: Text('list', key: Key('outside'))),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a tap outside hides the keyboard on ${platform.name}', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      await pump(tester);
      await tester.tap(find.byKey(const Key('outside')));
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('a tap on a suggestion keeps the keyboard', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(tester);
    await tester.tap(find.textContaining('karate'));
    await tester.pump();
    expect(picked, ['karate']);
    expect(focus.hasFocus, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the Search key hides the keyboard on a phone', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.textInputAction, TextInputAction.search);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on a computer Enter keeps the focus', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await pump(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });
}
