import 'package:uuid/uuid.dart';

import '../../domain/commitment.dart';
import '../../domain/date_key.dart';
import '../../domain/khatam.dart';
import '../../domain/repositories.dart';
import '../mappers.dart';
import '../user_database.dart';

/// [KhatamRepository] over `user.db`.
class DriftKhatamRepository implements KhatamRepository {
  DriftKhatamRepository(
    UserDatabase user, {
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _user = user,
       _uuid = uuid ?? const Uuid(),
       _now = clock ?? DateTime.now;

  final UserDatabase _user;
  final Uuid _uuid;
  final DateTime Function() _now;

  @override
  Future<Khatam?> active() async {
    final KhatamRow? row = await _user.activeKhatam().getSingleOrNull();
    if (row == null) return null;
    final KhatamDayRow? day = await _user
        .khatamDay(khatam: row.id, dateKey: dateKey(_now()))
        .getSingleOrNull();
    return Khatam(
      id: row.id,
      dailyGoal: row.dailyGoal,
      ayahsRead: row.ayahsRead,
      reminder: ReminderTime.tryFromMinutes(row.reminderMinutes),
      today: day == null
          ? null
          : KhatamDay(
              dateKey: day.dateKey,
              from: day.fromAyah,
              to: day.toAyah,
              goal: day.goal,
            ),
    );
  }

  @override
  Future<Khatam> start({required int dailyGoal, ReminderTime? reminder}) {
    _checkGoal(dailyGoal);
    return _user.transaction(() async {
      final Khatam? running = await active();
      if (running != null) return running;

      final String id = _uuid.v4();
      final int now = toEpochMs(_now());
      await _user.insertKhatam(
        id: id,
        dailyGoal: dailyGoal,
        now: now,
        reminderMinutes: reminder?.minutes,
      );
      return Khatam(
        id: id,
        dailyGoal: dailyGoal,
        ayahsRead: 0,
        reminder: reminder,
      );
    });
  }

  @override
  Future<void> setDailyGoal(String id, int dailyGoal) {
    _checkGoal(dailyGoal);
    return _user.transaction(() async {
      final DateTime now = _now();
      await _user.updateKhatamGoal(
        id: id,
        dailyGoal: dailyGoal,
        updatedAt: toEpochMs(now),
      );
      await _user.updateKhatamDayGoal(
        khatam: id,
        dateKey: dateKey(now),
        goal: dailyGoal,
        updatedAt: toEpochMs(now),
      );
    });
  }

  @override
  Future<void> setReminder(String id, ReminderTime? reminder) async {
    await _user.updateKhatamReminder(
      id: id,
      reminderMinutes: reminder?.minutes,
      updatedAt: toEpochMs(_now()),
    );
  }

  @override
  Future<List<KhatamDayTotal>> history() async {
    final List<KhatamDayTotalsResult> rows = await _user
        .khatamDayTotals()
        .get();
    return <KhatamDayTotal>[
      for (final KhatamDayTotalsResult row in rows)
        (
          dateKey: row.dateKey,
          ayahs: row.ayahs ?? 0,
          goalReached: row.kept ?? false,
        ),
    ];
  }

  @override
  Future<void> savePlace(
    String id, {
    required int ayahsRead,
    required KhatamDay day,
    required bool finished,
  }) {
    final int now = toEpochMs(_now());
    return _user.transaction(() async {
      await _user.updateKhatamPlace(
        id: id,
        ayahsRead: ayahsRead,
        finishedAt: finished ? now : null,
        updatedAt: now,
      );
      await _user.upsertKhatamDay(
        khatam: id,
        dateKey: day.dateKey,
        fromAyah: day.from,
        toAyah: day.to,
        goal: day.goal,
        updatedAt: now,
      );
    });
  }

  @override
  Future<void> end(String id) async {
    await _user.endKhatam(id: id, now: toEpochMs(_now()));
  }

  void _checkGoal(int dailyGoal) {
    if (dailyGoal < 1) {
      throw ArgumentError.value(dailyGoal, 'dailyGoal', 'must be at least 1');
    }
  }
}
