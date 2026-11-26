import 'package:Cephal/sync/fugue_text.dart';

/// A three-way merge of one block's text, with the text CRDT (sync design
/// §5.7): the open editor holds [mine], the database now holds [theirs],
/// and both came from [base]. The edits of both sides are kept, as the
/// CRDT would keep them had both been made on two devices.
class TextMerge {
  TextMerge._();

  static String threeWay(String base, String mine, String theirs) {
    if (mine == base) return theirs;
    if (theirs == base || theirs == mine) return mine;
    final start = FugueText.initialState(base);
    final local = FugueText.decode(start, 'mine')..edit(mine);
    final remote = FugueText.decode(start, 'theirs')..edit(theirs);
    return (local..merge(remote.encode())).text;
  }
}
