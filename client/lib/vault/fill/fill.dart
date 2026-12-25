import 'package:Cephal/vault/fill/site.dart';
import 'package:Cephal/vault/vault_item.dart';

/// Where a password is asked for, or was typed: a page of a site, or an app
/// (vault design §8).
sealed class FillTarget {
  const FillTarget();

  /// What the phone's own side of Cephal says (`FillRequest.kt`); null when
  /// it says nothing usable.
  static FillTarget? parse(Map<Object?, Object?> json) {
    String text(String key) => switch (json[key]) {
      final String value => value,
      _ => '',
    };
    final app = VaultApp(
      package: text('package'),
      cert: text('cert'),
      name: text('label'),
    );
    final host = text('host');
    if (host.isEmpty) return app.package.isEmpty ? null : AppTarget(app);
    final scheme = text('scheme');
    final address = SiteAddress.of(
      host,
      scheme: scheme.isEmpty ? null : scheme,
    );
    if (address == null) return null;
    return SiteTarget(
      address,
      page: SiteAddress.of(text('page')) ?? address,
      browser: app,
      isBrowserKnown: json['browser'] == true,
    );
  }

  /// What the user knows it by.
  String get name;

  /// The logins made for it, the closest first, then the last changed.
  List<VaultItem> matches(Iterable<VaultItem> items, PublicSuffixes suffixes);

  /// Whether these logins can be offered without a doubt on where they go.
  bool isSure(PublicSuffixes suffixes);

  /// The fields that make a login one of this place, added to [data]'s own.
  Map<String, Object?> link(VaultData data, PublicSuffixes suffixes);

  static List<VaultItem> _sorted(
    Iterable<VaultItem> items,
    int? Function(VaultData data) rank,
  ) {
    final found = [
      for (final item in items)
        if (!item.deleted && item.data.kind == VaultItemKind.login)
          if (rank(item.data) case final rank?) (rank: rank, item: item),
    ]..sort((a, b) {
      if (a.rank != b.rank) return a.rank - b.rank;
      final byTime = b.item.changedAt.compareTo(a.item.changedAt);
      return byTime != 0 ? byTime : a.item.id.compareTo(b.item.id);
    });
    return [for (final f in found) f.item];
  }
}

/// A page shown by a browser, or by an app that shows pages.
class SiteTarget extends FillTarget {
  const SiteTarget(
    this.address, {
    required this.page,
    required this.browser,
    required this.isBrowserKnown,
  });

  /// The part of the page that asks: a page may hold another, of another
  /// site.
  final SiteAddress address;

  /// The page itself.
  final SiteAddress page;

  /// The app that shows it, which says what site it is.
  final VaultApp browser;

  /// Whether that app is a browser known by its signature: any other app can
  /// say it shows any site.
  final bool isBrowserKnown;

  @override
  String get name => address.host;

  @override
  bool isSure(PublicSuffixes suffixes) =>
      isBrowserKnown &&
      (address.host == page.host ||
          (suffixes.siteOf(address.host) != null &&
              suffixes.siteOf(address.host) == suffixes.siteOf(page.host)));

  @override
  List<VaultItem> matches(Iterable<VaultItem> items, PublicSuffixes suffixes) =>
      FillTarget._sorted(items, (data) {
        final found = [
          for (final url in data.urls)
            if (SiteAddress.parse(url) case final saved?)
              if (matchSite(saved, address, suffixes) case final match?)
                match.index,
        ];
        return found.isEmpty ? null : found.reduce((a, b) => a < b ? a : b);
      });

  @override
  Map<String, Object?> link(VaultData data, PublicSuffixes suffixes) {
    final known = data.urls.any((url) {
      final saved = SiteAddress.parse(url);
      return saved != null && matchSite(saved, address, suffixes) != null;
    });
    return known
        ? const {}
        : {
          'urls': [...data.urls, '$address'],
        };
  }
}

/// An app that asks in its own screens.
class AppTarget extends FillTarget {
  const AppTarget(this.app);

  final VaultApp app;

  @override
  String get name => app.name.isEmpty ? app.package : app.name;

  /// Without its signature, any app could take this one's name.
  @override
  bool isSure(PublicSuffixes suffixes) => app.cert.isNotEmpty;

  @override
  List<VaultItem> matches(Iterable<VaultItem> items, PublicSuffixes suffixes) =>
      app.cert.isEmpty
          ? const []
          : FillTarget._sorted(
            items,
            (data) => data.apps.any(app.isSame) ? 0 : null,
          );

  @override
  Map<String, Object?> link(VaultData data, PublicSuffixes suffixes) =>
      app.cert.isEmpty || data.apps.any(app.isSame)
          ? const {}
          : {
            'apps': [
              // As they were: another version of Cephal may write more in them.
              if (data.fields['apps'] case final List<Object?> before)
                ...before,
              app.toJson(),
            ],
          };
}

/// What to do with a password just typed: the vault already has it, one of
/// its logins changed, or it is new.
class SavePlan {
  const SavePlan._({
    required this.isKnown,
    required this.choices,
    required this.suggested,
  });

  factory SavePlan.of({
    required FillTarget target,
    required String username,
    required String password,
    required Iterable<VaultItem> items,
    required PublicSuffixes suffixes,
  }) {
    final matches = target.matches(items, suffixes);
    final same = [
      for (final item in matches)
        if (_name(item.data.username) == _name(username)) item,
    ];
    // Signed in with what the vault has: nothing to ask. A page that shows
    // the password alone says no name.
    final isKnown = (username.isEmpty ? matches : same).any(
      (item) => item.data.password == password,
    );
    VaultItem? suggested;
    // An app that only says what it shows does not choose what to change.
    if (target.isSure(suffixes)) {
      suggested =
          same.firstOrNull ??
          (username.isEmpty && matches.length == 1 ? matches.single : null);
    }
    return SavePlan._(isKnown: isKnown, choices: matches, suggested: suggested);
  }

  static String _name(String username) => username.trim().toLowerCase();

  final bool isKnown;

  /// The logins of this place, any of which the password may be of.
  final List<VaultItem> choices;

  /// The one to change; null for a new login.
  final VaultItem? suggested;

  /// A new login for [target].
  static VaultData login({
    required FillTarget target,
    required String name,
    required String username,
    required String password,
    required PublicSuffixes suffixes,
  }) {
    final data = VaultData.login(
      name: name,
      username: username,
      password: password,
    );
    return data.copyWith(target.link(data, suffixes));
  }

  /// The name of a new login, until the user gives another.
  static String nameFor(
    FillTarget target,
    PublicSuffixes suffixes,
  ) => switch (target) {
    SiteTarget(:final address) => suffixes.siteOf(address.host) ?? address.host,
    AppTarget() => target.name,
  };
}
