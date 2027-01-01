import 'package:flutter/material.dart';

import '../domain/commitment.dart';
import '../theme/theme.dart';
import 'voussoir_stripe.dart';

/// One committed collection on the home screen, as a square tile.
///
/// The row form (`CollectionRow`) is still what the collections list uses;
/// this is the daily-commitment form, where the thing that matters is how far
/// through today's wird you are rather than what the collection contains.
///
/// Square on purpose. The tile is a fixed shape, so a two-word name and a
/// six-word one make the same object: a long name wraps and then clips rather
/// than growing the tile and breaking the row it sits in.
///
/// Progress is the voussoir stripe, flush along the bottom edge and clipped by
/// the card's own radius. One segment per repetition up to twelve, so a wird of
/// a hundred still reads as a stripe rather than as a grey smear, and quantised
/// down by the stripe itself — ninety-six percent of the way through must not
/// look finished.
///
/// Finished for the day, the tile steps *down* everywhere except the stripe:
/// the background goes one tonal step to [ColorScheme.surfaceContainerHigh],
/// the name goes to quiet ink, and the meta line becomes a check and "Done
/// today". The stripe fills solid brick and stays.
///
/// That full band is a reversal, and it is worth knowing which way. An earlier
/// draft had it, and it came off on the argument that a finished wird is the
/// expected outcome and should not be the loudest thing on the screen. It has
/// gone back on: a card that marks nothing at the end of the wird ends on a
/// shrug. The mark is the app's own material rather than a new one — the same
/// stripe, filled — so what changes at the end of a wird is how much of it is
/// lit and never what it is. There is still no badge, no confetti and no
/// strike-through.
///
/// A morning or evening card says so with a sun or a moon in its leading
/// corner, and with the light of [glow] over its ground. Home has no headings,
/// so this is the only place it is said.
class CollectionTile extends StatelessWidget {
  const CollectionTile({
    super.key,
    required this.name,
    this.nameArabic,
    required this.totalCount,
    this.doneCount = 0,
    this.completedToday = false,
    this.week = const <bool>[],
    this.streak = 0,
    this.streakUnit,
    this.section = DailySection.today,
    this.glow = SectionGlow.none,
    this.onTap,
  });

  /// Width over height, and the same for every tile on the screen.
  ///
  /// A fixed ratio rather than a fixed height, so a two-word name and a
  /// six-word one make the same object. Square, because the card holds a name,
  /// a line about the run of days, a week of marks and a count — four short
  /// things and not a page, and at this width they come to almost exactly a
  /// square's height with two lines left for the name.
  ///
  /// An earlier draft ran to 3:4 to fit two lines of the wird's opening text.
  /// When the opening text came off the card the height went with it: a card
  /// with air in it is a card with nothing in it, whatever is drawn behind the
  /// air.
  static const double aspectRatio = 1;

  /// The most segments the stripe is cut into. Past this the segments are
  /// thinner than the rhythm reads at, and the stripe stops being countable
  /// and starts being a bar.
  static const int maxSegments = 12;

  final String name;

  /// Set in Naskh at chrome size, right-aligned on its own line. Optional:
  /// a user's own collection has no Arabic name, and the line is then not
  /// drawn at all — an empty line box held open for an absent name is a gap
  /// the tile has no explanation for, and reads as something missing rather
  /// than as alignment.
  final String? nameArabic;

  /// Repetitions in the whole collection.
  final int totalCount;

  /// Repetitions done today.
  final int doneCount;

  final bool completedToday;

  /// The last seven days it came round on, oldest first: true on a day this
  /// was completed. For a collection committed to Fridays, seven Fridays.
  /// Empty to draw no strip at all.
  final List<bool> week;

  /// Consecutive days *it came round on*, up to today, on which this
  /// collection was completed. Zero when today is the first, or when the run
  /// was broken.
  final int streak;

  /// The singular noun [streak] is counted in, when it is not "day".
  ///
  /// Set for a collection committed to one weekday, whose run is counted in
  /// that day. Null everywhere else, which is almost everywhere.
  final String? streakUnit;

  /// The part of the day it is committed to. [DailySection.today] is a plain
  /// card with no mark: it is tied to no time, so there is nothing to say.
  final DailySection section;

  final SectionGlow glow;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    final String? nameArabic = this.nameArabic;

    final Color quiet = glow.quietInk(section, scheme);
    final Color ink = completedToday ? quiet : scheme.onSurface;

