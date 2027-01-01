import 'package:flutter/material.dart';

import '../domain/commitment.dart';
import 'metrics.dart';

/// How a card on Home shows which part of the day it belongs to.
///
/// Home has no headings over its sections: a morning card is lit like a
/// morning and an evening card like a dusk, and a card tied to no time is
/// plain. Which light is the reader's choice, in Settings.
///
/// The [name]s are persisted, so renaming one resets whoever had chosen it.
enum SectionGlow {
  /// No light at all. The sun or moon on the card still says which it is.
  none('None'),

  /// A touch of light around the sun or moon. The default.
  smallCorner('Small corner'),

  /// The same light, reaching about half-way across the card.
  mediumCorner('Medium corner'),

  /// Morning rises from the foot of the card; evening comes down from its head.
  horizon('Horizon');

  const SectionGlow(this.label);

  final String label;

  /// The light itself, or null where there is none to paint.
  ///
  /// Fades to nothing rather than to the card's colour, so it sits on a
  /// finished card's ground as well as on an unfinished one's.
  RadialGradient? gradient(DailySection section, Brightness brightness) {
    final _Light? light = _Light.of(section, brightness);
    if (light == null) return null;
    final bool morning = section == DailySection.morning;

    List<Color> fade(double centre, double middle) => <Color>[
      light.glow.withValues(alpha: centre * light.strength),
      light.glow.withValues(alpha: middle * light.strength),
      light.glow.withValues(alpha: 0),
    ];

    return switch (this) {
      none => null,
      smallCorner => RadialGradient(
        center: AlignmentDirectional.topStart,
        radius: 0.68,
        colors: fade(0.66, 0.28),
        stops: const <double>[0, 0.45, 1],
      ),
      mediumCorner => RadialGradient(
        center: AlignmentDirectional.topStart,
        radius: 1.22,
        colors: fade(0.62, 0.31),
        stops: const <double>[0, 0.38, 0.78],
      ),
      horizon => RadialGradient(
        center: morning ? Alignment.bottomCenter : Alignment.topCenter,
        radius: 1.1,
        colors: fade(0.72, 0.34),
        stops: const <double>[0, 0.48, 1],
        transform: _Flatten(fromTop: !morning),
      ),
    };
  }

  /// The quiet ink for words on the card.
  ///
  /// A step stronger on a lit card: the theme's own has little contrast to
  /// spare, and the light would use it up.
  Color quietInk(DailySection section, ColorScheme scheme) =>
      this == none || section == DailySection.today
      ? scheme.onSurfaceVariant
      : Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, 0.45)!;

  /// The card's hairline: tinted with the light where there is one.
  BorderSide side(DailySection section, ColorScheme scheme) {
    final _Light? light = this == none
        ? null
        : _Light.of(section, scheme.brightness);
    return BorderSide(
      color: light?.edge ?? scheme.outlineVariant,
      width: WirdiMetrics.hairline,
    );
  }
}

/// The sun or the moon on a card that belongs to a time of day.
///
/// Drawn whichever [SectionGlow] is chosen: colour alone is not a label, and
/// with no headings on Home this is what says it to somebody who cannot tell
/// the two lights apart, or who has turned them off.
class SectionMark extends StatelessWidget {
  const SectionMark({super.key, required this.section});

  final DailySection section;

  @override
  Widget build(BuildContext context) {
    final _Light? light = _Light.of(section, Theme.of(context).brightness);
    if (light == null) return const SizedBox.shrink();
    return Icon(
      section == DailySection.morning
          ? Icons.light_mode_outlined
          : Icons.dark_mode_outlined,
      size: WirdiMetrics.space4,
      color: light.mark,
    );
  }
}

/// The colours of one part of the day, in one theme.
///
/// Not roles in the [ColorScheme]: nothing but these cards is allowed to reach
/// for them. [strength] holds the light back far enough for
/// [SectionGlow.quietInk] on top of it to stay readable, which
/// `test/theme/section_glow_test.dart` checks.
enum _Light {
  morningLight(
    glow: Color(0xFFF4AC48),
    strength: 1,
    edge: Color(0xFFE6C48A),
    mark: Color(0xFF80500C),
  ),
  eveningLight(
    glow: Color(0xFF485496),
    strength: 0.62,
    edge: Color(0xFFB5B3C8),
    mark: Color(0xFF3C4576),
  ),
  morningDark(
    glow: Color(0xFFE28A3A),
    strength: 0.45,
    edge: Color(0xFF5A4024),
    mark: Color(0xFFF0B45E),
  ),
  eveningDark(
    glow: Color(0xFF6274C8),
    strength: 0.72,
    edge: Color(0xFF3A3F60),
    mark: Color(0xFFA9B6F0),
  );

  const _Light({
    required this.glow,
    required this.strength,
    required this.edge,
    required this.mark,
  });

  final Color glow;
  final double strength;
  final Color edge;
  final Color mark;

  static _Light? of(DailySection section, Brightness brightness) {
    final bool dark = brightness == Brightness.dark;
    return switch (section) {
      DailySection.today => null,
      DailySection.morning => dark ? morningDark : morningLight,
      DailySection.evening => dark ? eveningDark : eveningLight,
    };
  }
}

/// Squashes a circular gradient into one wider than it is tall, about the edge
/// it rises from, so it reads as a horizon rather than as a lamp.
class _Flatten extends GradientTransform {
  const _Flatten({required this.fromTop});

  static const double _height = 0.65;

  final bool fromTop;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final double edge = fromTop ? bounds.top : bounds.bottom;
    return Matrix4.identity()
      ..translateByDouble(0, edge * (1 - _height), 0, 1)
      ..scaleByDouble(1, _height, 1, 1);
  }

  @override
  bool operator ==(Object other) =>
      other is _Flatten && other.fromTop == fromTop;

  @override
  int get hashCode => fromTop.hashCode;
}
