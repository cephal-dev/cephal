import 'package:Cephal/web/web_capture.dart';
import 'package:Cephal/components/add_button_settings_view.dart';
import 'package:Cephal/components/app_lock_settings.dart';
import 'package:Cephal/components/auto_backup_settings.dart';
import 'package:Cephal/components/calendar_page.dart';
import 'package:Cephal/components/global_capture_settings.dart';
import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/query_guide_view.dart';
import 'package:Cephal/components/semantic_settings.dart';
import 'package:Cephal/components/settings_search.dart';
import 'package:Cephal/components/shortcuts_help.dart';
import 'package:Cephal/components/spell_settings.dart';
import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/components/template_picker.dart';
import 'package:Cephal/components/voice_settings.dart';
import 'package:Cephal/components/whats_new.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/query/query_guide.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/services/global_capture.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// The sections of the settings page (FR-14.6), in their order.
enum SettingsSection {
  general,
  addButton,
  journal,
  writing,
  semantic,
  voice,
  sync,
  data,
  security,
  capture,
  about;

  /// The sections this device has: sync once its service runs, the global
  /// capture on desktop only.
  static List<SettingsSection> available() => [
    for (final s in values)
      if (switch (s) {
        sync => SyncService.instance != null,
        capture => GlobalCapture.current?.desktop ?? false,
        _ => true,
      })
        s,
  ];

  IconData get icon => switch (this) {
    general => Icons.palette_outlined,
    addButton => Icons.edit_outlined,
    journal => Icons.calendar_month_outlined,
    writing => Icons.spellcheck,
    semantic => Icons.auto_awesome_outlined,
    voice => Icons.graphic_eq,
    sync => Icons.devices_outlined,
    data => Icons.backup_outlined,
    security => Icons.lock_outline,
    capture => Icons.keyboard_command_key,
    about => Icons.info_outline,
  };

  String title(AppLocalizations l10n) => switch (this) {
    general => l10n.settingsGeneral,
    addButton => l10n.addButtonTitle,
    journal => l10n.settingsJournal,
    writing => l10n.settingsWriting,
    semantic => l10n.semanticTitle,
    voice => l10n.voiceModelTitle,
    sync => l10n.syncTitle,
    data => l10n.settingsData,
    security => l10n.settingsSecurity,
    capture => l10n.captureMenu,
    about => l10n.settingsAbout,
  };

  String keywords(AppLocalizations l10n) => switch (this) {
    general => l10n.settingsKeywordsGeneral,
    addButton => l10n.settingsKeywordsAddButton,
    journal => l10n.settingsKeywordsJournal,
    writing => l10n.settingsKeywordsWriting,
    semantic => l10n.settingsKeywordsSemantic,
    voice => l10n.settingsKeywordsVoice,
    sync => l10n.settingsKeywordsSync,
    data => l10n.settingsKeywordsData,
    security => l10n.settingsKeywordsSecurity,
    capture => l10n.settingsKeywordsCapture,
    about => l10n.settingsKeywordsAbout,
  };

  /// The names of the settings it holds, as the search lists them.
  List<String> settings(AppLocalizations l10n) => switch (this) {
    general => [l10n.language, l10n.settingsTheme],
    addButton => [
      l10n.addButtonTitle,
      l10n.addButtonTap,
      l10n.addButtonLongPress,
      l10n.addButtonMicrophone,
    ],
    journal => [
      l10n.dailyFormatMenu,
      l10n.dailyTemplateMenu,
      l10n.calendarTitle,
    ],
    writing => [l10n.spellCheckTitle],
    semantic => [l10n.semanticTitle],
    voice => [l10n.voiceModelTitle],
    sync => [l10n.syncTitle],
    data => [
      l10n.backupCreate,
      l10n.autoBackupMenu,
      l10n.backupRestore,
      l10n.webCaptureSetting,
      l10n.importMarkdown,
      l10n.exportEverything,
    ],
    security => [l10n.lockMenu],
    capture => [l10n.captureMenu],
    about => [
      l10n.settingsVersion,
      l10n.whatsNewMenu,
      if (ShortcutsHelp.offered) l10n.shortcutsMenu,
      l10n.queryGuideTitle,
      l10n.settingsNotices,
      l10n.settingsPrivacy,
      l10n.settingsSource,
    ],
  };
}

