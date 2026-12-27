import 'package:Cephal/editor/rich_text_editor.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/utils/inline_styles.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// What can be done with a selection over several blocks made with a finger
/// (FR-3.34), at the bottom of the note, in the place of what is added to it.
/// Every action has its name; the styles take the place of the others.
class RangeBar extends StatefulWidget {
  const RangeBar({super.key, required this.editor});

  final RichTextEditorState? Function() editor;

  @override
  State<RangeBar> createState() => _RangeBarState();
}

class _RangeBarState extends State<RangeBar> {
  bool _styles = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final system = MaterialLocalizations.of(context);

    Widget action(
      String key,
      IconData icon,
      String label,
      void Function(RichTextEditorState editor) act,
    ) => _BarButton(
      key: ValueKey('range-$key'),
      icon: icon,
      label: label,
      onTap: () {
        final editor = widget.editor();
        if (editor != null) act(editor);
      },
    );
    Widget style(String key, IconData icon, String label, String marker) =>
        action(key, icon, label, (e) => e.styleRange(marker));

    final buttons =
        _styles
            ? [
              _BarButton(
                key: const ValueKey('range-back'),
                icon: Icons.arrow_back,
                label: system.backButtonTooltip,
                onTap: () => setState(() => _styles = false),
              ),
              style(
                'bold',
                Icons.format_bold,
                l10n.styleBold,
                InlineStyles.bold,
              ),
              style(
                'italic',
                Icons.format_italic,
                l10n.styleItalic,
                InlineStyles.italic,
              ),
              style(
                'strike',
                Icons.format_strikethrough,
                l10n.styleStrike,
                InlineStyles.strike,
              ),
              style(
                'highlight',
                Icons.border_color_outlined,
                l10n.styleHighlight,
                InlineStyles.highlight,
              ),
              style('code', Icons.code, l10n.styleCode, InlineStyles.code),
            ]
            : [
              action(
                'cut',
                Icons.content_cut,
                system.cutButtonLabel,
                (e) => unawaited(e.cutRange()),
              ),
              action(
                'copy',
                Icons.content_copy,
                system.copyButtonLabel,
                (e) => unawaited(e.copyRangeAndEnd()),
              ),
              action(
                'paste',
                Icons.content_paste,
                system.pasteButtonLabel,
                (e) => unawaited(e.pasteOverRange()),
              ),
              action(
                'delete',
                Icons.delete_outline,
                l10n.delete,
                (e) => unawaited(e.deleteRange()),
              ),
              _BarButton(
                key: const ValueKey('range-styles'),
                icon: Icons.text_format,
                label: l10n.selectionStyle,
                onTap: () => setState(() => _styles = true),
              ),
            ];

    // A tap here is not one outside of the text: the keyboard stays.
    return TextFieldTapRegion(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Row(
                children: [for (final b in buttons) Expanded(child: b)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  static const _height = 52.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      child: InkWell(
        // The focus stays in the note: losing it would end the selection.
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: _height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: 2),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
