/// Renders every screen to PNGs, with the real fonts loaded.
///
/// Not a test, and not run by `flutter test` — that only picks up
/// `*_test.dart`. Run it by name when there is no device to hand:
///
/// ```bash
/// flutter test test/render_samples.dart   # -> build/render/*.png
/// ```
///
/// It is not a substitute for looking at a phone. What it is good for is the
/// class of problem that is obvious in a picture and invisible in a widget
/// test: text laid out in the wrong place, a line height that collides, a
/// missing glyph. Both of those have already turned up here — right-to-left
/// text parked against the left margin, and Amiri Quran's tofu where the
/// Uthmani text uses U+065E.
///
/// The fallback caveat matters when reading the output: nothing is loaded here
/// but the three bundled families, so a character none of them has renders as
/// an empty box. On a real device Skia would fall back to a system Arabic face
/// for it instead, which is harder to spot and no more correct.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/content_database.dart';
import 'package:wirdi/data/user_database.dart';
import 'package:wirdi/data/wirdi_data.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/providers/data_providers.dart';
import 'package:wirdi/providers/settings.dart';
import 'package:wirdi/routes.dart';
import 'package:wirdi/theme/theme.dart';
import 'package:wirdi/widgets/bottom_nav.dart';
import 'package:wirdi/widgets/tracker_scope_picker.dart';
import 'package:wirdi/wirdi_app.dart';

/// Where the PNGs go. Under build/, which is gitignored.
const String outputDirectory = 'build/render';

Future<void> loadFont(String family, List<String> paths) async {
  final FontLoader loader = FontLoader(family);
  for (final String path in paths) {
    loader.addFont(
      File(path).readAsBytes().then(
        (List<int> b) => ByteData.view(Uint8List.fromList(b).buffer),
      ),
    );
  }
  await loader.load();
}

/// Loads a font the build bundled, by its asset key.
Future<void> loadBundledFont(String family, String key) async {
  final FontLoader loader = FontLoader(family);
  loader.addFont(rootBundle.load(key));
  await loader.load();
}

const Key shotKey = Key('shot');

/// Pumps a fixed run of frames rather than settling.
///
/// `pumpAndSettle` waits for the tree to stop scheduling frames, and a
/// [CircularProgressIndicator] never stops — so on any screen that shows one
/// while its data loads, settling hangs until the ten-minute timeout. Half a
/// second of frames covers a route transition and a local database read.
Future<void> settle(WidgetTester tester) async {
  for (int frame = 0; frame < 32; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> shoot(WidgetTester tester, String name) async {
  final RenderRepaintBoundary boundary = tester
      .renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
  // Both the rasterisation and the encode have to happen inside runAsync;
  // toByteData never completes on the fake async zone.
  await tester.binding.runAsync<void>(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 2);
    final ByteData png = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!;
    final File out = File('$outputDirectory/$name.png');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(png.buffer.asUint8List(), flush: true);
    image.dispose();
  });
}

WirdiData? _shared;

class _Wrapped extends StatelessWidget {
  const _Wrapped();

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: <Override>[wirdiDataProvider.overrideWithValue(_shared!)],
    child: const WirdiApp(),
  );
}

