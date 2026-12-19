import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/sync_errors.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/sync/sync_recorder.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// A pairing in progress (sync design §7.2): both screens show [code], and
/// the user confirms on both.
class Pairing {
  Pairing._(this._service, this._channel, {required this.incoming})
    : code = pairingCode(_channel.handshakeHash),
      deviceName = _channel.remoteInfo?.name ?? '',
      platform = _channel.remoteInfo?.platform ?? '',
      deviceId = deviceIdOf(_channel.remoteStatic) {
    // The other side may answer first, a refusal included.
    theirAnswer = _channel
        .receive(within: answerTimeout)
        .then(
          (m) => switch (Wire.read(m)) {
            PairReply(:final confirmed) => confirmed,
            _ => false,
          },
        )
        .catchError((Object _) => false);
    // Refused, gone or timed out before this side answered: the
    // connection closes.
    theirAnswer.then((yes) {
      if (!yes && !_answered) {
        _answered = true;
        unawaited(_channel.close());
      }
    });
  }

  final SyncService _service;
  final SecureChannel _channel;

  /// Whether the other device asked.
  final bool incoming;
  final String code;
  final String deviceName;
  final String platform;
  final String deviceId;

  /// The other user's answer; false when refused, cancelled or timed out.
  late final Future<bool> theirAnswer;

  static Duration answerTimeout = const Duration(minutes: 2);

  bool _answered = false;

  /// This side's answer. True once both confirmed: the device is paired
  /// and sync is on.
  Future<bool> answer(bool confirmed) async {
    if (_answered) return false;
    _answered = true;
    try {
      await _channel.send(Wire.pairReply(confirmed));
      if (!confirmed) return false;
      if (!await theirAnswer) return false;
      if (incoming) {
        // Stored before the other device hears it, so that its first
        // session is not refused.
        await _service._paired(this, _channel.remoteStatic);
        await _channel.send(Wire.done());
      } else {
        final ack = await _channel.receive(within: answerTimeout);
        if (Wire.read(ack) != null) return false;
        await _service._paired(this, _channel.remoteStatic);
      }
      return true;
    } catch (e) {
      debugPrint('pairing failed: $e');
      return false;
    } finally {
      await _channel.close();
    }
  }
}

/// The sync of this device (sync design §7): it listens on a TCP port,
/// announces itself on the local network, finds the others, pairs, and
/// runs sessions with the paired devices it finds: when one appears, every
/// 30 seconds while local changes wait, and on [syncNow].
///
/// It runs only while a device is paired, or while the pairing screen is
/// open.
/// What the home screen shows of sync.
enum SyncState {
  /// No device paired: nothing shown.
  off,
  idle,
  syncing,

  /// The service could not start, or the last session with a device failed.
  error,
}

class SyncStatus {
  const SyncStatus(this.state, {this.lastSync, this.failing = const []});

  final SyncState state;

  /// The latest session that went through, with any device.
  final DateTime? lastSync;

  /// The names of the devices whose last session failed.
  final List<String> failing;
}

class SyncService extends ChangeNotifier {
  SyncService({
    required this.database,
    required this.keys,
    required this.discovery,
    required this.recoveredTitle,
    required this.deviceName,
    this.interval = const Duration(seconds: 30),
    this.attachments,
    this.createKey = true,
    this.firstRetry = const Duration(seconds: 5),
  });

  /// How long after a device found does not answer it is looked for again;
  /// doubled at each failure in a row, up to [lastRetry].
  final Duration firstRetry;
  static const lastRetry = Duration(minutes: 5);

  /// Whether [start] may make this device's key. False in the background
  /// (§7.4): no key there means nothing is paired.
  final bool createKey;

  final _synced = StreamController<String>.broadcast();

  /// The id of a device each time a session with it ends well, started by
  /// either side.
  Stream<String> get synced => _synced.stream;

  /// Where the files are; the app's [AttachmentStore.instance] when null.
  final AttachmentStore? attachments;

