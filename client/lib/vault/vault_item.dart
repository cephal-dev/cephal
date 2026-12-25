import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/vault/vault_errors.dart';

/// What an item of the vault is.
enum VaultItemKind {
  login,
  note,

  /// Another vault joined to this one, with its key (vault design §3): never
  /// shown.
  vault;

  static VaultItemKind parse(Object? name) =>
      values.asNameMap()[name] ?? VaultItemKind.note;
}

/// What an item holds, in the clear: in memory only, while the vault is open.
///
/// Its fields are named values, so that a version of Cephal keeps those of a
/// newer one, and that the changes of two devices are merged field by field.
class VaultData {
  const VaultData(this.fields);

  factory VaultData.login({
    required String name,
    String username = '',
    String password = '',
    List<String> urls = const [],
    String totp = '',
    String note = '',
  }) => VaultData(
    _clean({
      'kind': VaultItemKind.login.name,
      'name': name,
      'username': username,
      'password': password,
      'urls': urls,
      'totp': totp,
      'note': note,
    }),
  );

  factory VaultData.note({required String name, required String note}) =>
      VaultData(
        _clean({'kind': VaultItemKind.note.name, 'name': name, 'note': note}),
      );

  /// The key of [vault], for whoever opens the vault this is in.
  factory VaultData.joined({required String vault, required List<int> key}) =>
      VaultData({
        'kind': VaultItemKind.vault.name,
        'vault': vault,
        'key': base64Encode(key),
      });

  final Map<String, Object?> fields;

  /// The vault a [VaultItemKind.vault] opens; null when it is not sound.
  ({String vault, Uint8List key})? get joinedVault {
    final vault = _text('vault');
    try {
      final key = base64Decode(_text('key'));
      return vault.isEmpty || key.isEmpty ? null : (vault: vault, key: key);
    } on FormatException {
      return null;
    }
  }

  /// An empty field and a missing one are the same.
  static Map<String, Object?> _clean(Map<String, Object?> fields) => {
    for (final MapEntry(:key, :value) in fields.entries)
      if (value != null && value != '' && !(value is List && value.isEmpty))
        key: value,
  };

  String _text(String key) {
    final value = fields[key];
    return value is String ? value : '';
  }

  VaultItemKind get kind => VaultItemKind.parse(fields['kind']);
  String get name => _text('name');
  String get username => _text('username');
  String get password => _text('password');

  /// The secret of the one-time codes, or its `otpauth://` address.
  String get totp => _text('totp');
  String get note => _text('note');
  List<String> get urls => switch (fields['urls']) {
    final List<Object?> list => list.whereType<String>().toList(),
    _ => const [],
  };

  /// The apps this login is for, besides its sites (vault design §8.2).
  List<VaultApp> get apps => switch (fields['apps']) {
    final List<Object?> list => list.map(VaultApp.parse).nonNulls.toList(),
    _ => const [],
  };

  /// These fields changed, the others kept, known or not.
  VaultData copyWith(Map<String, Object?> changed) =>
      VaultData(_clean({...fields, ...changed}));

  /// Never the fields: this may end in a log.
  @override
  String toString() => 'VaultData(${kind.name})';
}

/// An app a login is for: its package, and who signed it. Another app that
/// takes the same package name has another signature.
class VaultApp {
  const VaultApp({required this.package, required this.cert, this.name = ''});

  static VaultApp? parse(Object? json) => switch (json) {
    {'package': final String package, 'cert': final String cert}
        when package.isNotEmpty && cert.isNotEmpty =>
      VaultApp(
        package: package,
        cert: cert,
        name: switch (json['name']) {
          final String name => name,
          _ => '',
        },
      ),
    _ => null,
  };

  final String package;

  /// SHA-256 of the signing certificate, in small hexadecimal letters;
  /// several, sorted, with a comma between.
  final String cert;

  /// Its name when it was linked, to show it.
  final String name;

  Map<String, Object?> toJson() => {
    'package': package,
    'cert': cert,
    if (name.isNotEmpty) 'name': name,
  };

  bool isSame(VaultApp other) => package == other.package && cert == other.cert;
}

/// One version of an item (vault design §6.3), never modified once written.
class VaultRevision {
  const VaultRevision({
    required this.id,
    required this.after,
    required this.at,
    required this.device,
    required this.data,
    this.deleted = false,
  });

  final String id;

  /// The versions this one was made from: one, or several when two devices
  /// had changed the item apart.
  final List<String> after;

  /// Milliseconds since the epoch.
  final int at;

  /// The device it was made on, as its user names it.
  final String device;

  /// What the item holds; for a deletion, what it held.
  final VaultData data;
  final bool deleted;

  /// What is encrypted.
  String encode() => jsonEncode({
    'after': after,
    'at': at,
    'device': device,
    if (deleted) 'deleted': true,
    'data': data.fields,
  });

  static VaultRevision decode(String id, String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return VaultRevision(
        id: id,
        after: (json['after'] as List<Object?>).cast<String>().toList(),
        at: json['at'] as int,
        device: json['device'] as String? ?? '',
        deleted: json['deleted'] == true,
        data: VaultData(json['data'] as Map<String, Object?>),
      );
    } on FormatException {
      throw const VaultException(VaultError.damaged);
    } on TypeError {
      throw const VaultException(VaultError.damaged);
    }
  }

  @override
  String toString() => 'VaultRevision($id)';
}

