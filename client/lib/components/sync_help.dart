import 'dart:io';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/sync_errors.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The system this device runs, for what [SyncHelp] says; chosen in tests.
enum SyncHelpPlatform {
  ios,
  macos,
  android,
  computer;

  static SyncHelpPlatform get current =>
      forTesting ??
      (Platform.isIOS
          ? ios
          : Platform.isMacOS
          ? macos
          : Platform.isAndroid
          ? android
          : computer);

  @visibleForTesting
  static SyncHelpPlatform? forTesting;
}

/// Why no device is found, and what to do about it (FR-12.1): what the
/// system said when it said something, else the usual causes.
class SyncHelp {
  SyncHelp._();

  /// How long the devices page looks before it shows [usualCauses].
  static const after = Duration(seconds: 10);

  /// The system keeps Cephal from the local network (iOS, macOS): said as
  /// it is, with the way to allow it.
  static Widget denied(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final ios = SyncHelpPlatform.current == SyncHelpPlatform.ios;
    return _Card(
      key: const ValueKey('sync-denied'),
      icon: Icons.wifi_off,
      title: l10n.syncDeniedTitle,
      isError: true,
      lines: [ios ? l10n.syncDeniedIos : l10n.syncDeniedMac],
      action: ios ? _settingsButton(l10n) : null,
    );
  }

  /// The service could not start because of [error].
  static Widget cannotStart(
    BuildContext context,
    String error, {
    required VoidCallback onRetry,
  }) {
    final l10n = AppLocalizations.of(context);
    final avahi = SyncStartError.of(error) == SyncStartError.noAvahi;
    return _Card(
      key: const ValueKey('sync-cannot-start'),
      icon: Icons.error_outline,
      title: l10n.syncCannotStart,
      isError: true,
      lines: [if (avahi) l10n.syncNoAvahi],
      code: avahi ? 'sudo apt install avahi-daemon' : null,
      detail: avahi ? null : error,
      action: FilledButton.tonal(
        key: const ValueKey('sync-retry'),
        onPressed: onRetry,
        child: Text(l10n.syncRetry),
      ),
    );
  }

  /// Nothing found for a while, and nothing said why.
  static Widget usualCauses(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final platform = SyncHelpPlatform.current;
    final ios = platform == SyncHelpPlatform.ios;
    return _Card(
      key: const ValueKey('sync-help'),
      icon: Icons.help_outline,
      title: l10n.syncHelpTitle,
      bullets: true,
      lines: [
        l10n.syncHelpPage,
        l10n.syncHelpNetwork,
        l10n.syncHelpVpn,
        ios ? l10n.syncHelpThisIphone : l10n.syncHelpOtherIphone,
        if (platform == SyncHelpPlatform.computer ||
            platform == SyncHelpPlatform.macos)
          l10n.syncHelpFirewall,
      ],
      action: ios ? _settingsButton(l10n) : null,
    );
  }

  static Widget _settingsButton(AppLocalizations l10n) => FilledButton.tonal(
    key: const ValueKey('sync-open-settings'),
    // iOS opens the settings of this app, where "Local Network" is.
    onPressed: () => launchUrl(Uri.parse('app-settings:')),
    child: Text(l10n.syncOpenSettings),
  );
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.icon,
    required this.title,
    required this.lines,
    this.isError = false,
    this.bullets = false,
    this.code,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final List<String> lines;
  final bool isError;
  final bool bullets;

  /// A command to type, which can be copied.
  final String? code;

  /// The error as it was caught.
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final body = theme.textTheme.bodyMedium;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: isError ? scheme.error : scheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child:
                  bullets
                      ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('•  ', style: body),
                          Expanded(child: Text(line, style: body)),
                        ],
                      )
                      : Text(line, style: body),
            ),
          if (code case final code?)
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    code,
                    style: body?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
                IconButton(
                  tooltip: AppLocalizations.of(context).syncErrorCopy,
                  icon: const Icon(Icons.copy, size: 20),
                  onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                ),
              ],
            ),
          if (detail case final detail?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SelectableText(detail, style: theme.textTheme.bodySmall),
            ),
          if (action case final action?)
            Padding(padding: const EdgeInsets.only(top: 12), child: action),
        ],
      ),
    );
  }
}
