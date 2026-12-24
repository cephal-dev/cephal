import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:Cephal/vault/one_time_code.dart';
import 'package:Cephal/vault/password_generator.dart';
import 'package:Cephal/vault/recovery_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('one-time codes', () {
    // The secrets of RFC 6238: "1234567890" repeated, in base 32.
    const base = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

    test('the vectors of RFC 6238', () {
      final sha1 = OneTimeCode.parse('otpauth://totp/x?secret=$base&digits=8')!;
      final long = '${base}GEZDGNBVGY3TQOJQGEZA====';
      final sha256 =
          OneTimeCode.parse(
            'otpauth://totp/x?secret=$long&digits=8&algorithm=SHA256',
          )!;
      for (final (time, a, b) in [
        (59, '94287082', '46119246'),
        (1111111109, '07081804', '68084774'),
        (1234567890, '89005924', '91819424'),
        (20000000000, '65353130', '77737706'),
      ]) {
        expect(sha1.at(at(time)), a);
        expect(sha256.at(at(time)), b);
      }
    });

    test('the letters a site shows are read as people type them', () {
      final code = OneTimeCode.parse('gezd gnbv-gy3t qojq gezdgnbvgy3tqojq')!;
      expect(code.at(at(59)), '287082');
      expect(code.secondsLeft(at(59)), 1);
      expect(code.secondsLeft(at(60)), 30);
    });

    test('anything else is refused', () {
      for (final bad in [
        '',
        'hello',
        '1111 1111',
        'otpauth://hotp/x?secret=$base',
        'otpauth://totp/x',
        'otpauth://totp/x?secret=$base&digits=99',
        'otpauth://totp/x?secret=$base&period=0',
        'otpauth://totp/x?secret=$base&algorithm=MD5',
      ]) {
        expect(OneTimeCode.parse(bad), isNull, reason: bad);
      }
    });
  });

  test('passwords: the length asked, every kind of letter, never the same', () {
    final seen = <String>{};
    for (var i = 0; i < 500; i++) {
      final length = 8 + i % 40;
      final made = PasswordGenerator(length: length).make();
      expect(made, hasLength(length));
      expect(made, matches(RegExp('[a-z]')));
      expect(made, matches(RegExp('[A-Z]')));
      expect(made, matches(RegExp('[0-9]')));
      expect(made, matches(RegExp(r'[!@#%*\-_=+?]')));
      expect(made, isNot(matches(RegExp('[lIO01]'))));
      seen.add(made);
      expect(
        PasswordGenerator(length: length, symbols: false).make(),
        matches(RegExp(r'^[a-zA-Z2-9]+$')),
      );
    }
    expect(seen, hasLength(500));
    // The source of chance is what makes them.
    expect(
      const PasswordGenerator().make(Random(1)),
      const PasswordGenerator().make(Random(1)),
    );
  });

  test('the recovery sheet is a PDF, with the key and the accents', () async {
    final pdf = RecoverySheet.pdf(
      title: 'Feuille de secours (Cephal)',
      body: ['Une clé à garder. ${'mot ' * 60}'],
      key: 'AAAA-BBBB-CCCC-DDDD-EEEE-FFFF-GGGG',
      notes: ['L’œuvre… « rangée »'],
    );
    final text = latin1.decode(pdf);
    expect(text, startsWith('%PDF-1.4'));
    expect(text, endsWith('%%EOF\n'));
    expect(text, contains('AAAA - BBBB - CCCC - DDDD'));
    expect(text, contains(r'\(Cephal\)'));
    // The places of the objects are right.
    final start = int.parse(
      RegExp(r'startxref\n(\d+)').firstMatch(text)!.group(1)!,
    );
    expect(text.substring(start), startsWith('xref'));
    for (final (i, m) in RegExp(r'(\d{10}) 00000 n').allMatches(text).indexed) {
      expect(
        text.substring(int.parse(m.group(1)!)),
        startsWith('${i + 1} 0 obj'),
      );
    }
    if (Platform.environment['CEPHAL_SHEET'] case final path?) {
      await File(path).writeAsBytes(pdf);
    }
  });
}
