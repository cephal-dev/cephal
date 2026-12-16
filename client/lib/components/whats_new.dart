import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:flutter/services.dart'
    show AssetBundle, AssetManifest, appBuildName, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What changed in each version (FR-14.8): a short text per version and
/// language, `assets/whats_new/<version>.<language>.md`. The news of the
/// versions not seen yet are shown once after an update; every version's
/// stay in the settings' "Help and about", newest first.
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

  /// Orders `1.2.10` after `1.2.9`; a part that is not a number counts as 0.
  static int compareVersions(String a, String b) {
    List<int> parts(String v) => [
      for (final p in v.split('.')) int.tryParse(p) ?? 0,
    ];
    final x = parts(a);
    final y = parts(b);
    for (var i = 0; i < x.length || i < y.length; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d;
    }
    return 0;
  }

  /// The versions with news in the app, newest first.
  static Future<List<String>> versions({AssetBundle? bundle}) async {
    final manifest = await AssetManifest.loadFromAssetBundle(
      bundle ?? rootBundle,
    );
    final found = <String>{
      for (final asset in manifest.listAssets())
        if (asset.startsWith('$folder/') && asset.endsWith('.md'))
          _versionOf(asset.substring(folder.length + 1)),
    };
    return found.toList()..sort((a, b) => compareVersions(b, a));
  }

  /// `0.6.2` of `0.6.2.fr.md`.
  static String _versionOf(String file) {
    final parts = file.split('.');
    return parts.sublist(0, parts.length - 2).join('.');
  }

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

  /// The news of [versions] (all those of the app when null), newest first,
  /// as (version, text); a version without text in either language is left
  /// out.
  static Future<List<(String, String)>> news(
    String language, {
    List<String>? versions,
    AssetBundle? bundle,
  }) async {
    final all = versions ?? await WhatsNew.versions(bundle: bundle);
    return [
      for (final v in all)
        if (await textOf(v, language, bundle: bundle) case final text?)
          (v, text),
    ];
  }

  /// The news to show now, newest first: those of the versions after the
  /// last one offered, up to [version]. Updated from a version before these
  /// news, only [version]'s. A first launch only remembers the version: what
  /// is new to someone who just installed the app is all of it.
  static Future<List<(String, String)>> due({
    required String? version,
    required String language,
    required bool firstLaunch,
    List<String>? available,
    AssetBundle? bundle,
  }) async {
    if (version == null || version.isEmpty) return const [];
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString(prefsKey);
    if (seen == version) return const [];
    await prefs.setString(prefsKey, version);
    if (seen == null && firstLaunch) return const [];
    final all = available ?? await versions(bundle: bundle);
    final missed = [
      for (final v in all)
        if (seen == null
            ? compareVersions(v, version) == 0
            : compareVersions(v, seen) > 0 && compareVersions(v, version) <= 0)
          v,
    ]..sort((a, b) => compareVersions(b, a));
    return news(language, versions: missed, bundle: bundle);
  }

  /// Shows the news not seen yet, if any; called by the home page once it is
  /// drawn.
  static Future<void> showIfDue(BuildContext context) async {
    try {
      final language = Localizations.localeOf(context).languageCode;
      await BlockDatabase.instance.database;
      final found = await due(
        version: version(),
        language: language,
        firstLaunch: BlockDatabase.instance.createdNow,
      );
      if (found.isNotEmpty && context.mounted) await show(context, found);
    } catch (e) {
      debugPrint('What is new not shown: $e');
    }
  }

  /// [found] in a dialog, newest first; with a way to every version's news.
  static Future<void> show(BuildContext context, List<(String, String)> found) {
    final l10n = AppLocalizations.of(context);
    return showDialog<void>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            key: const ValueKey('whats-new'),
            icon: const Icon(Icons.auto_awesome_outlined),
            title: Text(l10n.whatsNewTitle(found.first.$1)),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                child:
                    found.length == 1
                        ? WhatsNewText(found.single.$2)
                        : WhatsNewList(found),
              ),
            ),
            actions: [
              TextButton(
                key: const ValueKey('whats-new-history'),
                onPressed: () {
                  Navigator.pop(ctx);
                  WhatsNewHistoryPage.open(context);
                },
                child: Text(l10n.whatsNewHistory),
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

/// Every version's news, newest first (FR-14.8).
class WhatsNewHistoryPage extends StatefulWidget {
  const WhatsNewHistoryPage({super.key, this.bundle});

  /// Where the texts are read; the app's assets when null.
  final AssetBundle? bundle;

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const WhatsNewHistoryPage()));

  @override
  State<WhatsNewHistoryPage> createState() => _WhatsNewHistoryPageState();
}

class _WhatsNewHistoryPageState extends State<WhatsNewHistoryPage> {
  Future<List<(String, String)>>? _news;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _news ??= WhatsNew.news(
      Localizations.localeOf(context).languageCode,
      bundle: widget.bundle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.whatsNewMenu)),
      body: FutureBuilder<List<(String, String)>>(
        future: _news,
        builder: (context, snapshot) {
          final news = snapshot.data;
          if (news == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: WhatsNewList(news, installed: WhatsNew.version()),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Several versions' news, each under its number; [installed] is marked.
class WhatsNewList extends StatelessWidget {
  const WhatsNewList(this.news, {super.key, this.installed});

  final List<(String, String)> news;
  final String? installed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (version, text)) in news.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          Row(
            key: ValueKey('whats-new-$version'),
            children: [
              Text('Cephal $version', style: theme.textTheme.titleMedium),
              if (installed != null &&
                  WhatsNew.compareVersions(installed!, version) == 0) ...[
                const SizedBox(width: 8),
                Text(
                  l10n.whatsNewInstalled,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          WhatsNewText(text),
        ],
      ],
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
