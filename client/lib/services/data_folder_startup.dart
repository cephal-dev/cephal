import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/data_folder_screens.dart';
import 'package:Cephal/services/data_folder.dart';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Brings the settings of versions up to 0.4 (`shared_preferences.json` under
/// the old application id `io.tilmant.cephal`) to the folder of the current
/// id, on Linux, when the current one has none. Call before anything reads a
/// setting. The old file is left as it was.
Future<void> carryOverLinuxSettings() async {
  if (!Platform.isLinux) return;
  try {
    final home = Platform.environment['HOME'];
    if (home == null) return;
    final old = File(
      p.join(
        p.dirname(
          DataFolder.linuxLegacyDataDir(
            xdgDataHome: Platform.environment['XDG_DATA_HOME'],
            home: home,
          ),
        ),
        _settingsFile,
      ),
    );
    final current = File(
      p.join((await getApplicationSupportDirectory()).path, _settingsFile),
    );
    if (p.equals(old.path, current.path)) return;
    if (await current.exists() || !await old.exists()) return;
    await current.parent.create(recursive: true);
    await old.copy(current.path);
  } catch (e) {
    debugPrint('The settings of the old application id were not copied: $e');
  }
}

const _settingsFile = 'shared_preferences.json';

/// Points `getDatabasesPath` at the fixed data folder of the desktop app
/// (FR-11.12), moving older data there first. Call once at startup, after the
/// FFI factory is set and before anything opens a file next to the database.
Future<void> useFixedDataFolder(Locale? locale) async {
  String folder;
  String? failure;
  try {
    final home =
        Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    final xdgDataHome = Platform.environment['XDG_DATA_HOME'];
    final linux = Platform.isLinux && home != null;
    final data = DataFolder(
      supportDir:
          linux
              ? DataFolder.linuxSupportDir(xdgDataHome: xdgDataHome, home: home)
              : (await getApplicationSupportDirectory()).path,
      legacyFolders: [
        if (linux)
          DataFolder.linuxLegacyDataDir(xdgDataHome: xdgDataHome, home: home),
        ...DataFolder.legacyLocations(
          currentDirectory: Directory.current.path,
          executable: Platform.resolvedExecutable,
          home: home,
        ),
      ],
    );
    final location = await data.resolve((candidates) {
      final chosen = Completer<DataCandidate>();
      runApp(
        DataFolderApp(
          locale: locale,
          home: DataChoicePage(
            folder: data.path,
            candidates: candidates,
            onChosen: (c) {
              if (!chosen.isCompleted) chosen.complete(c);
            },
          ),
        ),
      );
      return chosen.future;
    });
    folder = location.path;
    failure = location.failure;
  } catch (e) {
    debugPrint('The data folder could not be set up: $e');
    folder = await getDatabasesPath();
    failure = '$e';
  }
  if (failure != null) {
    final read = Completer<void>();
    runApp(
      DataFolderApp(
        locale: locale,
        home: DataMoveFailedPage(
          folder: folder,
          detail: failure,
          onContinue: () {
            if (!read.isCompleted) read.complete();
          },
        ),
      ),
    );
    await read.future;
  }
  await databaseFactory.setDatabasesPath(folder);
}