/// Another password saved for the same item, on another device, at the same
/// time: shown until the user chooses.
class OtherPassword {
  const OtherPassword({
    required this.password,
    required this.device,
    required this.at,
  });

  final String password;
  final String device;
  final DateTime at;

  @override
  String toString() => 'OtherPassword';
}

/// An item as its versions make it (vault design §6.3).
class VaultItem {
  const VaultItem._({
    required this.id,
    required this.data,
    required this.deleted,
    required this.changedAt,
    required this.heads,
    required this.revisions,
    required this.otherPasswords,
  });

  final String id;
  final VaultData data;
  final bool deleted;
  final DateTime changedAt;

  /// The versions no other follows: what the next one is made from.
  final List<String> heads;

  /// Every version, the latest first.
  final List<VaultRevision> revisions;
  final List<OtherPassword> otherPasswords;

  /// The passwords the item had before, the latest first, each with when it
  /// was set.
  List<({String password, DateTime at})> get passwordHistory {
    final out = <({String password, DateTime at})>[];
    final seen = {
      data.password,
      '',
      for (final o in otherPasswords) o.password,
    };
    // The oldest version with a password is when it was set.
    for (final r in revisions.reversed) {
      if (seen.add(r.data.password)) {
        out.add((
          password: r.data.password,
          at: DateTime.fromMillisecondsSinceEpoch(r.at),
        ));
      }
    }
    return out.reversed.toList();
  }

  /// The item made by [versions], in any order: every device that has the
  /// same versions makes the same item.
  static VaultItem of(String id, Iterable<VaultRevision> versions) {
    final all = {for (final r in versions) r.id: r};
    final latest =
        all.values.toList()..sort((a, b) {
          final byTime = b.at.compareTo(a.at);
          return byTime != 0 ? byTime : b.id.compareTo(a.id);
        });
    final followed = {for (final r in latest) ...r.after};
    var heads = [
      for (final r in latest)
        if (!followed.contains(r.id)) r,
    ];
    // Versions that follow each other in a circle, which no device writes.
    if (heads.isEmpty) heads = [latest.first];

    // A deletion and a change made apart: the item comes back.
    final live = [
      for (final h in heads)
        if (!h.deleted) h,
    ];
    final merged = _merge(live.isEmpty ? heads : live, heads, all);
    return VaultItem._(
      id: id,
      data: merged.data,
      deleted: live.isEmpty,
      changedAt: DateTime.fromMillisecondsSinceEpoch(heads.first.at),
      heads: [for (final h in heads) h.id],
      revisions: latest,
      otherPasswords: merged.others,
    );
  }

  /// [from], the latest first, made one: a field changed on one device takes
  /// its value; changed on several, the latest one. A password changed on
  /// several is never dropped: the others are given too.
  static ({VaultData data, List<OtherPassword> others}) _merge(
    List<VaultRevision> from,
    List<VaultRevision> heads,
    Map<String, VaultRevision> all,
  ) {
    if (from.length == 1) return (data: from.single.data, others: const []);
    final base = _commonAncestor(heads, all)?.data.fields;
    final fields = <String, Object?>{};
    for (final key in {for (final r in from) ...r.data.fields.keys}) {
      final values = from.map((r) => r.data.fields[key]);
      final value =
          base == null
              // Nothing to compare with: no value is lost.
              ? values.nonNulls.firstOrNull
              : values.firstWhere(
                (v) => !_same(v, base[key]),
                orElse: () => base[key],
              );
      if (value != null) fields[key] = value;
    }
    final others = <OtherPassword>[];
    final seen = {fields['password'], null, if (base != null) base['password']};
    for (final r in from) {
      if (seen.add(r.data.fields['password'])) {
        others.add(
          OtherPassword(
            password: r.data.password,
            device: r.device,
            at: DateTime.fromMillisecondsSinceEpoch(r.at),
          ),
        );
      }
    }
    return (data: VaultData(fields), others: others);
  }

  static bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

  /// The latest version all of [heads] were made from; null when it was
  /// erased with the old ones.
  static VaultRevision? _commonAncestor(
    List<VaultRevision> heads,
    Map<String, VaultRevision> all,
  ) {
    Set<String>? common;
    for (final head in heads) {
      final seen = <String>{};
      final stack = [head.id];
      while (stack.isNotEmpty) {
        final id = stack.removeLast();
        if (!seen.add(id)) continue;
        stack.addAll(all[id]?.after ?? const []);
      }
      common = common == null ? seen : common.intersection(seen);
    }
    VaultRevision? best;
    for (final id in common!) {
      final r = all[id];
      if (r == null) continue;
      if (best == null ||
          r.at > best.at ||
          (r.at == best.at && r.id.compareTo(best.id) > 0)) {
        best = r;
      }
    }
    return best;
  }

  /// Passwords and texts replaced long ago (§6.3): the [keptVersions] latest
  /// versions stay, any of the last [keptFor], and those not followed.
  static const keptVersions = 10;
  static const keptFor = Duration(days: 30);

  /// The versions that can be erased at [now].
  List<String> outdated(DateTime now) {
    final limit = now.subtract(keptFor).millisecondsSinceEpoch;
    return [
      for (final (i, r) in revisions.indexed)
        if (i >= keptVersions && r.at < limit && !heads.contains(r.id)) r.id,
    ];
  }

  /// Whether the item was deleted more than [keptFor] ago: it goes for good.
  bool isGone(DateTime now) => deleted && now.difference(changedAt) > keptFor;

  @override
  String toString() => 'VaultItem($id)';
}
