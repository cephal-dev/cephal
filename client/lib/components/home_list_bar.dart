import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/add_button_settings.dart';
import 'package:Cephal/services/home_state_manager.dart';

import 'package:material_ui/material_ui.dart';

/// The strip under the home bar on phones and narrow windows (FR-4.7): every
/// order of the list in sight, the one in use tinted, and the list or grid
/// view at the end. Wide windows have them in the side menu.
///
/// What the add button was told not to make (FR-4.5) is here too, so that a
/// folder can always be created.
class HomeListBar extends StatelessWidget {
  const HomeListBar({
    super.key,
    required this.stateManager,
    required this.onCreateFolder,
    required this.onNewFromTemplate,
  });

  final HomeStateManager stateManager;
  final VoidCallback onCreateFolder;
  final VoidCallback onNewFromTemplate;

  static const height = 44.0;

  /// One word each: the four fit on a phone.
  static String _shortLabel(AppLocalizations l10n, HomeSort sort) =>
      switch (sort) {
        HomeSort.manual => l10n.sortManualShort,
        HomeSort.title => l10n.sortTitleShort,
        HomeSort.created => l10n.sortCreatedShort,
        HomeSort.modified => l10n.sortModifiedShort,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final settings = AddButtonSettings.instance;
    final grid = stateManager.isGridView;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            // In large text, the orders scroll sideways.
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  Tooltip(
                    message: l10n.sortMenu,
                    child: Icon(
                      Icons.sort,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  for (final sort in HomeSort.values)
                    _SortButton(
                      key: ValueKey('sort-${sort.name}'),
                      label: _shortLabel(l10n, sort),
                      name: CephalAppBar.sortLabel(l10n, sort),
                      selected: sort == stateManager.sort,
                      onTap: () => stateManager.setSort(sort),
                    ),
                ],
              ),
            ),
          ),
          ListenableBuilder(
            listenable: settings,
            builder:
                (context, _) => Row(
                  children: [
                    if (!settings.makesFolders)
                      IconButton(
                        key: const ValueKey('bar-folder'),
                        icon: const Icon(Icons.create_new_folder_outlined),
                        iconSize: 22,
                        tooltip: l10n.createFolder,
                        onPressed: onCreateFolder,
                      ),
                    // Not when it was taken out of the list: it is not wanted.
                    if (!settings.opensList)
                      IconButton(
                        key: const ValueKey('bar-template'),
                        icon: const Icon(Icons.description_outlined),
                        iconSize: 22,
                        tooltip: l10n.newFromTemplate,
                        onPressed: onNewFromTemplate,
                      ),
                  ],
                ),
          ),
          IconButton(
            key: const ValueKey('toggle-view'),
            icon: Icon(grid ? Icons.view_list : Icons.grid_view),
            iconSize: 22,
            tooltip: grid ? l10n.viewAsList : l10n.viewAsGrid,
            onPressed: stateManager.toggleViewMode,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

/// One order of the list, tinted when it is the one in use.
class _SortButton extends StatelessWidget {
  const _SortButton({
    super.key,
    required this.label,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// The whole name, for the tooltip and screen readers.
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: name,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: HomeListBar.height),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color:
                      selected
                          ? scheme.secondaryContainer
                          : scheme.secondaryContainer.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color:
                        selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
