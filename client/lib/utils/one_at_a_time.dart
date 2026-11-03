/// Runs a task unless the previous one is still running; extra calls are
/// dropped, not queued.
///
/// Used for quick capture: Ctrl+N pressed twice, or pressed inside the note it
/// just opened, must not stack another note on top.
class OneAtATime {
  bool _busy = false;

  bool get isBusy => _busy;

  /// Returns false (without running [task]) if a task is already running.
  Future<bool> run(Future<void> Function() task) async {
    if (_busy) return false;
    // Set before the first await so a second call in the same frame is seen.
    _busy = true;
    try {
      await task();
      return true;
    } finally {
      _busy = false;
    }
  }
}