/// A setting found by the search: its name and its section, or an entry
/// of the query syntax guide ([guide]).
class SettingsHit {
  const SettingsHit(this.section, this.name, {this.guide});

  final SettingsSection section;
  final String name;

  /// What the entry of the query guide does, when the hit is one: [name]
  /// is then its query text.
  final String? guide;

  @override
  bool operator ==(Object other) =>
      other is SettingsHit &&
      other.section == section &&
      other.name == name &&
      other.guide == guide;

  @override
  int get hashCode => Object.hash(section, name, guide);
}

/// The settings whose name, section or section's words match [query], in
/// the language of the interface and in the other one ("dark" finds the
/// theme in French too). Settings matched by their own name come first.
///
/// The entries of the query syntax guide (in the help section) are found by
/// their query text or what they do: "due" finds `due:today …`. They come
/// after the settings matched by name.
///
/// With [namesOnly], only the settings matched by their own name, without
/// the guide: what the notes' search lists after the notes.
List<SettingsHit> searchSettings(
  String query,
  AppLocalizations l10n, {
  List<SettingsSection>? sections,
  bool namesOnly = false,
}) {
  final languages = {
    l10n,
    for (final code in const ['en', 'fr']) lookupAppLocalizations(Locale(code)),
  };
  final byName = <SettingsHit>[];
  final guide = <SettingsHit>[];
  final bySection = <SettingsHit>[];
  for (final section in sections ?? SettingsSection.available()) {
    if (section == SettingsSection.about && !namesOnly) {
      final entries = queryGuideEntries(l10n);
      final everyLanguage = [for (final l in languages) queryGuideEntries(l)];
      for (var i = 0; i < entries.length; i++) {
        final text = [
          entries[i].code,
          for (final list in everyLanguage) list[i].text,
        ].join(' ');
        if (SettingsSearch.matches(query, text)) {
          guide.add(
            SettingsHit(section, entries[i].code, guide: entries[i].text),
          );
        }
      }
    }
    final names = section.settings(l10n);
    for (var i = 0; i < names.length; i++) {
      final hit = SettingsHit(section, _plain(names[i]));
      final own = languages.map((l) => section.settings(l)[i]).join(' ');
      final around = languages
          .map((l) => '${section.title(l)} ${section.keywords(l)}')
          .join(' ');
      if (SettingsSearch.matches(query, own)) {
        byName.add(hit);
      } else if (SettingsSearch.matches(query, '$own $around')) {
        bySection.add(hit);
      }
    }
  }
  return namesOnly ? byName : [...byName, ...guide, ...bySection];
}

/// A menu label without its "…".
String _plain(String label) =>
    label.endsWith('…') ? label.substring(0, label.length - 1) : label;

