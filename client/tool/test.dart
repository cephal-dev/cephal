// Runs the tests, much faster than `flutter test` does.
//
//   dart tool/test.dart                 every test
//   dart tool/test.dart --name calendar any option of `flutter test`
//
// `flutter test` compiles each file on its own, one after the other: with
// more than a hundred files, that is half of the time. This writes a few
// files that call the `main` of all the others (test/.lots/, deleted at the
// end) and runs those. One file alone: `flutter test test/calendar_test.dart`.
//
// The files of a lot share one process: a test that fails here and not alone
// found something an earlier file left behind (a singleton, a static).

import 'dart:io';
import 'dart:math';

const _lots = 'test/.lots';

/// Uses Flutter's test binding, which replaces the clock and the network.
final _widgets = RegExp('testWidgets|TestWidgetsFlutterBinding');

Future<void> main(List<String> args) async {
  final files = [
    for (final f in Directory('test').listSync(recursive: true))
      if (f is File && f.path.endsWith('_test.dart'))
        f.path.replaceAll(r'\', '/'),
  ]..removeWhere(
    // Load tests: run on their own, with their data.
    (path) => path.startsWith('test/benchmark/') || path.startsWith(_lots),
  );
  final sources = {for (final f in files) f: File(f).readAsStringSync()};

  final plain = files.where((f) => !_widgets.hasMatch(sources[f]!)).toList();
  // About how long a file takes: its tests, and the waits in them.
  int weight(String f) =>
      2 * 'testWidgets('.allMatches(sources[f]!).length +
      RegExp('settle|pump').allMatches(sources[f]!).length;
  final widgets = [
    for (final f in files)
      if (!plain.contains(f)) f,
  ]..sort((a, b) {
    final byWeight = weight(b) - weight(a);
    return byWeight != 0 ? byWeight : a.compareTo(b);
  });
  // The longest first, each to the lightest lot: lots that last about as long.
  final lots = List.generate(
    max(2, Platform.numberOfProcessors),
    (_) => (files: <String>[], weight: [0]),
  );
  for (final f in widgets) {
    final lightest = lots.reduce((a, b) => b.weight[0] < a.weight[0] ? b : a);
    lightest.files.add(f);
    lightest.weight[0] += weight(f);
  }

  final dir = Directory(_lots);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync();
  try {
    _write('$_lots/plain_test.dart', plain..sort());
    for (var i = 0; i < lots.length; i++) {
      _write('$_lots/widgets_${i + 1}_test.dart', lots[i].files..sort());
    }
    final flutter = await Process.start(
      'flutter',
      // All at once: the plain ones mostly wait, for sockets and timers.
      ['test', '--concurrency=${lots.length + 1}', ...args, _lots],
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
    );
    exitCode = await flutter.exitCode;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void _write(String path, List<String> files) {
  final out = StringBuffer(
    "import 'package:flutter_test/flutter_test.dart';\n",
  );
  for (var i = 0; i < files.length; i++) {
    out.writeln("import '../${files[i].substring('test/'.length)}' as f$i;");
  }
  out.writeln('void main() {');
  for (var i = 0; i < files.length; i++) {
    out.writeln("  group('${files[i]}', f$i.main);");
  }
  out.writeln('}');
  File(path).writeAsStringSync('$out');
}
