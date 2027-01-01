/// Renders the phone screenshots for the Google Play listing.
///
/// Not a test, and not run by `flutter test` — that only picks up
/// `*_test.dart`. Run it by name, with the real content database built:
///
/// ```bash
/// python3 content/scripts/build_content.py
/// tool/sync_content_asset.sh
/// flutter test test/render_store_screenshots.dart   # -> assets/store/*.png
/// ```
///
/// Each image is a post: a headline, one line under it, and the real app on a
/// phone below them. The screens are the app itself, pumped with the real
/// fonts and the real content database the way `render_samples.dart` pumps
/// them, over a user database seeded here with a few weeks of somebody
/// keeping their adhkar — so what a post shows is what the app draws, not a
/// mock-up of it. The posts are composed in Flutter too, in the app's own
/// palette and type, so the whole set comes from one command and nothing but
/// the SDK.
///
/// Every post comes in two shapes, from the same captures and the same words:
///
///   * `assets/store/*.png` — 1080 × 1920, 9:16, the caption over the phone.
///     What Play wants for a screenshot to be eligible for its featured
///     placements, and what goes up to Play Console.
///   * `assets/store/landscape/*.png` — 1920 × 1080, 16:9, the caption beside
///     the phone. For the website, not for Play.
///
/// Both are saved as 24-bit PNG with no alpha channel, which is what Play
/// accepts. The app is shown on one fixed day, [shownOn], so a rerun gives the
/// same pictures whenever it is run.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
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
import 'package:wirdi/providers/streak.dart';
import 'package:wirdi/routes.dart';
import 'package:wirdi/theme/theme.dart';
import 'package:wirdi/widgets/bottom_nav.dart';
import 'package:wirdi/wirdi_app.dart';

/// The day, and the time on the status bar, the app is shown on.
///
/// A Friday, when al-Kahf is due, and far enough into its month for the
/// tracker's calendar to have something in it.
final DateTime shownOn = DateTime(2027, 1, 22, 5, 48);

/// The phone the app is drawn on, in logical pixels.
///
/// A width most Android phones are within a few dp of, and a height a little
/// short of a current phone's, so that the whole screen — bar to bar — fits
/// under the headline at a size that can still be read in Play's carousel.
const Size screenSize = Size(400, 780);

/// What the status bar takes off the top of [screenSize], which the app pads
/// its app bars by and [_StatusBar] is drawn into.
const double statusBarHeight = 24;

/// The device pixel ratio the app is laid out at. Each [_Format] rasterises
/// the screen again at its own [_Format.screenScale], so this decides nothing
/// about the pixels that end up in a post.
const double layoutScale = 1.8;

/// A shape of post: its size, where it is written, and every length in it.
///
/// Posts are drawn at a device pixel ratio of one, so each of these is a
/// pixel.
final class _Format {
  const _Format({
    required this.directory,
    required this.size,
    required this.screenScale,
    required this.bezel,
    required this.outerRadius,
    required this.stripeSegment,
    required this.headlineSize,
    required this.lineSize,
  });

  /// 9:16, the caption over the phone: the Play listing.
  static const _Format portrait = _Format(
    // Committed: uploaded to Play Console by hand, like the icon and the
    // feature graphic beside them in `assets/icon/`.
    directory: 'assets/store',
    size: Size(1080, 1920),
    screenScale: 1.8,
    bezel: 14,
    outerRadius: 64,
    stripeSegment: 36,
    headlineSize: 72,
    lineSize: 34,
  );

  /// 16:9, the caption beside the phone: the website.
  ///
  /// The phone is as tall as the post leaves room for, which makes it smaller
  /// than in [portrait]; the bezel and the corners shrink with it, so it is
  /// the same phone further away.
  static const _Format landscape = _Format(
    directory: 'assets/store/landscape',
    size: Size(1920, 1080),
    screenScale: 1.15,
    bezel: 9,
    outerRadius: 41,
    stripeSegment: 40,
    headlineSize: 84,
    lineSize: 36,
  );

  static const List<_Format> all = <_Format>[portrait, landscape];

  final String directory;
  final Size size;

