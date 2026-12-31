import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/repositories/drift_khatam_repository.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/player/khatam_reader.dart';
import 'package:wirdi/player/player_haptics.dart';

import '../support/fixtures.dart';

void main() {
  late TestDatabases dbs;
  late DateTime now;
  late DriftKhatamRepository khatams;
  late MushafIndex index;
  late List<String> felt;

  setUp(() async {
    dbs = await TestDatabases.open();
    now = DateTime(2026, 3, 14, 23, 50);
    khatams = DriftKhatamRepository(dbs.user, clock: () => now);
    index = await dbs.contentRepository().mushafIndex();
    felt = <String>[];
  });
  tearDown(() => dbs.close());

  Future<KhatamReader> open({int goal = 3}) async {
    await khatams.start(dailyGoal: goal);
    final KhatamReader reader = KhatamReader(
      khatam: (await khatams.active())!,
      index: index,
      repository: khatams,
      haptics: PlayerHaptics(
        minInterval: Duration.zero,
        goalGap: Duration.zero,
        click: () => felt.add('click'),
        knock: () => felt.add('knock'),
        schedule: (Duration _, HapticEffect effect) => effect(),
      ),
      clock: () => now,
    );
    // Before the database closes under writes nobody waited for.
    addTearDown(() async {
      await reader.flush();
      reader.dispose();
    });
    return reader;
  }

  void tap(KhatamReader reader, int times) {
    for (int i = 0; i < times; i++) {
      reader.next();
    }
  }

  test('a tap moves on one and is written', () async {
    final KhatamReader reader = await open();
    tap(reader, 2);
    expect(reader.place!.entry.ayah, 3);
    expect(reader.day.read, 2);
    expect(reader.leftToday, 1);
    await reader.flush();
    expect((await khatams.active())!.ayahsRead, 2);
  });

  test('the goal is felt once, and the reading carries on past it', () async {
    final KhatamReader reader = await open();
    tap(reader, 5);
    expect(felt, <String>[
      'click',
      'click',
      'knock',
      'knock',
      'click',
      'click',
    ]);
    expect(reader.day.read, 5);
    expect(reader.leftToday, 0);
    expect(reader.finished, isFalse);
  });

  test('back lowers the count, and stops at the first ayah', () async {
    final KhatamReader reader = await open();
    tap(reader, 2);
    reader.back();
    expect(reader.day.read, 1);
    reader
      ..back()
      ..back();
    expect(reader.ayahsRead, 0);
    expect(reader.canGoBack, isFalse);
  });

  test('midnight starts a new count and keeps the place', () async {
    final KhatamReader reader = await open();
    tap(reader, 4);
    now = DateTime(2026, 3, 15, 0, 5);
    reader.checkDay();
    expect(reader.day.read, 0);
    tap(reader, 1);
    expect(reader.day.read, 1);
    expect(reader.ayahsRead, 5);
    await reader.flush();
    expect((await khatams.active())!.today!.read, 1);
    now = DateTime(2026, 3, 14, 12);
    expect((await khatams.active())!.today!.read, 4);
  });

  test('rereading yesterday does not count as today', () async {
    final KhatamReader reader = await open();
    tap(reader, 4);
    now = DateTime(2026, 3, 15, 6);
    reader
      ..back()
      ..back();
    expect(reader.day.read, 0);
    tap(reader, 2);
    expect(reader.day.read, 0);
    tap(reader, 1);
    expect(reader.day.read, 1);
  });

  test('says what was finished until the next tap', () async {
    final KhatamReader reader = await open(goal: 50);
    tap(reader, 6);
    expect(reader.justFinished, isEmpty);
    tap(reader, 1);
    expect(reader.justFinished.first, isA<JuzFinished>());
    expect(felt.last, 'knock');
    tap(reader, 1);
    expect(reader.justFinished, isEmpty);
  });

  test('the last ayah finishes it, and back takes that back', () async {
    final KhatamReader reader = await open();
    tap(reader, index.length + 3);
    expect(reader.finished, isTrue);
    expect(reader.ayahsRead, index.length);
    await reader.flush();
    expect(await khatams.active(), isNull);

    reader.back();
    expect(reader.finished, isFalse);
    await reader.flush();
    expect((await khatams.active())!.ayahsRead, index.length - 1);
  });
}
