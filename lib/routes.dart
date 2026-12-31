import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import 'domain/collection_id.dart';
import 'domain/content.dart';
import 'dev/dev_screen.dart';
import 'screens/adhkar_screen.dart';
import 'screens/app_shell.dart';
import 'screens/collection_contents_screen.dart';
import 'screens/collection_edit_screen.dart';
import 'screens/collection_series_screen.dart';
import 'screens/dhikr_edit_screen.dart';
import 'screens/khatam_reader_screen.dart';
import 'screens/khatam_screen.dart';
import 'screens/pickers/ayah_picker_screen.dart';
import 'screens/pickers/dhikr_picker_screen.dart';
import 'screens/pickers/from_collection_picker_screen.dart';
import 'screens/pickers/surah_picker_screen.dart';
import 'screens/pickers/user_dhikr_picker_screen.dart';
import 'screens/premade_collections_screen.dart';
import 'screens/reading_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/surah_list_screen.dart';
import 'screens/wird_player_screen.dart';
import 'screens/your_collections_screen.dart';

/// The app's route names.
///
/// A plain [Navigator] with named routes, and no routing package. Six screens
/// and two arguments between them do not need one, and nothing here has to be
/// addressable from outside the app yet — when deep linking becomes a
/// requirement it will bring its own constraints, and choosing a router before
/// then is choosing without them.
abstract final class Routes {
  /// The four-tab shell: Home, Collections, Tasbih, Tracker. The app opens
  /// here, on Home. Every top-level screen is a tab of this one rather than a
  /// route of its own, so the navigation bar never appears over something
  /// pushed on top of it.
  ///
  /// The mushaf is a tap away in the app bar rather than a fifth tab: the app
  /// is for doing a wird, and four tabs is the ceiling.
  static const String shell = '/';

  static const String player = '/player';

  /// The two lists of collections, each behind its own tile on the Collections
  /// tab: the ones the app ships, and the ones the user made.
  static const String premadeCollections = '/collections/premade';
  static const String yourCollections = '/collections/yours';

  /// The reading of the whole Quran: its page, and the ayahs themselves. No
  /// arguments to either, there being one khatam at a time.
  static const String khatam = '/khatam';
  static const String khatamReader = '/khatam/read';

  /// A collection's own page: what is in it, and what can be done with it.
  /// Built-in or the user's own — this is the screen a row in the collections
  /// list opens, and the player is its Recite button.
  static const String collectionContents = '/collection/contents';

  /// The parts of a work recited in parts, such as Dala'il al-Khayrat, which
  /// the premade collections list as one row.
  static const String collectionSeries = '/collection/series';

  /// Editing one of the user's own collections.
  static const String collectionEdit = '/collection/edit';

  /// The adhkar the user wrote: all of them, with what holds each, and the way
  /// to write another. Reached from its tile on the Collections tab, which is
  /// the one about what the app contains.
  static const String adhkar = '/adhkar';

  /// Writing one, or editing one already written.
  static const String dhikrEdit = '/adhkar/edit';

  /// The five item pickers. Each is pushed to answer one question and popped
  /// with a `List<PickedItem>`, or with nothing if it was backed out of.
  ///
  /// Three of them are about adhkar, and they answer different questions.
  /// [pickDhikr] is the flat list of every dhikr in the content build, with a
  /// search over it, for somebody who can remember a word. [pickFromCollection]
  /// browses them by the built-in wird they come from, for somebody who can
  /// remember the wird and not the words. [pickUserDhikr] is the ones the user
  /// wrote, which are in neither of those because they are in the other
  /// database — and it is also where a new one is written on the spot.
  static const String pickSurah = '/pick/surah';
  static const String pickAyah = '/pick/ayah';
  static const String pickDhikr = '/pick/dhikr';
  static const String pickFromCollection = '/pick/from-collection';
  static const String pickUserDhikr = '/pick/your-dhikr';

  static const String surahList = '/quran';
  static const String reading = '/reading';
  static const String settings = '/settings';

  /// The phase 3 rendering harness. Registered in debug builds only — see
  /// [WirdiRouter.onGenerateRoute].
  static const String dev = '/dev';
}

/// Which collection a [Routes.player] push is opening.
@immutable
final class PlayerArguments {
  const PlayerArguments({required this.collectionId});

  final CollectionId collectionId;
}

/// Which collection a [Routes.collectionContents] push is opening.
@immutable
final class CollectionContentsArguments {
  const CollectionContentsArguments({required this.collectionId});

  /// A [CollectionId] and not a [UserCollectionId]: a built-in cannot be
  /// edited, but it can be read, and reading one is the commonest reason to
  /// open this screen.
  final CollectionId collectionId;
}

/// Which series a [Routes.collectionSeries] push is opening, by the name its
/// parts share.
@immutable
final class CollectionSeriesArguments {
  const CollectionSeriesArguments({required this.name});

  final String name;
}

/// Which collection a [Routes.collectionEdit] push is editing.
///
/// A [UserCollectionId] and not a [CollectionId]: a built-in cannot be edited,
/// and the way to say that is to make it impossible to ask for.
@immutable
final class CollectionEditArguments {
  const CollectionEditArguments({required this.collectionId});

