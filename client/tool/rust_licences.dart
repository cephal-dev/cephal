// Writes the licences of the Rust libraries built with the app (`rust/`):
// `assets/licences/rust.txt`, shown in the app's licences page, and their
// table in THIRD_PARTY_NOTICES.md. Run it after a change of `Cargo.lock`:
//
//   dart run tool/rust_licences.dart

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const _asset = 'assets/licences/rust.txt';
const _notices = '../THIRD_PARTY_NOTICES.md';
const _begin = '<!-- crates:begin -->';
const _end = '<!-- crates:end -->';

Future<void> main() async {
  final run = await Process.run('cargo', [
    'metadata',
    '--format-version',
    '1',
    '--locked',
    '--manifest-path',
    'rust/Cargo.toml',
  ], stdoutEncoding: utf8);
  if (run.exitCode != 0) {
    stderr.write(run.stderr);
    exit(1);
  }
  final metadata = jsonDecode(run.stdout as String) as Map<String, Object?>;
  final crates = [
    for (final c in (metadata['packages'] as List).cast<Map<String, Object?>>())
      // The app's own has no source.
      if (c['source'] != null) c,
  ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));

  final table = StringBuffer('| Crate | Version | License |\n|---|---|---|\n');
  // One text for all the crates that carry the same.
  final texts = <String, List<String>>{};
  for (final c in crates) {
    final (name, version) = (c['name'], c['version']);
    table.writeln(
      '| [$name](https://crates.io/crates/$name) | $version '
      '| ${c['license']} |',
    );
    final dir = Directory(p.dirname('${c['manifest_path']}'));
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where(
              (f) => RegExp(
                r'^(licen[cs]e|copying|unlicense)',
                caseSensitive: false,
              ).hasMatch(p.basename(f.path)),
            )
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    // The MIT one when there is a choice: it names who wrote the crate.
    final mit = files.where((f) => f.path.toUpperCase().contains('MIT'));
    final chosen = mit.isEmpty ? files : mit;
    if (chosen.isEmpty) {
      stderr.writeln('$name $version: no licence file, ${c['license']}');
      exitCode = 1;
      continue;
    }
    for (final f in chosen) {
      final text = f.readAsStringSync().replaceAll('\r\n', '\n').trim();
      (texts[text] ??= []).add('$name $version');
    }
  }
  File(_asset)
    ..createSync(recursive: true)
    ..writeAsStringSync(
      '${[for (final MapEntry(:key, :value) in texts.entries) '${value.join('\n')}\n\n$key'].join('\n\n${'-' * 80}\n\n')}\n',
    );

  final notices = File(_notices);
  final text = notices.readAsStringSync();
  final (from, to) = (text.indexOf(_begin), text.indexOf(_end));
  if (from < 0 || to < from) {
    stderr.writeln('$_notices has no $_begin … $_end');
    exit(1);
  }
  notices.writeAsStringSync(
    text.replaceRange(from + _begin.length, to, '\n$table'),
  );
  stdout.writeln('${crates.length} crates, ${texts.length} texts');
}
