import 'dart:async';
import 'dart:io';

import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/discovery.dart';
import 'package:Cephal/sync/net/peer_addresses.dart';
import 'package:Cephal/sync/net/secure_channel.dart';
import 'package:Cephal/sync/net/sync_errors.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/net/sync_session.dart';
import 'package:Cephal/sync/net/wire.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_changes.dart';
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
    this.portPool = defaultPortPool,
    this.answerWait = const Duration(seconds: 4),
    this.networkCheck = const Duration(seconds: 10),
    Future<String> Function()? networkState,
  }) : networkState = networkState ?? _addressesOfThisDevice;

  /// The ports this device listens on, the first one free; a port the
  /// system picks when none is. Kept from one start to the next, so that
  /// what another device has in its cache stays right after a restart
  /// (#236); a device not reached on its announced port is also tried on
  /// these.
  final List<int> portPool;
  static const defaultPortPool = [26430, 26431, 26432, 26433, 26434];

  /// How long the device with the larger id waits, once it sees a paired
  /// device, for that one to start the session, before starting it itself:
  /// it may not be able to reach this one (a firewall, #236).
  final Duration answerWait;

  /// How often the network is checked for a change (another Wi-Fi, a new
  /// address), after which devices are looked for again.
  final Duration networkCheck;

  /// This device's addresses, as one text: a change is a network change.
  final Future<String> Function() networkState;

  static Future<String> _addressesOfThisDevice() async {
    final addresses = [
      for (final i in await NetworkInterface.list())
        for (final a in i.addresses) '${i.name}=${a.address}',
    ]..sort();
    return addresses.join(',');
  }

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

  /// Whether the system keeps this device from the local network: it finds
  /// no other and none finds it, until the user allows it.
  bool networkDenied = false;

  /// The user may allow it at any moment, and nothing tells: this device is
  /// announced again now and then until it goes through.
  void _onDenied(bool denied) {
    _deniedTimer?.cancel();
    _deniedTimer =
        denied && running
            ? Timer(
              pairingOpen ? deniedRetry : interval,
              () => unawaited(refreshDiscovery()),
            )
            : null;
    if (denied == networkDenied) return;
    networkDenied = denied;
    notifyListeners();
  }

  Timer? _deniedTimer;
  static const deniedRetry = Duration(seconds: 3);

  bool get running => _server != null;

  /// The port the other devices connect to.
  int? get port => _server?.port;

  /// Closes the socket the other devices connect to, as iOS does to an app
  /// in the background.
  @visibleForTesting
  Future<void> loseServerForTesting() async => _server?.close();

  /// The socket itself: a new one may be given the same port.
  @visibleForTesting
  Object? get serverForTesting => _server;

  /// How long "Sync now" waits for a paired device it looks for again.
  static const lookAgainFor = Duration(seconds: 5);

  DeviceIdentity? get identity => _identity;

  /// This device's key pair, read once: the sync and the vault asking for it
  /// at the same time, the first time, must not make two.
  Future<DeviceIdentity> loadIdentity() async {
    final loading = _loading ??= DeviceIdentity.load(keys, create: createKey);
    try {
      return await loading;
    } catch (_) {
      // The keyring may open later.
      if (identical(_loading, loading)) _loading = null;
      rethrow;
    }
  }

  Future<DeviceIdentity>? _loading;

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
      final identity = _identity = await loadIdentity();
      final server = await _bind();
      _serve(server);
      _retryDelay = firstRetry;
      // Before the search: a paired device found at once is known as one.
      await _reloadPeers();
      _subscriptions
        ..add(discovery.found.listen(_onFound))
        ..add(
          discovery.lost.listen((id) {
            found.remove(id);
            notifyListeners();
          }),
        )
        ..add(discovery.denied.listen(_onDenied));
      await discovery.start(
        id: identity.id,
        platform: DeviceIdentity.platform,
        port: server.port,
      );
      _timer = Timer.periodic(interval, (_) => _tick());
      _networkTimer = Timer.periodic(networkCheck, (_) => _checkNetwork());
      _network = null;
      unawaited(_checkNetwork());
      error = null;
      await _reloadPeers();
    } catch (e) {
      error = '$e';
      debugPrint('sync start failed: $e');
      await stop();
    }
    notifyListeners();
  }

  /// A listening socket on the first free port of [portPool], else on a
  /// port the system picks; IPv6 and IPv4 when it can, IPv4 only else.
  Future<ServerSocket> _bind() async {
    for (final port in [...portPool, 0]) {
      try {
        return await ServerSocket.bind(
          InternetAddress.anyIPv6,
          port,
          v6Only: false,
        );
      } on SocketException {
        try {
          return await ServerSocket.bind(InternetAddress.anyIPv4, port);
        } on SocketException {
          if (port == 0) rethrow;
        }
      }
    }
    throw StateError('unreachable');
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
    if (identical(_server, server) && !identical(_replacing, server)) {
      unawaited(refreshDiscovery(rebind: true));
    }
  }

  /// The socket being closed by a rebind, whose closing is not a loss.
  ServerSocket? _replacing;

  /// Starts the search for devices and this device's announcement again
  /// (#236). A phone suspends both while the app is in the background, and
  /// a device that restarted meanwhile is then kept at its old address and
  /// port, and does not see this one either, until the app is quit. With
  /// [rebind], the socket the other devices connect to is opened anew, on
  /// the same port of [portPool] when it is free: iOS takes it back from an
  /// app in the background, and the other devices could no longer reach
  /// this one. Called with [rebind] when the app comes back to the front on
  /// a phone.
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
        // Closed first, so that its port of the pool is free again.
        _replacing = old;
        await old.close();
        final fresh = await _bind();
        if (!identical(_server, old)) {
          // Stopped meanwhile.
          await fresh.close();
          return;
        }
        _serve(fresh);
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
    _networkTimer?.cancel();
    _networkTimer = null;
    _deniedTimer?.cancel();
    _deniedTimer = null;
    networkDenied = false;
    for (final t in [..._answerTimers.values, ..._busyTimers.values]) {
      t.cancel();
    }
    _answerTimers.clear();
    _busyTimers.clear();
    _busyWait.clear();
    // Emptied first: leaving the pairing screen may stop at the same time.
    final subscriptions = [..._subscriptions];
    _subscriptions.clear();
    for (final s in subscriptions) {
      await s.cancel();
    }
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
    // Refused while it started: tried again sooner now that it is watched.
    if (networkDenied) _onDenied(true);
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
    _remembered = await PeerAddresses(db).all();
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
    await PeerAddresses(await database()).forget(id);
    found.remove(id);
    await _reloadPeers();
    if (peers.isEmpty && !pairingOpen) await stop();
  }

  /// A session with every paired device that can be tried: found, or
  /// reached before at an address this device remembers. With [lookAgain]
  /// ("Sync now"), a paired device not found is looked for first, this
  /// device announced anew.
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
        if (canTry(p.id)) syncWith(p.id),
    ]);
  }

  /// Whether a session with paired device [id] can be tried: it is found,
  /// or this device remembers where it reached it.
  bool canTry(String id) =>
      found.containsKey(id) || (_remembered[id]?.addresses.isNotEmpty ?? false);

  Future<void> _tick() async {
    if (peers.isEmpty) return;
    final recorder = SyncRecorder.of(await database());
    if (await recorder.enabled) {
      if (await recorder.dirty) {
        await syncNow();
      } else {
        final known = await recorder.vector();
        await Future.wait([
          for (final p in peers)
            if (_isBehind(p, known) && canTry(p.id)) syncWith(p.id),
        ]);
      }
    }
    _tryAbsent();
  }

  /// Whether [peer] lacked something this device knows ([known]) at the end
  /// of their last session (#254): what is written while a session runs is
  /// recorded by its end, too late to be sent, and is no longer dirty. After
  /// a failure, the device is tried again when it is found again or when
  /// something is written.
  static bool _isBehind(SyncPeer peer, VersionVector known) {
    final vector = peer.vector;
    return vector != null &&
        peer.lastError == null &&
        known.values.any((stamp) => !coveredBy(stamp, vector));
  }

  /// Paired devices not found are tried at the addresses this device
  /// remembers: their announcement may not come (#236). Tried again after
  /// [interval], doubled at each failure, up to [lastRetry].
  void _tryAbsent() {
    final now = DateTime.now();
    for (final p in peers) {
      if (found.containsKey(p.id) || syncing.contains(p.id)) continue;
      if (!canTry(p.id)) continue;
      final next = _absentNext[p.id];
      if (next != null && now.isBefore(next)) continue;
      final wait = _absentWait[p.id] ?? interval;
      _absentNext[p.id] = now.add(wait);
      final doubled = wait * 2;
      _absentWait[p.id] = doubled > lastRetry ? lastRetry : doubled;
      unawaited(syncWith(p.id));
    }
  }

  final _absentNext = <String, DateTime>{};
  final _absentWait = <String, Duration>{};

  /// Where each paired device was last reached (`sync_meta`).
  Map<String, PeerAddress> _remembered = const {};

  /// When a session with each device last started, from either side.
  final _contactAt = <String, DateTime>{};
  final _answerTimers = <String, Timer>{};

  Timer? _networkTimer;
  String? _network;

  /// Another Wi-Fi, a new address: the devices are looked for again, those
  /// not found tried at once where they were last reached.
  Future<void> _checkNetwork() async {
    String now;
    try {
      now = await networkState();
    } catch (_) {
      return;
    }
    final before = _network;
    _network = now;
    if (before == null || before == now || !running) return;
    _absentNext.clear();
    _absentWait.clear();
    await refreshDiscovery();
    _tryAbsent();
  }

  void _onFound(FoundDevice device) {
    final before = found[device.id];
    found[device.id] = device;
    notifyListeners();
    final id = device.id;
    final me = _identity?.id;
    if (before != null && before.port == device.port) return;
    if (me == null || !isPaired(id)) return;
    _absentNext.remove(id);
    _absentWait.remove(id);
    // When a paired device appears, or comes back on another port (it
    // restarted), the one with the smaller id starts a session, so that
    // they do not both start at once. The other starts it itself if none
    // came after [answerWait]: the first one may not be able to reach it
    // (a firewall that lets only this side connect, #236).
    if (me.compareTo(id) < 0) {
      unawaited(syncWith(id));
      return;
    }
    final seen = DateTime.now();
    _answerTimers.remove(id)?.cancel();
    _answerTimers[id] = Timer(answerWait, () {
      _answerTimers.remove(id);
      final contact = _contactAt[id];
      if (!running || syncing.contains(id)) return;
      if (contact != null && !contact.isBefore(seen)) return;
      unawaited(syncWith(id));
    });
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
    final peer = peers.where((p) => p.id == id).firstOrNull;
    if (identity == null || peer == null || !canTry(id)) return;
    if (syncing.contains(id)) return;
    syncing.add(id);
    _contactAt[id] = DateTime.now();
    notifyListeners();
    SecureChannel? channel;
    try {
      channel = await _open(id, identity, peer);
      await _session(id, channel, outgoing: true);
    } catch (e) {
      await _failed(id, e);
    } finally {
      await channel?.close();
      syncing.remove(id);
      await _reloadPeers();
    }
  }

  /// Opens a session's channel to paired device [peer]: at its announced
  /// address and port, at the addresses this device remembers, and on the
  /// ports of the pool, all tried at once (#236). A socket that connects
  /// may be another program, or another Cephal on the same machine: the
  /// handshake, which only the paired device completes, is tried on each
  /// in turn until one does.
  Future<SecureChannel> _open(
    String id,
    DeviceIdentity identity,
    SyncPeer peer,
  ) async {
    final announced = found[id];
    final remembered = _remembered[id];
    final targets = <(String, int, bool)>[];
    final seen = <String>{};
    void add(List<String> hosts, int? port, {required bool announced}) {
      if (port == null || port <= 0) return;
      for (final host in hosts) {
        if (seen.add('$host|$port')) targets.add((host, port, announced));
      }
    }

    final announcedHosts =
        announced == null
            ? const <String>[]
            : await candidates(announced.addresses);
    final rememberedHosts =
        remembered == null
            ? const <String>[]
            : await candidates(remembered.addresses);
    add(announcedHosts, announced?.port, announced: true);
    add(rememberedHosts, remembered?.port, announced: false);
    for (final port in portPool) {
      add(announcedHosts, port, announced: false);
      add(rememberedHosts, port, announced: false);
    }
    if (targets.isEmpty) throw const ChannelException('no address');

    final connected = StreamController<(Socket, bool)>();
    // Every socket that connected: all but the one kept are closed, so that
    // the other side does not wait for a handshake that never comes.
    final opened = <Socket>[];
    var pending = targets.length;
    Object? lastConnectError;
    for (final (host, port, isAnnounced) in targets) {
      Socket.connect(
            host,
            port,
            timeout: Duration(seconds: isAnnounced ? 5 : 3),
          )
          .then(
            (socket) {
              if (connected.isClosed) {
                socket.destroy();
              } else {
                opened.add(socket);
                connected.add((socket, isAnnounced));
              }
            },
            onError: (Object e) {
              lastConnectError = e;
            },
          )
          .whenComplete(() {
            if (--pending == 0 && !connected.isClosed) connected.close();
          });
    }

    Object? announcedError;
    final queue = StreamIterator(connected.stream);
    try {
      while (await queue.moveNext()) {
        final (socket, isAnnounced) = queue.current;
        try {
          final channel = await SecureChannel.connect(
            socket,
            mode: ChannelMode.sync,
            staticKey: identity.keyPair,
            remoteStatic: peer.publicKey,
            handshakeTimeout: Duration(seconds: isAnnounced ? 15 : 3),
          );
          for (final other in opened) {
            if (!identical(other, socket)) other.destroy();
          }
          return channel;
        } catch (e) {
          socket.destroy();
          // Only what the announced address answers is the device's own
          // refusal; a guess may have reached another program.
          if (isAnnounced) announcedError ??= e;
        }
      }
    } finally {
      // Not awaited: its done event waits for a reader, and there is none
      // once a channel is kept. Sockets that connect later are closed.
      await queue.cancel();
      if (!connected.isClosed) unawaited(connected.close());
    }
    throw announcedError ??
        ChannelException('cannot reach the device: $lastConnectError');
  }

  Future<void> _session(
    String id,
    SecureChannel channel, {
    required bool outgoing,
  }) async {
    final db = await database();
    final result =
        await SyncSession(
          channel,
          SyncApplier.of(db),
          recoveredTitle: recoveredTitle(),
          attachments: attachments,
        ).run();
    await SyncPeers(db).recordSession(id, result.peerVector, DateTime.now());
    await SyncModel.recordPeer(db, id, result.peerLevel);
    _retryDelay = firstRetry;
    _absentNext.remove(id);
    _absentWait.remove(id);
    _busyWait.remove(id);
    await _remember(id, channel, outgoing: outgoing);
    _synced.add(id);
  }

  /// Keeps where [id] was reached, for when its announcement does not come;
  /// a device reached that way is shown on the network.
  Future<void> _remember(
    String id,
    SecureChannel channel, {
    required bool outgoing,
  }) async {
    final announced = found[id];
    final address = channel.remoteAddress;
    // The port it listens on: the one connected to, or the announced one
    // (a session it started comes from another port).
    final port = outgoing ? channel.remotePort : announced?.port;
    final addresses = [if (address != null) address, ...?announced?.addresses];
    try {
      final now = await PeerAddresses(
        await database(),
      ).remember(id, addresses, port);
      _remembered = {..._remembered, id: now};
      if (announced == null && outgoing && address != null && port != null) {
        found[id] = FoundDevice(
          id: id,
          platform: '',
          addresses: [address],
          port: port,
        );
        notifyListeners();
      }
    } catch (e) {
      debugPrint('sync: address not kept: $e');
    }
  }

  Future<void> _failed(String id, Object e) async {
    // Both started at once and refused each other's session: the one with
    // the smaller id tries again at once, the other later if nothing came
    // meanwhile. Not a failure.
    if (e is ChannelException && e.message == _busy) {
      _afterBusy(id);
      return;
    }
    _busyWait.remove(id);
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

  void _afterBusy(String id) {
    final me = _identity?.id;
    if (me == null) return;
    final at = DateTime.now();
    final first = me.compareTo(id) < 0 ? answerWait ~/ 8 : answerWait;
    // Longer each time: the other may be busy for long, or stuck (a version
    // before 0.7.6), and was then asked twice a second, for hours.
    final wait = _busyWait[id] ?? first;
    final doubled = wait * 2;
    _busyWait[id] = doubled > lastRetry ? lastRetry : doubled;
    _busyTimers.remove(id)?.cancel();
    _busyTimers[id] = Timer(wait, () {
      _busyTimers.remove(id);
      if (!running || syncing.contains(id)) return;
      final contact = _contactAt[id];
      // The one with the smaller id always tries again; the other only if
      // the first did not come back.
      if (me.compareTo(id) > 0 && contact != null && contact.isAfter(at)) {
        return;
      }
      unawaited(syncWith(id));
    });
  }

  final _busyTimers = <String, Timer>{};
  final _busyWait = <String, Duration>{};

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
    _contactAt[id] = DateTime.now();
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
      await _session(id, channel, outgoing: false);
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
