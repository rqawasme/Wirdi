import 'dart:math' as math;

import 'commitment.dart' show ReminderTime;

/// A reading of the whole Quran, from Al-Fatihah to An-Nas, a little each day.
///
/// Not a collection. A collection is done in a sitting and comes round again;
/// this is one pass over months, with a least amount for each day. So it has
/// its own rows, its own place, and a page of its own.
///
/// One at a time, and every one starts at the first ayah.
final class Khatam {
  const Khatam({
    required this.id,
    required this.dailyGoal,
    required this.ayahsRead,
    this.reminder,
    this.today,
  });

  /// What a new khatam's goal starts at, before the user changes it.
  static const int defaultDailyGoal = 20;

  final String id;

  /// The least the user means to read in a day. More than this is only ever
  /// more: it does not come off tomorrow, and less does not go on it.
  final int dailyGoal;

  /// How many ayahs are behind the reader, which is also the index in the
  /// mushaf of the one to read next.
  final int ayahsRead;

  /// When to be reminded each day, or null for no reminder.
  final ReminderTime? reminder;

  /// What has been read today, or null when nothing has.
  final KhatamDay? today;
}

/// One day of a khatam, as the stretch of the mushaf it covered.
///
/// Two places rather than a count. Going back to look at an ayah again and
/// coming forward over it moves [to] and leaves the day's reading what it was;
/// a counter would have counted the ayah twice.
final class KhatamDay {
  const KhatamDay({
    required this.dateKey,
    required this.from,
    required this.to,
    required this.goal,
  });

  /// `YYYY-MM-DD`, local. See `date_key.dart`.
  final String dateKey;

  /// [Khatam.ayahsRead] when the day's reading began, and where it has got to.
  final int from;
  final int to;

  /// The goal as it stood that day. Kept with the day so that changing the
  /// goal later does not change what earlier days were.
  final int goal;

  /// Never negative: a reader who has gone back past where the day began has
  /// read nothing new today, not less than nothing.
  int get read => math.max(0, to - from);

  bool get goalReached => read >= goal;

  KhatamDay movedTo(int place) =>
      KhatamDay(dateKey: dateKey, from: from, to: place, goal: goal);
}

/// How much was read on a day, over whichever khatams it was read in.
typedef KhatamDayTotal = ({String dateKey, int ayahs, bool goalReached});

/// One ayah's place in the mushaf's divisions.
typedef MushafEntry = ({int surah, int ayah, int juz, int hizb});

/// Every ayah in order, with the divisions each falls in and no text.
///
/// What a khatam counts against. Read once and held: it is a few numbers an
/// ayah, and working out how far off the next juz is on every tap should not
/// be a query.
final class MushafIndex {
  const MushafIndex(this.entries);

  final List<MushafEntry> entries;

  int get length => entries.length;

  /// Where a reader with [read] ayahs behind them is.
  ///
  /// [read] must be short of [length]: past the last ayah there is no place.
  MushafPlace placeAt(int read) {
    RangeError.checkValidIndex(read, entries, 'read');
    final MushafEntry here = entries[read];
    return MushafPlace(
      entry: here,
      surah: _stretch(read, (MushafEntry e) => e.surah),
      hizb: _stretch(read, (MushafEntry e) => e.hizb),
      juz: _stretch(read, (MushafEntry e) => e.juz),
      khatam: Stretch(done: read, length: length),
    );
  }

  Stretch _stretch(int at, int Function(MushafEntry) of) {
    final int division = of(entries[at]);
    int start = at;
    while (start > 0 && of(entries[start - 1]) == division) {
      start--;
    }
    int end = at + 1;
    while (end < length && of(entries[end]) == division) {
      end++;
    }
    return Stretch(
      done: at - start,
      length: end - start,
      isLast: end == length,
    );
  }

  /// What reading the ayah at [index] finished, largest first.
  List<Milestone> finishedBy(int index) {
    final MushafEntry here = entries[index];
    final MushafEntry? next = index + 1 < length ? entries[index + 1] : null;
    return <Milestone>[
      if (next?.juz != here.juz) JuzFinished(here.juz),
      if (next?.surah != here.surah) SurahFinished(here.surah),
      // Every juz ends on a hizb, and saying both is saying it twice.
      if (next?.hizb != here.hizb && next?.juz == here.juz)
        HizbFinished(here.hizb),
    ];
  }
}

/// How far through a surah, a hizb, a juz or the whole a reader is.
final class Stretch {
  const Stretch({
    required this.done,
    required this.length,
    this.isLast = false,
  });

  final int done;
  final int length;

  /// The last of its kind, with no next one to be on the way to.
  final bool isLast;

  int get left => length - done;

  double get fraction => length == 0 ? 0 : done / length;
}

/// A place in the mushaf, and how far it is to the next of everything.
final class MushafPlace {
  const MushafPlace({
    required this.entry,
    required this.surah,
    required this.hizb,
    required this.juz,
    required this.khatam,
  });

  final MushafEntry entry;

  final Stretch surah;
  final Stretch hizb;
  final Stretch juz;
  final Stretch khatam;
}

/// Something an ayah was the last of.
sealed class Milestone {
  const Milestone(this.number);

  final int number;
}

final class JuzFinished extends Milestone {
  const JuzFinished(super.number);
}

final class HizbFinished extends Milestone {
  const HizbFinished(super.number);
}

final class SurahFinished extends Milestone {
  const SurahFinished(super.number);
}
