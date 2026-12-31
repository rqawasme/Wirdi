import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/domain/domain.dart';

/// A mushaf of ten ayahs: three surahs, two juz, three hizb.
const MushafIndex _index = MushafIndex(<MushafEntry>[
  (surah: 1, ayah: 1, juz: 1, hizb: 1),
  (surah: 1, ayah: 2, juz: 1, hizb: 1),
  (surah: 2, ayah: 1, juz: 1, hizb: 1),
  (surah: 2, ayah: 2, juz: 1, hizb: 2),
  (surah: 2, ayah: 3, juz: 1, hizb: 2),
  (surah: 2, ayah: 4, juz: 2, hizb: 3),
  (surah: 2, ayah: 5, juz: 2, hizb: 3),
  (surah: 3, ayah: 1, juz: 2, hizb: 3),
  (surah: 3, ayah: 2, juz: 2, hizb: 3),
  (surah: 3, ayah: 3, juz: 2, hizb: 3),
]);

void main() {
  group('a place', () {
    test('counts the ayah in front of the reader as still to read', () {
      final MushafPlace start = _index.placeAt(0);
      expect(start.surah.left, 2);
      expect(start.hizb.left, 3);
      expect(start.juz.left, 5);
      expect(start.khatam.left, 10);
      expect(start.khatam.fraction, 0);
    });

    test('measures each division from its own start', () {
      final MushafPlace place = _index.placeAt(4);
      expect((place.surah.done, place.surah.left), (2, 3));
      expect((place.hizb.done, place.hizb.left), (1, 1));
      expect((place.juz.done, place.juz.left), (4, 1));
      expect((place.khatam.done, place.khatam.left), (4, 6));
    });

    test('knows when there is no next one', () {
      expect(_index.placeAt(4).surah.isLast, isFalse);
      final MushafPlace last = _index.placeAt(9);
      expect(last.surah.isLast, isTrue);
      expect(last.juz.isLast, isTrue);
      expect(last.surah.left, 1);
    });

    test('is not there past the last ayah', () {
      expect(() => _index.placeAt(10), throwsRangeError);
    });
  });

  group('what an ayah finishes', () {
    List<String> names(int at) => _index
        .finishedBy(at)
        .map((Milestone m) => '${m.runtimeType} ${m.number}')
        .toList();

    test('is nothing, most of the time', () => expect(names(0), isEmpty));

    test('is a surah or a hizb on its own', () {
      expect(names(1), <String>['SurahFinished 1']);
      expect(names(2), <String>['HizbFinished 1']);
    });

    test('is a juz, without the hizb that always ends with it', () {
      expect(names(4), <String>['JuzFinished 1']);
    });

    test('is everything at the very end', () {
      expect(names(9), <String>['JuzFinished 2', 'SurahFinished 3']);
    });
  });

  group('a day', () {
    const KhatamDay day = KhatamDay(
      dateKey: '2026-03-14',
      from: 100,
      to: 100,
      goal: 20,
    );

    test('reaches its goal at the goal and stays there past it', () {
      expect(day.movedTo(119).goalReached, isFalse);
      expect(day.movedTo(120).goalReached, isTrue);
      expect(day.movedTo(150).read, 50);
    });

    test(
      'has read nothing, and not less, when it goes back past its start',
      () {
        expect(day.movedTo(90).read, 0);
      },
    );
  });
}
