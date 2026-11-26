import 'dart:convert';
import 'dart:typed_data';

import 'package:Cephal/sync/text_crdt.dart';
import 'package:Cephal/sync/text_diff.dart';
import 'package:crypto/crypto.dart';

/// One character of a [FugueText], a node of its tree. The root is a node
/// too, with no character.
class _Node {
  _Node(this.replica, this.seq, this.parent, this.right, this.char);

  final String replica;
  final int seq;
  final _Node? parent;

  /// Whether the node is a right child of [parent] (after it) or a left
  /// child (before it).
  final bool right;

  /// The code point; [_unknown] for a node received already deleted.
  int char;
  bool deleted = false;
  List<_Node>? lefts;
  List<_Node>? rights;
}

const _unknown = -1;

/// A run of a state: ids `start` to `start + length - 1` of one replica, the
/// first a child of `parent` (null for the root), each next one the right
/// child of the one before.
class _Run {
  _Run(
    this.replica,
    this.start,
    this.length,
    this.parentReplica,
    this.parentSeq,
    this.right,
    this.deleted,
    this.chars,
  );

  final String replica;
  final int start;
  final int length;
  final String? parentReplica;
  final int parentSeq;
  final bool right;

  /// One flag per character.
  final List<bool> deleted;

  /// One code point per character, [_unknown] for a deleted one.
  final List<int> chars;

  int get end => start + length;
}

/// A text CRDT of our own: Fugue (Weidner and Kleppmann, "The Art of the
/// Fugue", 2023), the tree form, one node per code point.
///
/// Each character is a child of another: a right child of the character
/// just before it when that one has no right child yet, otherwise a left
/// child of the character that follows. The text is the in-order walk of
/// the tree, siblings sorted by id. Text typed in one go is a chain of
/// right children, so two devices typing at the same place give two blocks
/// of text one after the other, never their letters mixed.
///
/// A deleted character stays in the tree as a tombstone, without its
/// character in the encoding, as long as a peer may still insert next to it
/// (garbage collection: sync design §4.3, not done here).
///
/// Encoding: a chain of consecutive ids that are right children one of the
/// other is one run, with its deleted ranges, so a text typed in order costs
/// a few bytes plus its UTF-8. Equal states encode to equal bytes.
class FugueText implements TextCrdt {
  /// An empty text whose local edits are [replica]'s.
  FugueText(this.replica) : assert(!replica.startsWith('#'));

  /// The state of a text that exists before sync (sync design §8.2); see
  /// [initialState].
  factory FugueText.fromText(String text, String replica) =>
      FugueText.decode(initialState(text), replica);

  /// [replica]'s copy of the state [bytes] encodes.
  factory FugueText.decode(Uint8List bytes, String replica) =>
      FugueText(replica)..merge(bytes);

  /// The encoded state of a text that exists before sync, built without a
  /// tree (turning sync on for a whole workspace, §8.2). Its ids depend only
  /// on the text: two devices that start from the same text (sample
  /// content, a daily note with its deterministic id) get the same nodes,
  /// so merging them does not double the text.
  static Uint8List initialState(String text) {
    final out =
        _Writer()
          ..byte(_magic)
          ..byte(_version);
    if (text.isEmpty) {
      out
        ..uint(0)
        ..uint(0);
      return out.take();
    }
    final bytes = utf8.encode(text);
    out
      ..uint(1)
      ..replica(genesisOf(bytes))
      ..uint(1) // one run
      ..uint(0) // replica 0
      ..uint(0) // from id 0
      ..uint(0) // child of the root
      ..byte(1) // right child, nothing deleted
      ..uint(text.runes.length)
      ..uint(bytes.length)
      ..bytes(bytes);
    return out.take();
  }

  /// The replica id of the characters of a text that existed before sync.
  static String genesisOf(List<int> utf8Text) {
    final digest = sha256.convert(utf8Text).bytes;
    return '#${_hexOf(digest.sublist(0, 8))}';
  }

  static const _magic = 0x46; // 'F'
  static const _version = 1;

  @override
  final String replica;

  final _root = _Node('', 0, null, true, _unknown);

  /// Per replica, the nodes by id.
  final _nodes = <String, List<_Node?>>{};
  String? _text;

  @override
  String get text {
    final cached = _text;
    if (cached != null) return cached;
    final buffer = StringBuffer();
    for (final n in _inOrder()) {
      if (!n.deleted) buffer.writeCharCode(n.char);
    }
    return _text = buffer.toString();
  }

  /// Number of nodes, tombstones included.
  int get size =>
      _nodes.values.fold(0, (sum, l) => sum + l.where((n) => n != null).length);

  /// Number of tombstones.
  int get tombstones => _nodes.values.fold(
    0,
    (sum, l) => sum + l.where((n) => n?.deleted ?? false).length,
  );

