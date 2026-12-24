import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/secure_window.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_clipboard.dart';
import 'package:Cephal/vault/vault_errors.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What the screens of the vault (FR-11.17) share.

/// [e] as a sentence, whatever was thrown.
String vaultErrorText(AppLocalizations l10n, Object e) => switch (e) {
  VaultException(error: VaultError.wrongKey) => l10n.vaultWrongCode,
  VaultException(error: VaultError.badRecoveryKey) => l10n.vaultBadSheet,
  VaultException(error: VaultError.keyLost) => l10n.vaultKeyLost,
  VaultException(error: VaultError.noKeyring) => l10n.vaultNoKeyring,
  VaultException(error: VaultError.damaged) => l10n.vaultDamaged,
  VaultException(error: VaultError.newer) => l10n.vaultNewer,
  _ => l10n.vaultFailed,
};

/// Around every page of the vault: what the user does keeps it open, Android
/// hides it from the recent apps and from screenshots, iOS from its app
/// switcher. A page that needs the vault [open] leaves when it locks.
class VaultFrame extends StatefulWidget {
  const VaultFrame({
    super.key,
    required this.vault,
    required this.child,
    this.open = true,
  });

  final Vault vault;
  final Widget child;
  final bool open;

  /// The name of the route of the vault's first page.
  static const route = 'vault';

  /// The name of the others.
  static const _page = 'vault-page';

  static Future<T?> push<T>(BuildContext context, Widget page) =>
      Navigator.of(context).push<T>(
        MaterialPageRoute(
          settings: const RouteSettings(name: _page),
          builder: (_) => page,
        ),
      );

  @override
  State<VaultFrame> createState() => _VaultFrameState();
}

class _VaultFrameState extends State<VaultFrame> with WidgetsBindingObserver {
  var _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.vault.addListener(_follow);
    HardwareKeyboard.instance.addHandler(_onKey);
    SecureWindow.set(this, true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.vault.removeListener(_follow);
    HardwareKeyboard.instance.removeHandler(_onKey);
    SecureWindow.set(this, false);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    widget.vault.onUse?.call();
    return false;
  }

  void _follow() {
    if (!widget.open || widget.vault.state == VaultState.open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Down to the vault's first page, or to the note one of its pages was
      // opened from; with the dialogs above them.
      Navigator.of(context).popUntil(
        (route) =>
            route.isFirst ||
            (route is PageRoute && route.settings.name != VaultFrame._page),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final covered = Platform.isIOS && state != AppLifecycleState.resumed;
    if (covered != _covered) setState(() => _covered = covered);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => widget.vault.onUse?.call(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_covered) ColoredBox(color: Theme.of(context).colorScheme.surface),
      ],
    ),
  );
}

/// A page that says one thing: an icon, a title, a few lines, then what can be
/// done.
class VaultMessage extends StatelessWidget {
  const VaultMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.children = const [],
  });

  final IconData icon;
  final String title;
  final String? body;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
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
                  child: Icon(icon, size: 34, color: scheme.onPrimaryContainer),
                ),
                const SizedBox(height: 20),
                Text(
                  title,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                if (body case final body?) ...[
                  const SizedBox(height: 8),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A button as wide as the text above it.
class VaultButton extends StatelessWidget {
  const VaultButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.main = true,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, textAlign: TextAlign.center);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
    final icon = this.icon == null ? null : Icon(this.icon, size: 20);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child:
          main
              ? FilledButton.icon(
                style: style,
                onPressed: onPressed,
                icon: icon,
                label: text,
              )
              : TextButton.icon(
                style: style,
                onPressed: onPressed,
                icon: icon,
                label: text,
              ),
    );
  }
}

/// A card that says something at the top of a page, with its buttons.
class VaultNotice extends StatelessWidget {
  const VaultNotice({
    super.key,
    required this.icon,
    required this.text,
    this.hint,
    this.actions = const [],
    this.strong = false,
  });

  final IconData icon;
  final String text;
  final String? hint;
  final List<Widget> actions;

  /// Something is asked of the user.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (back, front) =
        strong
            ? (scheme.secondaryContainer, scheme.onSecondaryContainer)
            : (scheme.surfaceContainerHigh, scheme.onSurface);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 22, color: front),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(color: front),
                    ),
                    if (hint case final hint?)
                      Text(
                        hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: front.withValues(alpha: 0.8),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: actions,
              ),
            ),
        ],
      ),
    );
  }
}

/// Copies [text] and says so.
Future<void> copyFromVault(
  BuildContext context,
  String text, {
  required bool secret,
}) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  await VaultClipboard.copy(text, secret: secret);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(secret ? l10n.vaultCopiedSecret : l10n.vaultCopied),
        duration: const Duration(seconds: 2),
      ),
    );
}

/// Asks for a new code, twice; null when given up.
Future<String?> askNewVaultCode(BuildContext context) => showDialog<String>(
  context: context,
  builder: (_) => const _NewCodeDialog(),
);

class _NewCodeDialog extends StatefulWidget {
  const _NewCodeDialog();

  @override
  State<_NewCodeDialog> createState() => _NewCodeDialogState();
}

class _NewCodeDialogState extends State<_NewCodeDialog> {
  final _code = TextEditingController();
  final _again = TextEditingController();
  String? _codeError;
  String? _againError;

  @override
  void dispose() {
    _code.dispose();
    _again.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _codeError =
          DeviceKeys.isValidCode(_code.text) ? null : l10n.vaultCodeShort;
      _againError =
          _codeError == null && _again.text != _code.text
              ? l10n.vaultCodeDiffers
              : null;
    });
    if (_codeError == null && _againError == null) {
      Navigator.pop(context, _code.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.vaultCodeTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.vaultCodeHint),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('vault-new-code'),
              controller: _code,
              autofocus: true,
              obscureText: true,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.vaultCode,
                errorText: _codeError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('vault-new-code-again'),
              controller: _again,
              obscureText: true,
              decoration: InputDecoration(
                labelText: l10n.vaultCodeAgain,
                errorText: _againError,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('vault-new-code-ok'),
          onPressed: _submit,
          child: Text(l10n.vaultContinue),
        ),
      ],
    );
  }
}

/// How this device will keep the key: by itself on a phone that can, else
/// behind a code asked now. Null when the user gave up.
Future<VaultKeep?> askHowToKeep(BuildContext context, Vault vault) async {
  final reason = AppLocalizations.of(context).vaultReason;
  if (await vault.keys.canUseDevice) return KeepWithDevice(reason: reason);
  if (!context.mounted) return null;
  final code = await askNewVaultCode(context);
  return code == null ? null : KeepWithCode(code);
}
