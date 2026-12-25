import 'dart:async';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/calendar_service.dart';
import 'package:Cephal/services/calendar_settings.dart';
import 'package:Cephal/services/daily_note_service.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/note_saved_events.dart';
import 'package:Cephal/services/refactoring_events.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/utils/one_at_a_time.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The calendar (FR-8.7): a month (or, on a narrow screen, a week if chosen)
/// where each day shows a dot for its daily note, the number of tasks due
/// (in the error colour when one is overdue), a faint tint when notes were
/// written, and the notes its date property names. A tap on a day shows
/// them under the grid, with its daily note, made on demand.
class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    required this.onOpenNote,
    this.initialDay,
    this.now,
  });

  /// Opens a note; the calendar reads its days again when it comes back.
  final Future<void> Function(String noteId) onOpenNote;

  /// The day chosen when the page opens; today when null.
  final DateTime? initialDay;

  /// The present, for tests.
  final DateTime Function()? now;

  /// Narrower than this, the week view can be chosen.
  static const narrowWidth = 600.0;

  /// Wider than this, the day's detail stands beside the grid.
  static const sideWidth = 900.0;

  static Future<void> open(
    BuildContext context, {
    required Future<void> Function(String noteId) onOpenNote,
    DateTime? day,
  }) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => CalendarPage(onOpenNote: onOpenNote, initialDay: day),
    ),
  );

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _selected;

  /// The first day of the month shown (month view).
  late DateTime _month;
  Map<String, CalendarDay> _days = const {};
  var _loaded = false;
  var _loads = 0;
  final _making = OneAtATime();
  final _subscriptions = <StreamSubscription<Object?>>[];

  CalendarSettings get _settings => CalendarSettings.instance;

  DateTime get _now => (widget.now ?? DateTime.now)();

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  void initState() {
    super.initState();
    _selected = _dayOf(widget.initialDay ?? _now);
    _month = DateTime(_selected.year, _selected.month);
    _settings.addListener(_onSettings);
    _subscriptions.addAll([
      NoteSavedEvents.stream.listen((_) => _load()),
      RefactoringEvents.stream.listen((_) => _load()),
      SyncEvents.stream.listen((_) => _load()),
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettings);
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  void _onSettings() {
    if (mounted) _load();
  }

  int get _firstWeekday =>
      MaterialLocalizations.of(context).firstDayOfWeekIndex;

  bool get _narrow =>
      MediaQuery.sizeOf(context).width < CalendarPage.narrowWidth;

  bool get _week => _narrow && _settings.weekView;

  /// The days on screen.
  List<DateTime> get _grid =>
      _week
          ? CalendarService.weekOf(_selected, _firstWeekday)
          : CalendarService.monthGrid(_month, _firstWeekday);

  Future<void> _load() async {
    final load = ++_loads;
    final grid = _grid;
    try {
      final db = await BlockDatabase.instance.database;
      final days = await CalendarService(
        db,
      ).load(grid.first, grid.last, dateKey: _settings.dateKey);
      if (!mounted || load != _loads) return;
      setState(() {
        _days = days;
        _loaded = true;
      });
    } catch (e) {
      debugPrint('The calendar could not be read: $e');
      if (mounted) setState(() => _loaded = true);
    }
  }

  void _go(int step) {
    setState(() {
      if (_week) {
        _selected = DateTime(
          _selected.year,
          _selected.month,
          _selected.day + 7 * step,
        );
        _month = DateTime(_selected.year, _selected.month);
      } else {
        _month = DateTime(_month.year, _month.month + step);
        // The chosen day follows into the month shown.
        final last = DateTime(_month.year, _month.month + 1, 0).day;
        _selected = DateTime(
          _month.year,
          _month.month,
          _selected.day.clamp(1, last),
        );
      }
    });
    _load();
  }

  void _today() {
    final today = _dayOf(_now);
    setState(() {
      _selected = today;
      _month = DateTime(today.year, today.month);
    });
    _load();
  }

  void _select(DateTime day) {
    final other = day.month != _month.month || day.year != _month.year;
    setState(() {
      _selected = day;
      if (other) _month = DateTime(day.year, day.month);
    });
    if (other) _load();
  }

  Future<void> _open(String noteId) async {
    await widget.onOpenNote(noteId);
    if (mounted) await _load();
  }

  /// Opens the daily note of [day]: made with the template if there is one,
  /// else a draft saved once something is written in it (#219).
  Future<void> _openDaily(DateTime day) => _making.run(() async {
    final locale = Localizations.localeOf(context).languageCode;
    final id = await DailyNoteService.instance.open(now: day, locale: locale);
    if (!mounted) return;
    await _open(id);
  });

  Future<void> _tick(CalendarTask task, bool done) async {
    await TaskService.instance.setDone(task.blockId, done);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final week = _week;
    final title =
        week
            ? _weekTitle(locale)
            : toBeginningOfSentenceCase(
              DateFormat.yMMMM(locale).format(_month),
              locale,
            );

    final grid = _grid;
    final calendar = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _weekdays(context, grid.take(7).toList()),
        _gridView(context, grid),
      ],
    );
    final detail = _DayDetail(
      day: _selected,
      data: _days[DailyNoteService.dayKey(_selected)],
      now: _now,
      onOpen: _open,
      onOpenDaily: () => _openDaily(_selected),
      onTick: _tick,
    );
    final side = MediaQuery.sizeOf(context).width >= CalendarPage.sideWidth;

    return Scaffold(
      appBar: AppBar(
        // The whole month or week stays readable on a phone: smaller rather
        // than cut.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(title, key: const ValueKey('calendar-title')),
        ),
        actions: [
          IconButton(
            key: const ValueKey('calendar-previous'),
            icon: const Icon(Icons.chevron_left),
            tooltip: week ? l10n.calendarPreviousWeek : l10n.calendarPrevious,
            onPressed: () => _go(-1),
          ),
          // On a phone, an icon: the title needs the room.
          if (_narrow)
            IconButton(
              key: const ValueKey('calendar-today'),
              icon: const Icon(Icons.today_outlined),
              tooltip: l10n.calendarToday,
              onPressed: _today,
            )
          else
            TextButton(
              key: const ValueKey('calendar-today'),
              onPressed: _today,
              child: Text(l10n.calendarToday),
            ),
          IconButton(
            key: const ValueKey('calendar-next'),
            icon: const Icon(Icons.chevron_right),
            tooltip: week ? l10n.calendarNextWeek : l10n.calendarNext,
            onPressed: () => _go(1),
          ),
          if (_narrow)
            IconButton(
              key: const ValueKey('calendar-week-toggle'),
              icon: Icon(
                week ? Icons.calendar_month_outlined : Icons.view_week_outlined,
              ),
              tooltip: week ? l10n.calendarMonthView : l10n.calendarWeekView,
              onPressed: () async {
                await _settings.setWeekView(!week);
              },
            ),
        ],
      ),
      body:
          !_loaded
              ? const Center(child: CircularProgressIndicator())
              : GestureDetector(
                // A swipe sideways goes to the month (or week) beside.
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v.abs() > 300) _go(v < 0 ? 1 : -1);
                },
                child:
                    side
                        ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(12),
                                child: calendar,
                              ),
                            ),
                            const VerticalDivider(width: 1),
                            SizedBox(
                              width: 380,
                              child: ListView(children: [detail]),
                            ),
                          ],
                        )
                        : ListView(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: calendar,
                            ),
                            const Divider(height: 24),
                            detail,
                          ],
                        ),
              ),
    );
  }

  String _weekTitle(String locale) {
    final days = CalendarService.weekOf(_selected, _firstWeekday);
    final first = days.first, last = days.last;
    final format = DateFormat.MMMd(locale);
    return '${format.format(first)} – ${format.format(last)} ${last.year}';
  }

  Widget _weekdays(BuildContext context, List<DateTime> week) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final format = _narrow ? DateFormat.E(locale) : DateFormat.EEEE(locale);
    return Row(
      children: [
        for (final day in week)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                format.format(day),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ),
      ],
    );
  }

  Widget _gridView(BuildContext context, List<DateTime> days) {
    final rows = <Widget>[];
    for (var i = 0; i < days.length; i += 7) {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final day in days.skip(i).take(7))
              Expanded(child: _cell(context, day)),
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _cell(BuildContext context, DateTime day) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final key = DailyNoteService.dayKey(day);
    final data = _days[key];
    final selected = day == _selected;
    final today = day == _dayOf(_now);
    final outside = !_week && day.month != _month.month;
    final roomy = !_narrow;
    final open = data?.openTasks ?? 0;
    final overdue = data?.hasOverdue(_now) ?? false;

    final number = Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration:
          today
              ? BoxDecoration(color: scheme.primary, shape: BoxShape.circle)
              : null,
      child: Text(
        '${day.day}',
        style: theme.textTheme.bodyMedium?.copyWith(
          color:
              today
                  ? scheme.onPrimary
                  : outside
                  ? scheme.outline
                  : null,
          fontWeight: today ? FontWeight.w700 : null,
        ),
      ),
    );

    final marks = Wrap(
      spacing: 3,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.center,
      children: [
        if (data?.dailyNoteId != null)
          Container(
            key: ValueKey('calendar-daily-$key'),
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
          ),
        if (open > 0)
          Tooltip(
            message: l10n.calendarTasksDue(open),
            child: Container(
              key: ValueKey('calendar-tasks-$key'),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color:
                    overdue ? scheme.errorContainer : scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$open',
                style: theme.textTheme.labelSmall?.copyWith(
                  color:
                      overdue
                          ? scheme.onErrorContainer
                          : scheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        if (!roomy && (data?.dated.isNotEmpty ?? false))
          Container(
            key: ValueKey('calendar-dated-$key'),
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: scheme.tertiary,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color:
            (data?.touched ?? false)
                ? scheme.surfaceContainerHigh
                : scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('calendar-day-$key'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _select(day),
          onDoubleTap:
              _narrow
                  ? null
                  : () {
                    _select(day);
                    _openDaily(day);
                  },
          child: SizedBox(
            height:
                _week
                    ? 76
                    : roomy
                    ? 92
                    : 58,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  number,
                  const SizedBox(height: 2),
                  marks,
                  if (roomy)
                    for (final note in (data?.dated ?? const []).take(2))
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          note.title.isEmpty ? l10n.untitled : note.title,
                          key: ValueKey('calendar-dated-$key-${note.id}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.tertiary,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the chosen day holds, under (or beside) the grid.
class _DayDetail extends StatelessWidget {
  const _DayDetail({
    required this.day,
    required this.data,
    required this.now,
    required this.onOpen,
    required this.onOpenDaily,
    required this.onTick,
  });

  final DateTime day;
  final CalendarDay? data;
  final DateTime now;
  final Future<void> Function(String noteId) onOpen;
  final VoidCallback onOpenDaily;
  final Future<void> Function(CalendarTask task, bool done) onTick;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final data = this.data;

    Widget section(String title, String key) => Padding(
      key: ValueKey('calendar-section-$key'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
      ),
    );

    Widget note(CalendarNote n, IconData icon) => ListTile(
      key: ValueKey('calendar-note-${n.id}'),
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(
        n.title.isEmpty ? l10n.untitled : n.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => onOpen(n.id),
    );

    final hasDaily = data?.dailyNoteId != null;
    return Column(
      key: const ValueKey('calendar-detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            toBeginningOfSentenceCase(
              DateFormat.yMMMMEEEEd(locale).format(day),
              locale,
            ),
            key: const ValueKey('calendar-detail-title'),
            style: theme.textTheme.titleMedium,
          ),
        ),
        ListTile(
          key: const ValueKey('calendar-daily-note'),
          leading: Icon(
            hasDaily ? Icons.today : Icons.edit_calendar_outlined,
            color: scheme.primary,
          ),
          title: Text(
            hasDaily ? l10n.calendarDailyNote : l10n.calendarWriteDaily,
          ),
          onTap: onOpenDaily,
        ),
        if (data != null && data.tasks.isNotEmpty) ...[
          section(l10n.calendarTasks, 'tasks'),
          for (final task in data.tasks) _task(context, task),
        ],
        if (data != null && data.dated.isNotEmpty) ...[
          section(l10n.calendarDated, 'dated'),
          for (final n in data.dated) note(n, Icons.event_outlined),
        ],
        if (data != null && data.created.isNotEmpty) ...[
          section(l10n.calendarCreated, 'created'),
          for (final n in data.created) note(n, Icons.note_add_outlined),
        ],
        if (data != null && data.modified.isNotEmpty) ...[
          section(l10n.calendarModified, 'modified'),
          for (final n in data.modified) note(n, Icons.edit_note),
        ],
        if (data == null ||
            (data.tasks.isEmpty && data.dated.isEmpty && !data.touched))
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l10n.calendarNothing,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _task(BuildContext context, CalendarTask task) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final overdue = task.isOverdue(now);
    final noteTitle = task.noteTitle.isEmpty ? l10n.untitled : task.noteTitle;
    return ListTile(
      key: ValueKey('calendar-task-${task.blockId}'),
      dense: true,
      leading: Checkbox(
        key: ValueKey('calendar-task-check-${task.blockId}'),
        value: task.done,
        onChanged: (v) => onTick(task, v ?? false),
      ),
      title: Text(
        task.label.isEmpty ? '…' : task.label,
        style:
            task.done
                ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: scheme.outline,
                )
                : null,
      ),
      subtitle: Text(
        [
          if (task.due.hasTime) DateFormat.Hm(locale).format(task.due.date),
          if (overdue) l10n.tasksOverdue,
          noteTitle,
        ].join(' · '),
        style: TextStyle(color: overdue ? scheme.error : null),
      ),
      onTap: () => onOpen(task.noteId),
    );
  }
}

/// The calendar's settings (FR-8.7): shown or not, and the property that
/// dates a note. Opened from the settings menu.
class CalendarSettingsDialog extends StatefulWidget {
  const CalendarSettingsDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const CalendarSettingsDialog(),
  );

  @override
  State<CalendarSettingsDialog> createState() => _CalendarSettingsDialogState();
}

class _CalendarSettingsDialogState extends State<CalendarSettingsDialog> {
  final _settings = CalendarSettings.instance;
  late final _key = TextEditingController(text: _settings.dateKey);
  var _invalid = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    final text = _key.text.trim();
    if (text.isNotEmpty && !CalendarSettings.validKey(text)) {
      setState(() => _invalid = true);
      return;
    }
    await _settings.setDateKey(text);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l10n.calendarTitle),
      content: ListenableBuilder(
        listenable: _settings,
        builder:
            (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  key: const ValueKey('calendar-enabled'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.calendarShow),
                  subtitle: Text(l10n.calendarShowHint),
                  value: _settings.enabled,
                  onChanged: _settings.setEnabled,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('calendar-date-key'),
                  controller: _key,
                  enabled: _settings.enabled,
                  decoration: InputDecoration(
                    labelText: l10n.calendarDateKey,
                    hintText: CalendarSettings.defaultDateKey,
                    errorText: _invalid ? l10n.calendarDateKeyInvalid : null,
                  ),
                  // The hint below names the key typed.
                  onChanged: (_) => setState(() => _invalid = false),
                  onSubmitted: (_) => _close(),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.calendarDateKeyHint(
                    _key.text.trim().isEmpty
                        ? CalendarSettings.defaultDateKey
                        : _key.text.trim(),
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('calendar-settings-done'),
          onPressed: _close,
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  }
}
