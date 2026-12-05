import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/player/player_haptics.dart';
import 'package:wirdi/player/wird_player.dart';

import '../support/fixtures.dart';

/// The content id a step names.
///
/// Every step in these tests is an authored dhikr, ayah or surah, so every ref
/// is a [ContentRef]; a cast says so once rather than at each expectation.
int contentIdOf(ItemRef ref) => (ref as ContentRef).id;

/// The counter, without a widget in sight.
///
/// Everything the player does to its position is here rather than in the
/// screen, which is what lets counting, undo across a step boundary, resume
/// and completion be checked by calling methods instead of by finding pixels.
void main() {
  late TestDatabases dbs;
  late CountingUserRepository user;
  late RecordedHaptics haptics;
  late DateTime now;
  final List<WirdPlayer> opened = <WirdPlayer>[];

  setUp(() async {
    dbs = await TestDatabases.open();
    now = DateTime(2026, 3, 14, 9);
    user = CountingUserRepository(dbs.userRepository(clock: () => now));
    haptics = RecordedHaptics();
  });

  tearDown(() async {
    for (final WirdPlayer player in opened) {
      // Drained before the databases go: a write still in flight when the
      // connection closes fails, and that failure is the test's doing rather
      // than the player's. In the app both databases outlive every player.
      await player.flush();
      player.dispose();
    }
    opened.clear();
    await dbs.close();
  });

  /// A player over [collection], registered for disposal.
  WirdPlayer playerFor(
    ResolvedCollection collection, {
    WirdProgress? resumeFrom,
  }) {
    final WirdPlayer player = WirdPlayer(
      collection: collection,
      user: user,
      haptics: haptics.haptics,
      resumeFrom: resumeFrom,
      clock: () => now,
    );
    opened.add(player);
    return player;
  }

  Future<WirdPlayer> openPlayer(CollectionId id) async {
    final WirdPlayer player = await WirdPlayer.open(
      id: id,
      collections: dbs.collectionRepository(clock: () => now),
      user: user,
      haptics: haptics.haptics,
      clock: () => now,
    );
    opened.add(player);
    return player;
  }

  group('counting', () {
    test('counts through a single step and advances at the target', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 3),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      player.increment();
      expect(player.stepIndex, 0);
      expect(player.currentCount, 1);
      expect(player.remaining, 2);

      player.increment();
      expect(player.currentCount, 2);
      expect(player.remaining, 1);

      // The tap that reaches the target advances on its own: asking for a
      // separate "next" tap makes a tasbih of thirty-three take thirty-four.
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);
      expect(player.finished, isFalse);
    });

    test('the heavier haptic marks the end of a step, not every tap', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 3),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      player.increment();
      player.increment();
      expect(haptics.knocks, 0);
      expect(haptics.clicks, 2);

      player.increment();
      expect(haptics.knocks, 1);
      // The completing tap fires one effect, not two: two haptics on one tap
      // read as one muddy buzz rather than as an ending.
      expect(haptics.clicks, 2);
    });

    test('a block of 3 repeated 7 times counts out 21 steps in order', () {
      final List<CollectionItemEntry> members = <CollectionItemEntry>[
        dhikrItem(1001, position: 1),
        dhikrItem(1002, position: 2),
        dhikrItem(1003, position: 3),
      ];
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          RepeatBlock(group: 1, repeatCount: 7, entries: members),
        ]),
      );

      final List<String> visited = <String>[];
      for (int tap = 0; tap < 21; tap++) {
        visited.add(
          '${contentIdOf(player.step.ref)} round ${player.step.repetition}'
          '/${player.step.repetitionsTotal}',
        );
        player.increment();
      }

      expect(visited, <String>[
        for (int round = 1; round <= 7; round++) ...<String>[
          '1001 round $round/7',
          '1002 round $round/7',
          '1003 round $round/7',
        ],
      ]);
      // The block is recited whole each time round, not item by item.
      expect(player.finished, isTrue);
    });

    test('a step inside a block knows which round it is on', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          RepeatBlock(
            group: 1,
            repeatCount: 7,
            entries: <CollectionItemEntry>[
              dhikrItem(1001, position: 1),
              dhikrItem(1002, position: 2),
              dhikrItem(1003, position: 3),
            ],
          ),
        ]),
      );

      // Four steps in is the first item of the second round.
      for (int tap = 0; tap < 3; tap++) {
        player.increment();
      }
      expect(player.step.ref, const ContentRef.dhikr(1001));
      expect(player.step.repetition, 2);
      expect(player.step.repetitionsTotal, 7);
      expect(player.step.isInRepeatBlock, isTrue);
    });
  });

  group('the unit cursor', () {
    test('a dhikr step is one unit, and behaves exactly as it did', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 3),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      // The regression that matters most: a step whose unit is the whole item
      // never shows the cursor at all, and one tap is still one repetition.
      expect(player.unitCount, 1);
      expect(player.isMultiUnit, isFalse);

      player.increment();
      expect(player.unitIndex, 0);
      expect(player.currentCount, 1);
      expect(player.remaining, 2);

      player.increment();
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);
      expect(player.unitIndex, 0);
    });

    test('a surah of 4 said 3 times takes 12 taps, counting every 4th', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 3),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      expect(player.unitCount, 4);
      expect(player.isMultiUnit, isTrue);

      final List<String> visited = <String>[];
      for (int tap = 0; tap < 12; tap++) {
        visited.add('${player.currentCount}.${player.unitIndex}');
        // Still three readings left until the third round is under way: what
        // is left of a step is repetitions, never ayahs.
        expect(player.remaining, 3 - player.currentCount);
        player.increment();
      }

      expect(visited, <String>[
        '0.0', '0.1', '0.2', '0.3', //
        '1.0', '1.1', '1.2', '1.3', //
        '2.0', '2.1', '2.2', '2.3', //
      ]);
      // The twelfth tap completed the step and moved on by itself.
      expect(player.stepIndex, 1);
      expect(player.unitIndex, 0);
      expect(player.currentCount, 0);
    });

    test('one click a tap, and the knock only where it fired before', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 2),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      for (int tap = 0; tap < 7; tap++) {
        player.increment();
      }
      // Seven taps in: four ayahs, a round boundary and three more. Nothing
      // has ended yet, so nothing has knocked — a round is not a step.
      expect(haptics.clicks, 7);
      expect(haptics.knocks, 0);

      player.increment();
      expect(haptics.knocks, 1);
      expect(haptics.clicks, 7, reason: 'one effect on the ending tap');
    });

    test('undo at unit 0 lands on the previous round\'s last unit', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 3),
        ]),
      );

      for (int tap = 0; tap < 4; tap++) {
        player.increment();
      }
      expect(player.currentCount, 1);
      expect(player.unitIndex, 0);

      player.decrement();

      // The state the advancing tap moved off: the last ayah of the round it
      // finished, not the start of it.
      expect(player.currentCount, 0);
      expect(player.unitIndex, 3);
    });

    test('undo at unit 0 and count 0 lands on the previous step\'s final '
        'count and final unit', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 2),
          dhikrItem(1002, position: 2, count: 10),
        ]),
      );

      for (int tap = 0; tap < 8; tap++) {
        player.increment();
      }
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);
      expect(player.unitIndex, 0);

      player.decrement();

      expect(player.stepIndex, 0);
      expect(player.currentCount, 2);
      expect(player.unitIndex, 3);
      expect(player.remaining, 0);

      // And one more tap completes it again, exactly as it did.
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);
      expect(player.unitIndex, 0);
    });

    test(
      'skipping and starting over put the cursor back to the first unit',
      () async {
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            surahItem(112, position: 1, ayahCount: 4, count: 2),
            surahItem(113, position: 2, ayahCount: 5, count: 2),
          ]),
        );

        player.increment();
        player.increment();
        expect(player.unitIndex, 2);

        player.skipForward();
        expect(player.stepIndex, 1);
        expect(player.unitIndex, 0);

        player.increment();
        player.skipBackward();
        expect(player.stepIndex, 0);
        expect(player.unitIndex, 0);

        player.increment();
        player.startOver();
        await player.writes;
        expect(player.stepIndex, 0);
        expect(player.currentCount, 0);
        expect(player.unitIndex, 0);
      },
    );

    test('progress climbs a unit at a time and never goes backwards', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 3),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      double step = -1;
      double collection = -1;
      for (int tap = 0; tap < 12; tap++) {
        expect(player.stepProgress, greaterThan(step));
        expect(player.collectionProgress, greaterThan(collection));
        step = player.stepProgress;
        collection = player.collectionProgress;
        player.increment();
      }

      // A twelfth of a step per tap, and the step is half the wird.
      expect(step, closeTo(11 / 12, 0.0001));
      expect(collection, closeTo(11 / 24, 0.0001));
      // The step is done and the stripe is half way, as it was before units.
      expect(player.stepIndex, 1);
      expect(player.collectionProgress, 0.5);
    });

    test('a stored unit past the end of the step is clamped', () {
      final ResolvedCollection collection = collectionOf(<CollectionEntry>[
        surahItem(112, position: 1, ayahCount: 4, count: 3),
      ]);
      final WirdPlayer player = playerFor(
        collection,
        resumeFrom: WirdProgress.atStep(
          collectionId: collection.id,
          step: collection.steps.first,
          currentCount: 1,
          unitIndex: 99,
          updatedAt: now,
        ),
      );

      expect(player.currentCount, 1);
      expect(player.unitIndex, 3);
    });

    test(
      'the cursor is written with the position, behind the rate limiter',
      () async {
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            surahItem(112, position: 1, ayahCount: 4, count: 3),
          ]),
        );

        player.increment();
        player.increment();
        // A unit change is a count change: rate limited, not written on the tap.
        expect(user.saves, 0);
        expect(player.hasPendingSave, isTrue);

        await player.flush();
        final WirdProgress? stored = await user.progress(player.id);
        expect(stored!.currentCount, 0);
        expect(stored.unitIndex, 2);
      },
    );
  });

  group('undo', () {
    test('takes back one repetition', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[dhikrItem(1001, position: 1, count: 5)]),
      );

      player.increment();
      player.increment();
      player.decrement();

      expect(player.currentCount, 1);
      expect(player.stepIndex, 0);
    });

    test('at count zero it steps back to the previous step at its full '
        'count', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 3),
          dhikrItem(1002, position: 2, count: 10),
        ]),
      );

      player.increment();
      player.increment();
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);

      player.decrement();

      // The state the advancing tap moved off, so undo undoes that tap rather
      // than throwing away the step it completed.
      expect(player.stepIndex, 0);
      expect(player.currentCount, 3);
      expect(player.remaining, 0);

      // And one more tap completes it again.
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);
    });

    test('at the first step with nothing counted it does nothing', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 3),
          dhikrItem(1002, position: 2, count: 3),
        ]),
      );

      expect(player.canUndo, isFalse);
      player.decrement();

      expect(player.stepIndex, 0);
      expect(player.currentCount, 0);
      expect(user.saves, 0);
    });
  });

  group('skipping', () {
    test('leaves the skipped step incomplete', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 5),
          dhikrItem(1002, position: 2, count: 5),
        ]),
      );

      player.increment();
      player.increment();
      player.skipForward();
      expect(player.stepIndex, 1);
      expect(player.currentCount, 0);

      // Nothing was credited to the step that was skipped past: coming back to
      // it, it is at zero rather than at the count it was left at or the count
      // it would have had if it had been finished.
      player.skipBackward();
      expect(player.stepIndex, 0);
      expect(player.currentCount, 0);
      expect(player.remaining, 5);
    });

    test('off the end of the last step does not finish the wird', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 2),
          dhikrItem(1002, position: 2, count: 2),
        ]),
      );

      player.skipForward();
      expect(player.stepIndex, 1);
      expect(player.canSkipForward, isFalse);

      player.skipForward();
      await player.flush();

      // A wird is finished by reciting it, not by paging past it.
      expect(player.finished, isFalse);
      expect(user.completions, 0);
      expect(
        await user.isCompletedToday(const BuiltinCollectionId(1)),
        isFalse,
      );
    });
  });

  group('completion', () {
    test(
      'the last step logs a completion and clears the progress row',
      () async {
        const CollectionId id = BuiltinCollectionId(1);
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            dhikrItem(1001, position: 1, count: 2),
            dhikrItem(1002, position: 2, count: 2),
          ]),
        );

        player.increment();
        await player.flush();
        expect(await user.progress(id), isNotNull, reason: 'part-way through');

        player.increment();
        player.increment();
        player.increment();
        await player.flush();

        expect(player.finished, isTrue);
        // Not zero: the stripe holds solid for the completion beat.
        expect(player.currentCount, 2);
        expect(player.remaining, 0);
        expect(user.completions, 1);
        expect(await user.isCompletedToday(id), isTrue);
        expect(await user.progress(id), isNull);
      },
    );

    test(
      'a count written just before the end cannot resurrect the session',
      () async {
        const CollectionId id = BuiltinCollectionId(1);
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            dhikrItem(1001, position: 1, count: 3),
          ]),
        );

        // A debounced write is sitting behind the timer when the wird finishes.
        player.increment();
        expect(player.hasPendingSave, isTrue);
        player.increment();
        player.increment();
        await player.flush();

        expect(player.hasPendingSave, isFalse);
        expect(await user.progress(id), isNull);
      },
    );

    test(
      'the finished wird reports the run of days it just extended',
      () async {
        const CollectionId id = BuiltinCollectionId(1);
        // Yesterday's completion, so today's makes a run of two.
        await user.logCompletion(id, now.subtract(const Duration(days: 1)));

        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            dhikrItem(1001, position: 1, count: 3),
            dhikrItem(1002, position: 2, count: 4),
          ]),
        );

        // Nothing to report before the wird is over, and nothing the instant it
        // is: the count is read back from the table, behind the write that put
        // today in it.
        expect(player.completedStreak, isNull);
        expect(player.totalRepetitions, 7);

        for (int tap = 0; tap < 7; tap++) {
          player.increment();
        }
        expect(player.finished, isTrue);
        expect(player.completedStreak, isNull);

        await player.flush();
        expect(player.completedStreak, 2);
      },
    );

    test('starting over takes the run of days back off the screen', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[dhikrItem(1001, position: 1, count: 1)]),
      );

      player.increment();
      await player.flush();
      expect(player.completedStreak, 1);

      player.startOver();
      expect(player.finished, isFalse);
      expect(player.completedStreak, isNull);
    });

    test('further taps after the end do nothing', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[dhikrItem(1001, position: 1, count: 1)]),
      );

      player.increment();
      player.increment();
      player.increment();
      await player.flush();

      expect(user.completions, 1);
      expect(player.canUndo, isFalse);
    });
  });

  group('resume', () {
    test('a matching step ref restores the position silently', () async {
      const CollectionId id = BuiltinCollectionId(mixedCollectionId);
      final ResolvedCollection resolved = await dbs
          .collectionRepository()
          .resolve(id);
      // Step 8 is the second surah of the second round of the repeat block.
      final PlaybackStep step = resolved.steps[8];
      await user.saveProgress(
        WirdProgress.atStep(
          collectionId: id,
          step: step,
          currentCount: 0,
          updatedAt: now,
        ),
      );

      final WirdPlayer player = await openPlayer(id);

      expect(player.stepIndex, 8);
      expect(player.step.ref, step.ref);
      expect(player.step.repetition, 2);
      expect(await user.progress(id), isNotNull, reason: 'still there');
    });

    test('a mismatched ref starts fresh and clears the stale row', () async {
      const CollectionId id = BuiltinCollectionId(mixedCollectionId);
      await user.saveProgress(
        WirdProgress(
          collectionId: id,
          stepIndex: 8,
          // Whatever was at index 8 when this was written, it was not this.
          stepRef: const ContentRef.dhikr(9999),
          currentCount: 2,
          updatedAt: now,
        ),
      );

      final WirdPlayer player = await openPlayer(id);

      expect(player.stepIndex, 0);
      expect(player.currentCount, 0);
      // A row that does not survive validation is deleted rather than left to
      // fail the same way tomorrow.
      expect(await user.progress(id), isNull);
      expect(user.clears, 1);
    });

    test('an index past the end starts fresh', () async {
      const CollectionId id = BuiltinCollectionId(simpleCollectionId);
      await user.saveProgress(
        WirdProgress(
          collectionId: id,
          stepIndex: 99,
          stepRef: const ContentRef.dhikr(1004),
          currentCount: 1,
          updatedAt: now,
        ),
      );

      final WirdPlayer player = await openPlayer(id);

      expect(player.stepIndex, 0);
      expect(await user.progress(id), isNull);
    });

    test('a count past the step target is clamped rather than trusted', () {
      final ResolvedCollection collection = collectionOf(<CollectionEntry>[
        dhikrItem(1001, position: 1, count: 3),
      ]);
      final WirdPlayer player = playerFor(
        collection,
        resumeFrom: WirdProgress.atStep(
          collectionId: collection.id,
          step: collection.steps.first,
          currentCount: 99,
          updatedAt: now,
        ),
      );

      expect(player.currentCount, 3);
      expect(player.remaining, 0);
    });

    test('nothing stored starts at the beginning and writes nothing', () async {
      final WirdPlayer player = await openPlayer(
        const BuiltinCollectionId(mixedCollectionId),
      );

      expect(player.stepIndex, 0);
      expect(player.currentCount, 0);
      expect(user.clears, 0, reason: 'there was no stale row to clear');
      expect(user.saves, 0);
    });
  });

  group('writing progress', () {
    test('is not written on every increment', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 100),
        ]),
      );

      for (int tap = 0; tap < 12; tap++) {
        player.increment();
      }
      await player.writes;

      // Twelve taps, no write: they are behind the debounce, which has not
      // fired because the test has not waited for it.
      expect(user.saves, 0);
      expect(player.hasPendingSave, isTrue);

      await player.flush();
      expect(user.saves, 1);
      expect((await user.progress(player.id))!.currentCount, 12);
    });

    test('a step advance is written immediately, not debounced', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 2),
          dhikrItem(1002, position: 2, count: 2),
        ]),
      );

      player.increment();
      player.increment();

      // Awaiting the queued writes rather than flushing: the write is there
      // because advancing queued it, not because the timer fired.
      await player.writes;
      expect(player.hasPendingSave, isFalse);
      expect(user.saves, 1);
      expect((await user.progress(player.id))!.stepIndex, 1);
    });

    test(
      'the debounce is a rate limiter, so a long run is written through',
      () async {
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            dhikrItem(1001, position: 1, count: 100),
          ]),
          // Short enough to wait for, long enough to still be a window.
        );

        player.increment();
        // The timer is running; taps inside the window ride along with it rather
        // than pushing it further out.
        await Future<void>.delayed(WirdPlayer.defaultSaveDebounce * 1.5);
        player.increment();
        await player.writes;

        expect(user.saves, 1, reason: 'the first window wrote once');
        expect(
          player.hasPendingSave,
          isTrue,
          reason: 'the second tap is queued',
        );
      },
    );

    test('starting over forgets the saved position', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 2),
          dhikrItem(1002, position: 2, count: 2),
        ]),
      );

      player.increment();
      player.increment();
      await player.flush();
      expect(await user.progress(player.id), isNotNull);

      player.startOver();
      await player.writes;

      expect(player.stepIndex, 0);
      expect(player.currentCount, 0);
      // The row goes rather than being rewritten at step zero: a position
      // nobody has reached is not progress, and it would show the collection
      // as part-way through a session that has not started.
      expect(await user.progress(player.id), isNull);
    });

    test('disposing writes what is pending', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 100),
        ]),
      );

      player.increment();
      player.increment();
      player.dispose();
      opened.remove(player);
      await player.writes;

      expect(user.saves, 1);
      expect((await user.progress(player.id))!.currentCount, 2);
    });
  });

  group('a collection with nothing in it', () {
    test('is safe to open and to tap at', () async {
      final WirdPlayer player = playerFor(collectionOf(<CollectionEntry>[]));

      expect(player.isEmpty, isTrue);
      player.increment();
      player.decrement();
      player.skipForward();
      await player.flush();

      expect(player.finished, isFalse);
      expect(user.saves, 0);
      expect(user.completions, 0);
      expect(player.percentComplete, 0);
      expect(player.stepsLeft, 0);
    });
  });

  group('the stripe', () {
    test('is one segment per step, up to thirty-three', () {
      final WirdPlayer short = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 33),
          dhikrItem(1002, position: 2, count: 100),
          dhikrItem(1003, position: 3, count: 3),
        ]),
      );
      expect(short.stripeSegments, 3, reason: 'three steps, three segments');

      final WirdPlayer long = playerFor(
        collectionOf(<CollectionEntry>[
          RepeatBlock(
            group: 1,
            repeatCount: 20,
            entries: <CollectionItemEntry>[
              dhikrItem(1001, position: 1),
              dhikrItem(1002, position: 2),
            ],
          ),
        ]),
      );
      expect(long.steps, hasLength(40));
      expect(long.stripeSegments, WirdPlayer.maxStripeSegments);
    });

    test('measures the wird, not the step', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 4),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      expect(player.collectionProgress, 0);

      player.increment();
      // A quarter of the way through the first of two steps.
      expect(player.stepProgress, 0.25);
      expect(player.collectionProgress, closeTo(0.125, 0.0001));

      player.increment();
      player.increment();
      player.increment();
      // The step is done and the stripe is half way, whatever the new step's
      // own count is.
      expect(player.stepIndex, 1);
      expect(player.stepProgress, 0);
      expect(player.collectionProgress, 0.5);
    });

    test(
      'is full when the wird is done, and empty after starting over',
      () async {
        final WirdPlayer player = playerFor(
          collectionOf(<CollectionEntry>[
            dhikrItem(1001, position: 1, count: 1),
            dhikrItem(1002, position: 2, count: 1),
          ]),
        );

        player.increment();
        player.increment();
        expect(player.finished, isTrue);
        expect(player.collectionProgress, 1);

        player.startOver();
        await player.writes;
        expect(player.collectionProgress, 0);
      },
    );

    test('goes backwards with undo and with a skip back', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 2),
          dhikrItem(1002, position: 2, count: 2),
        ]),
      );

      player.increment();
      player.increment();
      expect(player.collectionProgress, 0.5);

      player.decrement();
      // Back on the first step at its full count: half way, from the other
      // side of the boundary.
      expect(player.collectionProgress, 0.5);

      player.decrement();
      expect(player.collectionProgress, 0.25);
    });
  });

  group('the line under the stripe', () {
    /// Sixteen steps shaped like the morning adhkar: a hundred-count third
    /// step among single ones, which is where steps and repetitions part ways.
    ResolvedCollection morningShaped() => collectionOf(<CollectionEntry>[
      dhikrItem(1001, position: 1),
      dhikrItem(1002, position: 2, count: 10),
      dhikrItem(1003, position: 3, count: 100),
      for (int position = 4; position <= 16; position++)
        dhikrItem(1000 + position, position: position),
    ]);

    test('weighs steps the way the stripe does, not repetitions', () {
      final WirdPlayer player = playerFor(morningShaped());
      expect(player.percentComplete, 0);
      expect(player.stepsLeft, 16, reason: 'the step being said is left');

      player.skipForward();
      player.skipForward();
      // On the hundred-count step, with two of sixteen behind it.
      expect(player.percentComplete, 12);
      expect(player.stepsLeft, 14);

      for (int tap = 0; tap < 100; tap++) {
        player.increment();
      }
      // Three segments of sixteen: 18%, the bar's own reading, though 111 of
      // the wird's 140 repetitions are done.
      expect(player.stepIndex, 3);
      expect(player.percentComplete, 18);
      expect(player.stepsLeft, 13);
    });

    test('climbs through a long step while the steps left holds still', () {
      final WirdPlayer player = playerFor(morningShaped());
      player.skipForward();
      player.skipForward();

      for (int tap = 0; tap < 50; tap++) {
        player.increment();
      }
      // Half of the third step's share: 2.5 of 16 is 15.625%.
      expect(player.percentComplete, 15);
      // Only the band's number runs with the thumb.
      expect(player.stepsLeft, 14);
    });

    test('counts the ayahs of a surah, the way the stripe does', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 3),
          dhikrItem(1001, position: 2),
        ]),
      );

      player.increment();
      // One ayah of twelve taps, in the first of two steps: 1/24 is 4.17%.
      expect(player.percentComplete, 4);
      expect(player.stepsLeft, 2);
    });

    test('lands exactly on the whole percent of every step boundary', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          RepeatBlock(
            group: 1,
            repeatCount: 100,
            entries: <CollectionItemEntry>[dhikrItem(1001, position: 1)],
          ),
        ]),
      );
      expect(player.steps, hasLength(100));

      for (int step = 0; step < 100; step++) {
        expect(player.percentComplete, step, reason: 'on step ${step + 1}');
        expect(player.stepsLeft, 100 - step);
        if (step == 29) {
          // The trap: off the fraction, step thirty reads a percent behind.
          expect(
            (player.collectionProgress * 100).floor(),
            28,
            reason: 'what flooring the fraction would have shown',
          );
        }
        player.skipForward();
      }
    });

    test('rounds down, and says 100 only once the wird is finished', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1),
          dhikrItem(1002, position: 2),
          dhikrItem(1003, position: 3, count: 100),
        ]),
      );
      player.skipForward();
      player.skipForward();
      expect(player.stepsLeft, 1);

      for (int tap = 0; tap < 99; tap++) {
        player.increment();
      }
      // 99.67% is not done.
      expect(player.percentComplete, 99);

      player.increment();
      expect(player.finished, isTrue);
      expect(player.percentComplete, 100);
      expect(player.stepsLeft, 0);
    });

    test('never reads 100 on a position the wird has not finished', () {
      final ResolvedCollection collection = collectionOf(<CollectionEntry>[
        dhikrItem(1001, position: 1),
        dhikrItem(1002, position: 2, count: 3),
      ]);
      // A stored count at the last step's target: a row this app would not
      // write, and one the player clamps to rather than finishes on.
      final WirdPlayer player = playerFor(
        collection,
        resumeFrom: WirdProgress.atStep(
          collectionId: collection.id,
          step: collection.steps.last,
          currentCount: 3,
          updatedAt: now,
        ),
      );

      expect(player.finished, isFalse);
      expect(player.collectionProgress, 1);
      expect(player.percentComplete, 99);
      expect(player.stepsLeft, 1);
    });

    test('goes back with a skip back and with undo, and starts over', () async {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1),
          dhikrItem(1002, position: 2),
          dhikrItem(1003, position: 3),
          dhikrItem(1004, position: 4),
        ]),
      );

      player.increment();
      player.increment();
      expect(player.percentComplete, 50);
      expect(player.stepsLeft, 2);

      player.skipBackward();
      expect(player.percentComplete, 25);
      expect(player.stepsLeft, 3);

      player.decrement();
      // Back on the first step at its full count: a quarter, from the other
      // side of the boundary, and that step is not left any more than it was.
      expect(player.stepIndex, 0);
      expect(player.percentComplete, 25);
      expect(player.stepsLeft, 4);

      player.startOver();
      await player.writes;
      expect(player.percentComplete, 0);
      expect(player.stepsLeft, 4);
    });
  });

  group("the band's stripe", () {
    test('is one segment per tap of the step, however many that is', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 33),
          dhikrItem(1002, position: 2, count: 100),
          surahItem(112, position: 3, ayahCount: 4, count: 3),
        ]),
      );
      expect(player.stepTaps, 33, reason: 'a tasbih is a tap a segment');

      player.skipForward();
      expect(
        player.stepTaps,
        100,
        reason:
            'uncapped: the wird stripe stops at thirty-three, this one is '
            'feedback for the tap that just landed and has to move on every '
            'one of them',
      );

      player.skipForward();
      expect(
        player.stepTaps,
        12,
        reason: 'four ayahs over three rounds is twelve taps',
      );
    });

    test('moves on every one of a hundred taps, and none of them twice', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          dhikrItem(1001, position: 1, count: 100),
          dhikrItem(1002, position: 2, count: 1),
        ]),
      );

      // The number the band hands the stripe, tap by tap. A fraction would
      // stall here: 29 / 100 * 100 is 28.999999999999996, and so are two more
      // of the hundred.
      for (int tap = 1; tap < 100; tap++) {
        player.increment();
        expect(
          player.stepTapsDone,
          tap,
          reason: 'tap $tap of a hundred left the stripe where it was',
        );
      }

      // The hundredth finishes the step, and the stripe belongs to the next
      // one: empty again, because that step has had no taps.
      player.increment();
      expect(player.stepIndex, 1);
      expect(player.stepTapsDone, 0);
      expect(player.stepTaps, 1);
    });

    test('lights a segment on every tap, ayahs included', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 3),
        ]),
      );

      expect(player.stepProgress, 0);

      // The numeral in the band still says three; the stripe is what moves.
      player.increment();
      expect(player.remaining, 3);
      expect(player.stepProgress, closeTo(1 / 12, 0.0001));

      player.increment();
      player.increment();
      player.increment();
      // A reading done: the numeral drops and the stripe is a third along.
      expect(player.remaining, 2);
      expect(player.stepProgress, closeTo(1 / 3, 0.0001));
    });

    test('is solid on the finished step, and never past full', () {
      final WirdPlayer player = playerFor(
        collectionOf(<CollectionEntry>[
          surahItem(112, position: 1, ayahCount: 4, count: 1),
        ]),
      );

      for (int tap = 0; tap < 4; tap++) {
        player.increment();
      }
      expect(player.finished, isTrue);
      // The finished step holds its count at the target with the unit index
      // where the last tap left it, which is one tap past the end of a stripe
      // that did not clamp.
      expect(player.stepTapsDone, player.stepTaps);
      expect(player.stepProgress, 1);
    });
  });
}

