import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/repositories/drift_khatam_repository.dart';
import 'package:wirdi/domain/domain.dart';

import '../support/fixtures.dart';

void main() {
  late TestDatabases dbs;
  late DateTime now;
  late DriftKhatamRepository khatams;

  setUp(() async {
    dbs = await TestDatabases.open();
    now = DateTime(2026, 3, 14, 21);
    khatams = DriftKhatamRepository(dbs.user, clock: () => now);
  });
  tearDown(() => dbs.close());

  KhatamDay dayTo(int to, {int from = 0, int goal = 20}) =>
      KhatamDay(dateKey: dateKey(now), from: from, to: to, goal: goal);

  Future<void> read(String id, KhatamDay day, {bool finished = false}) =>
      khatams.savePlace(id, ayahsRead: day.to, day: day, finished: finished);

  test('there is none until one is started, and it starts at zero', () async {
    expect(await khatams.active(), isNull);
    await khatams.start(dailyGoal: 20);
    final Khatam khatam = (await khatams.active())!;
    expect(khatam.ayahsRead, 0);
    expect(khatam.dailyGoal, 20);
    expect(khatam.today, isNull);
  });

  test('starting with one under way keeps the one under way', () async {
    final Khatam first = await khatams.start(dailyGoal: 20);
    await read(first.id, dayTo(9));
    final Khatam second = await khatams.start(dailyGoal: 50);
    expect(second.id, first.id);
    expect(second.ayahsRead, 9);
    expect(second.dailyGoal, 20);
  });

  test('a place comes back, with the day only while it is that day', () async {
    final Khatam khatam = await khatams.start(dailyGoal: 20);
    await read(khatam.id, dayTo(9));
    expect((await khatams.active())!.today!.read, 9);

    now = DateTime(2026, 3, 15, 6);
    final Khatam tomorrow = (await khatams.active())!;
    expect(tomorrow.ayahsRead, 9);
    expect(tomorrow.today, isNull);
  });

  test('a new goal changes today and no day before it', () async {
    final Khatam khatam = await khatams.start(dailyGoal: 20);
    await read(khatam.id, dayTo(20));
    now = DateTime(2026, 3, 15, 6);
    await read(khatam.id, dayTo(25, from: 20));
    await khatams.setDailyGoal(khatam.id, 5);

    expect((await khatams.active())!.dailyGoal, 5);
    expect((await khatams.active())!.today!.goalReached, isTrue);
    now = DateTime(2026, 3, 14, 6);
    expect((await khatams.active())!.today!.goal, 20);
  });

  test('ending it keeps its days, and the next starts from zero', () async {
    final Khatam khatam = await khatams.start(dailyGoal: 20);
    await read(khatam.id, dayTo(9));
    await khatams.end(khatam.id);
    expect(await khatams.active(), isNull);
    expect(await dbs.user.select(dbs.user.khatamDays).get(), hasLength(1));

    final Khatam next = await khatams.start(dailyGoal: 20);
    expect(next.id, isNot(khatam.id));
    expect(next.ayahsRead, 0);
    expect(next.today, isNull);
  });

  test('finished is over, unless the reader steps back off the end', () async {
    final Khatam khatam = await khatams.start(dailyGoal: 20);
    await read(khatam.id, dayTo(14), finished: true);
    expect(await khatams.active(), isNull);
    await read(khatam.id, dayTo(13));
    expect((await khatams.active())!.ayahsRead, 13);
  });

  test('a goal of nothing is refused', () {
    expect(() => khatams.start(dailyGoal: 0), throwsArgumentError);
  });
}
