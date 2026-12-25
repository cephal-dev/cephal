import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/controllers/custom_text_controller.dart';
import 'package:Cephal/editor/formatters/header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a link to no note is drawn dashed, in the error colour', (
    tester,
  ) async {
    final controller = CustomTextController(HeaderState());
    controller.text = 'see [[Known]] and [[Ghost]]';
    controller.unresolvedLinks = {'ghost'};

    late TextSpan span;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,

        home: Builder(
          builder: (context) {
            span = controller.buildTextSpan(
              context: context,
              withComposing: false,
            );
            return const SizedBox();
          },
        ),
      ),
    );

    final links = {
      for (final child in span.children!.cast<TextSpan>())
        if (child.text!.startsWith('[[')) child.text!: child.style!,
    };
    expect(
      links['[[Known]]']!.decorationStyle,
      isNot(TextDecorationStyle.dashed),
    );
    expect(links['[[Ghost]]']!.decorationStyle, TextDecorationStyle.dashed);
    expect(links['[[Ghost]]']!.color, isNot(links['[[Known]]']!.color));
  });

  testWidgets('a block that is only a link or a tag is drawn as one (#225)', (
    tester,
  ) async {
    for (final text in ['[[Known]]', '#tag']) {
      final controller = CustomTextController(HeaderState());
      controller.text = text;
      late TextSpan span;
      late Color primary;
      late Color tertiary;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              final scheme = Theme.of(context).colorScheme;
              primary = scheme.primary;
              tertiary = scheme.tertiary;
              span = controller.buildTextSpan(
                context: context,
                withComposing: false,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      expect(span.text, text);
      expect(span.style?.color, text.startsWith('#') ? tertiary : primary);
    }
  });
}
