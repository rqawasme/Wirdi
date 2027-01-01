import 'package:flutter/material.dart';

import '../providers/khatam.dart';
import '../theme/theme.dart';
import 'grouped_number.dart';
import 'voussoir_stripe.dart';

/// Where a khatam has got to, out of the whole Quran.
///
/// On the khatam's own page and at the top of its part of the tracker. A
/// statement and not a way in: the page has a button for that.
class KhatamPlaceCard extends StatelessWidget {
  const KhatamPlaceCard({super.key, required this.khatam});

  final KhatamSummary khatam;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? quiet = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: WirdiMetrics.card,
        side: BorderSide(
          color: scheme.outlineVariant,
          width: WirdiMetrics.hairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(WirdiMetrics.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Your place', style: quiet),
                const SizedBox(height: WirdiMetrics.space1),
                Text(khatam.place, style: theme.textTheme.titleMedium),
                const SizedBox(height: WirdiMetrics.space3),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: WirdiMetrics.space3,
                  children: <Widget>[
                    Text(
                      '${grouped(khatam.ayahsRead)} of '
                      '${countedAyahs(khatam.total)}',
                      style: quiet,
                    ),
                    Text('${khatam.percent}%', style: quiet),
                  ],
                ),
              ],
            ),
          ),
          ExcludeSemantics(
            child: VoussoirStripe.progress(value: khatam.fraction),
          ),
        ],
      ),
    );
  }
}
