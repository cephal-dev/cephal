import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/sync/attachment_files.dart';
import 'package:Cephal/sync/sync_changes.dart';
import 'package:Cephal/sync/sync_model.dart';
import 'package:Cephal/sync/sync_recorder.dart';

/// The messages of a sync session (sync design §7.3, §7.4) in a small
/// binary format: CRDT states are bytes, so not JSON. Integers are LEB128
/// varints, strings UTF-8 with their length, a missing value one 0 byte.
class WireWriter {
  final _out = BytesBuilder(copy: false);

  Uint8List takeBytes() => _out.takeBytes();

  void byte(int b) => _out.addByte(b);

  void uint(int value) {
    if (value < 0) throw ArgumentError.value(value, 'value', 'negative');
    var v = value;
    while (v >= 0x80) {
      _out.addByte((v & 0x7f) | 0x80);
      v >>= 7;
    }
    _out.addByte(v);
  }

  void bytes(List<int> b) {
    uint(b.length);
    _out.add(b);
  }

  void string(String s) => bytes(utf8.encode(s));

  void optString(String? s) {
    if (s == null) return byte(0);
    byte(1);
    string(s);
  }

  void optBytes(List<int>? b) {
    if (b == null) return byte(0);
    byte(1);
    bytes(b);
  }

  void float64(double d) => _out.add(
    (ByteData(8)..setFloat64(0, d, Endian.little)).buffer.asUint8List(),
  );

  void int64(int i) => _out.add(
    (ByteData(8)..setInt64(0, i, Endian.little)).buffer.asUint8List(),
  );

  void vector(VersionVector v) {
    uint(v.length);
    for (final e in v.entries) {
      string(e.key);
      string(e.value);
    }
  }
}

/// A message that does not parse.
class WireException implements Exception {
  const WireException(this.message);

  final String message;

  @override
  String toString() => 'WireException: $message';
}

class WireReader {
  WireReader(this._data);

  final Uint8List _data;
  int _at = 0;

  bool get atEnd => _at >= _data.length;

  void _need(int n) {
    if (_at + n > _data.length) throw const WireException('truncated');
  }

  int byte() {
    _need(1);
    return _data[_at++];
  }

  int uint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final b = byte();
      if (shift > 56) throw const WireException('varint too long');
      result |= (b & 0x7f) << shift;
      if (b < 0x80) return result;
      shift += 7;
    }
  }

  Uint8List bytes() {
    final n = uint();
    _need(n);
    final out = Uint8List.sublistView(_data, _at, _at + n);
    _at += n;
    return Uint8List.fromList(out);
  }

  String string() {
    final n = uint();
    _need(n);
    final out = utf8.decode(Uint8List.sublistView(_data, _at, _at + n));
    _at += n;
    return out;
  }

  bool _present() => switch (byte()) {
    0 => false,
    1 => true,
    _ => throw const WireException('bad optional'),
  };

  String? optString() => _present() ? string() : null;

  Uint8List? optBytes() => _present() ? bytes() : null;

  double float64() {
    _need(8);
    final d = ByteData.sublistView(
      _data,
      _at,
      _at + 8,
    ).getFloat64(0, Endian.little);
    _at += 8;
    return d;
  }

  int int64() {
    _need(8);
    final i = ByteData.sublistView(
      _data,
      _at,
      _at + 8,
    ).getInt64(0, Endian.little);
    _at += 8;
    return i;
  }

  VersionVector vector() {
    final n = uint();
    return {for (var i = 0; i < n; i++) string(): string()};
  }
}

/// The kinds of message after the handshake.
enum WireKind {
  hello,
  changes,
  done,
  error,
  pairReply,
  fileGet,
  fileHeader,
  fileChunk,
  filesDone,
}

/// `hello` (§7.4, step 1).
///
/// Every version must be able to read it, to see which format to speak or
/// why it cannot (§7.7). So it keeps the layout of protocol 6 (kind,
/// protocol, replica, vector), and the fields added since travel as entries
/// of the vector whose key starts with `~`, which a replica id never does:
/// protocol 6 reads them as a vector entry and refuses "protocol 7", and a
/// later field is ignored by a version that does not know it.
class Hello {
  const Hello({
    required this.protocol,
    required this.replica,
    required this.vector,
    int? oldest,
    this.level,
    this.seen,
  }) : oldest = oldest ?? protocol;

  /// The newest message format this device speaks.
  final int protocol;

  /// The oldest message format it still speaks.
  final int oldest;
  final String replica;
  final VersionVector vector;

  /// Its data level (`SyncModel.level`), null before protocol 7.
  final int? level;

  /// The highest data level it heard of, and when.
  final ModelSeen? seen;

  static const _oldestKey = '~oldest';
  static const _levelKey = '~level';
  static const _seenKey = '~seen';

  /// The vector as sent: [vector] and the fields after it.
  VersionVector get _sentVector => {
    ...vector,
    _oldestKey: '$oldest',
    if (level != null) _levelKey: '$level',
    if (seen != null) _seenKey: seen!.encode(),
  };

