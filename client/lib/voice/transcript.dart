/// One stretch of speech that the model recognised.
class TranscriptSegment {
  const TranscriptSegment(this.start, this.end, this.text);

  final Duration start;
  final Duration end;
  final String text;
}

/// How the transcript of a voice note becomes text blocks (FR-9.7).
class Transcript {
  /// A pause at least this long starts a new paragraph.
  static const paragraphPause = Duration(milliseconds: 1500);

  /// A paragraph that reaches this length ends at the next sentence end.
  static const paragraphLength = 600;

  // What a speech model may write for what is not speech: "[Music]",
  // "(silence)", "[BLANK_AUDIO]".
  static final _noise = RegExp(r'\[[^\]]*\]|\([^)]*\)|\*[^*]*\*');

  /// The paragraphs of [segments], in order; empty when nothing was said.
  static List<String> paragraphs(List<TranscriptSegment> segments) {
    final found = <String>[];
    final current = StringBuffer();
    Duration? lastEnd;

    void flush() {
      final text = current.toString().trim();
      if (text.isNotEmpty) found.add(text);
      current.clear();
    }

    for (final segment in segments) {
      final text =
          segment.text
              .replaceAll(_noise, ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
      if (text.isEmpty) continue;
      final pause =
          lastEnd != null && segment.start - lastEnd >= paragraphPause;
      final long =
          current.length >= paragraphLength &&
          RegExp(r'[.!?…]$').hasMatch(current.toString().trim());
      if (pause || long) flush();
      if (current.isNotEmpty) current.write(' ');
      current.write(text);
      lastEnd = segment.end;
    }
    flush();
    return found;
  }
}