/// The settings page (FR-14.6): a full screen of sections instead of the
/// old menus. On a wide window the sections are at the left and the one
/// chosen at the right; on a phone a section opens as its own page.
/// A change applies at once.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.search, this.initial});

  /// The search field's text when the page sits under a search bar of its
  /// own (the tab bar's, FR-14.5); null draws a field in the page.
  final TextEditingController? search;

  /// The section shown first on a wide window.
  final SettingsSection? initial;

  /// From this width the sections and the section chosen are side by side.
  static const twoPanesWidth = 840.0;

  /// Opens the page over the current one.
  static Future<void> open(BuildContext context, {SettingsSection? section}) {
    final state = context.read<HomeStateManager?>();
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => _withState(
              state,
              Scaffold(
                appBar: AppBar(
                  title: Text(AppLocalizations.of(context).settingsMenu),
                ),
                body: SettingsPage(initial: section),
              ),
            ),
      ),
    );
  }

  /// Opens [section]: its own page on a phone, the settings page showing
  /// it on a wide window.
  static Future<void> openSection(
    BuildContext context,
    SettingsSection section,
  ) {
    if (MediaQuery.sizeOf(context).width >= twoPanesWidth) {
      return open(context, section: section);
    }
    final state = context.read<HomeStateManager?>();
    final l10n = AppLocalizations.of(context);
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => _withState(
              state,
              Scaffold(
                appBar: AppBar(title: Text(section.title(l10n))),
                body: SettingsSectionView(section: section),
              ),
            ),
      ),
    );
  }

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// [child] with the home state, which a route pushed above the home screen
/// does not inherit.
Widget _withState(HomeStateManager? state, Widget child) =>
    state == null
        ? child
        : ChangeNotifierProvider<HomeStateManager>.value(
          value: state,
          child: child,
        );

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _search =
      widget.search ?? TextEditingController();
  late SettingsSection _selected = widget.initial ?? SettingsSection.general;

  @override
  void initState() {
    super.initState();
    _search.addListener(_changed);
  }

  @override
  void dispose() {
    _search.removeListener(_changed);
    if (widget.search == null) _search.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _open(SettingsSection section, {required bool wide}) {
    if (wide) {
      setState(() => _selected = section);
      return;
    }
    SettingsPage.openSection(context, section);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= SettingsPage.twoPanesWidth;
    final field = widget.search == null ? _field(l10n) : null;
    final list = _list(context, l10n, wide: wide);
    if (!wide) {
      return Column(
        children: [
          Expanded(child: list),
          if (field != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: field,
              ),
            ),
        ],
      );
    }
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 340,
          child: Column(
            children: [
              if (field != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: field,
                ),
              Expanded(child: list),
            ],
          ),
        ),
        VerticalDivider(width: 1, color: theme.colorScheme.outlineVariant),
        // A line of settings is easier to read at a phone's width.
        Expanded(
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                    child: Text(
                      _selected.title(l10n),
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  Expanded(
                    child: SettingsSectionView(
                      key: ValueKey(_selected),
                      section: _selected,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(AppLocalizations l10n) =>
      SettingsSearchField(controller: _search);

  Widget _list(
    BuildContext context,
    AppLocalizations l10n, {
    required bool wide,
  }) {
    final theme = Theme.of(context);
    final query = _search.text.trim();
    if (query.isNotEmpty) {
      final hits = searchSettings(query, l10n);
      if (hits.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.settingsNoMatch,
              key: const ValueKey('settings-no-match'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final hit in hits)
            ListTile(
              key: ValueKey('settings-hit-${hit.section.name}-${hit.name}'),
              shape: _selectedShape,
              selectedTileColor: theme.colorScheme.primaryContainer.withValues(
                alpha: 0.5,
              ),
              leading: Icon(
                hit.guide == null ? hit.section.icon : Icons.manage_search,
              ),
              title: Text(
                hit.name,
                style:
                    hit.guide == null
                        ? null
                        : const TextStyle(fontFamily: 'monospace'),
              ),
              subtitle: Text(
                hit.guide ?? hit.section.title(l10n),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              selected: wide && hit.guide == null && hit.section == _selected,
              onTap:
                  () =>
                      hit.guide == null
                          ? _open(hit.section, wide: wide)
                          : QueryGuidePage.open(context, highlight: hit.name),
            ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      children: [
        for (final section in SettingsSection.available())
          ListTile(
            key: ValueKey('settings-section-${section.name}'),
            shape: _selectedShape,
            selectedTileColor: theme.colorScheme.primaryContainer.withValues(
              alpha: 0.5,
            ),
            leading: _SectionIcon(section.icon),
            title: Text(section.title(l10n)),
            subtitle: _Summary(section: section),
            trailing: wide ? null : const Icon(Icons.chevron_right),
            selected: wide && section == _selected,
            onTap: () => _open(section, wide: wide),
          ),
      ],
    );
  }
}

const _selectedShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(16)),
);

class _SectionIcon extends StatelessWidget {
  const _SectionIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 22, color: scheme.onPrimaryContainer),
    );
  }
}

/// The state of a section on one line, under its name.
class _Summary extends StatelessWidget {
  const _Summary({required this.section});

  final SettingsSection section;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    String onOff(bool on) => on ? l10n.settingsOn : l10n.settingsOff;
    final text = switch (section) {
      SettingsSection.general => [
        _languageName(l10n, context.watch<LocaleProvider>().locale),
        _themeName(l10n, context.watch<ThemeProvider>().themeMode),
      ].join(' · '),
      SettingsSection.addButton => [
        l10n.addButtonTap,
        l10n.addButtonLongPress,
        l10n.addButtonMicrophone,
      ].join(' · '),
      SettingsSection.semantic => onOff(
        context.watch<SemanticIndex?>()?.enabled ??
            SemanticIndex.instance.enabled,
      ),
      SettingsSection.sync => l10n.settingsDevices(
        SyncService.instance?.peers.length ?? 0,
      ),
      SettingsSection.security =>
        (context.watch<AppLockService?>()?.enabled ?? false)
            ? l10n.settingsLockOn
            : l10n.settingsLockOff,
      SettingsSection.about => l10n.settingsLicence,
      SettingsSection.voice => _capitalized(
        l10n.settingsKeywordsVoice.split(', ').skip(1).take(2).join(', '),
      ),
      // The others name what they hold.
      _ => section.settings(l10n).map(_plain).join(' · '),
    };
    return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
  }
}

