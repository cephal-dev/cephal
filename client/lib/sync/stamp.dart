/// A hybrid logical clock stamp (sync design §3):
/// `<millis 13 digits>-<counter 4 hex>-<replica>`. Stamps compare as
/// strings; the replica id breaks ties, so the order is total.
class Stamp {
  Stamp._();

  static const _counterMax = 0xffff;

  static String format(int millis, int counter, String replica) =>
      '${millis.toString().padLeft(13, '0')}-'
      '${counter.toRadixString(16).padLeft(4, '0')}-$replica';

  /// The stamp older than any real change of [replica]: what the blocks of
  /// a workspace get when sync is turned on (§8.2), so a peer's later edit
  /// wins over a block nobody touched.
  static String zero(String replica) => format(0, 0, replica);

  /// (millis, counter, replica) of [stamp].
  static (int, int, String) parse(String stamp) {
    if (stamp.length < 20 || stamp[13] != '-' || stamp[18] != '-') {
      throw FormatException('Not a stamp: $stamp');
    }
    final millis = int.tryParse(stamp.substring(0, 13));
    final counter = int.tryParse(stamp.substring(14, 18), radix: 16);
    if (millis == null || counter == null) {
      throw FormatException('Not a stamp: $stamp');
    }
    return (millis, counter, stamp.substring(19));
  }

  static String replicaOf(String stamp) => parse(stamp).$3;

  static bool isNewer(String a, String b) => a.compareTo(b) > 0;
}

/// The hybrid logical clock of one replica. It never goes backwards: a
/// stamp is past the last one issued and past any stamp received.
class Hlc {
  Hlc(this.replica, {String? last, int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (last != null) {
      final (m, c, _) = Stamp.parse(last);
      _millis = m;
      _counter = c;
    }
  }

  final String replica;
  final int Function() _now;
  int _millis = 0;
  int _counter = 0;

  /// The last stamp issued or observed, as this replica's.
  String get last => Stamp.format(_millis, _counter, replica);

  /// A new stamp for a change made at [at] (milliseconds since the epoch,
  /// the time of the write), or now.
  String tick([int? at]) {
    final wall = at ?? _now();
    if (wall > _millis) {
      _millis = wall;
      _counter = 0;
    } else if (_counter < Stamp._counterMax) {
      _counter++;
    } else {
      _millis++;
      _counter = 0;
    }
    return last;
  }

  /// Moves past [stamp], received from a peer.
  void observe(String stamp) {
    final (m, c, _) = Stamp.parse(stamp);
    if (m > _millis || (m == _millis && c > _counter)) {
      _millis = m;
      _counter = c;
    }
  }
}