/// A [ResolvedCollection] built in Dart, the way `playback_steps_test` does:
/// `steps` is derived purely from `entries`, so counting can be exercised
/// without a database behind it.
ResolvedCollection collectionOf(
  List<CollectionEntry> entries, {
  CollectionId id = const BuiltinCollectionId(1),
}) {
  return ResolvedCollection(
    collection: CollectionSummary(id: id, name: 'PLACEHOLDER', sortOrder: 1),
    entries: entries,
  );
}

DhikrItem dhikrItem(
  int id, {
  required int position,
  int count = 1,
  String? note,
}) {
  return DhikrItem(
    entryId: 'entry-$id-$position',
    position: position,
    count: count,
    note: note,
    dhikr: Dhikr(
      ref: ContentRef.dhikr(id),
      textArabic: 'PLACEHOLDER dhikr $id arabic',
      translation: 'PLACEHOLDER dhikr $id translation',
      defaultCount: count,
    ),
  );
}

/// A surah item, whose unit is one ayah: [ayahCount] taps to one repetition.
SurahItem surahItem(
  int number, {
  required int position,
  required int ayahCount,
  int count = 1,
}) {
  return SurahItem(
    entryId: 'entry-surah-$number-$position',
    position: position,
    count: count,
    surah: Surah(
      number: number,
      nameArabic: 'PLACEHOLDER surah $number arabic',
      nameTransliterated: 'PLACEHOLDER surah $number transliterated',
      nameEnglish: 'PLACEHOLDER surah $number english',
      revelationPlace: RevelationPlace.makkah,
      ayahCount: ayahCount,
      hasBismillah: true,
    ),
  );
}

