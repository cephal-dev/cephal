import 'package:Cephal/components/vault/vault_open.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// Chooses an item of the vault to put in a note (FR-11.17, `/secret`), or
/// makes one.
class VaultPickPage extends StatefulWidget {
  const VaultPickPage({super.key, required this.vault});

  final Vault vault;

  /// The id of the item chosen, the vault being opened first; null when the
  /// user gave up.
  static Future<String?> pick(BuildContext context) async {
    final vault = Vault.current;
    if (vault == null || !await openVault(context) || !context.mounted) {
      return null;
    }
    return VaultFrame.push<String>(context, VaultPickPage(vault: vault));
  }

  @override
  State<VaultPickPage> createState() => _VaultPickPageState();
}

class _VaultPickPageState extends State<VaultPickPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final id = await addToVault(context, widget.vault);
    if (id != null && mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return VaultFrame(
      vault: widget.vault,
      child: ListenableBuilder(
        listenable: widget.vault,
        builder: (context, _) {
          final shown = searchVault(widget.vault.items, _search.text);
          return Scaffold(
            appBar: AppBar(title: Text(l10n.secretPick)),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                  child: VaultSearchField(
                    controller: _search,
                    onChanged: () => setState(() {}),
                  ),
                ),
                ListTile(
                  key: const ValueKey('secret-new'),
                  leading: const SizedBox.square(
                    dimension: 40,
                    child: Icon(Icons.add),
                  ),
                  title: Text(l10n.secretNew),
                  onTap: _new,
                ),
                for (final item in shown)
                  ListTile(
                    key: ValueKey('secret-pick-${item.id}'),
                    leading: VaultLetter(item: item),
                    title: Text(
                      item.data.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      item.data.kind == VaultItemKind.login
                          ? item.data.username
                          : l10n.vaultNote,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.pop(context, item.id),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
