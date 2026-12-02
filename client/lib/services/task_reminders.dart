import 'dart:async';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:Cephal/utils/task_due.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A notification to show at a given time (FR-3.22).
class Reminder {
  const Reminder({
    required this.id,
    required this.blockId,
    required this.noteId,
    required this.at,
    required this.title,
    required this.body,
  });

  /// The id the system knows the notification by (stable for a block).
  final int id;
  final String blockId;
  final String noteId;
  final DateTime at;

  /// The task, and the note it is in.
  final String title;
  final String body;
}

/// Where reminders are shown: the system's notifications. Split out so the
/// planning is tested without a device.
abstract class ReminderBackend {
  /// Prepares the platform. [onTap] receives the id of the note of the
  /// notification the user tapped.
  Future<void> init(void Function(String noteId) onTap);

  /// The note of the notification that launched the app, if one did.
  Future<String?> launchNoteId();

  /// Asks the system for the right to notify. False when refused.
  Future<bool> requestPermission();

  /// Makes [reminders] the only pending ones: everything scheduled before is
  /// cancelled.
  Future<void> replaceAll(List<Reminder> reminders);
}

/// Local notifications for the due dates of to-do items (FR-3.22).
///
/// Every unchecked to-do item with a due date in the future gets one
/// notification, at its time, or at [defaultHour] o'clock when the date has no
/// time. The whole set is planned again from the database whenever something
/// that can change it happens (a note saved, an item ticked, a note deleted or
/// restored...), so a reminder is cancelled when its item is checked, deleted
/// or loses its date without any bookkeeping.
///
/// Reminders are not synchronised: each device plans its own.
class TaskReminders with ChangeNotifier {
  TaskReminders({
    required ReminderBackend backend,
    required Locale Function() locale,
    DateTime Function()? clock,
    Duration debounce = const Duration(seconds: 2),
  }) : _backend = backend,
       _locale = locale,
       _clock = clock ?? DateTime.now,
       _debounceDelay = debounce;

  /// The service of the running app, for the places that change tasks. Null in
  /// tests and before start-up: a request then does nothing.
  static TaskReminders? current;

  /// Tells the running service that tasks may have changed. Cheap: planning
  /// waits a moment and runs once however many calls came in.
  static void requestResync() => current?._requestResync();

  static const _enabledKey = 'reminders.enabled';
  static const _askedKey = 'reminders.asked';

  /// How many reminders are kept scheduled (iOS allows 64 pending).
  static const maxReminders = 60;

  /// The hour a date without a time is reminded at.
  static const defaultHour = 9;

  static const refreshEvery = Duration(hours: 6);

  final ReminderBackend _backend;
  final Locale Function() _locale;
  final DateTime Function() _clock;
  final Duration _debounceDelay;
  SharedPreferences? _prefs;
  Timer? _debounce;
  Timer? _periodic;

  bool _enabled = true;
  bool _asked = false;
  bool _denied = false;
  int _scheduled = 0;
  String? _pendingOpen;
  void Function(String noteId)? _onOpenNote;

  /// On by default: a due date without its reminder would be a trap.
  bool get enabled => _enabled;

  /// The system refused the notifications: the switch is on but nothing comes.
  bool get permissionDenied => _denied;

  /// How many reminders are scheduled now.
  int get scheduledCount => _scheduled;

  /// Opens a note when its notification is tapped. Set by the home screen.
  set onOpenNote(void Function(String noteId)? callback) {
    _onOpenNote = callback;
    final pending = _pendingOpen;
    if (callback != null && pending != null) {
      _pendingOpen = null;
      callback(pending);
    }
  }

  // ---------------------------------------------------------------------------
  // Life of the service
  // ---------------------------------------------------------------------------