/// [PlayerHaptics] with the two effects counted instead of sent, and a clock
/// that does not move — so a test that means to check the throttle has to say
/// so, and every other test is unaffected by how fast it runs.
class RecordedHaptics {
  RecordedHaptics() {
    haptics = PlayerHaptics(
      click: () => clicks++,
      knock: () => knocks++,
      // Every effect at the same instant would be thrown away by the throttle,
      // so the clock steps a second on each read.
      clock: () => DateTime(2026).add(Duration(seconds: _reads++)),
    );
  }

  late final PlayerHaptics haptics;
  int clicks = 0;
  int knocks = 0;
  int _reads = 0;
}

/// A [UserRepository] that forwards everything and counts the writes.
///
/// Counting them is the point: "not on every tap" is a claim about how many
/// times the database was touched, and it cannot be checked by looking at what
/// ended up in it.
class CountingUserRepository implements UserRepository {
  CountingUserRepository(this._inner);

  final UserRepository _inner;

  int saves = 0;
  int clears = 0;
  int completions = 0;

  @override
  Future<void> saveProgress(WirdProgress progress) {
    saves++;
    return _inner.saveProgress(progress);
  }

  @override
  Future<void> clearProgress(CollectionId id) {
    clears++;
    return _inner.clearProgress(id);
  }