  @override
  void edit(String after) {
    final hunks = TextDiff.of(text, after);
    if (hunks.isEmpty) return;
    final visible = [
      for (final n in _inOrder())
        if (!n.deleted) n,
    ];
    var seq = _nodes[replica]?.length ?? 0;
    for (final h in hunks.reversed) {
      for (var i = h.start; i < h.start + h.deleted; i++) {
        visible[i].deleted = true;
      }
      if (h.inserted.isEmpty) continue;
      final left = h.start == 0 ? _root : visible[h.start - 1];
      var node = _attach(_firstAfter(left, seq++, h.inserted.first));
      for (var i = 1; i < h.inserted.length; i++) {
        node = _attach(_Node(replica, seq++, node, true, h.inserted[i]));
      }
    }
    _text = after;
    assert(() {
      _text = null;
      return text == after;
    }());
  }

  /// A new node for [char] placed just after [left] in the walk: its right
  /// child if it has none, otherwise the left child of the next node.
  _Node _firstAfter(_Node left, int seq, int char) {
    final rights = left.rights;
    if (rights == null || rights.isEmpty) {
      return _Node(replica, seq, left, true, char);
    }
    var next = rights.first;
    while (next.lefts?.isNotEmpty ?? false) {
      next = next.lefts!.first;
    }
    return _Node(replica, seq, next, false, char);
  }

  _Node? _find(String replica, int seq) {
    final list = _nodes[replica];
    return list == null || seq >= list.length ? null : list[seq];
  }

  /// Registers [node] and puts it among its siblings.
  _Node _attach(_Node node) {
    final list = _nodes[node.replica] ??= <_Node?>[];
    while (list.length <= node.seq) {
      list.add(null);
    }
    list[node.seq] = node;
    final parent = node.parent!;
    final siblings =
        node.right ? (parent.rights ??= <_Node>[]) : (parent.lefts ??= []);
    if (siblings.isEmpty || _compare(siblings.last, node) < 0) {
      siblings.add(node);
      return node;
    }
    var lo = 0, hi = siblings.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_compare(siblings[mid], node) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    siblings.insert(lo, node);
    return node;
  }

  static int _compare(_Node a, _Node b) {
    final c = a.replica.compareTo(b.replica);
    return c != 0 ? c : a.seq.compareTo(b.seq);
  }

