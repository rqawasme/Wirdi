import 'package:flutter/material.dart';

import '../domain/commitment.dart';
import '../theme/theme.dart';

/// Which light Home's morning and evening cards wear.
///
/// A list rather than the segmented control the theme uses: four names do not
/// fit across a phone, and each of these has to be seen to be chosen. So every
/// row carries a small morning and evening card, lit by the same [SectionGlow]
/// that lights the real ones.
class SectionGlowPicker extends StatelessWidget {
  const SectionGlowPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final SectionGlow value;
  final ValueChanged<SectionGlow> onChanged;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Morning and evening glow', style: theme.textTheme.labelLarge),
        const SizedBox(height: WirdiMetrics.space1),
        Text(
          'The light on those cards on Home',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: WirdiMetrics.space2),
        for (final SectionGlow glow in SectionGlow.values)
          Semantics(
            inMutuallyExclusiveGroup: true,
            checked: glow == value,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _Swatch(glow: glow, section: DailySection.morning),
                  const SizedBox(width: WirdiMetrics.space2),
                  _Swatch(glow: glow, section: DailySection.evening),
                ],
              ),
              title: Text(glow.label),
              // The commit sheet's check, for the same reason it gives.
              trailing: glow == value
                  ? Icon(Icons.check, color: theme.colorScheme.onSurfaceVariant)
                  : null,
              onTap: () => onChanged(glow),
            ),
          ),
      ],
    );
  }
}

/// A card small enough to sit in a row, with nothing on it but its light.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.glow, required this.section});

  static const double _size = 40;

  final SectionGlow glow;
  final DailySection section;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: _size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: WirdiMetrics.card,
          border: Border.fromBorderSide(glow.side(section, scheme)),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: WirdiMetrics.card,
            gradient: glow.gradient(section, scheme.brightness),
          ),
          child: Center(child: SectionMark(section: section)),
        ),
      ),
    );
  }
}
