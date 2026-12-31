import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:wirdi/data/wirdi_data.dart';
import 'package:wirdi/domain/domain.dart';
import 'package:wirdi/providers/data_providers.dart';
import 'package:wirdi/providers/reminders.dart';
import 'package:wirdi/providers/streak.dart';
import 'package:wirdi/reminders/reminder_plan.dart';
import 'package:wirdi/reminders/reminder_scheduler.dart';
import 'package:wirdi/routes.dart';
import 'package:wirdi/theme/theme.dart';

import '../support/fixtures.dart';

/// The khatam from its tile to its last ayah. The fixture mushaf is fourteen
/// ayahs: Al-Fatiha, three of surah 2, and surah 112.
void main() {
  late TestDatabases dbs;
  late WirdiData data;
  late _Phone reminders;
  final DateTime now = DateTime(2026, 3, 14, 5);

  setUp(() async {
    dbs = await TestDatabases.open();
    reminders = _Phone();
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
          reminderSchedulerProvider.overrideWithValue(reminders),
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
    await tap(tester, find.text('Add to Home'));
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
    expect(
      find.textContaining('On Home · 7%', findRichText: true),
      findsOneWidget,
    );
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
    expect(find.text('Add to Home'), findsOneWidget);
  });

  testWidgets('ending it asks first', (WidgetTester tester) async {
    await data.khatamRepository.start(dailyGoal: 20);
    await pumpAt(tester, Routes.khatam);
    await tap(tester, find.text('Remove from Home'));
    expect(find.textContaining('You have read 0 of 14 ayahs.'), findsOne);
    await tap(tester, find.text('Keep reading'));
    expect(await data.khatamRepository.active(), isNotNull);

    await tap(tester, find.text('Remove from Home'));
    await tap(tester, find.widgetWithText(FilledButton, 'End khatam'));
    expect(find.text('Add to Home'), findsOneWidget);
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
    await pumpAt(tester, Routes.shell, textScale: 2);
    expect(tester.takeException(), isNull);
    final Khatam? khatam = await data.khatamRepository.active();
    expect(khatam, isNotNull);
  });

  /// A day of [read] ayahs, [back] days ago, going on from [from].
  Future<void> logDay(
    Khatam khatam, {
    required int back,
    required int from,
    required int read,
  }) => data.khatamRepository.savePlace(
    khatam.id,
    ayahsRead: from + read,
    day: KhatamDay(
      dateKey: dateKeyDaysBefore(now, back),
      from: from,
      to: from + read,
      goal: khatam.dailyGoal,
    ),
    finished: false,
  );

  group('on Home', () {
    testWidgets('is only there while there is one', (
      WidgetTester tester,
    ) async {
      await pumpAt(tester, Routes.shell);
      expect(find.text('ختمة'), findsNothing);
      expect(find.text('Nothing committed yet'), findsOneWidget);
    });

    testWidgets('opens the next ayah and counts toward the day', (
      WidgetTester tester,
    ) async {
      await data.khatamRepository.start(dailyGoal: 2);
      await pumpAt(tester, Routes.shell);
      expect(find.text('Nothing committed yet'), findsNothing);
      expect(find.text('0 of 2 ayahs today'), findsOneWidget);
      expect(find.textContaining('Nothing finished today.'), findsOneWidget);

      await tap(tester, find.textContaining(RegExp(r'^Start at .* 1:1$')));
      await tap(tester, ayah());
      await tap(tester, ayah());
      await tap(tester, ayah());
      await tap(tester, find.byTooltip('Back'));

      expect(find.text('3 ayahs today'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Continue at .* 1:4$')), findsOne);
      expect(
        find.textContaining('1 day in a row. One of one finished today.'),
        findsOneWidget,
      );
    });
  });

  testWidgets(
    'the reminder is asked for, set, and quiet once the goal is met',
    (WidgetTester tester) async {
      await pumpAt(tester, Routes.shell);
      await tap(tester, find.text('Collections'));
      await tap(tester, find.text('Khatam'));
      await tester.enterText(find.byType(TextField), '1');
      await tap(tester, find.text('Reminder'));
      await tap(tester, find.text('Remind me'));
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('Save'));
      expect(find.text('Every day at 9:00 AM'), findsOneWidget);
      await tap(tester, find.text('Add to Home'));
      expect(find.text('Every day at 9:00 AM'), findsOneWidget);

      await tap(tester, find.text('Start reading'));
      await tap(tester, ayah());
      // While still reading: the app may be closed from here.
      expect(reminders.plan.first.at, DateTime(2026, 3, 15, 9));
      expect(reminders.plan.first.title, khatamReminderTitle);

      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.text('Remove from Home'));
      await tap(tester, find.widgetWithText(FilledButton, 'End khatam'));
      await tap(tester, find.byTooltip('Back'));
      expect(reminders.plan, isEmpty);
    },
  );

  testWidgets('starting again keeps the goal and begins at the first ayah', (
    WidgetTester tester,
  ) async {
    await data.khatamRepository.start(
      dailyGoal: 5,
      reminder: const ReminderTime(6, 0),
    );
    await pumpAt(tester, Routes.khatam);
    await tap(tester, find.text('Start reading'));
    for (int i = 0; i < 14; i++) {
      await tap(tester, ayah());
    }
    await tap(tester, find.text('Start again from Al-Fatihah'));
    expect(find.textContaining('Ayah 1 of 7'), findsOneWidget);
    final Khatam again = (await data.khatamRepository.active())!;
    expect(again.ayahsRead, 0);
    expect(again.dailyGoal, 5);
    expect(again.reminder, const ReminderTime(6, 0));
    // The one before it is over, and its page behind is the new one's.
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('0 of 14 ayahs'), findsOneWidget);
  });

  group('in the tracker', () {
    Future<void> openKhatam(WidgetTester tester) async {
      await pumpAt(tester, Routes.shell);
      await tap(tester, find.text('Tracker'));
      await tap(tester, find.text('Everything'));
      await tap(tester, find.widgetWithText(ListTile, 'Khatam'));
    }

    testWidgets('shows the place, the run and the ayahs each day', (
      WidgetTester tester,
    ) async {
      final Khatam khatam = await data.khatamRepository.start(dailyGoal: 3);
      await logDay(khatam, back: 2, from: 0, read: 3);
      await logDay(khatam, back: 1, from: 3, read: 5);
      await logDay(khatam, back: 0, from: 8, read: 1);
      await openKhatam(tester);

      expect(find.text('9 of 14 ayahs'), findsOneWidget);
      expect(find.text('2 days in a row'), findsOneWidget);
      expect(
        find.text('You reached your goal on 2 of the last seven days.'),
        findsOneWidget,
      );
      await tester.drag(find.text('2 days in a row'), const Offset(0, -500));
      await settle(tester);
      expect(
        find.bySemanticsLabel('Fri, Mar 13: 5 ayahs, goal reached'),
        findsOne,
      );
      expect(find.bySemanticsLabel('Sat, Mar 14: 1 ayah'), findsOne);
      expect(find.textContaining('missed'), findsNothing);
    });

    testWidgets('keeps the days of one that has ended', (
      WidgetTester tester,
    ) async {
      final Khatam khatam = await data.khatamRepository.start(dailyGoal: 3);
      await logDay(khatam, back: 1, from: 0, read: 3);
      await data.khatamRepository.end(khatam.id);
      await openKhatam(tester);
      expect(find.text('Your place'), findsNothing);
      expect(find.text('1 day in a row'), findsOneWidget);
    });
  });
}

/// A phone that says yes and remembers what it was asked to schedule.
class _Phone implements ReminderScheduler {
  List<PlannedReminder> plan = const <PlannedReminder>[];

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> openSystemSettings() async {}

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async =>
      plan = reminders;

  @override
  Stream<void> get taps => const Stream<void>.empty();
}
