import 'dart:async';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A Cephal device seen on the local network (sync design §7.1).
class FoundDevice {
  const FoundDevice({
    required this.id,
    required this.platform,
    required this.addresses,
    required this.port,
  });

  /// [deviceIdOf] its public key.
  final String id;
  final String platform;
  final List<String> addresses;
  final int port;
}

/// Finding the other devices and being found.
abstract class Discovery {
  /// Devices that appear or change, and the ids of those that leave.
  Stream<FoundDevice> get found;
  Stream<String> get lost;

  /// True when the system keeps the app from the local network (iOS, macOS:
  /// a permission of the user's), false once this device is announced.
  Stream<bool> get denied;

  Future<void> start({
    required String id,
    required String platform,
    required int port,
  });

  Future<void> stop();

  /// Looks for the other devices again, the announcement left as it is:
  /// those found come again with where they are now.
  Future<void> searchAgain();
}

/// The DNS-SD service type.
const cephalServiceType = '_cephal._tcp';

/// mDNS / DNS-SD through bonsoir. The announcement carries the device id,
/// the platform and the protocol version, never a name of the user's.
class BonsoirNetworkDiscovery implements Discovery {
  final _found = StreamController<FoundDevice>.broadcast();
  final _lost = StreamController<String>.broadcast();
  final _denied = StreamController<bool>.broadcast();
  BonsoirBroadcast? _broadcast;
  StreamSubscription<BonsoirBroadcastEvent>? _announced;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  String? _me;
  final _addresses = <String, Set<String>>{};
  final _ports = <String, int>{};

  @override
  Stream<FoundDevice> get found => _found.stream;

  @override
  Stream<String> get lost => _lost.stream;

  @override
  Stream<bool> get denied => _denied.stream;

  /// Whether [error] is Apple's refusal of the local network
  /// (`kDNSServiceErr_PolicyDenied`, TN3179).
  @visibleForTesting
  static bool isDenial(Object error) =>
      error is PlatformException &&
      '${error.details} ${error.message}'.contains('-65570');

  void _onError(Object error) {
    debugPrint('mDNS: $error');
    if (isDenial(error)) _denied.add(true);
  }

  static String _nameOf(String id) => 'cephal-$id';

  static String? _idOf(BonsoirService s) =>
      s.attributes['id'] ??
      (s.name.startsWith('cephal-') ? s.name.substring(7) : null);

  @override
  Future<void> start({
    required String id,
    required String platform,
    required int port,
  }) async {
    await stop();
    _me = id;
    final service = BonsoirService(
      name: _nameOf(id),
      type: cephalServiceType,
      port: port,
      attributes: {'id': id, 'os': platform, 'v': '1'},
    );
    final broadcast = BonsoirBroadcast(service: service);
    await broadcast.initialize();
    _announced = broadcast.eventStream?.listen((event) {
      if (event is BonsoirBroadcastStartedEvent) _denied.add(false);
    }, onError: _onError);
    await broadcast.start();
    _broadcast = broadcast;
    await _browse();
  }

  Future<void> _browse() async {
    final discovery = BonsoirDiscovery(type: cephalServiceType);
    await discovery.initialize();
    _events = discovery.eventStream?.listen((event) {
      final service = event.service;
      if (service == null) return;
      final id = _idOf(service);
      if (id == null || id == _me) return;
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          Future.sync(
            () => discovery.serviceResolver.resolveService(service),
          ).catchError((Object e) => debugPrint('mDNS resolve failed: $e'));
        case BonsoirDiscoveryServiceResolvedEvent() ||
            BonsoirDiscoveryServiceUpdatedEvent():
          if (service.hostAddresses.isEmpty) return;
          // Each resolution may give some of the addresses: keep them all.
          final addresses = _addresses[id] ??= <String>{};
          if (_ports[id] != service.port) addresses.clear();
          _ports[id] = service.port;
          addresses.addAll(service.hostAddresses);
          _found.add(
            FoundDevice(
              id: id,
              platform: service.attributes['os'] ?? '',
              addresses: [...addresses],
              port: service.port,
            ),
          );
        case BonsoirDiscoveryServiceLostEvent():
          _addresses.remove(id);
          _ports.remove(id);
          _lost.add(id);
        default:
      }
    }, onError: _onError);
    await discovery.start();
    _discovery = discovery;
  }

  @override
  Future<void> stop() async {
    await _stopBrowsing();
    await _announced?.cancel();
    _announced = null;
    try {
      await _broadcast?.stop();
    } catch (e) {
      debugPrint('mDNS stop failed: $e');
    }
    _broadcast = null;
  }

  @override
  Future<void> searchAgain() async {
    if (_broadcast == null) return;
    await _stopBrowsing();
    await _browse();
  }

  Future<void> _stopBrowsing() async {
    await _events?.cancel();
    _events = null;
    try {
      await _discovery?.stop();
    } catch (e) {
      debugPrint('mDNS stop failed: $e');
    }
    _discovery = null;
    // What the next search resolves is all there is: an address of before
    // may be gone (a temporary IPv6 address, #236).
    _addresses.clear();
    _ports.clear();
  }
}

/// Devices in one process that find each other: tests.
class LocalDiscovery implements Discovery {
  LocalDiscovery(this.network);

  final LocalNetwork network;
  final _found = StreamController<FoundDevice>.broadcast();
  final _lost = StreamController<String>.broadcast();
  final _denied = StreamController<bool>.broadcast();
  String? _me;

  /// Whether this device is kept from the network, as iOS does.
  bool isDenied = false;

  @override
  Stream<FoundDevice> get found => _found.stream;

  @override
  Stream<String> get lost => _lost.stream;

  @override
  Stream<bool> get denied => _denied.stream;

  @override
  Future<void> start({
    required String id,
    required String platform,
    required int port,
  }) async {
    _denied.add(isDenied);
    if (isDenied) return;
    _me = id;
    final me = FoundDevice(
      id: id,
      platform: platform,
      addresses: const ['127.0.0.1'],
      port: port,
    );
    for (final other in network._devices.values) {
      if (other.$1._me != id) {
        _found.add(other.$2);
        other.$1._found.add(me);
      }
    }
    network._devices[id] = (this, me);
  }

  @override
  Future<void> searchAgain() async {
    final me = _me;
    if (me == null) return;
    for (final other in network._devices.values) {
      if (other.$1._me != me) _found.add(other.$2);
    }
  }

  @override
  Future<void> stop() async {
    final me = _me;
    if (me == null) return;
    network._devices.remove(me);
    for (final other in network._devices.values) {
      other.$1._lost.add(me);
    }
    _me = null;
  }
}

class LocalNetwork {
  final _devices = <String, (LocalDiscovery, FoundDevice)>{};
}
