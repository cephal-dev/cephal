import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/data_folder_screens.dart';
import 'package:Cephal/services/data_folder.dart';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Points `getDatabasesPath` at the fixed data folder of the desktop app
/// (FR-11.12), moving older data there first. Call once at startup, after the
/// FFI factory is set and before anything opens a file next to the database.
Future<void> useFixedDataFolder(Locale? locale) async {
  String folder;
  String? failure;
  try {
    final data = DataFolder(
      supportDir: (await getApplicationSupportDirectory()).path,
      legacyFolders: DataFolder.legacyLocations(
        currentDirectory: Directory.current.path,
        executable: Platform.resolvedExecutable,
        home: Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'],
      ),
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
