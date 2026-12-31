import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/wirdi_data.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/providers/data_providers.dart';
import 'package:wirdi/providers/streak.dart';
import 'package:wirdi/routes.dart';
import 'package:wirdi/theme/theme.dart';

import '../support/fixtures.dart';

/// The khatam from its tile to its last ayah. The fixture mushaf is fourteen
/// ayahs: Al-Fatiha, three of surah 2, and surah 112.
void main() {
  late TestDatabases dbs;
  late WirdiData data;
  final DateTime now = DateTime(2026, 3, 14, 21);

  setUp(() async {
    dbs = await TestDatabases.open();
    data = WirdiData(content: dbs.content, user: dbs.user, clock: () => now);
  });
  tearDown(() => dbs.close());

  Future<void> settle(WidgetTester tester) async {
    for (int frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> pumpAt(
    WidgetTester tester,
    String route, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          wirdiDataProvider.overrideWithValue(data),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: WirdiTheme.light(),
          onGenerateRoute: WirdiRouter.onGenerateRoute,
          initialRoute: route,
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Finder ayah() => find.bySemanticsLabel(RegExp('^Next ayah'));

  testWidgets('from the tile: start, read, and come back to the place', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, Routes.shell);
    await tap(tester, find.text('Collections'));
    expect(find.text('Not started'), findsOneWidget);
    await tap(tester, find.text('Khatam'));

    await tap(tester, find.byTooltip('One more'));
    await tap(tester, find.text('Start khatam'));
    expect(find.text('At least 21 ayahs'), findsOneWidget);
    expect(find.text('0 of 14 ayahs'), findsOneWidget);

    await tap(tester, find.text('Start reading'));
    expect(find.text('0 today'), findsOneWidget);
    expect(find.text('21 to today’s goal'), findsOneWidget);
    await tap(tester, ayah());
    await tap(tester, ayah());
    expect(find.text('2 today'), findsOneWidget);
    expect(find.textContaining('Ayah 3 of 7 · Juz 1 of 30'), findsOneWidget);
    expect(find.bySemanticsLabel('5 ayahs left until next surah'), findsOne);
    expect(find.bySemanticsLabel('12 ayahs left until khatam'), findsOne);

    await tap(tester, find.text('Back'));
    expect(find.text('1 today'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('1 of 14 ayahs'), findsOneWidget);
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('7% read'), findsOneWidget);
  });

  testWidgets('the goal changes the top line and stops nothing', (
    WidgetTester tester,
  ) async {
    await data.khatamRepository.start(dailyGoal: 2);
    await pumpAt(tester, Routes.khatamReader);
    for (int i = 0; i < 3; i++) {
      await tap(tester, ayah());
    }
    expect(find.text('3 today'), findsOneWidget);
    expect(find.text('Goal of 2 reached'), findsOneWidget);
    expect(find.textContaining('Ayah 4 of 7'), findsOneWidget);
  });

  testWidgets('says a juz is complete until the next tap', (
    WidgetTester tester,
  ) async {
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatamReader);
    for (int i = 0; i < 7; i++) {
      await tap(tester, ayah());
    }
    expect(find.textContaining(RegExp(r'^Juz 1 · .* complete$')), findsOne);
    await tap(tester, ayah());
    expect(find.text('Ayahs left until'), findsOneWidget);
  });

  testWidgets('the last ayah ends it, and it can be started again', (
    WidgetTester tester,
  ) async {
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatam);
    await tap(tester, find.text('Start reading'));
    for (int i = 0; i < 14; i++) {
      await tap(tester, ayah());
    }
    expect(find.text('You have read the whole Quran.'), findsOneWidget);
    await tap(tester, find.text('Close'));
    expect(find.text('Start khatam'), findsOneWidget);
  });

  testWidgets('ending it asks first', (WidgetTester tester) async {
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatam);
    await tap(tester, find.text('End khatam'));
    expect(find.textContaining('You have read 0 of 14 ayahs.'), findsOne);
    await tap(tester, find.text('Keep reading'));
    expect(await data.khatamRepository.active(), isNotNull);

    await tap(tester, find.text('End khatam'));
    await tap(tester, find.widgetWithText(FilledButton, 'End khatam'));
    expect(find.text('Start khatam'), findsOneWidget);
    expect(await data.khatamRepository.active(), isNull);
  });

  testWidgets('a goal can be typed, and not left empty', (
    WidgetTester tester,
  ) async {
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatam);
    await tap(tester, find.text('Daily goal'));
    FilledButton save() =>
        tester.widget(find.widgetWithText(FilledButton, 'Save'));

    await tester.enterText(find.byType(TextField), '');
    await settle(tester);
    expect(save().onPressed, isNull);
    await tester.enterText(find.byType(TextField), '0');
    await settle(tester);
    expect(save().onPressed, isNull);

    await tester.enterText(find.byType(TextField), '200');
    await settle(tester);
    await tap(tester, find.text('Save'));
    expect(find.text('At least 200 ayahs'), findsOneWidget);
  });

  testWidgets('everything fits at twice the text size', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, Routes.khatam, textScale: 2);
    expect(tester.takeException(), isNull);
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatamReader, textScale: 2);
    expect(tester.takeException(), isNull);
    final Khatam? khatam = await data.khatamRepository.active();
    expect(khatam, isNotNull);
  });
}
