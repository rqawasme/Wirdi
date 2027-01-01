import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/content.dart';
import '../domain/khatam.dart';
import '../player/khatam_reader.dart';
import '../player/player_haptics.dart';
import '../providers/data_providers.dart';
import '../providers/khatam.dart';
import '../providers/reading.dart';
import '../providers/refresh.dart';
import '../providers/reminders.dart';
import '../providers/settings.dart';
import '../providers/streak.dart';
import '../routes.dart';
import '../theme/theme.dart';
import '../widgets/ayah_block.dart';
import '../widgets/failure_screen.dart';
import '../widgets/grouped_number.dart';
import '../widgets/voussoir_stripe.dart';

/// The khatam being read: one ayah, and how far it is to the next of
/// everything.
///
/// The tap is the wird player's — anywhere on the ayah, for the next one — and
/// so is the way back. What is different is that it does not end. Today's goal
/// is a line at the top that turns into a tick when it is reached, and the
/// reading goes on under it without a pause.
class KhatamReaderScreen extends ConsumerStatefulWidget {
  const KhatamReaderScreen({super.key});

  @override
  ConsumerState<KhatamReaderScreen> createState() => _KhatamReaderScreenState();
}

class _KhatamReaderScreenState extends ConsumerState<KhatamReaderScreen> {
  late final ProviderContainer _container;
  late final PlayerHaptics _haptics;
  late final Future<KhatamReader?> _opening;
  late final AppLifecycleListener _lifecycle;

  KhatamReader? _reader;
  late Khatam _khatam;
  bool _goalReached = false;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _haptics = PlayerHaptics(
      enabled: ref.read(settingsProvider).value?.haptics ?? true,
    );
    _opening = _open();
    // Nothing to write on the way out — every tap already has been — but the
    // day may have turned while the app was away.
    _lifecycle = AppLifecycleListener(onResume: () => _reader?.checkDay());
  }

  /// Read from the database rather than from [khatamProvider], which can be a
  /// day old.
  Future<KhatamReader?> _open() async {
    final MushafIndex index = await _container.read(mushafIndexProvider.future);
    final Khatam? khatam = await _container
        .read(khatamRepositoryProvider)
        .active();
    if (khatam == null || !mounted) return null;
    _khatam = khatam;
    final KhatamReader reader = KhatamReader(
      khatam: khatam,
      index: index,
      repository: _container.read(khatamRepositoryProvider),
      haptics: _haptics,
      clock: _container.read(clockProvider),
    );
    _goalReached = reader.day.goalReached;
    reader.addListener(_onMoved);
    return _reader = reader;
  }

  /// Reaching the goal is news outside this screen, and not only once it has
  /// been left: a reminder set for this evening is not wanted any more, and
  /// the app may be closed from here.
  void _onMoved() {
    final KhatamReader reader = _reader!;
    if (reader.day.goalReached == _goalReached && !reader.finished) return;
    _goalReached = reader.day.goalReached;
    unawaited(_refreshOutside());
  }

  /// Brings Home, the tracker and the reminders up to where the reading is.
  Future<void> _refreshOutside() async {
    await _reader?.flush();
    refreshAfterKhatamWrite(_container);
    // Asked for rather than left to be listened to: the shell that listens is
    // underneath this screen, where listening is paused.
    _container.read(reminderSyncProvider.future).ignore();
  }

  /// A new one from the first ayah, with the goal and the reminder this one
  /// had.
  Future<void> _startAgain() async {
    final NavigatorState navigator = Navigator.of(context);
    // The last ayah has to be on disk first, or this khatam is still the one
    // under way and there is nothing to start.
    await _reader!.flush();
    await _container
        .read(khatamRepositoryProvider)
        .start(dailyGoal: _khatam.dailyGoal, reminder: _khatam.reminder);
    await _refreshOutside();
    if (mounted) unawaited(navigator.pushReplacementNamed(Routes.khatamReader));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<WirdiSettings>>(settingsProvider, (
      AsyncValue<WirdiSettings>? previous,
      AsyncValue<WirdiSettings> next,
    ) {
      final bool? enabled = next.value?.haptics;
      if (enabled != null) _haptics.enabled = enabled;
    });

    return FutureBuilder<KhatamReader?>(
      future: _opening,
      builder: (BuildContext context, AsyncSnapshot<KhatamReader?> snapshot) {
        if (snapshot.hasError) {
          return FailureScreen(
            title: 'Could not open your khatam',
            error: snapshot.error!,
            stackTrace: snapshot.stackTrace ?? StackTrace.empty,
          );
        }
        final KhatamReader? reader = snapshot.data;
        if (reader == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Khatam')),
            body: Center(
              child: snapshot.connectionState == ConnectionState.done
                  ? const Text('No khatam under way.')
                  : const CircularProgressIndicator(),
            ),
          );
        }
        return PopScope<Object?>(
          // As it starts to leave rather than once it has: the page behind is
          // on the screen for the whole of the way out.
          onPopInvokedWithResult: (bool didPop, Object? _) {
            if (didPop) unawaited(_refreshOutside());
          },
          child: ListenableBuilder(
            listenable: reader,
            builder: (BuildContext context, Widget? _) =>
                _Reader(reader: reader, onStartAgain: _startAgain),
          ),
        );
      },
    );
  }
}

