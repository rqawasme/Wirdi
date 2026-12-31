import 'package:flutter/material.dart';

import '../providers/khatam.dart';
import '../theme/theme.dart';
import 'ayah_block.dart';
import 'grouped_number.dart';
import 'voussoir_stripe.dart';

/// The khatam on Home: where it has got to, and today's share of it.
///
/// The width of the screen where a collection's tile is half of it, since it
/// belongs to no part of the day and sits above all three. The whole card is
/// the tap, and it opens the next ayah.
///
/// The stripe is today's goal and not the Quran: on a day that went well it
/// fills, where a stripe of six thousand would look the same all week. Once
/// the goal is reached the card steps back the way a finished tile does, and
/// still opens, there being no such thing as too much.
class KhatamCard extends StatelessWidget {
  const KhatamCard({super.key, required this.khatam, required this.onTap});

  /// Past this the stripe's segments are too thin to count.
  static const int maxSegments = 20;

  final KhatamSummary khatam;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    final bool done = khatam.goalReached;
    final TextStyle quiet = type.caption.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final String action =
        '${khatam.ayahsRead == 0 ? 'Start' : 'Continue'} at ${khatam.place}';
    final String today = done
        ? '${countedAyahs(khatam.readToday)} today'
        : '${grouped(khatam.readToday)} of '
              '${countedAyahs(khatam.dailyGoal)} today';
    final String whole = '${khatam.percent}% of the Quran';

    return Semantics(
      container: true,
      button: true,
      label:
          'Khatam. $action. $today${done ? ', goal reached' : ''}. '
          '$whole.',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: done ? scheme.surfaceContainerHigh : scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: WirdiMetrics.card,
          side: BorderSide(
            color: scheme.outlineVariant,
            width: WirdiMetrics.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(WirdiMetrics.space3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(child: Text('Khatam', style: quiet)),
                        Text(
                          'ختمة',
                          style: type.arabicChrome.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textDirection: TextDirection.rtl,
                          locale: AyahBlock.arabic,
                        ),
                      ],
                    ),
                    const SizedBox(height: WirdiMetrics.space1),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            action,
                            style: type.tileName.copyWith(
                              color: done
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                    const SizedBox(height: WirdiMetrics.space3),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: WirdiMetrics.space3,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (done) ...<Widget>[
                              Icon(
                                Icons.check,
                                size: WirdiMetrics.space4,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: WirdiMetrics.space1),
                            ],
                            Text(today, style: quiet),
                          ],
                        ),
                        Text(whole, style: quiet),
                      ],
                    ),
                  ],
                ),
              ),
              VoussoirStripe.progress(
                value: done ? 1 : khatam.readToday / khatam.dailyGoal,
                segments: khatam.dailyGoal < maxSegments
                    ? khatam.dailyGoal
                    : maxSegments,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
