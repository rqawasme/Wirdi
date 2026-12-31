import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/khatam.dart';
import 'data_providers.dart';

/// The khatam being read, or null when there is none.
///
/// Invalidate it after anything that writes one: starting, ending, a new goal,
/// and leaving the reader.
final FutureProvider<Khatam?> khatamProvider = FutureProvider<Khatam?>(
  (Ref ref) => ref.watch(khatamRepositoryProvider).active(),
  name: 'khatam',
);

/// Where every surah, hizb and juz falls. Read once and held: the content does
/// not change while the app is open.
final FutureProvider<MushafIndex> mushafIndexProvider =
    FutureProvider<MushafIndex>(
      (Ref ref) => ref.watch(contentRepositoryProvider).mushafIndex(),
      name: 'mushafIndex',
    );
