// Writes the package table of THIRD_PARTY_NOTICES.md: every package of
// pubspec.lock with the license read in its LICENSE file in the pub cache.
//
//   cd client && flutter pub get && dart run tool/third_party_notices.dart
//
// The table goes between the two markers of THIRD_PARTY_NOTICES.md; the rest
// of the file (models, dictionaries, hand-written notes) is kept. A license
// this tool cannot name is written "unknown": read that LICENSE by hand.
import 'dart:io';

const _begin = '<!-- packages:begin -->';
const _end = '<!-- packages:end -->';

/// Licenses that can be combined with AGPL-3.0-or-later.
const _compatible = {
  'BSD-3-Clause',
  'BSD-2-Clause',
  'MIT',
  'Apache-2.0',
  'Zlib',
  'ISC',
  'MPL-2.0',
  'LGPL-3.0',
  'GPL-3.0',
  'Unlicense',
};

class _Package {
  _Package(this.name, this.version, this.dependency, this.source);
  final String name;
  final String version;
  final String dependency;
  final String source;
  String license = 'unknown';
}

void main(List<String> args) {
  final client = Directory.current.path;
  final lock = File('$client/pubspec.lock').readAsLinesSync();
  final packages = <_Package>[];
  String? name;
  String? dependency;
  String? source;
  for (final line in lock) {
    final package = RegExp(r'^  ([a-z0-9_]+):$').firstMatch(line);
    if (package != null) {
      name = package[1];
      continue;
    }
    final dep = RegExp(r'^    dependency: "?([^"]+)"?').firstMatch(line);
    if (dep != null) dependency = dep[1];
    final src = RegExp(r'^    source: (\w+)').firstMatch(line);
    if (src != null) source = src[1];
    final version = RegExp(r'^    version: "([^"]+)"').firstMatch(line);
    if (version != null && name != null) {
      packages.add(_Package(name, version[1]!, dependency!, source!));
      name = null;
    }
  }

  final cache =
      Platform.environment['PUB_CACHE'] ??
      '${Platform.environment['HOME']}/.pub-cache';
  for (final package in packages) {
    if (package.source == 'sdk') {
      // flutter, flutter_localizations, flutter_test, sky_engine: the
      // Flutter SDK's own license.
      package.license = 'BSD-3-Clause';
      continue;
    }
    final dir = '$cache/hosted/pub.dev/${package.name}-${package.version}';
    final file =
        [
          'LICENSE',
          'LICENSE.md',
          'LICENSE.txt',
          'COPYING',
        ].map((f) => File('$dir/$f')).where((f) => f.existsSync()).firstOrNull;
    if (file != null) package.license = classify(file.readAsStringSync());
  }

  packages.sort((a, b) => a.name.compareTo(b.name));
  final table =
      StringBuffer()
        ..writeln(_begin)
        ..writeln('| Package | Version | Kind | License | AGPL-compatible |')
        ..writeln('|---|---|---|---|---|');
  for (final p in packages) {
    final kind = switch (p.dependency) {
      'direct main' => 'direct',
      'direct dev' => 'dev (not shipped)',
      _ => 'transitive',
    };
    final ok =
        _compatible.contains(p.license)
            ? 'yes'
            : p.dependency == 'direct dev'
            ? 'n/a (build tool)'
            : '**NO**';
    table.writeln(
      '| [${p.name}](https://pub.dev/packages/${p.name}) | ${p.version} '
      '| $kind | ${p.license} | $ok |',
    );
  }
  table.write(_end);

  final notices = File('$client/../THIRD_PARTY_NOTICES.md');
  final text = notices.readAsStringSync();
  final start = text.indexOf(_begin);
  final stop = text.indexOf(_end);
  if (start < 0 || stop < 0) {
    stderr.writeln('THIRD_PARTY_NOTICES.md has no $_begin / $_end markers');
    exit(1);
  }
  notices.writeAsStringSync(
    text.replaceRange(start, stop + _end.length, table.toString()),
  );
  final unknown = packages.where((p) => p.license == 'unknown');
  stdout.writeln('${packages.length} packages, ${unknown.length} unknown');
  for (final p in unknown) {
    stdout.writeln('  unknown: ${p.name} ${p.version}');
  }
}

/// The SPDX id of the license [text], or a short description.
String classify(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  bool has(String s) => t.toLowerCase().contains(s.toLowerCase());
  if (has('Syncfusion')) return 'Syncfusion Community / commercial';
  // Before the GPL family: the MPL-2.0 names them as secondary licenses.
  if (has('Mozilla Public License')) return 'MPL-2.0';
  if (has('GNU AFFERO GENERAL PUBLIC LICENSE')) return 'AGPL-3.0';
  if (has('GNU LESSER GENERAL PUBLIC LICENSE')) return 'LGPL-3.0';
  if (has('GNU GENERAL PUBLIC LICENSE')) return 'GPL-3.0';
  if (has('Apache License') && has('Version 2.0')) return 'Apache-2.0';
  if (has('Permission is hereby granted, free of charge')) return 'MIT';
  if (has('This is free and unencumbered software')) return 'Unlicense';
  if (has('Permission to use, copy, modify, and/or distribute')) return 'ISC';
  if (has('This software is provided \'as-is\'') &&
      has('altered source versions must be plainly marked')) {
    return 'Zlib';
  }
  if (has('Redistribution and use in source and binary forms')) {
    return has('Neither the name') ||
            has('names of its contributors') ||
            has('name of the copyright holder')
        ? 'BSD-3-Clause'
        : 'BSD-2-Clause';
  }
  return 'unknown';
}
