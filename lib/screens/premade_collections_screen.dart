import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/collection.dart';
import '../domain/collection_id.dart';
import '../domain/commitment.dart';
import '../providers/collections.dart';
import '../providers/home.dart';
import '../quran/arabic_text.dart';
import '../theme/theme.dart';
import '../widgets/banded_row.dart';
import '../widgets/collection_row.dart';
import '../widgets/collection_series_row.dart';
import '../widgets/failure_screen.dart';
import '../widgets/search_field.dart';
import '../widgets/voussoir_stripe.dart';
import 'collection_actions.dart';

/// The collections the app ships, with a search over them.
///
/// One of the pages the Collections tab's tiles open. A row is one tap that
/// opens its collection, and the collection's page is where reciting,
/// committing and copying are.
class PremadeCollectionsScreen extends ConsumerStatefulWidget {
  const PremadeCollectionsScreen({super.key});

  @override
  ConsumerState<PremadeCollectionsScreen> createState() =>
      _PremadeCollectionsScreenState();
}

class _PremadeCollectionsScreenState
    extends ConsumerState<PremadeCollectionsScreen> {
  final TextEditingController _search = TextEditingController();

  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<CollectionListing>> listings = ref.watch(
      collectionListingsProvider,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Premade collections'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(VoussoirStripe.ruleHeight),
          child: VoussoirStripe.rule(),
        ),
      ),
      body: switch (listings) {
        AsyncError(:final Object error, :final StackTrace stackTrace) =>
          FailureScreen(
            title: 'Could not read the collections',
            error: error,
            stackTrace: stackTrace,
          ),
        AsyncData(:final List<CollectionListing> value) => _list(value),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _list(List<CollectionListing> listings) {
    final Map<CollectionId, Commitment> commitments =
        ref.watch(commitmentsProvider).value ??
        const <CollectionId, Commitment>{};
    final List<_Entry> entries = _filter(
      _group(<CollectionListing>[
        for (final CollectionListing l in listings)
          if (l.summary.isBuiltin) l,
      ]),
      _query,
    );

    return ListView(
      padding: WirdiMetrics.withSystemBottom(
        context,
        const EdgeInsets.only(bottom: WirdiMetrics.space6),
      ),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            WirdiMetrics.space4,
            WirdiMetrics.space3,
            WirdiMetrics.space4,
            WirdiMetrics.space3,
          ),
          child: SearchField(
            controller: _search,
            hintText: 'Search',
            onChanged: (String value) => setState(() => _query = value),
          ),
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.all(WirdiMetrics.space4),
            child: Text(
              'No premade collection matches “${_query.trim()}”.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        // Banded as the pickers band theirs, on the displayed index, so the
        // top of a filtered list keeps the shade it had unfiltered.
        for (int i = 0; i < entries.length; i++)
          BandedRow(
            index: i,
            child: switch (entries[i]) {
              _Single(:final CollectionListing listing) => CollectionRow(
                listing: listing,
                commitment: commitments[listing.id],
                onTap: () => openCollection(context, ref, listing.id),
              ),
              _Series(
                :final CollectionSeries series,
                :final List<CollectionListing> parts,
              ) =>
                CollectionSeriesRow(
                  series: series,
                  parts: parts,
                  commitments: commitments,
                  onTap: () => openSeries(context, series.name),
                ),
            },
          ),
      ],
    );
  }
}

/// One line of the list: a collection, or a series of them drawn as one.
sealed class _Entry {
  const _Entry();
}

final class _Single extends _Entry {
  const _Single(this.listing);

  final CollectionListing listing;
}

final class _Series extends _Entry {
  const _Series(this.series, this.parts);

  final CollectionSeries series;
  final List<CollectionListing> parts;
}

/// The built-ins in list order, with each series gathered into one entry at
/// the place its first part would have taken.
List<_Entry> _group(List<CollectionListing> builtin) {
  final Map<String, List<CollectionListing>> parts =
      <String, List<CollectionListing>>{};
  for (final CollectionListing l in builtin) {
    if (l.summary.series case final CollectionSeries series) {
      parts.putIfAbsent(series.name, () => <CollectionListing>[]).add(l);
    }
  }

  final Set<String> placed = <String>{};
  return <_Entry>[
    for (final CollectionListing l in builtin)
      if (l.summary.series case final CollectionSeries series) ...<_Entry>[
        if (placed.add(series.name)) _Series(series, parts[series.name]!),
      ] else
        _Single(l),
  ];
}

/// [entries] whose name, or Arabic name, holds [query].
///
/// A series is kept whole when its own name or any of its parts' does: a
/// search for "Tuesday" is a search for the series' Tuesday, and the row that
/// has it is the series.
List<_Entry> _filter(List<_Entry> entries, String query) {
  final String latin = query.trim().toLowerCase();
  if (latin.isEmpty) return entries;
  // A query of nothing but harakat folds to nothing, and every string
  // contains nothing; see `searchAdhkar` for the same guard.
  final String arabic = ArabicText.simplify(query.trim());

  bool matches(String name, String? nameArabic) =>
      name.toLowerCase().contains(latin) ||
      (arabic.isNotEmpty &&
          nameArabic != null &&
          ArabicText.simplify(nameArabic).contains(arabic));

  return <_Entry>[
    for (final _Entry entry in entries)
      if (switch (entry) {
        _Single(:final CollectionListing listing) => matches(
          listing.name,
          listing.summary.nameArabic,
        ),
        _Series(
          :final CollectionSeries series,
          :final List<CollectionListing> parts,
        ) =>
          matches(series.name, series.nameArabic) ||
              parts.any(
                (CollectionListing p) => matches(p.name, p.summary.nameArabic),
              ),
      })
        entry,
  ];
}
