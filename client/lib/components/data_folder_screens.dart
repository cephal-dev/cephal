import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/data_folder.dart';
import 'package:Cephal/theme/theme_config.dart';

import 'package:material_ui/material_ui.dart';

/// The question and the notice of the fixed data folder (FR-11.12). Both are
/// asked before the app starts: no database is open yet. They show counts and
/// folders only, since the app lock is not up either.
class DataFolderApp extends StatelessWidget {
  const DataFolderApp({super.key, required this.home, this.locale});

  final Widget home;
  final Locale? locale;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
    locale: locale,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    home: home,
  );
}

/// Several databases exist: the user picks one.
class DataChoicePage extends StatelessWidget {
  const DataChoicePage({
    super.key,
    required this.folder,
    required this.candidates,
    required this.onChosen,
  });

  /// The fixed data folder.
  final String folder;
  final List<DataCandidate> candidates;
  final ValueChanged<DataCandidate> onChosen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final dates = MaterialLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text(l10n.dataChoiceTitle, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(l10n.dataChoiceBody(folder)),
              const SizedBox(height: 16),
              for (final candidate in candidates)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          candidate.isCurrent
                              ? l10n.dataChoiceCurrent
                              : l10n.dataChoiceFound,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          candidate.path,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          candidate.notes == null
                              ? l10n.dataChoiceUnreadable
                              : l10n.dataChoiceDetails(
                                candidate.notes!,
                                candidate.attachments,
                              ),
                        ),
                        if (candidate.lastChange case final changed?)
                          Text(
                            l10n.dataChoiceLastChange(
                              '${dates.formatMediumDate(changed)} '
                              '${dates.formatTimeOfDay(TimeOfDay.fromDateTime(changed))}',
                            ),
                          ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FilledButton(
                            onPressed: () => onChosen(candidate),
                            child: Text(l10n.dataChoiceUse),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The data stayed where it was.
class DataMoveFailedPage extends StatelessWidget {
  const DataMoveFailedPage({
    super.key,
    required this.folder,
    required this.detail,
    required this.onContinue,
  });

  final String folder;
  final String detail;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                l10n.dataMoveFailedTitle,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(l10n.dataMoveFailedBody(folder)),
              const SizedBox(height: 12),
              SelectableText(detail, style: theme.textTheme.bodySmall),
              const SizedBox(height: 16),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: onContinue,
                  child: Text(l10n.dataMoveFailedContinue),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
