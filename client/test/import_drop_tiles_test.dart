import 'package:Cephal/components/block_list_view.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/home_state_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

BlockNode node(String id, BlockType type, String title) {
  final n = BlockNode.paragraphFromScratch(0);
  return BlockNode(
    id: id,
    parentId: null,
    type: type,
    order: 0,
    blockContent: n.blockContent..content = title,
    children: [],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: BlockDatabase.onCreate,
      ),
    );
    BlockDatabase.useDatabaseForTesting(db);
  });

  tearDown(() async {
    BlockDatabase.useDatabaseForTesting(null);
    await db.close();
  });

  for (final grid in [true, false]) {
    testWidgets(
      'folders are drop places and notes are not (${grid ? 'grid' : 'list'})',
      (tester) async {
        final manager = HomeStateManager();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: manager,
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: BlockListView(
                  nodes: [
                    node('f-work', BlockType.folder, 'Work'),
                    node('n-1', BlockType.note, 'A note'),
                    node('f-home', BlockType.folder, 'Home'),
                  ],
                  isGridView: grid,
                  onDelete: (_) async {},
                  onTap: (_, __, {node}) async {},
                  onDroppedOntoFolder: (_, __) async {},
                  onDroppedToRoot: (_) async {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final registry = ImportDropRegistry.instance;
        expect(registry.regionCount, 2);
        expect(registry.resolve(tester.getCenter(find.text('Work'))), (
          found: true,
          folderId: 'f-work',
        ));
        expect(registry.resolve(tester.getCenter(find.text('Home'))), (
          found: true,
          folderId: 'f-home',
        ));
        expect(
          registry.resolve(tester.getCenter(find.text('A note'))).found,
          false,
        );
      },
    );
  }
}