String _capitalized(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String _languageName(AppLocalizations l10n, Locale? locale) => switch (locale
    ?.languageCode) {
  'en' => 'English',
  'fr' => 'Français',
  _ => l10n.languageSystem,
};

String _themeName(AppLocalizations l10n, ThemeMode mode) => switch (mode) {
  ThemeMode.light => l10n.themeLightName,
  ThemeMode.dark => l10n.themeDarkName,
  ThemeMode.system => l10n.themeSystem,
};

/// The settings of one section, scrolling on their own: the content of a
/// section's page on a phone, of the right pane on a wide window.
class SettingsSectionView extends StatelessWidget {
  const SettingsSectionView({super.key, required this.section});

  final SettingsSection section;

  static Widget _scroll(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: child,
  );

  @override
  Widget build(BuildContext context) => switch (section) {
    SettingsSection.general => const _General(),
    SettingsSection.addButton => _scroll(const AddButtonSettingsView()),
    SettingsSection.journal => const _Journal(),
    SettingsSection.writing => _scroll(const SpellSettings(showTitle: false)),
    SettingsSection.semantic => _scroll(
      const SemanticSettings(showTitle: false),
    ),
    SettingsSection.voice => _scroll(const VoiceSettings(showTitle: false)),
    SettingsSection.sync => SyncDevicesPage(
      service: SyncService.instance!,
      embedded: true,
    ),
    SettingsSection.data => const _Data(),
    SettingsSection.security => const AppLockSettingsPage(embedded: true),
    SettingsSection.capture => _scroll(
      GlobalCaptureSettings(capture: GlobalCapture.current!, showTitle: false),
    ),
    SettingsSection.about => const _About(),
  };
}

/// A small title above a group of settings.
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

class _General extends StatelessWidget {
  const _General();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locales = context.watch<LocaleProvider>();
    final themes = context.watch<ThemeProvider>();
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        _Heading(l10n.language),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            key: const ValueKey('settings-language'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: '', label: Text(l10n.themeSystem)),
              const ButtonSegment(value: 'fr', label: Text('Français')),
              const ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {locales.locale?.languageCode ?? ''},
            onSelectionChanged:
                (s) => locales.setLocale(
                  s.single.isEmpty ? null : Locale(s.single),
                ),
          ),
        ),
        _Heading(l10n.settingsTheme),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<ThemeMode>(
            key: const ValueKey('settings-theme'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ThemeMode.system,
                icon: const Icon(Icons.brightness_auto_outlined),
                label: Text(l10n.themeSystem),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: const Icon(Icons.light_mode_outlined),
                label: Text(l10n.themeLightName),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: const Icon(Icons.dark_mode_outlined),
                label: Text(l10n.themeDarkName),
              ),
            ],
            selected: {themes.themeMode},
            onSelectionChanged: (s) => themes.setTheme(s.single),
          ),
        ),
      ],
    );
  }
}

