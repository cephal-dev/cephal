import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/services.dart'
    show AssetBundle, appBuildName, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// What changed in the version installed (FR-14.8): a short text per version
/// and language, `assets/whats_new/<version>.<language>.md`, shown once after
/// an update and kept in the settings' "Help and about".
///
/// The text is a small Markdown: `- ` starts a point, `**bold**` is bold,
/// other lines are paragraphs.
class WhatsNew {
  WhatsNew._();

  /// The last version whose news were offered.
  static const prefsKey = 'whats_new.seen';

  static const folder = 'assets/whats_new';

  /// The version installed (`--build-name`); tests replace it.
  static String? Function() version = () => appBuildName;

  /// The news of [version] in [language], English when that language has
  /// none; null when the version has none.
  static Future<String?> textOf(
    String version,
    String language, {
    AssetBundle? bundle,
  }) async {
    final assets = bundle ?? rootBundle;
    for (final lang in {language, 'en'}) {
      try {
        final text = await assets.loadString('$folder/$version.$lang.md');
        if (text.trim().isNotEmpty) return text.trim();
      } catch (_) {
        // No news in that language.
      }
    }
    return null;
  }

  /// The news to show now, or null: a version with news, not offered yet,
  /// installed over an older one. A first launch only remembers the
  /// version: what is new to someone who just installed the app is all of it.
  static Future<String?> due({
    required String? version,
    required String language,
    required bool firstLaunch,
    AssetBundle? bundle,
  }) async {
    if (version == null || version.isEmpty) return null;
    final text = await textOf(version, language, bundle: bundle);
    if (text == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString(prefsKey);
    if (seen == version) return null;
    await prefs.setString(prefsKey, version);
    if (seen == null && firstLaunch) return null;
    return text;
  }

  /// Shows the news of the version installed if they are due; called by the
  /// home page once it is drawn.
  static Future<void> showIfDue(BuildContext context) async {
    try {
      final language = Localizations.localeOf(context).languageCode;
      final installed = version();
      await BlockDatabase.instance.database;
      final text = await due(
        version: installed,
        language: language,
        firstLaunch: BlockDatabase.instance.createdNow,
      );
      if (text != null && context.mounted) {
        await show(context, installed!, text);
      }
    } catch (e) {
      debugPrint('What is new not shown: $e');
    }
  }

  /// The news of [version] in a dialog.
  static Future<void> show(BuildContext context, String version, String text) {
    final l10n = AppLocalizations.of(context);
    final notes = Uri.parse(
      'https://github.com/cephal-dev/cephal/releases/tag/v$version',
    );
    return showDialog<void>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            key: const ValueKey('whats-new'),
            icon: const Icon(Icons.auto_awesome_outlined),
            title: Text(l10n.whatsNewTitle(version)),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(child: WhatsNewText(text)),
            ),
            actions: [
              TextButton(
                onPressed:
                    () =>
                        launchUrl(notes, mode: LaunchMode.externalApplication),
                child: Text(l10n.whatsNewAllNotes),
              ),
              FilledButton(
                key: const ValueKey('whats-new-close'),
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.whatsNewClose),
              ),
            ],
          ),
    );
  }
}

/// The small Markdown of [WhatsNew]: points, paragraphs and bold.
class WhatsNewText extends StatelessWidget {
  const WhatsNewText(this.text, {super.key});

  final String text;

  /// [line] with its `**bold**` parts in bold.
  static List<TextSpan> spans(String line) {
    final parts = line.split('**');
    return [
      for (var i = 0; i < parts.length; i++)
        if (parts[i].isNotEmpty)
          TextSpan(
            text: parts[i],
            // An odd part sits between two markers; a lone marker is text.
            style:
                i.isOdd && i < parts.length - 1
                    ? const TextStyle(fontWeight: FontWeight.w600)
                    : null,
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final lines = text.split('\n').map((l) => l.trimRight());
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          if (line.isEmpty)
            const SizedBox(height: 8)
          else if (line.startsWith('- '))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: style),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: spans(line.substring(2)),
                        style: style,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(TextSpan(children: spans(line), style: style)),
            ),
      ],
    );
  }
}