  /// The app's, set in `main.dart`.
  static SyncService? instance;

  final Future<Database> Function() database;
  final KeyStore keys;
  final Discovery discovery;

  /// The title of the note that gathers orphan blocks (§5.3), in the
  /// user's language.
  final String Function() recoveredTitle;

  /// This device's name, shown on the other once paired.
  final String Function() deviceName;
  final Duration interval;

  DeviceIdentity? _identity;
  ServerSocket? _server;
  Timer? _timer;
  final _subscriptions = <StreamSubscription<Object>>[];
  final _incoming = StreamController<Pairing>.broadcast();

  /// Sessions running, waited for by [stop].
  final _sessions = <Future<void>>{};

  /// Devices on the network now, paired or not, by id.
  final Map<String, FoundDevice> found = {};

  /// Paired devices.
  List<SyncPeer> peers = const [];

  /// Devices a session runs with now.
  final Set<String> syncing = {};

  /// Whether another device may ask to pair: while the pairing screen is
  /// open.
  bool pairingOpen = false;

  /// The last error of the service itself (the port, the network).
  String? error;

  bool get running => _server != null;

  /// The port the other devices connect to.
  int? get port => _server?.port;

  /// Closes the socket the other devices connect to, as iOS does to an app
  /// in the background.
  @visibleForTesting
  Future<void> loseServerForTesting() async => _server?.close();

  /// How long "Sync now" waits for a paired device it looks for again.
  static const lookAgainFor = Duration(seconds: 5);

  DeviceIdentity? get identity => _identity;

  /// Pairings another device asks for while [pairingOpen].
  Stream<Pairing> get incomingPairings => _incoming.stream;

  DeviceInfo get _info =>
      DeviceInfo(name: deviceName(), platform: DeviceIdentity.platform);

  /// At start-up: runs when a device is paired.
  Future<void> startIfPaired() async {
    final db = await database();
    if (!await SyncPeers(db).isEmpty()) await start();
  }

  Future<void> start() async {
    if (running) return;
    try {
      final identity =
          _identity ??= await DeviceIdentity.load(keys, create: createKey);
      final server = await _bind();
      _serve(server);
      _retryDelay = firstRetry;
      _subscriptions
        ..add(discovery.found.listen(_onFound))
        ..add(
          discovery.lost.listen((id) {
            found.remove(id);
            notifyListeners();
          }),
        );
      await discovery.start(
        id: identity.id,
        platform: DeviceIdentity.platform,
        port: server.port,
      );
      _timer = Timer.periodic(interval, (_) => _tick());
      error = null;
      await _reloadPeers();
    } catch (e) {
      error = '$e';
      debugPrint('sync start failed: $e');
      await stop();
    }
    notifyListeners();
  }

