import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../domain/date_key.dart';
import '../domain/khatam.dart';
import '../domain/repositories.dart';
import 'player_haptics.dart';

/// Steps through the whole Quran one ayah at a time, and keeps the place.
///
/// The khatam's counterpart to `WirdPlayer`, and much smaller: there is one
/// kind of step, said once, and nothing to skip.
///
/// Every tap is written as it lands. Taps here are a verse apart rather than a
/// tasbih's fraction of a second, so there is nothing to coalesce, and a place
/// in a reading of months is not worth risking a second of.
class KhatamReader extends ChangeNotifier {
  KhatamReader({
    required Khatam khatam,
    required MushafIndex index,
    required KhatamRepository repository,
    required PlayerHaptics haptics,
    required DateTime Function() clock,
    VoidCallback? onSaved,
  }) : _id = khatam.id,
       _goal = khatam.dailyGoal,
       _index = index,
       _repository = repository,
       _haptics = haptics,
       _now = clock,
       _onSaved = onSaved,
       _read = khatam.ayahsRead {
    final KhatamDay? today = khatam.today;
    _day = today != null && today.dateKey == dateKey(_now())
        ? today
        : _newDay();
    _place = _placeNow();
  }

  final String _id;
  final int _goal;
  final MushafIndex _index;
  final KhatamRepository _repository;
  final PlayerHaptics _haptics;
  final DateTime Function() _now;

  /// After each place is on disk, for whatever else shows it.
  final VoidCallback? _onSaved;

  int _read;
  late KhatamDay _day;
  late MushafPlace? _place;
  List<Milestone> _justFinished = const <Milestone>[];
  Future<void> _writes = Future<void>.value();

  /// How many ayahs are behind the reader.
  int get ayahsRead => _read;

  /// How many there are.
  int get length => _index.length;

  /// Where the reader is, or null once the last ayah has been read.
  MushafPlace? get place => _place;

  bool get finished => _place == null;

  KhatamDay get day => _day;

  /// How many more to today's goal, and zero from there on.
  int get leftToday => math.max(0, _day.goal - _day.read);

  bool get canGoBack => _read > 0;

  /// What the last tap was the end of, largest first. Empty after any other.
  List<Milestone> get justFinished => _justFinished;

  /// The ayah in front of the reader has been read.
  void next() {
    if (finished) return;
    _rollDay();
    final bool reachedBefore = _day.goalReached;
    _justFinished = _index.finishedBy(_read);
    _move(_read + 1);

    // Reaching the goal is felt and nothing else: the next ayah is already on
    // the screen, and the reading carries on.
    if (_day.goalReached && !reachedBefore) {
      _haptics.goalReached();
    } else if (_justFinished.isNotEmpty) {
      _haptics.stepComplete();
    } else {
      _haptics.tick();
    }
  }

  /// Back one ayah, all the way to the first if need be.
  void back() {
    if (!canGoBack) return;
    _rollDay();
    _justFinished = const <Milestone>[];
    _move(_read - 1);
    _haptics.tick();
  }

  /// Starts a new day if there is one. For a reader left open overnight, which
  /// would otherwise open the morning on yesterday's count.
  void checkDay() {
    if (_rollDay()) notifyListeners();
  }

  /// Completes when everything read so far is on disk.
  Future<void> flush() => _writes;

  bool _rollDay() {
    if (_day.dateKey == dateKey(_now())) return false;
    _day = _newDay();
    return true;
  }

  KhatamDay _newDay() =>
      KhatamDay(dateKey: dateKey(_now()), from: _read, to: _read, goal: _goal);

  MushafPlace? _placeNow() => _read < length ? _index.placeAt(_read) : null;

  void _move(int read) {
    _read = read;
    _day = _day.movedTo(read);
    _place = _placeNow();
    _save();
    notifyListeners();
  }

  /// One after another, so an older place never lands on top of a newer one.
  void _save() {
    final int read = _read;
    final KhatamDay day = _day;
    final bool done = finished;
    _writes = _writes.then((_) async {
      try {
        await _repository.savePlace(
          _id,
          ayahsRead: read,
          day: day,
          finished: done,
        );
        _onSaved?.call();
      } on Object catch (error, stack) {
        // Reported rather than thrown at a tap nobody is awaiting. The next
        // tap writes the whole place again, so one failure costs nothing.
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'wirdi',
            context: ErrorDescription('writing the khatam place'),
          ),
        );
      }
    });
  }
}