  static Hello _read(int protocol, String replica, VersionVector sent) {
    final vector = <String, String>{};
    final fields = <String, String>{};
    for (final MapEntry(:key, :value) in sent.entries) {
      (key.startsWith('~') ? fields : vector)[key] = value;
    }
    return Hello(
      protocol: protocol,
      replica: replica,
      vector: vector,
      oldest: int.tryParse(fields[_oldestKey] ?? ''),
      level: int.tryParse(fields[_levelKey] ?? ''),
      seen: ModelSeen.parse(fields[_seenKey]),
    );
  }
}

/// What the device tells the other while pairing, inside the encrypted
/// handshake: its name, shown in the list of paired devices.
class DeviceInfo {
  const DeviceInfo({required this.name, required this.platform});

  final String name;
  final String platform;

  Uint8List encode() {
    final w =
        WireWriter()
          ..string(name)
          ..string(platform);
    return w.takeBytes();
  }

  static DeviceInfo decode(Uint8List data) {
    final r = WireReader(data);
    return DeviceInfo(name: r.string(), platform: r.string());
  }
}

class Wire {
  static Uint8List hello(Hello h) {
    final w =
        WireWriter()
          ..byte(WireKind.hello.index)
          ..uint(h.protocol)
          ..string(h.replica)
          ..vector(h._sentVector);
    return w.takeBytes();
  }

  static Uint8List done() => Uint8List.fromList([WireKind.done.index]);

  static Uint8List error(String message) {
    final w =
        WireWriter()
          ..byte(WireKind.error.index)
          ..string(message);
    return w.takeBytes();
  }

  /// The user's answer to the pairing code: confirmed or not.
  static Uint8List pairReply(bool confirmed) =>
      Uint8List.fromList([WireKind.pairReply.index, confirmed ? 1 : 0]);

  /// Asks for the file of [reference] from [offset] (§7.6).
  static Uint8List fileGet(String reference, int offset) {
    final w =
        WireWriter()
          ..byte(WireKind.fileGet.index)
          ..string(reference)
          ..uint(offset);
    return w.takeBytes();
  }

  /// The answer to [fileGet]: the file's size and hash, or null when this
  /// device cannot send it. The chunks follow.
  static Uint8List fileHeader(String reference, FileMeta? meta) {
    final w =
        WireWriter()
          ..byte(WireKind.fileHeader.index)
          ..string(reference);
    if (meta == null) {
      w.byte(0);
    } else {
      w
        ..byte(1)
        ..uint(meta.size)
        ..bytes(meta.sha256);
    }
    return w.takeBytes();
  }

  static Uint8List fileChunk(Uint8List data) {
    final w =
        WireWriter()
          ..byte(WireKind.fileChunk.index)
          ..bytes(data);
    return w.takeBytes();
  }

  /// The device asks for no more files.
  static Uint8List filesDone() =>
      Uint8List.fromList([WireKind.filesDone.index]);

  static void _block(WireWriter w, BlockChange b) {
    w
      ..string(b.id)
      ..optString(b.parentId)
      ..float64(b.order)
      ..string(b.type)
      ..int64(b.createdAt)
      ..string(b.positionStamp)
      ..string(b.typeStamp)
      ..string(b.contentStamp)
      ..string(b.maxStamp)
      ..optString(b.value)
      ..optBytes(b.text)
      ..byte(b.kind.index);
  }

  static BlockChange _readBlock(WireReader r) => BlockChange(
    id: r.string(),
    parentId: r.optString(),
    order: r.float64(),
    type: r.string(),
    createdAt: r.int64(),
    positionStamp: r.string(),
    typeStamp: r.string(),
    contentStamp: r.string(),
    maxStamp: r.string(),
    value: r.optString(),
    text: r.optBytes(),
    kind: _kind(r.byte()),
  );

  static ContentKind _kind(int index) {
    if (index >= ContentKind.values.length) {
      throw WireException('unknown content kind $index');
    }
    return ContentKind.values[index];
  }

  static Uint8List changes(SyncChanges c) {
    final w =
        WireWriter()
          ..byte(WireKind.changes.index)
          ..string(c.replica)
          ..vector(c.vector)
          ..uint(c.blocks.length);
    for (final b in c.blocks) {
      _block(w, b);
    }
    w.uint(c.properties.length);
    for (final p in c.properties) {
      w
        ..string(p.blockId)
        ..string(p.key)
        ..optString(p.value)
        ..string(p.stamp);
    }
    w.uint(c.tombstones.length);
    for (final t in c.tombstones) {
      w
        ..string(t.blockId)
        ..string(t.stamp)
        ..vector(t.seen);
      if (t.block case final b?) {
        w.byte(1);
        _block(w, b);
      } else {
        w.byte(0);
      }
    }
    return w.takeBytes();
  }