  static Future<ServerSocket> _bind() async {
    try {
      return await ServerSocket.bind(InternetAddress.anyIPv6, 0, v6Only: false);
    } on SocketException {
      return ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
  }

  void _serve(ServerSocket server) {
    _server = server;
    server.listen(
      _onSocket,
      onError: (Object e) {
        debugPrint('sync: $e');
        _serverLost(server);
      },
      onDone: () => _serverLost(server),
    );
  }

  /// The socket the other devices connect to closed while sync runs: iOS
  /// takes it back from an app in the background (Apple's TN2277). A new
  /// one is opened and announced.
  void _serverLost(ServerSocket server) {
    if (identical(_server, server)) unawaited(refreshDiscovery(rebind: true));
  }

  /// Starts the search for devices and this device's announcement again
  /// (#236). A phone suspends both while the app is in the background, and
  /// a device that restarted meanwhile is then kept at its old address and
  /// port, and does not see this one either, until the app is quit. With
  /// [rebind], the socket the other devices connect to is opened anew, on
  /// a new port: iOS takes it back from an app in the background, and the
  /// other devices could no longer reach this one. Called with [rebind]
  /// when the app comes back to the front on a phone.
  Future<void> refreshDiscovery({bool rebind = false}) {
    if (rebind) _rebindWanted = true;
    return _refreshing ??= _refreshAll().whenComplete(() => _refreshing = null);
  }

  Future<void>? _refreshing;
  bool _rebindWanted = false;

  Future<void> _refreshAll() async {
    do {
      final rebind = _rebindWanted;
      _rebindWanted = false;
      await _refreshDiscovery(rebind: rebind);
    } while (_rebindWanted);
  }

  Future<void> _refreshDiscovery({required bool rebind}) async {
    final identity = _identity;
    final old = _server;
    if (identity == null || old == null) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryDelay = firstRetry;
    try {
      if (rebind) {
        final fresh = await _bind();
        if (!identical(_server, old)) {
          // Stopped meanwhile.
          await fresh.close();
          return;
        }
        _serve(fresh);
        await old.close();
      }
      await discovery.stop();
      found.clear();
      notifyListeners();
      final server = _server;
      if (server == null) return;
      await discovery.start(
        id: identity.id,
        platform: DeviceIdentity.platform,
        port: server.port,
      );
    } catch (e) {
      debugPrint('sync: discovery restart failed: $e');
    }
  }

  /// After a device found does not answer, the search starts again after
  /// [_retryDelay], doubled at each failure in a row, up to [lastRetry].
  /// What a phone resolves first may be the address the device had before
  /// it restarted, kept in the system's cache; the next search gets the
  /// new one.
  void _searchAgainLater() {
    if (_retryTimer != null || !running) return;
    final wait = _retryDelay;
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > lastRetry ? lastRetry : doubled;
    _retryTimer = Timer(wait, () {
      _retryTimer = null;
      if (!running) return;
      discovery.searchAgain().catchError((Object e) {
        debugPrint('sync: search failed: $e');
      });
    });
  }

  Timer? _retryTimer;
  late Duration _retryDelay = firstRetry;

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    await discovery.stop();
    // Cleared first, so that its closing is not taken for a loss.
    final server = _server;
    _server = null;
    await server?.close();
    await Future.wait([..._sessions]);
    found.clear();
    pairingOpen = false;
    notifyListeners();
  }

  Future<void> openPairing() async {
    await start();
    pairingOpen = running;
    notifyListeners();
  }

  /// Leaving the pairing screen: with no device paired, sync stops.
  Future<void> closePairing() async {
    pairingOpen = false;
    notifyListeners();
    if (peers.isEmpty) await stop();
  }

  Future<void> _reloadPeers() async {
    final db = await database();
    peers = await SyncPeers(db).all();
    newerVersion = await SyncModel.newerAround(db);
    notifyListeners();
  }

  /// Whether a device runs a newer version of the app, as heard in a
  /// session lately (FR-12.9): the devices page says to update this one.
  bool newerVersion = false;

  bool isPaired(String id) => peers.any((p) => p.id == id);

  /// Asks [device] to pair; it must show its pairing screen.
  Future<Pairing> pair(FoundDevice device) async {
    final identity = _identity ?? (throw StateError('sync is not running'));
    final socket = await _connect(device);
    final channel = await SecureChannel.connect(
      socket,
      mode: ChannelMode.pair,
      staticKey: identity.keyPair,
      info: _info,
    );
    return Pairing._(this, channel, incoming: false);
  }

  Future<void> _paired(Pairing pairing, Uint8List publicKey) async {
    final db = await database();
    await SyncRecorder.of(db).enable();
    await SyncPeers(db).add(
      pairing.deviceId,
      pairing.deviceName.isEmpty ? pairing.platform : pairing.deviceName,
      publicKey,
    );
    await _reloadPeers();
    // The first session: the device that asked starts it, once the other
    // has stored the pairing.
    if (!pairing.incoming) unawaited(syncWith(pairing.deviceId));
  }

  /// Renames paired device [id] on this device only (FR-12.7).
  Future<void> renamePeer(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await SyncPeers(await database()).rename(id, trimmed);
    await _reloadPeers();
  }