    return Semantics(
      container: true,
      button: true,
      label: _semanticLabel,
      child: ExcludeSemantics(
        child: Material(
          // Flat, and stated rather than inherited: elevation 0, no shadow,
          // no surface tint. Depth in this app is the tonal step and the
          // hairline, and nothing else.
          color: completedToday
              ? scheme.surfaceContainerHigh
              : scheme.surfaceContainer,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: WirdiMetrics.card,
            side: glow.side(section, scheme),
          ),
          // So the stripe's square ends are cut by the card's corners.
          clipBehavior: Clip.antiAlias,
          // Ink, so a tap's ripple is drawn over the light and not under it.
          child: Ink(
            decoration: BoxDecoration(
              gradient: glow.gradient(section, scheme.brightness),
            ),
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(WirdiMetrics.space3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (nameArabic != null) ...<Widget>[
                            _Marked(
                              section: section,
                              child: _ArabicLine(
                                name: nameArabic,
                                style: type.arabicChrome.copyWith(color: quiet),
                              ),
                            ),
                            const SizedBox(height: WirdiMetrics.space2),
                          ],
                          // Takes what height is left and clips: the card
                          // does not grow for a long name, and a name too
                          // long for it is cut rather than pushing the lines
                          // below off the bottom of it.
                          Expanded(
                            child: ClipRect(
                              child: Align(
                                alignment: AlignmentDirectional.topStart,
                                heightFactor: 1,
                                // With no Arabic line to share, the mark goes
                                // beside the name: the same corner either way,
                                // and no line spent on an icon alone.
                                child: _Marked(
                                  section: nameArabic == null
                                      ? section
                                      : DailySection.today,
                                  child: Text(
                                    name,
                                    style: type.tileName.copyWith(color: ink),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: WirdiMetrics.space2),
                          _Encouragement(
                            streak: streak,
                            unit: streakUnit,
                            completedToday: completedToday,
                            style: type.caption.copyWith(color: quiet),
                          ),
                          if (week.isNotEmpty) ...<Widget>[
                            const SizedBox(height: WirdiMetrics.space2),
                            _WeekStrip(
                              days: week,
                              done: scheme.primary,
                              notDone: scheme.outline,
                            ),
                          ],
                          const SizedBox(height: WirdiMetrics.space2),
                          _Meta(
                            totalCount: totalCount,
                            doneCount: doneCount,
                            completedToday: completedToday,
                            colour: quiet,
                            style: type.caption,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Solid when the day is done, and not off the counts:
                  // finishing clears the progress row, so `_value` is back at
                  // zero by the time the tile rebuilds. What the stripe says
                  // here is that the wird is finished, not how much is left.
                  VoussoirStripe.progress(
                    value: completedToday ? 1 : _value,
                    segments: _segments,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  int get _segments => totalCount <= 0
      ? 1
      : (totalCount < maxSegments ? totalCount : maxSegments);

  double get _value =>
      totalCount <= 0 ? 0 : (doneCount / totalCount).clamp(0.0, 1.0);

  /// Read aloud as a sentence, because the tile is a paragraph of quiet facts
  /// and reading it out field by field is not how it is meant to land.
  ///
  /// The opening words are not in it. They are Arabic scripture inside an
  /// English sentence, and a screen reader set to English says them as
  /// mojibake or says nothing; the card is still fully identified by its name.
  /// The arch is not in it either — it is a watermark, and it says nothing.
  String get _semanticLabel {
    final String items = '$totalCount ${totalCount == 1 ? 'item' : 'items'}';
    // The sun, the moon and the light, in a word.
    final String where = switch (section) {
      DailySection.today => name,
      DailySection.morning ||
      DailySection.evening => '$name, ${section.label.toLowerCase()}',
    };
    final String today = completedToday
        ? '$where, $items, done today'
        : doneCount > 0
        ? '$where, $doneCount of $totalCount done today'
        : '$where, $items, not started today';
    if (week.isEmpty) return today;
    return '$today. $_weekLabel';
  }

  /// The strip, as a count rather than seven read-out days. "Four of the last
  /// seven days" is what the row is for; which four is not something anybody
  /// listens through seven words to learn.
  ///
  /// In the same noun as the run: a strip of seven Fridays is read out as
  /// Fridays, not as days.
  String get _weekLabel {
    final int done = week.where((bool day) => day).length;
    final String many = '${streakUnit ?? 'day'}s';
    if (done == 0) return 'None of the last ${week.length} $many';
    return '$done of the last ${week.length} $many';
  }
}

/// [child], with the sun or moon before it when [section] has one.
class _Marked extends StatelessWidget {
  const _Marked({required this.section, required this.child});

  final DailySection section;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (section == DailySection.today) return child;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: WirdiMetrics.space1 / 2),
          child: SectionMark(section: section),
        ),
        const SizedBox(width: WirdiMetrics.space2),
        Expanded(child: child),
      ],
    );
  }
}

/// The Arabic name, right-aligned on its own line above the English one.
///
/// The line is sized by the text it holds, and is only built when there is a
/// name to put in it.
class _ArabicLine extends StatelessWidget {
  const _ArabicLine({required this.name, required this.style});

  final String name;
  final TextStyle style;

  /// How far a name may shrink to fit before it is cut instead. The sun or
  /// moon takes some of the line, and a name a few letters too long for what is
  /// left is better a little smaller than missing its end.
  static const double minScale = 0.75;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) =>
        _line(_fitted(context, constraints.maxWidth)),
  );

  TextStyle _fitted(BuildContext context, double width) {
    // What [Text] will draw: the ambient style's letter spacing counts too.
    final TextStyle drawn = DefaultTextStyle.of(context).style.merge(style);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: name, style: drawn, locale: const Locale('ar')),
      textDirection: TextDirection.rtl,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double natural = painter.width;
    painter.dispose();
    if (natural <= width) return style;
    // A hair under, so rounding cannot leave it a fraction too wide.
    final double scale = (width / natural * 0.99).clamp(minScale, 1);
    return style.copyWith(
      fontSize: drawn.fontSize! * scale,
      letterSpacing: (drawn.letterSpacing ?? 0) * scale,
    );
  }

  Widget _line(TextStyle style) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Text(
        name,
        style: style,
        locale: const Locale('ar'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // Right, not [TextAlign.end]: end inside this right-to-left box is
        // the *left* edge, which is where an earlier draft put the name.
        textAlign: TextAlign.right,
      ),
    );
  }
}

/// The last seven days this collection came round on, as seven marks.
///
/// Days it came round on, not calendar days, so a mark is always a day there
/// was something to do. A Friday wird's strip is seven Fridays; the Saturdays
/// to Thursdays between them are not drawn, because a grey square for a day
/// nothing was owed on reads as a day that was missed.
///
/// A day is the same mark the tracker's calendar uses — a filled square in
/// [ColorScheme.primary] at the 4dp plate radius, not a circle and not a badge
/// — shrunk to the size a card can hold. A day that was not done is the same
/// square in [ColorScheme.outline] rather than an absence, so the row reads as
/// seven days of which some are done, not as a variable number of dots.
/// `outline` and not the fainter `outlineVariant`, because that role is the
/// same colour as a finished card's own ground in dark, and a mark that
/// vanishes reads as a missing day rather than as an unfinished one.
///
/// Brick and stone alternating across a row is the Mezquita's own pattern, and
/// the reason the stripe looks the way it does. The pair is the same one the
/// stripe uses, so a week of days and a bar of progress are visibly the same
/// material — and here the days decide where the joints fall rather than a
/// constant deciding it.
///
/// The marks stay brick on a finished card. They are history, and what a week
/// held does not change because today is over.
///
/// Today is not marked out from the six behind it. A calendar of thirty-one
/// cells has to say where you are; a row of seven says it by ending, and
/// pointing at today's empty square is the app leaning on somebody about a
/// day they are still in.
///
/// It states what happened and stops. There is no number, no "best", nothing
/// that gets louder as the row fills, and a row of seven blanks says seven
/// blanks — the app's position on streaks is in `StreakPanel`, and a card is
/// not the place to start hedging it.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.days,
    required this.done,
    required this.notDone,
  });

  /// The side of one mark. Three base units, and not two: at 8dp the 4dp
  /// plate radius is half the side, which is a circle, and this app does not
  /// have circles in it. Seven of these and their gaps come to 108dp, inside
  /// the narrowest card the grid makes.
  static const double markSize = WirdiMetrics.space3;

  /// Oldest first, today last.
  final List<bool> days;

  final Color done;
  final Color notDone;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (final (int i, bool day) in days.indexed) ...<Widget>[
          if (i > 0) const SizedBox(width: WirdiMetrics.space1),
          Container(
            width: markSize,
            height: markSize,
            decoration: BoxDecoration(
              color: day ? done : notDone,
              borderRadius: WirdiMetrics.chip,
            ),
          ),
        ],
      ],
    );
  }
}