  static SyncChanges _readChanges(WireReader r) {
    final replica = r.string();
    final vector = r.vector();
    final blocks = [for (var i = r.uint(); i > 0; i--) _readBlock(r)];
    final properties = [
      for (var i = r.uint(); i > 0; i--)
        PropertyChange(
          blockId: r.string(),
          key: r.string(),
          value: r.optString(),
          stamp: r.string(),
        ),
    ];
    final tombstones = <TombstoneChange>[];
    for (var i = r.uint(); i > 0; i--) {
      final id = r.string();
      final stamp = r.string();
      final seen = r.vector();
      final block = r._present() ? _readBlock(r) : null;
      tombstones.add(
        TombstoneChange(blockId: id, stamp: stamp, seen: seen, block: block),
      );
    }
    return SyncChanges(
      replica: replica,
      vector: vector,
      blocks: blocks,
      properties: properties,
      tombstones: tombstones,
    );
  }

  static FileHeader _readHeader(WireReader r) {
    final reference = r.string();
    if (!r._present()) return FileHeader(reference, null);
    final size = r.uint();
    final hash = r.bytes();
    if (hash.length != 32) throw const WireException('bad hash');
    return FileHeader(reference, FileMeta(size: size, sha256: hash));
  }

  /// Reads one message: a [Hello], a [SyncChanges], `null` for `done`, a
  /// [WireError], a [PairReply], or one of the file messages ([FileGet],
  /// [FileHeader], [FileChunk], [FilesDone]).
  static Object? read(Uint8List data) {
    final r = WireReader(data);
    final kind = r.byte();
    if (kind >= WireKind.values.length) {
      throw WireException('unknown message $kind');
    }
    // A later version may add to `hello` (§7.7): what follows is not read.
    if (WireKind.values[kind] == WireKind.hello) {
      return Hello._read(r.uint(), r.string(), r.vector());
    }
    final Object? out = switch (WireKind.values[kind]) {
      WireKind.hello => throw StateError('read above'),
      WireKind.changes => _readChanges(r),
      WireKind.done => null,
      WireKind.error => WireError(r.string()),
      WireKind.pairReply => PairReply(r.byte() == 1),
      WireKind.fileGet => FileGet(r.string(), r.uint()),
      WireKind.fileHeader => _readHeader(r),
      WireKind.fileChunk => FileChunk(r.bytes()),
      WireKind.filesDone => const FilesDone(),
    };
    if (!r.atEnd) throw const WireException('trailing bytes');
    return out;
  }

  /// [changes] cut in batches of about [size] rows (§7.4, step 3). A block
  /// goes with its properties; only the last batch carries the sender's
  /// vector, so that the receiver advances its own once it has them all.
  static List<SyncChanges> batches(SyncChanges changes, {int size = 500}) {
    final byBlock = <String, List<PropertyChange>>{};
    for (final p in changes.properties) {
      (byBlock[p.blockId] ??= []).add(p);
    }
    final out = <SyncChanges>[];
    var blocks = <BlockChange>[];
    var properties = <PropertyChange>[];
    var tombstones = <TombstoneChange>[];
    var count = 0;
    void cut() {
      out.add(
        SyncChanges(
          replica: changes.replica,
          vector: const {},
          blocks: blocks,
          properties: properties,
          tombstones: tombstones,
        ),
      );
      blocks = [];
      properties = [];
      tombstones = [];
      count = 0;
    }

    void addProperties(String blockId) {
      final own = byBlock.remove(blockId);
      if (own == null) return;
      properties.addAll(own);
      count += own.length;
    }

    for (final b in changes.blocks) {
      blocks.add(b);
      count++;
      addProperties(b.id);
      if (count >= size) cut();
    }
    for (final t in changes.tombstones) {
      tombstones.add(t);
      count++;
      addProperties(t.blockId);
      if (count >= size) cut();
    }
    for (final rest in byBlock.values) {
      for (final p in rest) {
        properties.add(p);
        if (++count >= size) cut();
      }
    }
    if (count > 0 || out.isEmpty) cut();
    final last = out.removeLast();
    out.add(
      SyncChanges(
        replica: last.replica,
        vector: changes.vector,
        blocks: last.blocks,
        properties: last.properties,
        tombstones: last.tombstones,
      ),
    );
    return out;
  }
}

/// An `error` message: the other side stopped the session.
class WireError {
  const WireError(this.message);

  final String message;
}

/// The other side's answer to the pairing code.
class PairReply {
  const PairReply(this.confirmed);

  final bool confirmed;
}

/// Asks for a file from an offset (§7.6).
class FileGet {
  const FileGet(this.reference, this.offset);

  final String reference;
  final int offset;
}

/// The answer to a [FileGet]: null [meta] when the device cannot send it.
class FileHeader {
  const FileHeader(this.reference, this.meta);

  final String reference;
  final FileMeta? meta;
}

/// A piece of the file of the last [FileHeader].
class FileChunk {
  const FileChunk(this.data);

  final Uint8List data;
}

/// The device asks for no more files.
class FilesDone {
  const FilesDone();
}