class _Reader extends ConsumerWidget {
  const _Reader({required this.reader, required this.onStartAgain});

  /// How near the end of a surah the next one is fetched, so that turning into
  /// it is a tap like any other and not a spinner.
  static const int _fetchAhead = 3;

  final KhatamReader reader;

  final Future<void> Function() onStartAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MushafPlace? place = reader.place;
    final AsyncValue<SurahReading>? surah = place == null
        ? null
        : ref.watch(surahReadingProvider(place.entry.surah));
    if (place != null &&
        place.surah.left <= _fetchAhead &&
        !place.surah.isLast) {
      ref.watch(surahReadingProvider(place.entry.surah + 1));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Khatam'),
        actions: <Widget>[
          PopupMenuButton<void>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'More',
            itemBuilder: (BuildContext _) => <PopupMenuEntry<void>>[
              PopupMenuItem<void>(
                // Text size, translation and transliteration are all there.
                onTap: () => Navigator.pushNamed(context, Routes.settings),
                child: const Text('Reading settings'),
              ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(VoussoirStripe.progressHeight),
          // Today's goal, filling in. The line under it says the same in
          // words, and once is enough for a screen reader.
          child: ExcludeSemantics(
            child: _Bar(
              value: reader.day.read / reader.day.goal,
              height: VoussoirStripe.progressHeight,
            ),
          ),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _TodayLine(reader: reader),
          Expanded(
            child: place == null
                ? _Finished(onStartAgain: onStartAgain)
                : _AyahArea(
                    // A fresh subtree for each ayah, so a long one left
                    // scrolled to its end does not open the next at the end.
                    key: ValueKey<int>(reader.ayahsRead),
                    place: place,
                    surah: surah!,
                    onNext: reader.next,
                  ),
          ),
          if (place != null)
            _Milestones(place: place, finished: _finishedLine(ref)),
          _Controls(reader: reader),
        ],
      ),
    );
  }

  /// `Juz 2 complete`, for the ayah after the one that completed it.
  String? _finishedLine(WidgetRef ref) {
    if (reader.justFinished.isEmpty) return null;
    final List<Surah>? surahs = ref.watch(surahsProvider).value;
    final String names = reader.justFinished
        .map(
          (Milestone m) => switch (m) {
            JuzFinished(:final int number) => 'Juz $number',
            HizbFinished(:final int number) => 'Hizb $number',
            SurahFinished(:final int number) =>
              surahs
                      ?.where((Surah s) => s.number == number)
                      .firstOrNull
                      ?.nameTransliterated ??
                  'Surah $number',
          },
        )
        .join(' · ');
    return '$names complete';
  }
}

/// How much has been read today, and how much to the goal.
class _TodayLine extends StatelessWidget {
  const _TodayLine({required this.reader});

