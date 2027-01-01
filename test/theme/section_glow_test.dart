import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/theme/theme.dart';

/// The quiet ink on a card has to stay readable on top of its light.
///
/// Measured off the painted pixels rather than worked out from the colours:
/// what matters is how much light is left by the time it reaches the words.
void main() {
  /// A card on a 390dp phone, and what is kept clear round its words.
  const int side = 173;
  const int padding = 12;

  /// The square the sun or moon stands in, which no words enter.
  const int mark = padding + 24;

  double contrast(Color a, Color b) {
    final double la = a.computeLuminance();
    final double lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  Future<ByteData> paint(Color ground, Gradient gradient) async {
    final Rect card = Offset.zero & Size.square(side.toDouble());
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(card, Paint()..color = ground)
      ..drawRect(
        card,
        Paint()
          ..shader = gradient.createShader(
            card,
            textDirection: TextDirection.ltr,
          ),
      );
    final ui.Image image = await recorder.endRecording().toImage(side, side);
    return (await image.toByteData())!;
  }

  for (final Brightness brightness in Brightness.values) {
    final ColorScheme scheme = brightness == Brightness.light
        ? WirdiColorSchemes.light
        : WirdiColorSchemes.dark;
    for (final SectionGlow glow in SectionGlow.values) {
      for (final DailySection section in DailySection.values) {
        final Gradient? gradient = glow.gradient(section, brightness);
        final String name = '${glow.name}, ${section.name}, ${brightness.name}';

        if (glow == SectionGlow.none || section == DailySection.today) {
          test('$name: no light', () => expect(gradient, isNull));
          continue;
        }

        testWidgets('$name: words stay readable', (WidgetTester tester) async {
          await tester.runAsync(() async {
            for (final Color ground in <Color>[
              scheme.surfaceContainer,
              scheme.surfaceContainerHigh,
            ]) {
              final ByteData pixels = await paint(ground, gradient!);
              double worst = double.infinity;
              for (int y = padding; y < side - padding; y++) {
                for (int x = padding; x < side - padding; x++) {
                  if (x < mark && y < mark) continue;
                  final int at = (y * side + x) * 4;
                  final Color under = Color.fromARGB(
                    255,
                    pixels.getUint8(at),
                    pixels.getUint8(at + 1),
                    pixels.getUint8(at + 2),
                  );
                  worst = math.min(
                    worst,
                    contrast(glow.quietInk(section, scheme), under),
                  );
                }
              }
              expect(worst, greaterThanOrEqualTo(4.5));
            }
          });
        });
      }
    }
  }
}