  /// The nodes in text order, tombstones included, root left out. No
  /// recursion: a text typed in order is a chain as deep as it is long.
  List<_Node> _inOrder() {
    final out = <_Node>[];
    // A node to expand, or (marked) a node to output.
    final stack = <_Node>[_root];
    final emit = <bool>[false];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      if (emit.removeLast()) {
        out.add(node);
        continue;
      }
      final rights = node.rights;
      if (rights != null) {
        for (var i = rights.length - 1; i >= 0; i--) {
          stack.add(rights[i]);
          emit.add(false);
        }
      }
      final lefts = node.lefts;
      if (lefts == null || lefts.isEmpty) {
        if (!identical(node, _root)) out.add(node);
        continue;
      }
      if (!identical(node, _root)) {
        stack.add(node);
        emit.add(true);
      }
      for (var i = lefts.length - 1; i >= 0; i--) {
        stack.add(lefts[i]);
        emit.add(false);
      }
    }
    return out;
  }

  @override
  void merge(Uint8List remote) {
    final runs = _decode(remote);
    if (runs.isEmpty) return;
    // Find the run holding an id of the remote state.
    final byReplica = <String, List<_Run>>{};
    for (final r in runs) {
      (byReplica[r.replica] ??= []).add(r);
    }
    _Run? runOf(String replica, int seq) {
      final list = byReplica[replica];
      if (list == null) return null;
      var lo = 0, hi = list.length - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final r = list[mid];
        if (seq < r.start) {
          hi = mid - 1;
        } else if (seq >= r.end) {
          lo = mid + 1;
        } else {
          return r;
        }
      }
      return null;
    }

    // Check everything before changing anything: a bad state leaves this
    // one as it was.
    final rooted = Set<_Run>.identity();
    for (final run in runs) {
      // Characters already here must be the same characters.
      for (var k = 0; k < run.length; k++) {
        final existing = _find(run.replica, run.start + k);
        if (existing == null) continue;
        final parent = existing.parent!;
        final (pr, ps, right) =
            k == 0
                ? (run.parentReplica, run.parentSeq, run.right)
                : (run.replica, run.start + k - 1, true);
        final sameParent =
            pr == null
                ? identical(parent, _root)
                : !identical(parent, _root) &&
                    parent.replica == pr &&
                    parent.seq == ps;
        final c = run.chars[k];
        if (!sameParent ||
            existing.right != right ||
            (existing.char != _unknown &&
                c != _unknown &&
                existing.char != c)) {
          throw const FormatException('Conflicting node in a text state');
        }
      }
      // Its ancestors must lead to a node here, or to the root.
      final path = <_Run>[];
      _Run? current = run;
      while (current != null && !rooted.contains(current)) {
        path.add(current);
        if (path.length > runs.length) {
          throw const FormatException('Cycle in a text state');
        }
        final pr = current.parentReplica;
        if (pr == null) break;
        final ps = current.parentSeq;
        final next = runOf(pr, ps);
        if (next == null && _find(pr, ps) == null) {
          throw const FormatException('Missing parent in a text state');
        }
        // A parent inside the same run would be a cycle.
        if (identical(next, current)) {
          throw const FormatException('Cycle in a text state');
        }
        current = next;
      }
      rooted.addAll(path);
    }

    var changed = false;
    final done = Set<_Run>.identity();
    void apply(_Run run) {
      // Parents first, without deep recursion.
      final pending = <_Run>[];
      _Run? current = run;
      while (current != null && done.add(current)) {
        pending.add(current);
        final pr = current.parentReplica;
        current = pr == null ? null : runOf(pr, current.parentSeq);
      }
      for (final r in pending.reversed) {
        var previous =
            r.parentReplica == null
                ? _root
                : _find(r.parentReplica!, r.parentSeq);
        for (var k = 0; k < r.length; k++) {
          var node = _find(r.replica, r.start + k);
          if (node == null) {
            node = _attach(
              _Node(
                r.replica,
                r.start + k,
                previous,
                k == 0 ? r.right : true,
                r.chars[k],
              )..deleted = r.deleted[k],
            );
            changed = true;
          } else {
            if (r.deleted[k] && !node.deleted) {
              node.deleted = true;
              changed = true;
            }
            if (node.char == _unknown && r.chars[k] != _unknown) {
              node.char = r.chars[k];
            }
          }
          previous = node;
        }
      }
    }

    for (final run in runs) {
      apply(run);
    }
    if (changed) _text = null;
  }

  @override
  Uint8List encode() {
    final replicas = [
      for (final e in _nodes.entries)
        if (e.value.any((n) => n != null)) e.key,
    ]..sort();
    final index = {for (var i = 0; i < replicas.length; i++) replicas[i]: i};
    final out =
        _Writer()
          ..byte(_magic)
          ..byte(_version)
          ..uint(replicas.length);
    for (final r in replicas) {
      out.replica(r);
    }
    final runs = _Writer();
    var runCount = 0;
    for (final r in replicas) {
      final list = _nodes[r]!;
      var i = 0;
      while (i < list.length) {
        final first = list[i];
        if (first == null) {
          i++;
          continue;
        }
        var length = 1;
        while (i + length < list.length) {
          final next = list[i + length];
          if (next == null ||
              !identical(next.parent, list[i + length - 1]) ||
              !next.right) {
            break;
          }
          length++;
        }
        runCount++;
        runs
          ..uint(index[r]!)
          ..uint(first.seq);
        final parent = first.parent!;
        if (identical(parent, _root)) {
          runs.uint(0);
        } else {
          runs
            ..uint(index[parent.replica]! + 1)
            ..uint(parent.seq);
        }
        // Deleted ranges, as (gap from the last one, length).
        final ranges = <int>[];
        var last = 0;
        for (var k = 0; k < length;) {
          if (!list[i + k]!.deleted) {
            k++;
            continue;
          }
          var n = 1;
          while (k + n < length && list[i + k + n]!.deleted) {
            n++;
          }
          ranges
            ..add(k - last)
            ..add(n);
          k += n;
          last = k;
        }
        runs
          ..byte((first.right ? 1 : 0) | (ranges.isNotEmpty ? 2 : 0))
          ..uint(length);
        if (ranges.isNotEmpty) {
          runs.uint(ranges.length ~/ 2);
          for (final v in ranges) {
            runs.uint(v);
          }
        }
        final alive = StringBuffer();
        for (var k = 0; k < length; k++) {
          final n = list[i + k]!;
          if (!n.deleted) alive.writeCharCode(n.char);
        }
        final bytes = utf8.encode(alive.toString());
        runs
          ..uint(bytes.length)
          ..bytes(bytes);
        i += length;
      }
    }
    out
      ..uint(runCount)
      ..bytes(runs.take());
    return out.take();
  }

  /// The runs of [bytes], in order of replica then id.
  static List<_Run> _decode(Uint8List bytes) {
    final r = _Reader(bytes);
    if (r.byte() != _magic || r.byte() != _version) {
      throw const FormatException('Not a text state');
    }
    final replicaCount = r.uint();
    final replicas = [for (var i = 0; i < replicaCount; i++) r.replica()];
    String replicaAt(int i) {
      if (i < 0 || i >= replicas.length) {
        throw const FormatException('Bad replica in a text state');
      }
      return replicas[i];
    }

    final runs = <_Run>[];
    final runCount = r.uint();
    for (var n = 0; n < runCount; n++) {
      final replica = replicaAt(r.uint());
      final start = r.uint();
      final parentRef = r.uint();
      String? parentReplica;
      var parentSeq = 0;
      if (parentRef != 0) {
        parentReplica = replicaAt(parentRef - 1);
        parentSeq = r.uint();
      }
      final flags = r.byte();
      if (flags > 3) throw const FormatException('Bad run in a text state');
      final right = flags & 1 != 0;
      if (parentRef == 0 && !right) {
        throw const FormatException('Left child of the root');
      }
      final length = r.uint();
      if (length == 0 || length > bytes.length * 8) {
        throw const FormatException('Bad run length in a text state');
      }
      final deleted = List<bool>.filled(length, false);
      if (flags & 2 != 0) {
        final count = r.uint();
        if (count == 0 || count > length) {
          throw const FormatException('Bad deleted ranges in a text state');
        }
        var at = 0;
        for (var i = 0; i < count; i++) {
          at += r.uint();
          final len = r.uint();
          if (len == 0 || at + len > length) {
            throw const FormatException('Bad deleted ranges in a text state');
          }
          deleted.fillRange(at, at + len, true);
          at += len;
        }
      }
      final alive = r.utf8String(r.uint()).runes.iterator;
      final chars = List<int>.filled(length, _unknown);
      for (var k = 0; k < length; k++) {
        if (deleted[k]) continue;
        if (!alive.moveNext()) {
          throw const FormatException('Bad run length in a text state');
        }
        chars[k] = alive.current;
      }
      if (alive.moveNext()) {
        throw const FormatException('Bad run length in a text state');
      }
      final run = _Run(
        replica,
        start,
        length,
        parentReplica,
        parentSeq,
        right,
        deleted,
        chars,
      );
      if (runs.isNotEmpty) {
        final prev = runs.last;
        final order = prev.replica.compareTo(replica);
        if (order > 0 || (order == 0 && prev.end > start)) {
          throw const FormatException('Runs out of order in a text state');
        }
      }
      runs.add(run);
    }
    if (!r.atEnd) throw const FormatException('Trailing bytes in a text state');
    return runs;
  }
}

