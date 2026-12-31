import 'package:flutter/material.dart';

import '../domain/khatam.dart';
import '../theme/theme.dart';
import 'grouped_number.dart';

/// How many ayahs were read on each of the last days, as bars.
///
/// Brick where the day's goal was reached and stone where it was not, which is
/// the only thing said about the difference: a short day still shows its bar
/// and its number, because it was still read. A day with nothing is a gap with
/// a date under it, and no nought.
class AyahsEachDay extends StatelessWidget {
  const AyahsEachDay({super.key, required this.days});

  static const double trackHeight = WirdiMetrics.space6 * 3;

  /// Oldest first, today last.
  final List<KhatamDayTotal> days;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? quiet = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final int most = days.fold(
      1,
      (int m, KhatamDayTotal d) => d.ayahs > m ? d.ayahs : m,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: WirdiMetrics.space4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          for (final (int i, KhatamDayTotal day) in days.indexed) ...<Widget>[
            if (i > 0) const SizedBox(width: WirdiMetrics.space2),
            Expanded(
              child: Semantics(
                container: true,
                label:
                    '${_date(context, day)}: ${countedAyahs(day.ayahs)}'
                    '${day.goalReached ? ', goal reached' : ''}',
                excludeSemantics: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Shrunk to fit rather than wrapped: a day of 1,200 is
                    // four digits in a seventh of a phone.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        day.ayahs == 0 ? '' : grouped(day.ayahs),
                        style: quiet,
                      ),
                    ),
                    const SizedBox(height: WirdiMetrics.space1),
                    Container(
                      // At least a sliver for a day that had anything in it.
                      height: day.ayahs == 0
                          ? 0
                          : (trackHeight * day.ayahs / most).clamp(
                              2,
                              trackHeight,
                            ),
                      color: day.goalReached ? scheme.primary : scheme.outline,
                    ),
                    Container(
                      height: WirdiMetrics.hairline,
                      color: scheme.outlineVariant,
                    ),
                    const SizedBox(height: WirdiMetrics.space1),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${DateTime.parse(day.dateKey).day}',
                        style: quiet,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _date(BuildContext context, KhatamDayTotal day) =>
      MaterialLocalizations.of(
        context,
      ).formatMediumDate(DateTime.parse(day.dateKey));
}
