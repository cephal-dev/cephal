import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/template_service.dart';
import 'package:material_ui/material_ui.dart';

/// What the user chose in the template picker.
sealed class TemplateChoice {
  const TemplateChoice();
}

/// Make a note from this template.
class UseTemplate extends TemplateChoice {
  const UseTemplate(this.templateId);
  final String templateId;
}

/// Show the Templates folder, to add or edit templates.
class OpenTemplatesFolder extends TemplateChoice {
  const OpenTemplatesFolder();
}

/// Dialogs to pick a template (FR-6.7).
class TemplatePicker {
  TemplatePicker._();

  /// The placeholders a template can hold, as written in it.
  static const placeholders = '{{date}}, {{time}}, {{title}}';

  /// Asks which template a new note is made from; null when cancelled.
  static Future<TemplateChoice?> pick(BuildContext context) async {
    final templates = await TemplateService.instance.list();
    if (!context.mounted) return null;
    return showDialog<TemplateChoice>(
      context: context,
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        return SimpleDialog(
          title: Text(l10n.templatePickTitle),
          children: [
            if (templates.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  '${l10n.templatesEmpty} '
                  '${l10n.templatesPlaceholders(TemplatePicker.placeholders)}',
                ),
              )
            else
              for (final t in templates)
                SimpleDialogOption(
                  key: ValueKey('template-${t.id}'),
                  onPressed: () => Navigator.pop(context, UseTemplate(t.id)),
                  child: Row(
                    children: [
                      const Icon(Icons.description_outlined, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(t.title.isEmpty ? l10n.untitled : t.title),
                      ),
                    ],
                  ),
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('open-templates-folder'),
                  icon: const Icon(Icons.folder_outlined),
                  label: Text(l10n.templatesOpenFolder),
                  onPressed:
                      () => Navigator.pop(context, const OpenTemplatesFolder()),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Lets the user choose the template of the next daily notes (FR-4.11), or
  /// none.
  static Future<void> pickDaily(BuildContext context) async {
    final service = TemplateService.instance;
    final templates = await service.list();
    final current = await service.dailyTemplate();
    if (!context.mounted) return;
    // '' stands for "no template".
    final picked = await showDialog<String>(
      context: context,
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        Widget option(String value, String label) => SimpleDialogOption(
          key: ValueKey('daily-template-${value.isEmpty ? 'none' : value}'),
          onPressed: () => Navigator.pop(context, value),
          child: Row(
            children: [
              Icon(
                value == (current ?? '')
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(label)),
            ],
          ),
        );
        return SimpleDialog(
          title: Text(l10n.dailyTemplateTitle),
          children: [
            option('', l10n.dailyTemplateNone),
            for (final t in templates)
              option(t.id, t.title.isEmpty ? l10n.untitled : t.title),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Text(
                templates.isEmpty
                    ? l10n.templatesEmpty
                    : '${l10n.dailyTemplateHint} '
                        '${l10n.templatesPlaceholders(TemplatePicker.placeholders)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    );
    if (picked == null || picked == (current ?? '')) return;
    await service.setDailyTemplate(picked.isEmpty ? null : picked);
  }
}
