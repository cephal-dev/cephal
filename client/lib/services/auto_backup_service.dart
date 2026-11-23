import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/backup_service.dart';
import 'package:Cephal/utils/one_at_a_time.dart';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// The daily backup (FR-11.8): once a day, a full backup (FR-11.4) is written
/// to a folder, and only the latest few are kept.
///
/// It runs when the app is open: shortly after it starts, and then every hour,
/// so a day missed with the app closed is caught up at the next opening and an
/// app left open past midnight still gets its backup. Nothing is written
/// twice in a day. A backup is written to a `.partial` file and renamed once
/// it is complete, and older ones are deleted only after that, so the last
/// good backup is never lost to a failed one.
class AutoBackupService with ChangeNotifier {
  AutoBackupService({
    Future<BackupSummary> Function(String path)? create,
    required this.defaultFolder,
    DateTime Function()? clock,
  }) : _create = create ?? BackupService.forApp().create,
       _clock = clock ?? DateTime.now;

  /// The service on the real app folder: backups go to `backups/` next to the
  /// database until the user chooses another folder.
  factory AutoBackupService.forApp() {
    final service = BackupService.forApp();
    return AutoBackupService(
      create: service.create,
      defaultFolder: p.join(service.baseDir, 'backups'),
    );
  }

  static const _enabledKey = 'autoBackup.enabled';
  static const _folderKey = 'autoBackup.folder';
  static const _keepKey = 'autoBackup.keep';
  static const _lastKey = 'autoBackup.lastSuccess';
  static const _errorKey = 'autoBackup.lastError';

  /// How many backups can be kept (the setting offers these).
  static const keepOptions = [3, 7, 14, 30];
  static const defaultKeep = 7;

  /// How often the app checks whether today's backup has been made.
  static const checkEvery = Duration(hours: 1);

  /// Backups of one day are named `cephal-backup-2026-11-23.zip`.
  static final _namePattern = RegExp(r'^cephal-backup-\d{4}-\d{2}-\d{2}\.zip$');

  /// Where backups go when the user has not chosen a folder.
  final String defaultFolder;

  final Future<BackupSummary> Function(String path) _create;
  final DateTime Function() _clock;
  final OneAtATime _guard = OneAtATime();
  SharedPreferences? _prefs;
  Timer? _timer;

  bool _enabled = true;
  String? _folder;
  int _keep = defaultKeep;
  DateTime? _lastSuccess;
  String? _lastError;

  /// On by default: a backup nobody has to remember to make.
  bool get enabled => _enabled;

  /// The folder the user chose, or null for [defaultFolder].
  String? get folder => _folder;
  String get effectiveFolder => _folder ?? defaultFolder;
  int get keep => _keep;
  DateTime? get lastSuccess => _lastSuccess;

