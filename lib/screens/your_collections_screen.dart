import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/collection_id.dart';
import '../domain/commitment.dart';
import '../providers/collections.dart';
import '../providers/home.dart';
import '../theme/theme.dart';
import '../widgets/banded_row.dart';
import '../widgets/collection_row.dart';
import '../widgets/empty_state.dart';
import '../widgets/failure_screen.dart';
import '../widgets/voussoir_stripe.dart';
import 'collection_actions.dart';

/// The collections the user made, and where a new one is made.
///
/// One of the pages the Collections tab's tiles open. Making a copy of a
/// premade collection lands here too, on the way out of the editor, so the
/// copy is in front of whoever made it.
class YourCollectionsScreen extends ConsumerWidget {
  const YourCollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<CollectionListing>> listings = ref.watch(
      collectionListingsProvider,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your collections'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New collection',
            onPressed: () => newCollection(context, ref),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(VoussoirStripe.ruleHeight),
          child: VoussoirStripe.rule(),
        ),
      ),
      body: switch (listings) {
        AsyncError(:final Object error, :final StackTrace stackTrace) =>
          FailureScreen(
            title: 'Could not read your collections',
            error: error,
            stackTrace: stackTrace,
          ),
        AsyncData(:final List<CollectionListing> value) => _body(
          context,
          ref,
          <CollectionListing>[
            for (final CollectionListing l in value)
              if (!l.summary.isBuiltin) l,
          ],
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    List<CollectionListing> mine,
  ) {
    if (mine.isEmpty) {
      return EmptyState(
        title: 'Nothing of your own yet',
        // The second sentence is the path that matters, and it is the one
        // people reach for: al-Haddad's wird with two more adhkar in it.
        body:
            'Start an empty collection, or open a premade one and make a '
            'copy to change.',
        action: FilledButton(
          onPressed: () => newCollection(context, ref),
          child: const Text('New collection'),
        ),
      );
    }

    final Map<CollectionId, Commitment> commitments =
        ref.watch(commitmentsProvider).value ??
        const <CollectionId, Commitment>{};

    return ListView(
      padding: WirdiMetrics.withSystemBottom(
        context,
        const EdgeInsets.only(bottom: WirdiMetrics.space6),
      ),
      children: <Widget>[
        for (int i = 0; i < mine.length; i++)
          BandedRow(
            index: i,
            child: CollectionRow(
              listing: mine[i],
              commitment: commitments[mine[i].id],
              onTap: () => openCollection(context, ref, mine[i].id),
            ),
          ),
        // The + again, in words, at the foot of the list it adds to.
        Padding(
          padding: const EdgeInsets.all(WirdiMetrics.space2),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => newCollection(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('New collection'),
            ),
          ),
        ),
      ],
    );
  }
}
