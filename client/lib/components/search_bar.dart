import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/property_filter.dart';
import 'package:material_ui/material_ui.dart';

/// Search field where tag filters (FR-6.5) and property filters (FR-2.9)
/// sit as removable chips in front of the text. Typing `#` suggests tags and
/// `key:` suggests values, see `TagSuggestions`.
class CephalSearchBar extends StatefulWidget {
  final String query;
  final List<String> tags;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final void Function(String tag) onRemoveTag;
  final List<PropertyFilter> properties;
  final void Function(PropertyFilter filter)? onRemoveProperty;
  final VoidCallback onClear;

  /// Given by the home screen, which focuses it on Ctrl/Cmd+F (FR-3.19).
  final FocusNode? focusNode;

  const CephalSearchBar({
    super.key,
    required this.query,
    required this.tags,
    required this.onChanged,
    required this.onSubmitted,
    required this.onRemoveTag,
    this.properties = const [],
    this.onRemoveProperty,
    required this.onClear,
    this.focusNode,
  });

  @override
  State<CephalSearchBar> createState() => _CephalSearchBarState();
}

class _CephalSearchBarState extends State<CephalSearchBar> {
  final TextEditingController _controller = TextEditingController();
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void didUpdateWidget(covariant CephalSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Sync external state → UI (clear, or a `#word` turned into a tag chip).
    if (widget.query != _controller.text) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.query == _controller.text) return;
        _controller.value = TextEditingValue(
          text: widget.query,
          selection: TextSelection.collapsed(offset: widget.query.length),
        );
      });
    }
    // Keep typing after picking a tag.
    if (widget.tags.length > oldWidget.tags.length) _focus.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasChips = widget.tags.isNotEmpty || widget.properties.isNotEmpty;
    final hasInput = widget.query.isNotEmpty || hasChips;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Same 48 px height as a line of the field, so they line up.
            SizedBox(
              height: 46,
              child: Center(
                child: Icon(Icons.search, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(
                builder:
                    (context, constraints) => Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final tag in widget.tags)
                          InputChip(
                            label: Text('#$tag'),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => widget.onRemoveTag(tag),
                            deleteButtonTooltipMessage: AppLocalizations.of(
                              context,
                            ).removeTagFilter(tag),
                          ),
                        for (final filter in widget.properties)
                          InputChip(
                            key: ValueKey('property-chip-${filter.label}'),
                            avatar: Icon(
                              Icons.tune,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                            label: Text(filter.label),
                            visualDensity: VisualDensity.compact,
                            onDeleted:
                                () => widget.onRemoveProperty?.call(filter),
                            deleteButtonTooltipMessage: AppLocalizations.of(
                              context,
                            ).removePropertyFilter(filter.label),
                          ),
                        SizedBox(
                          // The whole bar is the field until chips take room.
                          width: hasChips ? 200 : constraints.maxWidth,
                          height: 46,
                          child: TextField(
                            expands: true,
                            maxLines: null,
                            minLines: null,
                            textAlignVertical: TextAlignVertical.center,
                            controller: _controller,
                            focusNode: _focus,
                            onChanged: widget.onChanged,
                            onSubmitted: (_) {
                              widget.onSubmitted();
                              _focus.requestFocus();
                            },
                            decoration: InputDecoration(
                              hintText: AppLocalizations.of(context).search,
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              hintStyle: TextStyle(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
              ),
            ),
            if (hasInput)
              IconButton(
                icon: const Icon(Icons.clear),
                tooltip: AppLocalizations.of(context).clear,
                onPressed: () {
                  widget.onClear();
                  _controller.clear();
                },
              ),
          ],
        ),
      ),
    );
  }
}