  final KhatamReader reader;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color quiet = theme.colorScheme.onSurfaceVariant;
    final TextStyle? style = theme.textTheme.bodySmall?.copyWith(
      color: quiet,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final bool reached = reader.day.goalReached;

    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          WirdiMetrics.readingColumnPadding,
          WirdiMetrics.space2,
          WirdiMetrics.readingColumnPadding,
          0,
        ),
        child: Row(
          children: <Widget>[
            if (reached) ...<Widget>[
              Icon(Icons.check, size: WirdiMetrics.space4, color: quiet),
              const SizedBox(width: WirdiMetrics.space1),
            ],
            Text('${grouped(reader.day.read)} today', style: style),
            const SizedBox(width: WirdiMetrics.space3),
            Expanded(
              child: Text(
                reached
                    ? 'Goal of ${grouped(reader.day.goal)} reached'
                    : '${grouped(reader.leftToday)} to today’s goal',
                textAlign: TextAlign.end,
                style: style,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The surah's name, where in it this is, and the ayah: all of it the tap.
class _AyahArea extends ConsumerWidget {
  const _AyahArea({
    super.key,
    required this.place,
    required this.surah,
    required this.onNext,
  });

  final MushafPlace place;
  final AsyncValue<SurahReading> surah;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SurahReading? reading = surah.value;
    if (reading == null) {
      // No tap until there is an ayah to have read.
      return Center(
        child: surah.hasError
            ? Padding(
                padding: WirdiMetrics.readingColumn,
                child: Text(
                  'Could not read surah ${place.entry.surah}. ${surah.error}',
                ),
              )
            : const CircularProgressIndicator(),
      );
    }
    final WirdiSettings settings =
        ref.watch(settingsProvider).value ?? const WirdiSettings();
    final Ayah ayah = reading.ayahs.firstWhere(
      (Ayah a) => a.ayahNumber == place.entry.ayah,
    );

    return Semantics(
      button: true,
      label: 'Next ayah',
      onTap: onNext,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onNext,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            WirdiMetrics.readingColumnPadding,
            WirdiMetrics.space4,
            WirdiMetrics.readingColumnPadding,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Heading(surah: reading.surah, place: place),
              const SizedBox(height: WirdiMetrics.space3),
              if (reading.hasBismillahHeading && ayah.ayahNumber == 1)
                BismillahHeading(text: reading.bismillah!),
              AyahBlock(
                ayah: ayah,
                surahName: reading.surah.nameTransliterated,
                showTranslation: settings.showTranslation,
                showTransliteration: settings.showTransliteration,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.surah, required this.place});

  final Surah surah;
  final MushafPlace place;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    final MushafEntry at = place.entry;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          // Apart, rather than the first one expanded: that would give the
          // second half the row and leave it standing at the start of it.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(
              child: Text(
                surah.nameTransliterated,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: WirdiMetrics.space3),
            Flexible(
              child: Text(
                surah.nameArabic,
                style: type.arabicChrome,
                textDirection: TextDirection.rtl,
                locale: AyahBlock.arabic,
              ),
            ),
          ],
        ),
        Text(
          'Ayah ${at.ayah} of ${surah.ayahCount} · Juz ${at.juz} of 30 · '
          'Hizb ${at.hizb} of 60',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// How many ayahs to the next surah, hizb and juz, and to the end.
///
/// The ayah on the screen is one of them: it has not been read until it is
/// tapped.
class _Milestones extends StatelessWidget {
  const _Milestones({required this.place, required this.finished});

  /// Past this text scale two to a row no longer fit "6,067 khatam".
  static const double _singleColumnScale = 1.6;

  final MushafPlace place;

  /// What the last tap completed, said in the panel's own label line: there
  /// for as long as the next ayah is, and moving nothing to be there.
  final String? finished;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<Widget> cells = <Widget>[
      _Milestone(
        stretch: place.surah,
        // There is no next one at the end, only the end of this one.
        label: place.surah.isLast ? 'end of surah' : 'next surah',
      ),
      _Milestone(
        stretch: place.hizb,
        label: place.hizb.isLast ? 'end of hizb' : 'next hizb',
      ),
      _Milestone(
        stretch: place.juz,
        label: place.juz.isLast ? 'end of juz' : 'next juz',
      ),
      _Milestone(stretch: place.khatam, label: 'khatam'),
    ];
    final int columns =
        MediaQuery.textScalerOf(context).scale(1) >= _singleColumnScale ? 1 : 2;

    return ConstrainedBox(
      // At the largest text sizes the panel scrolls rather than taking the
      // ayah's half of the screen.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.3,
      ),
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: WirdiMetrics.readingColumnPadding,
            vertical: WirdiMetrics.space3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Semantics(
                liveRegion: finished != null,
                child: Text(
                  finished ?? 'Ayahs left until',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: finished == null
                        ? scheme.onSurfaceVariant
                        : scheme.primary,
                    fontWeight: finished == null ? null : FontWeight.w500,
                  ),
                ),
              ),
              for (int row = 0; row < cells.length; row += columns)
                Padding(
                  padding: const EdgeInsets.only(top: WirdiMetrics.space2),
                  child: Row(
                    children: <Widget>[
                      for (int i = 0; i < columns; i++) ...<Widget>[
                        if (i > 0) const SizedBox(width: WirdiMetrics.space5),
                        Expanded(child: cells[row + i]),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Milestone extends StatelessWidget {
  const _Milestone({required this.stretch, required this.label});

  final Stretch stretch;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Semantics(
      container: true,
      label: '${stretch.left} ayahs left until $label',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: grouped(stretch.left),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                TextSpan(text: '  $label'),
              ],
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: WirdiMetrics.space1),
          _Bar(value: stretch.fraction, track: scheme.outlineVariant),
        ],
      ),
    );
  }
}

/// A plain bar, moved and never animated.
///
/// Not the voussoir stripe, which lights whole segments: these move by one
/// ayah in a surah's two hundred, and a stripe would sit still for ten taps.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.value,
    this.track,
    this.height = WirdiMetrics.space1,
  });

  final double value;
  final Color? track;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ColoredBox(
        color: track ?? scheme.surfaceContainerHigh,
        child: FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: value.clamp(0.0, 1.0),
          child: ColoredBox(color: scheme.primary),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.reader});

