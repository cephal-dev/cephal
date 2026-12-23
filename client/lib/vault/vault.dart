import 'dart:async';

import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/sync/sync_applier.dart';
import 'package:Cephal/vault/recovery_key.dart';
import 'package:Cephal/vault/vault_crypto.dart';
import 'package:Cephal/vault/vault_errors.dart';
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
  locked,
  open,
}

/// The vault of this device (FR-11.17, `docs/VAULT_DESIGN.md`): made, opened
/// and locked here, its items read and changed while it is open.
///
/// The key and the items are in memory only while it is open.
class Vault extends ChangeNotifier {
  Vault({
    required this.database,
    required this.deviceName,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _fromSync = SyncEvents.vault.listen((_) => unawaited(reload()));
  }

  final Future<Database> Function() database;

  /// The name of this device, written in the versions made on it.
  final String Function() deviceName;
  final DateTime Function() _clock;
  late final StreamSubscription<void> _fromSync;

  VaultState get state => _state;
  var _state = VaultState.loading;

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
        final byName = a.data.name.toLowerCase().compareTo(
          b.data.name.toLowerCase(),
        );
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
    final key = _key;
    // Another vault than the one that was open: its key opens nothing here.
    if (key == null || header == null || header.vaultId != _header?.vaultId) {
      _forget();
      _header = header;
      _become(VaultState.locked);
      return;
    }
    _header = header;
    await _read(store, key);
    _become(VaultState.open);
  });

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

  /// Makes the vault of this device, open, and gives the recovery key to
  /// print: it is shown once, and kept nowhere.
  Future<RecoveryKey> create(
    String passphrase, {
    VaultKdf kdf = const VaultKdf(),
  }) => _serial(() async {
    final store = await _store;
    if ((await store.vaults()).isNotEmpty) {
      throw StateError('there is a vault already');
    }
    final made = await VaultHeader.create(
      vaultId: IdFactory.generate(),
      passphrase: passphrase,
      kdf: kdf,
    );
    await store.writeHeader(made.header);
    _header = made.header;
    _key = made.key;
    _items = {};
    _become(VaultState.open);
    return made.recovery;
  });

  /// Opens the vault, or throws [VaultError.wrongKey].
  Future<void> unlock(String passphrase) =>
      _open((header) => header.openWithPassphrase(passphrase));

  Future<void> unlockWithRecoveryKey(RecoveryKey recovery) =>
      _open((header) => header.openWithRecoveryKey(recovery));

  Future<void> _open(Future<Uint8List> Function(VaultHeader) open) =>
      _serial(() async {
        final header = _header;
        if (header == null) throw StateError('there is no vault');
        final locks = _locks;
        final key = await open(header);
        // Locked while the passphrase was at work: it stays so.
        if (locks != _locks) return;
        _key = key;
        final store = await _store;
        await _read(store, key);
        await _tidy(store);
        _become(VaultState.open);
      });

  /// How many times the vault was locked.
  var _locks = 0;

  void lock() {
    _locks++;
    if (_key == null) return;
    _forget();
    _become(VaultState.locked);
  }

  /// Changes the passphrase; the one before, or the recovery key, opened the
  /// vault. Backups made before keep the old one.
  Future<void> changePassphrase(
    String passphrase, {
    VaultKdf kdf = const VaultKdf(),
  }) => _serial(() async {
    final (header, key) = _opened;
    final changed = await header.withPassphrase(key, passphrase, kdf: kdf);
    await (await _store).writeHeader(changed);
    _header = changed;
  });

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
    return (header, key);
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
