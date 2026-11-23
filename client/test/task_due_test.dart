import 'package:Cephal/utils/task_due.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parse', () {
    test('a date alone', () {
      final due = TaskDue.parse('buy milk @2026-12-01')!;
      expect(due.date, DateTime(2026, 12, 1));
      expect(due.hasTime, isFalse);
      expect(
        'buy milk @2026-12-01'.substring(due.start, due.end),
        '@2026-12-01',
      );
    });

    test('a date and a time', () {
      final due = TaskDue.parse('call @2026-12-01 14:30 about it')!;
      expect(due.date, DateTime(2026, 12, 1, 14, 30));
      expect(due.hasTime, isTrue);
      expect(
        'call @2026-12-01 14:30 about it'.substring(due.start, due.end),
        '@2026-12-01 14:30',
      );
    });

    test('a T between the date and the time, and a one-digit hour', () {
      expect(
        TaskDue.parse('@2026-12-01T09:05')!.date,
        DateTime(2026, 12, 1, 9, 5),
      );
      expect(
        TaskDue.parse('@2026-12-01 9:05')!.date,
        DateTime(2026, 12, 1, 9, 5),
      );
    });

    test('at the start, in the middle, before punctuation', () {
      expect(TaskDue.parse('@2026-12-01 pay')!.start, 0);
      expect(
        TaskDue.parse('pay @2026-12-01, then rest')!.date,
        DateTime(2026, 12, 1),
      );
      expect(TaskDue.parse('(pay @2026-12-01)')!.date, DateTime(2026, 12, 1));
    });

    test('a time that is not one is left out of the token', () {
      final due = TaskDue.parse('x @2026-12-01 25:99')!;
      expect(due.hasTime, isFalse);
      expect(
        'x @2026-12-01 25:99'.substring(due.start, due.end),
        '@2026-12-01',
      );
    });

    test('not a date, not a due date', () {
      expect(TaskDue.parse('no date here'), isNull);
      expect(TaskDue.parse('@2026-02-30'), isNull);
      expect(TaskDue.parse('@2026-13-01'), isNull);
      expect(TaskDue.parse('mail@2026-12-01'), isNull);
      expect(TaskDue.parse('@2026-12-011'), isNull);
      expect(TaskDue.parse('@2026-1-1'), isNull);
    });

    test('only the first one counts', () {
      expect(
        TaskDue.parse('a @2026-01-02 b @2026-03-04')!.date,
        DateTime(2026, 1, 2),
      );
    });

    test('an invalid first one is skipped for the next valid one', () {
      expect(
        TaskDue.parse('a @2026-02-30 b @2026-03-04')!.date,
        DateTime(2026, 3, 4),
      );
    });
  });

  group('time', () {
    test('a date alone is due at the end of that day', () {
      final due = TaskDue.parse('@2026-12-01')!;
      expect(due.dueAt, DateTime(2026, 12, 1, 23, 59, 59));
      expect(due.isOverdue(DateTime(2026, 12, 1, 18)), isFalse);
      expect(due.isOverdue(DateTime(2026, 12, 2)), isTrue);
    });

    test('a time is due at that time', () {
      final due = TaskDue.parse('@2026-12-01 14:30')!;
      expect(due.isOverdue(DateTime(2026, 12, 1, 14, 29)), isFalse);
      expect(due.isOverdue(DateTime(2026, 12, 1, 14, 31)), isTrue);
    });

    test('the reminder is at the time, or at 9 on a date alone', () {
      expect(
        TaskDue.parse('@2026-12-01')!.reminderAt(),
        DateTime(2026, 12, 1, 9),
      );
      expect(
        TaskDue.parse('@2026-12-01')!.reminderAt(defaultHour: 8),
        DateTime(2026, 12, 1, 8),
      );
      expect(
        TaskDue.parse('@2026-12-01 14:30')!.reminderAt(),
        DateTime(2026, 12, 1, 14, 30),
      );
    });
  });

  group('format', () {
    test('pads the numbers', () {
      expect(TaskDue.format(DateTime(2026, 3, 4)), '2026-03-04');
      expect(
        TaskDue.format(DateTime(2026, 3, 4, 7, 5), withTime: true),
        '2026-03-04 07:05',
      );
    });
  });

  group('withDue', () {
    test('adds a date at the end', () {
      expect(
        TaskDue.withDue('buy milk', DateTime(2026, 12, 1)),
        'buy milk @2026-12-01',
      );
      expect(TaskDue.withDue('', DateTime(2026, 12, 1)), '@2026-12-01');
      expect(TaskDue.withDue('buy ', DateTime(2026, 12, 1)), 'buy @2026-12-01');
    });

    test('adds a time', () {
      expect(
        TaskDue.withDue('call', DateTime(2026, 12, 1, 14, 30), withTime: true),
        'call @2026-12-01 14:30',
      );
    });

    test('replaces the one there', () {
      expect(
        TaskDue.withDue('buy @2026-12-01 milk', DateTime(2027, 1, 2)),
        'buy @2027-01-02 milk',
      );
      expect(
        TaskDue.withDue('call @2026-12-01 14:30 now', DateTime(2027, 1, 2)),
        'call @2027-01-02 now',
      );
    });

    test('removes it with the space around', () {
      expect(TaskDue.withDue('buy milk @2026-12-01', null), 'buy milk');
      expect(TaskDue.withDue('buy @2026-12-01 milk', null), 'buy milk');
      expect(TaskDue.withDue('@2026-12-01 milk', null), 'milk');
      expect(TaskDue.withDue('@2026-12-01', null), '');
    });

    test('nothing to remove, nothing to change', () {
      expect(TaskDue.withDue('buy milk', null), 'buy milk');
    });

    test('what is set can be read back', () {
      final text = TaskDue.withDue(
        'x',
        DateTime(2026, 5, 6, 7, 8),
        withTime: true,
      );
      final due = TaskDue.parse(text)!;
      expect(due.date, DateTime(2026, 5, 6, 7, 8));
      expect(due.hasTime, isTrue);
    });
  });
}