class _Journal extends StatelessWidget {
  const _Journal();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: CalendarSettings.instance,
      builder:
          (context, _) => ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              ListTile(
                key: const ValueKey('settings-daily-format'),
                leading: const Icon(Icons.title),
                title: Text(_plain(l10n.dailyFormatMenu)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => CephalAppBar.pickDailyFormat(context),
              ),
              ListTile(
                key: const ValueKey('settings-daily-template'),
                leading: const Icon(Icons.description_outlined),
                title: Text(_plain(l10n.dailyTemplateMenu)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => TemplatePicker.pickDaily(context),
              ),
              ListTile(
                key: const ValueKey('calendar-settings'),
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(l10n.calendarTitle),
                subtitle: Text(
                  CalendarSettings.instance.enabled
                      ? l10n.settingsOn
                      : l10n.settingsOff,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => CalendarSettingsDialog.show(context),
              ),
            ],
          ),
    );
  }
}

class _Data extends StatelessWidget {
  const _Data();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = context.read<HomeStateManager?>();
    ListTile action(String key, IconData icon, String label, String value) =>
        ListTile(
          key: ValueKey(key),
          leading: Icon(icon),
          title: Text(_plain(label)),
          enabled: state != null || value == 'auto',
          onTap:
              () =>
                  value == 'auto'
                      ? AutoBackupSettings.show(context)
                      : CephalAppBar.onBackupSelected(context, state!, value),
        );
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        action(
          'settings-backup-create',
          Icons.save_alt,
          l10n.backupCreate,
          'create',
        ),
        action(
          'settings-backup-auto',
          Icons.schedule,
          l10n.autoBackupMenu,
          'auto',
        ),
        action(
          'settings-backup-restore',
          Icons.restore,
          l10n.backupRestore,
          'restore',
        ),
        const Divider(),
        const _WebCaptureTile(),
        const Divider(),
        action(
          'import-markdown',
          Icons.file_download_outlined,
          l10n.importMarkdown,
          'import',
        ),
        action(
          'export-everything',
          Icons.file_upload_outlined,
          l10n.exportEverything,
          'export',
        ),
      ],
    );
  }
}

/// Whether a link shared from another app keeps its page's text (FR-9.8).
class _WebCaptureTile extends StatefulWidget {
  const _WebCaptureTile();

  @override
  State<_WebCaptureTile> createState() => _WebCaptureTileState();
}

class _WebCaptureTileState extends State<_WebCaptureTile> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    WebCapture.capturesShared().then((on) {
      if (mounted) setState(() => _on = on);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SwitchListTile(
      key: const ValueKey('settings-web-capture'),
      secondary: const Icon(Icons.article_outlined),
      title: Text(l10n.webCaptureSetting),
      subtitle: Text(l10n.webCaptureSettingHint),
      value: _on ?? true,
      onChanged:
          _on == null
              ? null
              : (on) async {
                setState(() => _on = on);
                await WebCapture.setCapturesShared(on);
              },
    );
  }
}

