// Fetches the Hunspell dictionaries shipped with the app (FR-3.25) into
// `assets/dictionaries/`, checking each file against its SHA-256. Run it once
// before building, from `client/`:
//
//   dart run tool/fetch_dictionaries.dart
//
// The files come from the LibreOffice dictionaries, at a fixed tag: French
// by Grammalecte (MPL 2.0), American English by SCOWL (BSD-like). Their
// licences are the README files, shown in the app's licence page.
import 'dart:io';

import 'package:crypto/crypto.dart';

const _tag = 'libreoffice-25.2.5.2';
const _base =
    'https://raw.githubusercontent.com/LibreOffice/dictionaries/$_tag';

const _files = {
  'fr.aff': (
    'fr_FR/fr.aff',
    '4730775ff4488c4a9aa4833393c8b2187126336eed766866300a58a75fe874f0',
  ),
  'fr.dic': (
    'fr_FR/fr.dic',
    'b99447ab2e655c1e4b64509cfd2e6c24821242bff1f971b49eac723e388a2d19',
  ),
  'README_fr.txt': (
    'fr_FR/README_fr.txt',
    '41af48742037f80ece5338a2a1bbb01111610339af4686ab93f468045659ba6b',
  ),
  'en_US.aff': (
    'en/en_US.aff',
    'e746c882dd6f303c2c46e7452804b9201115a6942cfeb15f18f8edf774d2e24e',
  ),
  'en_US.dic': (
    'en/en_US.dic',
    'f0b1a234bd178bdd01875b2a392a9647f888b8fe879f79c52aae62c2759b3647',
  ),
  'README_en_US.txt': (
    'en/README_en_US.txt',
    '168b4c01cb841f766a72f310b065c04d09cff46376c37a81d799593ce751c371',
  ),
};

Future<void> main() async {
  final dir = Directory('assets/dictionaries');
  if (!dir.existsSync()) {
    stderr.writeln('Run this from client/.');
    exitCode = 1;
    return;
  }
  final client = HttpClient();
  try {
    for (final MapEntry(key: name, value: (path, sha)) in _files.entries) {
      final file = File('${dir.path}/$name');
      if (file.existsSync() &&
          sha256.convert(file.readAsBytesSync()).toString() == sha) {
        stdout.writeln('$name: up to date');
        continue;
      }
      final request = await client.getUrl(Uri.parse('$_base/$path'));
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('$name: HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }
      final got = sha256.convert(bytes).toString();
      if (got != sha) {
        throw StateError('$name: checksum $got, expected $sha');
      }
      await file.writeAsBytes(bytes);
      stdout.writeln('$name: fetched (${bytes.length} bytes)');
    }
  } finally {
    client.close();
  }
}
