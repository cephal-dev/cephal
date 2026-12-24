import 'dart:io';
import 'dart:math';

import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/recovery_sheet.dart';
import 'package:Cephal/vault/vault.dart';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The recovery sheet (vault design §5.3): the key, shown this once, saved to
/// print or copied by hand, then a part of it typed back.
class VaultSheetPage extends StatefulWidget {
  const VaultSheetPage({
    super.key,
    required this.vault,
    required this.recovery,
    this.random,
  });

  final Vault vault;
  final RecoveryKey recovery;

  /// Chooses the group asked, in tests.
  final Random? random;

  static const _doneKey = 'vault.sheet_done';

  /// Whether the user put a sheet away: the vault page asks until then.
  static Future<bool> get isDone async =>
      (await SharedPreferences.getInstance()).getBool(_doneKey) ?? true;

  static Future<void> setDone(bool done) async =>
      (await SharedPreferences.getInstance()).setBool(_doneKey, done);

  /// Shows [recovery]; what it opens stays to be put away until the end.
  static Future<void> show(
    BuildContext context,
    Vault vault,
    RecoveryKey recovery,
  ) async {
    await setDone(false);
    if (!context.mounted) return;
    await VaultFrame.push<void>(
      context,
      VaultSheetPage(vault: vault, recovery: recovery),
    );
  }

  @override
  State<VaultSheetPage> createState() => _VaultSheetPageState();
}

class _VaultSheetPageState extends State<VaultSheetPage> {
  late final List<String> _groups = '${widget.recovery}'.split('-');
  late final int _asked = (widget.random ?? Random.secure()).nextInt(
    _groups.length,
  );
  final _typed = TextEditingController();
  var _checking = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final bytes = RecoverySheet.pdf(
      title: l10n.vaultPdfTitle,
      body: [l10n.vaultPdfBody],
      key: '${widget.recovery}',
      notes: [
        l10n.vaultPdfHow,
        l10n.vaultPdfAlone,
        l10n.vaultPdfDate(DateFormat.yMMMMd(locale).format(DateTime.now())),
      ],
    );
    try {
      final phone = Platform.isAndroid || Platform.isIOS;
      final path = await FilePicker.saveFile(
        dialogTitle: l10n.vaultSheetSave,
        fileName: l10n.vaultSheetFile,
        type: phone ? FileType.any : FileType.custom,
        allowedExtensions: phone ? null : const ['pdf'],
        // The pickers of phones write the bytes themselves.
        bytes: phone ? bytes : null,
      );
      if (path == null) return;
      if (!phone) await File(path).writeAsBytes(bytes, flush: true);
      messenger.showSnackBar(SnackBar(content: Text(l10n.vaultSheetSaved)));
    } catch (e) {
      debugPrint('Saving the recovery sheet failed: ${e.runtimeType}');
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.vaultSheetSaveFailed)),
      );
    }
  }

  Future<void> _check() async {
    final l10n = AppLocalizations.of(context);
    // Read as the whole key is: small letters, O for 0, I and L for 1.
    final typed = _typed.text
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    if (typed != _groups[_asked]) {
      setState(() => _error = l10n.vaultSheetCheckWrong);
      return;
    }
    await VaultSheetPage.setDone(true);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.vaultSheetReady)));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return VaultFrame(
      vault: widget.vault,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(
            _checking ? l10n.vaultSheetCheckTitle : l10n.vaultSheetTitle,
          ),
          actions: [
            TextButton(
              key: const ValueKey('vault-sheet-later'),
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.vaultSheetLater),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: _checking ? _checkBody(l10n) : _keyBody(l10n),
      ),
    );
  }

  Widget _keyBody(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return VaultMessage(
      icon: Icons.description_outlined,
      title: l10n.vaultSheetTitle,
      body: l10n.vaultSheetBody,
      children: [
        Container(
          key: const ValueKey('vault-sheet-key'),
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              for (final (i, group) in _groups.indexed)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      group,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontFamily: 'monospace',
                        fontFamilyFallback: const ['Courier'],
                        letterSpacing: 2,
                      ),
                    ),
                    Text(
                      '${i + 1}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        VaultButton(
          key: const ValueKey('vault-sheet-save'),
          icon: Icons.print_outlined,
          label: l10n.vaultSheetSave,
          main: false,
          onPressed: _save,
        ),
        VaultButton(
          key: const ValueKey('vault-sheet-done'),
          label: l10n.vaultSheetDone,
          onPressed: () => setState(() => _checking = true),
        ),
      ],
    );
  }

  Widget _checkBody(AppLocalizations l10n) => VaultMessage(
    icon: Icons.fact_check_outlined,
    title: l10n.vaultSheetCheck(_asked + 1),
    children: [
      TextField(
        key: const ValueKey('vault-sheet-group'),
        controller: _typed,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.characters,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(letterSpacing: 4),
        decoration: InputDecoration(errorText: _error),
        onSubmitted: (_) => _check(),
      ),
      const SizedBox(height: 16),
      VaultButton(
        key: const ValueKey('vault-sheet-check'),
        label: l10n.vaultContinue,
        onPressed: _check,
      ),
      VaultButton(
        label: l10n.vaultSheetCheckBack,
        main: false,
        onPressed:
            () => setState(() {
              _checking = false;
              _error = null;
              _typed.clear();
            }),
      ),
    ],
  );
}
