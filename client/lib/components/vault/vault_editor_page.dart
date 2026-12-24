import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/one_time_code.dart';
import 'package:Cephal/vault/password_generator.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// Adds an item of [kind] to the vault, or changes [item].
class VaultEditorPage extends StatefulWidget {
  const VaultEditorPage({
    super.key,
    required this.vault,
    required this.kind,
    this.item,
  });

  final Vault vault;
  final VaultItemKind kind;
  final VaultItem? item;

  @override
  State<VaultEditorPage> createState() => _VaultEditorPageState();
}

class _VaultEditorPageState extends State<VaultEditorPage> {
  late final _fields = {
    'name': TextEditingController(text: _before.name),
    'urls': TextEditingController(text: _before.urls.join('\n')),
    'username': TextEditingController(text: _before.username),
    // A new login starts with a password nobody could guess.
    'password': TextEditingController(
      text: _isNew ? const PasswordGenerator().make() : _before.password,
    ),
    'totp': TextEditingController(text: _before.totp),
    'note': TextEditingController(text: _before.note),
  };
  late final Map<String, String> _start = {
    for (final MapEntry(:key, :value) in _fields.entries) key: value.text,
  };
  late var _showPassword = _isNew;
  var _saving = false;
  String? _nameError;
  String? _totpError;

  VaultData get _before => widget.item?.data ?? const VaultData({});
  bool get _login => widget.kind == VaultItemKind.login;
  bool get _isNew => widget.item == null && _login;

  bool get _changed =>
      _fields.entries.any((e) => e.value.text != _start[e.key]);

  @override
  void initState() {
    super.initState();
    // Read now: it is what a change is told from.
    _start;
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Object _value(String key) =>
      key == 'urls'
          ? [
            for (final line in _fields[key]!.text.split('\n'))
              if (line.trim().isNotEmpty) line.trim(),
          ]
          : key == 'password' || key == 'note'
          ? _fields[key]!.text
          : _fields[key]!.text.trim();

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final totp = _fields['totp']!.text.trim();
    setState(() {
      _nameError =
          _fields['name']!.text.trim().isEmpty
              ? l10n.vaultFieldNameMissing
              : null;
      _totpError =
          totp.isNotEmpty && OneTimeCode.parse(totp) == null
              ? l10n.vaultFieldTotpBad
              : null;
    });
    if (_nameError != null || _totpError != null || _saving) return;
    setState(() => _saving = true);
    try {
      final item = widget.item;
      if (item == null) {
        final data = const VaultData({}).copyWith({
          'kind': widget.kind.name,
          for (final key in _fields.keys)
            if (_login || key == 'name' || key == 'note') key: _value(key),
        });
        final id = await widget.vault.add(data);
        if (mounted) Navigator.pop(context, id);
        return;
      } else {
        // Only what was changed here: another device may have changed the
        // rest meanwhile.
        final changed = {
          for (final MapEntry(:key, :value) in _fields.entries)
            if (value.text != _start[key]) key: _value(key),
        };
        if (changed.isNotEmpty) await widget.vault.change(item.id, changed);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      debugPrint('Saving in the vault failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(vaultErrorText(l10n, e))));
    }
  }

  Future<void> _generate() async {
    final made = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _GeneratorSheet(),
    );
    if (made == null) return;
    setState(() {
      _fields['password']!.text = made;
      _showPassword = true;
    });
  }

  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.vaultLeave),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l10n.vaultLeaveYes),
              ),
            ],
          ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return VaultFrame(
      vault: widget.vault,
      child: PopScope(
        canPop: !_changed || _saving,
        onPopInvokedWithResult: (didPop, _) {
          // Locked, the page goes without a question.
          if (!didPop && widget.vault.state == VaultState.open) _leave();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(_login ? l10n.vaultLogin : l10n.vaultNote),
            actions: [
              FilledButton(
                key: const ValueKey('vault-save'),
                onPressed: _saving ? null : _save,
                child: Text(l10n.vaultSave),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _text(
                'name',
                l10n.vaultFieldName,
                hint: _login ? l10n.vaultFieldNameHint : null,
                error: _nameError,
                autofocus: widget.item == null,
                capitals: true,
              ),
              if (_login) ...[
                _text(
                  'username',
                  l10n.vaultFieldUser,
                  keyboard: TextInputType.emailAddress,
                ),
                _text(
                  'password',
                  l10n.vaultFieldPassword,
                  obscure: !_showPassword,
                  suffix: IconButton(
                    key: const ValueKey('vault-editor-show'),
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    tooltip: _showPassword ? l10n.vaultHide : l10n.vaultShow,
                    onPressed:
                        () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('vault-generate'),
                    icon: const Icon(Icons.casino_outlined, size: 20),
                    label: Text(l10n.vaultGenerate),
                    onPressed: _generate,
                  ),
                ),
                const SizedBox(height: 8),
                _text(
                  'urls',
                  l10n.vaultFieldSite,
                  hint: 'example.com',
                  keyboard: TextInputType.url,
                ),
                _text(
                  'totp',
                  l10n.vaultFieldTotp,
                  helper: l10n.vaultFieldTotpHint,
                  error: _totpError,
                ),
              ],
              _text(
                'note',
                _login ? l10n.vaultFieldNote : l10n.vaultFieldSecret,
                lines: _login ? 3 : 8,
                capitals: _login,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _text(
    String key,
    String label, {
    String? hint,
    String? helper,
    String? error,
    bool autofocus = false,
    bool obscure = false,
    bool capitals = false,
    int lines = 1,
    Widget? suffix,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: ValueKey('vault-field-$key'),
      controller: _fields[key],
      autofocus: autofocus,
      obscureText: obscure,
      // Nothing of a secret in the keyboard's own dictionary.
      autocorrect: capitals,
      enableSuggestions: capitals,
      textCapitalization:
          capitals ? TextCapitalization.sentences : TextCapitalization.none,
      minLines: obscure ? null : lines,
      maxLines: obscure ? 1 : (lines == 1 ? 1 : 12),
      keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        errorText: error,
        alignLabelWithHint: true,
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onChanged: (_) => setState(() {}),
    ),
  );
}

/// Makes passwords until one is chosen.
class _GeneratorSheet extends StatefulWidget {
  const _GeneratorSheet();

  @override
  State<_GeneratorSheet> createState() => _GeneratorSheetState();
}

class _GeneratorSheetState extends State<_GeneratorSheet> {
  var _length = 20;
  var _symbols = true;
  late var _made = _make();

  String _make() =>
      PasswordGenerator(length: _length, symbols: _symbols).make();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.vaultGenerate, style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _made,
                key: const ValueKey('vault-made'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.vaultGenerateLength(_length)),
            Slider(
              min: PasswordGenerator.minLength.toDouble(),
              max: 40,
              divisions: 40 - PasswordGenerator.minLength,
              value: _length.toDouble(),
              onChanged:
                  (value) => setState(() {
                    _length = value.round();
                    _made = _make();
                  }),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.vaultGenerateSymbols),
              value: _symbols,
              onChanged:
                  (value) => setState(() {
                    _symbols = value;
                    _made = _make();
                  }),
            ),
            const SizedBox(height: 8),
            VaultButton(
              label: l10n.vaultGenerateAnother,
              main: false,
              icon: Icons.refresh,
              onPressed: () => setState(() => _made = _make()),
            ),
            VaultButton(
              key: const ValueKey('vault-made-use'),
              label: l10n.vaultGenerateUse,
              onPressed: () => Navigator.pop(context, _made),
            ),
          ],
        ),
      ),
    );
  }
}