String _hexOf(List<int> b) =>
    b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
final _genesis = RegExp(r'^#[0-9a-f]{16}$');

class _Writer {
  final _b = BytesBuilder(copy: false);

  void byte(int v) => _b.addByte(v);

  void bytes(List<int> v) => _b.add(v);

  /// Unsigned LEB128.
  void uint(int v) {
    assert(v >= 0);
    while (v >= 0x80) {
      _b.addByte((v & 0x7f) | 0x80);
      v >>= 7;
    }
    _b.addByte(v);
  }

  /// A replica id: 16 bytes for a UUID, 8 for a genesis id, else UTF-8.
  void replica(String id) {
    if (_uuid.hasMatch(id)) {
      byte(0);
      bytes(_hex(id.replaceAll('-', '')));
    } else if (_genesis.hasMatch(id)) {
      byte(1);
      bytes(_hex(id.substring(1)));
    } else {
      final b = utf8.encode(id);
      byte(2);
      uint(b.length);
      bytes(b);
    }
  }

  static List<int> _hex(String hex) => [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];

  Uint8List take() => _b.takeBytes();
}

class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  var _at = 0;

  bool get atEnd => _at == _bytes.length;

  int byte() {
    if (_at >= _bytes.length) {
      throw const FormatException('Truncated text state');
    }
    return _bytes[_at++];
  }

  int uint() {
    var result = 0, shift = 0;
    while (true) {
      final b = byte();
      result |= (b & 0x7f) << shift;
      if (b < 0x80) return result;
      shift += 7;
      if (shift > 49) throw const FormatException('Bad number in a text state');
    }
  }

  Uint8List take(int n) {
    if (n < 0 || _at + n > _bytes.length) {
      throw const FormatException('Truncated text state');
    }
    final v = Uint8List.sublistView(_bytes, _at, _at + n);
    _at += n;
    return v;
  }

  String utf8String(int n) {
    try {
      return utf8.decode(take(n));
    } on FormatException {
      throw const FormatException('Bad UTF-8 in a text state');
    }
  }

  String replica() {
    switch (byte()) {
      case 0:
        final h = _hexOf(take(16));
        return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
            '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
      case 1:
        return '#${_hexOf(take(8))}';
      case 2:
        return utf8String(uint());
      default:
        throw const FormatException('Bad replica in a text state');
    }
  }
}