  /// Reads the settings and prepares the platform; call once at start-up.
  Future<void> load() async {
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? true;
      _asked = prefs.getBool(_askedKey) ?? false;
    } catch (e) {
      debugPrint('Could not read the reminder settings: $e');
    }
    try {
      await _backend.init(_opened);
      final launch = await _backend.launchNoteId();
      if (launch != null) _opened(launch);
    } catch (e) {
      debugPrint('Notifications are not available: $e');
    }
    notifyListeners();
  }

  /// Plans now, then every [refreshEvery] (a reminder passed meanwhile must
  /// not be shown late by a stale plan, and the window of 60 moves on).
  void start() {
    _periodic?.cancel();
    _periodic = Timer.periodic(refreshEvery, (_) => resync());
    resync();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _periodic?.cancel();
    super.dispose();
  }

  void _opened(String noteId) {
    final open = _onOpenNote;
    if (open == null) {
      _pendingOpen = noteId;
    } else {
      open(noteId);
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      await (_prefs ??= await SharedPreferences.getInstance()).setBool(
        _enabledKey,
        value,
      );
    } catch (e) {
      debugPrint('Could not save the reminder setting: $e');
    }
    notifyListeners();
    await resync();
  }

  // ---------------------------------------------------------------------------
  // Planning
  // ---------------------------------------------------------------------------

  void _requestResync() {
    _debounce?.cancel();
    _debounce = Timer(_debounceDelay, resync);
  }

  /// What to remind of, soonest first: unchecked to-do items whose reminder
  /// time is still ahead, at most [maxReminders].
  Future<List<Reminder>> plan() async {
    final db = await BlockDatabase.instance.database;
    final now = _clock();
    final l10n = lookupAppLocalizations(_locale());
    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE ${TemplateService.templateTreeSql},
      ${NoteTreeSql.blockNoteWhere("b.type = ? AND EXISTS (SELECT 1 FROM block_content c WHERE c.block_id = b.id AND c.content LIKE '%@%')")}
      SELECT b.id AS id, bc.content AS text, bn.note_id AS note_id,
             nbc.content AS note_title
      FROM block_note bn
      CROSS JOIN block b ON b.id = bn.block_id
      JOIN block_content bc ON bc.block_id = b.id
      LEFT JOIN block_content nbc ON nbc.block_id = bn.note_id
      WHERE bn.note_id NOT IN (SELECT id FROM template_tree)
    ''',
      [BlockType.todoItem.name],
    );
    final found = <Reminder>[];
    for (final r in rows) {
      final text = (r['text'] as String?) ?? '';
      final due = TaskDue.parse(text);
      if (due == null) continue;
      final at = due.reminderAt(defaultHour: defaultHour);
      if (!at.isAfter(now)) continue;
      final label = TaskDue.withDue(text, null).trim();
      final note = ((r['note_title'] as String?) ?? '').trim();
      found.add(
        Reminder(
          id: notificationId(r['id'] as String),
          blockId: r['id'] as String,
          noteId: r['note_id'] as String,
          at: at,
          title: label.isEmpty ? l10n.reminderTitle : label,
          body:
              note.isEmpty
                  ? l10n.reminderTitle
                  : '${l10n.reminderTitle} · $note',
        ),
      );
    }
    found.sort((a, b) => a.at.compareTo(b.at));
    return _distinctIds(found.take(maxReminders).toList());
  }

  /// A positive 31-bit id from a block id (FNV-1a), the range the platforms
  /// accept.
  static int notificationId(String blockId) {
    var h = 0x811c9dc5;
    for (final unit in blockId.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h & 0x7FFFFFFF;
  }

  /// Two blocks that hash alike must not share a notification.
  List<Reminder> _distinctIds(List<Reminder> list) {
    final used = <int>{};
    return [
      for (final r in list)
        () {
          var id = r.id;
          while (!used.add(id)) {
            id = (id + 1) & 0x7FFFFFFF;
          }
          return id == r.id
              ? r
              : Reminder(
                id: id,
                blockId: r.blockId,
                noteId: r.noteId,
                at: r.at,
                title: r.title,
                body: r.body,
              );
        }(),
    ];
  }

  /// Plans again and hands the result to the platform. The system is asked for
  /// the right to notify the first time there is something to remind of.
  Future<void> resync() async {
    try {
      final reminders = _enabled ? await plan() : const <Reminder>[];
      if (reminders.isNotEmpty && !_asked) {
        _asked = true;
        await _save(_askedKey, true);
        _denied = !await _backend.requestPermission();
      }
      if (reminders.isNotEmpty && _denied) {
        // Refused: ask again only when the user turns the switch on again.
        await _backend.replaceAll(const []);
        _scheduled = 0;
      } else {
        await _backend.replaceAll(reminders);
        _scheduled = reminders.length;
      }
    } catch (e) {
      debugPrint('Planning the reminders failed: $e');
    }
    notifyListeners();
  }

  /// Asks the system again (the user may have changed its settings).
  Future<void> askAgain() async {
    _denied = !await _backend.requestPermission();
    notifyListeners();
    await resync();
  }

  Future<void> _save(String key, bool value) async {
    try {
      await (_prefs ??= await SharedPreferences.getInstance()).setBool(
        key,
        value,
      );
    } catch (e) {
      debugPrint('Could not save the reminder setting: $e');
    }
  }
}
