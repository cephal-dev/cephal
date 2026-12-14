import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/models/property_filter.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Search field where tag filters (FR-6.5) and property filters (FR-2.9)
/// sit as removable chips in front of the text. Typing `#` suggests tags and
/// `key:` suggests values, see `TagSuggestions`. An excluded tag or property
/// (`-#tag`, `-key:value`, FR-8.6) is a chip crossed out.
class CephalSearchBar extends StatefulWidget {
  final String query;
  final List<String> tags;

  /// Tags typed `-#tag` (FR-8.6), drawn crossed out.
  final List<String> excludedTags;
  final void Function(String tag)? onRemoveExcludedTag;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final void Function(String tag) onRemoveTag;
  final List<PropertyFilter> properties;
  final void Function(PropertyFilter filter)? onRemoveProperty;
  final VoidCallback onClear;

  /// Given by the home screen, which focuses it on Ctrl/Cmd+F (FR-3.19).
  final FocusNode? focusNode;

  /// Around the bar: at the top of the home screen, or at the bottom above
  /// the tabs (FR-14.5).
  final EdgeInsetsGeometry padding;

  const CephalSearchBar({
    super.key,
    required this.query,
    required this.tags,
    this.excludedTags = const [],
    this.onRemoveExcludedTag,
    required this.onChanged,
    required this.onSubmitted,
    required this.onRemoveTag,
    this.properties = const [],
    this.onRemoveProperty,
    required this.onClear,
    this.focusNode,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 4),
  });

  @override
  State<CephalSearchBar> createState() => _CephalSearchBarState();
}

class _CephalSearchBarState extends State<CephalSearchBar> {
  final TextEditingController _controller = TextEditingController();
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  static bool get _isPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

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
    final hasChips =
        widget.tags.isNotEmpty ||
        widget.excludedTags.isNotEmpty ||
        widget.properties.isNotEmpty;
    final crossed = TextStyle(
      decoration: TextDecoration.lineThrough,
      color: scheme.onSurfaceVariant,
    );
    final excludedMark = Icon(
      Icons.remove_circle_outline,
      size: 16,
      color: scheme.error,
    );
    final hasInput = widget.query.isNotEmpty || hasChips;

    return Padding(
      padding: widget.padding,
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
                        for (final tag in widget.excludedTags)
                          InputChip(
                            key: ValueKey('excluded-tag-chip-$tag'),
                            avatar: excludedMark,
                            label: Text('#$tag', style: crossed),
                            visualDensity: VisualDensity.compact,
                            onDeleted:
                                () => widget.onRemoveExcludedTag?.call(tag),
                            deleteButtonTooltipMessage: AppLocalizations.of(
                              context,
                            ).removeTagFilter(tag),
                          ),
                        for (final filter in widget.properties)
                          InputChip(
                            key: ValueKey(
                              '${filter.negated ? 'excluded-' : ''}'
                              'property-chip-${filter.label}',
                            ),
                            avatar:
                                filter.negated
                                    ? excludedMark
                                    : Icon(
                                      Icons.tune,
                                      size: 16,
                                      color: scheme.onSurfaceVariant,
                                    ),
                            label: Text(
                              filter.label,
                              style: filter.negated ? crossed : null,
                            ),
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
                            // One line, with a "Search" key that hides the
                            // keyboard on a phone; on a computer Enter picks
                            // a suggestion and the field keeps the focus.
                            keyboardType: TextInputType.text,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) {
                              widget.onSubmitted();
                              if (_isPhone) {
                                _focus.unfocus();
                              } else {
                                _focus.requestFocus();
                              }
                            },
                            // A phone keeps the focus on a tap outside unless
                            // told (FR-3.30); the bar and the suggestions
                            // count as inside (`TextFieldTapRegion`).
                            onTapOutside: (_) => _focus.unfocus(),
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