/// A word about the run of days, above the count.
///
/// This was once the only place in the app that encouraged, and the comment
/// here said so at length: everywhere else a streak was a number stated flatly
/// and never commented on, and a card saying "keep going" was a knowing
/// departure from that.
///
/// The tracker now encourages too, in a line under its count, and the position
/// has been restated rather than abandoned. What the app is against is
/// **gamification** — a number engineered to be lost, because loss aversion is
/// what keeps somebody opening a language app and is not a thing to point at
/// somebody's devotional life. It is not against warmth. Habit-building is
/// what the tracker is for, and a screen that reports at you in a flat voice
/// is not more respectful, only colder.
///
/// So the two rules this widget already kept are the rules everywhere now, and
/// they are what stops encouragement becoming pressure. Nothing escalates: the
/// line reads the same at three hundred days as at three, so there is no tier
/// to reach and none to fall out of. And nothing is negative — a broken run is
/// an invitation to start, never a warning, a countdown, or a remark about the
/// days that were missed. `test/app/tracker_voice_test.dart` holds the line on
/// the tab; `StreakPanel` argues the case.
class _Encouragement extends StatelessWidget {
  const _Encouragement({
    required this.streak,
    required this.completedToday,
    required this.style,
    this.unit,
  });

  /// Consecutive days it came round on, up to today — this collection's own.
  final int streak;

