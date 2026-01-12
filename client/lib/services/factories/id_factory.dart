import 'package:uuid/uuid.dart';

class IdFactory {
  static final Uuid _uuid = Uuid();

  /// Generate a stable UUID string
  static String generate() {
    return _uuid.v4();
  }
}
