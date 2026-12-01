import 'dart:async';

import 'package:Cephal/components/sync_devices_page.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/sync/net/sync_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

/// How a [SyncStatus] reads on the home screen (FR-12.7).
class SyncStatusView {
  const SyncStatusView({
    required this.icon,
    required this.label,
    required this.detail,
    this.isError = false,
  });

  final IconData icon;

  /// Short, for the sidebar: "Sync".
  final String label;

  /// What happened: "Synced 3 min ago", "Sync failed with Phone".
  final String detail;
  final bool isError;

  static SyncStatusView of(
    SyncService service,
    AppLocalizations l10n,
    String locale, {
    DateTime? now,
  }) {
    final status = service.status;
    final label = l10n.syncStatusTitle;
    switch (status.state) {
      case SyncState.off:
      case SyncState.idle:
        return SyncStatusView(
          icon: Icons.sync,
          label: label,
          detail: since(status.lastSync, l10n, locale, now: now),
        );
      case SyncState.syncing:
        return SyncStatusView(
          icon: Icons.sync,
          label: label,
          detail: l10n.syncStatusRunning,
        );
      case SyncState.error:
        return SyncStatusView(
          icon: Icons.sync_problem,
          label: label,
          detail:
              status.failing.isEmpty
                  ? l10n.syncStatusCannotStart
                  : l10n.syncStatusError(status.failing.join(', ')),
          isError: true,
        );
    }
  }

  /// "Synced just now / 5 min ago / 3 h ago / on 24 Nov 2026".
  static String since(
    DateTime? last,
    AppLocalizations l10n,
    String locale, {
    DateTime? now,
  }) {
    if (last == null) return l10n.syncStatusNever;
    final ago = (now ?? DateTime.now()).difference(last);
    if (ago < const Duration(minutes: 1)) return l10n.syncStatusJustNow;
    if (ago < const Duration(hours: 1)) {
      return l10n.syncStatusMinutes(ago.inMinutes);
    }
    if (ago < const Duration(hours: 24)) {
      return l10n.syncStatusHours(ago.inHours);
    }
    return l10n.syncStatusOn(DateFormat.yMMMd(locale).format(last));
  }
}

/// Rebuilds with the sync service, and every minute so "3 min ago" stays
/// true. Builds nothing while no device is paired.
class SyncStatusBuilder extends StatefulWidget {
  const SyncStatusBuilder({super.key, this.service, required this.builder});

  /// The app's [SyncService.instance] when null.
  final SyncService? service;
  final Widget Function(BuildContext context, SyncStatusView view) builder;

  @override
  State<SyncStatusBuilder> createState() => _SyncStatusBuilderState();
}

class _SyncStatusBuilderState extends State<SyncStatusBuilder> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service ?? SyncService.instance;
    if (service == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (service.status.state == SyncState.off) {
          return const SizedBox.shrink();
        }
        final view = SyncStatusView.of(
          service,
          AppLocalizations.of(context),
          Localizations.localeOf(context).toLanguageTag(),
        );
        return widget.builder(context, view);
      },
    );
  }
}

/// The sync status in the home bar of narrow windows: an icon whose
/// tooltip says when the last sync was; it opens the devices page.
class SyncStatusButton extends StatelessWidget {
  const SyncStatusButton({super.key, this.service});

  final SyncService? service;

  @override
  Widget build(BuildContext context) => SyncStatusBuilder(
    service: service,
    builder:
        (context, view) => IconButton(
          key: const ValueKey('sync-status'),
          tooltip: view.detail,
          icon: Icon(
            view.icon,
            color: view.isError ? Theme.of(context).colorScheme.error : null,
          ),
          onPressed: () => SyncDevicesPage.show(context),
        ),
  );
}
