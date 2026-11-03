import 'dart:async';

import 'package:Cephal/utils/one_at_a_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('runs the task and reports it ran', () async {
    final guard = OneAtATime();
    var runs = 0;

    final ran = await guard.run(() async => runs++);

    expect(ran, isTrue);
    expect(runs, 1);
    expect(guard.isBusy, isFalse);
  });

  test('drops a call made while the task is still running', () async {
    final guard = OneAtATime();
    final release = Completer<void>();
    var runs = 0;

    final first = guard.run(() async {
      runs++;
      await release.future;
    });
    // Two more presses before the first one finished (even in the same frame).
    final second = await guard.run(() async => runs++);
    final third = await guard.run(() async => runs++);

    expect(second, isFalse);
    expect(third, isFalse);
    expect(guard.isBusy, isTrue);

    release.complete();
    expect(await first, isTrue);
    expect(runs, 1);
  });

  test('can run again once the previous task finished', () async {
    final guard = OneAtATime();
    var runs = 0;

    await guard.run(() async => runs++);
    await guard.run(() async => runs++);

    expect(runs, 2);
  });

  test('a failing task does not leave it stuck busy', () async {
    final guard = OneAtATime();

    await expectLater(
      guard.run(() async => throw StateError('boom')),
      throwsStateError,
    );

    expect(guard.isBusy, isFalse);
    expect(await guard.run(() async {}), isTrue);
  });
}
