import 'package:uuid/uuid.dart';

class IdFactory {
  static final Uuid _uuid = Uuid();

  /// Generate a stable UUID string
  static String generate() {
    return _uuid.v4();
  }

  /// The same id on every device for the same [name] (a UUID v5 of
  /// `cephal:<name>`): blocks two devices make on their own but that are one
  /// thing, such as the Inbox or the note of a day (sync design §5.6), are
  /// then the same block when the devices sync.
  static String named(String name) =>
      _uuid.v5(Namespace.url.value, 'cephal:$name');

  /// Ids of the folders found by their `system` property.
  static String system(String value) => named('system:$value');
}
