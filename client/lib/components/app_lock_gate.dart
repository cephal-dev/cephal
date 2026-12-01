import 'dart:async';
import 'dart:io';

import 'package:Cephal/components/backup_actions.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:Cephal/services/task_reminders.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

/// Puts the lock screen over the whole app while [AppLockService] is
/// locked (FR-11.11), and follows the app going to the background and coming
/// back. Placed in `MaterialApp.builder`, so it also covers dialogs and
/// pages. The app under it stays built, so nothing typed is lost, but it
/// gets no pointer, focus or accessibility events.
///
/// On iOS the app is also hidden while it is inactive, so the app switcher
/// shows a blank page; Android does the same with FLAG_SECURE (see
/// `AppLockService`).
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _obscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = context.read<AppLockService>();
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        lock.onBackground();
      case AppLifecycleState.resumed:
        lock.onForeground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
    // iOS takes its app switcher picture while inactive. Desktop windows go
    // inactive when another window is clicked: no cover there.
    final obscured =
        Platform.isIOS && lock.enabled && state != AppLifecycleState.resumed;
    if (obscured != _obscured) setState(() => _obscured = obscured);
  }

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<AppLockService>();
    final locked = lock.locked;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: locked,
          child: ExcludeFocus(
            excluding: locked,
            child: IgnorePointer(ignoring: locked, child: widget.child),
          ),
        ),
        if (locked) const _LockNavigator(),
        if (_obscured && !locked)
          ColoredBox(color: Theme.of(context).colorScheme.surface),
      ],
    );
  }
}

/// The lock screen has its own navigator: it sits above the app's one, and
/// its dialogs (forgotten code) need a route to open in.
class _LockNavigator extends StatelessWidget {
  const _LockNavigator();

  @override
  Widget build(BuildContext context) => HeroControllerScope.none(
    child: Navigator(
      onGenerateRoute:
          (_) => PageRouteBuilder<void>(
            pageBuilder: (_, __, ___) => const LockScreen(),
            transitionDuration: Duration.zero,
          ),
    ),
  );
}

/// The code (and biometrics) asked while the app is locked.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _error;
  bool _busy = false;
  bool _askedBiometrics = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      // The wait after wrong codes counts down.
      if (mounted && context.read<AppLockService>().waitUntil != null) {
        setState(() {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoBiometrics());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _autoBiometrics();
  }

  /// Offers the biometrics once by itself, when the app is in front.
  void _autoBiometrics() {
    if (_askedBiometrics || !mounted) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (!context.read<AppLockService>().canUseBiometrics) return;
    _askedBiometrics = true;
    _biometrics();
  }

  Future<void> _biometrics() async {
    final reason = AppLocalizations.of(context).lockBiometricReason;
    await context.read<AppLockService>().unlockWithBiometrics(reason);
  }

  Future<void> _submit() async {
    final code = _controller.text;
    if (code.isEmpty || _busy) return;
    setState(() => _busy = true);
    final result = await context.read<AppLockService>().unlock(code);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = false;
      _controller.clear();
      _error = result == UnlockResult.wrong ? l10n.lockWrongCode : null;
    });
    _focus.requestFocus();
  }

  Future<void> _forgot() async {
    final l10n = AppLocalizations.of(context);
    final restore = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(l10n.lockForgotTitle),
            content: Text(l10n.lockForgotBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey('lock-restore'),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.lockRestore),
              ),
            ],
          ),
    );
    if (restore != true || !mounted) return;
    final lock = context.read<AppLockService>();
    await BackupActions.restoreThen(context, () async {
      await lock.dataReplaced();
      TaskReminders.requestResync();
    });
  }

  static String _countdown(Duration left) {
    final seconds = left.inSeconds + 1;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lock = context.watch<AppLockService>();
    final waitUntil = lock.waitUntil;
    final waiting = waitUntil != null;
    final message =
        waiting
            ? l10n.lockWait(_countdown(waitUntil.difference(DateTime.now())))
            : _error;

    return Scaffold(
      key: const ValueKey('lock-screen'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Icon(
                      Icons.lock_outline,
                      size: 34,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    l10n.lockTitle,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('lock-code'),
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    enabled: !waiting && !_busy,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(
                        AppLockService.maxCodeLength,
                      ),
                    ],
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      letterSpacing: 8,
                    ),
                    decoration: InputDecoration(
                      hintText: l10n.lockEnterCode,
                      hintStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0,
                      ),
                      filled: true,
                      fillColor: scheme.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  SizedBox(
                    height: 44,
                    child: Center(
                      child:
                          message == null
                              ? null
                              : Text(
                                message,
                                key: const ValueKey('lock-message'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.error,
                                ),
                              ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('lock-unlock'),
                      onPressed: waiting || _busy ? null : _submit,
                      child: Text(l10n.lockUnlock),
                    ),
                  ),
                  if (lock.canUseBiometrics) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('lock-biometrics'),
                        icon: const Icon(Icons.fingerprint),
                        label: Text(l10n.lockUseBiometrics),
                        onPressed: _biometrics,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextButton(
                    key: const ValueKey('lock-forgot'),
                    onPressed: _forgot,
                    child: Text(l10n.lockForgot),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
