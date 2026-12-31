import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/collection_id.dart';
import '../domain/commitment.dart';
import '../domain/khatam.dart';
import '../providers/adhkar.dart';
import '../providers/collections.dart';
import '../providers/home.dart';
import '../providers/khatam.dart';
import '../providers/reading.dart';
import '../routes.dart';
import '../theme/theme.dart';
import '../widgets/failure_screen.dart';
import 'khatam_screen.dart' show khatamPercent, khatamPlaceName;

/// What the app contains, as a tile for each kind of thing: the premade
/// collections, the user's own, the adhkar they wrote, and the khatam.
///
/// This is the tab about what the app *contains*. Home is the tab about what
/// today contains, and it shows only what was committed from here.
///
/// Tiles and not a list. The kinds are dealt with differently — one is
/// searched, one is added to, one is written — so each has a page of its own
/// that does only that, and this screen only has to say which is which.
///
/// A body rather than a screen with its own [Scaffold]: the app bar and the
/// navigation bar belong to [AppShell], which swaps this body for another
/// without either of them moving.
class CollectionsScreen extends ConsumerWidget {
  const CollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<CollectionListing>> listings = ref.watch(
      collectionListingsProvider,
    );

    return switch (listings) {
      AsyncError(:final Object error, :final StackTrace stackTrace) =>
        FailureScreen(
          title: 'Could not read the collections',
          error: error,
          stackTrace: stackTrace,
        ),
      AsyncData(:final List<CollectionListing> value) => _Tiles(
        tiles: _tiles(context, ref, value),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  List<Widget> _tiles(
    BuildContext context,
    WidgetRef ref,
    List<CollectionListing> listings,
  ) {
    final Map<CollectionId, Commitment> commitments =
        ref.watch(commitmentsProvider).value ??
        const <CollectionId, Commitment>{};
    final int? written = ref.watch(userAdhkarProvider).value?.length;

    int onHome({required bool builtin}) => listings
        .where(
          (CollectionListing l) =>
              l.summary.isBuiltin == builtin && commitments.containsKey(l.id),
        )
        .length;

    final int premadeOnHome = onHome(builtin: true);
    final int yoursOnHome = onHome(builtin: false);
    final int yours = listings
        .where((CollectionListing l) => !l.summary.isBuiltin)
        .length;

    return <Widget>[
      _SectionTile(
        icon: Icons.auto_stories_outlined,
        name: 'Premade collections',
        description: 'Morning, evening and the litanies',
        state: premadeOnHome == 0 ? 'None on Home' : '$premadeOnHome on Home',
        onHome: premadeOnHome > 0,
        onTap: () => Navigator.pushNamed(context, Routes.premadeCollections),
      ),
      _SectionTile(
        icon: Icons.playlist_add_check,
        name: 'Your collections',
        description: 'Ones you put together',
        // What to do rather than a zero: a tile saying 0 reads as something
        // that failed to load.
        state: switch ((yours, yoursOnHome)) {
          (0, _) => 'Make your own',
          (1, 0) => '1 collection',
          (_, 0) => '$yours collections',
          _ => '$yoursOnHome on Home',
        },
        onHome: yoursOnHome > 0,
        onTap: () => Navigator.pushNamed(context, Routes.yourCollections),
      ),
      _SectionTile(
        icon: Icons.edit_note_outlined,
        name: 'Your adhkar',
        description: 'Ones you wrote yourself',
        state: switch (written) {
          null => '',
          0 => 'Write your own',
          final int n => '$n written',
        },
        onTap: () => Navigator.pushNamed(context, Routes.adhkar),
      ),
      _khatamTile(context, ref),
    ];
  }

  /// The place once there is one, and what it is until then.
  Widget _khatamTile(BuildContext context, WidgetRef ref) {
    final AsyncValue<Khatam?> khatam = ref.watch(khatamProvider);
    final MushafIndex? index = ref.watch(mushafIndexProvider).value;
    final Khatam? running = khatam.value;
    final bool underWay = running != null && index != null;

    return _SectionTile(
      icon: Icons.menu_book_outlined,
      name: 'Khatam',
      description: underWay
          ? khatamPlaceName(running, index, ref.watch(surahsProvider).value)
          : 'Read the whole Quran, a little each day',
      state: switch (khatam) {
        AsyncData(value: null) => 'Not started',
        _ when underWay => '${khatamPercent(running, index)}% read',
        _ => '',
      },
      onTap: () => Navigator.pushNamed(context, Routes.khatam),
    );
  }
}

/// The tiles, two to a row, or one to a row when the text is large.
///
/// Rows of [IntrinsicHeight] rather than a grid with a fixed aspect ratio: a
/// tile is as tall as its words need, and its neighbour matches it.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.tiles});

  /// Past this text scale half a phone is too narrow for "collections" on one
  /// line, and breaking inside a word is worse than a longer page.
  static const double _singleColumnScale = 1.4;

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final int columns =
        MediaQuery.textScalerOf(context).scale(1) >= _singleColumnScale ? 1 : 2;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        WirdiMetrics.space4,
        WirdiMetrics.space4,
        WirdiMetrics.space4,
        WirdiMetrics.space6,
      ),
      children: <Widget>[
        for (int row = 0; row < tiles.length; row += columns) ...<Widget>[
          if (row > 0) const SizedBox(height: WirdiMetrics.space3),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (int column = 0; column < columns; column++) ...<Widget>[
                  if (column > 0) const SizedBox(width: WirdiMetrics.space3),
                  Expanded(
                    child: row + column < tiles.length
                        ? tiles[row + column]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One kind of thing the app contains, and the way into its page.
class _SectionTile extends StatelessWidget {
  const _SectionTile({
    required this.icon,
    required this.name,
    required this.description,
    required this.state,
    required this.onTap,
    this.onHome = false,
  });

  static const double _minHeight = 172;

  final IconData icon;
  final String name;
  final String description;

  /// The line at the foot: what is on Home, how many there are, or what to do
  /// when there are none.
  final String state;

  /// Whether [state] is about Home, which is said in brick beside a house, the
  /// way a collection's row says it.
  final bool onHome;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final WirdiTypography type = theme.extension<WirdiTypography>()!;
    final TextStyle quiet = type.caption.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Semantics(
      container: true,
      button: true,
      label: <String>[
        name,
        description,
        if (state.isNotEmpty) state,
      ].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainer,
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minHeight),
            child: Padding(
              padding: const EdgeInsets.all(WirdiMetrics.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(icon, color: scheme.onSurfaceVariant),
                  const SizedBox(height: WirdiMetrics.space3),
                  Text(name, style: type.tileName),
                  const SizedBox(height: WirdiMetrics.space1),
                  Text(description, style: quiet),
                  const Spacer(),
                  const SizedBox(height: WirdiMetrics.space3),
                  Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        if (onHome) ...<InlineSpan>[
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Icons.home,
                              size: WirdiMetrics.space4,
                              color: scheme.primary,
                            ),
                          ),
                          const TextSpan(text: ' '),
                        ],
                        TextSpan(text: state),
                      ],
                    ),
                    style: onHome
                        ? quiet.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w500,
                          )
                        : quiet,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
