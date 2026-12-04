import 'package:Cephal/components/home_app_bar.dart';
import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/components/sync_status.dart';
import 'package:Cephal/components/tags_page.dart';
import 'package:Cephal/components/tasks_page.dart';
import 'package:Cephal/components/trash_page.dart';
import 'package:Cephal/graph/global_graph_page.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The menu at the left of the home screen on wide windows (desktop): the
/// actions of the home bar, with their names, folded to a row of icons by its
/// top button. The folded state is remembered.
class HomeSidebar extends StatefulWidget {
  const HomeSidebar({
    super.key,
    required this.stateManager,
    required this.onCreateFolder,
    this.onOpenToday,
    this.onOpenCalendar,
    this.onNewFromTemplate,
  });

  /// Opens the calendar (FR-8.7); null when it is turned off.
  final VoidCallback? onOpenCalendar;

  /// "New note from a template" (large phones and tablets); null leaves it out.
  final VoidCallback? onNewFromTemplate;

  final HomeStateManager stateManager;
  final VoidCallback onCreateFolder;
  final VoidCallback? onOpenToday;

  /// Windows at least this wide show the sidebar instead of the bar's icons.
  static const minWidth = 840.0;

  static const expandedWidth = 256.0;
  static const foldedWidth = 64.0;

  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= minWidth;

  @override
  State<HomeSidebar> createState() => _HomeSidebarState();
}

class _HomeSidebarState extends State<HomeSidebar> {
  static const _foldedKey = 'sidebar_folded';

  bool _folded = false;

  @override
  void initState() {
    super.initState();
    _loadFolded();
  }