  /// The state of sync as a whole, for the home screen (FR-12.7).
  SyncStatus get status {
    if (peers.isEmpty) return const SyncStatus(SyncState.off);
    DateTime? last;
    for (final p in peers) {
      final at = p.lastSync;
      if (at != null && (last == null || at.isAfter(last))) last = at;
    }
    if (syncing.isNotEmpty) {
      return SyncStatus(SyncState.syncing, lastSync: last);
    }
    // A device that did not answer is not a failure (#189).
    final failing = [
      for (final p in peers)
        if (p.lastError case final e? when SyncErrorKind.of(e).isFailure)
          p.name,
    ];
    if (error != null || failing.isNotEmpty) {
      return SyncStatus(SyncState.error, lastSync: last, failing: failing);
    }
    return SyncStatus(SyncState.idle, lastSync: last);
  }

  /// "Forget this device" (§7.2).
  Future<void> forget(String id) async {
    await SyncPeers(await database()).forget(id);
    await _reloadPeers();
    if (peers.isEmpty && !pairingOpen) await stop();
  }

  /// A session with every paired device found. With [lookAgain] ("Sync
  /// now"), a paired device not found is looked for first, this device
  /// announced anew.
  Future<void> syncNow({bool lookAgain = false}) async {
    if (lookAgain && running && peers.any((p) => !found.containsKey(p.id))) {
      await refreshDiscovery(rebind: true);
      final end = DateTime.now().add(lookAgainFor);
      while (running &&
          peers.any((p) => !found.containsKey(p.id)) &&
          DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    await Future.wait([
      for (final p in peers)
        if (found.containsKey(p.id)) syncWith(p.id),
    ]);
  }

  Future<void> _tick() async {
    if (peers.isEmpty) return;
    final db = await database();
    if (await SyncRecorder.of(db).enabled && await SyncRecorder.of(db).dirty) {
      await syncNow();
    }
  }

  void _onFound(FoundDevice device) {
    final before = found[device.id];
    found[device.id] = device;
    notifyListeners();
    // When a paired device appears, or comes back on another port (it
    // restarted), one of the two starts a session: the one with the
    // smaller id, so that they do not both start at once.
    final me = _identity?.id;
    if ((before == null || before.port != device.port) &&
        me != null &&
        isPaired(device.id) &&
        me.compareTo(device.id) < 0) {
      unawaited(syncWith(device.id));
    }
  }

  Future<Socket> _connect(FoundDevice device) =>
      connectToAny(device.addresses, device.port);

  /// The addresses to try for [addresses] as mDNS gives them. A link-local
  /// IPv6 address with no interface (Avahi gives those) is tried on every
  /// interface that has one.
  static Future<List<String>> candidates(List<String> addresses) async {
    bool linkLocal(String a) => a.toLowerCase().startsWith('fe80:');
    final v4 = [
      for (final a in addresses)
        if (!a.contains(':')) a,
    ];
    final v6 = [
      for (final a in addresses)
        if (a.contains(':') && (!linkLocal(a) || a.contains('%'))) a,
    ];
    final unscoped = [
      for (final a in addresses)
        if (linkLocal(a) && !a.contains('%')) a,
    ];
    final interfaces = <String>[];
    if (unscoped.isNotEmpty) {
      try {
        for (final i in await NetworkInterface.list(
          includeLinkLocal: true,
          type: InternetAddressType.IPv6,
        )) {
          if (i.addresses.any((a) => a.isLinkLocal)) interfaces.add(i.name);
        }
      } catch (_) {}
    }
    return [
      ...v4,
      ...v6,
      for (final a in unscoped)
        for (final name in interfaces) '$a%$name',
    ];
  }

  /// Connects to the first of [addresses] that answers, all tried at once.
  static Future<Socket> connectToAny(List<String> addresses, int port) async {
    final hosts = await candidates(addresses);
    if (hosts.isEmpty) throw const ChannelException('no address');
    final won = Completer<Socket>();
    var failed = 0;
    Object? last;
    for (final host in hosts) {
      Socket.connect(host, port, timeout: const Duration(seconds: 5)).then(
        (socket) {
          if (won.isCompleted) {
            socket.destroy();
          } else {
            won.complete(socket);
          }
        },
        onError: (Object e) {
          last = e;
          if (++failed == hosts.length && !won.isCompleted) {
            won.completeError(
              ChannelException('cannot reach the device: $last'),
            );
          }
        },
      );
    }
    return won.future;
  }

  /// One session with paired device [id], unless one runs already.
  Future<void> syncWith(String id) => _track(_syncWith(id));

  Future<void> _track(Future<void> session) {
    _sessions.add(session);
    return session.whenComplete(() => _sessions.remove(session));
  }

  Future<void> _syncWith(String id) async {
    if (!running) return;
    final identity = _identity;
    final device = found[id];
    final peer = peers.where((p) => p.id == id).firstOrNull;
    if (identity == null || device == null || peer == null) return;
    if (syncing.contains(id)) return;
    syncing.add(id);
    notifyListeners();
    SecureChannel? channel;
    try {
      channel = await SecureChannel.connect(
        await _connect(device),
        mode: ChannelMode.sync,
        staticKey: identity.keyPair,
        remoteStatic: peer.publicKey,
      );
      await _session(id, channel);
    } catch (e) {
      await _failed(id, e);
    } finally {
      await channel?.close();
      syncing.remove(id);
      await _reloadPeers();
    }
  }

  Future<void> _session(String id, SecureChannel channel) async {
    final db = await database();
    final result =
        await SyncSession(
          channel,
          SyncApplier.of(db),
          recoveredTitle: recoveredTitle(),
          attachments: attachments,
        ).run();
    await SyncPeers(db).recordSession(id, result.peerVector, DateTime.now());
    _retryDelay = firstRetry;
    _synced.add(id);
  }

  Future<void> _failed(String id, Object e) async {
    // Both started at once: the other's session runs, nothing failed.
    if (e is ChannelException && e.message == _busy) return;
    debugPrint('sync with $id failed: $e');
    await SyncPeers(await database()).recordError(id, '$e');
    // Found but not answering: its announcement is stale (it was closed, or
    // restarted on another port). It is no longer shown on the network, and
    // its next announcement starts a session again (#189).
    if (SyncErrorKind.of('$e') == SyncErrorKind.unreachable &&
        found.remove(id) != null) {
      notifyListeners();
      // The address may be one the device had before it restarted (#236):
      // look again.
      _searchAgainLater();
    }
  }

  static const _busy = 'busy';

  void _onSocket(Socket socket) => unawaited(_track(_answer(socket)));

  Future<void> _answer(Socket socket) async {
    final identity = _identity;
    if (identity == null || !running) return socket.destroy();
    final db = await database();
    SecureChannel channel;
    try {
      channel = await SecureChannel.accept(
        socket,
        staticKey: identity.keyPair,
        knownKey: (key) async {
          final peer = await SyncPeers(db).byId(deviceIdOf(key));
          return peer != null && listEquals(peer.publicKey, key);
        },
        pairingInfo: pairingOpen ? _info : null,
      );
    } catch (e) {
      debugPrint('sync: connection refused: $e');
      return;
    }
    if (channel.mode == ChannelMode.pair) {
      _incoming.add(Pairing._(this, channel, incoming: true));
      return;
    }
    final id = deviceIdOf(channel.remoteStatic);
    if (syncing.contains(id)) {
      try {
        await channel.send(Wire.error(_busy));
      } catch (_) {}
      await channel.close();
      return;
    }
    syncing.add(id);
    notifyListeners();
    try {
      await _session(id, channel);
    } catch (e) {
      await _failed(id, e);
    } finally {
      await channel.close();
      syncing.remove(id);
      await _reloadPeers();
    }
  }

  @override
  void dispose() {
    unawaited(stop());
    _incoming.close();
    super.dispose();
  }
}
