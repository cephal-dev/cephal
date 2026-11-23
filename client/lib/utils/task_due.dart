/// The due date of a to-do item, written in its text as `@2026-12-01` or
/// `@2026-12-01 14:30` (FR-3.22).
///
/// The date stays in the text, so it is saved, searched, exported to Markdown
/// and moved with the block like any other word. Only the first one counts.
class TaskDue {
  const TaskDue({
    required this.date,
    required this.hasTime,
    required this.start,
    required this.end,
  });

  /// The day, and the time of day when [hasTime].
  final DateTime date;
  final bool hasTime;

  /// Where `@...` begins and ends in the text.
  final int start;
  final int end;

  /// The time the item is due: the given one, or the end of the day.
  DateTime get dueAt =>
      hasTime ? date : DateTime(date.year, date.month, date.day, 23, 59, 59);

  /// Past its time ([now] defaults to the present).
  bool isOverdue([DateTime? now]) => dueAt.isBefore(now ?? DateTime.now());

  /// When to remind: the given time, or [defaultHour]:00 on a date alone.
  DateTime reminderAt({int defaultHour = 9}) =>
      hasTime ? date : DateTime(date.year, date.month, date.day, defaultHour);

  static final _token = RegExp(
    r'(^|\s)@(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2}))?(?=$|[\s.,;:!?)\]])',
  );

  /// The first due date in [text], or null.
  static TaskDue? parse(String text) {
    for (final m in _token.allMatches(text)) {
      final y = int.parse(m.group(2)!);
      final mo = int.parse(m.group(3)!);
      final d = int.parse(m.group(4)!);
      final day = DateTime(y, mo, d);
      // 2026-02-30 is not a date.
      if (day.year != y || day.month != mo || day.day != d) continue;
      final hour = m.group(5) == null ? null : int.parse(m.group(5)!);
      final minute = m.group(6) == null ? null : int.parse(m.group(6)!);
      final hasTime =
          hour != null && minute != null && hour < 24 && minute < 60;
      // A time that is not one ("25:99") is left out of the token.
      final end =
          hasTime
              ? m.end
              : m.start +
                  m.group(1)!.length +
                  1 +
                  '$y-${_two(mo)}-${_two(d)}'.length;
      return TaskDue(
        date: hasTime ? DateTime(y, mo, d, hour, minute) : day,
        hasTime: hasTime,
        start: m.start + m.group(1)!.length,
        end: end,
      );
    }
    return null;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// `2026-12-01` or `2026-12-01 14:30`.
  static String format(DateTime date, {bool withTime = false}) {
    final day =
        '${date.year.toString().padLeft(4, '0')}-'
        '${_two(date.month)}-${_two(date.day)}';
    return withTime ? '$day ${_two(date.hour)}:${_two(date.minute)}' : day;
  }

  /// [text] with its due date set to [due] (replacing the one there, or added
  /// at the end), or removed when [due] is null.
  static String withDue(String text, DateTime? due, {bool withTime = false}) {
    final current = parse(text);
    final token = due == null ? null : '@${format(due, withTime: withTime)}';
    if (current == null) {
      if (token == null) return text;
      return text.isEmpty || text.endsWith(' ')
          ? '$text$token'
          : '$text $token';
    }
    if (token != null) {
      return text.replaceRange(current.start, current.end, token);
    }
    // Remove the token and one of the spaces around it.
    var from = current.start;
    var to = current.end;
    if (from > 0 && text[from - 1] == ' ') {
      from--;
    } else if (to < text.length && text[to] == ' ') {
      to++;
    }
    return text.replaceRange(from, to, '');
  }
}