/// The version of the app installed: the release's (its tag, given to the
/// build as `--build-name`) and its build number, as `0.6.1 (412)`. Null
/// for a build made with no version.
String? installedVersion() {
  final name = appBuildName;
  if (name == null || name.isEmpty) return null;
  final number = appBuildNumber;
  return number == null || number.isEmpty ? name : '$name ($number)';
}

/// Every version's news (FR-14.8), when the app has some.
class _WhatsNewTile extends StatefulWidget {
  const _WhatsNewTile();

  @override
  State<_WhatsNewTile> createState() => _WhatsNewTileState();
}

class _WhatsNewTileState extends State<_WhatsNewTile> {
  final _versions = WhatsNew.versions().catchError((_) => <String>[]);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: _versions,
    builder: (context, snapshot) {
      if (snapshot.data?.isNotEmpty != true) return const SizedBox.shrink();
      return ListTile(
        key: const ValueKey('whats-new-menu'),
        leading: const Icon(Icons.auto_awesome_outlined),
        title: Text(AppLocalizations.of(context).whatsNewMenu),
        onTap: () => WhatsNewHistoryPage.open(context),
      );
    },
  );
}

class _About extends StatelessWidget {
  const _About();

  static final source = Uri.parse('https://github.com/cephal-dev/cephal');
  static final privacy = Uri.parse(
    'https://github.com/cephal-dev/cephal/blob/main/PRIVACY.md',
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void open(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    final version = installedVersion();
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          key: const ValueKey('app-version'),
          leading: const Icon(Icons.new_releases_outlined),
          title: Text(l10n.settingsVersion),
          // Selectable, to paste it in a bug report.
          subtitle: SelectableText(version ?? l10n.settingsVersionUnknown),
        ),
        const _WhatsNewTile(),
        if (ShortcutsHelp.offered)
          ListTile(
            key: const ValueKey('shortcuts-help'),
            leading: const Icon(Icons.keyboard_outlined),
            title: Text(l10n.shortcutsMenu),
            onTap: () => ShortcutsHelp.show(context),
          ),
        ListTile(
          key: const ValueKey('query-guide'),
          leading: const Icon(Icons.manage_search),
          title: Text(l10n.queryGuideTitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => QueryGuidePage.open(context),
        ),
        ListTile(
          leading: const Icon(Icons.gavel_outlined),
          title: Text(l10n.settingsNotices),
          subtitle: Text(l10n.settingsLicence),
          onTap:
              () => showLicensePage(
                context: context,
                applicationName: l10n.appTitle,
                applicationVersion: version,
              ),
        ),
        ListTile(
          leading: const Icon(Icons.privacy_tip_outlined),
          title: Text(l10n.settingsPrivacy),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => open(privacy),
        ),
        ListTile(
          leading: const Icon(Icons.code),
          title: Text(l10n.settingsSource),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => open(source),
        ),
      ],
    );
  }
}

/// The field that searches the settings (FR-14.6): at the top of the page
/// on a wide window, at the bottom on a phone, above the tabs (FR-14.5).
class SettingsSearchField extends StatelessWidget {
  const SettingsSearchField({
    super.key,
    required this.controller,
    this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder:
          (context, _) => SearchBar(
            key: const ValueKey('settings-search'),
            controller: controller,
            focusNode: focusNode,
            hintText: l10n.settingsSearchHint,
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            // The look of the notes' search bar, which takes its place on
            // the other tabs (FR-14.5).
            backgroundColor: WidgetStatePropertyAll(
              Theme.of(context).colorScheme.surfaceContainerLow,
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            constraints: const BoxConstraints(minHeight: 48),
            trailing: [
              if (controller.text.isNotEmpty)
                IconButton(
                  tooltip:
                      MaterialLocalizations.of(context).deleteButtonTooltip,
                  icon: const Icon(Icons.close),
                  onPressed: controller.clear,
                ),
            ],
          ),
    );
  }
}