  Future<void> _loadFolded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final folded = prefs.getBool(_foldedKey) ?? false;
      if (mounted && folded != _folded) setState(() => _folded = folded);
    } catch (e) {
      debugPrint('Reading the sidebar state failed: $e');
    }
  }

  Future<void> _toggle() async {
    setState(() => _folded = !_folded);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_foldedKey, _folded);
    } catch (e) {
      debugPrint('Saving the sidebar state failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stateManager = widget.stateManager;
    final themeProvider = context.watch<ThemeProvider>();

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: AnimatedContainer(
        key: const ValueKey('home-sidebar'),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: _folded ? HomeSidebar.foldedWidth : HomeSidebar.expandedWidth,
        child: SafeArea(
          right: false,
          child: ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: kToolbarHeight,
                  child: _SidebarItem(
                    key: const ValueKey('sidebar-toggle'),
                    icon: _folded ? Icons.menu : Icons.menu_open,
                    label: 'Cephal',
                    tooltip: _folded ? l10n.sidebarExpand : l10n.sidebarFold,
                    labelStyle: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                    onTap: _toggle,
                  ),
                ),
                const SizedBox(height: 4),
                if (widget.onOpenToday != null)
                  _SidebarItem(
                    key: const ValueKey('open-today'),
                    icon: Icons.today,
                    label: l10n.sidebarToday,
                    tooltip: l10n.todayNote,
                    onTap: widget.onOpenToday!,
                  ),
                if (widget.onOpenCalendar != null)
                  _SidebarItem(
                    key: const ValueKey('open-calendar'),
                    icon: Icons.calendar_month_outlined,
                    label: l10n.calendarTitle,
                    onTap: widget.onOpenCalendar!,
                  ),
                _SidebarItem(
                  key: const ValueKey('open-tasks'),
                  icon: Icons.checklist,
                  label: l10n.tasksTitle,
                  onTap:
                      () => TasksPage.open(
                        context,
                        context.read<NavigationService>(),
                      ),
                ),
                _SidebarItem(
                  icon: Icons.sell_outlined,
                  label: l10n.tags,
                  onTap:
                      () => TagsPage.open(
                        context,
                        context.read<NavigationService>(),
                      ),
                ),
                _SidebarItem(
                  key: const ValueKey('open-graph'),
                  icon: Icons.hub_outlined,
                  label: l10n.globalGraphTitle,
                  onTap:
                      () => GlobalGraphPage.open(
                        context,
                        context.read<NavigationService>(),
                      ),
                ),
                _SidebarItem(
                  key: const ValueKey('open-trash'),
                  icon: Icons.delete_outline,
                  label: l10n.trashTitle,
                  onTap: () => TrashPage.open(context, stateManager),
                ),
                // When a device is paired: when the last sync was (FR-12.7).
                SyncStatusBuilder(
                  builder:
                      (context, view) => _SidebarItem(
                        key: const ValueKey('sync-status'),
                        icon: view.icon,
                        label: view.detail,
                        tooltip: '${view.label} · ${view.detail}',
                        iconColor:
                            view.isError ? theme.colorScheme.error : null,
                        onTap: () => SyncDevicesPage.show(context),
                      ),
                ),
                const Divider(indent: 12, endIndent: 12),
                _SidebarItem(
                  icon: Icons.create_new_folder_outlined,
                  label: l10n.createFolder,
                  onTap: widget.onCreateFolder,
                ),
                if (widget.onNewFromTemplate != null)
                  _SidebarItem(
                    key: const ValueKey('menu-template'),
                    icon: Icons.description_outlined,
                    label: l10n.newFromTemplate,
                    onTap: widget.onNewFromTemplate!,
                  ),
                const Spacer(),
                _SidebarItem(
                  icon:
                      stateManager.isGridView
                          ? Icons.view_list
                          : Icons.grid_view,
                  label:
                      stateManager.isGridView
                          ? l10n.viewAsList
                          : l10n.viewAsGrid,
                  onTap: stateManager.toggleViewMode,
                ),
                _SidebarMenu(
                  key: const ValueKey('sort-menu'),
                  icon: Icons.sort,
                  label: l10n.sortMenu,
                  items: CephalAppBar.sortMenuItems(l10n, stateManager.sort),
                  onSelected:
                      (value) =>
                          CephalAppBar.onSortSelected(stateManager, value),
                ),
                _SidebarItem(
                  icon:
                      themeProvider.isDarkMode
                          ? Icons.brightness_7
                          : Icons.brightness_4,
                  label:
                      themeProvider.isDarkMode
                          ? l10n.themeLight
                          : l10n.themeDark,
                  onTap: themeProvider.toggleTheme,
                ),
                _SidebarMenu(
                  icon: Icons.backup_outlined,
                  label: l10n.backupMenu,
                  items: CephalAppBar.backupMenuItems(l10n),
                  onSelected:
                      (action) => CephalAppBar.onBackupSelected(
                        context,
                        stateManager,
                        action,
                      ),
                ),
                _SidebarMenu(
                  key: const ValueKey('settings-menu'),
                  icon: Icons.settings_outlined,
                  label: l10n.settingsMenu,
                  items: CephalAppBar.settingsMenuItems(l10n),
                  onSelected:
                      (value) =>
                          CephalAppBar.onSettingsSelected(context, value),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The icon and, when there is room, the name of one action. Folded, the name
/// is a tooltip.
class _ItemContent extends StatelessWidget {
  const _ItemContent({
    required this.icon,
    required this.label,
    this.style,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final TextStyle? style;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final showLabel = constraints.maxWidth > 120;
          return Row(
            children: [
              SizedBox(
                width: HomeSidebar.foldedWidth - 16,
                child: Icon(
                  icon,
                  size: 22,
                  color: iconColor ?? scheme.onSurfaceVariant,
                ),
              ),
              if (showLabel)
                Expanded(
                  child: Text(
                    label,
                    style:
                        style ??
                        theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
    this.labelStyle,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? tooltip;
  final TextStyle? labelStyle;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Tooltip(
        message: tooltip ?? label,
        waitDuration: const Duration(milliseconds: 500),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Semantics(
            button: true,
            label: tooltip ?? label,
            excludeSemantics: true,
            child: _ItemContent(
              icon: icon,
              label: label,
              style: labelStyle,
              iconColor: iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarMenu extends StatelessWidget {
  const _SidebarMenu({
    super.key,
    required this.icon,
    required this.label,
    required this.items,
    required this.onSelected,
  });

  final IconData icon;
  final String label;
  final List<PopupMenuEntry<String>> items;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: PopupMenuButton<String>(
        tooltip: label,
        position: PopupMenuPosition.over,
        offset: const Offset(HomeSidebar.foldedWidth, 0),
        onSelected: onSelected,
        itemBuilder: (_) => items,
        child: _ItemContent(icon: icon, label: label),
      ),
    );
  }
}
