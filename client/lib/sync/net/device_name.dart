import 'package:Cephal/sync/net/device_identity.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The name of this device that the others see once paired (FR-12.7): the
/// computer's name unless the user gave another. It travels only inside the
/// encrypted pairing, so a new name reaches the devices paired after it.
class DeviceName {
  DeviceName._();
  static final DeviceName instance = DeviceName._();

  static const _key = 'sync_device_name';
  static const maxLength = 40;

  String? _custom;

  /// The name in use.
  String get value {
    final custom = _custom?.trim() ?? '';
    return custom.isEmpty ? DeviceIdentity.defaultName : custom;
  }

  /// Whether the user chose the name.
  bool get isCustom => (_custom?.trim() ?? '').isNotEmpty;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _custom = prefs.getString(_key);
    } catch (e) {
      debugPrint('Reading the device name failed: $e');
    }
  }

  /// Sets the name; empty or null goes back to the computer's name.
  Future<void> set(String? name) async {
    final trimmed = name?.trim() ?? '';
    final cut =
        trimmed.length > maxLength ? trimmed.substring(0, maxLength) : trimmed;
    _custom = cut.isEmpty ? null : cut;
    final prefs = await SharedPreferences.getInstance();
    if (_custom == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, _custom!);
    }
  }
}