  final UserCollectionId collectionId;
}

/// Which dhikr a [Routes.dhikrEdit] push is editing, or none for a new one.
@immutable
final class DhikrEditArguments {
  const DhikrEditArguments({this.dhikr});

  /// The dhikr to open the form on, or null to open it empty.
  ///
  /// The whole [Dhikr] and not its ref: the screen it came from has it already,
  /// and pushing the ref would mean a read to get back what was on screen when
  /// the button was tapped.
  final Dhikr? dhikr;
}

/// Where a [Routes.reading] push is going.
@immutable
final class ReadingArguments {
  const ReadingArguments({required this.surahNumber, this.ayahNumber});

  final int surahNumber;

  /// The ayah to open at, or null to start at the top.
  final int? ayahNumber;
}

abstract final class WirdiRouter {
  /// Builds the route for [settings].
  ///
  /// Unknown names fall through to null, which makes [Navigator] throw with the
  /// name in the message — better than silently landing on the surah list and
  /// leaving a typo to be discovered by a user.
  static Route<Object?>? onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case Routes.shell:
        return _page(settings, (BuildContext _) => const AppShell());

      case Routes.player:
        final Object? arguments = settings.arguments;
        if (arguments is! PlayerArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.player} needs PlayerArguments',
          );
        }
        return _page(
          settings,
          (BuildContext _) =>
              WirdPlayerScreen(collectionId: arguments.collectionId),
        );

      case Routes.premadeCollections:
        return _page(
          settings,
          (BuildContext _) => const PremadeCollectionsScreen(),
        );

      case Routes.yourCollections:
        return _page(
          settings,
          (BuildContext _) => const YourCollectionsScreen(),
        );

      case Routes.khatam:
        return _page(settings, (BuildContext _) => const KhatamScreen());

      case Routes.khatamReader:
        return _page(settings, (BuildContext _) => const KhatamReaderScreen());

      case Routes.collectionContents:
        final Object? arguments = settings.arguments;
        if (arguments is! CollectionContentsArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.collectionContents} needs '
                'CollectionContentsArguments',
          );
        }
        return _page(
          settings,
          (BuildContext _) =>
              CollectionContentsScreen(collectionId: arguments.collectionId),
        );

      case Routes.collectionSeries:
        final Object? arguments = settings.arguments;
        if (arguments is! CollectionSeriesArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.collectionSeries} needs CollectionSeriesArguments',
          );
        }
        return _page(
          settings,
          (BuildContext _) => CollectionSeriesScreen(name: arguments.name),
        );

      case Routes.collectionEdit:
        final Object? arguments = settings.arguments;
        if (arguments is! CollectionEditArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.collectionEdit} needs CollectionEditArguments',
          );
        }
        return _page(
          settings,
          (BuildContext _) =>
              CollectionEditScreen(collectionId: arguments.collectionId),
        );

      case Routes.pickSurah:
        return _page(settings, (BuildContext _) => const SurahPickerScreen());

      case Routes.pickAyah:
        return _page(settings, (BuildContext _) => const AyahPickerScreen());

      case Routes.pickDhikr:
        return _page(settings, (BuildContext _) => const DhikrPickerScreen());

      case Routes.pickFromCollection:
        return _page(
          settings,
          (BuildContext _) => const FromCollectionPickerScreen(),
        );

      case Routes.pickUserDhikr:
        return _page(
          settings,
          (BuildContext _) => const UserDhikrPickerScreen(),
        );

      case Routes.adhkar:
        return _page(settings, (BuildContext _) => const AdhkarScreen());

      case Routes.dhikrEdit:
        final Object? arguments = settings.arguments;
        // Null is the new-dhikr case, so only a wrong type is a mistake.
        if (arguments != null && arguments is! DhikrEditArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.dhikrEdit} needs DhikrEditArguments or nothing',
          );
        }
        return _page(
          settings,
          (BuildContext _) =>
              DhikrEditScreen(dhikr: (arguments as DhikrEditArguments?)?.dhikr),
        );

      case Routes.surahList:
        return _page(settings, (BuildContext _) => const SurahListScreen());

      case Routes.reading:
        final Object? arguments = settings.arguments;
        if (arguments is! ReadingArguments) {
          throw ArgumentError.value(
            arguments,
            'settings.arguments',
            'pushing ${Routes.reading} needs ReadingArguments',
          );
        }
        return _page(
          settings,
          (BuildContext _) => ReadingScreen(
            surahNumber: arguments.surahNumber,
            initialAyahNumber: arguments.ayahNumber,
          ),
        );

      case Routes.settings:
        return _page(settings, (BuildContext _) => const SettingsScreen());

      // Not registered in a release build, so a stray push cannot reach it even
      // if a debug-only entry point were ever left on screen by accident.
      case Routes.dev when kDebugMode:
        return _page(settings, (BuildContext _) => const DevScreen());
    }
    return null;
  }

  /// Typed as `Object?` rather than `void` because the pickers pop with an
  /// answer. A route that returns nothing simply never pops with one.
  static MaterialPageRoute<Object?> _page(
    RouteSettings settings,
    WidgetBuilder builder,
  ) {
    return MaterialPageRoute<Object?>(builder: builder, settings: settings);
  }
}