  /// Pixels per logical pixel of the screen as it lands in the post.
  ///
  /// The screen is rasterised at exactly the size it is drawn at — 720 × 1404
  /// in portrait, 460 × 897 in landscape — so the post copies it pixel for
  /// pixel rather than resampling it.
  final double screenScale;

  final double bezel;
  final double outerRadius;
  final double stripeSegment;
  final double headlineSize;
  final double lineSize;

  bool get isLandscape => size.width > size.height;

  Size get screen => screenSize * screenScale;

  Size get phone => Size(screen.width + 2 * bezel, screen.height + 2 * bezel);
}

/// Every post's top edge: the app's rule.
const double stripeHeight = 14;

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

/// A fixed run of frames rather than settling — see `render_samples.dart`: a
/// progress indicator never settles.
Future<void> settle(WidgetTester tester) async {
  for (int frame = 0; frame < 32; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Rasterises whatever is under [shotKey] at [pixelRatio].
Future<ui.Image> capture(WidgetTester tester, double pixelRatio) async {
  final RenderRepaintBoundary boundary = tester
      .renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
  // toImage never completes on the fake async zone.
  return (await tester.binding.runAsync<ui.Image>(
    () => boundary.toImage(pixelRatio: pixelRatio),
  ))!;
}

WirdiData? _shared;

/// The app, with a status bar over the top of it.
///
/// [dark] is the theme the app is in, which the status bar's icons follow the
/// way a phone's do over a light or a dark app bar.
class _Phone extends StatelessWidget {
  const _Phone({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    children: <Widget>[
      ProviderScope(
        overrides: <Override>[
          wirdiDataProvider.overrideWithValue(_shared!),
          clockProvider.overrideWithValue(() => shownOn),
        ],
        child: const WirdiApp(),
      ),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: statusBarHeight,
        child: _StatusBar(dark: dark),
      ),
    ],
  );
}

/// The time, a camera hole and two icons: enough of a status bar to say
/// "phone" without saying anything else.
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = dark
        ? WirdiColorSchemes.dark
        : WirdiColorSchemes.light;
    final Color ink = scheme.onSurface;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  '5:48',
                  style: TextStyle(
                    fontFamily: WirdiFonts.latin,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: ink,
                  ),
                ),
                const Spacer(),
                Icon(Icons.signal_cellular_alt, size: 15, color: ink),
                const SizedBox(width: 4),
                Icon(Icons.battery_full, size: 15, color: ink),
              ],
            ),
            Container(
              width: 11,
              height: 11,
              decoration: const BoxDecoration(
                color: Color(0xFF0E0B09),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One post: what it says, and the screen it says it about, in [format].
class _Post extends StatelessWidget {
  const _Post({
    required this.format,
    required this.screen,
    required this.headline,
    required this.line,
    this.dark = false,
  });

  final _Format format;
  final ui.Image screen;
  final String headline;
  final String line;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = dark
        ? WirdiColorSchemes.dark
        : WirdiColorSchemes.light;
    final Size size = format.size;
    final Size phone = format.phone;

    final Widget words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          headline,
          style: TextStyle(
            fontFamily: WirdiFonts.latin,
            fontWeight: FontWeight.w500,
            fontSize: format.headlineSize,
            height: 1.1,
            letterSpacing: -format.headlineSize / 48,
            color: scheme.onSurface,
          ),
        ),
        SizedBox(height: format.lineSize * 0.6),
        Text(
          line,
          style: TextStyle(
            fontFamily: WirdiFonts.latin,
            fontWeight: FontWeight.w400,
            fontSize: format.lineSize,
            height: 1.35,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    final Widget device = DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0B0907) : scheme.onSurface,
        borderRadius: BorderRadius.circular(format.outerRadius),
        border: dark
            ? Border.all(color: scheme.surfaceBright, width: format.bezel / 7)
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(format.bezel),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            format.outerRadius - format.bezel,
          ),
          child: RawImage(
            image: screen,
            width: format.screen.width,
            height: format.screen.height,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.high,
          ),
        ),
      ),
    );

    return SizedBox.fromSize(
      size: size,
      child: ColoredBox(
        color: scheme.surface,
        child: Stack(
          children: <Widget>[
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: stripeHeight,
              child: CustomPaint(
                painter: _Voussoirs(
                  brick: scheme.primary,
                  stone: scheme.surfaceContainerHigh,
                  segment: format.stripeSegment,
                ),
              ),
            ),
            if (format.isLandscape) ...<Widget>[
              // The caption on the left, centred on the phone; the phone on
              // the right, centred in what the stripe leaves.
              Positioned(
                left: 168,
                width: 940,
                top: stripeHeight,
                bottom: 0,
                child: Align(alignment: Alignment.centerLeft, child: words),
              ),
              Positioned(
                left: size.width - 300 - phone.width,
                top: ((stripeHeight + size.height - phone.height) / 2)
                    .roundToDouble(),
                width: phone.width,
                height: phone.height,
                child: device,
              ),
            ] else ...<Widget>[
              Positioned(top: 96, left: 88, right: 88, child: words),
              Positioned(
                left: (size.width - phone.width) / 2,
                top: size.height - 56 - phone.height,
                width: phone.width,
                height: phone.height,
                child: device,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The app's rule: brick and stone wedges, butted, the way the arches of the
/// Mezquita alternate them — `VoussoirStripe`, at the post's scale.
class _Voussoirs extends CustomPainter {
  const _Voussoirs({
    required this.brick,
    required this.stone,
    required this.segment,
  });

  final Color brick;
  final Color stone;
  final double segment;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint();
    int i = 0;
    for (double x = 0; x < size.width; x += segment, i++) {
      paint.color = i.isEven ? brick : stone;
      canvas.drawRect(Rect.fromLTWH(x, 0, segment, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_Voussoirs old) =>
      old.brick != brick || old.stone != stone || old.segment != segment;
}

/// What a post says about a screen.
///
/// [wideHeadline] is the headline broken for the landscape caption, which is
/// a narrower column in larger type; null where the portrait break serves
/// both. The line under it reads the same in both.
final class _Caption {
  const _Caption(
    this.name,
    this.headline,
    this.line, {
    this.wideHeadline,
    this.dark = false,
  });

  final String name;
  final String headline;
  final String? wideHeadline;
  final String line;
  final bool dark;

  String headlineFor(_Format format) =>
      format.isLandscape ? wideHeadline ?? headline : headline;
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
    await loadBundledFont('MaterialIcons', 'fonts/MaterialIcons-Regular.otf');
  });

  setUp(() {
    data = WirdiData(
      content: ContentDatabase.openReadOnly(File('content/build/content.db')),
      user: UserDatabase.memory(),
      clock: () => shownOn,
    );
    _shared = data;
  });
  tearDown(() => data.close());

  testWidgets('renders the store screenshots', (WidgetTester tester) async {
    // ---- Somebody's practice, a few weeks in. ----------------------------

    const CollectionId nawawi = BuiltinCollectionId(2);
    const CollectionId morning = BuiltinCollectionId(3);
    const CollectionId evening = BuiltinCollectionId(4);
    const CollectionId ratib = BuiltinCollectionId(21);

    final UserCollectionId kahf = await data.collectionRepository.create(
      'Surah al-Kahf',
      description: 'Read on Fridays.',
    );
    await data.collectionRepository.addItem(kahf, const ContentRef.surah(18));

    await data.userRepository.commit(nawawi, DailySection.today);
    await data.userRepository.commit(
      morning,
      DailySection.morning,
      reminder: const ReminderTime(5, 30),
    );
    await data.userRepository.commit(
      evening,
      DailySection.evening,
      reminder: const ReminderTime(17, 15),
    );
    await data.userRepository.commit(ratib, DailySection.evening);
    // On the screen one day in seven, which is the commit sheet's shot.
    await data.userRepository.commit(
      kahf,
      DailySection.today,
      days: Weekdays.of(<int>[DateTime.friday]),
      reminder: const ReminderTime(13, 0),
    );

    // Fourteen weeks of most days, so the tracker's twelve have a shape and
    // the tiles have runs to speak of: the morning adhkar nearly every day,
    // the evening a little less, the longer wirds less again, and one week
    // mostly missed two months back. The run of days the greeting counts
    // ends three weeks ago, on a day nothing was kept.
    final DateTime today = shownOn;
    for (int back = 1; back < 100; back++) {
      final DateTime day = today.subtract(Duration(days: back));
      final bool lapsed = back >= 52 && back < 58;
      final bool broken = back == 23;
      if (broken) continue;
      if (!lapsed || back == 54) {
        if (!const <int>{19, 37, 66, 80}.contains(back)) {
          await data.userRepository.logCompletion(morning, day);
        }
      }
      if (lapsed) continue;
      if (back % 5 != 2) await data.userRepository.logCompletion(evening, day);
      if (back % 7 != 5 && back < 60) {
        await data.userRepository.logCompletion(nawawi, day);
      }
      if (back % 6 == 0) await data.userRepository.logCompletion(ratib, day);
      if (day.weekday == DateTime.friday) {
        await data.userRepository.logCompletion(kahf, day);
      }
    }

    // And a khatam, twelve ayahs into today's twenty and about to read "by the
    // remembrance of Allah hearts are assured" (13:28). Read back from there to
    // Al-Fatihah at a little over twenty a day, missing the same days.
    final MushafIndex mushaf = await data.contentRepository.mushafIndex();
    final int next = mushaf.entries.indexWhere(
      (MushafEntry e) => e.surah == 13 && e.ayah == 28,
    );
    final Khatam khatam = await data.khatamRepository.start(dailyGoal: 20);
    final List<KhatamDay> read = <KhatamDay>[
      KhatamDay(
        dateKey: dateKey(today),
        from: next - 12,
        to: next,
        goal: khatam.dailyGoal,
      ),
    ];
    for (int back = 1; read.last.from > 0; back++) {
      if (back == 23 || (back >= 52 && back < 58)) continue;
      final int to = read.last.from;
      read.add(
        KhatamDay(
          dateKey: dateKey(today.subtract(Duration(days: back))),
          from: math.max(0, to - 20 - back * 7 % 9),
          to: to,
          goal: khatam.dailyGoal,
        ),
      );
    }
    for (final KhatamDay day in read.reversed) {
      await data.khatamRepository.savePlace(
        khatam.id,
        ayahsRead: day.to,
        day: day,
        finished: false,
      );
    }

    // Today: the morning kept, the day's wird done, the evening under way.
    await data.userRepository.logCompletion(morning, today);
    await data.userRepository.logCompletion(nawawi, today);
    final ResolvedCollection resolvedEvening = await data.collectionRepository
        .resolve(evening);
    await data.userRepository.saveProgress(
      WirdProgress.atStep(
        collectionId: evening,
        step: resolvedEvening.steps[2],
        currentCount: 64,
        updatedAt: shownOn,
      ),
    );

    // ---- The screens. -----------------------------------------------------

    tester.view.physicalSize = screenSize * layoutScale;
    tester.view.devicePixelRatio = layoutScale;
    tester.view.padding = const FakeViewPadding(
      top: statusBarHeight * layoutScale,
    );
    tester.view.viewPadding = const FakeViewPadding(
      top: statusBarHeight * layoutScale,
    );
    addTearDown(tester.view.reset);

    // Each screen rasterised once per format, at the size that format draws
    // it: a second rasterisation rather than a resample, so both are sharp.
    final Map<_Format, Map<String, ui.Image>> screens =
        <_Format, Map<String, ui.Image>>{
          for (final _Format format in _Format.all)
            format: <String, ui.Image>{},
        };
    Future<void> keep(String name) async {
      for (final _Format format in _Format.all) {
        screens[format]![name] = await capture(tester, format.screenScale);
      }
    }

    Future<void> pumpPhone({required bool dark}) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: shotKey,
          child: _Phone(dark: dark),
        ),
      );
      await settle(tester);
    }

    await pumpPhone(dark: false);
    await keep('home');

    NavigatorState navigator() =>
        tester.state<NavigatorState>(find.byType(Navigator));

    Future<void> openPlayer(
      CollectionId id, {
      required int stepIndex,
      required int taps,
    }) async {
      final ResolvedCollection resolved = await data.collectionRepository
          .resolve(id);
      await data.userRepository.saveProgress(
        WirdProgress.atStep(
          collectionId: id,
          step: resolved.steps[stepIndex],
          currentCount: 0,
          updatedAt: shownOn,
        ),
      );
      unawaited(
        navigator().pushNamed<void>(
          Routes.player,
          arguments: PlayerArguments(collectionId: id),
        ),
      );
      await settle(tester);
      for (int tap = 0; tap < taps; tap++) {
        await tester.tap(find.byType(SingleChildScrollView));
        await tester.pump(const Duration(milliseconds: 80));
      }
      await settle(tester);
    }

    Future<void> leavePlayer(CollectionId id, WirdProgress? restore) async {
      navigator().pop();
      await settle(tester);
      await data.userRepository.clearProgress(id);
      if (restore != null) await data.userRepository.saveProgress(restore);
    }

    // The morning adhkar's second dhikr, said ten times, six of them counted.
    await openPlayer(morning, stepIndex: 1, taps: 6);
    await keep('player');
    await leavePlayer(morning, null);

    await tester.tap(find.text(WirdiTab.collections.label));
    await settle(tester);
    await tester.tap(find.text('Premade collections'));
    await settle(tester);
    await keep('library');

    // Al-Kahf's commitment, which is a single day and carries a reminder.
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await tester.tap(find.text('Your collections'));
    await settle(tester);
    await tester.tap(find.text('Surah al-Kahf'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Change'));
    await settle(tester);
    await keep('commit');
    Navigator.of(tester.element(find.byType(SegmentedButton<int>))).pop();
    await settle(tester);
    // Off the page, and off the list.
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);

    // The tasbih, two-thirds of the way round a goal of thirty-three: the
    // app's own icon.
    await tester.tap(find.text(WirdiTab.tasbih.label));
    await settle(tester);
    await tester.tap(find.widgetWithIcon(OutlinedButton, Icons.flag_outlined));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, '33'));
    await settle(tester);
    for (int tap = 0; tap < 22; tap++) {
      await tester.tap(find.text('Tap anywhere to count'));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await settle(tester);
    await keep('tasbih');

    await tester.tap(find.text(WirdiTab.tracker.label));
    await settle(tester);
    await keep('tracker');

    await tester.tap(find.text(WirdiTab.home.label));
    await settle(tester);

    unawaited(navigator().pushNamed<void>(Routes.khatamReader));
    await settle(tester);
    await keep('khatam');
    navigator().pop();
    await settle(tester);

    // Dark: the evening adhkar's "Allah is sufficient for me", seven times,
    // four counted.
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(WirdiApp)),
    );
    await container
        .read(settingsProvider.notifier)
        .setThemeMode(ThemeMode.dark);
    await pumpPhone(dark: true);
    final WirdProgress? eveningProgress = await data.userRepository.progress(
      evening,
    );
    await openPlayer(evening, stepIndex: 13, taps: 4);
    await keep('dark');
    await leavePlayer(evening, eveningProgress);

    // ---- The posts. -------------------------------------------------------

    // Line breaks are placed by hand: the posts are a fixed size, so where a
    // line falls is known, and a break chosen is better than one that splits
    // "al-Khayrat" at its hyphen or starts a line on a dash.
    const List<_Caption> captions = <_Caption>[
      _Caption(
        'home',
        'Your daily wird,\nwaiting for you',
        'Commit to a collection, and it is on your\n'
            'home screen on the days it is due.',
      ),
      _Caption(
        'player',
        'Tap anywhere to count',
        'One dhikr at a time, in Arabic with\n'
            'transliteration and translation.',
        wideHeadline: 'Tap anywhere\nto count',
      ),
      _Caption(
        'library',
        'The great litanies, built in',
        'al-Nawawi, al-Wird al-Latif, Hizb al-Bahr,\n'
            "Dala'il al-Khayrat and more — or make your own.",
        wideHeadline: 'The great litanies,\nbuilt in',
      ),
      _Caption(
        'commit',
        'On the days you choose',
        'Every day, or al-Kahf on Fridays — with\n'
            'a reminder at the time you pick.',
        wideHeadline: 'On the days\nyou choose',
      ),
      _Caption(
        'khatam',
        'The whole Quran,\nan ayah at a time',
        'Set a daily goal, and your khatam\n'
            'keeps your place to the last surah.',
      ),
      _Caption(
        'tasbih',
        'A tasbih for\neverything else',
        'Set a goal, count the rounds, and come\n'
            'back to the count you left.',
      ),
      _Caption(
        'tracker',
        'See the days you kept',
        'Days in a row, a calendar and the weeks\n'
            'behind you — or turn it off.',
        wideHeadline: 'See the days\nyou kept',
      ),
      _Caption(
        'dark',
        'Private by design',
        'No account, no ads, no internet.\n'
            'Nothing you do leaves your phone.',
        wideHeadline: 'Private\nby design',
        dark: true,
      ),
    ];

    tester.view.devicePixelRatio = 1;
    tester.view.resetPadding();
    tester.view.resetViewPadding();

    for (final _Format format in _Format.all) {
      tester.view.physicalSize = format.size;
      for (int i = 0; i < captions.length; i++) {
        final _Caption caption = captions[i];
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: shotKey,
              child: _Post(
                format: format,
                screen: screens[format]![caption.name]!,
                headline: caption.headlineFor(format),
                line: caption.line,
                dark: caption.dark,
              ),
            ),
          ),
        );
        await tester.pump();
        final ui.Image post = await capture(tester, 1);
        final String number = '${i + 1}'.padLeft(2, '0');
        await tester.binding.runAsync<void>(() async {
          final ByteData rgba = (await post.toByteData())!;
          final File out = File(
            '${format.directory}/$number-${caption.name}.png',
          );
          await out.parent.create(recursive: true);
          await out.writeAsBytes(
            encodeOpaquePng(rgba.buffer.asUint8List(), post.width, post.height),
            flush: true,
          );
        });
        post.dispose();
      }
    }
    for (final Map<String, ui.Image> byName in screens.values) {
      for (final ui.Image screen in byName.values) {
        screen.dispose();
      }
    }
  });
}

