import 'package:Cephal/editor/editor.dart';
import 'package:Cephal/editor/note_panes.dart';
import 'package:Cephal/editor/open_editors.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/semantic/semantic_index.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:material_ui/material_ui.dart';

/// The tabs of a phone (FR-14.5), in their order in the bar. The calendar
/// has one only while it is turned on (FR-8.7).
enum HomeTab { notes, today, calendar, tasks, settings }

/// The bar of tabs at the bottom of a phone's screen (FR-14.5). The
/// Settings tab carries a dot while something there waits for the user.
class HomeTabBar extends StatelessWidget {
  const HomeTabBar({
    super.key,
    required this.tab,
    required this.onSelected,
    this.calendar = false,
  });

  final HomeTab tab;
  final ValueChanged<HomeTab> onSelected;

  /// Whether the Calendar tab is shown (the calendar turned on).
  final bool calendar;

  /// The tabs in the bar, in their order.
  List<HomeTab> get tabs => [
    for (final t in HomeTab.values)
      if (t != HomeTab.calendar || calendar) t,
  ];

  /// A new speech or embedding model to download, or sync failing.
  static bool settingsWaiting() =>
      SemanticIndex.instance.modelChanged ||
      SyncService.instance?.status.state == SyncState.error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sync = SyncService.instance;
    final tabs = this.tabs;
    return ListenableBuilder(
      listenable: Listenable.merge([
        SemanticIndex.instance,
        if (sync != null) sync,
      ]),
      builder: (context, _) {
        final waiting = settingsWaiting();
        // The bar sits at the foot of the page, not in a scaffold's
        // bottomNavigationBar, which would remove the status bar's height
        // from its safe area: without this, that height stands above the
        // icons (#203).
        return MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: NavigationBar(
            key: const ValueKey('home-tabs'),
            selectedIndex: tabs.indexOf(tab),
            onDestinationSelected: (i) => onSelected(tabs[i]),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            height: 68,
            destinations: [
              NavigationDestination(
                key: const ValueKey('tab-notes'),
                icon: const Icon(Icons.description_outlined),
                selectedIcon: const Icon(Icons.description),
                label: l10n.tabNotes,
              ),
              NavigationDestination(
                key: const ValueKey('tab-today'),
                icon: const Icon(Icons.today_outlined),
                selectedIcon: const Icon(Icons.today),
                label: l10n.tabToday,
              ),
              if (calendar)
                NavigationDestination(
                  key: const ValueKey('tab-calendar'),
                  icon: const Icon(Icons.calendar_month_outlined),
                  selectedIcon: const Icon(Icons.calendar_month),
                  label: l10n.calendarTitle,
                ),
              NavigationDestination(
                key: const ValueKey('tab-tasks'),
                icon: const Icon(Icons.checklist),
                label: l10n.tasksTitle,
              ),
              NavigationDestination(
                key: const ValueKey('tab-settings'),
                icon: Badge(
                  isLabelVisible: waiting,
                  child: const Icon(Icons.settings_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: waiting,
                  child: const Icon(Icons.settings),
                ),
                label: l10n.settingsMenu,
                tooltip: waiting ? l10n.settingsWaiting : null,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The Today tab (FR-14.5): today's note, open in place, made the first
/// time as from the bar's button (FR-4.11). It is an editor in a pane with
/// no other pane: a link opens its note over the tabs, and the bar of a
/// daily note gives the calendar.
///
/// The page holding it saves it before it leaves the screen ([save]) and
/// reads it again when it comes back ([reload]): the same note may have
/// been edited elsewhere meanwhile.
class TodayTab extends StatefulWidget {
  const TodayTab({super.key, this.load, this.focusBody = false});

  /// Today's note; [DailyNoteService.today] by default. For tests.
  final Future<BlockNode?> Function(String locale)? load;

  /// The caret under the title at once, as Ctrl/Cmd+D does (FR-4.11); a
  /// tap on the tab does not, so a phone's keyboard stays down.
  final bool focusBody;

  @override
  State<TodayTab> createState() => TodayTabState();
}

class TodayTabState extends State<TodayTab> implements PaneHost {
  BlockNode? _note;
  var _version = 0;
  final _editorKey = GlobalKey();
  var _focus = false;

  OpenEditor? get _editor => _editorKey.currentState as OpenEditor?;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_note == null && _version == 0) reload(focus: widget.focusBody);
  }

  Future<BlockNode?> _today() async {
    final locale = Localizations.localeOf(context).languageCode;
    final load = widget.load;
    if (load != null) return load(locale);
    final id = await DailyNoteService.instance.today(locale: locale);
    return NotePanes.load(id);
  }

  /// Reads today's note again: another day may have started, or the note
  /// been changed elsewhere.
  Future<void> reload({bool focus = false}) async {
    _version++;
    _focus = focus;
    final note = await _today();
    if (!mounted) return;
    setState(() => _note = note);
  }

  /// Saves what was typed and not saved yet.
  Future<void> save() async => _editor?.saveNow();

  @override
  Widget build(BuildContext context) {
    final note = _note;
    if (note == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return KeyedSubtree(
      key: ValueKey('today-${note.id}-$_version'),
      child: Editor(key: _editorKey, node: note, pane: this, focusBody: _focus),
    );
  }

  // PaneHost: one pane, always the one in use.

  @override
  bool get split => false;

  @override
  bool isActive(OpenEditor editor) => true;

  @override
  void makeActive(OpenEditor editor) {}

  @override
  String? otherNoteId(OpenEditor editor) => null;

  @override
  Future<void> openHere(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  }) async {
    if (noteId == from.noteId) {
      return from.reveal(heading: heading, blockId: blockId);
    }
    await from.saveNow();
    final node = await NotePanes.load(noteId);
    if (node == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => Editor(
              node: node,
              scrollToHeading: heading,
              scrollToBlockId: blockId,
            ),
      ),
    );
    if (mounted) await reload();
  }

  /// A phone has room for one note: beside is over.
  @override
  Future<void> openBeside(
    OpenEditor from,
    String noteId, {
    String? heading,
    String? blockId,
  }) => openHere(from, noteId, heading: heading, blockId: blockId);

  @override
  Future<void> close(OpenEditor from) async {}

  /// Today's note was deleted (a merge, another device): today's note is
  /// made again.
  @override
  Future<void> gone(OpenEditor from) => reload();
}
