import 'dart:convert';

/// Which site is which (vault design §8.1): the protection against fake
/// sites. Nothing here touches the network.

/// The Public Suffix List: where the part of a name that anyone can register
/// ends. `example.co.uk` is a site, `co.uk` is not, and two users of
/// `github.io` are two sites.
class PublicSuffixes {
  PublicSuffixes._(this._rules, this._wildcards, this._exceptions);

  /// Reads the list, as made by `tool/public_suffixes.dart`.
  factory PublicSuffixes.parse(String text) {
    final rules = <String>{};
    final wildcards = <String>{};
    final exceptions = <String>{};
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('//')) continue;
      if (line.startsWith('*.')) {
        wildcards.add(asciiHost(line.substring(2)));
      } else if (line.startsWith('!')) {
        exceptions.add(asciiHost(line.substring(1)));
      } else {
        rules.add(asciiHost(line));
      }
    }
    return PublicSuffixes._(rules, wildcards, exceptions);
  }

  /// The file of the list in the app.
  static const asset = 'assets/vault/public_suffixes.txt';

  final Set<String> _rules;
  final Set<String> _wildcards;
  final Set<String> _exceptions;

  /// The site [host] belongs to: its public suffix and one name before it.
  /// Null when there is none: an address in numbers, `localhost`, or a public
  /// suffix itself.
  String? siteOf(String host) {
    if (isAddress(host)) return null;
    final labels = host.split('.');
    if (labels.length < 2 || labels.any((l) => l.isEmpty)) return null;
    // From the longest: the first that is a rule is the one that counts.
    var suffix = labels.length - 1;
    for (var i = 0; i < labels.length; i++) {
      final name = labels.sublist(i).join('.');
      if (_exceptions.contains(name)) {
        suffix = i + 1;
        break;
      }
      final parent = labels.sublist(i + 1).join('.');
      if (_rules.contains(name) || _wildcards.contains(parent)) {
        suffix = i;
        break;
      }
    }
    return suffix == 0 ? null : labels.sublist(suffix - 1).join('.');
  }

  /// Whether [host] is an address in numbers.
  static bool isAddress(String host) =>
      host.contains(':') || RegExp(r'^\d+(\.\d+){3}$').hasMatch(host);
}

/// [host] in small letters, without the dot of its end, and each name with
/// letters outside ASCII written as the network does (`xn--…`): the same site
/// is always the same text, and two that look alike are not.
String asciiHost(String host) {
  var text = host.trim().toLowerCase();
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  // The dots of other writings.
  text = text.replaceAll(RegExp('[\u3002\uff0e\uff61]'), '.');
  return text
      .split('.')
      .map((l) => l.codeUnits.every((c) => c < 0x80) ? l : 'xn--${_puny(l)}')
      .join('.');
}

/// Punycode (RFC 3492) of one name.
String _puny(String label) {
  const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
  final input = label.runes.toList();
  final out = StringBuffer();
  final basic = [
    for (final c in input)
      if (c < 0x80) c,
  ];
  out.writeAll(basic.map(String.fromCharCode));
  if (basic.isNotEmpty) out.write('-');
  String digit(int d) => String.fromCharCode(d < 26 ? 97 + d : 22 + d);

  var n = 0x80, delta = 0, bias = 72, handled = basic.length;
  while (handled < input.length) {
    final next = input.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (next - n) * (handled + 1);
    n = next;
    for (final c in input) {
      if (c < n) delta++;
      if (c != n) continue;
      var q = delta;
      for (var k = base; ; k += base) {
        final t = (k - bias).clamp(tMin, tMax);
        if (q < t) break;
        out.write(digit(t + (q - t) % (base - t)));
        q = (q - t) ~/ (base - t);
      }
      out.write(digit(q));
      // The bias fits the next number to the size of this one.
      var d = handled == basic.length ? delta ~/ damp : delta ~/ 2;
      d += d ~/ (handled + 1);
      var k = 0;
      while (d > ((base - tMin) * tMax) ~/ 2) {
        d ~/= base - tMin;
        k += base;
      }
      bias = k + (base - tMin + 1) * d ~/ (d + skew);
      delta = 0;
      handled++;
    }
    delta++;
    n++;
  }
  return out.toString();
}

/// Where a page is, or the site written in a login: `https`, `http` or not
/// said, and a host.
class SiteAddress {
  const SiteAddress(this.host, {this.scheme});

  /// Reads what the user typed (`example.com`, a whole address); null when it
  /// is no site.
  static SiteAddress? parse(String text) {
    final typed = text.trim();
    if (typed.isEmpty || typed.contains(RegExp(r'\s'))) return null;
    final said = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(typed);
    final Uri uri;
    try {
      uri = Uri.parse(said ? typed : 'https://$typed');
    } on FormatException {
      return null;
    }
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;
    return SiteAddress.of(uri.host, scheme: said ? uri.scheme : null);
  }

  /// Null when [host] is not one.
  static SiteAddress? of(String host, {String? scheme}) {
    var name = host;
    try {
      name = Uri.decodeComponent(host);
    } on ArgumentError {
      return null;
    }
    final ascii = asciiHost(name);
    if (ascii.isEmpty || !RegExp(r'^[a-z0-9_.:-]+$').hasMatch(ascii)) {
      return null;
    }
    return SiteAddress(ascii, scheme: scheme?.toLowerCase());
  }

  final String host;
  final String? scheme;

  @override
  String toString() => '${scheme ?? 'https'}://$host';
}

/// How close a login is to a page; the closest first.
enum SiteMatch { host, site }

/// Whether a login saved for [saved] may be offered on [shown]; null when it
/// may not.
SiteMatch? matchSite(
  SiteAddress saved,
  SiteAddress shown,
  PublicSuffixes suffixes,
) {
  // An address the user wrote as https, or without saying, is not given to a
  // page anyone on the network can change. At home, a router has no https.
  final site = suffixes.siteOf(shown.host);
  final secure =
      saved.scheme == 'https' || (saved.scheme == null && site != null);
  if (secure && shown.scheme == 'http') return null;
  if (saved.host == shown.host) return SiteMatch.host;
  if (site == null) return null;
  return suffixes.siteOf(saved.host) == site ? SiteMatch.site : null;
}