  /// Why the last run failed, or null when it did not (or was dismissed).
  String? get lastError => _lastError;
  bool get running => _guard.isBusy;

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  /// Reads the saved settings; call once before [start].
  Future<void> load() async {
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_enabledKey) ?? true;
      _folder = prefs.getString(_folderKey);
      final keep = prefs.getInt(_keepKey);
      _keep = keep != null && keep >= 1 ? keep : defaultKeep;
      final last = prefs.getInt(_lastKey);
      _lastSuccess =
          last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
      _lastError = prefs.getString(_errorKey);
    } catch (e) {
      debugPrint('Could not read the backup settings: $e');
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    await _save((p) => p.setBool(_enabledKey, value));
    notifyListeners();
  }

  /// Sets the folder (null for the default one) after checking that a file can
  /// be written there. Returns false, changing nothing, when it cannot.
  Future<bool> setFolder(String? path) async {
    if (path != null && !await _canWriteIn(path)) return false;
    _folder = path;
    await _save(
      (p) =>
          path == null ? p.remove(_folderKey) : p.setString(_folderKey, path),
    );
    notifyListeners();
    return true;
  }

  Future<void> setKeep(int count) async {
    _keep = count < 1 ? 1 : count;
    await _save((p) => p.setInt(_keepKey, _keep));
    notifyListeners();
  }

  /// Hides the failure notice (the next failure shows a new one).
  Future<void> dismissError() async {
    _lastError = null;
    await _save((p) => p.remove(_errorKey));
    notifyListeners();
  }

  Future<void> _save(Future<void> Function(SharedPreferences) write) async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await write(prefs);
    } catch (e) {
      debugPrint('Could not save the backup settings: $e');
    }
  }

  Future<bool> _canWriteIn(String path) async {
    try {
      final dir = await Directory(path).create(recursive: true);
      final probe = File(p.join(dir.path, '.cephal-write-test'));
      await probe.writeAsString('ok');
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Running
  // ---------------------------------------------------------------------------

  /// Checks after [firstDelay] (so the app starts fast, FR-15.6) and then every
  /// [checkEvery]. Call once.
  void start({Duration firstDelay = const Duration(seconds: 15)}) {
    _timer?.cancel();
    _timer = Timer(firstDelay, () {
      runIfDue();
      _timer = Timer.periodic(checkEvery, (_) => runIfDue());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// True when no backup has been made today (local date).
  bool isDue([DateTime? now]) {
    if (!_enabled) return false;
    final last = _lastSuccess;
    if (last == null) return true;
    final today = now ?? _clock();
    return !(last.year == today.year &&
        last.month == today.month &&
        last.day == today.day);
  }

  /// Makes today's backup if it is due. Returns whether one was written.
  Future<bool> runIfDue() async {
    if (!isDue()) return false;
    return runNow();
  }

  /// Makes a backup now, whatever the day. Returns whether it succeeded; the
  /// reason of a failure is in [lastError]. A run already going on is not
  /// doubled (returns false).
  Future<bool> runNow() async {
    var ok = false;
    final ran = await _guard.run(() async {
      notifyListeners();
      try {
        await _write();
        _lastSuccess = _clock();
        _lastError = null;
        await _save((p) async {
          await p.setInt(_lastKey, _lastSuccess!.millisecondsSinceEpoch);
          await p.remove(_errorKey);
        });
        ok = true;
      } catch (e) {
        debugPrint('Automatic backup failed: $e');
        _lastError = _describe(e);
        await _save((p) => p.setString(_errorKey, _lastError!));
      }
    });
    notifyListeners();
    return ran && ok;
  }

  Future<void> _write() async {
    final dir = await Directory(effectiveFolder).create(recursive: true);
    // Debris of a run that was interrupted.
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.partial')) {
        await entity.delete();
      }
    }

    final name = BackupService.suggestedFileName(_clock());
    final finalPath = p.join(dir.path, name);
    final partial = '$finalPath.partial';
    try {
      await _create(partial);
      // The rename is what makes it a backup: before it, nothing was touched.
      await File(partial).rename(finalPath);
    } finally {
      final left = File(partial);
      if (await left.exists()) await left.delete();
    }
    await _prune(dir);
  }

  /// Deletes the oldest backups beyond [keep]. Only runs after a backup was
  /// written, so there are always [keep] good ones (or all there are).
  Future<void> _prune(Directory dir) async {
    final names = <String>[
      await for (final e in dir.list())
        if (e is File && _namePattern.hasMatch(p.basename(e.path)))
          p.basename(e.path),
    ]..sort();
    // The date is in the name, so the names sort from oldest to newest.
    for (final old in names.reversed.skip(_keep)) {
      try {
        await File(p.join(dir.path, old)).delete();
      } catch (e) {
        debugPrint('Could not delete the old backup $old: $e');
      }
    }
  }

  String _describe(Object e) {
    final text =
        e is FileSystemException ? (e.osError?.message ?? e.message) : '$e';
    return text.length > 200 ? '${text.substring(0, 200)}…' : text;
  }
}
