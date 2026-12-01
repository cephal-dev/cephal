import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/editor/slash_commands.dart';

import 'package:material_ui/material_ui.dart';

/// The `/` menu (FR-3.16): block types to switch to, and image / PDF to
/// insert. The editor owns the selection so the arrow keys and Enter, which
/// the text field would otherwise take, can drive it.
class SlashMenuOverlay extends StatelessWidget {
  final List<SlashCommand> commands;
  final int selected;
  final void Function(SlashCommand command) onSelect;

  const SlashMenuOverlay({
    super.key,
    required this.commands,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (commands.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300, maxHeight: 300),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: commands.length,
            itemBuilder: (context, index) {
              final l10n = AppLocalizations.of(context);
              final c = commands[index];
              return ListTile(
                dense: true,
                selected: index == selected,
                selectedTileColor: scheme.primaryContainer.withValues(
                  alpha: 0.5,
                ),
                leading: Icon(c.icon, size: 20),
                title: Text(c.label(l10n)),
                subtitle: Text(
                  c.hint(l10n),
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => onSelect(c),
              );
            },
          ),
        ),
      ),
    );
  }
}
