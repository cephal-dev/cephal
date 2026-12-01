import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/app_lock_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

/// The settings of the app lock (FR-11.11): on / off, the code, the delay
/// before it locks again, biometrics. Turning it off, changing the code and
/// turning biometrics on first ask for the current code.
class AppLockSettingsPage extends StatelessWidget {
  const AppLockSettingsPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const AppLockSettingsPage()));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final lock = context.watch<AppLockService>();
    final on = lock.enabled;

    String delayLabel(LockDelay d) => switch (d) {
      LockDelay.immediately => l10n.lockDelayImmediately,
      LockDelay.oneMinute => l10n.lockDelayOneMinute,
      LockDelay.fiveMinutes => l10n.lockDelayFiveMinutes,
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.lockMenu)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            key: const ValueKey('lock-switch'),
            title: Text(l10n.lockSwitch),
            subtitle: Text(l10n.lockSwitchHint),
            value: on,
            onChanged: (value) => value ? _turnOn(context) : _turnOff(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(
              l10n.lockNotice,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (on) ...[
            const Divider(),
            ListTile(
              key: const ValueKey('lock-change-code'),
              leading: const Icon(Icons.password),
              title: Text(l10n.lockChangeCode),
              onTap: () => _changeCode(context),
            ),
            SwitchListTile(
              key: const ValueKey('lock-biometrics-switch'),
              secondary: const Icon(Icons.fingerprint),
              title: Text(l10n.lockBiometrics),
              subtitle:
                  lock.biometricsAvailable
                      ? null
                      : Text(l10n.lockBiometricsUnavailable),
              value: lock.biometricsEnabled && lock.biometricsAvailable,
              onChanged:
                  lock.biometricsAvailable
                      ? (value) => _setBiometrics(context, value)
                      : null,
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                l10n.lockDelayTitle,
                style: theme.textTheme.titleSmall,
              ),
            ),
            RadioGroup<LockDelay>(
              groupValue: lock.delay,
              onChanged: (d) {
                if (d != null) lock.setDelay(d);
              },
              child: Column(
                children: [
                  for (final d in LockDelay.values)
                    RadioListTile<LockDelay>(
                      key: ValueKey('lock-delay-${d.name}'),
                      value: d,
                      title: Text(delayLabel(d)),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static void _tell(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _turnOn(BuildContext context) async {
    final code = await CodeDialogs.newCode(context);
    if (code == null || !context.mounted) return;
    await context.read<AppLockService>().setCode(code);
    if (context.mounted)
      _tell(context, AppLocalizations.of(context).lockEnabled);
  }

  Future<void> _turnOff(BuildContext context) async {
    if (!await CodeDialogs.currentCode(context) || !context.mounted) return;
    await context.read<AppLockService>().disable();
    if (context.mounted) {
      _tell(context, AppLocalizations.of(context).lockDisabled);
    }
  }

  Future<void> _changeCode(BuildContext context) async {
    if (!await CodeDialogs.currentCode(context) || !context.mounted) return;
    final code = await CodeDialogs.newCode(context);
    if (code == null || !context.mounted) return;
    await context.read<AppLockService>().setCode(code);
    if (context.mounted) {
      _tell(context, AppLocalizations.of(context).lockCodeChanged);
    }
  }

  Future<void> _setBiometrics(BuildContext context, bool on) async {
    if (on && (!await CodeDialogs.currentCode(context) || !context.mounted)) {
      return;
    }
    await context.read<AppLockService>().setBiometrics(on);
  }
}

/// The dialogs that ask for a code.
class CodeDialogs {
  CodeDialogs._();

  /// Asks for a new code twice; null when cancelled.
  static Future<String?> newCode(BuildContext context) => showDialog<String>(
    context: context,
    builder: (_) => const _NewCodeDialog(),
  );

  /// Asks for the current code; true once it is right.
  static Future<bool> currentCode(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => const _CurrentCodeDialog(),
      ) ??
      false;
}

TextField _codeField({
  Key? key,
  required TextEditingController controller,
  required String label,
  String? helper,
  String? error,
  bool autofocus = false,
  ValueChanged<String>? onSubmitted,
}) => TextField(
  key: key,
  controller: controller,
  autofocus: autofocus,
  obscureText: true,
  keyboardType: TextInputType.number,
  inputFormatters: [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(AppLockService.maxCodeLength),
  ],
  decoration: InputDecoration(
    labelText: label,
    helperText: helper,
    errorText: error,
  ),
  onSubmitted: onSubmitted,
);

class _NewCodeDialog extends StatefulWidget {
  const _NewCodeDialog();

  @override
  State<_NewCodeDialog> createState() => _NewCodeDialogState();
}

class _NewCodeDialogState extends State<_NewCodeDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  String? _firstError;
  String? _secondError;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _firstError =
          AppLockService.isValidCode(_first.text)
              ? null
              : l10n.lockCodeInvalid(
                AppLockService.minCodeLength,
                AppLockService.maxCodeLength,
              );
      _secondError =
          _firstError == null && _first.text != _second.text
              ? l10n.lockCodesDiffer
              : null;
    });
    if (_firstError == null && _secondError == null) {
      Navigator.pop(context, _first.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.lockChooseCode),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _codeField(
            key: const ValueKey('new-code'),
            controller: _first,
            label: l10n.lockChooseCode,
            helper: l10n.lockCodeHint(
              AppLockService.minCodeLength,
              AppLockService.maxCodeLength,
            ),
            error: _firstError,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          _codeField(
            key: const ValueKey('new-code-again'),
            controller: _second,
            label: l10n.lockCodeAgain,
            error: _secondError,
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('new-code-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

class _CurrentCodeDialog extends StatefulWidget {
  const _CurrentCodeDialog();

  @override
  State<_CurrentCodeDialog> createState() => _CurrentCodeDialogState();
}

class _CurrentCodeDialogState extends State<_CurrentCodeDialog> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final lock = context.read<AppLockService>();
    final result = await lock.check(_code.text);
    if (!mounted) return;
    if (result == UnlockResult.unlocked) {
      Navigator.pop(context, true);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final until = lock.waitUntil;
    setState(() {
      _busy = false;
      _code.clear();
      _error =
          until == null
              ? l10n.lockWrongCode
              : l10n.lockWait(
                '${until.difference(DateTime.now()).inSeconds + 1} s',
              );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.lockCurrentCode),
      content: _codeField(
        key: const ValueKey('current-code'),
        controller: _code,
        label: l10n.lockCurrentCode,
        error: _error,
        autofocus: true,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('current-code-next'),
          onPressed: _busy ? null : _submit,
          child: Text(l10n.lockNext),
        ),
      ],
    );
  }
}
