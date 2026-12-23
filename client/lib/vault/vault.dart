import 'dart:async';

import 'package:Cephal/models/home_sort.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/sync/net/device_identity.dart';
import 'package:Cephal/sync/net/sync_peers.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
import 'package:Cephal/vault/vault_grant.dart';
import 'package:Cephal/vault/vault_header.dart';
import 'package:Cephal/vault/vault_item.dart';
import 'package:Cephal/vault/vault_store.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

enum VaultState {
  /// Not read yet.
  loading,

  /// There is none.
  none,

  /// It came from another device, and this one does not have its key: it
  /// asks the other for it, or takes the recovery sheet.
  away,
  locked,
  open,
}

/// How a device is to keep the key of the vault.
sealed class VaultKeep {
  const VaultKeep();
}

/// Behind Face ID, the fingerprint or the phone's code. [reason] is what the
/// phone says when it asks.
class KeepWithDevice extends VaultKeep {
  const KeepWithDevice({this.reason});

  final String? reason;
}

class KeepWithCode extends VaultKeep {
  const KeepWithCode(this.code);

  final String code;
}

/// Another device of the user, that asks to open the vault too.
typedef VaultRequest = ({String device, String name, DateTime at});

/// The vault of this device (FR-11.17, `docs/VAULT_DESIGN.md`): made, opened
/// and locked here, its items read and changed while it is open.
///
/// The key and the items are in memory only while it is open.
class Vault extends ChangeNotifier {
  Vault({
    required this.database,
    required this.deviceName,
    required this.identity,
    required this.keys,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _fromSync = SyncEvents.vault.listen((_) => unawaited(reload()));
  }

  /// The vault of the running app, set in `main.dart`.
  static Vault? current;

  /// Called when the user does something in the vault (`VaultAutoLock`).
  VoidCallback? onUse;

  final Future<Database> Function() database;

  /// The name of this device, written in the versions made on it.
  final String Function() deviceName;

  /// This device's key pair, the one of the sync.
  final Future<DeviceIdentity> Function() identity;

  /// Where the key of the vault stays on this device.
  final DeviceKeys keys;
  final DateTime Function() _clock;
  late final StreamSubscription<void> _fromSync;

  VaultState get state => _state;
  var _state = VaultState.loading;

  /// How the vault opens on this device; null when it cannot yet.
  UnlockWay? get way => _way;
  UnlockWay? _way;

  /// The devices that ask for the key, while the vault is open here.
  List<VaultRequest> get requests => _requests;
  var _requests = const <VaultRequest>[];

  /// Whether another device gave this one the key: [accept] ends it.
  bool get isGiven => _grant != null;
  VaultGrant? _grant;

  /// Whether this device asked for the key.
  bool get hasAsked => _asked;
  var _asked = false;

  VaultHeader? _header;
  Uint8List? _key;
  var _items = <String, VaultItem>{};

  /// How many versions did not open: damaged, or of a newer Cephal.
  int get unreadable => _unreadable;
  var _unreadable = 0;

  /// The items, by name; none while the vault is locked.
  List<VaultItem> get items => _sorted((i) => !i.deleted);

  /// The items deleted in the last 30 days.
  List<VaultItem> get trash => _sorted((i) => i.deleted);

  VaultItem? item(String id) => _items[id];

  List<VaultItem> _sorted(bool Function(VaultItem) test) =>
      _items.values.where(test).toList()..sort((a, b) {
        final byName = HomeSort.fold(
          a.data.name,
        ).compareTo(HomeSort.fold(b.data.name));
        return byName != 0 ? byName : a.id.compareTo(b.id);
      });

  Future<VaultStore> get _store async => VaultStore(await database());

  @override
  void dispose() {
    unawaited(_fromSync.cancel());
    _forget();
    super.dispose();
  }

  void _forget() {
    _key?.fillRange(0, _key!.length, 0);
    _key = null;
    _items = {};
    _unreadable = 0;
  }

  /// Reads what there is, at the start and after a sync or a restore.
  Future<void> reload() => _serial(() async {
    final store = await _store;
    final vaults = await store.vaults();
    if (vaults.isEmpty) {
      _forget();
      _header = null;
      _become(VaultState.none);
      return;
    }
    final header = await store.header(vaults.first);
    if (header == null) return;
    final same = header.vaultId == _header?.vaultId;
    _header = header;
    _way = await keys.wayOf(header.vaultId);
    await _readAccess(store, header);
    final key = _key;
    // Another vault than the one that was open: its key opens nothing here.
    if (key == null || !same) {
      _forget();
      _become(_way == null ? VaultState.away : VaultState.locked);
      return;
    }
    await _finish(store);
  });

  /// Reads the items with [_key], and shows the vault open; locked meanwhile,
  /// nothing of it stays.
  Future<void> _finish(VaultStore store, {bool tidy = false}) async {
    await _read(store, Uint8List.fromList(_key!));
    if (tidy && _key != null) await _tidy(store);
    if (_key != null) return _become(VaultState.open);
    _forget();
    _become(_way == null ? VaultState.away : VaultState.locked);
  }

  /// How long a request stays: one forgotten is not granted months later.
  static const requestFor = Duration(days: 7);

  Future<void> _readAccess(VaultStore store, VaultHeader header) async {
    final me = (await identity()).id;
    final peers = {
      for (final p in await SyncPeers(store.db).all()) p.id: p.name,
    };
    final requests = <VaultRequest>[];
    _grant = null;
    _asked = false;
    for (final (:id, :content) in await store.access(header.vaultId)) {
      if (content['kind'] == 'grant') {
        if (_way != null || content['to'] != me) continue;
        try {
          _grant = VaultGrant.fromJson(content);
        } on VaultException {
          continue;
        }
      }
      final device = content['device'];
      final at = content['at'];
      // Each device writes in its own place only.
      if (content['kind'] != 'request' ||
          device is! String ||
          at is! int ||
          id != VaultStore.accessId(header.vaultId, device)) {
        continue;
      }
      if (device == me) {
        _asked = true;
        continue;
      }
      // Only a device paired with this one, under the name it has here: a
      // request says what it wants.
      final name = peers[device];
      final asked = DateTime.fromMillisecondsSinceEpoch(at);
      if (name == null || _clock().difference(asked) > requestFor) continue;
      requests.add((device: device, name: name, at: asked));
    }
    _requests = requests;
  }

  void _become(VaultState state) {
    _state = state;
    notifyListeners();
  }

  /// One change at a time: two would each start from the other's past.
  Future<void> _last = Future.value();
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _keep(String vault, Uint8List key, VaultKeep how) async {
    switch (how) {
      case KeepWithDevice(:final reason):
        await keys.keepWithDevice(vault, key, reason: reason);
        _way = UnlockWay.device;
      case KeepWithCode(:final code):
        await keys.keepWithCode(vault, key, code);
        _way = UnlockWay.code;
    }
  }

  /// The data level that knows the vault ([SyncModel]).
  static const level = 9;

  /// The paired devices to update before a vault can be made: an older
  /// Cephal would show it as something unknown, that can be deleted.
  Future<List<String>> outdatedDevices() async =>
      SyncModel.peersUnder(await database(), level);

  /// Whether this device is alone to have the vault: lost, all is lost.
  Future<bool> isOnlyHere() async => SyncPeers(await database()).isEmpty();

  /// Until when no code is taken here, after too many wrong ones.
  Future<DateTime?> waitUntil() async {
    final header = _header;
    return header == null ? null : keys.waitUntil(header.vaultId);
  }

  /// Makes the vault, open, and gives the recovery key to print: it is shown
  /// once, and kept nowhere.
  Future<RecoveryKey> create(VaultKeep how) => _serial(() async {
    final store = await _store;
    if ((await store.vaults()).isNotEmpty) {
      throw StateError('there is a vault already');
    }
    final made = await VaultHeader.create(vaultId: IdFactory.generate());
    // First: with a phone that did not recognise its user, nothing is made.
    await _keep(made.header.vaultId, made.key, how);
    await store.writeHeader(made.header);
    _header = made.header;
    _key = made.key;
    _items = {};
    _become(VaultState.open);
    return made.recovery;
  });

  /// Opens the vault with Face ID, the fingerprint or the phone's code; false
  /// when the user gave up. [VaultError.keyLost] when the phone no longer
  /// has the key.
  Future<bool> unlockWithDevice({String? reason}) =>
      _open((header) => keys.openWithDevice(header.vaultId, reason: reason));

  /// Opens the vault, or throws [VaultError.wrongKey] or [VaultError.wait].
  Future<bool> unlockWithCode(String code) =>
      _open((header) => keys.openWithCode(header.vaultId, code));

  /// Opens the vault with the sheet. When this device had not the key
  /// ([way] null), [keep] is to be called next.
  Future<bool> unlockWithRecoveryKey(RecoveryKey recovery) =>
      _open((header) => header.openWithRecoveryKey(recovery));

  /// Whether [recovery] is the one of this vault's sheet.
  Future<bool> takesRecoveryKey(RecoveryKey recovery) async {
    try {
      await _header?.openWithRecoveryKey(recovery);
      return _header != null;
    } on VaultException {
      return false;
    }
  }

  /// Takes the key another device gave this one, and keeps it as [how] says.
  Future<void> accept(VaultKeep how) => _serial(() async {
    final header = _header;
    final grant = _grant;
    if (header == null || grant == null) throw StateError('no key was given');
    final device = await identity();
    final key = await grant.open(header: header, device: device);
    await _keep(header.vaultId, key, how);
    final store = await _store;
    await store.erase([VaultStore.accessId(header.vaultId, device.id)]);
    _grant = null;
    _key = key;
    await _finish(store);
  });

  /// Changes how this device opens the vault, which is open: another code,
  /// or Face ID instead of one.
  Future<void> keep(VaultKeep how) => _serial(() async {
    final (header, key) = _opened;
    await _keep(header.vaultId, key, how);
    notifyListeners();
  });

  /// Asks the other devices of the user for the key.
  Future<void> ask() => _serial(() async {
    final header = _header;
    if (header == null || _way != null) return;
    final device = (await identity()).id;
    await (await _store).writeAccess(header.vaultId, device, {
      'kind': 'request',
      'device': device,
      'at': _clock().millisecondsSinceEpoch,
    });
    _asked = true;
    notifyListeners();
  });

  /// Gives the key to [device], paired with this one: sealed for the public
  /// key it showed at pairing, which no request can change.
  Future<void> grant(String device) => _serial(() async {
    final (header, key) = _opened;
    final store = await _store;
    final peer = await SyncPeers(store.db).byId(device);
    if (peer == null || deviceIdOf(peer.publicKey) != device) {
      throw StateError('not a paired device');
    }
    final grant = await VaultGrant.make(
      header: header,
      key: key,
      devicePublicKey: peer.publicKey,
    );
    await store.writeAccess(header.vaultId, device, {
      'kind': 'grant',
      ...grant.toJson(),
    });
    _requests = [
      for (final r in _requests)
        if (r.device != device) r,
    ];
    notifyListeners();
  });

  /// Refuses the key to [device].
  Future<void> refuse(String device) => _serial(() async {
    final header = _header;
    if (header == null) return;
    await (await _store).erase([VaultStore.accessId(header.vaultId, device)]);
    _requests = [
      for (final r in _requests)
        if (r.device != device) r,
    ];
    notifyListeners();
  });

  Future<bool> _open(Future<Uint8List?> Function(VaultHeader) open) =>
      _serial(() async {
        final header = _header;
        if (header == null) throw StateError('there is no vault');
        final locks = _locks;
        final Uint8List? key;
        try {
          key = await open(header);
        } on VaultException catch (e) {
          if (e.error == VaultError.keyLost) await _lost(header.vaultId);
          rethrow;
        }
        // Given up, or locked while it was at work: it stays so.
        if (key == null || locks != _locks) return false;
        // The storage of the device held something else.
        if (!await header.isKey(key)) {
          await _lost(header.vaultId);
          throw const VaultException(VaultError.keyLost);
        }
        _key = key;
        final store = await _store;
        await _readAccess(store, header);
        await _finish(store, tidy: true);
        return _state == VaultState.open;
      });

  /// This device has the key no more: it is to be asked for again.
  Future<void> _lost(String vault) async {
    await keys.forget(vault);
    _way = null;
    _become(VaultState.away);
  }

  /// How many times the vault was locked.
  var _locks = 0;

  void lock() {
    _locks++;
    if (_key == null) return;
    _forget();
    _become(_way == null ? VaultState.away : VaultState.locked);
  }

  /// A new recovery key, which closes the sheet printed before.
  Future<RecoveryKey> newRecoveryKey() => _serial(() async {
    final (header, key) = _opened;
    final next = await header.withNewRecoveryKey(key);
    await (await _store).writeHeader(next.header);
    _header = next.header;
    return next.recovery;
  });

  (VaultHeader, Uint8List) get _opened {
    final header = _header;
    final key = _key;
    if (header == null || key == null) throw StateError('the vault is locked');
    // A copy: locking erases the key in memory, and what is being encrypted
    // at that moment must not be with zeros.
    return (header, Uint8List.fromList(key));
  }

  /// Opens every version in [store] with [key].
  Future<void> _read(VaultStore store, Uint8List key) async {
    final vault = _header!.vaultId;
    final versions = <String, List<VaultRevision>>{};
    final known = {
      for (final item in _items.values)
        for (final r in item.revisions) r.id: r,
    };
    var unreadable = 0;
    for (final r in await store.revisions(vault)) {
      try {
        // A version never changes: what was opened once is not again.
        final version =
            known[r.id] ??
            VaultRevision.decode(
              r.id,
              await VaultCrypto.open(
                r.envelope,
                vaultKey: key,
                place: VaultPlace(vault: vault, item: r.item, id: r.id),
              ),
            );
        (versions[r.item] ??= []).add(version);
      } on VaultException catch (e) {
        unreadable++;
        debugPrint('Vault: a version does not open: ${e.error.name}');
      }
    }
    _unreadable = unreadable;
    _items = {
      for (final MapEntry(key: id, value: list) in versions.entries)
        id: VaultItem.of(id, list),
    };
  }

  /// Erases the old versions, and the items deleted long ago.
  Future<void> _tidy(VaultStore store) async {
    final now = _clock();
    final erased = <String>[];
    for (final item in [..._items.values]) {
      if (item.isGone(now)) {
        erased.add(item.id);
        _items.remove(item.id);
        continue;
      }
      final old = item.outdated(now).toSet();
      if (old.isEmpty) continue;
      erased.addAll(old);
      _items[item.id] = VaultItem.of(
        item.id,
        item.revisions.where((r) => !old.contains(r.id)),
      );
    }
    if (erased.isNotEmpty) await store.erase(erased);
  }

  /// Adds an item, and returns its id.
  Future<String> add(VaultData data) async {
    final id = IdFactory.generate();
    await _write(id, (_) => data);
    return id;
  }

  /// Changes [fields] of item [id]: the others stay as they are now, also
  /// those another device changed since the item was shown.
  Future<void> change(String id, Map<String, Object?> fields) =>
      _write(id, (item) => item!.data.copyWith(fields));

  /// Puts item [id] in the vault's trash, for 30 days.
  Future<void> delete(String id) =>
      _write(id, (item) => item!.data, deleted: true);

  /// Takes item [id] out of the trash.
  Future<void> restore(String id) => _write(id, (item) => item!.data);

  /// Writes a new version of item [id], made from all it has now.
  Future<void> _write(
    String id,
    VaultData Function(VaultItem? item) data, {
    bool deleted = false,
  }) => _serial(() async {
    final (header, key) = _opened;
    final item = _items[id];
    // Later than what it follows, even when this device's clock is late.
    var at = _clock().millisecondsSinceEpoch;
    for (final r in item?.revisions ?? const <VaultRevision>[]) {
      if (r.at >= at) at = r.at + 1;
    }
    final version = VaultRevision(
      id: IdFactory.generate(),
      after: item?.heads ?? const [],
      at: at,
      device: deviceName(),
      data: data(item),
      deleted: deleted,
    );
    final store = await _store;
    await store.addRevision(header.vaultId, (
      item: id,
      id: version.id,
      envelope: await VaultCrypto.seal(
        version.encode(),
        vaultKey: key,
        place: VaultPlace(vault: header.vaultId, item: id, id: version.id),
      ),
    ));
    // Locked meanwhile: the change is written, and nothing is kept.
    if (_key == null) return;
    _items = {
      ..._items,
      id: VaultItem.of(id, [version, ...?item?.revisions]),
    };
    await _tidy(store);
    notifyListeners();
  });
}
