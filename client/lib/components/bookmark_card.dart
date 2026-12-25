
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:any_link_preview/any_link_preview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// A web bookmark (FR-3.12): the page's preview, or, when the preview cannot
/// be read (the site refuses, no network), the site and the link. A tap opens
/// the page in the browser. [actions] show at the top right.
class BookmarkCard extends StatelessWidget {
  const BookmarkCard({super.key, required this.url, this.actions = const []});

  final String url;
  final List<Widget> actions;

  static Future<void> open(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// The host of [url] without `www.`, or [url] itself.
  static String hostOf(String url) {
    final host = Uri.tryParse(url.trim())?.host ?? '';
    if (host.isEmpty) return url;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final card = AnyLinkPreview(
      link: url,
      displayDirection: UIDirection.uiDirectionHorizontal,
      showMultimedia: true,
      bodyMaxLines: 6,
      bodyTextOverflow: TextOverflow.ellipsis,
      titleStyle: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurface),
      bodyStyle: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
      // The package's own user agent (a 2017 browser) is refused by many
      // sites; an honest one is let in more often.
      userAgent: PageFetcher.userAgent,
      errorWidget: _Fallback(url: url, buttons: actions.length),
      cache: const Duration(days: 7),
      backgroundColor: scheme.surfaceContainerLow,
      borderRadius: 14,
      removeElevation: true,
      onTap: () => open(url),
    );
    if (actions.isEmpty) return card;
    return Stack(
      children: [
        card,
        Positioned(
          top: 4,
          right: 4,
          child: Material(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(10),
            child: Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
        ),
      ],
    );
  }
}

/// What a bookmark shows when its preview cannot be read.
class _Fallback extends StatelessWidget {
  const _Fallback({required this.url, this.buttons = 0});

  final String url;

  /// How many action buttons stand over the card's top right corner: the
  /// host's line goes under them.
  final int buttons;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = Text(
      BookmarkCard.hostOf(url),
      style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurface),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => BookmarkCard.open(url),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // The preview package gives this card a fixed height. Its
              // buttons stand over the top right corner: on a card with
              // buttons the host gets the line under them.
              Row(
                children: [
                  Icon(Icons.link, color: scheme.primary, size: 20),
                  const SizedBox(width: 8),
                  if (buttons == 0) Expanded(child: host),
                ],
              ),
              if (buttons > 0) ...[const SizedBox(height: 8), host],
              const SizedBox(height: 4),
              Text(
                url,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: buttons > 0 ? 1 : 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The capture of a page from the app's screens (FR-9.8).
class WebCaptureActions {
  /// Why a page could not be read, for the user.
  static String reason(AppLocalizations l10n, Object error) {
    if (error is! FetchException) return l10n.webCaptureNoAnswer;
    return switch (error.failure) {
      FetchFailure.network => l10n.webCaptureNoAnswer,
      FetchFailure.status => l10n.webCaptureRefused(error.detail ?? ''),
      FetchFailure.notHtml => l10n.webCaptureNotPage,
      FetchFailure.tooBig => l10n.webCaptureTooBig,
    };
  }
}
