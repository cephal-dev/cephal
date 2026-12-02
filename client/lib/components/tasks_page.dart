import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/navigation_service.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:Cephal/services/task_service.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

/// The open to-do items of every note, grouped by note (FR-3.21).
class TasksPage extends StatefulWidget {
  /// Passed down explicitly: the providers live under `home:`, so a pushed
  /// route cannot look them up.
  final NavigationService navigationService;

  const TasksPage({super.key, required this.navigationService});

  static Future<void> open(
    BuildContext context,
    NavigationService navigationService,
  ) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TasksPage(navigationService: navigationService),
    ),
  );

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  List<TaskGroup>? _groups;
  List<String> _tags = const [];
  bool _showDone = false;
  String? _tag;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = TaskService.instance;
    final tags = await service.tags(includeDone: _showDone);
    // A tag that no task carries any more is dropped from the filter.
    final tag = _tag != null && tags.contains(_tag) ? _tag : null;
    final groups = await service.load(includeDone: _showDone, tag: tag);
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _tags = tags;
      _tag = tag;
    });
  }

  Future<void> _toggle(TaskEntry task) async {
    await TaskService.instance.setDone(task.blockId, !task.done);
    await _load();
  }

  Future<void> _open(TaskEntry task) async {
    await widget.navigationService.openNoteById(context, task.noteId);
    // The note may have been edited: its tasks too.
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tasksTitle),
        actions: [
          if (TaskReminders.current != null)
            ListenableBuilder(
              listenable: TaskReminders.current!,
              builder: (context, _) {
                final reminders = TaskReminders.current!;
                return IconButton(
                  key: const ValueKey('tasks-reminders'),
                  tooltip: l10n.remindersSwitch,
                  icon: Icon(
                    reminders.enabled
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                  ),
                  onPressed: () => reminders.setEnabled(!reminders.enabled),
                );
              },
            ),
        ],
      ),
      body:
          groups == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                children: [
                  SwitchListTile(
                    key: const ValueKey('tasks-show-done'),
                    dense: true,
                    title: Text(l10n.tasksShowDone),
                    value: _showDone,
                    onChanged: (v) {
                      setState(() => _showDone = v);
                      _load();
                    },
                  ),
                  if (TaskReminders.current != null)
                    ListenableBuilder(
                      listenable: TaskReminders.current!,
                      builder:
                          (context, _) =>
                              TaskReminders.current!.permissionDenied
                                  ? ListTile(
                                    key: const ValueKey(
                                      'tasks-reminders-denied',
                                    ),
                                    dense: true,
                                    leading: const Icon(
                                      Icons.notifications_off_outlined,
                                    ),
                                    title: Text(l10n.remindersDenied),
                                    onTap: TaskReminders.current!.askAgain,
                                  )
                                  : const SizedBox.shrink(),
                    ),
                  if (_tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Text(l10n.tasksTagFilter),
                          const SizedBox(width: 12),
                          DropdownButton<String?>(
                            key: const ValueKey('tasks-tag-filter'),
                            value: _tag,
                            items: [
                              DropdownMenuItem(
                                value: null,
                                child: Text(l10n.tasksAllTags),
                              ),
                              for (final t in _tags)
                                DropdownMenuItem(value: t, child: Text('#$t')),
                            ],
                            onChanged: (t) {
                              setState(() => _tag = t);
                              _load();
                            },
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child:
                        groups.isEmpty
                            ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.checklist, size: 48),
                                    const SizedBox(height: 12),
                                    Text(
                                      l10n.tasksEmpty,
                                      style:
                                          Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      l10n.tasksEmptyHint,
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            )
                            : ListView(
                              children: [
                                for (final group in groups) ..._group(group),
                              ],
                            ),
                  ),
                ],
              ),
    );
  }

  List<Widget> _group(TaskGroup group) {
    final l10n = AppLocalizations.of(context);
    return [
      Padding(
        key: ValueKey('tasks-group-${group.noteId}'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                group.noteTitle.isEmpty ? l10n.untitled : group.noteTitle,
                style: Theme.of(context).textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              l10n.tasksCount(group.tasks.length),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      for (final task in group.tasks) _row(task),
    ];
  }

  Widget _row(TaskEntry task) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final due = task.due;
    final overdue = due != null && !task.done && due.isOverdue();
    final locale = Localizations.localeOf(context).toString();
    String when(TaskDue d) {
      final day = DateFormat.MMMd(locale).format(d.date);
      return d.hasTime ? '$day ${DateFormat.Hm(locale).format(d.date)}' : day;
    }

    return ListTile(
      key: ValueKey('task-${task.blockId}'),
      dense: true,
      // A sub-task is shown under its parent task (FR-3.28).
      contentPadding: EdgeInsetsDirectional.only(
        start: 16 + 24.0 * task.depth.clamp(0, 6),
        end: 16,
      ),
      leading: Checkbox(
        key: ValueKey('task-check-${task.blockId}'),
        value: task.done,
        onChanged: (_) => _toggle(task),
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
      subtitle:
          due == null
              ? null
              : Text(
                overdue ? '${when(due)} · ${l10n.tasksOverdue}' : when(due),
                key: ValueKey('task-due-${task.blockId}'),
                style: TextStyle(color: overdue ? scheme.error : null),
              ),
      onTap: () => _open(task),
    );
  }
}
