// Makes assets/vault/public_suffixes.txt from the Public Suffix List, which
// the vault reads to know what a site is (docs/VAULT_DESIGN.md §8.1).
//
//   dart run tool/public_suffixes.dart                  downloads the list
//   dart run tool/public_suffixes.dart <list.dat>       reads that file
//
// Only the comments and the empty lines are taken out. The list is under the
// Mozilla Public License 2.0, which the file made keeps at its top.

import 'dart:convert';
import 'dart:io';

const _source = 'https://publicsuffix.org/list/public_suffix_list.dat';
const _target = 'assets/vault/public_suffixes.txt';

Future<void> main(List<String> args) async {
  final text =
      args.isEmpty ? await _download() : File(args.single).readAsStringSync();
  final lines = const LineSplitter().convert(text);
  final rules = [
    for (final line in lines)
      if (line.trim().isNotEmpty && !line.startsWith('//'))
        line.trim().split(RegExp(r'\s')).first,
  ];
  if (rules.length < 5000) {
    stderr.writeln('Only ${rules.length} rules: this is not the list.');
    exit(1);
  }
  final version = lines.firstWhere(
    (l) => l.startsWith('// VERSION:'),
    orElse: () => '// VERSION: unknown',
  );
  File(_target)
    ..createSync(recursive: true)
    ..writeAsStringSync(
      '${['// This Source Code Form is subject to the terms of the Mozilla Public', '// License, v. 2.0. If a copy of the MPL was not distributed with this', '// file, You can obtain one at https://mozilla.org/MPL/2.0/.', '// The Public Suffix List, $_source', '// without its comments, by client/tool/public_suffixes.dart.', version, ...rules].join('\n')}\n',
    );
  stdout.writeln('$_target: ${rules.length} rules, $version');
}

Future<String> _download() async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(Uri.parse(_source))).close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    return await response.transform(utf8.decoder).join();
  } finally {
    client.close();
  }
}
