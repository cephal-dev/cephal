import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether Cephal fills and saves passwords on this phone. [chrome] is
/// whether Chrome lets it: null when Chrome is not there or does not say.
typedef FillStatus = ({bool on, bool? chrome});

/// The phone's settings about filling passwords (`VaultFillSettings.kt`).
class FillService {
  const FillService();

  /// The one in use; tests put theirs.
  static FillService instance = const FillService();

  static const _channel = MethodChannel('cephal/vault_fill_settings');

  /// Null where Cephal cannot fill: only Android phones for now.
  Future<FillStatus?> status() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final said = await _channel.invokeMapMethod<String, bool>('status');
      if (said?['supported'] != true) return null;
      return (on: said!['on'] ?? false, chrome: said['chrome']);
    } catch (e) {
      debugPrint('Vault: no filling here: ${e.runtimeType}');
      return null;
    }
  }

  /// Opens the phone's page where the password service is chosen; false when
  /// it has none.
  Future<bool> choose() async =>
      await _channel.invokeMethod<bool>('choose') ?? false;

  /// Opens the page of Chrome's settings that lets Cephal fill its pages.
  Future<bool> openChrome() async =>
      await _channel.invokeMethod<bool>('chrome') ?? false;

  Future<void> stop() => _channel.invokeMethod<void>('stop');

  static const _offeredKey = 'vault.fill_offered';

  /// Whether the vault's page still has to offer it: once, until the user
  /// answers.
  static Future<bool> get isToOffer async =>
      !((await SharedPreferences.getInstance()).getBool(_offeredKey) ?? false);

  static Future<void> setOffered() async =>
      (await SharedPreferences.getInstance()).setBool(_offeredKey, true);
}
