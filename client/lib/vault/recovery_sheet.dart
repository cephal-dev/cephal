import 'dart:convert';
import 'dart:typed_data';

/// The recovery sheet of the vault (vault design §5.3) as a PDF of one A4
/// page, to print. Written by hand: a few lines of text need no library, and
/// the key goes through nothing else.
class RecoverySheet {
  RecoverySheet._();

  /// [title], the lines of [body], [key] in large letters, then [notes].
  /// Letters outside Windows-1252 are written `?`.
  static Uint8List pdf({
    required String title,
    required List<String> body,
    required String key,
    required List<String> notes,
  }) {
    final page = StringBuffer();
    var y = 770.0;
    void text(String line, {required String font, required double size}) {
      page.write('BT /$font $size Tf 60 ${y.toStringAsFixed(1)} Td (');
      page.write(_escape(line));
      page.write(') Tj ET\n');
    }

    void paragraph(String line, {double size = 11}) {
      for (final part in _wrap(line, size)) {
        text(part, font: 'F1', size: size);
        y -= size * 1.45;
      }
      y -= size * 0.6;
    }

    text(title, font: 'F2', size: 20);
    y -= 38;
    body.forEach(paragraph);
    y -= 14;
    // The key, in a frame, on two lines: easy to copy by hand.
    final groups = key.split('-');
    page.write('0.6 w 60 ${(y - 58).toStringAsFixed(1)} 475 78 re S\n');
    final half = (groups.length / 2).ceil();
    for (final line in [groups.take(half), groups.skip(half)]) {
      page.write('BT /F3 20 Tf 80 ${(y - 8).toStringAsFixed(1)} Td (');
      page.write(_escape(line.join(' - ')));
      page.write(') Tj ET\n');
      y -= 32;
    }
    y -= 34;
    for (final note in notes) {
      paragraph(note);
    }

    final content = _bytes(page.toString());
    final objects = <List<int>>[
      _bytes('<< /Type /Catalog /Pages 2 0 R >>'),
      _bytes('<< /Type /Pages /Kids [3 0 R] /Count 1 >>'),
      _bytes(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Contents 4 0 R /Resources << /Font << /F1 5 0 R /F2 6 0 R '
        '/F3 7 0 R >> >> >>',
      ),
      [
        ..._bytes('<< /Length ${content.length} >>\nstream\n'),
        ...content,
        ..._bytes('\nendstream'),
      ],
      for (final font in ['Helvetica', 'Helvetica-Bold', 'Courier-Bold'])
        _bytes(
          '<< /Type /Font /Subtype /Type1 /BaseFont /$font '
          '/Encoding /WinAnsiEncoding >>',
        ),
    ];
    final out = BytesBuilder()..add(_bytes('%PDF-1.4\n%\u00e2\u00e3\u00cf\n'));
    final offsets = <int>[];
    for (final (i, object) in objects.indexed) {
      offsets.add(out.length);
      out
        ..add(_bytes('${i + 1} 0 obj\n'))
        ..add(object)
        ..add(_bytes('\nendobj\n'));
    }
    final start = out.length;
    out.add(
      _bytes(
        'xref\n0 ${objects.length + 1}\n0000000000 65535 f \n'
        '${offsets.map((o) => '${o.toString().padLeft(10, '0')} 00000 n \n').join()}'
        'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
        'startxref\n$start\n%%EOF\n',
      ),
    );
    return out.takeBytes();
  }

  static const _windows1252 = {
    '\u2019': 0x92,
    '\u2018': 0x91,
    '\u201c': 0x93,
    '\u201d': 0x94,
    '\u2026': 0x85,
    '\u2013': 0x96,
    '\u2014': 0x97,
    '\u2022': 0x95,
    '\u0153': 0x9c,
    '\u0152': 0x8c,
    '\u203a': 0x9b,
    '\u202f': 0xa0,
  };

  static String _escape(String line) =>
      line.split('').map((c) {
        final known = _windows1252[c];
        if (known != null) return String.fromCharCode(known);
        if (c.codeUnitAt(0) > 255) return '?';
        return r'\()'.contains(c) ? '\\$c' : c;
      }).join();

  static List<int> _bytes(String text) => latin1.encode(text);

  /// Lines that fit the page: Helvetica takes about half its size a letter.
  static List<String> _wrap(String line, double size) {
    final most = (475 / (size * 0.5)).floor();
    final out = <String>[];
    var current = '';
    for (final word in line.split(' ')) {
      if (current.isNotEmpty && current.length + word.length + 1 > most) {
        out.add(current);
        current = word;
      } else {
        current = current.isEmpty ? word : '$current $word';
      }
    }
    return [...out, current];
  }
}
