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

  /// A stretch shorter than this that holds only hesitations ("Uh.",
  /// "Uh-huh", "euh") is left out.
  static const hesitationLength = Duration(seconds: 1);

  static const _hesitations = {
    'uh', 'huh', 'um', 'umm', 'hm', 'hmm', 'mm', 'mmm', 'mhm', 'er', 'erm', //
    'euh', 'heu', 'hum', 'ah', 'oh', 'eh', 'ha',
  };

  /// Whether [segment], whose text is [text], is a breath or a click in a
  /// pause rather than speech: the model writes such a sound as a
  /// hesitation. Kept, it would cut a long pause into short ones, and the
  /// paragraph it marks would be lost (#131).
  static bool isHesitation(TranscriptSegment segment, String text) {
    if (segment.end - segment.start >= hesitationLength) return false;
    final words = text
        .toLowerCase()
        .split(RegExp(r'[^\p{L}]+', unicode: true))
        .where((w) => w.isNotEmpty);
    return words.isNotEmpty && words.every(_hesitations.contains);
  }

  /// The paragraphs of [segments], in order; empty when nothing was said.
  /// The pause before a segment is measured from the last one kept.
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
      if (text.isEmpty || isHesitation(segment, text)) continue;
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
