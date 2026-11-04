import 'package:Cephal/utils/search_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('text drops every #word', () {
    expect(SearchTokens.text('foo #idea  bar #x'), 'foo bar');
    expect(SearchTokens.text('#'), '');
    expect(SearchTokens.text(''), '');
  });

  test('typingTag is the #word under the cursor', () {
    expect(SearchTokens.typingTag('foo #Ide'), 'ide');
    expect(SearchTokens.typingTag('#'), '');
    expect(SearchTokens.typingTag('foo #idea '), isNull);
    expect(SearchTokens.typingTag('foo'), isNull);
    expect(SearchTokens.typingTag(''), isNull);
  });

  test('finishedTag is a #word followed by a space', () {
    expect(SearchTokens.finishedTag('foo #idea '), 'idea');
    expect(SearchTokens.finishedTag('foo #idea'), isNull);
    expect(SearchTokens.finishedTag('foo '), isNull);
    expect(SearchTokens.finishedTag('# '), isNull);
  });

  test('dropLastWord keeps the rest, ready to type on', () {
    expect(SearchTokens.dropLastWord('foo #id'), 'foo ');
    expect(SearchTokens.dropLastWord('#id'), '');
    expect(SearchTokens.dropLastWord('foo #id '), 'foo ');
  });
}
