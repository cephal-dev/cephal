import 'dart:async';

import 'package:Cephal/components/vault/vault_fill_page.dart';
import 'package:Cephal/l10n/app_delegates.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/l10n/locale_provider.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/device_name.dart';
import 'package:Cephal/theme/theme_config.dart';
import 'package:Cephal/theme/theme_provider.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/fill/fill_host.dart';
import 'package:Cephal/vault/fill/fill_store.dart';
import 'package:Cephal/vault/fill/site.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_auto_lock.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Starts the filling screen (vault design §8.2), which Android shows over an
/// app or a browser: not the app, but the vault and its screens only, in an
/// engine of its own. It stays while the vault is open, so that the next page
/// needs no fingerprint, and locks by itself like the app's.
Future<void> runVaultFill() async {
  WidgetsFlutterBinding.ensureInitialized();
  final host = FillHost();
  final suffixes = PublicSuffixes.parse(
    await rootBundle.loadString(PublicSuffixes.asset),
  );
  runApp(VaultFillApp(host: host, suffixes: suffixes));
}

class VaultFillApp extends StatefulWidget {
  const VaultFillApp({super.key, required this.host, required this.suffixes});

  final FillHost host;
  final PublicSuffixes suffixes;

  @override
  State<VaultFillApp> createState() => _VaultFillAppState();
}

class _VaultFillAppState extends State<VaultFillApp> {
  final _theme = ThemeProvider();
  final _locale = LocaleProvider();
  Database? _db;
  late final _vault = Vault(
    database: () async => _db ?? (throw StateError('no database')),
    deviceName: () => DeviceName.instance.value,
    // Asked for the vault that is not here yet, which only the app gets.
    identity:
        () async =>
            _identity ??= await DeviceIdentity.load(
              SecureKeyStore(await getDatabasesPath()),
              create: false,
            ),
    keys: DeviceKeys(),
    storeOf: FillStore.new,
  );
  DeviceIdentity? _identity;
  late final _lock = VaultAutoLock(_vault);
  FillRequest? _request;
  LastFill? _last;
  var _uses = 0;

  @override
  void initState() {
    super.initState();
    _lock;
    _vault.addListener(_follow);
    widget.host.onRequest = _open;
    unawaited(widget.host.first().then(_open));
  }

  @override
  void dispose() {
    _lock.dispose();
    _vault
      ..removeListener(_follow)
      ..dispose();
    super.dispose();
  }

  /// With the vault locked and nothing asked, the screen is of no use.
  void _follow() {
    if (_vault.state != VaultState.open && _request == null) {
      unawaited(widget.host.release());
    }
  }

  /// Nothing of the vault stays on the screen, which waits for another use.
  void _end(int use) {
    if (!mounted || use != _uses) return;
    setState(() => _request = null);
    _follow();
  }

  Future<void> _open(FillRequest? request) async {
    final use = ++_uses;
    setState(() => _request = null);
    await _db?.close();
    _db = null;
    if (request == null) return widget.host.close();
    // As they are now: the app may have changed them since.
    await (await SharedPreferences.getInstance()).reload();
    await Future.wait([
      _theme.load(),
      _locale.load(),
      DeviceName.instance.load(),
      VaultAutoLock.load(),
    ]);
    _lock.check();
    final db = await FillStore.connect();
    if (!mounted || use != _uses) {
      await db?.close();
      return;
    }
    setState(() {
      _db = db;
      _request = request;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_theme, _locale]),
    builder: (context, _) => _app(_uses),
  );

  Widget _app(int use) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: _locale.locale,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: _theme.themeMode,
    home: switch (_request) {
      final request? => VaultFillPage(
        key: ValueKey(use),
        vault: _db == null ? null : _vault,
        request: request,
        suffixes: widget.suffixes,
        host: widget.host,
        last: _last,
        onFilled: (last) => _last = last,
        onEnded: () => _end(use),
      ),
      null => const Scaffold(),
    },
  );
}
