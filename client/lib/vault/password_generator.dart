import 'dart:math';

/// Makes passwords nobody has to remember.
class PasswordGenerator {
  const PasswordGenerator({this.length = 20, this.symbols = true});

  final int length;
  final bool symbols;

  static const minLength = 8;
  static const maxLength = 64;

  /// Without those taken for one another when read aloud or copied by hand:
  /// l, I, O, 0, 1.
  static const _lower = 'abcdefghijkmnopqrstuvwxyz';
  static const _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const _digits = '23456789';

  /// Those most sites take.
  static const _symbols = '!@#%*-_=+?';

  String make([Random? random]) {
    final source = random ?? Random.secure();
    final sets = [_lower, _upper, _digits, if (symbols) _symbols];
    String one(String from) => from[source.nextInt(from.length)];
    // One of each, which many sites ask, then any; in any order.
    final out = [
      for (final set in sets) one(set),
      for (var i = sets.length; i < length; i++) one(sets.join()),
    ]..shuffle(source);
    return out.join();
  }
}