void main() {
  late WirdiData data;

  setUpAll(() async {
    await loadFont('Amiri Quran', <String>[
      'assets/fonts/AmiriQuran-Regular.ttf',
    ]);
    await loadFont('Noto Naskh Arabic', <String>[
      'assets/fonts/NotoNaskhArabic-Regular.ttf',
      'assets/fonts/NotoNaskhArabic-Bold.ttf',
    ]);
    await loadFont('Inter', <String>[
      'assets/fonts/Inter-Regular.ttf',
      'assets/fonts/Inter-Medium.ttf',
    ]);
    // Out of the built bundle rather than off disk: it comes from the SDK, not
    // from this repository, and `uses-material-design: true` is what puts it
    // there. Loading it here is also how a missing-glyph icon shows up in the
    // PNGs, which is where this was caught — a widget test finds an Icon by
    // its IconData whether or not a font can draw it.
    await loadBundledFont('MaterialIcons', 'fonts/MaterialIcons-Regular.otf');
  });

  setUp(() {
    data = WirdiData(
      content: ContentDatabase.openReadOnly(File('content/build/content.db')),
      user: UserDatabase.memory(),
    );
    _shared = data;
  });
  tearDown(() => data.close());

  /// Pumps the whole app and shoots each screen.
  testWidgets('renders every screen', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 880);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // What the home screen is for: a day with something committed to it. The
    // three built-ins the content build ships, in the parts of the day they
    // belong to, plus one collection of the user's own — which has no Arabic
    // name, so the row covers a tile with one beside a tile without.
    final CollectionId nawawi = const BuiltinCollectionId(2);
    final CollectionId morning = const BuiltinCollectionId(3);
    final CollectionId evening = const BuiltinCollectionId(4);
    final UserCollectionId kursi = await data.collectionRepository.create(
      'Ayat al-Kursi, three times',
    );
    await data.collectionRepository.addItem(
      kursi,
      ContentRef.ayahAt(2, 255),
      count: 3,
    );

    await data.userRepository.commit(kursi, DailySection.today);
    await data.userRepository.commit(nawawi, DailySection.today);
    await data.userRepository.commit(morning, DailySection.morning);
    await data.userRepository.commit(evening, DailySection.evening);
    // Al-Kahf on a Friday: on the screen one day in seven, and absent from it
    // the other six. Which of the two these shots catch depends on the day
    // they are taken, which is the point.
    final UserCollectionId kahf = await data.collectionRepository.create(
      'Surah al-Kahf',
    );
    await data.collectionRepository.addItem(kahf, const ContentRef.surah(18));
    await data.userRepository.commit(
      kahf,
      DailySection.today,
      days: Weekdays.of(<int>[DateTime.friday]),
    );

    // One finished, one part-way, the rest untouched: the three states a tile
    // has, on one screen.
    await data.userRepository.logCompletion(kursi, DateTime.now());

    // Enough history for the tracker to have a shape. Ten weeks of most days
    // for the app-wide view, with gaps, so the chart is a line that moves
    // rather than a flat one — a picture of a chart with no variation in it
    // proves only that it drew something. Every third day is skipped, and one
    // fortnight is missed outright.
    final DateTime today = DateTime.now();
    for (int back = 1; back < 70; back++) {
      if (back % 3 == 0) continue;
      if (back >= 28 && back < 42) continue;
      await data.userRepository.logCompletion(
        nawawi,
        today.subtract(Duration(days: back)),
      );
    }
    // And the Friday wird kept on its own days, which is what the tracker's
    // per-collection scope is for: under a calendar-day run this reads as one,
    // and it should read as ten.
    for (int week = 0; week < 10; week++) {
      final DateTime friday = today.subtract(
        Duration(days: (today.weekday - DateTime.friday + 7) % 7 + week * 7),
      );
      await data.userRepository.logCompletion(kahf, friday);
    }
    final ResolvedCollection resolvedMorning = await data.collectionRepository
        .resolve(morning);
    await data.userRepository.saveProgress(
      WirdProgress.atStep(
        collectionId: morning,
        step: resolvedMorning.steps[2],
        currentCount: 40,
      ),
    );

    await tester.pumpWidget(
      const RepaintBoundary(key: shotKey, child: _Wrapped()),
    );
    await settle(tester);
    await shoot(tester, '01-home');

    /// Taps a tab of the shell and shoots it.
    Future<void> openTab(WirdiTab tab, String name) async {
      await tester.tap(find.text(tab.label));
      await settle(tester);
      await shoot(tester, name);
    }

    // The tiles; then the premade collections, with Dala'il al-Khayrat as one
    // row; then its page of parts, and one part's own page, which is where the
    // actions are; then the user's own collections.
    await openTab(WirdiTab.collections, '01b-collections');

    // The khatam: before one, its page, and the reader in its ordinary state,
    // past the goal, and on an ayah of sajdah.
    await tester.tap(find.text('Khatam'));
    await settle(tester);
    await shoot(tester, '01c-khatam-start');
    await tester.tap(find.text('Add to Home'));
    await settle(tester);
    Future<void> readTo(int from, int to) async {
      final Khatam khatam = (await data.khatamRepository.active())!;
      await data.khatamRepository.savePlace(
        khatam.id,
        ayahsRead: to,
        day: KhatamDay(
          dateKey: dateKey(DateTime.now()),
          from: from,
          to: to,
          goal: khatam.dailyGoal,
        ),
        finished: false,
      );
    }

    for (final (int from, int to, String name) in <(int, int, String)>[
      (160, 169, '01c-khatam-reading'),
      (160, 189, '01c-khatam-past-goal'),
      (1150, 1159, '01c-khatam-sajdah'),
      (0, 147, '01c-khatam-juz'),
    ]) {
      await readTo(from, to);
      await tester.tap(
        find.textContaining(RegExp('^(Start|Continue) reading')),
      );
      await settle(tester);
      if (name.endsWith('juz')) {
        await tester.tap(find.bySemanticsLabel(RegExp('^Next ayah')));
        await settle(tester);
      }
      await shoot(tester, name);
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
    }
    await shoot(tester, '01c-khatam-page');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await shoot(tester, '01c-khatam-tile');

    // Home with it on, part-way and past the goal; the tracker's view of it,
    // over a week with one short day; and the end.
    final Khatam running = (await data.khatamRepository.active())!;
    int at = 0;
    for (final (int back, int read) in <(int, int)>[
      (6, 24), (5, 20), (4, 20), (3, 31), (2, 12), (1, 25), (0, 9), //
    ]) {
      await data.khatamRepository.savePlace(
        running.id,
        ayahsRead: at + read,
        day: KhatamDay(
          dateKey: dateKeyDaysBefore(DateTime.now(), back),
          from: at,
          to: at + read,
          goal: 20,
        ),
        finished: false,
      );
      at += read;
    }
    Future<void> backHome() async {
      // Through the reader and out: the way the count gets refreshed.
      await tester.tap(find.textContaining('Continue at'));
      await settle(tester);
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
    }

    await tester.tap(find.text(WirdiTab.home.label));
    await settle(tester);
    await backHome();
    await shoot(tester, '01d-home-khatam');
    await tester.tap(find.text(WirdiTab.tracker.label));
    await settle(tester);
    await tester.tap(find.text('Everything'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Khatam'));
    await settle(tester);
    await shoot(tester, '01d-tracker-khatam');
    await tester.tap(find.text('Khatam').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Everything'));
    await settle(tester);
    await readTo(at - 9, at + 20);
    await tester.tap(find.text(WirdiTab.home.label));
    await settle(tester);
    await backHome();
    await shoot(tester, '01d-home-khatam-done');
    await readTo(6200, 6235);
    await tester.tap(find.textContaining('Continue at'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Next ayah')));
    await settle(tester);
    await shoot(tester, '01d-khatam-finished');
    await tester.tap(find.text('Close'));
    await settle(tester);
    await tester.tap(find.text(WirdiTab.collections.label));
    await settle(tester);
    await tester.tap(find.text('Premade collections'));
    await settle(tester);
    await shoot(tester, '01b0-premade');
    await tester.scrollUntilVisible(
      find.text("Dala'il al-Khayrat"),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester);
    await shoot(tester, '01b0-premade-series');
    await tester.tap(find.text("Dala'il al-Khayrat"));
    await settle(tester);
    await shoot(tester, '01b0-series-page');
    await tester.tap(find.text('Part 2 (Tuesday)'));
    await settle(tester);
    await shoot(tester, '01b1-collection-page');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await tester.tap(find.text('Your collections'));
    await settle(tester);
    await shoot(tester, '01b1b-yours');

    // The sheet that decides all of the above, in both of its states: every
    // day, which is the default and what most commitments are, and a single
    // day, which is what the picker exists for. Reached from each
    // collection's page, where Change sits beside what it changes.
    Future<void> shootSheet(String collection, String name) async {
      await tester.tap(find.text(collection));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Change'));
      await settle(tester);
      await shoot(tester, name);
      Navigator.of(tester.element(find.byType(SegmentedButton<int>))).pop();
      await settle(tester);
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
    }

    await shootSheet(
      'Ayat al-Kursi, three times',
      '01b2-commit-sheet-every-day',
    );
    await shootSheet('Surah al-Kahf', '01b3-commit-sheet-one-day');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await openTab(WirdiTab.tasbih, '01c-tasbih');

    // The goal: the sheet it is chosen from, the ring part way, the tap that
    // reaches it caught at the top of its swell and then settled, and the
    // count carried on past it into the next round.
    Future<void> countTasbih(int taps) async {
      for (int tap = 0; tap < taps; tap++) {
        await tester.tap(find.text('Tap anywhere to count'));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await tester.tap(find.widgetWithIcon(OutlinedButton, Icons.flag_outlined));
    await settle(tester);
    await shoot(tester, '01c2-tasbih-goal-sheet');
    await tester.tap(find.widgetWithText(ListTile, '33'));
    await settle(tester);
    await countTasbih(12);
    await settle(tester);
    await shoot(tester, '01c3-tasbih-goal-part-way');
    await countTasbih(21);
    // The peak is three tenths of the way through the completion beat.
    await tester.pump(const Duration(milliseconds: 150));
    await shoot(tester, '01c4-tasbih-goal-swell');
    await settle(tester);
    await shoot(tester, '01c5-tasbih-goal-reached');
    await countTasbih(7);
    await settle(tester);
    await shoot(tester, '01c6-tasbih-past-goal');

    // The tracker is a scrolling screen rather than one panel, so it gets a
    // taller viewport: the point of these shots is the whole screen at once,
    // and a picture cut off above the weekday bars would hide exactly the kind
    // of layout fault they exist to catch.
    tester.view.physicalSize = const Size(400, 1600);
    await tester.tap(find.text(WirdiTab.tracker.label));
    await settle(tester);
    await shoot(tester, '01d-tracker');

    // And the per-collection scope, which is reckoned against the days that
    // collection comes round on rather than against every day.
    await tester.tap(find.byType(TrackerScopePicker));
    await settle(tester);
    await tester.tap(find.text('Surah al-Kahf'));
    await settle(tester);
    await shoot(tester, '01d2-tracker-collection');

    tester.view.physicalSize = const Size(400, 880);
    await openTab(WirdiTab.home, '01e-home-again');

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(WirdiApp)),
    );
    final SettingsController settings = container.read(
      settingsProvider.notifier,
    );

    // The tasbih past its goal in dark, where the beads are brick on dark
    // stone. Shot here, while the shell is still the top route.
    await settings.setThemeMode(ThemeMode.dark);
    await openTab(WirdiTab.tasbih, '01e2-tasbih-goal-dark');
    await settings.setThemeMode(ThemeMode.light);
    await tester.tap(find.text(WirdiTab.home.label));
    await settle(tester);

    NavigatorState navigator() =>
        tester.state<NavigatorState>(find.byType(Navigator));

    /// Pushes a route, shoots it, and comes back.
    ///
    /// Not awaited: pushNamed completes when the route is *popped*, so
    /// awaiting it here would wait for the pop two lines down.
    Future<void> openRoute(
      String route,
      String name, {
      Object? arguments,
      Future<void> Function()? before,
    }) async {
      final NavigatorState nav = navigator();
      unawaited(nav.pushNamed<void>(route, arguments: arguments));
      await settle(tester);
      if (before != null) await before();
      await shoot(tester, name);
      nav.pop();
      await settle(tester);
    }

    /// Opens the player where the wird was left off, so a shot can show a step
    /// other than the first without counting all the way to it.
    Future<void> openPlayer(
      CollectionId id,
      String name, {
      int stepIndex = 0,
      int taps = 0,
    }) async {
      final ResolvedCollection resolved = await data.collectionRepository
          .resolve(id);
      if (stepIndex > 0) {
        await data.userRepository.saveProgress(
          WirdProgress.atStep(
            collectionId: id,
            step: resolved.steps[stepIndex],
            currentCount: 0,
          ),
        );
      } else {
        await data.userRepository.clearProgress(id);
      }

      await openRoute(
        Routes.player,
        name,
        arguments: PlayerArguments(collectionId: id),
        before: () async {
          for (int tap = 0; tap < taps; tap++) {
            // Anywhere in the content area counts; the reference line above
            // the text is inside it and is always on screen.
            await tester.tap(find.byType(SingleChildScrollView));
            await tester.pump();
          }
          // Nothing on the counting path animates, so this settles no
          // motion: it is for the reads a tap can start — the run of days
          // behind a finished wird — which would otherwise be shot before
          // they land.
          if (taps > 0) await settle(tester);
          // The end of a wird is the exception. The finished step arrives
          // over two beats, and a still of it wants the whole of it — the
          // filmstrip below is where the arrival itself is looked at.
          await tester.pump(
            const WirdiMotion.standardTiming().completionReveal,
          );
        },
      );
      await data.userRepository.clearProgress(id);
    }

    // What a row's contents button opens: the wird as a list, with its
    // description above it and one of its repeat blocks drawn as a group.
    await openRoute(
      Routes.collectionContents,
      '01f-contents-morning',
      arguments: const CollectionContentsArguments(
        collectionId: BuiltinCollectionId(3),
      ),
    );

    /// Opens the contents of [id], taps the row [row] of them, and shoots the
    /// sheet that comes up.
    Future<void> openItemSheet(CollectionId id, int row, String name) async {
      await openRoute(
        Routes.collectionContents,
        name,
        arguments: CollectionContentsArguments(collectionId: id),
        before: () async {
          await tester.tap(find.byType(InkWell).at(row));
          await settle(tester);
        },
      );
    }

    // The three kinds of item, each in full: a dhikr with its translation, an
    // ayah, and a whole surah with its verses expanded on the way in.
    await openItemSheet(morning, 0, '01g-item-sheet-dhikr');
    await openItemSheet(morning, 4, '01h-item-sheet-surah');

    // Al-Baqarah in the sheet: 286 verses, expanded on the way in because a
    // SurahItem resolves to metadata only. The shot is here for the timing as
    // much as the look — a Column of 286 AyahBlocks would lay every one of
    // them out before the sheet appeared, and this run would hang rather than
    // fail.
    final UserCollectionId longest = await data.collectionRepository.create(
      'The long one',
    );
    await data.collectionRepository.addItem(longest, const ContentRef.surah(2));
    await openItemSheet(longest, 0, '01h2-item-sheet-al-baqarah');

    // A repeat block on the contents screen: the bordered group the editor
    // draws, read-only, with each item inside it still its own way in.
    final UserCollectionId grouped = await data.collectionRepository.create(
      'The three quls, three times',
      description: 'Said after fajr and after maghrib.',
    );
    for (final int surah in <int>[112, 113, 114]) {
      await data.collectionRepository.addItem(grouped, ContentRef.surah(surah));
    }
    // Dhikr 1 deliberately: the build numbers adhkar from 1001, so this row
    // resolves to nothing and the screen has to say so. It is the state a user
    // collection lands in when a content update drops a dhikr it was using, and
    // this screen is the only place in the app that can report it.
    await data.collectionRepository.addItem(grouped, const ContentRef.dhikr(1));
    final ResolvedCollection quls = await data.collectionRepository.resolve(
      grouped,
    );
    await data.collectionRepository.setRepeatGroup(grouped, <String>[
      for (final CollectionEntry e in quls.entries.take(3))
        (e as CollectionItemEntry).entryId,
    ], 3);
    await openRoute(
      Routes.collectionContents,
      '01h3-contents-repeat-block',
      arguments: CollectionContentsArguments(collectionId: grouped),
    );

    // The two dhikr pickers, and the banding that keeps four hundred rows of
    // Arabic from running together.
    await openRoute(Routes.pickDhikr, '01i-pick-dhikr');
    await openRoute(
      Routes.pickDhikr,
      '01j-pick-dhikr-searched',
      before: () async {
        await tester.enterText(find.byType(TextField), 'forgive');
        await settle(tester);
      },
    );
    await openRoute(Routes.pickFromCollection, '01k-pick-from-collection');
    await openRoute(Routes.pickSurah, '01l-pick-surah');

    // The wird the content build ships: 39 adhkar, three of them said three
    // times over.
    const CollectionId wird = BuiltinCollectionId(2);
    await openPlayer(wird, '02-player-dhikr');

    // The morning and evening adhkar, where the Arabic authored for them is
    // actually set: the first dhikr of each, and a surah step from inside the
    // morning collection.
    await openPlayer(morning, '02a-morning-adhkar');
    await openPlayer(morning, '02b-morning-surah', stepIndex: 5);
    await openPlayer(evening, '02c-evening-adhkar', stepIndex: 11);
    // A step said seven times with three of them counted, so both stripes
    // have something to show: the wird's under the app bar, and the step's
    // along the top edge of the band, three segments of seven lit.
    await openPlayer(wird, '03-player-counting', stepIndex: 46, taps: 3);
    // The morning adhkar's tasbih of a hundred, thirty taps in. The band's
    // stripe is cut into a hundred, which is where a cap on the segment count
    // showed as a bar that moved every third tap; this is the picture that
    // says whether a segment that thin still reads as a bar filling.
    await openPlayer(
      morning,
      '03b-player-counting-hundred',
      stepIndex: 2,
      taps: 30,
    );

    // The same wird's other two kinds of step: an ayah said seven times, and a
    // surah said three times over.
    await openPlayer(wird, '04-player-ayah', stepIndex: 40, taps: 2);
    await openPlayer(wird, '05-player-surah', stepIndex: 23);
    // The end of a wird: the finished step, in the shape of every step before
    // it. Al-Kursi is one step said three times, so three taps is the whole of
    // it.
    await openPlayer(kursi, '05b-player-complete', taps: 3);

    /// The two moments at the end of a wird, frame by frame.
    ///
    /// The one thing in the app a still cannot show, and the reason this file
    /// exists at all: the finished step arriving in three fades, and the
    /// screen coming apart course by course on the way out. Read the numbered
    /// shots in order — they are a quarter of a beat apart on the way in and a
    /// fifth of the run apart on the way out.
    Future<void> filmstrip(CollectionId id) async {
      await data.userRepository.clearProgress(id);
      final NavigatorState nav = navigator();
      unawaited(
        nav.pushNamed<void>(
          Routes.player,
          arguments: PlayerArguments(collectionId: id),
        ),
      );
      await settle(tester);
      for (int tap = 0; tap < 3; tap++) {
        await tester.tap(find.byType(SingleChildScrollView));
        await tester.pump();
      }

      // The frame the wird ends on — laid out, and nothing inked in yet — and
      // then every quarter of the reveal.
      await shoot(tester, '05c-reveal-0');
      for (int frame = 1; frame <= 4; frame++) {
        await tester.pump(const Duration(milliseconds: 250));
        await shoot(tester, '05c-reveal-$frame');
      }

      // The run of days lands on a read behind the completion, so it is a
      // beat late whatever the reveal does.
      await settle(tester);

      // The way out. Six frames across three quarters of a second, which is
      // the whole of it: the last one is the bare surface the pop leaves on.
      await tester.tap(find.byType(SingleChildScrollView));
      await tester.pump();
      for (int frame = 1; frame <= 6; frame++) {
        await tester.pump(const Duration(milliseconds: 120));
        await shoot(tester, '05d-dismantle-$frame');
      }
      await settle(tester);
      await data.userRepository.clearProgress(id);
    }

    await filmstrip(kursi);

    await settings.setThemeMode(ThemeMode.dark);
    await settle(tester);
    // Dark is designed on its own terms rather than inverted, and the home
    // screen is where most of its surfaces are visible at once.
    await shoot(tester, '06a-home-dark');
    await openPlayer(wird, '06-player-dark', stepIndex: 10, taps: 2);
    // The banding in dark, where the brick wash is at half the strength it
    // carries in light and most worth looking at.
    await openRoute(Routes.pickDhikr, '06b-pick-dhikr-dark');
    await openRoute(
      Routes.collectionContents,
      '06c-contents-dark',
      arguments: const CollectionContentsArguments(
        collectionId: BuiltinCollectionId(3),
      ),
    );
    await settings.setThemeMode(ThemeMode.light);
    await settle(tester);

    // The mushaf, a tap from home.
    await openRoute(Routes.surahList, '07-surah-list');

    Future<void> openSurah(int number, String name) async {
      final NavigatorState nav = navigator();
      unawaited(
        nav.pushNamed<void>(
          Routes.reading,
          arguments: ReadingArguments(surahNumber: number),
        ),
      );
      await settle(tester);
      await shoot(tester, name);
      nav.pop();
      await settle(tester);
    }

    // Al-Fatiha: the basmala is verse 1, numbered like any other.
    await openSurah(1, '08-reading-al-fatiha');
    // Al-Baqarah: the basmala is a heading, and the surah is the long one.
    await openSurah(2, '09-reading-al-baqarah');
    // At-Tawbah: no basmala at all.
    await openSurah(9, '10-reading-at-tawbah');
    // A sajdah mark.
    await openSurah(32, '11-reading-as-sajdah');

    // The reading view at the largest Arabic size the slider offers.
    await settings.setArabicScale(40 / WirdiTypography.quranVerseSize);
    await settle(tester);
    await openSurah(2, '12-reading-arabic-40');
    await settings.setArabicScale(1);

    // Arabic alone.
    await settings.setShowTranslation(false);
    await settle(tester);
    await openSurah(2, '13-reading-no-translation');
    await settings.setShowTranslation(true);

    // Dark.
    await settings.setThemeMode(ThemeMode.dark);
    await settle(tester);
    await openSurah(2, '14-reading-dark');
    await settings.setThemeMode(ThemeMode.light);
    await settle(tester);

    // About is a sheet off the bottom of Settings now, so it is shot from
    // there rather than pushed: the button is the only way in.
    await openRoute(
      Routes.settings,
      '15-settings',
      before: () async {
        await tester.scrollUntilVisible(find.text('About Wirdi'), 200);
        await settle(tester);
      },
    );
    await openRoute(
      Routes.settings,
      '16-about',
      before: () async {
        await tester.scrollUntilVisible(find.text('About Wirdi'), 200);
        await settle(tester);
        await tester.tap(find.text('About Wirdi'));
        await settle(tester);
      },
    );
    await openRoute(Routes.dev, '17-dev-screen');
  });
}
