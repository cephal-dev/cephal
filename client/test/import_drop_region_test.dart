import 'package:Cephal/components/breadcrumb.dart';
import 'package:Cephal/components/import_drop_region.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget box(String? id, double w, double h, {Widget? child, Key? key}) =>
    ImportDropRegion(
      key: key,
      folderId: id,
      child: SizedBox(width: w, height: h, child: child),
    );

Widget app(Widget body) => MaterialApp(
  home: Scaffold(body: Align(alignment: Alignment.topLeft, child: body)),
);

void main() {
  final registry = ImportDropRegistry.instance;

  testWidgets('the smallest region under the pointer wins', (tester) async {
    await tester.pumpWidget(
      app(
        box(
          'outer',
          300,
          300,
          child: Align(
            alignment: Alignment.topLeft,
            child: box('inner', 100, 50),
          ),
        ),
      ),
    );
    // The scaffold body starts under the app bar.
    final origin = tester.getTopLeft(find.byType(SizedBox).first);

    expect(registry.resolve(origin + const Offset(10, 10)), (
      found: true,
      folderId: 'inner',
    ));
    expect(registry.resolve(origin + const Offset(200, 200)), (
      found: true,
      folderId: 'outer',
    ));
    expect(registry.resolve(origin + const Offset(400, 400)).found, false);
  });

  testWidgets('the root is a region with no folder id', (tester) async {
    await tester.pumpWidget(app(box(null, 100, 40)));
    final at = tester.getCenter(find.byType(SizedBox).first);
    expect(registry.resolve(at), (found: true, folderId: null));
  });

  testWidgets('the region under the pointer is lit up, then cleared', (
    tester,
  ) async {
    await tester.pumpWidget(app(box('a', 100, 40)));
    final at = tester.getCenter(find.byType(SizedBox).first);

    registry.hover(at);
    await tester.pump();
    expect(registry.hovered.value?.widget.folderId, 'a');
    expect(
      tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .any((d) => (d.decoration as BoxDecoration).border != null),
      true,
    );

    registry.hover(null);
    await tester.pump();
    expect(registry.hovered.value, isNull);
  });

  testWidgets('regions leave the registry when their widget goes', (
    tester,
  ) async {
    await tester.pumpWidget(app(box('a', 100, 40)));
    expect(registry.regionCount, 1);
    registry.hover(tester.getCenter(find.byType(SizedBox).first));

    await tester.pumpWidget(app(const SizedBox()));
    expect(registry.regionCount, 0);
    expect(registry.hovered.value, isNull);
  });

  testWidgets(
    'a tile half scrolled away does not claim what is outside the list',
    (tester) async {
      // A 100-high list holding a 300-high folder: below the list there is
      // another widget; a drop there is not on the folder.
      await tester.pumpWidget(
        app(
          Column(
            children: [
              SizedBox(
                height: 100,
                width: 200,
                child: ListView(children: [box('tall', 200, 300)]),
              ),
              const SizedBox(key: Key('below'), height: 100, width: 200),
            ],
          ),
        ),
      );
      final below = tester.getCenter(find.byKey(const Key('below')));
      final inside =
          tester.getTopLeft(find.byType(ListView)) + const Offset(10, 10);

      expect(registry.resolve(below).found, false);
      expect(registry.resolve(inside), (found: true, folderId: 'tall'));
    },
  );

  testWidgets(
    'breadcrumb items stand for their folder; the last one does not',
    (tester) async {
      await tester.pumpWidget(
        app(
          Breadcrumb(
            items: const ['Notes', 'Work', 'Projects'],
            onTap: (_) {},
            folderIdAt:
                (i) => i == 0 ? null : ['work-id', 'projects-id'][i - 1],
          ),
        ),
      );

      expect(registry.regionCount, 2);
      expect(registry.resolve(tester.getCenter(find.text('Notes'))), (
        found: true,
        folderId: null,
      ));
      expect(registry.resolve(tester.getCenter(find.text('Work'))), (
        found: true,
        folderId: 'work-id',
      ));
      // The folder being shown is the default target: no region of its own.
      expect(
        registry.resolve(tester.getCenter(find.text('Projects'))).found,
        false,
      );
    },
  );
}
