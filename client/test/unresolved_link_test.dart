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
}
