import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/net/sync_service.dart';

/// Whether the file of an image or PDF block is here (sync design §7.6).
enum AttachmentState {
  /// The file is on this device.
  here,

  /// The block came from another device and its file is still on the way.
  waiting,

  /// The file is gone, and sync will not bring it.
  missing,
}

/// Builds with the [AttachmentState] of [reference], and again when its
/// file arrives from another device.
class AttachmentPresence extends StatefulWidget {
  const AttachmentPresence({
    super.key,
    required this.reference,
    required this.builder,
  });

  final String reference;
  final Widget Function(BuildContext context, AttachmentState state) builder;

  /// The state of [reference] now. A file not here is waited for while
  /// sync runs (a device is paired), and missing otherwise.
  static AttachmentState stateOf(String reference) {
    if (AttachmentStore.instance.has(reference)) return AttachmentState.here;
    final on = syncOn?.call() ?? SyncService.instance?.running ?? false;
    return on ? AttachmentState.waiting : AttachmentState.missing;
  }

  /// Whether sync runs, for tests; the app asks [SyncService.instance].
  @visibleForTesting
  static bool Function()? syncOn;

  @override
  State<AttachmentPresence> createState() => _AttachmentPresenceState();
}

class _AttachmentPresenceState extends State<AttachmentPresence> {
  StreamSubscription<String>? _arrivals;

  @override
  void initState() {
    super.initState();
    _arrivals = AttachmentStore.arrived.listen((reference) {
      if (reference == widget.reference && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _arrivals?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, AttachmentPresence.stateOf(widget.reference));
}

/// What an image or PDF shows while its file is on the way.
class WaitingForSync extends StatelessWidget {
  const WaitingForSync({super.key, this.compact = false});

  /// An icon alone, for a small tile.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = Icon(
      Icons.cloud_sync_outlined,
      size: compact ? 40 : 32,
      color: scheme.onSurfaceVariant,
    );
    final label = AppLocalizations.of(context).attachmentWaitingForSync;
    if (compact) return Center(child: Tooltip(message: label, child: icon));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