  final KhatamReader reader;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: WirdiMetrics.space4,
          vertical: WirdiMetrics.space2,
        ),
        child: Row(
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: reader.canGoBack ? reader.back : null,
              icon: const Icon(Icons.undo, size: WirdiMetrics.space5),
              label: const Text('Back'),
            ),
            const SizedBox(width: WirdiMetrics.space3),
            Expanded(
              child: reader.finished
                  ? Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: OutlinedButton(
                        onPressed: () => Navigator.maybePop(context),
                        child: const Text('Close'),
                      ),
                    )
                  : Text(
                      'Tap the ayah for the next one',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Past the last ayah: that it is done, and the way to begin again.
///
/// The dua for completing the Quran belongs between the two, and goes in when
/// its text has been sourced. Until then this says only what is so.
class _Finished extends StatefulWidget {
  const _Finished({required this.onStartAgain});

  final Future<void> Function() onStartAgain;

  @override
  State<_Finished> createState() => _FinishedState();
}

class _FinishedState extends State<_Finished> {
  bool _starting = false;

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await widget.onStartAgain();
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    return Center(
      child: SingleChildScrollView(
        padding: WirdiMetrics.readingColumn,
        child: Column(
          children: <Widget>[
            Semantics(
              liveRegion: true,
              child: Text(
                'You have read the whole Quran.',
                textAlign: TextAlign.center,
                style: type.completionLine,
              ),
            ),
            const SizedBox(height: WirdiMetrics.space6),
            FilledButton(
              // Once: a second tap would find the new one under way and open
              // the reader twice.
              onPressed: _starting ? null : () => unawaited(_start()),
              child: const Text('Start again from Al-Fatihah'),
            ),
          ],
        ),
      ),
    );
  }
}