  @override
  Future<void> logCompletion(CollectionId id, DateTime at) {
    completions++;
    return _inner.logCompletion(id, at);
  }

  @override
  Future<WirdProgress?> progress(CollectionId id) => _inner.progress(id);

  @override
  Future<bool> isCompletedToday(CollectionId id) => _inner.isCompletedToday(id);

  @override
  Future<List<String>> completionDates({DateTime? from, DateTime? to}) =>
      _inner.completionDates(from: from, to: to);

  @override
  Future<List<String>> completionDatesFor(
    CollectionId id, {
    DateTime? from,
    DateTime? to,
  }) => _inner.completionDatesFor(id, from: from, to: to);

  @override
  Future<Set<CollectionId>> completedCollections() =>
      _inner.completedCollections();

  @override
  Future<int> currentStreak() => _inner.currentStreak();

  @override
  Future<int> currentStreakFor(CollectionId id) => _inner.currentStreakFor(id);

  @override
  Future<List<Commitment>> commitments() => _inner.commitments();

  @override
  Future<void> commit(
    CollectionId id,
    DailySection section, {
    Weekdays days = Weekdays.everyDay,
    ReminderTime? reminder,
  }) => _inner.commit(id, section, days: days, reminder: reminder);

  @override
  Future<void> uncommit(CollectionId id) => _inner.uncommit(id);

  @override
  Future<ReadingPosition?> lastPosition() => _inner.lastPosition();

  @override
  Future<void> saveLastPosition(ReadingPosition position) =>
      _inner.saveLastPosition(position);

  @override
  Future<String?> setting(String key) => _inner.setting(key);

  @override
  Future<void> setSetting(String key, String value) =>
      _inner.setSetting(key, value);
}