/// A 24-bit PNG of [rgba], with the alpha channel dropped.
///
/// Play takes screenshots as JPEG or as PNG without alpha, and Flutter's own
/// encoder always writes the alpha channel. Every pixel here is opaque, so
/// dropping it loses nothing.
Uint8List encodeOpaquePng(Uint8List rgba, int width, int height) {
  final Uint8List raw = Uint8List(height * (1 + width * 3));
  int o = 0;
  for (int y = 0; y < height; y++) {
    raw[o++] = 0; // filter: none
    int i = y * width * 4;
    for (int x = 0; x < width; x++, i += 4) {
      raw[o++] = rgba[i];
      raw[o++] = rgba[i + 1];
      raw[o++] = rgba[i + 2];
    }
  }

  final BytesBuilder png = BytesBuilder(copy: false)
    ..add(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> body) {
    final Uint8List typed = Uint8List.fromList(<int>[
      ...type.codeUnits,
      ...body,
    ]);
    png
      ..add(_uint32(body.length))
      ..add(typed)
      ..add(_uint32(_crc32(typed)));
  }

  chunk('IHDR', <int>[
    ..._uint32(width),
    ..._uint32(height),
    8, // bit depth
    2, // colour type: truecolour, no alpha
    0, // compression
    0, // filter
    0, // interlace
  ]);
  chunk('IDAT', ZLibCodec(level: 9).encode(raw));
  chunk('IEND', const <int>[]);
  return png.takeBytes();
}

Uint8List _uint32(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v);

final Uint32List _crcTable = Uint32List.fromList(<int>[
  for (int n = 0; n < 256; n++)
    () {
      int c = n;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
      }
      return c;
    }(),
]);

int _crc32(List<int> bytes) {
  int c = 0xFFFFFFFF;
  for (final int b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return c ^ 0xFFFFFFFF;
}
