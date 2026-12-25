import 'package:Cephal/vault/fill/fill.dart';
import 'package:flutter/services.dart';

/// What an app or a page asks: to be filled, or that what was typed in it be
/// saved.
class FillRequest {
  const FillRequest({
    required this.target,
    required this.wantsUsername,
    required this.wantsPassword,
    this.typed,
  });

  /// Null when it says nothing usable.
  static FillRequest? parse(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final target = FillTarget.parse(json);
    if (target == null) return null;
    final password = json['password'];
    final username = json['username'];
    final saves = json['mode'] == 'save';
    // What was typed is gone: Android stopped Cephal meanwhile.
    if (saves && (password is! String || password.isEmpty)) return null;
    return FillRequest(
      target: target,
      wantsUsername: json['wantsUsername'] == true,
      wantsPassword: json['wantsPassword'] == true,
      typed:
          saves && password is String
              ? (
                username: username is String ? username : '',
                password: password,
              )
              : null,
    );
  }

  final FillTarget target;

  /// The fields there are to fill.
  final bool wantsUsername;
  final bool wantsPassword;

  /// What was typed, to save; null when something is to be filled.
  final ({String username, String password})? typed;

  /// Never what was typed: this may end in a log.
  @override
  String toString() => 'FillRequest(${typed == null ? 'fill' : 'save'})';
}

/// The phone's side of the filling screen (`VaultFillActivity.kt`).
class FillHost {
  FillHost() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'request') onRequest?.call(_read(call.arguments));
    });
  }

  static const _channel = MethodChannel('cephal/vault_fill');

  /// Another use of the screen, which is kept while the vault is open.
  void Function(FillRequest? request)? onRequest;

  static FillRequest? _read(Object? json) => FillRequest.parse(json);

  /// What the screen was opened for.
  Future<FillRequest?> first() async =>
      _read(await _channel.invokeMethod<Object?>('first'));

  /// Gives the page what to fill, and closes the screen.
  Future<void> fill({required String username, required String password}) =>
      _channel.invokeMethod<void>('fill', {
        'username': username,
        'password': password,
      });

  /// Closes the screen; the phone shows [message] over what comes back.
  Future<void> close({String? message}) =>
      _channel.invokeMethod<void>('close', message);

  /// Opens Cephal itself.
  Future<void> openApp() => _channel.invokeMethod<void>('openApp');

  /// The vault is locked: nothing is worth keeping in memory.
  Future<void> release() => _channel.invokeMethod<void>('release');
}