  final bool completedToday;

  /// The singular noun the run is counted in, when it is not "day".
  ///
  /// A wird committed to Fridays alone is only ever on this screen on a
  /// Friday, and its run is eight Fridays rather than eight days — there were
  /// fifty-six, and fifty-five of them it was never owed on.
  final String? unit;

  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Text(
      _line,
      style: style,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// The four states a run can be in, and one sentence each.
  ///
  /// Done today is past tense and closes; not yet is present tense and opens.
  /// Neither says how many days are left in anything, because nothing here is
  /// running out.
  ///
  /// A finished card says "Done today" on the meta line below this one, so
  /// this one does not say it again: two lines saying the same three words is
  /// how a card starts reading as filler.
  ///
  /// Every one of them fits on one line of a card at the default text scale,
  /// which is not a coincidence — the card is sized for one, and a sentence
  /// that wraps to two costs the name a line of its own.
  String get _line {
    final String? unit = this.unit;
    if (unit != null) {
      // Same four states and the same two rules, counted in the day it comes
      // round on. Kept separate from the sentences below rather than
      // parameterised into them, because "Day one" and "A day begun" are
      // idioms about days and do not survive the substitution.
      final String many = '${unit}s';
      if (completedToday) {
        return streak == 1 ? 'A $unit kept.' : '$streak $many and counting.';
      }
      return switch (streak) {
        0 => 'A good day to begin.',
        1 => 'The first. Keep going.',
        _ => '$streak $many. Keep going.',
      };
    }

    if (completedToday) {
      return switch (streak) {
        1 => 'A day begun.',
        _ => '$streak days and counting.',
      };
    }
    return switch (streak) {
      0 => 'A good day to begin.',
      1 => 'Day one. Keep going.',
      _ => '$streak days. Keep going.',
    };
  }
}

/// What the tile says about today, in one quiet line.
///
/// Until it is done, it is how far through today's repetitions the user is,
/// over how many there are — at zero as much as at forty, so the line does not
/// change shape the moment the first tap lands. Done, it is a check and two
/// words, and the check is an inline glyph in the sentence rather than a
/// badge, so a large accessibility text scale wraps the line instead of
/// overflowing the tile.
class _Meta extends StatelessWidget {
  const _Meta({
    required this.totalCount,
    required this.doneCount,
    required this.completedToday,
    required this.colour,
    required this.style,
  });

  final int totalCount;
  final int doneCount;
  final bool completedToday;
  final Color colour;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final TextStyle resolved = style.copyWith(color: colour);

    if (completedToday) {
      return Text.rich(
        TextSpan(
          children: <InlineSpan>[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(
                Icons.check,
                size: WirdiMetrics.space4,
                color: colour,
              ),
            ),
            const TextSpan(text: ' Done today'),
          ],
        ),
        style: resolved,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    // Always the fraction, including at zero. "140 items" and "41 of 140" are
    // two different sentences about the same tile, and reading a row of tiles
    // means reading the same shape in the same place on each of them.
    final String text = '$doneCount/$totalCount';

    // The minutes estimate the design shows is deliberately absent: nothing in
    // the content pipeline produces one, and the tile reads correctly without
    // it. Inventing a number here would be inventing the only invented number
    // on the screen.
    return Text(
      text,
      style: resolved,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
