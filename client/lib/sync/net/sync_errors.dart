/// What went wrong in a sync session, read from the text kept as a peer's
/// `last_error` (FR-12.7, #189): the screen says it in a sentence, and keeps
/// the text itself for whoever wants the detail.
enum SyncErrorKind {
  /// The device was found on the network but nothing answered: it was
  /// closed, or restarted on another port, after it was announced. Not a
  /// failure of sync: the next announcement brings it back.
  unreachable,

  /// It answered too slowly.
  timeout,

  /// It does not know this device any more (forgotten, or its key changed).
  unpaired,

  /// It runs another version of Cephal.
  otherVersion,

  /// The connection broke during the session.
  interrupted,

  /// Anything else.
  other;

  static SyncErrorKind of(String error) {
    if (error.contains('cannot reach the device') ||
        error.contains('no address')) {
      return unreachable;
    }
    if (error.contains('protocol ')) return otherVersion;
    if (error.contains('unknown device') ||
        error.contains('does not authenticate') ||
        error.contains('not a Cephal device')) {
      return unpaired;
    }
    if (error.contains('timeout') || error.contains('TimeoutException')) {
      return timeout;
    }
    if (error.contains('closed') ||
        error.contains('connection error') ||
        error.contains('Connection reset') ||
        error.contains('Broken pipe')) {
      return interrupted;
    }
    return other;
  }

  /// Whether it is worth showing as a failure (in red, on the home screen).
  bool get isFailure => this != unreachable;
}

/// Why the sync itself could not start, read from the error caught.
enum SyncStartError {
  /// Linux finds the other devices through Avahi, a service of the system,
  /// which is not installed or not running.
  noAvahi,
  other;

  static SyncStartError of(String error) =>
      error.contains('org.freedesktop.Avahi') ? noAvahi : other;
}
